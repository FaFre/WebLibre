/*
 * Copyright (c) 2024-2026 Fabian Freund.
 *
 * This file is part of WebLibre
 * (see https://weblibre.eu).
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU Affero General Public License as
 * published by the Free Software Foundation, either version 3 of the
 * License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Affero General Public License for more details.
 *
 * You should have received a copy of the GNU Affero General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>.
 */
import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:synchronized/synchronized.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_close_result.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_container_selection.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_lock.dart';
import 'package:weblibre/features/geckoview/domain/providers/selected_tab.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/domain/providers/unlock_incomplete_tabs.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/controllers/tab_view_controllers.dart';
import 'package:weblibre/features/geckoview/features/split_view/domain/providers/split_view.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/definitions.drift.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/opened_container_filing.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/tab_summary.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/tab_parent_change.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_membership_gate.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/pending_isolation_contexts.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';

part 'tab.g.dart';

@Riverpod(keepAlive: true)
class TabDataRepository extends _$TabDataRepository {
  /// Held by every change that can take a tab out of its container, and by
  /// [whileNoTabMoves]: a move ([_whileMoving]), and a new parent, which takes
  /// the tab and its subtree into the parent's container ([reorderTabs],
  /// [setTabParent]). Reentrant: a move that reopens its tab runs other
  /// repository code inside it.
  final _moves = Lock(reentrant: true);

  /// Runs [action] while no tab moves between containers: for a step that
  /// must find a container's tabs still in it when it acts on them, such as
  /// closing them to reopen them there
  /// (`TabRepository.closeAndReopenContainerTabs`). An isolated tab keeps
  /// its id when it moves.
  Future<T> whileNoTabMoves<T>(Future<T> Function() action) =>
      _moves.synchronized(action);

  /// Moves [tabId] into [targetContainer].
  ///
  /// A move between containers with different cookie storage recreates the
  /// tab, and a locked tab refuses that: it does not close
  /// ([ContainerMoveResult.lockedNeedsSameContext]), nor does one whose lock
  /// could not be read ([ContainerMoveResult.locksUnavailable]). Moves that
  /// keep the storage only update the database and stay allowed. Nothing moves into or
  /// out of a container being deleted.
  Future<ContainerMoveResult> assignContainer(
    String tabId,
    ContainerData targetContainer, {
    bool closeOldTab = true,
    // When the reassignment is driven by a navigation to a site assigned to
    // [targetContainer] (see the site-assignment listener), the recreated tab
    // must load that requested URL rather than the tab's current URL. The
    // current URL can be a stale origin page (e.g. the search result the link
    // was opened from) when the assignment fires before the navigation
    // commits. Left null for manual moves (drag/drop, menu), which keep the
    // tab on its current page.
    Uri? replacementUrl,
  }) => _whileMoving(
    tabId,
    targetContainer.id,
    (currentContainerData) => _assignContainer(
      tabId,
      targetContainer,
      currentContainerData,
      closeOldTab: closeOldTab,
      replacementUrl: replacementUrl,
    ),
  );

  Future<ContainerMoveResult> _assignContainer(
    String tabId,
    ContainerData targetContainer,
    ContainerData? currentContainerData, {
    required bool closeOldTab,
    required Uri? replacementUrl,
  }) async {
    final selectedTabId = ref.read(selectedTabProvider);
    final tabState = ref.read(tabStatesProvider)[tabId];

    // Isolated tabs: always do DB-only assignment (never recreate/recontext)
    if (tabState != null && tabState.tabMode is IsolatedTabMode) {
      await _recordingChoices(
        () => [tabId],
        () => ref
            .read(tabDatabaseProvider)
            .tabDao
            .assignContainer(tabId, containerId: targetContainer.id),
      );
      return ContainerMoveResult.moved;
    }

    // The tab is already in the target container, so there is nothing to
    // reconcile. This guards against churn when an async assignment races a
    // move that already landed the tab in [targetContainer] (recreating it
    // here would spawn a redundant tab and re-trigger its load).
    if (currentContainerData?.id == targetContainer.id) {
      return ContainerMoveResult.moved;
    }

    final sameContext =
        targetContainer.metadata.contextualIdentity ==
        currentContainerData?.metadata.contextualIdentity;

    // A pure regrouping (no navigation) can stay in place when the Gecko
    // context is unchanged — this is the manual-move case (drag/drop, menu),
    // which passes no [replacementUrl] and keeps the tab on its current page.
    //
    // An assignment-driven move ([replacementUrl] set) must send the tab to the
    // requested site. Reloading in place on the origin tab is unreliable after
    // an app-link "open in app" cancel (the engine session is left in a state
    // where the load never commits), so we recreate the tab in that case even
    // when the context is unchanged. The fresh session loads the URL reliably.
    if (sameContext && replacementUrl == null) {
      await ref
          .read(tabDatabaseProvider)
          .tabDao
          .assignContainer(tabId, containerId: targetContainer.id);
    } else {
      if (tabState != null) {
        // Resolved before the close, while the row is still around.
        //
        // A tab that survives the move is itself the opener of the replacement:
        // the user navigated from it into a site that belongs elsewhere, so
        // closing the replacement has to lead back to it — across the container
        // boundary (#530). When the old tab goes away instead, the replacement
        // takes over its place in the hierarchy.
        final parentId = closeOldTab
            ? (await getTabDataById(tabId))?.parentId
            : tabId;

        Future<String> openInTarget() => ref
            .read(tabRepositoryProvider.notifier)
            .addTab(
              url: replacementUrl ?? tabState.url,
              tabMode: tabState.tabMode,
              containerSelection: TabContainerSelection.specific(
                targetContainer,
              ),
              parentId: parentId,
              selectTab: selectedTabId == tabState.id,
              // Assignment-driven navigation is classified in its assigned context
              // like any other load; the app-links fallback re-entry map (§2.7)
              // covers the redirect loop the old delegate bypass used to guard.
              flags: LoadUrlFlags.NONE,
            );

        if (closeOldTab) {
          final replaced = await _replaceInPlace(tabId, openInTarget);
          if (replaced != ContainerMoveResult.moved) return replaced;
        } else {
          // Another tab next to the original; a pair keeps the original.
          await openInTarget();
        }
      }
    }
    return ContainerMoveResult.moved;
  }

  /// Takes [tabId] out of its container; see [assignContainer] for what a
  /// locked tab refuses.
  Future<ContainerMoveResult> unassignContainer(String tabId) => _whileMoving(
    tabId,
    null,
    (currentContainerData) => _unassignContainer(tabId, currentContainerData),
  );

  Future<ContainerMoveResult> _unassignContainer(
    String tabId,
    ContainerData? currentContainerData,
  ) async {
    final selectedTabId = ref.read(selectedTabProvider);
    final tabState = ref.read(tabStatesProvider)[tabId];

    // Isolated tabs: always do DB-only unassignment (never recreate/recontext)
    if (tabState != null && tabState.tabMode is IsolatedTabMode) {
      await _recordingChoices(
        () => [tabId],
        () => ref
            .read(tabDatabaseProvider)
            .tabDao
            .assignContainer(tabId, containerId: null),
      );
      return ContainerMoveResult.moved;
    }

    if (currentContainerData?.metadata.contextualIdentity == null) {
      await ref
          .read(tabDatabaseProvider)
          .tabDao
          .assignContainer(tabId, containerId: null);
    } else {
      if (tabState != null) {
        // The replacement stands in for the tab being retired, so it inherits
        // its place in the hierarchy — read before the row disappears.
        final parentId = (await getTabDataById(tabId))?.parentId;

        final replaced = await _replaceInPlace(
          tabId,
          () => ref
              .read(tabRepositoryProvider.notifier)
              .addTab(
                url: tabState.url,
                tabMode: tabState.tabMode,
                containerSelection: const TabContainerSelection.unassigned(),
                parentId: parentId,
                selectTab: selectedTabId == tabState.id,
              ),
        );
        if (replaced != ContainerMoveResult.moved) return replaced;
      }
    }
    return ContainerMoveResult.moved;
  }

  /// Closes [tabId] and opens [openReplacement] in its place, which takes its
  /// slot in a split pair too, unless the close kept the original, which
  /// then keeps the slot: [ContainerMoveResult.lockedNeedsSameContext] for a
  /// locked tab, [ContainerMoveResult.locksUnavailable] when the locks could
  /// not be read.
  Future<ContainerMoveResult> _replaceInPlace(
    String tabId,
    Future<String> Function() openReplacement,
  ) async {
    ReplacementResult? replacement;
    await ref.read(splitViewControllerProvider.notifier).carryOver(
      tabId,
      () async {
        replacement = await ref
            .read(tabRepositoryProvider.notifier)
            .replaceTabClosingFirst(tabId, openReplacement);
        return replacement?.replacementTabId;
      },
    );
    return switch (replacement) {
      TabReplaced() => ContainerMoveResult.moved,
      OriginalKept(locksUnavailable: true) =>
        ContainerMoveResult.locksUnavailable,
      _ => ContainerMoveResult.lockedNeedsSameContext,
    };
  }

  /// Runs [move] of [tabId] into [targetId] holding change reservations on
  /// the containers it leaves and joins: a deletion of either neither starts
  /// meanwhile nor lets the move start, and neither may be frozen or being
  /// frozen or resumed (D19, [ContainerMembershipGate]), nor have its data
  /// still being deleted past a clear's bound
  /// ([ContainerMembershipGate.holdClearing]). A move that reopens the
  /// tab does so inside them.
  ///
  /// [move] gets the container the tab is in, read under the reservations.
  /// The one reserved had to be read before them: if the tab left it
  /// meanwhile, the reservations are taken again for where it is now. One
  /// move at a time, and none during [whileNoTabMoves].
  Future<ContainerMoveResult> _whileMoving(
    String tabId,
    String? targetId,
    Future<ContainerMoveResult> Function(ContainerData? current) move,
  ) => _moves.synchronized(() => _whileMovingUnlocked(tabId, targetId, move));

  /// Runs [move], a change of container the user asked for, recording in its
  /// transaction which of the tabs [movingTabIds] lists it took to another
  /// container, of those whose open an earlier Dart run did not see through
  /// (`TabDao.recordingContainerChoices`): the move decides their container
  /// from now on, not the container their open named, in a later Dart run
  /// too. Reads nothing for other tabs, usually all of them
  /// ([PendingIsolationContexts.watchesMoves]).
  Future<T> _recordingChoices<T>(
    FutureOr<Iterable<String>> Function() movingTabIds,
    Future<T> Function() move,
  ) async {
    final pending = ref.read(pendingIsolationContextsProvider.notifier);
    if (!pending.watchesMoves()) return await move();
    final tabIds = await pending.watchedAmong(await movingTabIds());
    return await ref
        .read(tabDatabaseProvider)
        .tabDao
        .recordingContainerChoices(tabIds, move);
  }

  /// Files isolated tab [tabId], whose open native holds [contextId] for, in
  /// [containerId], the container that open named, with what the engine
  /// opened from it, unless the user chose its container since
  /// ([TabDao.fileInOpenedContainer]); a tab of another open, [boundaries],
  /// goes by that one. Not a move the user asked for, but
  /// held to what one is: one at a time with them, and refused while a
  /// container it takes tabs out of or into is being deleted or frozen. What
  /// the engine opened can be in another container than the tab, and the tab
  /// need not have a row any more, so every container the tabs are in is
  /// reserved, read again under the reservations.
  Future<OpenedContainerFiling> fileInOpenedContainer(
    String tabId,
    String contextId,
    String containerId, {
    Iterable<String> boundaries = const [],
  }) => _moves.synchronized(() async {
    final tabDao = ref.read(tabDatabaseProvider).tabDao;
    try {
      return await _whileContainersHold(
        () => tabDao.openedTabContainers(
          tabId,
          contextId,
          boundaries: boundaries,
        ),
        () => tabDao.fileInOpenedContainer(
          tabId,
          contextId,
          containerId,
          boundaries: boundaries,
        ),
        reserve: (sources) => [...sources, containerId],
      );
    } on ContainerBeingDeletedException {
      return OpenedContainerFiling.containerBeingDeleted;
    } on ContainerFrozenException {
      return OpenedContainerFiling.containerFrozen;
    }
  });

  /// Runs [body] under change reservations ([ContainerMembershipGate.whileChanging])
  /// on what [reserve] makes of the containers [containers] reads, which are
  /// read again under them: when they changed meanwhile, the reservations are
  /// taken again for the containers now. Throws the gate's refusals
  /// ([ContainerBeingDeletedException], [ContainerFrozenException], and with
  /// [refusedWhileClearing] [ContainerStorageClearingException]).
  Future<R> _whileContainersHold<R>(
    Future<Set<String?>> Function() containers,
    Future<R> Function() body, {
    required Iterable<String?> Function(Set<String?> reserved) reserve,
    bool refusedWhileClearing = false,
    Iterable<String?> contextIds = const [],
  }) async {
    final gate = ref.read(containerMembershipGateProvider.notifier);
    while (true) {
      final reserved = await containers();
      final done = await gate.whileChanging<({R value})?>(
        reserve(reserved),
        () async {
          if (!const SetEquality<String?>().equals(
            await containers(),
            reserved,
          )) {
            return null;
          }
          return (value: await body());
        },
        kind: ContainerChange.membership,
        refusedWhileClearing: refusedWhileClearing,
        contextIds: contextIds,
      );
      if (done != null) return done.value;
    }
  }

  Future<ContainerMoveResult> _whileMovingUnlocked(
    String tabId,
    String? targetId,
    Future<ContainerMoveResult> Function(ContainerData? current) move,
  ) async {
    final gate = ref.read(containerMembershipGateProvider.notifier);
    var source = await getTabContainerData(tabId);
    // The isolation group the tab runs in, which it keeps wherever it goes;
    // a container's own storage is checked by the container.
    final isolationContextId = await ref
        .read(tabDatabaseProvider)
        .tabDao
        .getTabIsolationContextId(tabId)
        .getSingleOrNull();
    try {
      while (true) {
        final reserved = source;
        final result = await gate.whileChanging(
          [reserved?.id, targetId],
          () async {
            source = await getTabContainerData(tabId);
            if (source?.id != reserved?.id) return null;
            return await move(source);
          },
          kind: ContainerChange.membership,
          refusedWhileClearing: true,
          contextIds: [isolationContextId],
        );
        if (result != null) return result;
      }
    } on ContainerBeingDeletedException {
      return ContainerMoveResult.containerBeingDeleted;
    } on ContainerFrozenException {
      return ContainerMoveResult.containerFrozen;
    } on ContainerStorageClearingException {
      return ContainerMoveResult.containerStorageClearing;
    }
  }

  Future<void> setPinned(String tabId, {required bool pinned}) {
    return ref
        .read(tabDatabaseProvider)
        .tabDao
        .setPinned(tabId, pinned: pinned);
  }

  /// "Keep awake" (D30): automatic sleep never unloads [tabId] while set.
  /// Manual sleep still does.
  Future<void> setSleepExempt(String tabId, {required bool exempt}) {
    return ref
        .read(tabDatabaseProvider)
        .tabDao
        .setSleepExempt(tabId, exempt: exempt);
  }

  /// Moves [movingTabIds] between [previousTabId] and [nextTabId]. A new
  /// parent ([parentChange]) takes them into its container, which is refused
  /// as a move is ([_whileReparenting]); the moving tabs are the subtree
  /// already.
  Future<ContainerMoveResult> reorderTabs({
    required List<String> movingTabIds,
    required String? previousTabId,
    required String? nextTabId,
    TabParentChange parentChange = const TabParentChange.unchanged(),
  }) async {
    Future<ContainerMoveResult> reorder() async {
      await ref
          .read(tabDatabaseProvider)
          .tabDao
          .reorderTabs(
            movingTabIds: movingTabIds,
            previousTabId: previousTabId,
            nextTabId: nextTabId,
            parentChange: parentChange,
          );
      return ContainerMoveResult.moved;
    }

    return switch (parentChange) {
      TabParentToSpecific(:final parentTabId) => await _whileReparenting(
        () => movingTabIds,
        parentTabId,
        reorder,
        refused: (refusal) => refusal,
      ),
      _ => await reorder(),
    };
  }

  /// Gives [tabId] the parent [newParentId], which takes it and its subtree
  /// into the parent's container. False when that is refused as a move is
  /// ([_whileReparenting]), or the parent does not fit ([TabDao.setTabParent]).
  Future<bool> setTabParent({
    required String tabId,
    required String? newParentId,
  }) {
    final tabDao = ref.read(tabDatabaseProvider).tabDao;
    return _whileReparenting(
      () => tabDao.containerSubtreeIds(tabId),
      newParentId,
      () => tabDao.setTabParent(tabId: tabId, newParentId: newParentId),
      refused: (_) => false,
    );
  }

  /// Runs [reparent], which gives a tab the parent [parentId] and takes
  /// [movingTabIds] into that parent's container with it, recording what it
  /// takes there ([_recordingChoices]). One at a time with moves ([_moves]).
  ///
  /// Taking them into another container, it holds change reservations on
  /// the containers they leave and the one they join, as a move does
  /// ([_whileMoving]): a deletion, freeze or Resume that read their tabs
  /// would act on a tab that left meanwhile, or miss one that joined. Each
  /// container is read again under them, and the reservations are taken
  /// again for where the tabs are now if one changed. Answers [refused] with
  /// why when one of them is being deleted, or is frozen or being frozen or
  /// resumed (D19). Within one container nothing joins or leaves it, a
  /// frozen one's included, and nothing is reserved.
  Future<T> _whileReparenting<T>(
    FutureOr<Iterable<String>> Function() movingTabIds,
    String? parentId,
    Future<T> Function() reparent, {
    required T Function(ContainerMoveResult refusal) refused,
  }) => _moves.synchronized(() async {
    final tabDao = ref.read(tabDatabaseProvider).tabDao;
    try {
      return await _whileContainersHold(
        () async => {
          for (final MapEntry(:value)
              in await tabDao.getTabsContainerId(await movingTabIds()).get())
            value,
          if (parentId != null)
            await tabDao.getTabContainerId(parentId).getSingleOrNull(),
        },
        () => _recordingChoices(movingTabIds, reparent),
        reserve: (reserved) => reserved.length > 1 ? reserved : const [],
        refusedWhileClearing: true,
        // The isolation groups they run in, which they keep.
        contextIds: [
          for (final tabId in await movingTabIds())
            await tabDao.getTabIsolationContextId(tabId).getSingleOrNull(),
        ],
      );
    } on ContainerBeingDeletedException {
      return refused(ContainerMoveResult.containerBeingDeleted);
    } on ContainerFrozenException {
      return refused(ContainerMoveResult.containerFrozen);
    } on ContainerStorageClearingException {
      return refused(ContainerMoveResult.containerStorageClearing);
    }
  });

  Future<bool> seedParentFromEngineState({
    required String childId,
    required String? parentId,
    required String? contextId,
  }) {
    return ref
        .read(tabDatabaseProvider)
        .tabDao
        .seedParentFromEngineState(
          childId: childId,
          parentId: parentId,
          contextId: contextId,
          childPlacement: ref
              .read(generalSettingsWithDefaultsProvider)
              .childTabPlacement,
        );
  }

  Future<bool> promoteChildToParent(String childId) {
    return ref.read(tabDatabaseProvider).tabDao.promoteChildToParent(childId);
  }

  Future<bool> moveTabAmongSiblings(
    String tabId, {
    required bool down,
    bool toEdge = false,
  }) {
    return ref
        .read(tabDatabaseProvider)
        .tabDao
        .moveTabAmongSiblings(tabId, down: down, toEdge: toEdge);
  }

  /// How many private tabs are open across every container.
  ///
  /// The same set `exitApp` closes on the way out, asked ahead of time so a
  /// confirmation can say what leaving costs instead of finding out afterwards.
  Future<int> countPrivateTabs() async {
    final tabIds = await ref
        .read(tabDatabaseProvider)
        .containerDao
        .getAllTabIds(includeRegular: false, includeIsolated: false)
        .get();

    return tabIds.length;
  }

  /// Closes every tab of the kinds asked for, keeping locked tabs.
  Future<CloseResult> closeAllTabs({
    bool includeRegular = true,
    bool includePrivate = true,
    bool includeIsolated = true,
  }) async {
    final tabIds = await ref
        .read(tabDatabaseProvider)
        .containerDao
        .getAllTabIds(
          includeRegular: includeRegular,
          includePrivate: includePrivate,
          includeIsolated: includeIsolated,
        )
        .get();

    return await _closeTabs(tabIds);
  }

  Future<CloseResult> _closeTabs(
    List<String> tabIds, {
    bool keepOffRecentlyClosed = false,
  }) async {
    if (tabIds.isEmpty) return CloseResult.none;
    return await ref
        .read(tabRepositoryProvider.notifier)
        .closeTabs(tabIds, keepOffRecentlyClosed: keepOffRecentlyClosed);
  }

  /// The container's tabs that count as locked (in the database, or after an
  /// unlock that did not finish), for refusing its deletion up front. The
  /// deletion checks again, natively too.
  Future<List<String>> lockedTabIdsInContainer(String containerId) async {
    final members = await getContainerTabIds(containerId);
    final dbLocked = await ref
        .read(tabDatabaseProvider)
        .tabDao
        .lockedTabIdsAmong(members);
    final unlockIncomplete = ref.read(unlockIncompleteTabsProvider).value;
    return [
      for (final id in members)
        if (dbLocked.contains(id) || unlockIncomplete.contains(id)) id,
    ];
  }

  /// The tabs [closeContainerTabs] would close, for confirming before it does.
  Future<List<String>> getContainerTabIds(
    String? containerId, {
    bool includeRegular = true,
    bool includePrivate = true,
    bool includeIsolated = true,
  }) {
    return ref
        .read(tabDatabaseProvider)
        .containerDao
        .getContainerTabIds(
          containerId,
          includeRegular: includeRegular,
          includePrivate: includePrivate,
          includeIsolated: includeIsolated,
        )
        .get();
  }

  /// Closes the container's tabs, keeping locked ones.
  /// [keepOffRecentlyClosed] as for [TabRepository.closeTab].
  Future<CloseResult> closeContainerTabs(
    String? containerId, {
    bool includeRegular = true,
    bool includePrivate = true,
    bool includeIsolated = true,
    bool keepOffRecentlyClosed = false,
  }) async {
    final tabIds = await getContainerTabIds(
      containerId,
      includeRegular: includeRegular,
      includePrivate: includePrivate,
      includeIsolated: includeIsolated,
    );

    return await _closeTabs(
      tabIds,
      keepOffRecentlyClosed: keepOffRecentlyClosed,
    );
  }

  /// Closes the container's tabs on [host], keeping locked ones.
  Future<CloseResult> closeAllTabsByHost(
    String? containerId,
    String host,
  ) async {
    final tabs = await getContainerTabsData(containerId);

    final filtered = tabs
        .where((tab) => tab.url?.host == host)
        .map((tab) => tab.id)
        .toList();

    return await _closeTabs(filtered);
  }

  Future<TabData?> getTabDataById(String tabId) {
    return ref
        .read(tabDatabaseProvider)
        .tabDao
        .getTabDataById(tabId)
        .getSingleOrNull();
  }

  Future<List<TabSummary>> getContainerTabsData(String? containerId) {
    return ref
        .read(tabDatabaseProvider)
        .containerDao
        .getContainerTabsData(containerId)
        .get();
  }

  Future<String?> getTabContainerId(String tabId) {
    return ref
        .read(tabDatabaseProvider)
        .tabDao
        .getTabContainerId(tabId)
        .getSingleOrNull();
  }

  Future<ContainerData?> getTabContainerData(String tabId) {
    return ref
        .read(tabDatabaseProvider)
        .tabDao
        .getTabContainerData(tabId)
        .getSingleOrNull();
  }

  /// The container a duplicate or clone of [tabId] goes into.
  ///
  /// The tab's own container, or — when the database lists the tab under none
  /// while the engine runs it in a container's cookie-store context — that
  /// container. A copy's cookies and route follow from this answer, so an
  /// empty lookup is not taken at its word while the tab itself says otherwise:
  /// for as long as [getTabContainerData] read null for every tab, that is how
  /// every copy of a tab in a proxied container opened in no container, on
  /// general cookies over the general route.
  ///
  /// Every place that duplicates or clones a tab asks this rather than
  /// [getTabContainerData], so no one of them can fall back on its own.
  Future<ContainerData?> getContainerForCopy(String tabId) async {
    final recorded = await getTabContainerData(tabId);
    if (recorded != null) return recorded;

    // A one-off read of the engine's state, never kept: the repository holds
    // no subscription to it.
    // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
    final tabState = ref.read(tabStateProvider(tabId));
    final contextId = tabState?.contextId;
    if (tabState == null ||
        !tabState.hasContentState ||
        contextId == null ||
        contextId.isEmpty) {
      return null;
    }

    // Contexts no container owns — the general one, isolation and private
    // contexts — find nothing here, which is the right answer for them.
    return await ref
        .read(tabDatabaseProvider)
        .containerDao
        .getContainerByContextualIdentity(contextId)
        .getSingleOrNull();
  }

  Future<Map<String, String?>> getTabsContainerId(Iterable<String> tabIds) {
    return ref
        .read(tabDatabaseProvider)
        .tabDao
        .getTabsContainerId(tabIds)
        .get()
        .then(Map.fromEntries);
  }

  Future<Map<String, String?>> getTabDescendants(String tabId) async {
    final results = await ref
        .read(tabDatabaseProvider)
        .definitionsDrift
        .unorderedTabDescendants(tabId: tabId)
        .get();

    return Map.fromEntries(
      results.map((pair) => MapEntry(pair.id, pair.parentId)),
    );
  }

  /// [getTabDescendants] stopped at the seed tab's container boundary.
  ///
  /// What the bulk-close actions operate on: they are offered from a
  /// container-scoped view whose counts exclude a child that was reopened in
  /// another container, so closing must exclude it too.
  Future<Map<String, String?>> getContainerTabDescendants(String tabId) async {
    final results = await ref
        .read(tabDatabaseProvider)
        .definitionsDrift
        .unorderedContainerTabDescendants(tabId: tabId)
        .get();

    return Map.fromEntries(
      results.map((pair) => MapEntry(pair.id, pair.parentId)),
    );
  }

  Future<List<String>> getFilteredTabIds(String? containerId) async {
    final db = ref.read(tabDatabaseProvider);
    final filterOptions = ref.read(effectiveTabViewFilterOptionsProvider);
    final tabStates = ref.read(tabStatesProvider);

    // Get all tab IDs in this container from DB
    final containerTabIds = await db.containerDao
        .getContainerTabIds(containerId)
        .get();

    // Only keep tabs that exist in the engine
    final candidateIds = containerTabIds
        .where((id) => tabStates.containsKey(id))
        .toList();

    if (candidateIds.isEmpty) return const [];

    if (!filterOptions.hasActiveFilter) return candidateIds;

    // Only fetch timestamps when date filtering is active
    final timestamps = filterOptions.effectiveDateRange != null
        ? Map.fromEntries(await db.tabDao.getTabTimestamps().get())
        : null;

    return candidateIds.where((id) {
      final state = tabStates[id];
      return filterOptions.matchesTab(state?.tabMode, timestamps?[id]);
    }).toList();
  }

  /// The automatic cleanup of unassigned tabs; locked tabs are kept (the
  /// query leaves them out, and the close would keep them anyway).
  Future<CloseResult> deleteUnassignedTabsOlderThan(DateTime threshold) async {
    final tabIds = await ref
        .read(tabDatabaseProvider)
        .tabDao
        .getUnassignedRegularTabsOlderThan(threshold);

    return await _closeTabs(tabIds);
  }

  @override
  void build() {}
}

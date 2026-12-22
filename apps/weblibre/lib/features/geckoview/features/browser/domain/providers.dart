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
import 'package:collection/collection.dart';
import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:nullability/nullability.dart';
import 'package:riverpod/riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:weblibre/core/providers/persisted_bool.dart';
import 'package:weblibre/core/sort_field.dart';
import 'package:weblibre/features/bangs/data/models/bang_data.dart';
import 'package:weblibre/features/bangs/data/models/bang_key.dart';
import 'package:weblibre/features/bangs/domain/repositories/data.dart';
import 'package:weblibre/features/geckoview/domain/entities/states/tab.dart';
import 'package:weblibre/features/geckoview/domain/providers/restore_complete.dart';
import 'package:weblibre/features/geckoview/domain/providers/selected_tab.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_list.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/entities/quick_tab_switcher_tab_group.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/entities/tab_list_scope.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/entities/tab_view_filter_options.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/controllers/tab_view_controllers.dart';
import 'package:weblibre/features/geckoview/features/history/domain/repositories/history.dart';
import 'package:weblibre/features/geckoview/features/search/domain/entities/tab_preview.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/definitions.drift.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/container_filter.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_entity.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/tab_summary.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/selected_container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/gecko_inference.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/tab_search.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/features/web_search/domain/controllers/sandbox_capture_controller.dart';

part 'providers.g.dart';

typedef TabStateWithContainer = (TabState, ContainerData?);

@Riverpod()
bool canManualTabReorder(Ref ref) {
  final filterOptions = ref.watch(effectiveTabViewFilterOptionsProvider);

  final hasActiveSearch = ref.watch(
    tabSearchRepositoryProvider(
      TabSearchPartition.preview,
    ).select((value) => (value.value?.query ?? '').isNotEmpty),
  );

  return !filterOptions.hasActiveFilter && !hasActiveSearch;
}

@Riverpod(keepAlive: true)
class SelectedBangTrigger extends _$SelectedBangTrigger {
  // ignore: document_ignores api decision
  // ignore: use_setters_to_change_properties
  void setTrigger(BangKey trigger) {
    state = trigger;
  }

  void clearTrigger() {
    state = null;
  }

  @override
  BangKey? build({String? domain}) {
    return null;
  }
}

@Riverpod()
class SelectedBangData extends _$SelectedBangData {
  @override
  BangData? build({String? domain}) {
    final repository = ref.watch(bangDataRepositoryProvider.notifier);
    final selectedBangTrigger = ref.watch(
      selectedBangTriggerProvider(domain: domain),
    );

    final subscription = repository.watchBang(selectedBangTrigger).listen((
      value,
    ) {
      if (ref.mounted) {
        state = value;
      }
    });

    ref.onDispose(() async {
      await subscription.cancel();
    });

    return null;
  }
}

@Riverpod()
EquatableValue<List<DefaultTabEntity>> containerTabEntities(
  Ref ref,
  ContainerFilter containerFilter,
) {
  final containerTabs = ref.watch(
    watchContainerTabIdsProvider(
      containerFilter,
    ).select((value) => value.value),
  );
  final tabList = ref.watch(tabListProvider);
  final orderKeys = ref.watch(
    watchTabOrderKeysProvider.select((value) => value.value),
  );

  final availableTabs =
      containerTabs?.where((tabId) => tabList.value.contains(tabId)).toList() ??
      [];

  switch (containerFilter) {
    case ContainerFilterById():
      return EquatableValue(
        availableTabs
            .map(
              (t) => DefaultTabEntity(
                tabId: t,
                orderKey: orderKeys?[t] ?? '',
                containerId: containerFilter.containerId,
              ),
            )
            .toList(),
      );
    case ContainerFilterDisabled():
      return ref.watch(
        watchTabsContainerIdProvider(EquatableValue(availableTabs)).select(
          (value) => EquatableValue(
            value.value?.entries
                    .map(
                      (e) => DefaultTabEntity(
                        tabId: e.key,
                        orderKey: orderKeys?[e.key] ?? '',
                        containerId: e.value,
                      ),
                    )
                    .toList() ??
                [],
          ),
        ),
      );
  }
}

@Riverpod()
EquatableValue<Map<String, TabState>> containerTabStates(
  Ref ref,
  ContainerFilter containerFilter,
) {
  final availableTabs = ref.watch(
    containerTabEntitiesProvider(containerFilter),
  );
  final tabStates = ref.watch(tabStatesProvider);

  return EquatableValue({
    for (final tabEntity in availableTabs.value)
      if (tabStates.containsKey(tabEntity.tabId))
        tabEntity.tabId: tabStates[tabEntity.tabId]!,
  });
}

/// Synthesizes a placeholder [TabState] from a cached DB row for tabs the
/// native session restore hasn't delivered yet. `TabIcon` falls back to the
/// URL-cached favicon when [TabState.icon] is null, so placeholder chips
/// still render with proper icons and titles.
TabState _placeholderTabState(TabSummary tab) {
  return TabState.$default(tab.id).copyWith(
    url: tab.url ?? TabState.defaultUrl,
    title: tab.title ?? '',
    parentId: tab.parentId,
    tabMode: TabMode.fromDbValue(
      tab.tabMode,
      isolationContextId: tab.isolationContextId,
    ),
  );
}

/// Whether [tab] may be shown as a pre-restore placeholder. Private tabs are
/// never session-restored, so their rows must not produce dangling chips.
bool _canShowAsPlaceholder(TabSummary tab) =>
    tab.tabMode != TabModeDbValue.private;

/// Ids of DB-cached tabs whose native state hasn't arrived yet. Empty once
/// the session restore completed (afterwards a missing native state means
/// the tab is gone, not pending).
@Riverpod()
EquatableValue<Set<String>> pendingRestoreTabIds(Ref ref) {
  final restoreComplete = ref.watch(browserRestoreCompleteProvider);
  if (restoreComplete) {
    return EquatableValue(const {});
  }

  final nativeTabIds = ref.watch(
    tabStatesProvider.select((states) => EquatableValue(states.keys.toSet())),
  );
  final dbTabs =
      ref.watch(watchTabsFifoProvider.select((value) => value.value)) ??
      const <TabSummary>[];

  return EquatableValue({
    for (final tab in dbTabs)
      if (_canShowAsPlaceholder(tab) && !nativeTabIds.value.contains(tab.id))
        tab.id,
  });
}

@Riverpod(keepAlive: true)
EquatableValue<List<TabStateWithContainer>> fifoTabStates(Ref ref) {
  final containerData = ref
      .watch(watchContainersWithCountProvider.select((value) => value.value))
      .mapNotNull(
        (value) => Map.fromEntries(value.map((c) => MapEntry(c.id, c))),
      );

  final sortedTabs = ref.watch(
    watchTabsFifoProvider.select((value) => value.value),
  );

  final tabStates = ref.watch(tabStatesProvider);
  final placeholdersActive = !ref.watch(browserRestoreCompleteProvider);

  TabState? stateFor(TabSummary tab) =>
      tabStates[tab.id] ??
      (placeholdersActive && _canShowAsPlaceholder(tab)
          ? _placeholderTabState(tab)
          : null);

  return EquatableValue([
    if (sortedTabs != null)
      for (final tab in sortedTabs)
        if (stateFor(tab) case final state?)
          (
            state,
            tab.containerId.mapNotNull(
              (containerId) => containerData?[containerId],
            ),
          ),
  ]);
}

@Riverpod()
EquatableValue<List<TabStateWithContainer>>
selectedContainerTabStatesWithContainer(Ref ref) {
  final containerId = ref.watch(selectedContainerProvider);
  return ref.watch(containerTabStatesWithContainerProvider(containerId));
}

/// The tabs of [containerId] (null for unassigned tabs) with their container
/// data, in the order every non-tray surface shares.
///
/// A family rather than a read of the selected container, so the accordion can
/// list the tabs of several expanded groups at once without selecting them.
@Riverpod()
EquatableValue<List<TabStateWithContainer>> containerTabStatesWithContainer(
  Ref ref,
  String? containerId,
) {
  final filter = ContainerFilterById(containerId: containerId);

  final containerData = ref
      .watch(watchContainersWithCountProvider.select((value) => value.value))
      .mapNotNull(
        (value) => Map.fromEntries(value.map((c) => MapEntry(c.id, c))),
      );

  final tabStates = ref.watch(tabStatesProvider);
  final placeholdersActive = !ref.watch(browserRestoreCompleteProvider);
  final selectedContainerTabsData = placeholdersActive
      ? ref.watch(
              watchContainerTabsDataProvider(
                filter.containerId,
              ).select((value) => value.value),
            ) ??
            const <TabSummary>[]
      : const <TabSummary>[];
  final sortedTabs = placeholdersActive
      ? [
          for (final tab in selectedContainerTabsData)
            DefaultTabEntity(
              tabId: tab.id,
              orderKey: tab.orderKey,
              containerId: tab.containerId,
            ),
        ]
      : ref.watch(containerTabEntitiesProvider(filter)).value;
  final tabDataById = placeholdersActive
      ? {for (final tab in selectedContainerTabsData) tab.id: tab}
      : const <String, TabSummary>{};

  TabState? stateForEntity(String tabId) {
    final state = tabStates[tabId];
    if (state != null) {
      return state;
    }
    final tabData = tabDataById[tabId];
    if (tabData != null && _canShowAsPlaceholder(tabData)) {
      return _placeholderTabState(tabData);
    }
    return null;
  }

  // The single order every non-tray surface shares. It already carries the tab
  // bar direction, hierarchy grouping and pinned-first handling, so none of
  // that is redone here — and because the presentation scope drops no rows,
  // every tab this switcher renders has an index in it.
  final orderedItems = ref
      .watch(
        visibleTabListItemsProvider(
          containerId: filter.containerId,
          scope: TabListScope.presentation,
        ),
      )
      .value;

  final groupedOrder = {
    for (var i = 0; i < orderedItems.length; i++) orderedItems[i].tabId: i,
  };
  final orderKeyById = {
    for (final tabEntity in sortedTabs) tabEntity.tabId: tabEntity.orderKey,
  };

  var items = [
    for (final tabEntity in sortedTabs)
      if (stateForEntity(tabEntity.tabId) case final state?)
        (
          state,
          tabEntity.containerId.mapNotNull(
            (containerId) => containerData?[containerId],
          ),
        ),
  ];

  items.sort((a, b) {
    final aIndex = groupedOrder[a.$1.id];
    final bIndex = groupedOrder[b.$1.id];
    if (aIndex != null && bIndex != null) {
      return aIndex.compareTo(bIndex);
    }
    if (aIndex != null) return -1;
    if (bIndex != null) return 1;

    return (orderKeyById[a.$1.id] ?? '').compareTo(orderKeyById[b.$1.id] ?? '');
  });

  // Flat pinned-first, for the pre-restore window only: until the engine
  // reports its tab list the shared order is empty, so every chip here is a
  // placeholder ordered by `order_key` alone and would otherwise show pinned
  // tabs out of place until restore completes. Once the shared order exists it
  // has already partitioned them, and re-partitioning a partitioned list is a
  // no-op — so this can never pull the switcher away from it.
  final pinnedTabIds = ref.watch(
    watchPinnedTabIdsProvider.select(
      (value) => value.value ?? const <String>{},
    ),
  );
  final sortPinnedFirst = ref.watch(
    tabViewFilterControllerProvider.select((v) => v.sortPinnedFirst),
  );
  if (sortPinnedFirst && pinnedTabIds.isNotEmpty) {
    final pinned = items.where((i) => pinnedTabIds.contains(i.$1.id)).toList();
    final unpinned = items
        .where((i) => !pinnedTabIds.contains(i.$1.id))
        .toList();
    items = [...pinned, ...unpinned];
  }

  return EquatableValue(items);
}

/// The selected container's tab trees, one per root tab, in the order the
/// tab bar draws the roots. Backs [TabBarStackingMode.tabGroups].
///
/// A group is exactly what the tab view draws as one tree: it comes from the
/// same presentation-scope grouping, so a tab's group never disagrees with
/// where the tree puts it. Tabs the tree does not know (restore placeholders,
/// before the engine reports its tab list) become groups of one after the
/// rest, so the row never drops a tab the container tabs row would show.
@Riverpod()
EquatableValue<List<QuickTabSwitcherTabGroup>> selectedContainerTabGroups(
  Ref ref,
) {
  final containerId = ref.watch(selectedContainerProvider);
  final tabStates = ref
      .watch(containerTabStatesWithContainerProvider(containerId))
      .value;
  final treeItems = ref
      .watch(
        groupedTabListItemsProvider(
          containerId: containerId,
          scope: TabListScope.presentation,
        ),
      )
      .value;
  final timestamps =
      ref.watch(watchTabTimestampsProvider.select((value) => value.value)) ??
      const <String, DateTime>{};

  final knownTabIds = {for (final (state, _) in tabStates) state.id};

  // A tree lists its root before any of the root's descendants.
  final membersByRoot = <String, List<String>>{};
  for (final item in treeItems) {
    if (!knownTabIds.contains(item.tabId)) continue;
    final rootId = switch (item) {
      TabListChildItem(:final rootId) => rootId,
      _ => item.tabId,
    };
    membersByRoot.putIfAbsent(rootId, () => []).add(item.tabId);
  }

  final grouped = {for (final ids in membersByRoot.values) ...ids};
  for (final (state, _) in tabStates) {
    if (!grouped.contains(state.id)) {
      membersByRoot[state.id] = [state.id];
    }
  }

  final epoch = DateTime.fromMillisecondsSinceEpoch(0);
  return EquatableValue([
    for (final ids in membersByRoot.values)
      QuickTabSwitcherTabGroup(
        rootId: ids.first,
        tabIds: ids,
        lastUsedTabId: maxBy(ids, (id) => timestamps[id] ?? epoch)!,
      ),
  ]);
}

@Riverpod()
EquatableValue<List<TabStateWithContainer>> quickTabSwitcherTabStates(
  Ref ref,
  QuickTabSwitcherMode mode,
) {
  final selectedTabId = ref.watch(selectedTabProvider);

  final tabStates = switch (mode) {
    QuickTabSwitcherMode.lastUsedTabs => ref.watch(fifoTabStatesProvider).value,
    QuickTabSwitcherMode.containerTabs ||
    QuickTabSwitcherMode.tabGroups ||
    QuickTabSwitcherMode.activeTabGroup =>
      ref.watch(selectedContainerTabStatesWithContainerProvider).value,
  };

  if (mode
      case QuickTabSwitcherMode.tabGroups ||
          QuickTabSwitcherMode.activeTabGroup) {
    final groups = ref.watch(selectedContainerTabGroupsProvider).value;
    final stateById = {for (final state in tabStates) state.$1.id: state};

    final List<String> tabIds;
    if (mode == QuickTabSwitcherMode.tabGroups) {
      tabIds = [for (final group in groups) group.rootId];
    } else {
      // Only a real group gets the second row: the selected tab alone would
      // just repeat its own chip in the row below.
      final activeGroup = groups.firstWhereOrNull(
        (group) => group.tabIds.contains(selectedTabId),
      );
      tabIds = (activeGroup != null && activeGroup.isGroup)
          ? activeGroup.tabIds
          : const [];
    }

    return EquatableValue([for (final id in tabIds) ?stateById[id]]);
  }

  final pinnedTabIds = ref.watch(
    watchPinnedTabIdsProvider.select(
      (value) => value.value ?? const <String>{},
    ),
  );
  final sortPinnedFirst = ref.watch(
    tabViewFilterControllerProvider.select((v) => v.sortPinnedFirst),
  );

  return EquatableValue(switch (mode) {
    QuickTabSwitcherMode.lastUsedTabs => () {
      final filtered = tabStates
          .where((state) => state.$1.id != selectedTabId)
          .toList();
      // Always show MRU-first regardless of tabBarDirection.
      if (sortPinnedFirst && pinnedTabIds.isNotEmpty) {
        final pinned = filtered
            .where((s) => pinnedTabIds.contains(s.$1.id))
            .toList();
        final unpinned = filtered
            .where((s) => !pinnedTabIds.contains(s.$1.id))
            .toList();
        return [...pinned, ...unpinned];
      }
      return filtered;
    }(),
    _ => tabStates,
  });
}

@Riverpod()
Future<List<VisitInfo>> quickTabSwitcherHistorySuggestions(
  Ref ref,
  QuickTabSwitcherMode mode,
) async {
  final showHistorySuggestions = ref.watch(
    generalSettingsWithDefaultsProvider.select(
      (settings) => settings.quickTabSwitcherShowHistorySuggestions,
    ),
  );

  if (!showHistorySuggestions) {
    return [];
  }

  final hasTabStates = ref.watch(
    quickTabSwitcherTabStatesProvider(
      mode,
    ).select((value) => value.value.isNotEmpty),
  );
  if (hasTabStates) {
    return [];
  }

  return await ref
      .read(historyRepositoryProvider.notifier)
      .getVisitsPaginated(count: 25);
}

/// Whether a single switcher row of [mode] has anything to render
/// (open tabs, or history suggestions as fallback).
///
/// [enableHistoryFallback] mirrors the flag of the same name on the rendered
/// switcher row: a row that draws no history chips must not be counted as
/// occupied because history exists, or it reserves a slot it then leaves
/// blank (#628).
@Riverpod()
AsyncValue<bool> quickTabSwitcherRowHasResults(
  Ref ref,
  QuickTabSwitcherMode mode, {
  bool enableHistoryFallback = true,
}) {
  final hasResults = ref.watch(
    quickTabSwitcherTabStatesProvider(
      mode,
    ).select((value) => value.value.isNotEmpty),
  );

  if (hasResults) {
    return const AsyncValue.data(true);
  }

  if (!enableHistoryFallback) {
    return const AsyncValue.data(false);
  }

  return ref
      .watch(quickTabSwitcherHistorySuggestionsProvider(mode))
      .whenData((visits) => visits.isNotEmpty);
}

/// Which of the two rows the two-level switcher bar actually renders.
///
/// Each row is decided on its own, so a row with nothing in it is not drawn
/// and costs no height, instead of reserving a blank 48px slot (#628). The
/// bar reads this to build its rows and [quickTabSwitcherRowCount] to reserve
/// their height, so the two cannot disagree about how tall the bar is.
///
/// The container row is rendered with `enableHistoryFallback: false`, so its
/// occupancy ignores history suggestions; the recently-used row below it
/// carries them.
@Riverpod()
AsyncValue<({bool containerRow, bool mruRow})> twoLevelQuickTabSwitcherRows(
  Ref ref,
) {
  final containerRow = ref.watch(
    quickTabSwitcherRowHasResultsProvider(
      QuickTabSwitcherMode.containerTabs,
      enableHistoryFallback: false,
    ),
  );
  final mruRow = ref.watch(
    quickTabSwitcherRowHasResultsProvider(
      QuickTabSwitcherMode.lastUsedTabs,
    ).select((value) => value.value),
  );

  return containerRow.whenData(
    (hasContainerTabs) =>
        (containerRow: hasContainerTabs, mruRow: mruRow ?? false),
  );
}

/// Which of its two rows the tab groups switcher bar renders: the row of
/// groups, and the tabs of the selected tab's group.
///
/// Serves the bar and [quickTabSwitcherRowCount] alike, for the reason given
/// on [twoLevelQuickTabSwitcherRows]. The group row falls back to history
/// suggestions in an empty container, as the container tabs row does; the
/// active group row never shows them.
@Riverpod()
AsyncValue<({bool groupRow, bool activeGroupRow})>
tabGroupsQuickTabSwitcherRows(Ref ref) {
  final groupRow = ref.watch(
    quickTabSwitcherRowHasResultsProvider(QuickTabSwitcherMode.tabGroups),
  );
  final activeGroupRow = ref.watch(
    quickTabSwitcherRowHasResultsProvider(
      QuickTabSwitcherMode.activeTabGroup,
      enableHistoryFallback: false,
    ).select((value) => value.value),
  );

  return groupRow.whenData(
    (hasGroups) =>
        (groupRow: hasGroups, activeGroupRow: activeGroupRow ?? false),
  );
}

/// [quickTabSwitcherHistorySuggestions] for a bar that falls back to them
/// ([enabled]); none for one that never does, without querying history.
@Riverpod()
AsyncValue<List<VisitInfo>> quickTabSwitcherHistoryFallback(
  Ref ref,
  QuickTabSwitcherMode mode, {
  required bool enabled,
}) {
  if (!enabled) return const AsyncData([]);
  return ref.watch(quickTabSwitcherHistorySuggestionsProvider(mode));
}

/// The selected container's tab groups by root tab, for a bar in [mode]:
/// only the tab groups row lists groups, every other bar gets none.
@Riverpod()
EquatableValue<Map<String, QuickTabSwitcherTabGroup>>
quickTabSwitcherTabGroupsByRoot(Ref ref, QuickTabSwitcherMode mode) {
  if (mode != QuickTabSwitcherMode.tabGroups) return EquatableValue(const {});
  final groups = ref.watch(selectedContainerTabGroupsProvider).value;
  return EquatableValue({for (final group in groups) group.rootId: group});
}

/// The rows a stacked tab bar draws beyond its tab list: those of
/// [twoLevelQuickTabSwitcherRows] in [TabBarStackingMode.twoLevel], those of
/// [tabGroupsQuickTabSwitcherRows] in [TabBarStackingMode.tabGroups], none
/// otherwise. Only the rows of the stacking mode in use are watched.
@Riverpod()
({
  bool twoLevelContainerRow,
  bool twoLevelMruRow,
  bool tabGroupRow,
  bool activeTabGroupRow,
})
stackedQuickTabSwitcherRows(Ref ref) {
  const none = (
    twoLevelContainerRow: false,
    twoLevelMruRow: false,
    tabGroupRow: false,
    activeTabGroupRow: false,
  );

  final stackingMode = ref.watch(effectiveTabBarStackingModeProvider);
  switch (stackingMode) {
    case TabBarStackingMode.twoLevel:
      final rows = ref.watch(
        twoLevelQuickTabSwitcherRowsProvider.select((value) => value.value),
      );
      return (
        twoLevelContainerRow: rows?.containerRow ?? false,
        twoLevelMruRow: rows?.mruRow ?? false,
        tabGroupRow: false,
        activeTabGroupRow: false,
      );
    case TabBarStackingMode.tabGroups:
      final rows = ref.watch(
        tabGroupsQuickTabSwitcherRowsProvider.select((value) => value.value),
      );
      return (
        twoLevelContainerRow: false,
        twoLevelMruRow: false,
        tabGroupRow: rows?.groupRow ?? false,
        activeTabGroupRow: rows?.activeGroupRow ?? false,
      );
    case TabBarStackingMode.disabled ||
        TabBarStackingMode.lastUsedTabs ||
        TabBarStackingMode.containerTabs ||
        TabBarStackingMode.accordion:
      return none;
  }
}

/// [containers] (in manual order) reordered for
/// [GeneralSettings.quickTabSwitcherContainersByRecentUse]: pinned containers
/// first, keeping their manual order, then the others by [lastUsed], most
/// recent first. Containers missing from [lastUsed] (no tabs) come last, in
/// manual order, as do ties.
List<T> orderContainersByRecentUse<T extends ContainerData>(
  List<T> containers,
  Map<String, DateTime> lastUsed,
) {
  final ordered = [...containers];
  // Stable, so every tie keeps the manual order it came in.
  mergeSort(
    ordered,
    compare: (a, b) {
      if (a.isPinned || b.isPinned) {
        return a.isPinned == b.isPinned ? 0 : (a.isPinned ? -1 : 1);
      }

      final aUsed = lastUsed[a.id];
      final bUsed = lastUsed[b.id];
      if (aUsed == null || bUsed == null) {
        return aUsed == bUsed ? 0 : (aUsed == null ? 1 : -1);
      }

      return bUsed.compareTo(aUsed);
    },
  );
  return ordered;
}

/// The containers the accordion shows as group headers, in display order.
/// Null until they have loaded.
///
/// Only the accordion follows
/// [GeneralSettings.quickTabSwitcherContainersByRecentUse] (#675). The swipe
/// and gesture orders, the container list and the pickers keep the manual
/// order: a cross-container swipe order sorted by use would move each
/// container to the front as it is reached, reshuffling the sequence mid-swipe.
@Riverpod()
EquatableValue<List<ContainerDataWithCount>>? accordionContainers(Ref ref) {
  final byRecentUse = ref.watch(
    generalSettingsWithDefaultsProvider.select(
      (settings) => settings.quickTabSwitcherContainersByRecentUse,
    ),
  );
  final containers = ref.watch(
    watchContainersWithCountProvider.select((value) => value.value),
  );
  if (!byRecentUse) {
    return containers.mapNotNull(EquatableValue.new);
  }

  // Watched before the containers are checked, so both queries load at once
  // rather than one after the other.
  final lastUsed = ref.watch(watchContainerLastUsedProvider);
  if (containers == null) {
    return null;
  }

  if (lastUsed.value case final lastUsed?) {
    return EquatableValue(orderContainersByRecentUse(containers, lastUsed));
  }

  // The first wait for the timestamps shows no headers rather than the manual
  // order, which would reshuffle a frame later. A failed read must not hide
  // the containers, though.
  return lastUsed.hasError ? EquatableValue(containers) : null;
}

/// Number of 48px rows the quick tab switcher bar currently occupies.
/// 0 hides the bar; feeds the toolbar height / GeckoView viewport math.
@Riverpod()
AsyncValue<int> quickTabSwitcherRowCount(Ref ref) {
  final stackingMode = ref.watch(effectiveTabBarStackingModeProvider);

  switch (stackingMode) {
    case TabBarStackingMode.disabled:
      return const AsyncValue.data(0);
    case TabBarStackingMode.lastUsedTabs:
      return ref
          .watch(
            quickTabSwitcherRowHasResultsProvider(
              QuickTabSwitcherMode.lastUsedTabs,
            ),
          )
          .whenData((hasResults) => hasResults ? 1 : 0);
    case TabBarStackingMode.containerTabs:
      return ref
          .watch(
            quickTabSwitcherRowHasResultsProvider(
              QuickTabSwitcherMode.containerTabs,
            ),
          )
          .whenData((hasResults) => hasResults ? 1 : 0);
    case TabBarStackingMode.accordion:
      final hasContainers = ref.watch(
        watchContainersWithCountProvider.select(
          (value) => value.value?.isNotEmpty ?? false,
        ),
      );
      if (hasContainers) {
        return const AsyncValue.data(1);
      }
      return ref
          .watch(
            quickTabSwitcherRowHasResultsProvider(
              QuickTabSwitcherMode.containerTabs,
            ),
          )
          .whenData((hasResults) => hasResults ? 1 : 0);
    case TabBarStackingMode.twoLevel:
      return ref
          .watch(twoLevelQuickTabSwitcherRowsProvider)
          .whenData(
            (rows) => (rows.containerRow ? 1 : 0) + (rows.mruRow ? 1 : 0),
          );
    case TabBarStackingMode.tabGroups:
      return ref
          .watch(tabGroupsQuickTabSwitcherRowsProvider)
          .whenData(
            (rows) => (rows.groupRow ? 1 : 0) + (rows.activeGroupRow ? 1 : 0),
          );
  }
}

@Riverpod()
EquatableValue<List<TabEntity>> suggestedTabEntities(
  Ref ref,
  String? containerId,
) {
  final enableAiFeatures = ref.watch(
    generalSettingsWithDefaultsProvider.select(
      (settings) => settings.containerSuggestionsActive,
    ),
  );
  // The tab tray's own suggestions toggle.
  final tabSuggestionsEnabled = ref.watch(
    persistedBoolProvider(PersistedBoolKey.tabSuggestions),
  );

  if (!enableAiFeatures || !tabSuggestionsEnabled) {
    return EquatableValue([]);
  }

  final excludedTabIds = ref.watch(
    watchContainerTabIdsProvider(
      // ignore: provider_parameters
      ContainerFilterById(containerId: containerId),
    ).select((value) => EquatableValue(value.value)),
  );

  final orderKeys = ref.watch(
    watchTabOrderKeysProvider.select((value) => value.value),
  );

  final suggestions = ref.watch(
    containerTabSuggestionsProvider(containerId).select(
      (value) => EquatableValue(
        value.value.mapNotNull(
              (result) => result
                  .whereNot(
                    (tabId) => excludedTabIds.value?.contains(tabId) ?? false,
                  )
                  .map(
                    (tabId) => DefaultTabEntity(
                      tabId: tabId,
                      orderKey: orderKeys?[tabId] ?? '',
                      containerId: containerId,
                    ),
                  )
                  .toList(),
            ) ??
            const [],
      ),
    ),
  );

  return suggestions;
}

List<TabEntity> _applyTabFiltersAndSort(
  List<TabEntity> entities,
  TabViewFilterOptions filterOptions,
  Map<String, TabState> tabStates,
  Set<String> pinnedTabIds,
  Map<String, DateTime>? tabTimestamps,
) {
  final sortField = filterOptions.sortType.sortField;
  final filteredRows = <_TabFilterRow>[];
  var hasPinned = false;

  for (final entity in entities) {
    final tabState = tabStates[entity.tabId];
    final timestamp = tabTimestamps?[entity.tabId];

    if (!filterOptions.matchesTab(tabState?.tabMode, timestamp)) {
      continue;
    }

    final isPinned = pinnedTabIds.contains(entity.tabId);
    hasPinned = hasPinned || isPinned;

    filteredRows.add(
      _TabFilterRow(
        entity: entity,
        isPinned: isPinned,
        titleKey:
            sortField == SortField.titleAsc || sortField == SortField.titleDesc
            ? (tabState?.titleOrAuthority ?? '').toLowerCase()
            : null,
        urlKey: sortField == SortField.urlAsc || sortField == SortField.urlDesc
            ? (tabState?.url.toString() ?? '')
            : null,
        dateKey:
            sortField == SortField.dateAsc || sortField == SortField.dateDesc
            ? (timestamp ?? DateTime(0))
            : null,
      ),
    );
  }

  if (sortField != null) {
    filteredRows.sort((a, b) {
      if (filterOptions.sortPinnedFirst && a.isPinned != b.isPinned) {
        return b.isPinned ? 1 : -1;
      }

      final cmp = switch (sortField) {
        SortField.titleAsc => a.titleKey!.compareTo(b.titleKey!),
        SortField.titleDesc => b.titleKey!.compareTo(a.titleKey!),
        SortField.urlAsc => a.urlKey!.compareTo(b.urlKey!),
        SortField.urlDesc => b.urlKey!.compareTo(a.urlKey!),
        SortField.dateAsc => a.dateKey!.compareTo(b.dateKey!),
        SortField.dateDesc => b.dateKey!.compareTo(a.dateKey!),
      };

      if (cmp == 0) return a.entity.orderKey.compareTo(b.entity.orderKey);

      return cmp;
    });

    return filteredRows.map((row) => row.entity).toList();
  }

  if (!hasPinned || !filterOptions.sortPinnedFirst) {
    return filteredRows.map((row) => row.entity).toList();
  }

  final pinned = <TabEntity>[];
  final unpinned = <TabEntity>[];
  for (final row in filteredRows) {
    if (row.isPinned) {
      pinned.add(row.entity);
    } else {
      unpinned.add(row.entity);
    }
  }

  return [...pinned, ...unpinned];
}

class _TabFilterRow {
  final TabEntity entity;
  final bool isPinned;
  final String? titleKey;
  final String? urlKey;
  final DateTime? dateKey;

  const _TabFilterRow({
    required this.entity,
    required this.isPinned,
    required this.titleKey,
    required this.urlKey,
    required this.dateKey,
  });
}

@Riverpod()
EquatableValue<List<TabEntity>> seamlessFilteredTabEntities(
  Ref ref, {
  required TabSearchPartition searchPartition,
  required ContainerFilter containerFilter,
  required bool groupTrees,
}) {
  final orderKeys = ref.watch(
    watchTabOrderKeysProvider.select((value) => value.value),
  );

  final tabSearchResults = ref
      .watch(
        tabSearchRepositoryProvider(searchPartition).select(
          (value) => EquatableValue(
            value.value.mapNotNull(
              (result) => result.results
                  .map(
                    (tab) => SearchResultTabEntity(
                      tabId: tab.id,
                      orderKey: orderKeys?[tab.id] ?? '',
                      containerId: tab.containerId,
                      searchQuery: result.query,
                    ),
                  )
                  .toList(),
            ),
          ),
        ),
      )
      .value;

  final availableTabs = ref.watch(
    containerTabEntitiesProvider(containerFilter),
  );

  // Tree mode: no filtering/sorting, return as-is
  if (groupTrees && tabSearchResults == null) {
    final trees = ref.watch(
      watchTabTreesProvider(containerFilter).select(
        (value) => EquatableValue(
          value.value?.map((tree) {
                // Find the container ID for the latest tab
                final containerForTab = availableTabs.value
                    .where((t) => t.tabId == tree.latestTabId)
                    .firstOrNull
                    ?.containerId;

                return TabTreeEntity(
                  tabId: tree.latestTabId,
                  orderKey: orderKeys?[tree.latestTabId] ?? '',
                  containerId: containerForTab,
                  rootId: tree.rootTabId,
                  totalTabs: tree.totalTabs,
                );
              }).toList() ??
              [],
        ),
      ),
    );

    return EquatableValue(
      trees.value
          .where(
            (tree) => availableTabs.value.any(
              (available) => available.tabId == tree.tabId,
            ),
          )
          .toList(),
    );
  }

  final tabStates = ref.watch(tabStatesProvider);

  final filterOptions = ref.watch(effectiveTabViewFilterOptionsProvider);

  final pinnedTabIds = ref.watch(
    watchPinnedTabIdsProvider.select(
      (value) => value.value ?? const <String>{},
    ),
  );

  // Only pull timestamps from DB when date filtering/sorting is active
  final needsTimestamps =
      filterOptions.effectiveDateRange != null ||
      filterOptions.sortType.sortField == SortField.dateAsc ||
      filterOptions.sortType.sortField == SortField.dateDesc;
  final tabTimestamps = needsTimestamps
      ? ref.watch(watchTabTimestampsProvider.select((value) => value.value))
      : null;

  final tabListDirection = ref.watch(
    generalSettingsWithDefaultsProvider.select((s) => s.tabListDirection),
  );

  // Root tabs are always inserted with a trailing LexoRank key, so the
  // database order (ascending order_key) is oldest-first. Flip to
  // newest-first when the user selects that direction.
  List<TabEntity> applyDirection(List<TabEntity> entities) {
    return tabListDirection == TabDirection.newestFirst
        ? entities.reversed.toList()
        : entities;
  }

  if (tabSearchResults == null) {
    if (filterOptions.hasActiveFilter || pinnedTabIds.isNotEmpty) {
      return EquatableValue(
        _applyTabFiltersAndSort(
          applyDirection(availableTabs.value),
          filterOptions,
          tabStates,
          pinnedTabIds,
          tabTimestamps,
        ),
      );
    }

    return EquatableValue(applyDirection(availableTabs.value));
  }

  final searchFiltered = tabSearchResults
      .where(
        (tab) => availableTabs.value.any(
          (available) => available.tabId == tab.tabId,
        ),
      )
      .toList();

  if (filterOptions.hasActiveFilter || pinnedTabIds.isNotEmpty) {
    return EquatableValue(
      _applyTabFiltersAndSort(
        searchFiltered,
        filterOptions,
        tabStates,
        pinnedTabIds,
        tabTimestamps,
      ),
    );
  }

  return EquatableValue(searchFiltered);
  // Search results retain the search-relevance ordering — no direction flip.
}

@Riverpod()
EquatableValue<List<TabPreview>> filteredTabPreviews(
  Ref ref,
  TabSearchPartition searchPartition,
  ContainerFilter containerFilter,
) {
  // The record compares field by field: the results are wrapped so an equal
  // search does not count as a change.
  final tabSearchResults = ref.watch(
    tabSearchRepositoryProvider(searchPartition).select(
      (value) => value.value.mapNotNull(
        (search) =>
            (query: search.query, results: EquatableValue(search.results)),
      ),
    ),
  );

  final availableTabStates = ref.watch(
    containerTabStatesProvider(containerFilter),
  );

  if (tabSearchResults == null) {
    return EquatableValue([]);
  }

  final sandboxSourceUris = ref.watch(sandboxSourceUrisProvider).value;

  return EquatableValue(
    tabSearchResults.results.value
        .where((tab) => availableTabStates.value.containsKey(tab.id))
        .map((tab) {
          final tabState = availableTabStates.value[tab.id]!;
          final sandboxSourceUri = sandboxSourceUris[tab.id];

          return TabPreview(
            id: tab.id,
            containerId: tab.containerId,
            title: tab.title ?? tabState.title,
            icon: tabState.icon,
            url: sandboxSourceUri ?? tab.cleanUrl ?? tabState.url,
            highlightedUrl: sandboxSourceUri?.toString() ?? tab.url,
            extractedContent: tab.extractedContent,
            fullContent: tab.fullContent,
            sourceSearchQuery: tabSearchResults.query,
          );
        })
        .whereType<TabPreview>()
        .toList(),
  );
}

/// Grouped flat-list rendering shared by every surface that lays tabs out in
/// one ordered sequence.
///
/// Parent rows always render before their descendants. [TabDirection]
/// applies both to root group ordering and to sibling ordering below each
/// parent, so parent-child pairs stay together while child order still follows
/// the configured direction.
///
/// [scope] decides which of the tray's controls take part and which direction
/// setting applies — see [TabListScope]. Both scopes run the same grouping,
/// so a tab's place relative to its parent never depends on who is asking.
///
/// Returns `null` when the input data is not yet available (loading).
@Riverpod()
EquatableValue<List<TabListItemEntity>> groupedTabListItems(
  Ref ref, {
  required String? containerId,
  required TabListScope scope,
}) {
  final tabsWithRoot = ref.watch(
    watchTabsWithRootAndDepthProvider(
      containerId,
    ).select((value) => value.value),
  );
  if (tabsWithRoot == null) {
    return EquatableValue(const []);
  }

  final tabList = ref.watch(tabListProvider);
  // Narrow projection instead of the whole `Map<String, TabState>`: this
  // provider does a graph walk plus several sorts, and it feeds the always
  // visible quick tab switcher's depth map. It only reads the tab mode (for
  // filtering) and the title/url (for sorting) — none of which change more
  // often than once per navigation.
  final tabSortKeys = ref.watch(tabSortKeysProvider).value;
  // Reduced before it is compared, so the presentation scope does not rebuild
  // when the user changes a tray control that cannot affect it.
  final filterOptions = ref.watch(
    effectiveTabViewFilterOptionsProvider.select(
      (options) => scope.isTray ? options : options.toPresentationScope(),
    ),
  );
  final pinnedTabIds = ref.watch(
    watchPinnedTabIdsProvider.select(
      (value) => value.value ?? const <String>{},
    ),
  );
  final direction = ref.watch(
    generalSettingsWithDefaultsProvider.select(
      (s) => scope.isTray ? s.tabListDirection : s.tabBarDirection,
    ),
  );
  // Collapsing is a gesture on the tray's group rows: outside the tray, or in
  // it with the hierarchy off, there is nothing to expand a hidden row back
  // open with, so folded descendants would be unreachable rather than merely
  // tucked away.
  final collapsedGroups =
      scope.isTray && ref.watch(effectiveShowHierarchicalTabsProvider)
      ? ref.watch(collapsedGroupsProvider)
      : const <String>{};

  final needsTimestamps =
      filterOptions.effectiveDateRange != null ||
      filterOptions.sortType.sortField == SortField.dateAsc ||
      filterOptions.sortType.sortField == SortField.dateDesc;
  final tabTimestamps = needsTimestamps
      ? ref.watch(watchTabTimestampsProvider.select((value) => value.value))
      : null;

  // Index every row from the CTE — we need the full graph to walk ancestor
  // chains even when intermediate ancestors fail the filter.
  final byId = {for (final row in tabsWithRoot) row.id: row};

  // Filter to tabs that exist in the engine session list and pass the
  // tab-type / date-range filter. Filtering is applied to *individual* tabs.
  final available = tabsWithRoot
      .where((row) => tabList.value.contains(row.id))
      .where(
        (row) => filterOptions.matchesTab(
          tabSortKeys[row.id]?.tabMode,
          tabTimestamps?[row.id],
        ),
      )
      .toList();

  if (available.isEmpty) {
    return EquatableValue(const []);
  }

  final visibleIds = {for (final row in available) row.id};

  // Map every visible row to the closest visible ancestor (its effective
  // root). When the original root is filtered out we walk up the chain via
  // parent_id until we either find a visible ancestor or fall off the top —
  // in the latter case the row becomes its own root. This keeps subtrees
  // grouped under whichever ancestor remains visible.
  String effectiveRootFor(TabsWithRootAndDepthResult row) {
    var effectiveRoot = row;
    var current = row;
    while (true) {
      final parentId = current.parentId;
      if (parentId == null) return effectiveRoot.id;
      final parent = byId[parentId];
      if (parent == null) return effectiveRoot.id;
      if (visibleIds.contains(parent.id)) {
        // Climb to the topmost visible ancestor so siblings collapse into a
        // single group rather than fragmenting.
        effectiveRoot = parent;
        current = parent;
        continue;
      }
      // Skip filtered-out ancestor and keep climbing.
      current = parent;
    }
  }

  // Recompute depth relative to the effective root (so indentation stays
  // sensible after filtered-out ancestors collapse out).
  int depthFromRoot(TabsWithRootAndDepthResult row, String rootId) {
    var depth = 0;
    var current = row;
    while (current.id != rootId) {
      final parentId = current.parentId;
      if (parentId == null) return depth;
      final parent = byId[parentId];
      if (parent == null) return depth;
      if (visibleIds.contains(parent.id)) {
        depth++;
      }
      current = parent;
    }
    return depth;
  }

  final byRoot = <String, List<_GroupedRow>>{};
  for (final row in available) {
    final rootId = effectiveRootFor(row);
    byRoot
        .putIfAbsent(rootId, () => [])
        .add(_GroupedRow(row: row, depth: depthFromRoot(row, rootId)));
  }

  // Build a list of group records to sort across.
  final sortField = filterOptions.sortType.sortField;
  final groupRecords = <_TabGroupRecord>[];
  for (final entry in byRoot.entries) {
    final rootMember = entry.value.firstWhere((r) => r.row.id == entry.key);
    final root = rootMember.row;
    final sortKeys = tabSortKeys[root.id];
    final timestamp = tabTimestamps?[root.id];
    groupRecords.add(
      _TabGroupRecord(
        rootId: root.id,
        rootOrderKey: root.orderKey,
        root: rootMember,
        members: entry.value,
        isPinned: pinnedTabIds.contains(root.id),
        titleKey:
            sortField == SortField.titleAsc || sortField == SortField.titleDesc
            ? (sortKeys?.titleOrAuthority ?? '').toLowerCase()
            : null,
        urlKey: sortField == SortField.urlAsc || sortField == SortField.urlDesc
            ? (sortKeys?.url ?? '')
            : null,
        dateKey:
            sortField == SortField.dateAsc || sortField == SortField.dateDesc
            ? (timestamp ?? DateTime(0))
            : null,
      ),
    );
  }

  groupRecords.sort((a, b) {
    if (filterOptions.sortPinnedFirst && a.isPinned != b.isPinned) {
      return a.isPinned ? -1 : 1;
    }

    if (sortField != null) {
      final cmp = switch (sortField) {
        SortField.titleAsc => a.titleKey!.compareTo(b.titleKey!),
        SortField.titleDesc => b.titleKey!.compareTo(a.titleKey!),
        SortField.urlAsc => a.urlKey!.compareTo(b.urlKey!),
        SortField.urlDesc => b.urlKey!.compareTo(a.urlKey!),
        SortField.dateAsc => a.dateKey!.compareTo(b.dateKey!),
        SortField.dateDesc => b.dateKey!.compareTo(a.dateKey!),
      };
      if (cmp != 0) return cmp;
    }

    return a.rootOrderKey.compareTo(b.rootOrderKey);
  });

  // Direction applies to the order of root groups here. Sibling order below
  // each parent is handled during recursive flattening.
  // When no explicit sortField is active, oldest-first is the natural
  // order_key ASC; newest-first reverses the group list. Pinned and
  // unpinned partitions are reversed independently so pinned-first stays
  // intact while still flipping the relative order within each partition.
  if (sortField == null && direction == TabDirection.newestFirst) {
    if (filterOptions.sortPinnedFirst) {
      final pinned = groupRecords.where((g) => g.isPinned).toList()
        ..sort((a, b) => b.rootOrderKey.compareTo(a.rootOrderKey));
      final unpinned = groupRecords.where((g) => !g.isPinned).toList()
        ..sort((a, b) => b.rootOrderKey.compareTo(a.rootOrderKey));
      groupRecords
        ..clear()
        ..addAll(pinned)
        ..addAll(unpinned);
    } else {
      final reversed = groupRecords.reversed.toList();
      groupRecords
        ..clear()
        ..addAll(reversed);
    }
  }

  // Flatten according to expansion state.
  final result = <TabListItemEntity>[];
  for (final group in groupRecords) {
    if (group.members.length == 1) {
      final only = group.root.row;
      result.add(
        TabListStandaloneItem(
          tabId: only.id,
          orderKey: only.orderKey,
          containerId: containerId,
        ),
      );
      continue;
    }

    final root = group.root.row;
    result.add(
      TabListParentGroup(
        tabId: root.id,
        orderKey: root.orderKey,
        containerId: containerId,
        childCount: group.members.length - 1,
      ),
    );

    if (collapsedGroups.contains(root.id)) {
      continue;
    }

    final childrenByVisibleParent = <String, List<_GroupedRow>>{};
    for (final member in group.members) {
      if (member.row.id == root.id) {
        continue;
      }

      final visibleParentId = _nearestVisibleParentId(
        member.row,
        root.id,
        byId,
        visibleIds,
      );
      childrenByVisibleParent
          .putIfAbsent(visibleParentId, () => [])
          .add(member);
    }

    // Children are sorted by storage `order_key` (optionally reversed for
    // newest-first) — even when an explicit `sortField` is active. The
    // explicit sort applies only to root groups; descendants remain in
    // insertion order. When `sortPinnedFirst` is true, pinned children are
    // sorted before unpinned siblings within each parent group.
    for (final children in childrenByVisibleParent.values) {
      if (filterOptions.sortPinnedFirst) {
        final pinned = children
            .where((c) => pinnedTabIds.contains(c.row.id))
            .toList();
        final unpinned = children
            .where((c) => !pinnedTabIds.contains(c.row.id))
            .toList();
        int cmp(_GroupedRow a, _GroupedRow b) =>
            a.row.orderKey.compareTo(b.row.orderKey);
        final directionCmp = direction == TabDirection.newestFirst
            ? (_GroupedRow a, _GroupedRow b) => -cmp(a, b)
            : cmp;
        pinned.sort(directionCmp);
        unpinned.sort(directionCmp);
        children
          ..clear()
          ..addAll(pinned)
          ..addAll(unpinned);
      } else {
        children.sort((a, b) {
          final cmp = a.row.orderKey.compareTo(b.row.orderKey);
          return direction == TabDirection.newestFirst ? -cmp : cmp;
        });
      }
    }

    void addChildren(String parentId) {
      for (final member
          in childrenByVisibleParent[parentId] ?? const <_GroupedRow>[]) {
        final child = member.row;
        final grandchildren =
            childrenByVisibleParent[child.id] ?? const <_GroupedRow>[];
        result.add(
          TabListChildItem(
            tabId: child.id,
            orderKey: child.orderKey,
            containerId: containerId,
            parentId: parentId,
            rootId: root.id,
            depth: member.depth,
            childCount: grandchildren.length,
          ),
        );
        // Respect per-node collapse: collapsing an intermediate child hides
        // its descendants while keeping siblings of the parent visible.
        if (!collapsedGroups.contains(child.id)) {
          addChildren(child.id);
        }
      }
    }

    addChildren(root.id);
  }

  return EquatableValue(result);
}

/// The final row order a surface renders, i.e. [groupedTabListItemsProvider]
/// plus the flat post-processing: where there are no visible groups to keep
/// together, pinned tabs move ahead of unpinned ones across the whole list.
///
/// That flattening applies to the tray only with hierarchy display turned off,
/// but always in [TabListScope.presentation] — the quick tab switcher and the
/// tab bar are single strips of chips that draw hierarchy as an indent glyph
/// rather than as position, so a pinned tab belongs at the front there whether
/// or not it happens to sit under a parent.
///
/// This is the single order every non-tray surface reads: the switcher, the tab
/// bar and sequential tab navigation all take the presentation scope, so
/// "the tab after this one" cannot mean one thing to the eye and another to a
/// swipe.
@Riverpod()
EquatableValue<List<TabListItemEntity>> visibleTabListItems(
  Ref ref, {
  required String? containerId,
  required TabListScope scope,
}) {
  final groupedItems = ref
      .watch(
        groupedTabListItemsProvider(containerId: containerId, scope: scope),
      )
      .value;

  final filterOptions = ref.watch(tabViewFilterControllerProvider);
  final flattenPinned =
      filterOptions.sortPinnedFirst &&
      (!scope.isTray || !ref.watch(effectiveShowHierarchicalTabsProvider));
  if (!flattenPinned) {
    return EquatableValue(groupedItems);
  }

  final pinnedTabIds = ref.watch(
    watchPinnedTabIdsProvider.select(
      (value) => value.value ?? const <String>{},
    ),
  );

  return EquatableValue([
    ...groupedItems.where((item) => pinnedTabIds.contains(item.tabId)),
    ...groupedItems.where((item) => !pinnedTabIds.contains(item.tabId)),
  ]);
}

/// Flat tab id order used by sequential tab navigation: the tab bar swipe
/// action and the next/previous tab gestures.
///
/// Navigation follows the rendered order instead of the raw storage
/// `order_key`, so it carries tree grouping and pinned-first handling — stepping
/// to the tab the user sees next to the current one rather than to an unrelated
/// `order_key` neighbour.
///
/// The order it follows is [TabListScope.presentation], the one the quick tab
/// switcher and the tab bar draw, *not* the tray's. Both gestures are only
/// reachable with the tray closed, so the tray's filters, collapsed groups and
/// title/URL/date sort describe a list nobody is looking at while they fire;
/// letting them through made the swipe skip chips that were plainly on screen
/// and, when they hid the current tab outright, jump to the far end of the
/// strip (issue #603). Sharing one provider with those surfaces is what keeps
/// the two from drifting apart again.
///
/// With `sequentialTabNavigationCrossContainers` on (the default) it spans
/// **all** containers, keeping the boundary-crossing reach the storage-order
/// walk had: each container contributes the rows its switcher would render, and
/// the containers follow one another in the order the quick tab switcher lays
/// them out — the unassigned bucket first, then containers by pinned/`order_key`.
/// Stepping off the end of one container therefore continues into the next, and
/// selecting that tab moves the selected container along with it. Named
/// containers holding no tabs are skipped so their tree query never runs.
///
/// With the setting off the order holds only the selected container's rows, so
/// navigation stays inside the container the user is looking at and stops at its
/// edge — the containers themselves are then only switched deliberately.
///
/// "Previous" is a step towards the top of that order and "next" a step
/// towards its end, so direction follows `tabBarDirection` (baked into the
/// order) rather than `tabListDirection` — the bar is what the step is read
/// against, and the two only disagree when the user sets them apart.
///
/// The tray's own search results are deliberately not part of this: the swipe
/// and the gestures are only reachable with the tray closed.
///
/// `null` means the underlying tree data has not arrived yet — the only state
/// in which the caller may fall back to storage order. An empty list is a real
/// answer ("this container holds nothing to move to") and must not be mistaken
/// for a missing one.
///
/// Kept alive and actively listened to by [TabRepository]: it is consumed by a
/// synchronous `ref.read` at the moment of the swipe/gesture, from outside the
/// widget tree. Without a listener Riverpod pauses the chain when nothing is on
/// screen watching it, so the order could go stale — or be created empty on the
/// read, with its tree stream still loading, and silently drop navigation back
/// to storage order. The selected container's chain is alive anyway whenever the
/// quick tab switcher or the tray is on screen; the price of crossing container
/// boundaries is that the other populated containers' tree queries are kept
/// alive too.
@Riverpod(keepAlive: true)
EquatableValue<List<String>?> sequentialTabNavigationOrder(Ref ref) {
  final crossContainers = ref.watch(
    generalSettingsWithDefaultsProvider.select(
      // Already spans every container while containers are hidden
      // ([GeneralSettings.effective]).
      (settings) => settings.sequentialTabNavigationCrossContainers,
    ),
  );

  final List<String?> containerIds;

  if (crossContainers) {
    final containers = ref.watch(
      watchContainersWithCountProvider.select((value) => value.value),
    );
    if (containers == null) {
      return EquatableValue(null);
    }

    containerIds = <String?>[
      null,
      for (final container in containers)
        if ((container.tabCount ?? 0) > 0) container.id,
    ];
  } else {
    containerIds = <String?>[ref.watch(selectedContainerProvider)];
  }

  final order = <String>[];
  for (final containerId in containerIds) {
    // Holding these auto-disposed per-container queries open is the documented
    // price of a cross-container order that must answer a synchronous read at
    // the moment of the swipe (see above).
    // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
    final hasTreeData = ref.watch(
      watchTabsWithRootAndDepthProvider(
        containerId,
      ).select((value) => value.hasValue),
    );
    if (!hasTreeData) {
      return EquatableValue(null);
    }

    // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
    final visibleItems = ref
        .watch(
          visibleTabListItemsProvider(
            containerId: containerId,
            scope: TabListScope.presentation,
          ),
        )
        .value;

    order.addAll(visibleItems.map((item) => item.tabId));
  }

  return EquatableValue(order);
}

String _nearestVisibleParentId(
  TabsWithRootAndDepthResult row,
  String rootId,
  Map<String, TabsWithRootAndDepthResult> byId,
  Set<String> visibleIds,
) {
  var current = row;
  final seen = <String>{row.id};

  while (true) {
    final parentId = current.parentId;
    if (parentId == null) {
      return rootId;
    }
    if (parentId == rootId) {
      return rootId;
    }

    final parent = byId[parentId];
    if (parent == null || !seen.add(parent.id)) {
      return rootId;
    }
    if (visibleIds.contains(parent.id)) {
      return parent.id;
    }

    current = parent;
  }
}

class _GroupedRow {
  final TabsWithRootAndDepthResult row;
  final int depth;

  _GroupedRow({required this.row, required this.depth});
}

class _TabGroupRecord {
  final String rootId;
  final String rootOrderKey;
  final _GroupedRow root;
  final List<_GroupedRow> members;
  final bool isPinned;
  final String? titleKey;
  final String? urlKey;
  final DateTime? dateKey;

  _TabGroupRecord({
    required this.rootId,
    required this.rootOrderKey,
    required this.root,
    required this.members,
    required this.isPinned,
    required this.titleKey,
    required this.urlKey,
    required this.dateKey,
  });
}

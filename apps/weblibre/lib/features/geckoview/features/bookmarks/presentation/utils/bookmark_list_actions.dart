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
import 'dart:convert';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:convert/convert.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/design/display_features.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/core/providers/provider_read.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_container_selection.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_item.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_write_result.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/import_bookmark_node.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/last_filed_folder.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/repositories/bookmarks.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/utils/bookmark_reorder.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/dialogs/delete_folder_dialog.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/dialogs/import_bookmarks_dialog.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/dialogs/import_progress_dialog.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/dialogs/open_all_bookmarks_dialog.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/dialogs/select_bookmark_folder_dialog.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_undo.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_write_result_l10n.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/utils/bookmark_import_isolate.dart';
import 'package:weblibre/features/geckoview/features/history/domain/services/history_exclusion_replication.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/domain/entities/opened_tab_back.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/domain/entities/shared_content_opened.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/selected_container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/utils/container_actions.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/proxy_routing_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

// The bookmark list's actions. Each takes the context and `read` of whatever
// started it, a row or the screen, and reads what it needs before its first
// await: a row is often gone by the time the action finishes (moved, deleted,
// or scrolled away), so later messages go to the root navigator instead.

/// More than this many tabs from one "Open all" asks first.
const _openAllConfirmThreshold = 10;

/// The tab mode new tabs from the list open in: the current tab's kind, else
/// the default for new tabs. Isolated, in a group of its own: a bookmark is
/// not a link from the current page, and would otherwise share its cookies.
TabMode _currentTabMode(ProviderRead read) => _ownGroup(
  read(selectedTabStateProvider)?.tabMode ??
      TabMode.fromTabType(
        read(generalSettingsWithDefaultsProvider).effectiveDefaultCreateTabType,
      ),
);

/// [mode], with a new isolation group when it is isolated.
TabMode _ownGroup(TabMode mode) =>
    mode is IsolatedTabMode ? TabMode.newIsolated() : mode;

/// Whose proxy the isolated tabs opened from the list take, as the isolation
/// context for `TabRepository.addTab`'s `routeOf`: the current tab's, when
/// the user set one for it. In a group of its own ([_ownGroup]), a new tab
/// would otherwise go by the container's route, or direct in none.
///
/// Null, for the container's route, when the new tabs go into another
/// container than the current tab's: that one has a route of its own. Also
/// when the current tab is set to connect directly: that was allowed for its
/// page, and would take a bookmark past the container's proxy.
///
/// The current tab and the selected container are those of the call. Whether
/// the tab's route goes along is asked right before each tab opens, of the
/// database: a large folder takes long enough to open for it to change, and
/// no provider is sure to hold the tab's container while Home is shown.
Future<String?> Function() _routeSource(
  ProviderRead read, {
  bool private = false,
}) {
  final tab = private ? null : read(selectedTabStateProvider);
  final contextId = tab?.tabMode.isolationContextId;
  if (tab == null || contextId == null) return () async => null;

  final containerId = read(selectedContainerProvider);
  final tabData = read(tabDataRepositoryProvider.notifier);
  final routing = read(proxyRoutingSettingsRepositoryProvider.notifier);
  return () async {
    if (await tabData.getTabContainerId(tab.id) != containerId) return null;
    final routes = (await routing.fetchSettings()).isolationContextRoutes;
    return routes[contextId] == null ? null : contextId;
  };
}

/// The container [containerId], or none when null, for tabs that go there
/// whichever is selected by the time they open. A site assigned to another
/// still goes to that one, as with the selected container.
///
/// Throws [ContainerBeingDeletedException] when it is gone, for
/// [openUnlessContainerRefuses] to say so: in none, the tabs would open past
/// its proxy and its history exclusion.
///
/// Noted together with [_routeSource], which goes by the same container.
Future<TabContainerSelection> _destination(
  ContainerRepository containers,
  String? containerId,
) async => TabContainerSelection.preferred(
  containerId == null
      ? null
      : await containers.getContainerData(containerId) ??
            (throw ContainerBeingDeletedException(containerId)),
);

/// The tab a bookmark opens in under [setting], when it opens in a tab of
/// this browser at all: null for [BookmarkOpenSetting.ask], which asks
/// first, and for [BookmarkOpenSetting.customTab], which opens outside the
/// tab list ([openBookmarkInCustomTab]).
TabMode? bookmarkTabMode(BookmarkOpenSetting setting) => switch (setting) {
  BookmarkOpenSetting.regular => TabMode.regular,
  BookmarkOpenSetting.private => TabMode.private,
  BookmarkOpenSetting.isolated => TabMode.newIsolated(),
  BookmarkOpenSetting.customTab || BookmarkOpenSetting.ask => null,
};

/// Asks how [url] should open, for [BookmarkOpenSetting.ask], with the
/// "open in..." sheet, which opens it. Completes with what it opened, null
/// when nothing did.
///
/// Before anything loads: a page opened at once in the default kind of tab
/// would be in history before the user could choose a private one. [back]
/// is what back does in the tab once its history runs out: by default what
/// it does in a tab the library opens directly. With [keepSelectedContainer]
/// the selected container stays the first choice for a site assigned to
/// another.
Future<SharedContentOpened?> askHowToOpenBookmark(
  BuildContext context,
  Uri url, {
  OpenedTabBack back = OpenedTabBack.tabDefault,
  bool keepSelectedContainer = false,
}) => OpenSharedContentRoute(
  sharedUrl: url.toString(),
  back: back,
  bookmark: true,
  keepSelectedContainer: keepSelectedContainer,
).push<SharedContentOpened>(context);

/// Opens a tapped bookmark according to [BookmarkOpenSetting]. `ask` shows
/// the "open in..." sheet (the historical, default behavior); the other
/// values open the bookmark directly with no intermediate prompt.
Future<void> openBookmark(
  BuildContext context,
  ProviderRead read,
  Uri url,
) async {
  final setting = read(
    generalSettingsWithDefaultsProvider,
  ).effectiveBookmarkOpenSetting;

  if (setting == BookmarkOpenSetting.customTab) {
    await openBookmarkInCustomTab(context, read, url);
    return;
  }

  final tabMode = bookmarkTabMode(setting);
  if (tabMode == null) {
    if (await askHowToOpenBookmark(context, url) != null && context.mounted) {
      const BrowserRoute().go(context);
    }
    return;
  }

  // Every kind goes into the selected container, an Isolated Tab included:
  // outside it, the page would skip the container's proxy and its history
  // exclusion. A frozen container refuses the new isolation context such a
  // tab brings, and says so, as it does from Home and the search screen.
  final tabRepository = read(tabRepositoryProvider.notifier);
  // Opened from an isolated tab, an Isolated Tab takes that one's proxy, as
  // [openBookmarkInNewTab] does.
  final routeOf = tabMode is IsolatedTabMode ? _routeSource(read) : null;
  final containerId = read(selectedContainerProvider);
  final containers = read(containerRepositoryProvider.notifier);
  final tabId = await openUnlessContainerRefuses(
    context,
    read,
    () async => await tabRepository.addTab(
      url: url,
      tabMode: tabMode,
      selectTab: true,
      containerSelection: routeOf == null
          ? const TabContainerSelection.useSelected()
          : await _destination(containers, containerId),
      routeOf: await routeOf?.call(),
    ),
  );

  if (tabId != null && context.mounted) {
    const BrowserRoute().go(context);
  }
}

/// Opens [url] in a Custom Tab, in the container [url]'s site is assigned
/// to, else in the one [containerSelection] asks for: the selected one by
/// default, the one shown on Home and the search screen
/// (`TabContainerSelection.preferred`). The site's comes first, as it does for
/// a tab: the proxy extension refuses a page loaded in another routing context
/// than its site's, and the Custom Tab has no way back to the right one.
///
/// It stays out of history while either container is excluded: the one it
/// opens in, and the one asked for, which is where the user was browsing.
///
/// Returns whether it opened: a container being deleted takes no window,
/// and says so.
Future<bool> openBookmarkInCustomTab(
  BuildContext context,
  ProviderRead read,
  Uri url, {
  TabContainerSelection containerSelection =
      const TabContainerSelection.useSelected(),
}) async {
  final generations = read(historyExclusionGenerationsProvider.notifier);
  final tabs = read(tabRepositoryProvider.notifier);

  final opened = await openUnlessContainerRefuses(context, read, () async {
    final placement = await tabs.placeRegularPage(url, containerSelection);
    return await tabs.openCustomTabIn(
      placement.placed,
      (container) => generations.openCustomTab(
        url: url,
        private: false,
        contextId: container?.metadata.contextualIdentity,
        containerIds: {
          container?.id,
          placement.requested?.id,
        }.nonNulls.toList(),
      ),
    );
  });
  return opened != null;
}

/// Opens [url] in a new tab next to the current one, a private one when
/// [private]. In the background, it offers to switch to it.
Future<void> openBookmarkInNewTab(
  BuildContext context,
  ProviderRead read,
  Uri url, {
  required bool selectTab,
  bool private = false,
}) async {
  final tabRepository = read(tabRepositoryProvider.notifier);
  final currentTab = private ? null : read(selectedTabStateProvider);
  final tabMode = private ? TabMode.private : _currentTabMode(read);
  final routeOf = _routeSource(read, private: private);
  // Opened again after "Resume and open", by when another may be selected.
  final containerId = read(selectedContainerProvider);
  final containers = read(containerRepositoryProvider.notifier);

  final tabId = await openUnlessContainerRefuses(
    context,
    read,
    () async => await tabRepository.addTab(
      url: url,
      parentId: currentTab?.id,
      selectTab: selectTab,
      tabMode: tabMode,
      containerSelection: await _destination(containers, containerId),
      routeOf: await routeOf(),
      // A bookmark, not a link from the current page.
      parentIsReferrer: false,
    ),
  );
  if (tabId == null || !context.mounted) return;

  if (selectTab) {
    const BrowserRoute().go(context);
  } else {
    ui_helper.showTabSwitchMessage(
      context,
      onSwitch: () async {
        await tabRepository.selectTab(tabId);
      },
    );
  }
}

/// Opens [entries] in background tabs, private ones when [private], and says
/// how many. A container refusal holds for all of them, so it stops there and
/// is said once.
///
/// More than a handful asks first, as Open All does: a Select All in a large
/// folder would otherwise open hundreds of tabs at a tap. [onConfirmed] runs
/// once they are to open, before the first does, and not when the user says
/// no: a selection ends there, and stays when nothing opens.
///
/// [read] is used while the tabs open, after [onConfirmed] and maybe after
/// the screen has closed: one that outlives the screen (`ref.container.read`).
Future<void> openBookmarksInBackground(
  BuildContext context,
  ProviderRead read,
  List<BookmarkEntry> entries, {
  bool private = false,
  VoidCallback? onConfirmed,
}) async {
  if (entries.isEmpty) {
    ui_helper.showInfoMessage(
      context,
      AppLocalizations.of(context).bookmarks_noEntriesSelected,
    );
    return;
  }

  final host = rootNavigatorHost(context);
  final tabRepository = read(tabRepositoryProvider.notifier);
  final tabMode = private ? TabMode.private : _currentTabMode(read);
  final routeOf = _routeSource(read, private: private);
  final containerId = read(selectedContainerProvider);

  if (entries.length > _openAllConfirmThreshold) {
    final confirmed = await showOpenAllBookmarksDialog(
      context,
      count: entries.length,
      content: (l10n) => private
          ? l10n.bookmarks_openSelectedPrivateConfirmContent
          : l10n.bookmarks_openSelectedConfirmContent,
    );
    if (!confirmed || !context.mounted) return;
  }
  onConfirmed?.call();

  await _openInBackground(
    host,
    read,
    tabRepository,
    tabMode,
    entries,
    routeOf: routeOf,
    containerId: containerId,
  );
}

/// Opens [entries] in the container [containerId] ([_destination]).
Future<void> _openInBackground(
  BookmarkHostResolver host,
  ProviderRead read,
  TabRepository tabRepository,
  TabMode tabMode,
  List<BookmarkEntry> entries, {
  required Future<String?> Function() routeOf,
  required String? containerId,
}) async {
  final containers = read(containerRepositoryProvider.notifier);

  final hostContext = await host();
  if (hostContext == null || !hostContext.mounted) return;

  var opened = 0;
  for (final entry in entries) {
    if (!hostContext.mounted) return;
    final tabId = await openUnlessContainerRefuses(
      hostContext,
      read,
      () async => await tabRepository.addTab(
        url: entry.url,
        selectTab: false,
        // Each loads when it is first shown, as a restored tab does. Loaded
        // at once, every site (and every isolated group) starts its own
        // content process, and the 41st aborts the app: GeckoView has 40.
        startLoading: false,
        // Unrelated bookmarks, each in a group of its own when isolated.
        tabMode: _ownGroup(tabMode),
        containerSelection: await _destination(containers, containerId),
        routeOf: await routeOf(),
        parentIsReferrer: false,
      ),
    );
    if (tabId == null) break;
    opened++;
  }

  if (opened == entries.length && hostContext.mounted) {
    final l10n = AppLocalizations.of(hostContext);
    ui_helper.showInfoMessage(
      hostContext,
      tabMode == TabMode.private
          ? l10n.bookmarks_openedPrivateTabsInBackground(opened)
          : l10n.bookmarks_openedTabsInBackground(opened),
    );
  }
}

/// Opens every bookmark in [folder] and its subfolders in background tabs,
/// asking first when that is more than a handful.
///
/// The bookmarks are counted in storage first, and the folder's contents are
/// loaded only once the user has agreed: loading a large imported folder
/// takes long enough that asking afterwards would come too late to save it.
///
/// [read] is used while the tabs open, which can be after the row that asked
/// has gone: one that outlives it (`ref.container.read`).
Future<void> openAllInFolder(
  BuildContext context,
  ProviderRead read,
  BookmarkFolder folder,
) async {
  final repository = read(bookmarksRepositoryProvider.notifier);
  final tabRepository = read(tabRepositoryProvider.notifier);
  final tabMode = _currentTabMode(read);
  final routeOf = _routeSource(read);
  final containerId = read(selectedContainerProvider);
  final host = rootNavigatorHost(context);

  Future<void> sayLoadFailed(Object e, StackTrace s) async {
    logger.e(
      'Loading a bookmark folder to open failed',
      error: e,
      stackTrace: s,
    );
    await host.say((l10n) => l10n.bookmarks_loadFailedTitle, failed: true);
  }

  Future<void> sayEmpty() =>
      host.say((l10n) => l10n.bookmarks_folderHasNoBookmarks);

  final int count;
  try {
    count = await repository.countBookmarksInTrees([folder.guid]);
  } catch (e, s) {
    await sayLoadFailed(e, s);
    return;
  }

  if (count == 0) {
    await sayEmpty();
    return;
  }

  if (count > _openAllConfirmThreshold) {
    final hostContext = await host();
    if (hostContext == null || !hostContext.mounted) return;
    final confirmed = await showOpenAllBookmarksDialog(
      hostContext,
      count: count,
    );
    if (!confirmed) return;
  }

  final BookmarkFolder? tree;
  try {
    tree = await repository.getFolderTree(folder.guid);
  } catch (e, s) {
    await sayLoadFailed(e, s);
    return;
  }

  final entries = <BookmarkEntry>[];
  void collect(BookmarkFolder? node) {
    for (final child in node?.children ?? const <BookmarkItem>[]) {
      switch (child) {
        case final BookmarkEntry entry:
          entries.add(entry);
        case final BookmarkFolder subfolder:
          collect(subfolder);
      }
    }
  }

  collect(tree);

  // Emptied between the count and the load.
  if (entries.isEmpty) {
    await sayEmpty();
    return;
  }

  // Grown between the count and the load (sync, Floccus): more than the user
  // agreed to, or more than opens without asking, is asked about again.
  if (entries.length > math.max(count, _openAllConfirmThreshold)) {
    final hostContext = await host();
    if (hostContext == null || !hostContext.mounted) return;
    final confirmed = await showOpenAllBookmarksDialog(
      hostContext,
      count: entries.length,
    );
    if (!confirmed) return;
  }

  await _openInBackground(
    host,
    read,
    tabRepository,
    tabMode,
    entries,
    routeOf: routeOf,
    containerId: containerId,
  );
}

/// Copies [urls] to the clipboard, one per line.
Future<void> copyBookmarkLinks(Iterable<Uri> urls) =>
    Clipboard.setData(ClipboardData(text: urls.join('\n')));

/// Asks where [items] go and moves them there. Completes with whether
/// anything was moved: not when every item was in that folder already.
///
/// Every folder among [items] is left out of the picker, together with
/// everything inside it, and the repository checks the destination again
/// when it writes.
Future<bool> moveBookmarkItems(
  BuildContext context,
  ProviderRead read,
  List<BookmarkItem> items, {
  String? initialFolderGuid,
}) async {
  if (items.isEmpty) return false;

  final repository = read(bookmarksRepositoryProvider.notifier);
  final lastFiled = read(lastFiledBookmarkFolderProvider.notifier);
  final host = rootNavigatorHost(context);

  final ({String folderGuid, BookmarkBatchResult result})? picked;
  try {
    picked = await pickBookmarkFolderAndWrite(
      context,
      purpose: BookmarkFolderPickerPurpose.move(items.length),
      movingFolderGuids: {
        for (final item in items)
          if (item is BookmarkFolder) item.guid,
      },
      initialFolderGuid: initialFolderGuid,
      write: (folderGuid) =>
          repository.moveMany(items: items, targetParentGuid: folderGuid),
    );
  } catch (e, s) {
    logger.e('Moving bookmarks failed', error: e, stackTrace: s);
    await host.say((l10n) => l10n.bookmarks_moveFailed, failed: true);
    return false;
  }

  if (picked == null) return false;
  final (:folderGuid, :result) = picked;
  // Only a move that wrote something files into the folder: confirming the
  // folder the items already were in changes nothing, preference included.
  if (result.changed > 0) lastFiled.remember(folderGuid);

  await host.sayOutcome(result.describeMove);
  return result.changed > 0;
}

/// Writes [reorder]. The list shows the new order, so it is silent unless
/// some of the items could not be put where they were dropped.
Future<void> reorderBookmarks(
  BuildContext context,
  ProviderRead read,
  BookmarkReorder reorder,
) async {
  final repository = read(bookmarksRepositoryProvider.notifier);
  final host = rootNavigatorHost(context);

  final BookmarkBatchResult result;
  try {
    result = await repository.reorder(reorder);
  } catch (e, s) {
    logger.e('Reordering bookmarks failed', error: e, stackTrace: s);
    await host.say((l10n) => l10n.bookmarks_moveFailed, failed: true);
    return;
  }

  if (!result.isComplete) await host.sayOutcome(result.describeMove);
}

/// Deletes [items]. Only bookmarks can be undone, so a selection of nothing
/// but bookmarks goes at once with Undo; anything with a folder in it asks
/// first, says how many bookmarks go with it, and that it cannot be undone.
/// Completes with whether every item went: false when the user cancelled or
/// any delete failed, so what is still there can be tried again.
Future<bool> deleteBookmarkItems(
  BuildContext context,
  ProviderRead read,
  List<BookmarkItem> items,
) async {
  if (items.isEmpty) return false;

  final repository = read(bookmarksRepositoryProvider.notifier);
  final host = rootNavigatorHost(context);

  if (items.every((item) => item is BookmarkEntry)) {
    final point = await deleteBookmarkEntriesWithUndo(repository, host, [
      for (final item in items) item.guid,
    ], message: (l10n, count) => l10n.bookmarks_deletedBookmarksCount(count));
    return point != null && point.failed == 0;
  }

  final folderGuids = [
    for (final item in items)
      if (item is BookmarkFolder) item.guid,
  ];
  final entryCount = items.whereType<BookmarkEntry>().length;

  int? nestedCount;
  try {
    nestedCount = await repository.countBookmarksInTrees(folderGuids);
  } catch (e, s) {
    logger.w('Counting bookmarks failed', error: e, stackTrace: s);
  }

  if (!context.mounted) return false;
  final confirmed = await showDeleteFolderDialog(
    context,
    bookmarkCount: nestedCount == null ? null : nestedCount + entryCount,
    selectedCount: items.length,
  );
  if (confirmed != true) return false;

  final result = await repository.deleteMany([
    for (final item in items) item.guid,
  ]);

  await host.sayOutcome(result.describeDelete);
  return result.failed == 0;
}

/// Moves what [folder] holds up into its parent, then offers to delete the
/// folder, which is left in place.
Future<void> moveFolderContentsUp(
  BuildContext context,
  ProviderRead read,
  BookmarkFolder folder,
) async {
  final repository = read(bookmarksRepositoryProvider.notifier);
  final host = rootNavigatorHost(context);

  final BookmarkBatchResult? result;
  try {
    result = await repository.moveContentsUp(folder: folder);
  } catch (e, s) {
    logger.e("Moving a folder's contents up failed", error: e, stackTrace: s);
    await host.say((l10n) => l10n.bookmarks_moveFailed, failed: true);
    return;
  }

  final hostContext = await host();
  if (hostContext == null || !hostContext.mounted) return;
  final l10n = AppLocalizations.of(hostContext);

  // Gone already: nothing moved, and nothing left to offer to delete.
  if (result == null) {
    ui_helper.showInfoMessage(hostContext, l10n.bookmarks_destinationMissing);
    return;
  }

  final text = switch (result) {
    BookmarkBatchResult(total: 0) => l10n.bookmarks_movedUpNothing,
    BookmarkBatchResult(isComplete: true, :final done) =>
      l10n.bookmarks_movedUpCount(done),
    BookmarkBatchResult(:final done, :final total) =>
      l10n.bookmarks_movedUpPartialCount(done, total),
  };
  // Deleting the folder is its own request, with the usual confirmation:
  // storage cannot delete a folder only while it is empty, so a child sync
  // added a moment ago would otherwise go with it unannounced.
  final action = SnackBarAction(
    label: l10n.bookmarks_actionDeleteFolder,
    onPressed: () =>
        unawaited(_confirmAndDeleteFolder(repository, host, folder)),
  );

  ui_helper.showOutcomeMessage(
    hostContext,
    text,
    failed: result.failed > 0,
    action: action,
  );
}

/// Deletes [folder] after the confirmation that says how many bookmarks go
/// with it and that it cannot be undone. Completes with whether the folder is
/// gone now, which it also is when it was gone already.
Future<bool> deleteBookmarkFolder(
  BuildContext context,
  ProviderRead read,
  BookmarkFolder folder,
) => _confirmAndDeleteFolder(
  read(bookmarksRepositoryProvider.notifier),
  rootNavigatorHost(context),
  folder,
);

Future<bool> _confirmAndDeleteFolder(
  BookmarksRepository repository,
  BookmarkHostResolver host,
  BookmarkFolder folder,
) async {
  try {
    if (await repository.getFolder(folder.guid) == null) {
      await host.say((l10n) => l10n.bookmarks_destinationMissing);
      return true;
    }

    int? count;
    try {
      count = await repository.countBookmarksInTrees([folder.guid]);
    } catch (e, s) {
      logger.w('Counting bookmarks failed', error: e, stackTrace: s);
    }

    final dialogContext = await host();
    if (dialogContext == null || !dialogContext.mounted) return false;

    final confirmed = await showDeleteFolderDialog(
      dialogContext,
      bookmarkCount: count,
    );
    if (confirmed != true) return false;

    await repository.delete(folder.guid);

    await host.say((l10n) => l10n.bookmarks_folderDeleted);
    return true;
  } catch (e, s) {
    logger.e('Deleting a bookmark folder failed', error: e, stackTrace: s);
    await host.say((l10n) => l10n.bookmarks_deleteFailed, failed: true);
    return false;
  }
}

Future<void> importBookmarks(
  BuildContext context,
  ProviderRead read,
  BookmarkImportFormat format,
) async {
  final repository = read(bookmarksRepositoryProvider.notifier);

  try {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: switch (format) {
        BookmarkImportFormat.json => ['json'],
        BookmarkImportFormat.html => ['html', 'htm'],
      },
    );

    if (result.isEmpty) return;

    final path = result.first.path;
    if (path == null) {
      if (context.mounted) {
        ui_helper.showErrorMessage(
          context,
          AppLocalizations.of(context).bookmarks_importFailedToReadFile,
        );
      }
      return;
    }

    if (!context.mounted) return;

    // Ask user if they want to erase existing bookmarks
    final shouldReplace = await showImportBookmarksDialog(context);
    if (shouldReplace == null) return; // User cancelled dialog

    if (!context.mounted) return;

    // Writing tens of thousands of bookmarks takes long enough that the app
    // would look frozen without something to watch.
    final progress = ValueNotifier<BookmarkImportProgress>(
      const BookmarkImportProgress(phase: BookmarkImportPhase.parsing),
    );

    // Its own route, to close that one and not whatever is on top by then: a
    // link another app sent can open its sheet over it.
    final navigator = Navigator.of(context, rootNavigator: true);
    final progressRoute = DialogRoute<void>(
      context: context,
      anchorPoint: preferredAnchorPoint(MediaQuery.of(context)),
      barrierDismissible: false,
      builder: (context) => ImportProgressDialog(progress: progress),
    );
    navigator.push(progressRoute);

    final int count;
    try {
      // Reading and parsing happen in a background isolate, so a large file
      // does not freeze the UI while it is being processed.
      count = await repository.importFromFile(
        path: path,
        format: format,
        replace: shouldReplace,
        onProgress: (value) => progress.value = value,
      );
    } finally {
      if (progressRoute.isCurrent) {
        navigator.pop();
      } else if (progressRoute.isActive) {
        navigator.removeRoute(progressRoute);
      }
      progress.dispose();
    }

    if (context.mounted) {
      ui_helper.showInfoMessage(
        context,
        AppLocalizations.of(context).bookmarks_importSuccessCount(count),
      );
    }
  } catch (e, s) {
    logger.e('Bookmark import failed', error: e, stackTrace: s);
    if (context.mounted) {
      ui_helper.showErrorMessage(
        context,
        AppLocalizations.of(context).bookmarks_importFailedWithError('$e'),
      );
    }
  }
}

Future<void> exportBookmarks(
  BuildContext context,
  ProviderRead read,
  BookmarkImportFormat format,
) async {
  final repository = read(bookmarksRepositoryProvider.notifier);

  try {
    // The content is ready before the save dialog opens.
    final content = switch (format) {
      BookmarkImportFormat.json => const JsonEncoder.withIndent('  ').convert(
        await repository.exportToJson(root: BookmarkRoot.root) ??
            (throw Exception('Failed to export bookmarks')),
      ),
      BookmarkImportFormat.html => await repository.exportToHTML(
        root: BookmarkRoot.root,
      ),
    };

    final timestamp = FixedDateTimeFormatter(
      'YYYY-MM-DD_hhmmss',
    ).encode(clock.now());
    final extension = switch (format) {
      BookmarkImportFormat.json => 'json',
      BookmarkImportFormat.html => 'html',
    };

    if (!context.mounted) return;
    final outputPath = await FilePicker.saveFile(
      dialogTitle: AppLocalizations.of(context).bookmarks_exportDialogTitle,
      fileName: 'bookmarks_$timestamp.$extension',
      bytes: utf8.encode(content),
    );

    if (outputPath == null) return;

    if (context.mounted) {
      ui_helper.showInfoMessage(
        context,
        AppLocalizations.of(context).bookmarks_exportSuccess,
      );
    }
  } catch (e, s) {
    logger.e('Bookmark export failed', error: e, stackTrace: s);
    if (context.mounted) {
      ui_helper.showErrorMessage(
        context,
        AppLocalizations.of(context).bookmarks_exportFailedWithError('$e'),
      );
    }
  }
}

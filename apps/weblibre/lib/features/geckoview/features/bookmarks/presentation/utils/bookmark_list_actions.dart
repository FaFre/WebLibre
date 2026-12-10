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
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:weblibre/core/design/display_features.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/core/providers/provider_read.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/extensions/uri.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_container_selection.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_item.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_write_result.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/import_bookmark_node.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/last_filed_folder.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/repositories/bookmarks.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/dialogs/delete_folder_dialog.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/dialogs/import_bookmarks_dialog.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/dialogs/import_progress_dialog.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/dialogs/open_all_bookmarks_dialog.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/dialogs/select_bookmark_folder_dialog.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_undo.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_write_result_l10n.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/utils/bookmark_import_isolate.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/domain/entities/opened_tab_back.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/selected_container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/utils/container_actions.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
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
/// "open in..." sheet, which opens it. Completes with whether it opened.
///
/// Before anything loads: a page opened at once in the default kind of tab
/// would be in history before the user could choose a private one. [back]
/// is what back does in the tab once its history runs out: by default what
/// it does in a tab the library opens directly. With [keepSelectedContainer]
/// the selected container stays the first choice for a site assigned to
/// another.
Future<bool> askHowToOpenBookmark(
  BuildContext context,
  Uri url, {
  OpenedTabBack back = OpenedTabBack.tabDefault,
  bool keepSelectedContainer = false,
}) async =>
    await OpenSharedContentRoute(
      sharedUrl: url.toString(),
      back: back,
      bookmark: true,
      keepSelectedContainer: keepSelectedContainer,
    ).push<bool>(context) ==
    true;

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
    if (await askHowToOpenBookmark(context, url) && context.mounted) {
      const BrowserRoute().go(context);
    }
    return;
  }

  // Every kind goes into the selected container, an Isolated Tab included:
  // outside it, the page would skip the container's proxy and its history
  // exclusion. A frozen container refuses the new isolation context such a
  // tab brings, and says so, as it does from Home and the search screen.
  final tabRepository = read(tabRepositoryProvider.notifier);
  final tabId = await openUnlessContainerRefuses(
    context,
    () => tabRepository.addTab(
      url: url,
      tabMode: tabMode,
      selectTab: true,
      containerSelection: const TabContainerSelection.useSelected(),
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
/// A container that keeps its pages out of history but has no Gecko context
/// of its own (cookie isolation off) gets a selected tab in it instead, and
/// the browser shows it: native keeps a Custom Tab out of history only by its
/// context, so the visit would be recorded there.
///
/// Returns whether it opened.
Future<bool> openBookmarkInCustomTab(
  BuildContext context,
  ProviderRead read,
  Uri url, {
  TabContainerSelection containerSelection =
      const TabContainerSelection.useSelected(),
}) async {
  final containerRepo = read(containerRepositoryProvider.notifier);

  ContainerData? container;
  if (url.hasAuthority && url.isHttpOrHttps) {
    final siteAssignedId = await containerRepo.siteAssignedContainerId(url);
    if (siteAssignedId != null) {
      container = await containerRepo.getContainerData(siteAssignedId);
    }
  }
  container ??= switch (containerSelection) {
    PreferredContainerTabSelection(:final container) => container,
    SpecificContainerTabSelection(:final container) => container,
    UnassignedContainerTabSelection() => null,
    UseSelectedContainerTabSelection() || OpenedFromTabContainerSelection() =>
      await read(selectedContainerProvider.notifier).fetchData(),
  };

  if (container != null &&
      container.metadata.excludeFromHistory &&
      container.metadata.contextualIdentity == null) {
    if (!context.mounted) return false;
    final tabRepository = read(tabRepositoryProvider.notifier);
    final selection = TabContainerSelection.specific(container);
    final tabId = await openUnlessContainerRefuses(
      context,
      () => tabRepository.addTab(
        url: url,
        tabMode: TabMode.regular,
        selectTab: true,
        containerSelection: selection,
      ),
    );
    if (tabId == null) return false;
    if (context.mounted) const BrowserRoute().go(context);
    return true;
  }

  await GeckoBrowserService().openInCustomTab(
    url: url,
    private: false,
    contextId: container?.metadata.contextualIdentity,
  );
  return true;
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

  final tabId = await openUnlessContainerRefuses(
    context,
    () => tabRepository.addTab(
      url: url,
      parentId: currentTab?.id,
      selectTab: selectTab,
      tabMode: tabMode,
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

  await _openInBackground(host, tabRepository, tabMode, entries);
}

Future<void> _openInBackground(
  BookmarkHostResolver host,
  TabRepository tabRepository,
  TabMode tabMode,
  List<BookmarkEntry> entries,
) async {
  final hostContext = await host();
  if (hostContext == null || !hostContext.mounted) return;

  var opened = 0;
  for (final entry in entries) {
    if (!hostContext.mounted) return;
    final tabId = await openUnlessContainerRefuses(
      hostContext,
      () => tabRepository.addTab(
        url: entry.url,
        selectTab: false,
        // Unrelated bookmarks, each in a group of its own when isolated.
        tabMode: _ownGroup(tabMode),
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
Future<void> openAllInFolder(
  BuildContext context,
  ProviderRead read,
  BookmarkFolder folder,
) async {
  final repository = read(bookmarksRepositoryProvider.notifier);
  final tabRepository = read(tabRepositoryProvider.notifier);
  final tabMode = _currentTabMode(read);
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

  await _openInBackground(host, tabRepository, tabMode, entries);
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

    final progressDialog = showDialog<void>(
      context: context,
      anchorPoint: preferredAnchorPoint(MediaQuery.of(context)),
      barrierDismissible: false,
      builder: (context) => ImportProgressDialog(progress: progress),
    );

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
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        await progressDialog;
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

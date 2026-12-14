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

import 'package:collection/collection.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/core/providers/provider_read.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_item.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_write_result.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/last_filed_folder.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/repositories/bookmarks.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/dialogs/choose_bookmark_copy_dialog.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_item_l10n.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_undo.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/remove_page_bookmark.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

/// Bookmarks the page at [url] in one tap, the way every "add bookmark"
/// toggle does.
///
/// It files into the folder last filed into, or Mobile when there is none or
/// it is gone, and says where with an Edit action, so a page that landed in
/// the wrong folder is one tap from being moved.
Future<void> quickAddPageBookmark(
  ProviderRead read,
  BookmarkHostResolver resolveHost, {
  required Uri url,
  required String title,
}) => _quickAdd(
  read(bookmarksRepositoryProvider.notifier),
  read(lastFiledBookmarkFolderProvider),
  resolveHost,
  url: url,
  title: title,
);

/// Whether a [togglePageBookmark] is running.
var _togglingPageBookmark = false;

/// Bookmarks the page at [url], or removes its bookmark when it has one, as
/// every bookmark toggle does (the toolbar button, the gesture and shortcut,
/// the Small Web bar): [quickAddPageBookmark] or [removePageBookmark].
///
/// [shownBookmarked] is what a button showed, whose label promised the user
/// one of them: that one is done, and only if storage still calls for it.
/// Sync can add the first copy, or remove the last, before the button
/// catches up, and a tap on "Add" must never remove a bookmark (nor "Remove"
/// add one); it says the page is bookmarked already, or no longer, instead.
/// Null for a gesture or shortcut, which showed nothing: decided by storage
/// as it is now.
///
/// A repeat while one runs, from any of them, is ignored: it would read
/// storage before the first had written, and save a second copy or stack a
/// second chooser. Undo is not waited for, so this only spans the writes and
/// the sheets.
Future<void> togglePageBookmark(
  ProviderRead read,
  BookmarkHostResolver resolveHost, {
  required Uri url,
  required String title,
  bool? shownBookmarked,
}) async {
  if (_togglingPageBookmark) return;
  _togglingPageBookmark = true;
  try {
    // Read before the first await: a widget's [read] may be disposed later.
    final repository = read(bookmarksRepositoryProvider.notifier);
    final preferred = read(lastFiledBookmarkFolderProvider);

    final copies = await pageBookmarkCopies(
      repository,
      resolveHost,
      url,
      failure: (l10n) => l10n.bookmarks_loadFailedTitle,
    );
    if (copies == null) return;

    // A gesture or key press leaves nothing on screen to show the change, so
    // both say what happened.
    if (copies.isEmpty && shownBookmarked == true) {
      await resolveHost.say((l10n) => l10n.bookmarks_pageNoLongerBookmarked);
    } else if (copies.isNotEmpty && shownBookmarked == false) {
      await resolveHost.say((l10n) => l10n.bookmarks_pageAlreadyBookmarked);
    } else if (copies.isEmpty) {
      await _quickAdd(
        repository,
        preferred,
        resolveHost,
        url: url,
        title: title,
      );
    } else {
      await removePageBookmarkCopies(repository, resolveHost, url, copies);
    }
  } finally {
    _togglingPageBookmark = false;
  }
}

Future<void> _quickAdd(
  BookmarksRepository repository,
  String? preferred,
  BookmarkHostResolver resolveHost, {
  required Uri url,
  required String title,
}) async {
  var folderGuid = preferred ?? BookmarkRoot.mobile.id;
  final String guid;
  try {
    String added;
    try {
      added = await repository.addBookmark(
        parentGuid: folderGuid,
        url: url,
        title: title,
      );
    } on BookmarkDestinationException {
      if (folderGuid == BookmarkRoot.mobile.id) rethrow;
      folderGuid = BookmarkRoot.mobile.id;
      added = await repository.addBookmark(
        parentGuid: folderGuid,
        url: url,
        title: title,
      );
    }
    guid = added;
  } catch (e, s) {
    logger.e('Adding a bookmark failed', error: e, stackTrace: s);
    await resolveHost.say((l10n) => l10n.bookmarks_saveFailed, failed: true);
    return;
  }

  // The bookmark is saved whatever happens here: a folder name that cannot
  // be read only makes the message less specific. Saying the save failed
  // would invite a retry, and with it a second copy.
  BookmarkFolder? folder;
  try {
    folder = await repository.getFolderWithoutChildren(folderGuid);
  } catch (e, s) {
    logger.w(
      'Reading the folder of a new bookmark failed',
      error: e,
      stackTrace: s,
    );
  }

  final host = await resolveHost();
  if (host == null || !host.mounted) return;
  final l10n = AppLocalizations.of(host);

  ui_helper.showInfoMessage(
    host,
    folder == null
        // Not "an unnamed folder": which folder it is is not known.
        ? l10n.bookmarks_savedInBuiltInFolder('other')
        : bookmarkFolderSentence(
            folder.guid,
            folder.title,
            named: l10n.bookmarks_savedInFolder,
            builtIn: l10n.bookmarks_savedInBuiltInFolder,
          ),
    action: SnackBarAction(
      label: l10n.common_edit,
      onPressed: () => unawaited(_pushEditor(repository, resolveHost, guid)),
    ),
  );
}

Future<void> _pushEditor(
  BookmarksRepository repository,
  BookmarkHostResolver resolveHost,
  String guid,
) async {
  final entry = (await repository.getEntries([guid])).firstOrNull;
  final host = await resolveHost();
  if (entry == null || host == null || !host.mounted) return;

  await GoRouter.of(host).push(
    BookmarkEntryEditRoute(bookmarkEntry: jsonEncode(entry.toJson())).location,
  );
}

/// The bookmarks of [url], or null when storage could not say; that is
/// reported from [resolveHost] with [failure].
Future<List<BookmarkEntry>?> pageBookmarkCopies(
  BookmarksRepository repository,
  BookmarkHostResolver resolveHost,
  Uri url, {
  required String Function(AppLocalizations l10n) failure,
}) async {
  try {
    return await repository.entriesWithUrl(url);
  } catch (e, s) {
    logger.e("Looking up the page's bookmarks failed", error: e, stackTrace: s);
    await resolveHost.say(failure, failed: true);
    return null;
  }
}

/// Opens the editor for the page at [url]: its bookmark when it has one, the
/// copy the user picks when it has several, or a new bookmark named [title]
/// when it has none. Repeating it never removes or duplicates anything.
///
/// The chooser shows the copies as they were when it opened. The editor gets
/// the chosen one as it is once chosen, and only while it still points at
/// this page. One that sync changed or deleted meanwhile is not this page's
/// bookmark any more: that is said, and no other copy is opened in its place,
/// since the user's next save or delete would land on one they did not pick.
Future<void> openPageBookmarkEditor(
  ProviderRead read,
  BookmarkHostResolver resolveHost, {
  required Uri url,
  required String title,
}) async {
  final repository = read(bookmarksRepositoryProvider.notifier);

  String? chosenGuid;
  while (true) {
    final copies = await pageBookmarkCopies(
      repository,
      resolveHost,
      url,
      failure: (l10n) => l10n.bookmarks_loadFailedTitle,
    );
    if (copies == null) return;

    final host = await resolveHost();
    if (host == null || !host.mounted) return;

    final BookmarkEntry? entry;
    if (chosenGuid != null) {
      entry = copies.firstWhereOrNull((copy) => copy.guid == chosenGuid);
      if (entry == null) {
        ui_helper.showInfoMessage(
          host,
          AppLocalizations.of(host).bookmarks_chosenCopyGone,
        );
        return;
      }
    } else if (copies.length <= 1) {
      entry = copies.firstOrNull;
    } else {
      final choice = await showChooseBookmarkCopyDialog(
        host,
        copies: copies,
        mode: BookmarkCopyChooserMode.edit,
      );
      if (choice is! SingleBookmarkCopy) return;
      chosenGuid = choice.entry.guid;
      continue;
    }

    await GoRouter.of(host).push(
      entry != null
          ? BookmarkEntryEditRoute(
              bookmarkEntry: jsonEncode(entry.toJson()),
            ).location
          : BookmarkEntryAddRoute(
              bookmarkInfo: jsonEncode(
                BookmarkInfo(title: title, url: url.toString()).encode(),
              ),
            ).location,
    );
    return;
  }
}

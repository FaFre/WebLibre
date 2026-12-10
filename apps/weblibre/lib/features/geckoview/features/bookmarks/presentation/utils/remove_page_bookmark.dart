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
import 'package:weblibre/core/providers/provider_read.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_item.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/repositories/bookmarks.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/dialogs/choose_bookmark_copy_dialog.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/dialogs/remove_all_bookmark_copies_dialog.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_undo.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/page_bookmark_actions.dart';

/// Removes the bookmark of the page at [url], the way every "remove bookmark"
/// toggle does: the toolbar button and its long-press menu, the gesture and
/// shortcut, and the Small Web bar.
///
/// One copy is removed straight away. Several (synced ones, a Floccus folder
/// next to Mobile) open the copy chooser, which lists each with its folder,
/// and only the copy picked goes, or all of them after a confirmation that
/// repeats the count. Either way it is undoable.
///
/// Only what the user saw is deleted: the guids shown are kept, and after the
/// confirmation only those still saved under [url] go. A copy that arrives
/// while the sheet is open stays, one that vanished is skipped, and one whose
/// address changed meanwhile is left alone.
///
/// Sheets and snackbars come from [resolveHost], asked again after every
/// await. With no host nothing is removed: there would be nowhere to ask which
/// copy, nor to say what happened.
Future<void> removePageBookmark(
  ProviderRead read,
  BookmarkHostResolver resolveHost,
  Uri url,
) async {
  // Read before the first await: a widget's [read] may be disposed later.
  final repository = read(bookmarksRepositoryProvider.notifier);

  final ready = await resolveHost();
  if (ready == null || !ready.mounted) return;

  final copies = await pageBookmarkCopies(
    repository,
    resolveHost,
    url,
    failure: (l10n) => l10n.bookmarks_deleteFailed,
  );
  if (copies == null) return;

  await removePageBookmarkCopies(repository, resolveHost, url, copies);
}

/// [removePageBookmark] once the page's bookmarks are known: [copies], as
/// storage had them a moment ago.
Future<void> removePageBookmarkCopies(
  BookmarksRepository repository,
  BookmarkHostResolver resolveHost,
  Uri url,
  List<BookmarkEntry> copies,
) async {
  if (copies.isEmpty) return;

  final Set<String> shown;
  if (copies.length == 1) {
    shown = {copies.single.guid};
  } else {
    final host = await resolveHost();
    if (host == null || !host.mounted) return;

    final choice = await showChooseBookmarkCopyDialog(
      host,
      copies: copies,
      mode: BookmarkCopyChooserMode.remove,
    );

    switch (choice) {
      case null:
        return;
      case SingleBookmarkCopy(:final entry):
        shown = {entry.guid};
      case AllBookmarkCopies():
        final confirmHost = await resolveHost();
        if (confirmHost == null || !confirmHost.mounted) return;
        final confirmed = await showRemoveAllBookmarkCopiesDialog(
          confirmHost,
          count: copies.length,
        );
        if (!confirmed) return;
        shown = {for (final copy in copies) copy.guid};
    }
  }

  final deleteHost = await resolveHost();
  if (deleteHost == null || !deleteHost.mounted) return;

  final point = await deleteBookmarkEntriesWithUndo(
    repository,
    resolveHost,
    shown,
    message: (l10n, count) => l10n.bookmarks_removedPageCount(count),
    // Storage may have changed while the sheets were up: each entry is read
    // again as it goes, so one that vanished is skipped and one whose address
    // changed keeps its bookmark.
    onlyWithUrl: url,
  );
  // Every chosen copy vanished or moved to another address meanwhile:
  // nothing was removed, which a gesture or shortcut would not show at all.
  if (point != null && point.count == 0 && point.failed == 0) {
    await resolveHost.say((l10n) => l10n.bookmarks_chosenCopyGone);
  }
}

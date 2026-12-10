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
import 'package:flutter/widgets.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_item.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

extension BookmarkFolderL10n on BookmarkFolder {
  /// The folder's name: a built-in root's translated one, the stored one, or a
  /// placeholder for a folder that has none.
  String displayTitle(BuildContext context) =>
      bookmarkFolderDisplayTitle(AppLocalizations.of(context), guid, title);
}

/// What [BookmarkFolderL10n.displayTitle] shows, for code holding a folder's
/// guid and stored title rather than a [BookmarkFolder].
///
/// The roots are named here and not in storage: their stored titles are
/// whatever the client that created the profile wrote, and sync never renames
/// them.
String bookmarkFolderDisplayTitle(
  AppLocalizations l10n,
  String guid,
  String title,
) => switch (BookmarkRoot.fromId(guid)) {
  BookmarkRoot.root => l10n.bookmarks_title,
  BookmarkRoot.mobile => l10n.bookmarks_rootMobile,
  BookmarkRoot.toolbar => l10n.bookmarks_rootToolbar,
  BookmarkRoot.menu => l10n.bookmarks_rootMenu,
  BookmarkRoot.unfiled => l10n.bookmarks_rootOther,
  null => title.isNotEmpty ? title : l10n.bookmarks_unnamedFolder,
};

/// [path] (from `getFolderPath`) as one line, "Mobile Bookmarks › Work", for
/// a folder field or a copy's location. The invisible root is left out unless
/// it is all there is.
///
/// Folder names joined by a separator, not a sentence, so nothing here is
/// assembled from translated fragments.
String bookmarkFolderPathLabel(
  AppLocalizations l10n,
  List<BookmarkFolder> path,
) {
  final shown = path.where((folder) => folder.guid != BookmarkRoot.root.id);
  final folders = shown.isEmpty ? path : shown;
  return folders
      .map(
        (folder) => bookmarkFolderDisplayTitle(l10n, folder.guid, folder.title),
      )
      .join(' › ');
}

/// A sentence about the folder [guid] (stored title [title]) that never puts
/// a translated name into another message.
///
/// A folder's own name is user data and goes in through [named]. The built-in
/// folders, and a folder without a name, have their name translated, so each
/// is a whole sentence of its own, picked by [builtIn] with an ICU `select`
/// on `mobile`, `toolbar`, `menu`, `unfiled` or `unnamed`. Anything else
/// (the top level, which nothing is saved into) gets `other`.
String bookmarkFolderSentence(
  String guid,
  String title, {
  required String Function(String name) named,
  required String Function(String selector) builtIn,
}) => switch (BookmarkRoot.fromId(guid)) {
  BookmarkRoot.mobile => builtIn('mobile'),
  BookmarkRoot.toolbar => builtIn('toolbar'),
  BookmarkRoot.menu => builtIn('menu'),
  BookmarkRoot.unfiled => builtIn('unfiled'),
  BookmarkRoot.root => builtIn('other'),
  null => title.isEmpty ? builtIn('unnamed') : named(title),
};

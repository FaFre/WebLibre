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
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/design/display_features.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

/// Confirms deleting a folder and everything inside it, or a selection with
/// at least one folder in it ([selectedCount] items).
///
/// [bookmarkCount] is how many bookmarks go with it, counted in storage; null
/// when counting failed. The list only shows one level at a time, so the
/// contents of a folder are usually off screen when this is asked.
///
/// Unlike deleting bookmarks, this cannot be undone, and says so: storage
/// cannot capture a folder and delete it in one step, so there would be no way
/// to be sure an undo brings back exactly what went.
Future<bool?> showDeleteFolderDialog(
  BuildContext context, {
  required int? bookmarkCount,
  int selectedCount = 1,
}) {
  return showDialog<bool?>(
    context: context,
    anchorPoint: preferredAnchorPoint(MediaQuery.of(context)),
    builder: (BuildContext context) {
      final l10n = AppLocalizations.of(context);
      final single = selectedCount == 1;

      return AlertDialog(
        icon: const Icon(Icons.warning),
        title: Text(
          single
              ? l10n.bookmarks_deleteFolderTitle
              : l10n.bookmarks_deleteItemsTitle(selectedCount),
        ),
        // No count at all rather than "0 bookmarks" or "empty": with none,
        // there can still be subfolders and separators, which go too.
        content: Text(switch ((bookmarkCount, single)) {
          (null || 0, true) => l10n.bookmarks_deleteFolderContentNoCount,
          (null || 0, false) => l10n.bookmarks_deleteItemsContentNoCount,
          (final count?, true) => l10n.bookmarks_deleteFolderContent(count),
          (final count?, false) => l10n.bookmarks_deleteItemsContent(count),
        }),
        actions: <Widget>[
          TextButton(
            onPressed: () {
              Navigator.pop(context, false);
            },
            child: Text(l10n.common_cancel),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context, true);
            },
            child: Text(l10n.common_delete),
          ),
        ],
      );
    },
  );
}

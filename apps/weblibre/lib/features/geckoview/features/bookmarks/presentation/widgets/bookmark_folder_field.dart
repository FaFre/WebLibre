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
import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/bookmarks.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/dialogs/select_bookmark_folder_dialog.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_item_l10n.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

/// The folder an editor saves into, shown as its path. Tapping it opens the
/// folder picker.
///
/// [movingFolderGuids] is the folder being edited, when it is a folder: it
/// cannot go inside itself. While not [enabled], as while the editor saves,
/// the picker cannot be opened.
class BookmarkFolderField extends ConsumerWidget {
  final ValueNotifier<String> folderGuid;
  final Set<String> movingFolderGuids;
  final bool enabled;

  const BookmarkFolderField({
    super.key,
    required this.folderGuid,
    this.movingFolderGuids = const {},
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    // The value is kept while the path reloads after a bookmark change, so
    // the field does not flash "Loading" every time; `whenData` would drop it.
    final path = ref.watch(
      bookmarkFolderPathProvider(folderGuid.value).select(
        (value) => (
          folders: EquatableValue(value.value),
          settled: value.hasValue,
          failed: value.hasError,
        ),
      ),
    );

    final subtitle = switch (path) {
      (folders: EquatableValue(value: final folders?), settled: _, failed: _) =>
        bookmarkFolderPathLabel(l10n, folders),
      (failed: true, folders: _, settled: _) =>
        l10n.bookmarks_loadFoldersFailedTitle,
      (settled: true, folders: _, failed: _) =>
        l10n.bookmarks_destinationMissing,
      _ => l10n.common_loading,
    };

    return ListTile(
      contentPadding: EdgeInsets.zero,
      enabled: enabled,
      leading: const Icon(MdiIcons.folder),
      title: Text(l10n.bookmarks_folderLabel),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () async {
        final picked = await showSelectBookmarkFolderDialog(
          context,
          purpose: BookmarkFolderPickerPurpose.select,
          movingFolderGuids: movingFolderGuids,
          initialFolderGuid: folderGuid.value,
        );
        // The editor owning [folderGuid] may have closed meanwhile.
        if (picked != null && context.mounted) folderGuid.value = picked;
      },
    );
  }
}

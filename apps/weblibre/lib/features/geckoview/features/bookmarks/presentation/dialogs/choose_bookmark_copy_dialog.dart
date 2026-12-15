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
import 'dart:math' as math;

import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/design/display_features.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_item.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/bookmarks.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_item_l10n.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/sheet_snack_bar_host.dart';

/// What the copy chooser is asked for.
enum BookmarkCopyChooserMode {
  /// Pick the copy to remove, or remove them all.
  remove,

  /// Pick the copy to edit.
  edit,
}

/// The answer of [showChooseBookmarkCopyDialog].
sealed class BookmarkCopyChoice {
  const BookmarkCopyChoice();
}

/// One copy, the one tapped.
final class SingleBookmarkCopy extends BookmarkCopyChoice {
  final BookmarkEntry entry;
  const SingleBookmarkCopy(this.entry);
}

/// Every copy the sheet listed, and only those.
final class AllBookmarkCopies extends BookmarkCopyChoice {
  const AllBookmarkCopies();
}

/// Lists the [copies] of one page with the folder each one is in, so the user
/// picks which one an action is for. Completes with the choice, or null when
/// dismissed.
///
/// The sheet only shows what it was given: a copy saved while it is open is
/// not in it, and [AllBookmarkCopies] means the ones listed.
Future<BookmarkCopyChoice?> showChooseBookmarkCopyDialog(
  BuildContext context, {
  required List<BookmarkEntry> copies,
  required BookmarkCopyChooserMode mode,
}) {
  return showAppBottomSheet<BookmarkCopyChoice>(
    context: context,
    anchorPoint: preferredAnchorPoint(MediaQuery.of(context)),
    isScrollControlled: true,
    builder: (context) => _ChooseBookmarkCopySheet(copies: copies, mode: mode),
  );
}

class _ChooseBookmarkCopySheet extends StatelessWidget {
  final List<BookmarkEntry> copies;
  final BookmarkCopyChooserMode mode;

  const _ChooseBookmarkCopySheet({required this.copies, required this.mode});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final mediaQuery = MediaQuery.of(context);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(switch (mode) {
              BookmarkCopyChooserMode.remove =>
                l10n.bookmarks_copiesRemoveTitle,
              BookmarkCopyChooserMode.edit => l10n.bookmarks_copiesEditTitle,
            }, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              l10n.bookmarks_copiesSavedCount(copies.length),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: math.max(
                    240.0,
                    (mediaQuery.size.height - mediaQuery.viewInsets.bottom) *
                        0.5,
                  ),
                ),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: copies.length,
                  itemBuilder: (context, index) => _CopyTile(
                    entry: copies[index],
                    mode: mode,
                    onTap: () => Navigator.pop(
                      context,
                      SingleBookmarkCopy(copies[index]),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            // One line where it fits; on a narrow phone, or with a long
            // translation, the buttons stack instead of running off the edge.
            OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.end,
              overflowSpacing: 4,
              children: [
                if (mode == BookmarkCopyChooserMode.remove)
                  TextButton.icon(
                    onPressed: () =>
                        Navigator.pop(context, const AllBookmarkCopies()),
                    icon: const Icon(MdiIcons.bookmarkRemove),
                    label: Text(l10n.bookmarks_copiesRemoveAll(copies.length)),
                  )
                else
                  // Keeps Cancel at the end when it is the only button.
                  const SizedBox.shrink(),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(l10n.common_cancel),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CopyTile extends ConsumerWidget {
  final BookmarkEntry entry;
  final BookmarkCopyChooserMode mode;
  final VoidCallback onTap;

  const _CopyTile({
    required this.entry,
    required this.mode,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final parentGuid = entry.parentGuid;
    // Settled once the lookup answered: with no path for a folder that is
    // gone, or with an error.
    final (path, settled) = ref.watch(
      bookmarkFolderPathProvider(parentGuid ?? '').select(
        (value) =>
            (EquatableValue(value.value), value.hasValue || value.hasError),
      ),
    );

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(MdiIcons.folder),
      title: Text(switch ((path.value, settled)) {
        (final path?, _) => bookmarkFolderPathLabel(l10n, path),
        (null, true) => l10n.bookmarks_copyFolderUnknown,
        (null, false) => l10n.common_loading,
      }),
      subtitle: Text(entry.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: Icon(switch (mode) {
        BookmarkCopyChooserMode.remove => MdiIcons.bookmarkRemove,
        BookmarkCopyChooserMode.edit => Icons.edit,
      }),
      onTap: onTap,
    );
  }
}

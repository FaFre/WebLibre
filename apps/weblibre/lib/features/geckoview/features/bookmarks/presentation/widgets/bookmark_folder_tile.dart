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
import 'dart:convert';

import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_item.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/utils/bookmark_tree_utils.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_item_l10n.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_list_actions.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/hooks/menu_controller.dart';

/// One folder in the bookmark list. Tapping the row opens it; the chevron
/// shows its contents inline instead; ⋮ holds the rest. Built-in folders can
/// be neither selected, moved nor deleted.
class BookmarkFolderTile extends HookConsumerWidget {
  final BookmarkFolder folder;

  /// The folder the list shows, which tapping does not open a second time.
  final String entryGuid;

  final bool selectionMode;
  final bool isSelected;
  final bool isExpanded;

  /// Also what a long press does: it starts selecting with this row.
  final VoidCallback onToggleSelected;
  final VoidCallback onToggleExpanded;

  /// What a selection is dragged by, beside the checkbox; a blank of its size
  /// on a row that has none while others do. Built-in folders show neither.
  final Widget? dragHandle;

  const BookmarkFolderTile({
    super.key,
    required this.folder,
    required this.entryGuid,
    required this.selectionMode,
    required this.isSelected,
    required this.isExpanded,
    required this.onToggleSelected,
    required this.onToggleExpanded,
    this.dragHandle,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final controller = useMenuController();
    final menuCallbacks = useBackClosesMenu(controller);
    final isRoot = bookmarkRootIds.contains(folder.guid);
    final icon = Icon(isExpanded ? MdiIcons.folderOpen : MdiIcons.folder);

    if (selectionMode) {
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: 4.0),
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: icon,
          ),
          title: Text(folder.displayTitle(context)),
          trailing: isRoot
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ?dragHandle,
                    Checkbox(
                      value: isSelected,
                      onChanged: (_) => onToggleSelected(),
                    ),
                  ],
                ),
          onTap: isRoot ? null : onToggleSelected,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 4.0),
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: icon,
        ),
        title: Text(folder.displayTitle(context)),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Whether a folder has children is unknown until it is opened, so
            // every folder offers the toggle.
            IconButton(
              tooltip: isExpanded
                  ? l10n.bookmarks_tooltipCollapse
                  : l10n.bookmarks_tooltipExpand,
              onPressed: onToggleExpanded,
              icon: Icon(isExpanded ? Icons.expand_less : Icons.expand_more),
            ),
            MenuAnchor(
              controller: controller,
              onOpen: menuCallbacks.onOpen,
              onClose: menuCallbacks.onClose,
              builder: (context, controller, child) => IconButton(
                tooltip: l10n.bookmarks_tooltipEntryActions,
                onPressed: () {
                  if (controller.isOpen) {
                    controller.close();
                  } else {
                    controller.open();
                  }
                },
                icon: const Icon(MdiIcons.dotsVertical),
              ),
              menuChildren: [
                MenuItemButton(
                  leadingIcon: const Icon(MdiIcons.tabPlus),
                  child: Text(l10n.bookmarks_actionOpenAll),
                  // Outlives this row: a large folder loads for a while.
                  onPressed: () =>
                      openAllInFolder(context, ref.container.read, folder),
                ),
                if (!isRoot) ...[
                  MenuItemButton(
                    leadingIcon: const Icon(MdiIcons.folderMove),
                    child: Text(l10n.bookmarks_actionMove),
                    onPressed: () => moveBookmarkItems(context, ref.read, [
                      folder,
                    ], initialFolderGuid: folder.parentGuid),
                  ),
                  if (canMoveContentsUp(folder))
                    MenuItemButton(
                      leadingIcon: const Icon(MdiIcons.folderArrowUp),
                      child: Text(l10n.bookmarks_actionMoveContentsUp),
                      onPressed: () =>
                          moveFolderContentsUp(context, ref.read, folder),
                    ),
                  MenuItemButton(
                    leadingIcon: const Icon(MdiIcons.folderEdit),
                    child: Text(l10n.common_edit),
                    onPressed: () async {
                      await BookmarkFolderEditRoute(
                        folder: jsonEncode(folder.toJson()),
                      ).push(context);
                    },
                  ),
                  MenuItemButton(
                    leadingIcon: const Icon(Icons.delete),
                    child: Text(l10n.common_delete),
                    onPressed: () =>
                        deleteBookmarkFolder(context, ref.read, folder),
                  ),
                ],
                MenuItemButton(
                  leadingIcon: const Icon(MdiIcons.folderPlus),
                  child: Text(l10n.bookmarks_actionAddSubfolder),
                  onPressed: () async {
                    await BookmarkFolderAddRoute(
                      parentGuid: folder.guid,
                    ).push(context);
                  },
                ),
                MenuItemButton(
                  leadingIcon: const Icon(MdiIcons.bookmarkPlus),
                  child: Text(l10n.bookmarks_actionAddBookmark),
                  onPressed: () async {
                    await BookmarkEntryAddRoute(
                      bookmarkInfo: jsonEncode(
                        BookmarkInfo(parentGuid: folder.guid).encode(),
                      ),
                    ).push(context);
                  },
                ),
              ],
            ),
          ],
        ),
        onTap: () async {
          if (folder.guid != entryGuid) {
            await BookmarkListRoute(entryGuid: folder.guid).push(context);
          }
        },
        onLongPress: isRoot ? null : onToggleSelected,
      ),
    );
  }
}

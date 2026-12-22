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
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_item.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_list_actions.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/hooks/menu_controller.dart';
import 'package:weblibre/presentation/widgets/uri_breadcrumb.dart';
import 'package:weblibre/presentation/widgets/url_icon.dart';

/// One bookmark in the bookmark list: tap to open, long press to start
/// selecting, ⋮ for the rest. In selection mode it is a checkbox row.
class BookmarkEntryTile extends HookConsumerWidget {
  final BookmarkEntry bookmark;
  final bool selectionMode;
  final bool isSelected;

  /// Also what a long press does: it starts selecting with this row.
  final VoidCallback onToggleSelected;

  /// False for a row shown only until something replaces it, such as the
  /// last query's results while the next one loads: drawn disabled, and
  /// nothing it offers can be done.
  final bool enabled;

  /// What a selection is dragged by, beside the checkbox; a blank of its size
  /// on a row that has none while others do.
  final Widget? dragHandle;

  const BookmarkEntryTile({
    super.key,
    required this.bookmark,
    required this.selectionMode,
    required this.isSelected,
    required this.onToggleSelected,
    this.enabled = true,
    this.dragHandle,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final controller = useMenuController();
    final menuCallbacks = useBackClosesMenu(controller);

    if (selectionMode) {
      return ListTile(
        enabled: enabled,
        // The checkbox where the ⋮ button is otherwise.
        contentPadding: const EdgeInsetsDirectional.only(end: 4),
        leading: UrlIcon([bookmark.url], iconSize: 34.0, allowSiteLookup: true),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ?dragHandle,
            Checkbox(
              value: isSelected,
              onChanged: enabled ? (_) => onToggleSelected() : null,
            ),
          ],
        ),
        title: Text(
          bookmark.title,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: UriBreadcrumb(uri: bookmark.url),
        onTap: onToggleSelected,
      );
    }

    return ListTile(
      enabled: enabled,
      // Its ⋮ icon 16 from the edge, as an M3 list item's trailing icon and
      // as in folder rows (4 + the button's own 12).
      contentPadding: const EdgeInsetsDirectional.only(end: 4),
      leading: UrlIcon([bookmark.url], iconSize: 34.0, allowSiteLookup: true),
      trailing: MenuAnchor(
        controller: controller,
        onOpen: menuCallbacks.onOpen,
        onClose: menuCallbacks.onClose,
        builder: (context, controller, child) => IconButton(
          tooltip: l10n.bookmarks_tooltipEntryActions,
          onPressed: !enabled
              ? null
              : () {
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
            leadingIcon: const Icon(MdiIcons.openInNew),
            child: Text(l10n.common_open),
            onPressed: () async {
              if (await askHowToOpenBookmark(context, bookmark.url) != null &&
                  context.mounted) {
                const BrowserRoute().go(context);
              }
            },
          ),
          MenuItemButton(
            leadingIcon: const Icon(MdiIcons.tabPlus),
            child: Text(l10n.bookmarks_actionOpenInNewTab),
            onPressed: () => openBookmarkInNewTab(
              context,
              ref.read,
              bookmark.url,
              selectTab: true,
            ),
          ),
          MenuItemButton(
            leadingIcon: const Icon(MdiIcons.tab),
            child: Text(l10n.bookmarks_actionOpenInBackground),
            onPressed: () => openBookmarkInNewTab(
              context,
              ref.read,
              bookmark.url,
              selectTab: false,
            ),
          ),
          MenuItemButton(
            leadingIcon: const Icon(MdiIcons.incognito),
            child: Text(l10n.bookmarks_actionOpenInPrivateTab),
            onPressed: () => openBookmarkInNewTab(
              context,
              ref.read,
              bookmark.url,
              selectTab: true,
              private: true,
            ),
          ),
          MenuItemButton(
            leadingIcon: const Icon(MdiIcons.contentCopy),
            child: Text(l10n.bookmarks_actionCopyLink),
            onPressed: () => copyBookmarkLinks([bookmark.url]),
          ),
          MenuItemButton(
            leadingIcon: const Icon(Icons.share),
            child: Text(l10n.bookmarks_actionShare),
            onPressed: () async {
              await SharePlus.instance.share(
                ShareParams(text: bookmark.url.toString()),
              );
            },
          ),
          MenuItemButton(
            leadingIcon: const Icon(MdiIcons.folderMove),
            child: Text(l10n.bookmarks_actionMove),
            onPressed: () => moveBookmarkItems(context, ref.read, [
              bookmark,
            ], initialFolderGuid: bookmark.parentGuid),
          ),
          MenuItemButton(
            leadingIcon: const Icon(Icons.edit),
            child: Text(l10n.common_edit),
            onPressed: () async {
              await BookmarkEntryEditRoute(
                bookmarkEntry: jsonEncode(bookmark.toJson()),
              ).push(context);
            },
          ),
          MenuItemButton(
            leadingIcon: const Icon(MdiIcons.bookmarkRemove),
            child: Text(l10n.common_delete),
            // No confirmation: the snackbar offers Undo.
            onPressed: () => deleteBookmarkItems(context, ref.read, [bookmark]),
          ),
        ],
      ),
      title: Text(bookmark.title, maxLines: 3, overflow: TextOverflow.ellipsis),
      // A long press anywhere on the row starts selecting, the address too.
      subtitle: UriBreadcrumb(
        uri: bookmark.url,
        tooltipTriggerMode: TooltipTriggerMode.manual,
      ),
      onTap: () => openBookmark(context, ref.read, bookmark.url),
      onLongPress: onToggleSelected,
    );
  }
}

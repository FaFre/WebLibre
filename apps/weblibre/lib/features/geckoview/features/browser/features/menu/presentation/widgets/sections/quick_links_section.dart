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

import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/domain/entities/menu_layout.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/utils/menu_layout_l10n.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/widgets/menu_card.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/dialogs/delete_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/utils/container_actions.dart';
import 'package:weblibre/features/small_web/presentation/controllers/small_web_mode_controller.dart';

/// Icon grid of the browser's other screens.
///
/// Laid out at a fixed four per row: the width each tile gets is derived from
/// the space available, so the grid already adapts without the row count being
/// something the user has to decide.
class QuickLinksSection extends ConsumerWidget {
  final List<MenuItemType> items;

  static const _spacing = 8.0;
  static const _itemsPerRow = 4;

  const QuickLinksSection({super.key, required this.items});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final links = [
      for (final item in items)
        if (_destinations.contains(item)) item,
    ];

    if (links.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: menuSectionSpacing),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width =
              (constraints.maxWidth - _spacing * (_itemsPerRow - 1)) /
              _itemsPerRow;

          return Wrap(
            spacing: _spacing,
            runSpacing: _spacing,
            children: [
              for (final link in links)
                SizedBox(
                  width: width,
                  child: _QuickLinkTile(
                    icon: link.icon,
                    label: link.label(context),
                    onTap: () => _open(context, ref, link),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  /// The rows this grid knows how to open. Their icons and labels come from
  /// [MenuItemType] itself, so the grid and the arrangement UI cannot drift.
  static const _destinations = {
    MenuItemType.history,
    MenuItemType.bookmarks,
    MenuItemType.downloads,
    MenuItemType.bangs,
    MenuItemType.feeds,
    MenuItemType.smallWeb,
    MenuItemType.clearData,
  };

  Future<void> _open(
    BuildContext context,
    WidgetRef ref,
    MenuItemType item,
  ) async {
    switch (item) {
      case MenuItemType.history:
        Navigator.pop(context);
        await const HistoryRoute().push(context);
      case MenuItemType.bookmarks:
        Navigator.pop(context);
        await BookmarkListRoute(entryGuid: BookmarkRoot.root.id).push(context);
      case MenuItemType.downloads:
        Navigator.pop(context);
        await const HistoryDownloadsRoute().push(context);
      case MenuItemType.bangs:
        Navigator.pop(context);
        await const BangMenuRoute().push(context);
      case MenuItemType.feeds:
        Navigator.pop(context);
        await context.push(FeedListRoute().location);
      case MenuItemType.smallWeb:
        final smallWeb = ref.read(smallWebModeControllerProvider.notifier);
        // Resolved before the menu closes: an isolated Small Web tab can be
        // refused by its container, and says so after the menu is gone. The
        // menu closes once, though entering runs again after "Resume and
        // open".
        var menuOpen = true;
        await openUnlessContainerRefuses(context, ref.read, () {
          if (menuOpen) {
            menuOpen = false;
            Navigator.pop(context);
          }
          return smallWeb.enter();
        });
      case MenuItemType.clearData:
        Navigator.pop(context);
        await showDeleteDataDialog(context);
      default:
        break;
    }
  }
}

class _QuickLinkTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _QuickLinkTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Material(
      color: colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: colorScheme.onSurface),
              const SizedBox(height: 8),
              Text(
                label,
                style: TextStyle(color: colorScheme.onSurface, fontSize: 12),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

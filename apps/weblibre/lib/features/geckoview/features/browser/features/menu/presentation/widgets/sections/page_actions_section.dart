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

import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/browser_actions/data/models/browser_action.dart';
import 'package:weblibre/features/geckoview/domain/controllers/bottom_sheet.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_detail_state.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/page_bookmark.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_undo.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/page_bookmark_actions.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/domain/entities/menu_layout.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/domain/providers/page_action_availability.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/utils/menu_layout_l10n.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/widgets/menu_card.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/translation_bottom_sheet.dart';
import 'package:weblibre/features/geckoview/features/find_in_page/presentation/controllers/find_in_page.dart';
import 'package:weblibre/features/geckoview/features/pwa/presentation/widgets/pwa_install_button.dart';
import 'package:weblibre/features/keyboard_shortcuts/presentation/widgets/keyboard_shortcut_hint.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/hooks/cached_future.dart';

/// Actions on the page in front of the user.
///
/// Whether a row applies is decided here rather than inside the row, because
/// the card draws the dividers between its rows: a row that hides itself would
/// otherwise leave the separator it was sitting under behind.
class PageActionsSection extends HookConsumerWidget {
  final String selectedTabId;
  final List<MenuItemType> items;

  static final _appLinksService = GeckoAppLinksService();

  const PageActionsSection({
    super.key,
    required this.selectedTabId,
    required this.items,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final tabUrl = ref.watch(
      tabStateProvider(selectedTabId).select((s) => s?.url),
    );
    final availability = ref.watch(
      pageActionAvailabilityProvider(
        selectedTabId,
        translateInLayout: items.contains(MenuItemType.translatePage),
        addToHomeScreenInLayout: items.contains(MenuItemType.addToHomeScreen),
      ),
    );
    final pageBookmarkUrl = ref.watch(pageBookmarkUrlProvider(selectedTabId));
    // Answered by a storage lookup keyed on the URL. Unknown until it settles,
    // and then the row offers to add, which the editor never duplicates.
    final isBookmarked =
        ref.watch(
          pageBookmarkedProvider(
            items.contains(MenuItemType.addBookmark) ? selectedTabId : null,
          ),
        ) ??
        false;
    final isInstallable = availability.installable;
    final isShortcutable = availability.shortcutable;

    // Resolving an app link is a native round trip, so it is only started when
    // the row that shows the result is actually part of the layout. The hook
    // itself stays unconditional; it is the work it schedules that is skipped.
    final appLinkUrl = items.contains(MenuItemType.openInApp) ? tabUrl : null;
    final appLink = useCachedFuture(
      () => appLinkUrl != null
          ? _appLinksService.resolveAppLink(appLinkUrl)
          : Future<AppLinkTarget?>.value(null),
      [appLinkUrl],
    );

    final tiles = <MenuItemType, Widget>{};

    for (final item in items) {
      switch (item) {
        case MenuItemType.addBookmark:
          tiles[item] = ListTile(
            leading: Icon(
              isBookmarked ? MdiIcons.bookmark : MdiIcons.bookmarkPlus,
            ),
            title: Text(
              isBookmarked ? l10n.menu_itemEditBookmark : item.label(context),
            ),
            trailing: const KeyboardShortcutHint(BrowserAction.toggleBookmark),
            onTap: () async {
              final tabState = ref.read(tabStateProvider(selectedTabId));
              final url = pageBookmarkUrl ?? tabState?.url;
              if (tabState == null || url == null) return;
              final host = rootNavigatorHost(context);
              Navigator.pop(context);
              await openPageBookmarkEditor(
                ref.read,
                host,
                url: url,
                title: tabState.titleOrAuthority,
              );
            },
          );

        case MenuItemType.findInPage:
          if (!availability.findInPage) continue;

          tiles[item] = ListTile(
            leading: const Icon(Icons.search),
            title: Text(item.label(context)),
            trailing: const KeyboardShortcutHint(BrowserAction.findInPage),
            onTap: () {
              ref.read(bottomSheetControllerProvider.notifier).requestDismiss();
              ref
                  .read(findInPageControllerProvider(selectedTabId).notifier)
                  .show();
              Navigator.pop(context);
            },
          );

        case MenuItemType.translatePage:
          if (!availability.translate) continue;

          tiles[item] = _TranslatePageTile(selectedTabId: selectedTabId);

        case MenuItemType.addToHomeScreen:
          if (!isInstallable && !isShortcutable) continue;

          tiles[item] = ListTile(
            leading: const Icon(Icons.add_to_home_screen),
            title: Text(item.label(context)),
            onTap: () async {
              if (isInstallable) {
                // Site has a valid manifest — use the PWA install flow.
                await showPwaInstallDialog(context, ref);
              } else {
                // No manifest — offer a plain shortcut instead.
                await showShortcutInstallDialog(context, ref);
              }
              if (context.mounted) Navigator.pop(context);
            },
          );

        case MenuItemType.openInApp:
          final target = appLink.data;
          if (target == null || appLinkUrl == null) continue;

          final appName = target.appName;
          tiles[item] = ListTile(
            leading: const Icon(Icons.open_in_new),
            title: Text(
              appName != null
                  ? l10n.menu_openInApp(appName)
                  : item.label(context),
            ),
            onTap: () async {
              final success = await _appLinksService.launchAppLink(appLinkUrl);
              if (success && context.mounted) Navigator.pop(context);
            },
          );

        default:
          continue;
      }
    }

    return buildMenuCard(
      context,
      children: [for (final item in items) ?tiles[item]],
    );
  }
}

class _TranslatePageTile extends ConsumerWidget {
  final String selectedTabId;

  const _TranslatePageTile({required this.selectedTabId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final isTranslated = ref.watch(
      tabTranslationStateProvider(
        selectedTabId,
      ).select((state) => state.isTranslated),
    );

    return ListTile(
      leading: Icon(
        Icons.translate,
        color: isTranslated ? Theme.of(context).colorScheme.primary : null,
      ),
      title: Text(
        isTranslated
            ? l10n.menu_pageTranslated
            : MenuItemType.translatePage.label(context),
      ),
      onTap: () async {
        Navigator.pop(context);
        if (context.mounted) {
          await showTranslationBottomSheet(
            context,
            selectedTabId: selectedTabId,
          );
        }
      },
    );
  }
}

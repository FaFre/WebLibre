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
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/domain/feature_policy/feature_policy.dart';
import 'package:weblibre/features/app_update/presentation/widgets/update_menu_row.dart';
import 'package:weblibre/features/geckoview/domain/providers/selected_tab.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/domain/entities/menu_layout.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/domain/providers/menu_layout.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/domain/providers/menu_visibility.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/widgets/menu_reorder_view.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/widgets/navigation_row.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/widgets/sections/about_section.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/widgets/sections/connection_section.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/widgets/sections/extensions_section.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/widgets/sections/page_actions_section.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/widgets/sections/profile_section.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/widgets/sections/quick_links_section.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/widgets/sections/quick_toggles_section.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/widgets/sections/tab_actions_section.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/browser_sheet_surface.dart';
import 'package:weblibre/presentation/widgets/fitted_pointer_scrollable_sheet.dart';
import 'package:weblibre/presentation/widgets/sheet_drag_handle.dart';
import 'package:weblibre/presentation/widgets/sheet_level_scope.dart';

/// Shows the combined browser menu as a modal bottom sheet.
Future<void> showBrowserMenuSheet(BuildContext context) {
  return showBrowserSheet(
    context: context,
    builder: (context) => const _BrowserMenuSheet(),
  );
}

/// Builders rather than widgets: a section the user switched off is never
/// constructed, so it never subscribes to its providers. Building them eagerly
/// would make a hidden Connection section keep watching the proxy runtime and a
/// hidden Extensions section keep watching the installed add-ons every time the
/// menu opens.
Map<MenuSectionType, Widget Function(MenuSectionEntry section)>
_buildSectionBuilders(
  String? selectedTabId, {
  required bool Function(MenuItemType type) itemShown,
}) {
  List<MenuItemType> types(MenuSectionEntry section) => [
    for (final type in section.visibleItemTypes)
      if (itemShown(type)) type,
  ];

  return {
    // The sections that act on a page only exist while one is in front. Left
    // out of the map rather than rendered empty, so their place in the user's
    // order is remembered without leaving a gap on the home screen.
    if (selectedTabId case final tabId?) ...{
      MenuSectionType.quickToggles: (section) =>
          QuickTogglesSection(selectedTabId: tabId, items: types(section)),
      MenuSectionType.pageActions: (section) =>
          PageActionsSection(selectedTabId: tabId, items: types(section)),
      // The only section whose rows open rows of their own, so the only one
      // handed the entries rather than just their types; their rows are
      // filtered the same way.
      MenuSectionType.tabActions: (section) => TabActionsSection(
        selectedTabId: tabId,
        items: [
          for (final item in section.visibleItems)
            if (itemShown(item.type))
              item.copyWith(
                items: [
                  for (final child in item.items)
                    if (itemShown(child.type)) child,
                ],
              ),
        ],
      ),
    },
    MenuSectionType.extensions: (_) => const ExtensionsSection(),
    MenuSectionType.quickLinks: (section) =>
        QuickLinksSection(items: types(section)),
    MenuSectionType.connection: (_) =>
        ConnectionSection(selectedTabId: selectedTabId),
    MenuSectionType.profile: (section) => ProfileSection(items: types(section)),
    MenuSectionType.about: (section) => AboutSection(items: types(section)),
  };
}

class _BrowserMenuSheet extends ConsumerWidget {
  const _BrowserMenuSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedTabId = ref.watch(selectedTabProvider);
    final reorderMode = ref.watch(menuReorderModeProvider);
    final isReordering = reorderMode.active;

    // The arrangement UI is navigation inside the sheet, so the system back
    // gesture has to unwind it a level at a time — out of a section, then out
    // of arranging — before the sheet itself is allowed to close. Dragging the
    // sheet down still dismisses it outright, which keeps a way out that does
    // not depend on stepping back through the levels.
    return SheetLevelScope(
      atRoot: !isReordering,
      onStepUp: () => ref.read(menuReorderModeProvider.notifier).stepBack(),
      // As tall as the menu, so one with sections switched off or left out on
      // the home screen does not open over a blank half sheet (#664).
      child: FittedPointerScrollableSheet(
        builder: (context, scrollController, contentEnd) {
          return BrowserSheetSurface(
            child: Column(
              children: [
                const SheetDragHandle(),

                // Pinned above the scrolling list: "Done" and the back arrow
                // are the only ways out of the arrangement UI, and a long
                // section's rows would otherwise carry them off screen.
                if (isReordering) ...[
                  const MenuReorderHeader(),
                  const Divider(height: 1),
                ],

                Expanded(
                  child: CustomScrollView(
                    controller: scrollController,
                    slivers: [
                      if (isReordering)
                        const MenuReorderView()
                      else
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          sliver: SliverMainAxisGroup(
                            slivers: [
                              // Pinned above the user's sections and outside
                              // the menu layout (8.3), spaced like a section.
                              const SliverToBoxAdapter(
                                child: AppUpdateMenuRow(),
                              ),
                              _MenuSections(selectedTabId: selectedTabId),
                            ],
                          ),
                        ),
                      contentEnd,
                    ],
                  ),
                ),

                // Persistent navigation row at the bottom. Chrome rather than a
                // section, so it stays out of the way while the menu is being
                // arranged.
                if (selectedTabId != null && !isReordering) ...[
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: MenuNavigationRow(selectedTabId: selectedTabId),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _MenuSections extends ConsumerWidget {
  final String? selectedTabId;

  const _MenuSections({required this.selectedTabId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = ref.watch(effectiveMenuLayoutProvider);
    final shownFeatures = ref.watch(shownFeaturesProvider);
    final connectionShown = ref.watch(
      menuConnectionSectionShownProvider(selectedTabId),
    );

    bool itemShown(MenuItemType type) => switch (type.feature) {
      final feature? => shownFeatures.contains(feature),
      null => true,
    };
    bool sectionShown(MenuSectionType type) =>
        type != MenuSectionType.connection || connectionShown;

    final builders = _buildSectionBuilders(selectedTabId, itemShown: itemShown);
    final drawn = [
      for (final section in layout)
        if (section.visible && sectionShown(section.type))
          if (builders[section.type] case final build?) build(section),
    ];

    return SliverList.list(
      children: [
        ...drawn,
        // Menu customization follows its feature; a menu with every section
        // switched off keeps the way back into the arrangement regardless.
        if (shownFeatures.contains(FeatureId.layoutMenuCustomization) ||
            drawn.isEmpty)
          const _CustomizeMenuButton(),
      ],
    );
  }
}

/// Entry into the arrangement UI: shown with menu customization, and always
/// for a menu whose sections are all switched off, so it stays configurable.
class _CustomizeMenuButton extends ConsumerWidget {
  const _CustomizeMenuButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;

    // Low emphasis on purpose: this is a settings affordance sitting at the end
    // of the user's menu, not an action the menu is asking for.
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: TextButton.icon(
          onPressed: () =>
              ref.read(menuReorderModeProvider.notifier).activate(),
          style: TextButton.styleFrom(
            foregroundColor: colorScheme.onSurfaceVariant,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          ),
          icon: const Icon(Icons.tune, size: 18),
          label: Text(
            AppLocalizations.of(context).menu_customizeMenuButton,
            style: Theme.of(context).textTheme.labelLarge,
          ),
        ),
      ),
    );
  }
}

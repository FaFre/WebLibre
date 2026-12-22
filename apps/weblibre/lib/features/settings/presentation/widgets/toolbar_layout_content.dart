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
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/providers/window_size_class.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/domain/feature_policy/feature_policy.dart';
import 'package:weblibre/features/settings/domain/hidden_settings.dart';
import 'package:weblibre/features/settings/presentation/controllers/save_settings.dart';
import 'package:weblibre/features/settings/presentation/utils/home_search_bar_placement_l10n.dart';
import 'package:weblibre/features/settings/presentation/utils/quick_tab_switcher_placement_l10n.dart';
import 'package:weblibre/features/settings/presentation/widgets/relative_distance_slider_tile.dart';
import 'package:weblibre/features/settings/presentation/widgets/settings_detail.dart';
import 'package:weblibre/features/settings/presentation/widgets/stops_slider_tile.dart';
import 'package:weblibre/features/settings/presentation/widgets/tab_bar_position_radio_group.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/utils/units_l10n.dart';
import 'package:weblibre/presentation/widgets/hidden_feature_gate.dart';

/// The parts of the toolbar the Toolbar & Layout screen groups its settings
/// by. Each is a section of the full list, and each is a part of the preview
/// that opens just its own settings.
enum ToolbarLayoutSection {
  tabBar,
  searchBar,
  contextualToolbar,
  quickTabSwitcher,

  /// The tab chips inside the quick tab switcher. Part of the switcher's
  /// section in the full list.
  tabChips,
  tabView,
}

List<SettingsSectionDefinition> toolbarLayoutSettingsSections(
  BuildContext context,
) {
  final l10n = AppLocalizations.of(context);

  return [
    toolbarLayoutSection(context, ToolbarLayoutSection.tabBar),
    toolbarLayoutSection(context, ToolbarLayoutSection.searchBar),
    toolbarLayoutSection(context, ToolbarLayoutSection.contextualToolbar),
    // One section in the list: the chips are what the switcher shows.
    SettingsSectionDefinition(
      title: l10n.settings_quickTabSwitcherSectionTitle,
      entries: [..._quickTabSwitcherEntries(l10n), ..._tabChipEntries(l10n)],
    ),
    toolbarLayoutSection(context, ToolbarLayoutSection.tabView),
  ];
}

/// The settings of one [section], as the preview opens them.
SettingsSectionDefinition toolbarLayoutSection(
  BuildContext context,
  ToolbarLayoutSection section,
) {
  final l10n = AppLocalizations.of(context);

  return switch (section) {
    ToolbarLayoutSection.tabBar => SettingsSectionDefinition(
      title: l10n.settings_tabBarSectionTitle,
      entries: _tabBarEntries(l10n),
    ),
    ToolbarLayoutSection.searchBar => SettingsSectionDefinition(
      title: l10n.settings_searchBarSectionTitle,
      entries: _searchBarEntries(l10n),
    ),
    ToolbarLayoutSection.contextualToolbar => SettingsSectionDefinition(
      title: l10n.settings_contextualToolbarSectionTitle,
      entries: _contextualToolbarEntries(l10n),
    ),
    ToolbarLayoutSection.quickTabSwitcher => SettingsSectionDefinition(
      title: l10n.settings_quickTabSwitcherSectionTitle,
      entries: _quickTabSwitcherEntries(l10n),
    ),
    ToolbarLayoutSection.tabChips => SettingsSectionDefinition(
      title: l10n.settings_layoutPartTabChips,
      entries: _tabChipEntries(l10n),
    ),
    ToolbarLayoutSection.tabView => SettingsSectionDefinition(
      title: l10n.settings_tabViewSectionTitle,
      entries: _tabViewEntries(l10n),
    ),
  };
}

List<SettingsEntryDefinition> _tabBarEntries(AppLocalizations l10n) => [
  SettingsEntryDefinition(
    title: l10n.settings_tabBarPositionTitle,
    subtitle: l10n.settings_indexTabBarPositionSubtitle,
    keywords: settingsKeywords(l10n.settings_tabBarPositionKeywords),
    child: const _TabBarPositionSection(),
  ),
  SettingsEntryDefinition(
    title: l10n.settings_tabBarStyleTitle,
    subtitle: l10n.settings_indexTabBarStyleSubtitle,
    keywords: settingsKeywords(l10n.settings_tabBarStyleKeywords),
    child: const _TabBarLayoutModeSection(),
  ),
  SettingsEntryDefinition(
    title: l10n.settings_autoHideTabBarTitle,
    subtitle: l10n.settings_indexAutoHideTabBarSubtitle,
    keywords: settingsKeywords(l10n.settings_autoHideTabBarKeywords),
    child: const _AutoHideTabBarTile(),
  ),
  SettingsEntryDefinition(
    title: l10n.settings_autoHideTabBarDistanceTitle,
    subtitle: l10n.settings_autoHideTabBarDistanceSubtitle,
    keywords: settingsKeywords(l10n.settings_autoHideTabBarDistanceKeywords),
    child: const _AutoHideTabBarDistanceTile(),
  ),
  SettingsEntryDefinition(
    title: l10n.settings_autoHideSidePanelTitle,
    subtitle: l10n.settings_indexAutoHideSidePanelSubtitle,
    keywords: settingsKeywords(l10n.settings_autoHideSidePanelKeywords),
    child: const _SideRailAutoHideTile(),
  ),
  SettingsEntryDefinition(
    title: l10n.settings_longPressUrlCopyTitle,
    subtitle: l10n.settings_indexLongPressUrlCopySubtitle,
    keywords: settingsKeywords(l10n.settings_longPressUrlCopyKeywords),
    child: const _TabBarLongPressUrlCopyTile(),
  ),
];

List<SettingsEntryDefinition> _searchBarEntries(AppLocalizations l10n) => [
  SettingsEntryDefinition(
    title: l10n.settings_indexHomeSearchBarPlacementTitle,
    subtitle: l10n.settings_indexHomeSearchBarPlacementSubtitle,
    keywords: settingsKeywords(
      l10n.settings_indexHomeSearchBarPlacementKeywords,
    ),
    child: const _HomeSearchBarPlacementSection(),
  ),
  SettingsEntryDefinition(
    title: l10n.settings_customizeSearchBarButtons,
    subtitle: l10n.settings_customizeSearchBarButtonsSubtitle,
    keywords: settingsKeywords(l10n.settings_customizeSearchBarButtonsKeywords),
    id: ToolbarLayoutEditor.searchBarButtons,
    child: const _CustomizeSearchBarButtonsTile(),
  ),
  SettingsEntryDefinition(
    title: l10n.settings_showSearchCloseButtonTitle,
    subtitle: l10n.settings_indexShowCloseButtonSubtitle,
    keywords: settingsKeywords(l10n.settings_showSearchCloseButtonKeywords),
    child: const _ShowSearchCloseButtonTile(),
  ),
];

List<SettingsEntryDefinition> _contextualToolbarEntries(
  AppLocalizations l10n,
) => [
  SettingsEntryDefinition(
    title: l10n.settings_showContextualToolbarTitle,
    subtitle: l10n.settings_indexShowContextualToolbarSubtitle,
    keywords: settingsKeywords(l10n.settings_showContextualToolbarKeywords),
    child: const _ShowContextualTabBarTile(),
  ),
  SettingsEntryDefinition(
    title: l10n.settings_customizeToolbarButtons,
    subtitle: l10n.settings_indexCustomizeToolbarButtonsSubtitle,
    keywords: settingsKeywords(l10n.settings_customizeToolbarButtonsKeywords),
    // Ordinary buttons are basic layout (`layout.basic`); only their
    // fallbacks and long-press actions are advanced, hidden inside.
    id: ToolbarLayoutEditor.contextualButtons,
    child: const _CustomizeToolbarButtonsTile(),
  ),
];

List<SettingsEntryDefinition> _quickTabSwitcherEntries(
  AppLocalizations l10n,
) => [
  SettingsEntryDefinition(
    title: l10n.settings_tabStackingTitle,
    subtitle: l10n.settings_indexTabStackingSubtitle,
    keywords: settingsKeywords(l10n.settings_tabStackingKeywords),
    child: const _TabBarStackingModeSection(),
  ),
  SettingsEntryDefinition(
    title: l10n.settings_containersByRecentUseTitle,
    feature: FeatureId.layoutStackingContainerModes,
    subtitle: l10n.settings_containersByRecentUseSubtitle,
    keywords: settingsKeywords(l10n.settings_containersByRecentUseKeywords),
    child: const _QuickTabSwitcherContainersByRecentUseTile(),
  ),
  SettingsEntryDefinition(
    title: l10n.settings_switcherPlacementTitle,
    subtitle: l10n.settings_switcherPlacementSubtitle,
    keywords: settingsKeywords(l10n.settings_switcherPlacementKeywords),
    child: const _QuickTabSwitcherPlacementSection(),
  ),
  SettingsEntryDefinition(
    title: l10n.settings_customizeSwitcherButtons,
    subtitle: l10n.settings_indexCustomizeSwitcherButtonsSubtitle,
    keywords: settingsKeywords(l10n.settings_customizeSwitcherButtonsKeywords),
    // Ordinary buttons are basic layout (`layout.basic`); only their
    // fallbacks and long-press actions are advanced, hidden inside.
    id: ToolbarLayoutEditor.switcherButtons,
    child: const _CustomizeQuickSwitcherButtonsTile(),
  ),
  SettingsEntryDefinition(
    title: l10n.settings_historyFallbackTitle,
    subtitle: l10n.settings_indexHistoryFallbackSubtitle,
    keywords: settingsKeywords(l10n.settings_historyFallbackKeywords),
    child: const _QuickTabSwitcherHistorySuggestionsTile(),
  ),
];

List<SettingsEntryDefinition> _tabChipEntries(AppLocalizations l10n) => [
  SettingsEntryDefinition(
    title: l10n.settings_closeButtonsTitle,
    subtitle: l10n.settings_closeButtonsSubtitle,
    keywords: settingsKeywords(l10n.settings_closeButtonsKeywords),
    child: const _QuickTabSwitcherCloseButtonsSection(),
  ),
  SettingsEntryDefinition(
    title: l10n.settings_showTitlesTitle,
    subtitle: l10n.settings_indexShowTitlesSubtitle,
    keywords: settingsKeywords(l10n.settings_showTitlesKeywords),
    child: const _QuickTabSwitcherShowTitlesTile(),
  ),
  SettingsEntryDefinition(
    title: l10n.settings_titleWidthTitle,
    subtitle: l10n.settings_titleWidthSubtitle,
    keywords: settingsKeywords(l10n.settings_titleWidthKeywords),
    child: const _QuickTabSwitcherTitleWidthTile(),
  ),
  SettingsEntryDefinition(
    title: l10n.settings_hierarchyDepthTitle,
    feature: FeatureId.tabsHierarchyDisplay,
    hiddenSettings: const [HiddenSetting.hierarchyGlyphs],
    subtitle: l10n.settings_indexHierarchyDepthSubtitle,
    keywords: settingsKeywords(l10n.settings_hierarchyDepthKeywords),
    child: const _QuickTabSwitcherHierarchyGlyphsTile(),
  ),
];

List<SettingsEntryDefinition> _tabViewEntries(AppLocalizations l10n) => [
  SettingsEntryDefinition(
    title: l10n.settings_bottomSheetTabViewTitle,
    subtitle: l10n.settings_indexBottomSheetTabViewSubtitle,
    keywords: settingsKeywords(l10n.settings_bottomSheetTabViewKeywords),
    child: const _BottomSheetTabViewTile(),
  ),
  SettingsEntryDefinition(
    title: l10n.settings_tabViewActionsAtBottomTitle,
    subtitle: l10n.settings_tabViewActionsAtBottomSubtitle,
    keywords: settingsKeywords(l10n.settings_tabViewActionsAtBottomKeywords),
    child: const _TabViewActionsAtBottomTile(),
  ),
  SettingsEntryDefinition(
    title: l10n.settings_tabViewTypeFilterTitle,
    subtitle: l10n.settings_tabViewTypeFilterSubtitle,
    keywords: settingsKeywords(l10n.settings_tabViewTypeFilterKeywords),
    child: const _TabViewTypeFilterTile(),
  ),
  SettingsEntryDefinition(
    title: l10n.settings_showFaviconsTitle,
    subtitle: l10n.settings_indexShowFaviconsSubtitle,
    keywords: settingsKeywords(l10n.settings_showFaviconsKeywords),
    child: const _TabListShowFaviconsTile(),
  ),
];

/// The browser menu's own arrangement entry, the Menu part's settings.
///
/// Not one of the [ToolbarLayoutSection]s: the toolbar's sections are those.
/// Offered to the settings screen as [ToolbarLayoutContent.extraSections] so
/// it takes part in the same filtering — a row rendered beside the filtered
/// list would survive a query that empties the list, leaving a match sitting
/// above "No settings match". Onboarding shows it too: its draft holds the
/// arrangement.
List<SettingsSectionDefinition> menuLayoutSettingsSections(
  BuildContext context,
) {
  final l10n = AppLocalizations.of(context);

  return [
    SettingsSectionDefinition(
      title: l10n.settings_menuSectionTitle,
      keywords: settingsKeywords(l10n.settings_menuSectionKeywords),
      entries: [
        SettingsEntryDefinition(
          title: l10n.settings_customizeMenu,
          subtitle: l10n.settings_customizeMenuSubtitle,
          keywords: settingsKeywords(l10n.settings_customizeMenuKeywords),
          feature: FeatureId.layoutMenuCustomization,
          hiddenSettings: const [HiddenSetting.menuLayout],
          id: ToolbarLayoutEditor.menu,
          // The arrangement screen is an editor as a whole, so a hidden one
          // asks before it opens.
          child: const _CustomizeMenuTile(),
        ),
      ],
    ),
  ];
}

class ToolbarLayoutContent extends StatelessWidget {
  final String query;

  /// Sections shown after the toolbar's own, filtered by the same [query].
  final List<SettingsSectionDefinition> extraSections;

  const ToolbarLayoutContent({
    super.key,
    this.query = '',
    this.extraSections = const [],
  });

  @override
  Widget build(BuildContext context) {
    final filteredSections = filterSettingsSections(
      sections: [...toolbarLayoutSettingsSections(context), ...extraSections],
      query: query,
    );

    return SettingsSectionList(sections: filteredSections, query: query);
  }
}

class _CustomizeMenuTile extends StatelessWidget {
  const _CustomizeMenuTile();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return ListTile(
      leading: const Icon(Icons.tune),
      title: Text(l10n.settings_customizeMenu),
      subtitle: Text(l10n.settings_customizeMenuSubtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => ToolbarLayoutEditorOpener.open(
        context,
        ToolbarLayoutEditor.menu,
        route: () => const MenuLayoutSettingsRoute().push(context),
      ),
    );
  }
}

class _TabBarPositionSection extends StatelessWidget {
  const _TabBarPositionSection();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            title: Text(l10n.settings_tabBarPositionTitle),
            leading: const Icon(MdiIcons.dockWindow),
            contentPadding: EdgeInsets.zero,
          ),
          const TabBarPositionRadioGroup(),
        ],
      ),
    );
  }
}

class _TabBarLayoutModeSection extends HookConsumerWidget {
  const _TabBarLayoutModeSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final tabBarLayout = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.tabBarLayout),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            title: Text(l10n.settings_tabBarStyleTitle),
            leading: const Icon(MdiIcons.tabUnselected),
            contentPadding: EdgeInsets.zero,
          ),
          RadioGroup(
            groupValue: tabBarLayout,
            onChanged: (value) async {
              if (value != null) {
                await ref
                    .read(saveGeneralSettingsControllerProvider.notifier)
                    .save(
                      (currentSettings) =>
                          currentSettings.copyWith.tabBarLayout(value),
                    );
              }
            },
            child: Column(
              children: [
                RadioListTile.adaptive(
                  value: TabBarLayout.withTitle,
                  title: Text(l10n.settings_withTitleOption),
                  subtitle: Text(l10n.settings_withTitleDescription),
                ),
                RadioListTile.adaptive(
                  value: TabBarLayout.compact,
                  title: Text(l10n.settings_compactOption),
                  subtitle: Text(l10n.settings_compactDescription),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Where the home surface's search entry sits.
///
/// A placement, not a visibility toggle: the home surface has no address field
/// of its own, so one of the two positions always holds it. There is no "off".
class _HomeSearchBarPlacementSection extends ConsumerWidget {
  const _HomeSearchBarPlacementSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stored = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.homeSearchBarPlacement),
    );
    final resolved = ref.watch(displayedHomeSearchBarPlacementProvider);
    final l10n = AppLocalizations.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            title: Text(l10n.settings_indexHomeSearchBarPlacementTitle),
            subtitle: Text(l10n.settings_indexHomeSearchBarPlacementSubtitle),
            leading: const Icon(Icons.search),
            contentPadding: EdgeInsets.zero,
          ),
          RadioGroup<HomeSearchBarPlacement>(
            groupValue: stored,
            onChanged: (value) async {
              if (value == null) return;

              await ref
                  .read(saveGeneralSettingsControllerProvider.notifier)
                  .save((s) => s.copyWith.homeSearchBarPlacement(value));
            },
            child: Column(
              children: [
                for (final placement in HomeSearchBarPlacement.values)
                  RadioListTile<HomeSearchBarPlacement>(
                    value: placement,
                    title: Text(placement.label(context)),
                    // Auto says what it currently resolves to; the fixed
                    // choices already describe themselves.
                    subtitle: Text(
                      placement == HomeSearchBarPlacement.auto
                          ? l10n.settings_homeSearchBarCurrentlyLabel(
                              resolved.label(context),
                            )
                          : placement.description(context),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CustomizeSearchBarButtonsTile extends StatelessWidget {
  const _CustomizeSearchBarButtonsTile();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return ListTile(
      leading: const Icon(Icons.tune),
      title: Text(l10n.settings_customizeSearchBarButtons),
      subtitle: Text(l10n.settings_customizeSearchBarButtonsSubtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => ToolbarLayoutEditorOpener.open(
        context,
        ToolbarLayoutEditor.searchBarButtons,
        route: () => const SearchBarButtonsSettingsRoute().push(context),
      ),
    );
  }
}

class _ShowSearchCloseButtonTile extends HookConsumerWidget {
  const _ShowSearchCloseButtonTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showSearchCloseButton = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.showSearchCloseButton),
    );
    final l10n = AppLocalizations.of(context);

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_showSearchCloseButtonTitle),
      subtitle: Text(l10n.settings_showSearchCloseButtonSubtitle),
      secondary: const Icon(Icons.close),
      value: showSearchCloseButton,
      onChanged: (value) async {
        await ref
            .read(saveGeneralSettingsControllerProvider.notifier)
            .save(
              (currentSettings) =>
                  currentSettings.copyWith.showSearchCloseButton(value),
            );
      },
    );
  }
}

class _ShowContextualTabBarTile extends HookConsumerWidget {
  const _ShowContextualTabBarTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final tabBarShowContextualBar = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.tabBarShowContextualBar),
    );

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_showContextualToolbarTitle),
      subtitle: Text(l10n.settings_showContextualToolbarSubtitle),
      secondary: const Icon(MdiIcons.dockBottom),
      value: tabBarShowContextualBar,
      onChanged: (value) async {
        await ref
            .read(saveGeneralSettingsControllerProvider.notifier)
            .save(
              (currentSettings) =>
                  currentSettings.copyWith.tabBarShowContextualBar(value),
            );
      },
    );
  }
}

/// An editor of its own that a "Customize …" row of Toolbar & Layout opens.
/// Also the row's [SettingsEntryDefinition.id], so a part that shows the
/// editor inline can leave the row out.
enum ToolbarLayoutEditor {
  contextualButtons,
  switcherButtons,
  searchBarButtons,
  menu,
}

/// Opens a [ToolbarLayoutEditor] where the Toolbar & Layout screen shows it:
/// inline, beside the preview, so the change can be watched. The screen puts
/// one around its settings list; the "Customize …" rows open their editor's
/// own screen only without one.
///
/// An ancestor's ephemeral action, handed down as widget data: what opening
/// an editor does depends on the screen around the row.
class ToolbarLayoutEditorOpener extends InheritedWidget {
  const ToolbarLayoutEditorOpener({
    super.key,
    required this.onOpen,
    required super.child,
  });

  /// Shows [editor]. [context] is the row's.
  final void Function(BuildContext context, ToolbarLayoutEditor editor) onOpen;

  /// The opener around [context], if any. Not a dependency: it is only
  /// called from taps.
  static ToolbarLayoutEditorOpener? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ToolbarLayoutEditorOpener>();

  /// Opens [editor] through the [ToolbarLayoutEditorOpener] around [context],
  /// or by [route] without one.
  static Future<void> open(
    BuildContext context,
    ToolbarLayoutEditor editor, {
    required Future<void> Function() route,
  }) async {
    final opener = maybeOf(context);
    if (opener == null) return await route();
    opener.onOpen(context, editor);
  }

  @override
  bool updateShouldNotify(ToolbarLayoutEditorOpener oldWidget) => false;
}

/// Opens [editor] on its own screen, for "Open full screen" in the ⋮ of the
/// editor shown inline beside the preview. In the onboarding too: the screen
/// edits the draft wherever it is built.
Future<void> openToolbarLayoutEditorScreen(
  BuildContext context,
  ToolbarLayoutEditor editor,
) => switch (editor) {
  ToolbarLayoutEditor.contextualButtons =>
    const ContextualToolbarSettingsRoute().push<void>(context),
  ToolbarLayoutEditor.switcherButtons =>
    const QuickSwitcherToolbarSettingsRoute().push<void>(context),
  ToolbarLayoutEditor.searchBarButtons =>
    const SearchBarButtonsSettingsRoute().push<void>(context),
  ToolbarLayoutEditor.menu => const MenuLayoutSettingsRoute().push<void>(
    context,
  ),
};

class _CustomizeToolbarButtonsTile extends HookConsumerWidget {
  const _CustomizeToolbarButtonsTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final tabBarShowContextualBar = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.tabBarShowContextualBar),
    );

    return ListTile(
      leading: const Icon(Icons.tune),
      title: Text(l10n.settings_customizeToolbarButtons),
      trailing: const Icon(Icons.chevron_right),
      enabled: tabBarShowContextualBar,
      onTap: () => ToolbarLayoutEditorOpener.open(
        context,
        ToolbarLayoutEditor.contextualButtons,
        route: () => const ContextualToolbarSettingsRoute().push(context),
      ),
    );
  }
}

class _CustomizeQuickSwitcherButtonsTile extends HookConsumerWidget {
  const _CustomizeQuickSwitcherButtonsTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final switcherEnabled = ref.watch(
      displayedTabBarStackingModeProvider.select(
        (mode) => mode != TabBarStackingMode.disabled,
      ),
    );

    return ListTile(
      leading: const Icon(Icons.tune),
      title: Text(l10n.settings_customizeSwitcherButtons),
      subtitle: Text(l10n.settings_customizeSwitcherButtonsSubtitle),
      trailing: const Icon(Icons.chevron_right),
      enabled: switcherEnabled,
      onTap: () => ToolbarLayoutEditorOpener.open(
        context,
        ToolbarLayoutEditor.switcherButtons,
        route: () => const QuickSwitcherToolbarSettingsRoute().push(context),
      ),
    );
  }
}

class _TabBarStackingModeSection extends HookConsumerWidget {
  const _TabBarStackingModeSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(storedGeneralSettingsProvider);
    final stackingMode = ref.watch(displayedTabBarStackingModeProvider);
    final window = ref.watch(windowSizeClassControllerProvider);
    final railIsNarrow =
        ref.watch(displayedTabBarPositionProvider).isVertical &&
        !window.allowsWideRail;

    // Two stacked rows don't fit the *narrow* vertical side rail, which no
    // resize can widen in this window; those options are hidden there to
    // avoid a no-op choice. A short window or a collapsed panel can change,
    // so there they stay offered and name their stand-in (see selectedMode).
    final offeredModes = {
      for (final mode in TabBarStackingMode.values)
        if (!(railIsNarrow &&
            (mode == TabBarStackingMode.twoLevel ||
                mode == TabBarStackingMode.tabGroups)))
          mode,
    };

    // Modes whose feature is hidden stay listed, grayed out; picking one asks
    // to show it. The current choice does not apply then (Recently used tabs
    // does), and says so.
    Widget gated(TabBarStackingMode mode, Widget option) =>
        settings.isStackingModeShown(mode)
        ? option
        : HiddenFeatureGate.feature(
            mode == TabBarStackingMode.tabGroups
                ? FeatureId.layoutStackingTabGroups
                : FeatureId.layoutStackingContainerModes,
            hiddenSettings: mode == settings.tabBarStackingMode
                ? const [HiddenSetting.tabStacking]
                : const [],
            indicator: true,
            child: option,
          );
    // The radio shows what the user picked, not what the current room reduces
    // it to: a short window or a collapsed side panel stands a stacked mode in
    // for a single row, and marking that row selected would make picking the
    // stacked mode look like it did nothing. The stand-in is named under the
    // choice instead. A choice that is not offered here falls back to the
    // effective mode, as before.
    final selectedMode = offeredModes.contains(settings.tabBarStackingMode)
        ? settings.tabBarStackingMode
        : stackingMode;
    final fallbackNote = selectedMode == stackingMode
        ? null
        : switch (stackingMode) {
            TabBarStackingMode.accordion =>
              l10n.settings_tabStackingFallbackAccordion,
            TabBarStackingMode.containerTabs =>
              l10n.settings_tabStackingFallbackContainerTabs,
            _ => null,
          };

    Widget optionSubtitle(TabBarStackingMode mode, String description) {
      if (mode != selectedMode || fallbackNote == null) {
        return Text(description);
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(description),
          Padding(
            padding: const EdgeInsets.only(top: 4.0),
            child: Text(
              fallbackNote,
              style: TextStyle(color: Theme.of(context).colorScheme.primary),
            ),
          ),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            title: Text(l10n.settings_tabStackingTitle),
            subtitle: Text(l10n.settings_tabStackingSubtitle),
            leading: const Icon(MdiIcons.folderSettings),
            contentPadding: EdgeInsets.zero,
          ),
          RadioGroup(
            groupValue: selectedMode,
            onChanged: (value) async {
              // The group also selects with the arrow keys, past the gate
              // around a hidden option.
              final feature = switch (value) {
                TabBarStackingMode.tabGroups =>
                  FeatureId.layoutStackingTabGroups,
                TabBarStackingMode.containerTabs ||
                TabBarStackingMode.accordion ||
                TabBarStackingMode.twoLevel =>
                  FeatureId.layoutStackingContainerModes,
                _ => null,
              };
              if (feature != null &&
                  !await mayPickHiddenOption(context, ref, feature)) {
                return;
              }
              if (value != null) {
                await ref
                    .read(saveGeneralSettingsControllerProvider.notifier)
                    .save(
                      (currentSettings) =>
                          currentSettings.copyWith.tabBarStackingMode(value),
                    );
              }
            },
            child: Column(
              children: [
                RadioListTile.adaptive(
                  value: TabBarStackingMode.lastUsedTabs,
                  title: Text(l10n.settings_recentlyUsedTabsOption),
                  subtitle: Text(l10n.settings_recentlyUsedTabsDescription),
                ),
                if (offeredModes.contains(
                  TabBarStackingMode.containerTabs,
                )) ...[
                  gated(
                    TabBarStackingMode.containerTabs,
                    RadioListTile.adaptive(
                      value: TabBarStackingMode.containerTabs,
                      title: Text(l10n.settings_containerTabsOption),
                      subtitle: Text(l10n.settings_containerTabsDescription),
                    ),
                  ),
                  gated(
                    TabBarStackingMode.accordion,
                    RadioListTile.adaptive(
                      value: TabBarStackingMode.accordion,
                      title: Text(l10n.settings_accordionOption),
                      subtitle: Text(l10n.settings_accordionDescription),
                    ),
                  ),
                  if (offeredModes.contains(TabBarStackingMode.twoLevel))
                    gated(
                      TabBarStackingMode.twoLevel,
                      RadioListTile.adaptive(
                        value: TabBarStackingMode.twoLevel,
                        title: Text(l10n.settings_twoRowsOption),
                        subtitle: optionSubtitle(
                          TabBarStackingMode.twoLevel,
                          l10n.settings_twoRowsDescription,
                        ),
                      ),
                    ),
                ],
                if (offeredModes.contains(TabBarStackingMode.tabGroups))
                  gated(
                    TabBarStackingMode.tabGroups,
                    RadioListTile.adaptive(
                      value: TabBarStackingMode.tabGroups,
                      title: Text(l10n.settings_tabGroupsOption),
                      subtitle: optionSubtitle(
                        TabBarStackingMode.tabGroups,
                        l10n.settings_tabGroupsDescription,
                      ),
                    ),
                  ),
                RadioListTile.adaptive(
                  value: TabBarStackingMode.disabled,
                  title: Text(l10n.settings_disabledOption),
                  subtitle: Text(l10n.settings_disabledDescription),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickTabSwitcherCloseButtonsSection extends HookConsumerWidget {
  const _QuickTabSwitcherCloseButtonsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final closeButtonMode = ref.watch(
      storedGeneralSettingsProvider.select(
        (s) => s.quickTabSwitcherCloseButtonMode,
      ),
    );
    final switcherEnabled = ref.watch(
      displayedTabBarStackingModeProvider.select(
        (mode) => mode != TabBarStackingMode.disabled,
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            title: Text(l10n.settings_closeButtonsTitle),
            subtitle: Text(l10n.settings_closeButtonsSubtitle),
            leading: const Icon(MdiIcons.closeCircleOutline),
            contentPadding: EdgeInsets.zero,
          ),
          RadioGroup(
            groupValue: closeButtonMode,
            onChanged: (value) async {
              if (value != null) {
                await ref
                    .read(saveGeneralSettingsControllerProvider.notifier)
                    .save(
                      (currentSettings) => currentSettings.copyWith
                          .quickTabSwitcherCloseButtonMode(value),
                    );
              }
            },
            child: Column(
              children: [
                RadioListTile.adaptive(
                  value: TabChipCloseButtonMode.activeTabOnly,
                  enabled: switcherEnabled,
                  title: Text(l10n.settings_activeTabOnlyOption),
                  subtitle: Text(l10n.settings_activeTabOnlyDescription),
                ),
                RadioListTile.adaptive(
                  value: TabChipCloseButtonMode.all,
                  enabled: switcherEnabled,
                  title: Text(l10n.settings_allTabsOption),
                  subtitle: Text(l10n.settings_allTabsDescription),
                ),
                RadioListTile.adaptive(
                  value: TabChipCloseButtonMode.never,
                  enabled: switcherEnabled,
                  title: Text(l10n.settings_neverOption),
                  subtitle: Text(l10n.settings_neverCloseDescription),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickTabSwitcherPlacementSection extends HookConsumerWidget {
  const _QuickTabSwitcherPlacementSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final placement = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.quickTabSwitcherPlacement),
    );
    final switcherEnabled = ref.watch(
      displayedTabBarStackingModeProvider.select(
        (mode) => mode != TabBarStackingMode.disabled,
      ),
    );
    // The side rail keeps its own order and ignores this setting.
    final isHorizontalBar = ref.watch(
      displayedTabBarPositionProvider.select((p) => p.isHorizontal),
    );
    final enabled = switcherEnabled && isHorizontalBar;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            title: Text(l10n.settings_switcherPlacementTitle),
            subtitle: Text(l10n.settings_switcherPlacementSubtitle),
            leading: const Icon(MdiIcons.swapVertical),
            contentPadding: EdgeInsets.zero,
          ),
          RadioGroup(
            groupValue: placement,
            onChanged: (value) async {
              if (value != null) {
                await ref
                    .read(saveGeneralSettingsControllerProvider.notifier)
                    .save(
                      (currentSettings) => currentSettings.copyWith
                          .quickTabSwitcherPlacement(value),
                    );
              }
            },
            child: Column(
              children: [
                for (final option in QuickTabSwitcherPlacement.values)
                  RadioListTile.adaptive(
                    value: option,
                    enabled: enabled,
                    title: Text(option.label(context)),
                    subtitle: Text(option.description(context)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

final _quickTabSwitcherTitleWidthStops = [
  for (
    var width = minQuickTabSwitcherTitleWidth;
    width <= maxQuickTabSwitcherTitleWidth;
    width += quickTabSwitcherTitleWidthStep
  )
    width,
];

class _QuickTabSwitcherTitleWidthTile extends HookConsumerWidget {
  const _QuickTabSwitcherTitleWidthTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final titleWidth = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.quickTabSwitcherTitleWidth),
    );
    final showTitles = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.quickTabSwitcherShowTitles),
    );
    final switcherEnabled = ref.watch(
      displayedTabBarStackingModeProvider.select(
        (mode) => mode != TabBarStackingMode.disabled,
      ),
    );

    final l10n = AppLocalizations.of(context);
    final (:stops, :value) = stopsWithValue(
      _quickTabSwitcherTitleWidthStops,
      titleWidth,
    );

    return StopsSliderTile<double>(
      title: l10n.settings_titleWidthTitle,
      subtitle: l10n.settings_titleWidthSubtitle,
      icon: MdiIcons.arrowExpandHorizontal,
      enabled: switcherEnabled && showTitles,
      stops: stops,
      value: value,
      labelFor: (width) => formatPixels(l10n, width),
      onChanged: (width) async {
        await ref
            .read(saveGeneralSettingsControllerProvider.notifier)
            .save(
              (currentSettings) =>
                  currentSettings.copyWith.quickTabSwitcherTitleWidth(width),
            );
      },
    );
  }
}

class _QuickTabSwitcherHistorySuggestionsTile extends HookConsumerWidget {
  const _QuickTabSwitcherHistorySuggestionsTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final showHistorySuggestions = ref.watch(
      storedGeneralSettingsProvider.select(
        (s) => s.quickTabSwitcherShowHistorySuggestions,
      ),
    );
    final switcherEnabled = ref.watch(
      displayedTabBarStackingModeProvider.select(
        (mode) => mode != TabBarStackingMode.disabled,
      ),
    );

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_historyFallbackTitle),
      subtitle: Text(l10n.settings_historyFallbackSubtitle),
      secondary: const Icon(MdiIcons.history),
      value: showHistorySuggestions,
      onChanged: switcherEnabled
          ? (value) async {
              await ref
                  .read(saveGeneralSettingsControllerProvider.notifier)
                  .save(
                    (currentSettings) => currentSettings.copyWith
                        .quickTabSwitcherShowHistorySuggestions(value),
                  );
            }
          : null,
    );
  }
}

class _QuickTabSwitcherContainersByRecentUseTile extends HookConsumerWidget {
  const _QuickTabSwitcherContainersByRecentUseTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final containersByRecentUse = ref.watch(
      storedGeneralSettingsProvider.select(
        (s) => s.quickTabSwitcherContainersByRecentUse,
      ),
    );
    // Only the accordion lists containers, so only it has an order to change.
    final isAccordion = ref.watch(
      displayedTabBarStackingModeProvider.select(
        (mode) => mode == TabBarStackingMode.accordion,
      ),
    );

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_containersByRecentUseTitle),
      subtitle: Text(l10n.settings_containersByRecentUseSubtitle),
      secondary: const Icon(MdiIcons.sortClockDescending),
      value: containersByRecentUse,
      onChanged: isAccordion
          ? (value) async {
              await ref
                  .read(saveGeneralSettingsControllerProvider.notifier)
                  .save(
                    (currentSettings) => currentSettings.copyWith
                        .quickTabSwitcherContainersByRecentUse(value),
                  );
            }
          : null,
    );
  }
}

class _QuickTabSwitcherShowTitlesTile extends HookConsumerWidget {
  const _QuickTabSwitcherShowTitlesTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final quickTabSwitcherShowTitles = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.quickTabSwitcherShowTitles),
    );
    final switcherEnabled = ref.watch(
      displayedTabBarStackingModeProvider.select(
        (mode) => mode != TabBarStackingMode.disabled,
      ),
    );

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_showTitlesTitle),
      subtitle: Text(l10n.settings_showTitlesSubtitle),
      secondary: const Icon(MdiIcons.textRecognition),
      value: quickTabSwitcherShowTitles,
      onChanged: switcherEnabled
          ? (value) async {
              await ref
                  .read(saveGeneralSettingsControllerProvider.notifier)
                  .save(
                    (currentSettings) => currentSettings.copyWith
                        .quickTabSwitcherShowTitles(value),
                  );
            }
          : null,
    );
  }
}

final _quickTabSwitcherHierarchyGlyphsStops = [
  for (
    var glyphs = minQuickTabSwitcherHierarchyGlyphs;
    glyphs <= maxQuickTabSwitcherHierarchyGlyphs;
    glyphs++
  )
    glyphs,
];

class _QuickTabSwitcherHierarchyGlyphsTile extends HookConsumerWidget {
  const _QuickTabSwitcherHierarchyGlyphsTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final hierarchyGlyphs = ref.watch(
      storedGeneralSettingsProvider.select(
        (s) => s.quickTabSwitcherHierarchyGlyphs,
      ),
    );
    final switcherEnabled = ref.watch(
      displayedTabBarStackingModeProvider.select(
        (mode) => mode != TabBarStackingMode.disabled,
      ),
    );

    final glyphStops = stopsWithValue(
      _quickTabSwitcherHierarchyGlyphsStops,
      hierarchyGlyphs,
    );

    return StopsSliderTile<int>(
      title: l10n.settings_hierarchyDepthTitle,
      subtitle: l10n.settings_hierarchyDepthSubtitle,
      icon: MdiIcons.fileTree,
      enabled: switcherEnabled,
      stops: glyphStops.stops,
      value: glyphStops.value,
      labelFor: l10n.settings_hierarchyGlyphsLabel,
      onChanged: (glyphs) async {
        await ref
            .read(saveGeneralSettingsControllerProvider.notifier)
            .save(
              (currentSettings) => currentSettings.copyWith
                  .quickTabSwitcherHierarchyGlyphs(glyphs),
            );
      },
    );
  }
}

class _AutoHideTabBarTile extends HookConsumerWidget {
  const _AutoHideTabBarTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final autoHideTabBar = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.autoHideTabBar),
    );

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_autoHideTabBarTitle),
      subtitle: Text(l10n.settings_autoHideTabBarSubtitle),
      secondary: const Icon(MdiIcons.folderHidden),
      value: autoHideTabBar,
      onChanged: (value) async {
        await ref
            .read(saveGeneralSettingsControllerProvider.notifier)
            .save(
              (currentSettings) =>
                  currentSettings.copyWith.autoHideTabBar(value),
            );
      },
    );
  }
}

class _AutoHideTabBarDistanceTile extends HookConsumerWidget {
  const _AutoHideTabBarDistanceTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final autoHideTabBar = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.autoHideTabBar),
    );
    final distance = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.autoHideTabBarDistance),
    );

    return RelativeDistanceSliderTile(
      title: l10n.settings_autoHideTabBarDistanceTitle,
      subtitle: l10n.settings_autoHideTabBarDistanceSubtitle,
      icon: MdiIcons.arrowExpandVertical,
      value: distance,
      defaultValue: defaultAutoHideTabBarDistance,
      enabled: autoHideTabBar,
      onChanged: (value) async {
        await ref
            .read(saveGeneralSettingsControllerProvider.notifier)
            .save(
              (currentSettings) =>
                  currentSettings.copyWith.autoHideTabBarDistance(value),
            );
      },
    );
  }
}

class _SideRailAutoHideTile extends HookConsumerWidget {
  const _SideRailAutoHideTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final sideRailAutoHide = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.sideRailAutoHide),
    );

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_autoHideSidePanelTitle),
      subtitle: Text(l10n.settings_autoHideSidePanelSubtitle),
      secondary: const Icon(MdiIcons.dockLeft),
      value: sideRailAutoHide,
      onChanged: (value) async {
        await ref
            .read(saveGeneralSettingsControllerProvider.notifier)
            .save(
              (currentSettings) =>
                  currentSettings.copyWith.sideRailAutoHide(value),
            );
      },
    );
  }
}

class _BottomSheetTabViewTile extends HookConsumerWidget {
  const _BottomSheetTabViewTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final tabViewBottomSheet = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.tabViewBottomSheet),
    );

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_bottomSheetTabViewTitle),
      subtitle: Text(l10n.settings_bottomSheetTabViewSubtitle),
      secondary: const Icon(MdiIcons.dockBottom),
      value: tabViewBottomSheet,
      onChanged: (value) async {
        await ref
            .read(saveGeneralSettingsControllerProvider.notifier)
            .save(
              (currentSettings) =>
                  currentSettings.copyWith.tabViewBottomSheet(value),
            );
      },
    );
  }
}

class _TabViewActionsAtBottomTile extends HookConsumerWidget {
  const _TabViewActionsAtBottomTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final actionsAtBottom = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.tabTrayActionsAtBottom),
    );

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_tabViewActionsAtBottomTitle),
      subtitle: Text(l10n.settings_tabViewActionsAtBottomSubtitle),
      secondary: const Icon(MdiIcons.dockBottom),
      value: actionsAtBottom,
      onChanged: (value) async {
        await ref
            .read(saveGeneralSettingsControllerProvider.notifier)
            .save(
              (currentSettings) =>
                  currentSettings.copyWith.tabTrayActionsAtBottom(value),
            );
      },
    );
  }
}

class _TabViewTypeFilterTile extends HookConsumerWidget {
  const _TabViewTypeFilterTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final showTypeFilter = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.tabTrayShowTypeFilter),
    );

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_tabViewTypeFilterTitle),
      subtitle: Text(l10n.settings_tabViewTypeFilterSubtitle),
      secondary: const Icon(MdiIcons.filterOutline),
      value: showTypeFilter,
      onChanged: (value) async {
        await ref
            .read(saveGeneralSettingsControllerProvider.notifier)
            .save(
              (currentSettings) =>
                  currentSettings.copyWith.tabTrayShowTypeFilter(value),
            );
      },
    );
  }
}

class _TabBarLongPressUrlCopyTile extends HookConsumerWidget {
  const _TabBarLongPressUrlCopyTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final tabBarLongPressUrlCopy = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.tabBarLongPressUrlCopy),
    );

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_longPressUrlCopyTitle),
      subtitle: Text(l10n.settings_longPressUrlCopySubtitle),
      secondary: const Icon(MdiIcons.contentCopy),
      value: tabBarLongPressUrlCopy,
      onChanged: (value) async {
        await ref
            .read(saveGeneralSettingsControllerProvider.notifier)
            .save(
              (currentSettings) =>
                  currentSettings.copyWith.tabBarLongPressUrlCopy(value),
            );
      },
    );
  }
}

class _TabListShowFaviconsTile extends HookConsumerWidget {
  const _TabListShowFaviconsTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final tabListShowFavicons = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.tabListShowFavicons),
    );

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_showFaviconsTitle),
      subtitle: Text(l10n.settings_showFaviconsSubtitle),
      secondary: const Icon(MdiIcons.web),
      value: tabListShowFavicons,
      onChanged: (value) async {
        await ref
            .read(saveGeneralSettingsControllerProvider.notifier)
            .save(
              (currentSettings) =>
                  currentSettings.copyWith.tabListShowFavicons(value),
            );
      },
    );
  }
}

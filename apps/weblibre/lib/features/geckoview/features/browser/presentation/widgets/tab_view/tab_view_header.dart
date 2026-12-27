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
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/design/app_colors.dart';
import 'package:weblibre/core/design/display_features.dart';
import 'package:weblibre/core/providers/persisted_bool.dart';
import 'package:weblibre/domain/entities/search_bar_button.dart';
import 'package:weblibre/domain/feature_policy/feature_policy.dart';
import 'package:weblibre/features/geckoview/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/entities/tab_view_filter_options.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/controllers/tab_type_filter_bar.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/controllers/tab_view_controllers.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/utils/tab_view_enums_l10n.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/container_menu.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/tab_view/dialogs/enable_ai_tab_suggestions_dialog.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/tab_view/tab_tray_pick.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/selected_container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/tab_search.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/widgets/container_chips.dart';
import 'package:weblibre/features/proxy/presentation/controllers/ensure_proxy_started.dart';
import 'package:weblibre/features/sync/domain/repositories/sync.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/hooks/menu_controller.dart';
import 'package:weblibre/presentation/widgets/app_menu.dart';
import 'package:weblibre/presentation/widgets/browser_system_bars_style.dart';
import 'package:weblibre/presentation/widgets/search_bar_buttons.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

/// Widget for tab filters (container chips with synced option)
class _TabFilters extends StatelessWidget {
  final TabsViewMode tabsViewMode;

  const _TabFilters({required this.tabsViewMode});

  @override
  Widget build(BuildContext context) {
    // While picking, the chips choose the picker's own container: nothing
    // else is offered, and the browser's container stays as it is.
    final pick = TabTrayPick.maybeOf(context);
    if (pick != null) {
      return ContainerChips(
        selectedContainer: pick.container,
        onSelected: pick.selectContainer,
        onDeleted: (_) => pick.selectContainer(null),
        displayMenu: false,
        enableDragAndDrop: false,
      );
    }

    return _BrowserTabFilters(tabsViewMode: tabsViewMode);
  }
}

/// The tray's own filters: the browser's container chips and the synced chip.
class _BrowserTabFilters extends ConsumerWidget {
  final TabsViewMode tabsViewMode;

  const _BrowserTabFilters({required this.tabsViewMode});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isSyncedScope = ref.watch(
      effectiveTabsTrayScopeProvider.select(
        (scope) => scope == TabsTrayScope.synced,
      ),
    );

    final selectedContainer = ref.watch(
      selectedContainerDataProvider.select((value) => value.value),
    );

    final isAuthenticated = ref.watch(syncIsAuthenticatedProvider);
    final syncedTabCountAsync = ref.watch(syncedTabsTotalCountProvider);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ContainerChips(
          showGroupSuggestions: switch (tabsViewMode) {
            TabsViewMode.list || TabsViewMode.grid => true,
            TabsViewMode.tree => false,
          },
          enableDragAndDrop: switch (tabsViewMode) {
            TabsViewMode.list || TabsViewMode.grid => true,
            TabsViewMode.tree => false,
          },
          showSyncedChip: isAuthenticated && tabsViewMode != TabsViewMode.tree,
          syncedChipSelected: isSyncedScope,
          syncedTabCount: syncedTabCountAsync.when(
            data: (count) => count,
            loading: () => 0,
            error: (_, _) => 0,
          ),
          onSyncedChipSelected: () {
            ref.read(tabsTrayScopeControllerProvider.notifier).showSynced();
          },
          selectedContainer: selectedContainer,
          onSelected: (container) async {
            ref.read(tabsTrayScopeControllerProvider.notifier).showLocal();

            if (container != null) {
              final result = await ref
                  .read(selectedContainerProvider.notifier)
                  .setContainerId(container.id);

              if (context.mounted && result == SetContainerResult.success) {
                await ensureProxyStartedForContainer(context, ref, container);
              }
            } else {
              ref.read(selectedContainerProvider.notifier).clearContainer();
            }
          },
          onDeleted: (container) {
            ref.read(tabsTrayScopeControllerProvider.notifier).showLocal();
            ref.read(selectedContainerProvider.notifier).clearContainer();
          },
          enableContextMenu: true,
        ),
        if (isSyncedScope) ...[
          const SizedBox(height: 8),
          _SyncedDeviceSelector(),
        ],
      ],
    );
  }
}

/// Widget for synced device selector
class _SyncedDeviceSelector extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remoteDevicesAsync = ref.watch(syncRemoteTabsProvider);
    final selectedDeviceId = ref.watch(selectedSyncedTabsDeviceIdProvider);

    return remoteDevicesAsync.when(
      skipLoadingOnReload: true,
      data: (devices) {
        if (devices.isEmpty) {
          return const SizedBox.shrink();
        }

        final effectiveSelectedDeviceId =
            selectedDeviceId != null &&
                devices.any((device) => device.deviceId == selectedDeviceId)
            ? selectedDeviceId
            : devices.first.deviceId;

        return SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: devices
                .map((device) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 6.0),
                    child: ChoiceChip(
                      label: Text(device.deviceName),
                      selected: effectiveSelectedDeviceId == device.deviceId,
                      onSelected: (_) {
                        ref
                            .read(selectedSyncedTabsDeviceIdProvider.notifier)
                            .selectDevice(device.deviceId);
                      },
                    ),
                  );
                })
                .toList(growable: false),
          ),
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
    );
  }
}

/// Height of [_TabTypeFilterBar], which the header grows by while it shows.
const tabTypeFilterBarHeight = 48.0;

/// One tap to list all tabs or only regular, private or isolated ones, which
/// the filter menu used to keep two levels deep.
class _TabTypeFilterBar extends ConsumerWidget {
  const _TabTypeFilterBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appColors = AppColors.of(context);
    final selected = ref.watch(
      tabViewFilterControllerProvider.select(
        (options) => options.tabTypeFilter,
      ),
    );
    final openTypes = ref.watch(openTabTypesProvider).value;
    final showIsolatedTabUi = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (settings) => settings.isolatedTabEntryPointsShown,
      ),
    );

    // While picking, the picker's own filter, over the kinds it offers.
    final pick = TabTrayPick.maybeOf(context);
    final current = pick?.typeFilter ?? selected;
    final types = [
      for (final type
          in pick?.typeFilters ??
              const [
                TabTypeFilter.all,
                TabTypeFilter.regularOnly,
                TabTypeFilter.privateOnly,
                TabTypeFilter.isolatedOnly,
              ])
        // Isolated is hidden with the rest of the isolated tab UI, unless
        // there is something to show or it is the filter in force.
        if (type != TabTypeFilter.isolatedOnly ||
            showIsolatedTabUi ||
            openTypes.contains(TabTypeFilter.isolatedOnly) ||
            current == TabTypeFilter.isolatedOnly)
          type,
    ];

    return SizedBox(
      height: tabTypeFilterBarHeight,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final type in types)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6.0),
              child: Center(
                child: ChoiceChip(
                  avatar: switch (type) {
                    TabTypeFilter.all => null,
                    TabTypeFilter.regularOnly => const Icon(MdiIcons.tab),
                    TabTypeFilter.privateOnly => Icon(
                      MdiIcons.dominoMask,
                      color: appColors.privateTabPurple,
                    ),
                    TabTypeFilter.isolatedOnly => Icon(
                      MdiIcons.snowflake,
                      color: appColors.isolatedTabTeal,
                    ),
                  },
                  showCheckmark: false,
                  label: Text(type.label(context)),
                  selected: current == type,
                  onSelected: (_) {
                    if (pick != null) {
                      pick.selectTypeFilter(type);
                    } else {
                      ref
                          .read(tabViewFilterControllerProvider.notifier)
                          .setTabTypeFilter(type);
                    }
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The tab tray's header: the container filters, and the search field or the
/// action row ([GeneralSettings.tabTrayActionsAtBottom]).
///
/// Set apart from the tabs the way an M3 top app bar is, by color rather than
/// a divider (#651): it takes the surface container color while the tabs
/// scroll under it ([scrolledUnder]). It reaches behind the status bar, where
/// its parent leaves that to it, and keeps its content below the bar.
class TabViewHeader extends HookConsumerWidget {
  /// The header's height below the status bar, which it adds to that once it
  /// runs behind the bar.
  static const headerSize = 124.0;

  final TabsViewMode tabsViewMode;
  final VoidCallback onClose;

  /// Whether the tabs are scrolled under the header, from the
  /// [TabViewScrolledUnderListener] around them.
  final ValueListenable<bool> scrolledUnder;

  const TabViewHeader({
    super.key,
    required this.onClose,
    required this.tabsViewMode,
    required this.scrolledUnder,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final searchMode = ref.watch(tabViewSearchModeControllerProvider);
    final searchTextFocus = useFocusNode();
    final searchTextController = useTextEditingController();
    final actionsAtBottom = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (settings) => settings.tabTrayActionsAtBottom,
      ),
    );

    final hasSearchText = useListenableSelector(
      searchTextController,
      () => searchTextController.text.isNotEmpty,
    );

    final scrolledUnder = useValueListenable(this.scrolledUnder);
    final pick = TabTrayPick.maybeOf(context);

    final isSyncedScope = ref.watch(
      effectiveTabsTrayScopeProvider.select(
        (scope) => scope == TabsTrayScope.synced,
      ),
    );
    final canManualTabReorder = ref.watch(canManualTabReorderProvider);
    final tabTypeFilterBarVisible = ref.watch(
      tabTypeFilterBarVisibleProvider(tabsViewMode),
    );

    final tabsReorderable = ref.watch(tabsReorderableControllerProvider);

    final canManualReorder =
        !isSyncedScope &&
        tabsViewMode != TabsViewMode.tree &&
        canManualTabReorder;

    final didShowReorderDisabledInfo = useRef(false);

    useEffect(() {
      if (tabsReorderable && !canManualReorder) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          ref.read(tabsReorderableControllerProvider.notifier).hide();

          if (!didShowReorderDisabledInfo.value) {
            didShowReorderDisabledInfo.value = true;

            if (context.mounted) {
              ui_helper.showInfoMessage(
                context,
                l10n.browser_tabReorderingOnlyInDefaultMode,
              );
            }
          }
        });
      } else {
        didShowReorderDisabledInfo.value = false;
      }

      return null;
    }, [tabsReorderable, canManualReorder]);

    // Keep the in-place tab filter in lockstep with the search field. The
    // preview query lives in a provider whose lifetime is independent of this
    // header and of [searchMode], so it can outlive the search UI and leave the
    // tab list filtered with no visible search box (#421). Whenever we are not
    // searching, drop any lingering query so all tabs are shown again.
    useEffect(() {
      if (!searchMode) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          // Leaving search drops the text too, so reopening starts empty
          // instead of showing a query that no longer filters anything.
          searchTextController.clear();
          if (ref.read(
            tabSearchRepositoryProvider(TabSearchPartition.preview).exists,
          )) {
            unawaited(
              ref
                  .read(
                    tabSearchRepositoryProvider(
                      TabSearchPartition.preview,
                    ).notifier,
                  )
                  .addQuery(''),
            );
          }
        });
      }

      return null;
    }, [searchMode]);

    useOnListenableChange(searchTextController, () async {
      if (ref.read(
        tabSearchRepositoryProvider(TabSearchPartition.preview).exists,
      )) {
        await ref
            .read(
              tabSearchRepositoryProvider(TabSearchPartition.preview).notifier,
            )
            .addQuery(searchTextController.text);
      }
    });

    return Material(
      color: scrolledUnder
          ? Theme.of(context).colorScheme.surfaceContainer
          : null,
      animateColor: true,
      //Fix layout issue https://github.com/flutter/flutter/issues/78748#issuecomment-1194680555
      child: Align(
        child: Padding(
          padding: EdgeInsets.only(
            right: 8.0,
            left: 8.0,
            top: MediaQuery.paddingOf(context).top + 8.0,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (searchMode)
                TextField(
                  controller: searchTextController,
                  focusNode: searchTextFocus,
                  autofocus: true,
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    prefixIcon: const Icon(MdiIcons.tabSearch, size: 18),
                    hintText: l10n.browser_hintSearchTabs,
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!hasSearchText)
                          SearchBarButtons(
                            offered: const [SearchBarButton.voiceSearch],
                            onText: (text) => searchTextController.text = text,
                          ),
                        IconButton(
                          onPressed: () {
                            if (searchTextController.text.isNotEmpty) {
                              searchTextController.clear();
                              searchTextFocus.requestFocus();
                            } else {
                              ref
                                  .read(
                                    tabViewSearchModeControllerProvider
                                        .notifier,
                                  )
                                  .hide();
                            }
                          },
                          icon: const Icon(Icons.clear),
                        ),
                      ],
                    ),
                  ),
                )
              else if (pick != null)
                _TabPickTitleRow(title: pick.request.title, onClose: onClose)
              else if (!actionsAtBottom)
                _TabViewActionRow(tabsViewMode: tabsViewMode),
              // Under the search field only, as in an M3 search view.
              if (searchMode) const Divider(),
              if (pick != null
                  ? pick.typeFilters.isNotEmpty
                  : tabTypeFilterBarVisible)
                const _TabTypeFilterBar(),
              // Always: the Synced chip and the way back to local tabs live
              // here too, and while containers are hidden ContainerChips
              // reduces itself to navigation, or to nothing (P5).
              _TabFilters(tabsViewMode: tabsViewMode),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

/// The top row of the tray while it picks a tab: what the pick is for, a
/// way out, and the tray's search. The tray's actions (filters, sort, view
/// mode, closing tabs) belong to the tray itself and are left out.
class _TabPickTitleRow extends ConsumerWidget {
  final String title;
  final VoidCallback onClose;

  const _TabPickTitleRow({required this.title, required this.onClose});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);

    return Row(
      children: [
        IconButton(
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          onPressed: onClose,
          icon: const Icon(Icons.close),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        IconButton(
          icon: const Icon(MdiIcons.tabSearch),
          tooltip: l10n.browser_tooltipSearchInsideTabs,
          onPressed: () {
            ref.read(tabViewSearchModeControllerProvider.notifier).show();
          },
        ),
      ],
    );
  }
}

/// Tells [TabViewHeader] whether the tabs are scrolled under it, from the
/// notifications of the scroll view in [child], as an [AppBar] learns it.
///
/// Not from the tab list's [ScrollController]: it stays silent when the tray
/// swaps its scroll view for another (a change of view mode, scope or column
/// count), while the new one reports its metrics once laid out. So [child]
/// shows a scroll view in every state, even with nothing to list, or the
/// header would keep the last one's color.
class TabViewScrolledUnderListener extends StatelessWidget {
  /// What [TabViewHeader.scrolledUnder] reads.
  final ValueNotifier<bool> scrolledUnder;
  final Widget child;

  const TabViewScrolledUnderListener({
    super.key,
    required this.scrolledUnder,
    required this.child,
  });

  bool _update(int depth, ScrollMetrics metrics) {
    // The tab list itself, not a scroll view inside it.
    if (depth == 0 && metrics.axis == Axis.vertical) {
      scrolledUnder.value = metrics.extentBefore > 0;
    }

    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) =>
          _update(notification.depth, notification.metrics),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (notification) =>
            _update(notification.depth, notification.metrics),
        child: child,
      ),
    );
  }
}

/// The tab tray's action row at the bottom of the tray, within thumb reach,
/// for [GeneralSettings.tabTrayActionsAtBottom] (#651). While that setting is
/// off, [TabViewHeader] carries the row instead, and this only keeps the
/// tray's content clear of the navigation bar.
///
/// An M3 bottom app bar, in the surface container color and without a divider
/// above it. It reaches behind the navigation bar (or the keyboard), where its
/// parent leaves that to it, and keeps the row above the bar.
///
/// The search it opens still appears in the header, at the top, where the
/// keyboard cannot cover it.
class TabViewActionBar extends ConsumerWidget {
  /// Height of the row, above the navigation bar.
  static const height = 56.0;

  final TabsViewMode tabsViewMode;

  const TabViewActionBar({super.key, required this.tabsViewMode});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actionsAtBottom = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (settings) => settings.tabTrayActionsAtBottom,
      ),
    );

    // The navigation bar, or the keyboard while it covers the bar.
    final bottomInset = math.max(
      MediaQuery.paddingOf(context).bottom,
      MediaQuery.viewInsetsOf(context).bottom,
    );

    if (!actionsAtBottom) {
      return SizedBox(height: bottomInset);
    }

    final color = Theme.of(context).colorScheme.surfaceContainer;

    // The bar is what the navigation bar shows, so it sets the bar's style,
    // and colors a bar this can't reach.
    return BrowserSystemBarsRegion(
      color: color,
      child: Material(
        color: color,
        child: Padding(
          padding: EdgeInsets.only(left: 8.0, right: 8.0, bottom: bottomInset),
          child: SizedBox(
            height: height,
            child: _TabViewActionRow(tabsViewMode: tabsViewMode),
          ),
        ),
      ),
    );
  }
}

/// Search, filter, view mode, AI suggestions, reorder and the tab actions
/// menu — in the header, or in [TabViewActionBar] at the bottom.
class _TabViewActionRow extends HookConsumerWidget {
  final TabsViewMode tabsViewMode;

  const _TabViewActionRow({required this.tabsViewMode});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);

    final viewModeMenuController = useMenuController();
    final tabsActionMenuController = useMenuController();
    final filterMenuController = useMenuController();

    final enableAiFeatures = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (settings) => settings.containerSuggestionsActive,
      ),
    );
    final isSyncedScope = ref.watch(
      effectiveTabsTrayScopeProvider.select(
        (scope) => scope == TabsTrayScope.synced,
      ),
    );
    final canManualTabReorder = ref.watch(canManualTabReorderProvider);
    final tabsReorderable = ref.watch(tabsReorderableControllerProvider);
    final treeViewModeShown = ref.watch(treeViewModeShownProvider);
    final canManualReorder =
        !isSyncedScope &&
        tabsViewMode != TabsViewMode.tree &&
        canManualTabReorder;

    return Row(
      children: [
        if (tabsViewMode != TabsViewMode.tree)
          IconButton(
            icon: const Icon(MdiIcons.tabSearch),
            iconSize: 18,
            padding: EdgeInsets.zero,
            tooltip: l10n.browser_tooltipSearchInsideTabs,
            onPressed: () {
              ref.read(tabViewSearchModeControllerProvider.notifier).show();
            },
          ),
        if (!isSyncedScope && tabsViewMode != TabsViewMode.tree)
          Consumer(
            builder: (context, ref, child) {
              final filterOptions = ref.watch(tabViewFilterControllerProvider);
              final hierarchyDisplayShown = ref.watch(
                generalSettingsWithDefaultsProvider.select(
                  (s) => s.isFeatureShown(FeatureId.tabsHierarchyDisplay),
                ),
              );
              final showTypeFilter = ref.watch(
                generalSettingsWithDefaultsProvider.select(
                  (s) => s.tabTrayShowTypeFilter,
                ),
              );
              // The tab-type filter shows itself in [_TabTypeFilterBar].
              final hasActiveFilter = filterOptions.copyWith
                  .tabTypeFilter(TabTypeFilter.all)
                  .hasActiveFilter;

              return AppMenuAnchor(
                controller: filterMenuController,
                consumeOutsideTap: true,
                menuChildren: [
                  // Sort
                  SubmenuButton(
                    leadingIcon: const Icon(Icons.sort),
                    menuChildren: [
                      ...TabSortType.values.map(
                        (sort) => MenuChoiceItem(
                          selected: filterOptions.sortType == sort,
                          leadingIcon: Icon(sort.icon),
                          child: Text(sort.label(context)),
                          onPressed: () {
                            ref
                                .read(tabViewFilterControllerProvider.notifier)
                                .setSortType(sort);
                          },
                        ),
                      ),
                      const Divider(),
                      // Checkbox items, so the checked state is announced.
                      CheckboxMenuButton(
                        // The default manual order always puts pinned tabs
                        // first.
                        value:
                            filterOptions.sortPinnedFirst ||
                            filterOptions.sortType.sortField == null,
                        onChanged: filterOptions.sortType.sortField == null
                            ? null
                            : (value) {
                                if (value != null) {
                                  ref
                                      .read(
                                        tabViewFilterControllerProvider
                                            .notifier,
                                      )
                                      .setSortPinnedFirst(value);
                                }
                              },
                        child: Text(l10n.browser_sortPinnedFirst),
                      ),
                    ],
                    child: Text(l10n.browser_filterSort),
                  ),
                  if (hierarchyDisplayShown)
                    CheckboxMenuButton(
                      value: filterOptions.showHierarchicalTabs,
                      onChanged: (value) {
                        if (value != null) {
                          ref
                              .read(tabViewFilterControllerProvider.notifier)
                              .setShowHierarchicalTabs(value);
                        }
                      },
                      child: Text(l10n.browser_hierarchicalView),
                    ),
                  CheckboxMenuButton(
                    value: showTypeFilter,
                    onChanged: (value) async {
                      if (value == null) return;
                      await ref
                          .read(generalSettingsRepositoryProvider.notifier)
                          .updateSettings(
                            (current) =>
                                current.copyWith.tabTrayShowTypeFilter(value),
                          );
                    },
                    child: Text(l10n.browser_showTabTypeFilter),
                  ),
                  const Divider(),
                  // Date range picker
                  MenuItemButton(
                    closeOnActivate: false,
                    leadingIcon: const Icon(MdiIcons.calendarRange),
                    trailingIcon: filterOptions.dateRange != null
                        ? IconButton(
                            onPressed: () {
                              ref
                                  .read(
                                    tabViewFilterControllerProvider.notifier,
                                  )
                                  .setDateRange(null);
                            },
                            icon: const Icon(Icons.clear),
                          )
                        : null,
                    child: filterOptions.dateRange != null
                        ? Text(
                            '${DateFormat.yMd().format(filterOptions.dateRange!.start)} - ${DateFormat.yMd().format(filterOptions.dateRange!.end)}',
                          )
                        : Text(l10n.browser_filterDate),
                    onPressed: () async {
                      final range = await showDateRangePicker(
                        context: context,
                        anchorPoint: preferredAnchorPoint(
                          MediaQuery.of(context),
                        ),
                        initialDateRange: filterOptions.dateRange,
                        firstDate: DateTime.now().subtract(
                          const Duration(days: 365),
                        ),
                        lastDate: DateTime.now(),
                      );
                      if (range != null) {
                        ref
                            .read(tabViewFilterControllerProvider.notifier)
                            .setDateRange(
                              DateTimeRange(
                                start: range.start,
                                end: range.end.add(
                                  const Duration(days: 1) -
                                      const Duration(milliseconds: 1),
                                ),
                              ),
                            );
                      }
                    },
                  ),
                  // Quick intervals
                  SubmenuButton(
                    leadingIcon: const Icon(MdiIcons.clockOutline),
                    menuChildren: TabQuickInterval.values
                        .map(
                          // Tapping the chosen one turns the filter off.
                          (interval) => MenuChoiceItem(
                            selected: filterOptions.quickInterval == interval,
                            child: Text(interval.label(context)),
                            onPressed: () {
                              ref
                                  .read(
                                    tabViewFilterControllerProvider.notifier,
                                  )
                                  .setQuickInterval(
                                    filterOptions.quickInterval == interval
                                        ? null
                                        : interval,
                                  );
                            },
                          ),
                        )
                        .toList(),
                    child: Text(l10n.browser_quickInterval),
                  ),
                  const Divider(),
                  // Reset
                  MenuItemButton(
                    leadingIcon: const Icon(MdiIcons.restore),
                    child: Text(l10n.browser_resetFilter),
                    onPressed: () {
                      ref
                          .read(tabViewFilterControllerProvider.notifier)
                          .reset();
                    },
                  ),
                ],
                child: IconButton(
                  tooltip: l10n.browser_tooltipFilterAndSort,
                  onPressed: () {
                    if (filterMenuController.isOpen) {
                      filterMenuController.close();
                    } else {
                      filterMenuController.open();
                    }
                  },
                  icon: Badge(
                    isLabelVisible: hasActiveFilter,
                    child: const Icon(MdiIcons.filter, size: 18),
                  ),
                ),
              );
            },
          ),
        const Spacer(),
        AppMenuAnchor(
          controller: viewModeMenuController,
          menuChildren: offeredTabsViewModes(treeShown: treeViewModeShown)
              .map(
                (mode) => MenuChoiceItem(
                  selected: mode == tabsViewMode,
                  leadingIcon: Icon(mode.icon),
                  child: Text(mode.label(context)),
                  onPressed: () {
                    if (mode == TabsViewMode.tree) {
                      ref
                          .read(tabViewSearchModeControllerProvider.notifier)
                          .hide();
                    }

                    ref.read(tabsViewModeControllerProvider.notifier).set(mode);
                  },
                ),
              )
              .toList(),
          child: IconButton(
            tooltip: l10n.browser_tooltipChangeViewMode,
            onPressed: isSyncedScope
                ? null
                : () {
                    if (viewModeMenuController.isOpen) {
                      viewModeMenuController.close();
                    } else {
                      viewModeMenuController.open();
                    }
                  },
            icon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(tabsViewMode.icon, size: 18),
                const Icon(Icons.arrow_drop_down, size: 18),
              ],
            ),
          ),
        ),
        if (enableAiFeatures &&
            switch (tabsViewMode) {
              TabsViewMode.list || TabsViewMode.grid => true,
              TabsViewMode.tree => false,
            })
          Consumer(
            builder: (context, ref, child) {
              final tabSuggestionsEnabled = ref.watch(
                persistedBoolProvider(PersistedBoolKey.tabSuggestions),
              );
              final downloadProgress = ref.watch(mlDownloadStateProvider);

              return Badge(
                isLabelVisible: downloadProgress != null,
                offset: const Offset(-2, 2),
                label: downloadProgress != null
                    ? Text(
                        '${downloadProgress.progress.toInt()}%',
                        style: const TextStyle(fontSize: 10),
                      )
                    : null,
                child: IconButton.filledTonal(
                  icon: const Icon(MdiIcons.imageAutoAdjust),
                  isSelected: tabSuggestionsEnabled,
                  iconSize: 18,
                  padding: EdgeInsets.zero,
                  tooltip: downloadProgress != null
                      ? l10n.browser_downloadingAiModelsProgress(
                          downloadProgress.progress.toInt(),
                        )
                      : tabSuggestionsEnabled
                      ? l10n.browser_disableAiTabSuggestions
                      : l10n.browser_enableAiTabSuggestionsTooltip,
                  onPressed: () async {
                    if (!tabSuggestionsEnabled) {
                      final result = await showEnableAiTabSuggestionsDialog(
                        context,
                      );

                      if (result == true) {
                        ref
                            .read(
                              persistedBoolProvider(
                                PersistedBoolKey.tabSuggestions,
                              ).notifier,
                            )
                            .set(true);
                      }
                    } else {
                      ref
                          .read(
                            persistedBoolProvider(
                              PersistedBoolKey.tabSuggestions,
                            ).notifier,
                          )
                          .set(false);
                    }
                  },
                ),
              );
            },
          ),
        if (switch (tabsViewMode) {
          TabsViewMode.list || TabsViewMode.grid => true,
          TabsViewMode.tree => false,
        })
          IconButton.filledTonal(
            icon: const Icon(Icons.swap_vert),
            isSelected: tabsReorderable,
            iconSize: 18,
            padding: EdgeInsets.zero,
            tooltip: tabsReorderable
                ? l10n.browser_disableReorderingMode
                : canManualReorder
                ? l10n.browser_enableReorderingMode
                : l10n.browser_reorderingRequiresDefaultManualMode,
            onPressed: canManualReorder
                ? () {
                    final wasEnabled = tabsReorderable;

                    ref
                        .read(tabsReorderableControllerProvider.notifier)
                        .toggle();

                    // Show info when enabling reordering
                    if (!wasEnabled && context.mounted) {
                      ui_helper.showInfoMessage(
                        context,
                        l10n.browser_dragAndDropTabsToReorder,
                      );
                    }
                  }
                : null,
          ),
        Consumer(
          builder: (context, ref, child) {
            // The id is known synchronously; the row it points at
            // loads asynchronously. Scope the tab-bulk actions to
            // the id, or they would fall back to "unassigned"
            // during that window.
            final selectedContainerId = ref.watch(selectedContainerProvider);
            final selectedContainer = ref.watch(
              selectedContainerDataProvider.select((value) => value.value),
            );

            // Tab-bulk actions scoped to the container currently in
            // view. The container's own actions (edit, pin, assigned
            // sites, delete) hang off the chip's long-press menu,
            // which is the same [ContainerMenu] with more items
            // enabled.
            return ContainerMenu(
              controller: tabsActionMenuController,
              container: selectedContainer,
              scopeContainerId: selectedContainerId,
              // The synced scope lists tabs from other devices;
              // none of these act on them.
              enabled: !isSyncedScope,
              enableCloseFilteredTabs: tabsViewMode != TabsViewMode.tree,
              builder: (context, controller, _) => IconButton(
                tooltip: l10n.browser_tooltipTabActions,
                onPressed: () {
                  if (controller.isOpen) {
                    controller.close();
                  } else {
                    controller.open();
                  }
                },
                icon: const Icon(MdiIcons.dotsVertical),
              ),
            );
          },
        ),
      ],
    );
  }
}

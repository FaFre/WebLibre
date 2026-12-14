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

import 'package:flutter/services.dart';
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:text_scroll/text_scroll.dart';
import 'package:weblibre/core/design/app_colors.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/extensions/uri.dart';
import 'package:weblibre/features/geckoview/domain/controllers/bottom_sheet.dart';
import 'package:weblibre/features/geckoview/domain/entities/states/tab.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/entities/sheet.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/providers/site_settings_badge_provider.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/tab_icon.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/toolbar_button.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/selected_container.dart';
import 'package:weblibre/features/geckoview/features/tabs/utils/container_colors.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/features/web_search/domain/controllers/sandbox_capture_controller.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/qr_scanner_button.dart';
import 'package:weblibre/presentation/widgets/speech_to_text_button.dart';
import 'package:weblibre/presentation/widgets/uri_breadcrumb.dart';

class CompactAppBarTitle extends ConsumerWidget {
  const CompactAppBarTitle({
    super.key,
    this.containerColor,
    this.useCustomColor = false,
  });

  final Color? containerColor;
  final bool useCustomColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabState = ref.watch(selectedTabStateProvider);
    final selectedTabType = ref.watch(selectedTabTypeProvider);
    final settings = ref.watch(generalSettingsWithDefaultsProvider);
    final isTabTuneledAsync = ref.watch(isTabTunneledProvider(tabState?.id));
    final siteSettingsBadgeState = ref.watch(
      showSiteSettingsBadgeProvider.select(
        (value) => value.value ?? SiteSettingsBadgeState.hidden,
      ),
    );

    final showBrowserHome = ref.watch(shouldShowBrowserHomeProvider);
    final homeSearchBarPlacement = ref.watch(
      effectiveHomeSearchBarPlacementProvider,
    );
    final sandboxSourceUri = ref.watch(
      sandboxSourceUriForTabProvider(tabId: tabState?.id),
    );

    // No tab to address, or one the home surface is covering. Home is a layer
    // over the selected tab rather than a tab of its own, so the selection
    // outlives it: addressing that tab anyway left the page's URL and icon in
    // the pill of a screen that is not showing that page, and handed the same
    // URL to the search screen as the text to edit (#623).
    if (tabState == null || showBrowserHome) {
      return _EmptyAppBarAddressField(
        // On home this field is a second way into the same place as
        // [HomeSearchPill], which offers the configured default. Following the
        // covered tab's type instead would have the two disagree about what
        // they open on the one screen that can show both.
        tabType: showBrowserHome
            ? settings.effectiveDefaultCreateTabType
            : (selectedTabType ?? settings.effectiveDefaultCreateTabType),
        // The tools turn this field from "no page loaded" into the home
        // surface's search entry, which is only what it is when the pill has
        // stood down for it. Everywhere else the row has a page's worth of
        // buttons beside it and no width to spare.
        showSearchTools:
            showBrowserHome &&
            homeSearchBarPlacement == HomeSearchBarPlacement.tabBar,
      );
    }

    return CompactAppBarTitleView(
      tabState: tabState,
      isTabTunneled:
          isTabTuneledAsync.hasValue && isTabTuneledAsync.value == true,
      siteSettingsBadgeState: siteSettingsBadgeState,
      longPressUrlCopy: settings.tabBarLongPressUrlCopy,
      containerColor: containerColor,
      useCustomColor: useCustomColor,
      sandboxSourceUri: sandboxSourceUri,
      onSiteSettingsTap: () {
        ref
            .read(bottomSheetControllerProvider.notifier)
            .show(SiteSettingsSheet(tabState: tabState));
      },
      onTitleTap: () async {
        await SearchRoute(
          tabId: tabState.id,
          searchText: searchTextForTab(tabState, sandboxSourceUri),
          tabType: tabState.tabMode.toTabType(),
        ).push(context);
      },
    );
  }
}

class CompactAppBarTitleView extends StatelessWidget {
  const CompactAppBarTitleView({
    super.key,
    required this.tabState,
    required this.isTabTunneled,
    required this.siteSettingsBadgeState,
    required this.onSiteSettingsTap,
    required this.onTitleTap,
    this.tabIcon,
    this.longPressUrlCopy = true,
    this.containerColor,
    this.useCustomColor = false,
    this.sandboxSourceUri,
  });

  final TabState tabState;
  final bool isTabTunneled;
  final SiteSettingsBadgeState siteSettingsBadgeState;
  final VoidCallback onSiteSettingsTap;
  final VoidCallback onTitleTap;
  final Widget? tabIcon;
  final bool longPressUrlCopy;
  final Color? containerColor;
  final bool useCustomColor;
  final Uri? sandboxSourceUri;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final appColors = AppColors.of(context);
    final containerColor = this.containerColor;
    final containerPalette = containerColor != null
        ? ContainerColors.palette(
            context,
            containerColor,
            useCustomColor: useCustomColor,
          )
        : null;

    return Row(
      children: [
        ToolbarButton(
          onTap: onSiteSettingsTap,
          semanticLabel: l10n.browser_siteSettingsButton,
          child: Padding(
            padding: const EdgeInsets.only(right: 4.0),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                tabIcon ?? TabIcon(tabState: tabState, iconSize: 24),
                if (siteSettingsBadgeState != SiteSettingsBadgeState.hidden)
                  Positioned(
                    top: -4,
                    right: -4,
                    child: Icon(
                      siteSettingsBadgeState == SiteSettingsBadgeState.improved
                          ? MdiIcons.shield
                          : MdiIcons.shieldAlert,
                      size: 10,
                      color:
                          siteSettingsBadgeState ==
                              SiteSettingsBadgeState.improved
                          ? Colors.green
                          : appColors.warningAmber,
                    ),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: GestureDetector(
            onTap: onTitleTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeInOut,
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
              decoration: BoxDecoration(
                color: containerColor != null
                    ? containerPalette!.surfaceColor
                    : theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(24),
                border: containerPalette != null
                    ? Border.all(color: containerPalette.outlineColor)
                    : null,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (tabState.tabMode is PrivateTabMode) ...[
                    Icon(
                      MdiIcons.dominoMask,
                      semanticLabel: l10n.browser_privateTabIndicator,
                      color: appColors.privateTabPurple,
                      size: 16,
                    ),
                    const SizedBox(width: 4),
                  ] else if (tabState.tabMode is IsolatedTabMode) ...[
                    Icon(
                      MdiIcons.snowflake,
                      semanticLabel: l10n.browser_isolatedTabIndicator,
                      color: appColors.isolatedTabTeal,
                      size: 16,
                    ),
                    const SizedBox(width: 4),
                  ],
                  if (isTabTunneled) ...[
                    Icon(
                      MdiIcons.tunnelOutline,
                      size: 16,
                      semanticLabel: l10n.browser_proxiedTabIndicator,
                    ),
                    const SizedBox(width: 4),
                  ],
                  if (sandboxSourceUri != null) ...[
                    Icon(
                      MdiIcons.archiveLockOutline,
                      semanticLabel: l10n.browser_certSandboxedCaptureTitle,
                      color: theme.colorScheme.tertiary,
                      size: 16,
                    ),
                    const SizedBox(width: 4),
                  ] else
                    _SecurityStatusIcon(
                      tabState: tabState,
                      size: 16,
                      containerColor: containerPalette?.accentColor,
                    ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: UriBreadcrumb(
                      uri: sandboxSourceUri ?? tabState.url,
                      showHttpScheme: false,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurface,
                      ),
                      onTooltipTriggered: longPressUrlCopy
                          ? () async {
                              await Clipboard.setData(
                                ClipboardData(
                                  text: (sandboxSourceUri ?? tabState.url)
                                      .toString(),
                                ),
                              );
                            }
                          : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8.0),
      ],
    );
  }
}

class AppBarTitle extends ConsumerWidget {
  const AppBarTitle({
    super.key,
    this.containerColor,
    this.useCustomColor = false,
  });

  final Color? containerColor;
  final bool useCustomColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabState = ref.watch(selectedTabStateProvider);
    final selectedTabType = ref.watch(selectedTabTypeProvider);
    final settings = ref.watch(generalSettingsWithDefaultsProvider);
    final isTabTuneledAsync = ref.watch(isTabTunneledProvider(tabState?.id));
    final siteSettingsBadgeState = ref.watch(
      showSiteSettingsBadgeProvider.select(
        (value) => value.value ?? SiteSettingsBadgeState.hidden,
      ),
    );

    final showBrowserHome = ref.watch(shouldShowBrowserHomeProvider);
    final homeSearchBarPlacement = ref.watch(
      effectiveHomeSearchBarPlacementProvider,
    );
    final sandboxSourceUri = ref.watch(
      sandboxSourceUriForTabProvider(tabId: tabState?.id),
    );

    // No tab to address, or one the home surface is covering. Home is a layer
    // over the selected tab rather than a tab of its own, so the selection
    // outlives it: addressing that tab anyway left the page's URL and icon in
    // the pill of a screen that is not showing that page, and handed the same
    // URL to the search screen as the text to edit (#623).
    if (tabState == null || showBrowserHome) {
      return _EmptyAppBarAddressField(
        // On home this field is a second way into the same place as
        // [HomeSearchPill], which offers the configured default. Following the
        // covered tab's type instead would have the two disagree about what
        // they open on the one screen that can show both.
        tabType: showBrowserHome
            ? settings.effectiveDefaultCreateTabType
            : (selectedTabType ?? settings.effectiveDefaultCreateTabType),
        // The tools turn this field from "no page loaded" into the home
        // surface's search entry, which is only what it is when the pill has
        // stood down for it. Everywhere else the row has a page's worth of
        // buttons beside it and no width to spare.
        showSearchTools:
            showBrowserHome &&
            homeSearchBarPlacement == HomeSearchBarPlacement.tabBar,
      );
    }

    return AppBarTitleView(
      tabState: tabState,
      isTabTunneled:
          isTabTuneledAsync.hasValue && isTabTuneledAsync.value == true,
      siteSettingsBadgeState: siteSettingsBadgeState,
      longPressUrlCopy: settings.tabBarLongPressUrlCopy,
      containerColor: containerColor,
      useCustomColor: useCustomColor,
      sandboxSourceUri: sandboxSourceUri,
      onSiteSettingsTap: () {
        ref
            .read(bottomSheetControllerProvider.notifier)
            .show(SiteSettingsSheet(tabState: tabState));
      },
      onTitleTap: () async {
        await SearchRoute(
          tabId: tabState.id,
          searchText: searchTextForTab(tabState, sandboxSourceUri),
          tabType: tabState.tabMode.toTabType(),
        ).push(context);
      },
    );
  }
}

class AppBarTitleView extends StatelessWidget {
  const AppBarTitleView({
    super.key,
    required this.tabState,
    required this.isTabTunneled,
    required this.siteSettingsBadgeState,
    required this.onSiteSettingsTap,
    required this.onTitleTap,
    required this.longPressUrlCopy,
    this.tabIcon,
    this.containerColor,
    this.useCustomColor = false,
    this.sandboxSourceUri,
  });

  final TabState tabState;
  final bool isTabTunneled;
  final SiteSettingsBadgeState siteSettingsBadgeState;
  final VoidCallback onSiteSettingsTap;
  final VoidCallback onTitleTap;
  final Widget? tabIcon;
  final bool longPressUrlCopy;
  final Color? containerColor;
  final bool useCustomColor;
  final Uri? sandboxSourceUri;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final appColors = AppColors.of(context);
    final containerColor = this.containerColor;
    final containerPalette = containerColor != null
        ? ContainerColors.palette(
            context,
            containerColor,
            useCustomColor: useCustomColor,
          )
        : null;

    return Row(
      children: [
        ToolbarButton(
          onTap: onSiteSettingsTap,
          semanticLabel: l10n.browser_siteSettingsButton,
          child: Padding(
            padding: const EdgeInsets.only(right: 4.0),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                tabIcon ?? TabIcon(tabState: tabState, iconSize: 24),
                if (siteSettingsBadgeState != SiteSettingsBadgeState.hidden)
                  Positioned(
                    top: -4,
                    right: -4,
                    child: Icon(
                      siteSettingsBadgeState == SiteSettingsBadgeState.improved
                          ? MdiIcons.shield
                          : MdiIcons.shieldAlert,
                      size: 10,
                      color:
                          siteSettingsBadgeState ==
                              SiteSettingsBadgeState.improved
                          ? Colors.green
                          : appColors.warningAmber,
                    ),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: GestureDetector(
            onTap: onTitleTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Skeletonizer(
                  enabled: tabState.title.isEmpty,
                  child: Skeleton.replace(
                    replacement: const Padding(
                      padding: EdgeInsets.only(right: 4, top: 1, bottom: 1),
                      child: Bone.text(),
                    ),
                    child: TextScroll(
                      key: ValueKey(tabState.title),
                      tabState.title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: theme.colorScheme.onSurface,
                      ),
                      velocity: const Velocity(pixelsPerSecond: Offset(75, 0)),
                      delayBefore: const Duration(milliseconds: 500),
                      pauseBetween: const Duration(milliseconds: 5000),
                      fadedBorder: true,
                      fadeBorderSide: FadeBorderSide.right,
                      fadedBorderWidth: 0.05,
                      intervalSpaces: 4,
                      numberOfReps: 2,
                    ),
                  ),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeInOut,
                  padding: containerColor != null
                      ? const EdgeInsets.symmetric(vertical: 2, horizontal: 8)
                      : EdgeInsets.zero,
                  decoration: BoxDecoration(
                    color: containerColor != null
                        ? containerPalette!.surfaceColor
                        : null,
                    borderRadius: BorderRadius.circular(12),
                    border: containerPalette != null
                        ? Border.all(color: containerPalette.outlineColor)
                        : null,
                  ),
                  child: Row(
                    children: [
                      if (tabState.tabMode is PrivateTabMode) ...[
                        Icon(
                          MdiIcons.dominoMask,
                          semanticLabel: l10n.browser_privateTabIndicator,
                          color: appColors.privateTabPurple,
                          size: 14,
                        ),
                        const SizedBox(width: 4),
                      ] else if (tabState.tabMode is IsolatedTabMode) ...[
                        Icon(
                          MdiIcons.snowflake,
                          semanticLabel: l10n.browser_isolatedTabIndicator,
                          color: appColors.isolatedTabTeal,
                          size: 14,
                        ),
                        const SizedBox(width: 4),
                      ],
                      if (isTabTunneled) ...[
                        Icon(
                          MdiIcons.tunnelOutline,
                          size: 14,
                          semanticLabel: l10n.browser_proxiedTabIndicator,
                        ),
                        const SizedBox(width: 4),
                      ],
                      if (sandboxSourceUri != null) ...[
                        Icon(
                          MdiIcons.archiveLockOutline,
                          semanticLabel: l10n.browser_certSandboxedCaptureTitle,
                          color: theme.colorScheme.tertiary,
                          size: 14,
                        ),
                        const SizedBox(width: 4),
                      ] else
                        _SecurityStatusIcon(
                          tabState: tabState,
                          size: 14,
                          containerColor: containerPalette?.accentColor,
                        ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: UriBreadcrumb(
                          uri: sandboxSourceUri ?? tabState.url,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurface,
                          ),
                          onTooltipTriggered: longPressUrlCopy
                              ? () async {
                                  await Clipboard.setData(
                                    ClipboardData(
                                      text: (sandboxSourceUri ?? tabState.url)
                                          .toString(),
                                    ),
                                  );
                                }
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8.0),
      ],
    );
  }
}

/// Side-rail variant of the address field: an upright site-settings favicon
/// button stacked above the URL, which is rendered as rotated ("vertical")
/// text like a bookshelf spine. Reuses all the same content/behaviour as
/// [AppBarTitle] — only the layout is rotated.
class RailAppBarTitle extends ConsumerWidget {
  const RailAppBarTitle({
    super.key,
    required this.quarterTurns,
    this.containerColor,
    this.useCustomColor = false,
  });

  /// Rotation applied to the URL text. 3 (bottom-to-top) reads best on a left
  /// rail; 1 (top-to-bottom) on a right rail.
  final int quarterTurns;
  final Color? containerColor;
  final bool useCustomColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabState = ref.watch(selectedTabStateProvider);
    final selectedTabType = ref.watch(selectedTabTypeProvider);
    final settings = ref.watch(generalSettingsWithDefaultsProvider);
    final isTabTuneledAsync = ref.watch(isTabTunneledProvider(tabState?.id));
    final siteSettingsBadgeState = ref.watch(
      showSiteSettingsBadgeProvider.select(
        (value) => value.value ?? SiteSettingsBadgeState.hidden,
      ),
    );

    // Same rule as the horizontal title above: the home surface covers the
    // selected tab without replacing it, so its address is not this screen's.
    final showBrowserHome = ref.watch(shouldShowBrowserHomeProvider);
    final sandboxSourceUri = ref.watch(
      sandboxSourceUriForTabProvider(tabId: tabState?.id),
    );

    if (tabState == null || showBrowserHome) {
      return _EmptyRailAddressField(
        quarterTurns: quarterTurns,
        onTap: () async {
          await SearchRoute(
            tabType: showBrowserHome
                ? settings.effectiveDefaultCreateTabType
                : (selectedTabType ?? settings.effectiveDefaultCreateTabType),
          ).push(context);
        },
      );
    }

    return RailAppBarTitleView(
      tabState: tabState,
      quarterTurns: quarterTurns,
      isTabTunneled:
          isTabTuneledAsync.hasValue && isTabTuneledAsync.value == true,
      siteSettingsBadgeState: siteSettingsBadgeState,
      longPressUrlCopy: settings.tabBarLongPressUrlCopy,
      containerColor: containerColor,
      useCustomColor: useCustomColor,
      sandboxSourceUri: sandboxSourceUri,
      onSiteSettingsTap: () {
        ref
            .read(bottomSheetControllerProvider.notifier)
            .show(SiteSettingsSheet(tabState: tabState));
      },
      onTitleTap: () async {
        await SearchRoute(
          tabId: tabState.id,
          searchText: searchTextForTab(tabState, sandboxSourceUri),
          tabType: tabState.tabMode.toTabType(),
        ).push(context);
      },
    );
  }
}

class RailAppBarTitleView extends StatelessWidget {
  const RailAppBarTitleView({
    super.key,
    required this.tabState,
    required this.quarterTurns,
    required this.isTabTunneled,
    required this.siteSettingsBadgeState,
    required this.onSiteSettingsTap,
    required this.onTitleTap,
    this.tabIcon,
    this.longPressUrlCopy = true,
    this.containerColor,
    this.useCustomColor = false,
    this.sandboxSourceUri,
  });

  final TabState tabState;
  final int quarterTurns;
  final bool isTabTunneled;
  final SiteSettingsBadgeState siteSettingsBadgeState;
  final VoidCallback onSiteSettingsTap;
  final VoidCallback onTitleTap;
  final Widget? tabIcon;
  final bool longPressUrlCopy;
  final Color? containerColor;
  final bool useCustomColor;
  final Uri? sandboxSourceUri;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final appColors = AppColors.of(context);
    final containerColor = this.containerColor;
    final containerPalette = containerColor != null
        ? ContainerColors.palette(
            context,
            containerColor,
            useCustomColor: useCustomColor,
          )
        : null;

    // One pill for the favicon and the address, the way the horizontal bar
    // reads "icon + URL" as a single control. A favicon of its own above the
    // pill floated in the gap between the tab list and the address field.
    //
    // The favicon keeps its upright slot at the pill's top end and its own tap
    // target for site settings; the rest of the pill opens the address bar.
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeInOut,
      width: double.infinity,
      decoration: BoxDecoration(
        color: containerColor != null
            ? containerPalette!.surfaceColor
            : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(24),
        border: containerPalette != null
            ? Border.all(color: containerPalette.outlineColor)
            : null,
      ),
      child: Column(
        children: [
          ToolbarButton(
            onTap: onSiteSettingsTap,
            semanticLabel: l10n.browser_siteSettingsButton,
            // Clear of the pill's rounded end at the top, close to the
            // address below so the two read as one.
            padding: const EdgeInsets.fromLTRB(8.0, 12.0, 8.0, 4.0),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                tabIcon ?? TabIcon(tabState: tabState, iconSize: 24),
                if (siteSettingsBadgeState != SiteSettingsBadgeState.hidden)
                  Positioned(
                    top: -4,
                    right: -4,
                    child: Icon(
                      siteSettingsBadgeState == SiteSettingsBadgeState.improved
                          ? MdiIcons.shield
                          : MdiIcons.shieldAlert,
                      size: 10,
                      color:
                          siteSettingsBadgeState ==
                              SiteSettingsBadgeState.improved
                          ? Colors.green
                          : appColors.warningAmber,
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: onTitleTap,
              // The whole remaining pill opens the address bar, not only the
              // painted text.
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4.0, 4.0, 4.0, 12.0),
                child: RotatedBox(
                  quarterTurns: quarterTurns,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (tabState.tabMode is PrivateTabMode) ...[
                        Icon(
                          MdiIcons.dominoMask,
                          semanticLabel: l10n.browser_privateTabIndicator,
                          color: appColors.privateTabPurple,
                          size: 16,
                        ),
                        const SizedBox(width: 4),
                      ] else if (tabState.tabMode is IsolatedTabMode) ...[
                        Icon(
                          MdiIcons.snowflake,
                          semanticLabel: l10n.browser_isolatedTabIndicator,
                          color: appColors.isolatedTabTeal,
                          size: 16,
                        ),
                        const SizedBox(width: 4),
                      ],
                      if (isTabTunneled) ...[
                        Icon(
                          MdiIcons.tunnelOutline,
                          size: 16,
                          semanticLabel: l10n.browser_proxiedTabIndicator,
                        ),
                        const SizedBox(width: 4),
                      ],
                      if (sandboxSourceUri != null) ...[
                        Icon(
                          MdiIcons.archiveLockOutline,
                          semanticLabel: l10n.browser_certSandboxedCaptureTitle,
                          color: theme.colorScheme.tertiary,
                          size: 16,
                        ),
                        const SizedBox(width: 4),
                      ] else
                        _SecurityStatusIcon(
                          tabState: tabState,
                          size: 16,
                          containerColor: containerPalette?.accentColor,
                        ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: UriBreadcrumb(
                          uri: sandboxSourceUri ?? tabState.url,
                          showHttpScheme: false,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurface,
                          ),
                          onTooltipTriggered: longPressUrlCopy
                              ? () async {
                                  await Clipboard.setData(
                                    ClipboardData(
                                      text: (sandboxSourceUri ?? tabState.url)
                                          .toString(),
                                    ),
                                  );
                                }
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyRailAddressField extends StatelessWidget {
  const _EmptyRailAddressField({
    required this.onTap,
    required this.quarterTurns,
  });

  final VoidCallback onTap;
  final int quarterTurns;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);

    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(24),
        ),
        alignment: Alignment.center,
        child: RotatedBox(
          quarterTurns: quarterTurns,
          child: Text(
            l10n.browser_searchOrEnterUrl,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

class _SecurityStatusIcon extends StatelessWidget {
  const _SecurityStatusIcon({
    required this.tabState,
    required this.size,
    this.containerColor,
  });

  final TabState tabState;
  final double size;
  final Color? containerColor;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    // Labeled with the site sheet's wording for the same states. The reader
    // view and loading glyphs say nothing about the connection, so they stay
    // silent rather than read out as a lock.
    if (tabState.url.isHttp) {
      return Icon(
        MdiIcons.lockOff,
        color: Theme.of(context).colorScheme.error,
        size: size,
        semanticLabel: l10n.browser_certConnectionNotSecure,
      );
    } else if (tabState.readerableState.active) {
      return ExcludeSemantics(
        child: Icon(MdiIcons.lockMinus, color: containerColor, size: size),
      );
    } else if (!tabState.securityInfoState.secure) {
      return Icon(
        MdiIcons.lockAlert,
        color: Theme.of(context).colorScheme.errorContainer,
        size: size,
        semanticLabel: l10n.browser_certConnectionNotSecure,
      );
    } else if (!tabState.isLoading) {
      return Icon(
        MdiIcons.lock,
        color: containerColor,
        size: size,
        semanticLabel: l10n.browser_certConnectionSecure,
      );
    }

    return ExcludeSemantics(
      child: Icon(MdiIcons.timerSand, color: containerColor, size: size),
    );
  }
}

/// The address field with no tab behind it.
///
/// With [showSearchTools] it is the home surface's search entry under
/// [HomeSearchBarPlacement.tabBar], and grows the same leading icon and
/// QR/voice buttons [HomeSearchPill] carries — the row is otherwise empty here
/// (no favicon, no site settings, no page actions), so there is room for them
/// exactly where there would not be beside a loaded page.
///
/// Like the pill, the tools cannot type into anything: there is no live field
/// in the toolbar. They hand their result to the search screen as its initial
/// text, and neither auto-submits — speech recognition misfires, and a scanned
/// code is untrusted input that should not navigate on its own.
class _EmptyAppBarAddressField extends StatelessWidget {
  const _EmptyAppBarAddressField({
    required this.tabType,
    this.showSearchTools = false,
  });

  final TabType tabType;
  final bool showSearchTools;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);

    void openSearch([String? initialText]) {
      unawaited(
        SearchRoute(
          tabType: tabType,
          // The route encodes this into a path segment, so an empty string
          // would leave a trailing slash that no longer matches the pattern.
          searchText: (initialText == null || initialText.isEmpty)
              ? SearchRoute.emptySearchText
              : initialText,
        ).push(context),
      );
    }

    final label = Text(
      l10n.browser_searchOrEnterUrl,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurface,
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(24),
        ),
        clipBehavior: Clip.antiAlias,
        child: showSearchTools
            ? Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: openSearch,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                        child: Row(
                          children: [
                            Icon(
                              Icons.search,
                              size: 18,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Expanded(child: label),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // The bar row is [kToolbarHeight] tall and this field only
                  // part of it, so the buttons have to give up their default
                  // 48px tap target or they force the pill taller than the row.
                  IconButtonTheme(
                    data: IconButtonThemeData(
                      style: IconButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size.square(32),
                        iconSize: 18,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        foregroundColor: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        QrScannerButton(
                          onScanResult: (scanResult) {
                            final code = scanResult?.code;
                            if (code == null || !context.mounted) return;

                            openSearch(code);
                          },
                        ),
                        const SizedBox(width: 4),
                        SpeechToTextButton(
                          onTextReceived: (text) {
                            if (!context.mounted) return;

                            openSearch(text);
                          },
                        ),
                        const SizedBox(width: 8),
                      ],
                    ),
                  ),
                ],
              )
            : GestureDetector(
                onTap: openSearch,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 12,
                  ),
                  alignment: Alignment.center,
                  child: label,
                ),
              ),
      ),
    );
  }
}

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
import 'package:copy_with_extension/copy_with_extension.dart';
import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart'
    show AppLinksMode, UploadMetadataReviewMode;
import 'package:json_annotation/json_annotation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/design/window_size_class.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/domain/entities/remembered_prompt.dart';
import 'package:weblibre/domain/entities/search_bar_button.dart';
import 'package:weblibre/domain/feature_policy/feature_policy.dart';
import 'package:weblibre/features/app_links/domain/entities/app_link_rule.dart';
import 'package:weblibre/features/app_links/domain/entities/context_app_link_policy.dart';
import 'package:weblibre/features/bangs/data/models/bang_group.dart';
import 'package:weblibre/features/bangs/data/models/bang_key.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/entities/home_target.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/child_tab_placement.dart';
import 'package:weblibre/features/intent_gatekeeper/domain/entities/intent_source_policy.dart';
import 'package:weblibre/features/search/domain/entities/abstract/i_search_suggestion_provider.dart';
import 'package:weblibre/features/wallpaper/domain/entities/home_wallpaper.dart';

part 'general_settings.g.dart';

const _fallbackSearchProvider = BangKey(
  group: BangGroup.general,
  trigger: 'wikipedia',
);
const _fallbackAutocompleteProvider = SearchSuggestionProviders.none;

/// [GeneralSettings.appLocale] value that follows the system locale. A stored
/// null cannot express this: it reads back the same as "never set".
const appLocaleSystem = 'system';

/// App UI language for users who have not picked one.
///
/// English for now, while the translations are new: the user opts into their
/// language (or [appLocaleSystem]) in settings. Setting this to
/// [appLocaleSystem] makes the system locale the default instead.
const defaultAppLocale = 'en';

const defaultUiScaleFactor = 1.0;
const minUiScaleFactor = 0.5;
const maxUiScaleFactor = 1.5;
const uiScaleFactorStep = 0.05;

/// Max number of inline chevron glyphs shown on a quick tab switcher chip
/// before the depth indicator collapses into a single icon + count badge.
/// A value of 0 hides the hierarchy indicator entirely.
const defaultQuickTabSwitcherHierarchyGlyphs = 2;
const minQuickTabSwitcherHierarchyGlyphs = 0;
const maxQuickTabSwitcherHierarchyGlyphs = 4;

/// Max width (logical px) of the title text on a quick tab switcher chip.
/// The default of 64 sits at the 1/3 position of the slider scale.
const defaultQuickTabSwitcherTitleWidth = 64.0;
const minQuickTabSwitcherTitleWidth = 32.0;
const maxQuickTabSwitcherTitleWidth = 128.0;
const quickTabSwitcherTitleWidthStep = 8.0;

/// The range of the gesture distance sliders, as shares of the setting's
/// default: a quarter of it up to three times it, in quarters.
const gestureDistanceMinFactor = 0.25;
const gestureDistanceMaxFactor = 3.0;
const gestureDistanceFactorStep = 0.25;

/// How far (logical px) a finger has to travel up the page before an
/// auto-hiding tab bar hides: two and a quarter toolbar heights, half again the
/// one and a half the bar used to hide at.
const defaultAutoHideTabBarDistance = 126.0;
const minAutoHideTabBarDistance =
    defaultAutoHideTabBarDistance * gestureDistanceMinFactor;
const maxAutoHideTabBarDistance =
    defaultAutoHideTabBarDistance * gestureDistanceMaxFactor;

/// Share of the hide distance the finger has to travel back down before a
/// hidden tab bar shows again.
const autoHideTabBarShowFraction = 2 / 3;

/// How far (logical px) the refresh indicator has to be pulled before letting
/// go reloads the page. The finger travels twice as far: the indicator follows
/// it at half speed. The default is half again Android's own 64
/// (`SwipeRefreshLayout`), which the gesture used before this was a setting.
const defaultPullToRefreshTriggerDistance = 96.0;
const minPullToRefreshTriggerDistance =
    defaultPullToRefreshTriggerDistance * gestureDistanceMinFactor;
const maxPullToRefreshTriggerDistance =
    defaultPullToRefreshTriggerDistance * gestureDistanceMaxFactor;

/// Width (logical px) of the side panel before the user resizes it. Matches
/// Material's extended navigation rail.
const defaultSideRailWidth = 256.0;

/// Narrowest the side panel can be while still being a tab panel. A
/// [GeneralSettings.sideRailWidth] below it is the panel collapsed to the icon
/// rail.
const minExpandedSideRailWidth = 200.0;

/// Controls the Android display refresh rate the app requests at startup.
///
/// Flutter does not request a high refresh rate by default, so on many devices
/// (Samsung, OnePlus, Xiaomi, …) the app is left at 60Hz even on a 90/120Hz
/// panel. [high] asks the OS for the fastest available mode, [low] for the
/// slowest (battery saving), and [system] leaves the OS-managed default in
/// place. Android-only; ignored on other platforms.
enum RefreshRateMode { system, high, low }

enum TabBarSwipeAction { switchLastOpened, navigateOrderedTabs }

/// Row kind rendered inside the quick tab switcher bar. [TabBarStackingMode]
/// decides which row(s) are shown; this enum identifies a single row.
///
/// [tabGroups] and [activeTabGroup] are the two rows of
/// [TabBarStackingMode.tabGroups]: one chip per tab tree of the selected
/// container, and the tabs of the tree the selected tab belongs to.
enum QuickTabSwitcherMode {
  lastUsedTabs,
  containerTabs,
  tabGroups,
  activeTabGroup,
}

/// Layout of the quick tab switcher bar. Merges the former
/// "show tab switcher bar" toggle and [QuickTabSwitcherMode] selection.
///
/// [accordion] renders all containers as header chips with the selected
/// container's tabs expanded inline. [twoLevel] stacks a container-tabs row
/// on top of a recently-used row. [tabGroups] is Vivaldi's two-level tab
/// stacking: a row with one chip per tab tree (a tab and the tabs opened from
/// it), and above it the tabs of the tree in use, shown only while that tree
/// has more than one tab (#628). [disabled] hides the bar entirely.
enum TabBarStackingMode {
  lastUsedTabs,
  containerTabs,
  accordion,
  twoLevel,
  tabGroups,
  disabled,
}

enum TabIntentOpenSetting { regular, private, isolated, ask }

/// Determines what happens when a bookmark is tapped in the bookmark list.
/// [ask] shows the "open in..." sheet (today's behavior, and the default);
/// the other values open the bookmark directly with no intermediate prompt.
enum BookmarkOpenSetting { regular, private, isolated, customTab, ask }

/// What happens after an action opens a new tab in the background — context
/// menu "open in new tab"/"open in container", tab cloning, and the contextual
/// toolbar clone buttons.
///
/// [prompt] keeps the "New tab opened" snackbar with its `Switch` action (the
/// behavior that predates this setting); [switchImmediately] selects the new
/// tab right away and shows no snackbar. Actions the user explicitly asked to
/// happen in the background (e.g. the bookmark list's "Open in Background")
/// always stay in the background and are unaffected.
enum BackgroundTabOpenAction { prompt, switchImmediately }

enum TabDirection { newestFirst, oldestFirst }

/// The edge the tab bar is actually rendered on, after resolution.
///
/// Closed by design — there is no `auto` here. See [TabBarPositionSetting],
/// which is what gets persisted.
enum TabBarPosition {
  top,
  bottom,
  left,
  right;

  /// Whether the tab bar is rendered as a vertical side rail (left/right)
  /// rather than a horizontal bar (top/bottom).
  bool get isVertical =>
      this == TabBarPosition.left || this == TabBarPosition.right;

  /// Whether the tab bar is rendered as a horizontal bar (top/bottom).
  bool get isHorizontal => !isVertical;

  /// Main axis along which the bar's content flows.
  Axis get axis => isVertical ? Axis.vertical : Axis.horizontal;
}

/// What the user chose for the tab bar's edge — which may be "decide for me".
///
/// Deliberately a separate type from [TabBarPosition] rather than an extra
/// value on it. [TabBarPosition] carries geometry accessors (`isVertical`,
/// `isHorizontal`, `axis`) that are answered by comparing against concrete
/// edges, so an `auto` member there would silently report itself as
/// *horizontal* everywhere the resolution was forgotten — a wrong layout
/// rather than an error. Keeping the stored and resolved types apart makes
/// that unrepresentable: nothing can ask an unresolved choice which way it
/// points.
///
/// [HomeSearchBarPlacement] folds its own `auto` into one enum because it has
/// no such accessors; the difference is the accessors, not a change of style.
enum TabBarPositionSetting {
  /// Follow the window: a bottom bar where there is no room for anything else,
  /// a side rail once the window is wide enough to spare the width.
  auto,
  top,
  bottom,
  left,
  right;

  /// The concrete edge this resolves to in [window].
  ///
  /// Only [auto] consults the window; every explicit choice is returned
  /// untouched, on any screen. A user who put the bar somewhere meant it.
  TabBarPosition resolve(WindowSizeClass window) => switch (this) {
    auto =>
      window.prefersSideRail ? TabBarPosition.left : TabBarPosition.bottom,
    top => TabBarPosition.top,
    bottom => TabBarPosition.bottom,
    left => TabBarPosition.left,
    right => TabBarPosition.right,
  };
}

enum TabBarLayout { withTitle, compact }

/// Where the quick tab switcher row sits relative to the address bar and the
/// contextual toolbar (#651). Only the horizontal bars honour it; the side
/// rail's column keeps its own order.
///
/// [auto] is the layout that predates the setting: the row tops the bottom
/// toolbar — above the address bar when that is at the bottom, above the
/// contextual toolbar when the address bar is at the top.
enum QuickTabSwitcherPlacement {
  auto,
  aboveAddressBar,
  belowAddressBar,
  belowContextualBar;

  /// Which bar draws the row, and where in that bar's stack, when the address
  /// bar is on [addressBarPosition].
  ///
  /// With the address bar at the top, the two address-bar placements move the
  /// row into the top bar. With it at the bottom everything shares one bar, so
  /// [auto] and [aboveAddressBar] are the same layout.
  ({bool inTopBar, QuickTabSwitcherOrder order}) resolve(
    TabBarPosition addressBarPosition,
  ) => switch ((addressBarPosition, this)) {
    (TabBarPosition.top, auto) => (
      inTopBar: false,
      order: QuickTabSwitcherOrder.beforeAddressBar,
    ),
    (TabBarPosition.top, aboveAddressBar) => (
      inTopBar: true,
      order: QuickTabSwitcherOrder.beforeAddressBar,
    ),
    (TabBarPosition.top, belowAddressBar) => (
      inTopBar: true,
      order: QuickTabSwitcherOrder.afterAddressBar,
    ),
    (_, auto || aboveAddressBar) => (
      inTopBar: false,
      order: QuickTabSwitcherOrder.beforeAddressBar,
    ),
    (_, belowAddressBar) => (
      inTopBar: false,
      order: QuickTabSwitcherOrder.afterAddressBar,
    ),
    (_, belowContextualBar) => (
      inTopBar: false,
      order: QuickTabSwitcherOrder.afterContextualBar,
    ),
  };
}

/// Position of the quick tab switcher row within one horizontal bar's stack
/// of address bar and contextual toolbar. A slot whose neighbour is not in
/// that bar collapses onto the nearest end: in the bottom bar of a top tab
/// bar, [beforeAddressBar] is simply the first row.
enum QuickTabSwitcherOrder {
  beforeAddressBar,
  afterAddressBar,
  afterContextualBar,
}

/// Which tab chips in the quick tab switcher and the tab bar carry a close
/// button.
///
/// [activeTabOnly] is the historic behavior: the chip the user is already on
/// can be closed in place, every other chip only through its long-press menu.
/// [all] puts a button on every chip and [never] on none — the last matters
/// once the active tab is on the bar at all (container-tabs stacking), where
/// the button sits right beside the chip the user taps to go back to it.
///
/// No mode removes a way to close a tab: the chip long-press menu and the tab
/// bar swipe action are untouched throughout. The *narrow* vertical rail has
/// no room for a close button beside an icon-only chip and behaves as [never]
/// whatever this says; a rail wide enough to be a tab panel honours it like
/// any horizontal bar.
enum TabChipCloseButtonMode {
  activeTabOnly,
  all,
  never;

  /// Whether the chip for a tab shows its close button.
  bool showsFor({required bool isActive}) => switch (this) {
    TabChipCloseButtonMode.activeTabOnly => isActive,
    TabChipCloseButtonMode.all => true,
    TabChipCloseButtonMode.never => false,
  };
}

/// Where the browser home surface offers its entry into search.
///
/// The home surface has no address field of its own, so exactly one of these
/// two has to be present: the pinned pill at the top of the home content, or
/// the tab bar's own (empty) address field — the behaviour that predates the
/// home surface. [auto] picks whichever sits on the same edge the user already
/// chose for the tab bar, so a bottom tab bar keeps the search entry within
/// thumb reach instead of moving it to the top of the screen.
enum HomeSearchBarPlacement { auto, top, tabBar }

/// Which edge of the search screen — the new-tab page and the address editor —
/// holds its input field.
///
/// [auto] puts it on the edge the tab bar is drawn on, so the field opens where
/// the user just tapped: at the bottom only for a bottom tab bar, and at the top
/// for a top bar or a vertical side rail, which has no bottom row to follow.
/// With the field at the bottom the suggestions above it run bottom-up, so the
/// best match sits next to it.
enum SearchFieldPlacement { auto, top, bottom }

/// Where an icon a list shows comes from when no page has supplied one
/// (#739).
///
/// [off] makes no request at all: lists show the icons pages stored and
/// placeholders. [duckDuckGo] asks DuckDuckGo, which learns the names of the
/// sites in the lists. [website] asks each site in the bookmarks, history and
/// recently closed tabs for its `/favicon.ico`; the site sees the IP address.
enum FaviconLookup { off, duckDuckGo, website }

enum DeleteBrowsingDataType {
  tabs,
  history,
  recentSearches,
  cookies,
  cache,
  permissions,
  downloads,
}

@CopyWith()
@JsonSerializable(includeIfNull: true, constructor: 'withDefaults')
class GeneralSettings with FastEquatable {
  final ThemeMode themeMode;

  /// The app UI language, as a BCP-47 tag (e.g. `"en"`, `"de"`), or
  /// [appLocaleSystem] to follow the system locale. Null means the user has
  /// not picked one and gets [defaultAppLocale]. Distinct from
  /// `EngineSettings.locales`, which is the Accept-Language list exposed to
  /// websites, not the app's own UI language.
  final String? appLocale;
  final double uiScaleFactor;
  final bool disableAnimations;

  /// Android display refresh rate requested at startup. See [RefreshRateMode].
  final RefreshRateMode refreshRateMode;
  final bool showModalBarrier;
  final bool enableReadability;
  final bool enforceReadability;

  /// The browsing data deleted automatically, or null when automatic deletion
  /// is off. It is deleted on an explicit Quit and, while
  /// [autoDeleteBrowsingDataOnStart] is on, again on every start.
  ///
  /// Persisted under its original name: the setting used to be called
  /// "Incognito Mode" and only ran on the next start.
  @JsonKey(name: 'deleteBrowsingDataOnQuit')
  final Set<DeleteBrowsingDataType>? autoDeleteBrowsingData;

  /// Whether [autoDeleteBrowsingData] is also deleted on every start, which
  /// covers a session that ended without a Quit (swiped from Recents, a crash,
  /// Android ending the process in the background). Off, only an explicit Quit
  /// deletes it, and such a session keeps its data until the next Quit.
  ///
  /// A Quit that did not finish its deletion is completed on the next start
  /// either way.
  final bool autoDeleteBrowsingDataOnStart;

  /// Whether an explicit Quit asks first. A long press on a Quit button never
  /// asks. Restart prompts in the settings screens always ask, since they are
  /// not a Quit the user started.
  final bool confirmBeforeQuit;
  final bool screenshotProtectionEnabled;

  /// Whether private tabs may be captured by the system (screenshots, screen
  /// recording, the recents preview). Private tabs mark the window secure by
  /// default; enabling this lifts that restriction. [screenshotProtectionEnabled]
  /// still wins when both are on, because it blocks capture app-wide.
  /// Defaults to false.
  final bool allowPrivateTabScreenshots;
  @BangKeyConverter()
  final BangKey? defaultSearchProvider;

  /// Bangs the user keeps in the search-provider strip regardless of how often
  /// they are used. Frequency-ranked chips churn as habits change; a pin does
  /// not. Ordered, because the order is the user's own.
  @BangKeyListConverter()
  final List<BangKey> pinnedBangs;

  final SearchSuggestionProviders defaultSearchSuggestionsProvider;
  final bool createChildTabsOption;
  final bool enableLocalAiFeatures;
  final bool showContainerUi;
  final bool showIsolatedTabUi;

  /// Whether the search / new-tab page shows a leading close button so it can
  /// be dismissed without a system back button or back gesture (e.g. on e-ink
  /// devices). Defaults to false. Only shown when the route can be popped.
  final bool showSearchCloseButton;

  /// What to land on when there is no tab to show — at cold start, and when
  /// the last tab in scope is closed if [homeTargetOnLastTabClosed] is set.
  final HomeTarget homeTarget;

  /// Address opened when [homeTarget] is [HomeTarget.customUrl]. An unset or
  /// unparseable value falls back to the home surface.
  final String? homeTargetUrl;

  /// Also apply [homeTarget] when the last tab in the current container is
  /// closed, instead of falling through to a tab from somewhere else.
  final bool homeTargetOnLastTabClosed;

  /// Where the home surface's search entry is rendered. See
  /// [HomeSearchBarPlacement] and [effectiveHomeSearchBarPlacement].
  @JsonKey(unknownEnumValue: HomeSearchBarPlacement.auto)
  final HomeSearchBarPlacement homeSearchBarPlacement;

  /// Where the search screen's input field sits. See [SearchFieldPlacement]
  /// and [effectiveSearchFieldPlacement].
  @JsonKey(unknownEnumValue: SearchFieldPlacement.auto)
  final SearchFieldPlacement searchFieldPlacement;

  /// The buttons at the end of the search bars, in the user's order, with the
  /// ones switched off kept in place. Always holds every [SearchBarButton].
  @JsonKey(fromJson: parseSearchBarButtons)
  final List<SearchBarButtonEntry> searchBarButtons;

  /// The wallpaper shown behind the home surface, as a file name within the
  /// profile's wallpaper directory — never a path. Null means no wallpaper, and
  /// the home surface keeps its aura backdrop.
  ///
  /// A name rather than a path because profile directories move between
  /// installs and restores, and a fresh name per import is also what evicts the
  /// previous image from Flutter's image cache when a wallpaper is replaced.
  /// See `WallpaperStore`.
  final String? homeWallpaperFile;

  /// Gaussian sigma, in logical pixels, applied to [homeWallpaperFile].
  final double homeWallpaperBlur;

  /// How far [homeWallpaperFile] is pulled toward the theme's surface colour,
  /// 0 (untouched) to [maxHomeWallpaperDim].
  ///
  /// The scrim follows the theme rather than always darkening: the home
  /// surface draws its header, container name and section headers in theme
  /// colours directly on top of the image, so in a light theme the image has to
  /// be washed *lighter* for those to stay readable.
  final double homeWallpaperDim;
  @JsonKey(name: 'defaultCreateTabType')
  final TabType storedDefaultCreateTabType;
  final TabDirection tabListDirection;
  final TabDirection tabBarDirection;

  /// Where a tab opened from another tab is inserted. See
  /// [ChildTabPlacement]; the opener is recorded as the parent either way.
  final ChildTabPlacement childTabPlacement;

  /// Automatic tab sleep (5.9 of the tab lock and freeze plan): tabs off
  /// screen for [autoSleepIdleMinutes], or the oldest past
  /// [residentTabLimit], are unloaded while WebLibre is open. Off on every
  /// preset (D12).
  final bool autoSleepTabs;

  /// How long a tab is off screen before automatic sleep unloads it.
  final int autoSleepIdleMinutes;

  /// With automatic sleep on, how many tabs may keep their page loaded before
  /// the ones off screen longest are unloaded; null for no limit.
  final int? residentTabLimit;
  final TabIntentOpenSetting tabIntentOpenSetting;

  /// Determines what happens when a bookmark is tapped. See
  /// [BookmarkOpenSetting] and [effectiveBookmarkOpenSetting].
  final BookmarkOpenSetting bookmarkOpenSetting;

  /// What happens after a tab is opened in the background. See
  /// [BackgroundTabOpenAction].
  final BackgroundTabOpenAction backgroundTabOpenAction;
  final bool autoHideTabBar;

  /// See [defaultAutoHideTabBarDistance]. Clamp to
  /// [minAutoHideTabBarDistance]..[maxAutoHideTabBarDistance] where applied: a
  /// synced or imported value may come from a build with another range.
  final double autoHideTabBarDistance;

  /// Width the side panel was last resized to.
  ///
  /// A value below the panel's minimum means it was collapsed to the icon
  /// rail. Clamped against the window where it is applied rather than here, so
  /// a narrower window never overwrites the width a wider one was given.
  final double sideRailWidth;

  /// Whether the side panel hides until the mouse cursor reaches its edge.
  ///
  /// Only takes effect once a mouse or trackpad has been used: without a
  /// cursor there is nothing to reveal it with, and touch already has the
  /// swipe to dismiss the bar.
  final bool sideRailAutoHide;

  final TabBarSwipeAction tabBarSwipeAction;

  /// Whether sequential tab navigation (the tab bar swipe and the
  /// next/previous tab gestures) walks past the current container into the
  /// neighbouring one, instead of stopping at the container's own edge.
  final bool sequentialTabNavigationCrossContainers;

  /// Whether sequential tab navigation wraps around: stepping past the last
  /// visible tab continues at the first one and vice versa, instead of the
  /// step doing nothing.
  final bool sequentialTabNavigationLoop;
  final Duration historyAutoCleanInterval;
  final bool tabViewBottomSheet;
  final bool tabBarShowContextualBar;

  /// Where the user asked for the tab bar. Resolve with
  /// [effectiveTabBarPosition] before using it for layout.
  ///
  /// `unknownEnumValue` matters for settings sync: a document written by a newer
  /// build can name a position this one has never heard of, and the generated
  /// decoder throws on an unrecognised enum string rather than degrading.
  @JsonKey(unknownEnumValue: TabBarPositionSetting.auto)
  final TabBarPositionSetting tabBarPosition;
  final TabBarLayout tabBarLayout;

  /// See [tabBarPosition] for why an unknown value must not throw: the enum
  /// grows (tabGroups, #628).
  @JsonKey(unknownEnumValue: TabBarStackingMode.accordion)
  final TabBarStackingMode tabBarStackingMode;

  /// See [QuickTabSwitcherPlacement].
  @JsonKey(unknownEnumValue: QuickTabSwitcherPlacement.auto)
  final QuickTabSwitcherPlacement quickTabSwitcherPlacement;

  /// Puts the tab tray's action row (search, filter, view mode, sort, menu)
  /// and the new-tab button at the bottom of the tray, within thumb reach,
  /// leaving the container filter at the top (#651).
  final bool tabTrayActionsAtBottom;

  /// Whether the tab tray offers its tab type filter bar. While off, the filter
  /// counts as "All Tabs" (`effectiveTabViewFilterOptionsProvider`), so a
  /// stored selection cannot hide tabs without a control to undo it.
  final bool tabTrayShowTypeFilter;
  final bool pullToRefreshEnabled;

  /// See [defaultPullToRefreshTriggerDistance]. Clamp to
  /// [minPullToRefreshTriggerDistance]..[maxPullToRefreshTriggerDistance]
  /// where applied, for the same reason as [autoHideTabBarDistance].
  final double pullToRefreshTriggerDistance;
  final bool useExternalDownloadManager;

  /// How images picked for upload are reviewed before a site receives them.
  /// Replicated to native code, which stores it per profile. Defaults to
  /// [UploadMetadataReviewMode.ask]; see [tabBarPosition] for why an unknown
  /// value must not throw.
  @JsonKey(unknownEnumValue: UploadMetadataReviewMode.ask)
  final UploadMetadataReviewMode uploadMetadataReview;

  /// Where icons for lists come from when no page has supplied one. Read when
  /// a lookup would start, so a change applies to the next one. Defaults to
  /// [FaviconLookup.off], also for existing installs; an unknown value from a
  /// newer version reads as off, the choice that sends nothing.
  @JsonKey(unknownEnumValue: FaviconLookup.off)
  final FaviconLookup faviconLookup;

  /// Where downloads are saved: a Storage Access Framework tree URI
  /// (`content://…`) the app holds a persisted write grant for, or null for the
  /// system's public Downloads folder.
  ///
  /// Stored as the URI the picker returned rather than a path, because that is
  /// what a SAF grant is addressed by and what Mozilla's download writer
  /// expects. Replicated to native, which resolves it without Flutter — see
  /// `DownloadLocationPreference`.
  final String? downloadDirectoryUri;
  final bool doubleBackCloseTab;
  final Duration unassignedTabsAutoCleanInterval;
  final int maxSearchHistoryEntries;
  final bool allowClipboardAccess;
  final bool tabListShowFavicons;
  final bool quickTabSwitcherShowTitles;
  final int quickTabSwitcherHierarchyGlyphs;
  final bool quickTabSwitcherShowHistorySuggestions;

  /// Orders the accordion's container headers by when a tab of each was last
  /// selected or opened, after the pinned containers (#675). Off keeps the
  /// manual order. Only the accordion follows it; see
  /// `accordionContainersProvider`.
  final bool quickTabSwitcherContainersByRecentUse;

  /// Max width (logical px) for chip titles in the quick tab switcher.
  final double quickTabSwitcherTitleWidth;

  /// Which tab chips show a close button in the quick tab switcher and the
  /// tab bar.
  final TabChipCloseButtonMode quickTabSwitcherCloseButtonMode;
  final String syncServerOverride;
  final String syncTokenServerOverride;
  final bool urlCleanerEnabled;
  final bool urlCleanerAutoApply;
  final bool urlCleanerAllowReferralMarketing;
  final String urlCleanerCatalogUrl;
  final String urlCleanerHashUrl;
  final bool urlCleanerAutoUpdate;
  final int? urlCleanerLastCheckEpochMs;
  final bool urlCleanerLastUpdateWasAuto;
  final TabType smallWebTabType;
  final bool tabBarLongPressUrlCopy;
  final bool unshortenerEnabled;
  final String unshortenerToken;
  final bool allowNonManifestPwaInstall;
  final bool blockExternalAppsEnabled;
  final Map<String, IntentSourcePolicy> externalAppIntentPolicies;

  /// Whether external Custom Tab intents (and URLs shared into WebLibre) open
  /// in a lightweight custom-tab activity. When false, they open as normal
  /// tabs in the main browser instead. Read natively by `IntentReceiverActivity`
  /// via the intent gatekeeper prefs bridge. Defaults to true.
  final bool customTabsEnabled;

  /// Global app-links behaviour: always open in native apps, ask each time, or
  /// never leave the browser. Defaults to [AppLinksMode.ask]. Per-site rules in
  /// [appLinkRules] and container/proxy protection can override this per-target.
  final AppLinksMode appLinksMode;

  /// Remembered per-scope app-link rules, keyed by canonical scope
  /// (`host:youtube.com` | `pkg:...`). One rule per scope, last write wins.
  /// Malformed entries are dropped on read (see [parseAppLinkRules]).
  @JsonKey(fromJson: parseAppLinkRules)
  final Map<String, PersistedAppLinkRule> appLinkRules;

  /// Per-container app-link overrides for containers with "isolated app link
  /// settings" enabled, keyed by the container's Gecko contextId. Each entry
  /// fully *replaces* the global mode + [appLinkRules] for navigations in that
  /// container (replace semantics). Containers without isolation have no entry
  /// and fall back to the global policy. Malformed entries dropped on read.
  @JsonKey(fromJson: parseAppLinkContextOverrides)
  final Map<String, ContextAppLinkPolicy> appLinkContextOverrides;

  /// Whether an install-app (marketplace) intent is offered when an app link
  /// resolves to no installed app and has no validated http(s) fallback.
  /// Defaults to false — the wrong default for a de-Googled browser.
  final bool appLinkMarketplaceFallback;

  /// Whether app-link "never" rules allow a same-caller Custom Tab / ActionView
  /// login callback to return to the app that opened the browser. Defaults to
  /// true to keep OAuth-style sign-in flows working while normal app links still
  /// obey [appLinksMode].
  final bool appLinkAuthExceptionsEnabled;

  /// Whether an http(s) app-link prompt holds its navigation instead of letting
  /// the page load behind the banner (§2.2). Defaults to false, which keeps the
  /// non-blocking behaviour: the page loads while the banner is up, so the site
  /// sees one request even when the user picks the app. With this on, the tab
  /// stays on its previous page until the prompt is answered, and declining
  /// loads the page then. Only meaningful under [AppLinksMode.ask]; prompts for
  /// unsupported schemes always hold their navigation regardless.
  final bool appLinkBlockWhilePrompting;

  /// Whether the local search index (`history` table populated via tab→
  /// history triggers) is active. When false, the SQL trigger guard returns
  /// without writing; existing rows stay until the user clears them.
  final bool enableLocalSearchIndex;

  /// Whether private tabs feed the local search index. Defaults to false.
  final bool indexPrivateTabs;

  /// Whether pressing the keyboard submit/enter button should automatically
  /// accept and complete an inline search suggestion. Defaults to false.
  final bool acceptSuggestionOnSubmit;

  /// Whether the bundled Tranco-derived popular-domain list may supply the
  /// omnibar's inline ghost-text completion when the engine's own autocomplete
  /// (history/top domains) has no match. Defaults to true.
  final bool popularSitesAutocompleteEnabled;

  /// Whether saved browsing history may suggest while typing: the history
  /// result sections (engine and local content index) and the history-derived
  /// inline completion. Turning it off hides those suggestions without
  /// deleting either store. Private searches only follow it when
  /// [privateSearchSuggestionsEnabled] is on. Defaults to true.
  final bool historySuggestionsEnabled;

  /// Whether a search typed into a private tab may use the same suggestion
  /// sources as a regular one: the remote suggestion provider, and saved
  /// history as far as [historySuggestionsEnabled] allows. Off by default, so
  /// private input stays on the device and regular history stays out of it.
  final bool privateSearchSuggestionsEnabled;

  /// Whether dark mode should use pure-black ("OLED"/high-contrast) surfaces.
  /// Only takes effect when the effective brightness is dark. Defaults to false.
  final bool pureBlack;

  /// Browser-wide default desktop mode. When true, newly opened tabs request
  /// the desktop version of sites by default. The per-tab desktop-mode toggle
  /// still overrides this for an individual tab. Defaults to false.
  final bool globalDesktopMode;

  /// Hosts that should always load in desktop mode. A tab navigating to a
  /// matching host (or any of its subdomains) is switched to desktop mode,
  /// overriding [globalDesktopMode] for that visit. See `hostMatchesRule`.
  final List<String> desktopModeSites;

  /// Developer setting: when true, the GeckoView is unmounted whenever a
  /// full-cover route (settings, tab tray, search, …) is on top, freeing the
  /// engine's resources while it is occluded. On Android 12 and lower (API
  /// <= 31) this behavior is always applied to work around a native
  /// visibility bug; on Android 13+ the engine normally stays mounted to
  /// avoid reload/flicker, and this flag opts into the off-route unmounting
  /// there too. Defaults to false.
  ///
  /// It is not the answer to a stale engine surface left on top of an overlay:
  /// unmounting only hid that by destroying the platform view, and never
  /// covered the home surface, which does not unmount at all. `GeckoView`
  /// handles that wherever it happens now — see `GeckoView.isPainted` — so what
  /// is left here is the memory trade this describes.
  final bool unmountGeckoViewOffRoute;

  /// Answers given with "Don't ask again", keyed by the prompt they answer and
  /// stored as the answer's enum name. A prompt without an entry asks. Read
  /// them through [rememberedAnswer]; malformed entries are dropped on read
  /// (see [parseRememberedPrompts]).
  @JsonKey(fromJson: parseRememberedPrompts)
  final Map<RememberedPrompt, String> rememberedPrompts;

  /// The visibility switches the user (or the onboarding commit) has set,
  /// keyed by switch. A switch without an entry takes its existing-install
  /// value ([VisibilitySwitch.inherits]): read them through
  /// [isVisibilitySwitchEnabled], never directly.
  ///
  /// Only hides optional creation and configuration entry points.
  /// Writing an entry never changes behavior, stored data or any other setting
  /// (P1); unknown keys from another version are dropped on read.
  @JsonKey(fromJson: parseVisibilitySwitches)
  final Map<VisibilitySwitch, bool> visibilitySwitches;

  GeneralSettings({
    required this.themeMode,
    required this.appLocale,
    required this.uiScaleFactor,
    required this.disableAnimations,
    required this.refreshRateMode,
    required this.showModalBarrier,
    required this.enableReadability,
    required this.enforceReadability,
    required this.autoDeleteBrowsingData,
    required this.autoDeleteBrowsingDataOnStart,
    required this.confirmBeforeQuit,
    required this.screenshotProtectionEnabled,
    required this.allowPrivateTabScreenshots,
    required this.defaultSearchProvider,
    required this.pinnedBangs,
    required this.defaultSearchSuggestionsProvider,
    required this.createChildTabsOption,
    required this.enableLocalAiFeatures,
    required this.showContainerUi,
    required this.showIsolatedTabUi,
    required this.showSearchCloseButton,
    required this.homeTarget,
    required this.homeTargetUrl,
    required this.homeTargetOnLastTabClosed,
    required this.homeSearchBarPlacement,
    required this.searchFieldPlacement,
    required this.searchBarButtons,
    required this.homeWallpaperFile,
    required this.homeWallpaperBlur,
    required this.homeWallpaperDim,
    required this.storedDefaultCreateTabType,
    required this.tabListDirection,
    required this.tabBarDirection,
    required this.childTabPlacement,
    required this.autoSleepTabs,
    required this.autoSleepIdleMinutes,
    required this.residentTabLimit,
    required this.tabIntentOpenSetting,
    required this.bookmarkOpenSetting,
    required this.backgroundTabOpenAction,
    required this.autoHideTabBar,
    required this.autoHideTabBarDistance,
    required this.sideRailWidth,
    required this.sideRailAutoHide,
    required this.tabBarSwipeAction,
    required this.sequentialTabNavigationCrossContainers,
    required this.sequentialTabNavigationLoop,
    required this.historyAutoCleanInterval,
    required this.tabViewBottomSheet,
    required this.tabBarShowContextualBar,
    required this.tabBarPosition,
    required this.tabBarLayout,
    required this.tabBarStackingMode,
    required this.quickTabSwitcherPlacement,
    required this.tabTrayActionsAtBottom,
    required this.tabTrayShowTypeFilter,
    required this.pullToRefreshEnabled,
    required this.pullToRefreshTriggerDistance,
    required this.useExternalDownloadManager,
    required this.uploadMetadataReview,
    required this.faviconLookup,
    required this.downloadDirectoryUri,
    required this.doubleBackCloseTab,
    required this.unassignedTabsAutoCleanInterval,
    required this.maxSearchHistoryEntries,
    required this.allowClipboardAccess,
    required this.tabListShowFavicons,
    required this.quickTabSwitcherShowTitles,
    required this.quickTabSwitcherHierarchyGlyphs,
    required this.quickTabSwitcherShowHistorySuggestions,
    required this.quickTabSwitcherContainersByRecentUse,
    required this.quickTabSwitcherTitleWidth,
    required this.quickTabSwitcherCloseButtonMode,
    required this.syncServerOverride,
    required this.syncTokenServerOverride,
    required this.urlCleanerEnabled,
    required this.urlCleanerAutoApply,
    required this.urlCleanerAllowReferralMarketing,
    required this.urlCleanerCatalogUrl,
    required this.urlCleanerHashUrl,
    required this.urlCleanerAutoUpdate,
    required this.urlCleanerLastCheckEpochMs,
    required this.urlCleanerLastUpdateWasAuto,
    required this.smallWebTabType,
    required this.tabBarLongPressUrlCopy,
    required this.unshortenerEnabled,
    required this.unshortenerToken,
    required this.allowNonManifestPwaInstall,
    required this.blockExternalAppsEnabled,
    required this.externalAppIntentPolicies,
    required this.customTabsEnabled,
    required this.appLinksMode,
    required this.appLinkRules,
    required this.appLinkContextOverrides,
    required this.appLinkMarketplaceFallback,
    required this.appLinkAuthExceptionsEnabled,
    required this.appLinkBlockWhilePrompting,
    required this.enableLocalSearchIndex,
    required this.indexPrivateTabs,
    required this.acceptSuggestionOnSubmit,
    required this.popularSitesAutocompleteEnabled,
    required this.historySuggestionsEnabled,
    required this.privateSearchSuggestionsEnabled,
    required this.pureBlack,
    required this.globalDesktopMode,
    required this.desktopModeSites,
    required this.unmountGeckoViewOffRoute,
    required this.rememberedPrompts,
    required this.visibilitySwitches,
  });

  GeneralSettings.withDefaults({
    ThemeMode? themeMode,
    this.appLocale,
    double? uiScaleFactor,
    bool? disableAnimations,
    RefreshRateMode? refreshRateMode,
    bool? showModalBarrier,
    bool? enableReadability,
    bool? enforceReadability,
    this.autoDeleteBrowsingData,
    bool? autoDeleteBrowsingDataOnStart,
    bool? confirmBeforeQuit,
    bool? screenshotProtectionEnabled,
    bool? allowPrivateTabScreenshots,
    BangKey? defaultSearchProvider,
    List<BangKey>? pinnedBangs,
    SearchSuggestionProviders? defaultSearchSuggestionsProvider,
    bool? createChildTabsOption,
    bool? enableLocalAiFeatures,
    bool? showContainerUi,
    bool? showIsolatedTabUi,
    bool? showSearchCloseButton,
    HomeTarget? homeTarget,
    this.homeTargetUrl,
    bool? homeTargetOnLastTabClosed,
    HomeSearchBarPlacement? homeSearchBarPlacement,
    SearchFieldPlacement? searchFieldPlacement,
    List<SearchBarButtonEntry>? searchBarButtons,
    this.homeWallpaperFile,
    double? homeWallpaperBlur,
    double? homeWallpaperDim,
    TabType? storedDefaultCreateTabType,
    TabDirection? tabListDirection,
    TabDirection? tabBarDirection,
    ChildTabPlacement? childTabPlacement,
    bool? autoSleepTabs,
    int? autoSleepIdleMinutes,
    this.residentTabLimit,
    TabIntentOpenSetting? tabIntentOpenSetting,
    BookmarkOpenSetting? bookmarkOpenSetting,
    BackgroundTabOpenAction? backgroundTabOpenAction,
    bool? autoHideTabBar,
    double? autoHideTabBarDistance,
    double? sideRailWidth,
    bool? sideRailAutoHide,
    TabBarSwipeAction? tabBarSwipeAction,
    bool? sequentialTabNavigationCrossContainers,
    bool? sequentialTabNavigationLoop,
    Duration? historyAutoCleanInterval,
    bool? tabViewBottomSheet,
    bool? tabBarShowContextualBar,
    TabBarPositionSetting? tabBarPosition,
    TabBarLayout? tabBarLayout,
    TabBarStackingMode? tabBarStackingMode,
    QuickTabSwitcherPlacement? quickTabSwitcherPlacement,
    bool? tabTrayActionsAtBottom,
    bool? tabTrayShowTypeFilter,
    bool? pullToRefreshEnabled,
    double? pullToRefreshTriggerDistance,
    bool? useExternalDownloadManager,
    UploadMetadataReviewMode? uploadMetadataReview,
    FaviconLookup? faviconLookup,
    this.downloadDirectoryUri,
    bool? doubleBackCloseTab,
    Duration? unassignedTabsAutoCleanInterval,
    int? maxSearchHistoryEntries,
    bool? allowClipboardAccess,
    bool? tabListShowFavicons,
    bool? quickTabSwitcherShowTitles,
    int? quickTabSwitcherHierarchyGlyphs,
    bool? quickTabSwitcherShowHistorySuggestions,
    bool? quickTabSwitcherContainersByRecentUse,
    double? quickTabSwitcherTitleWidth,
    TabChipCloseButtonMode? quickTabSwitcherCloseButtonMode,
    String? syncServerOverride,
    String? syncTokenServerOverride,
    bool? urlCleanerEnabled,
    bool? urlCleanerAutoApply,
    bool? urlCleanerAllowReferralMarketing,
    String? urlCleanerCatalogUrl,
    String? urlCleanerHashUrl,
    bool? urlCleanerAutoUpdate,
    this.urlCleanerLastCheckEpochMs,
    bool? urlCleanerLastUpdateWasAuto,
    TabType? smallWebTabType,
    bool? tabBarLongPressUrlCopy,
    bool? unshortenerEnabled,
    String? unshortenerToken,
    bool? allowNonManifestPwaInstall,
    bool? blockExternalAppsEnabled,
    Map<String, IntentSourcePolicy>? externalAppIntentPolicies,
    bool? customTabsEnabled,
    AppLinksMode? appLinksMode,
    Map<String, PersistedAppLinkRule>? appLinkRules,
    Map<String, ContextAppLinkPolicy>? appLinkContextOverrides,
    bool? appLinkMarketplaceFallback,
    bool? appLinkAuthExceptionsEnabled,
    bool? appLinkBlockWhilePrompting,
    bool? enableLocalSearchIndex,
    bool? indexPrivateTabs,
    bool? acceptSuggestionOnSubmit,
    bool? popularSitesAutocompleteEnabled,
    bool? historySuggestionsEnabled,
    bool? privateSearchSuggestionsEnabled,
    bool? pureBlack,
    bool? globalDesktopMode,
    List<String>? desktopModeSites,
    bool? unmountGeckoViewOffRoute,
    Map<RememberedPrompt, String>? rememberedPrompts,
    Map<VisibilitySwitch, bool>? visibilitySwitches,
  }) : themeMode = themeMode ?? ThemeMode.dark,
       uiScaleFactor = uiScaleFactor ?? defaultUiScaleFactor,
       disableAnimations = disableAnimations ?? false,
       refreshRateMode = refreshRateMode ?? RefreshRateMode.high,
       showModalBarrier = showModalBarrier ?? true,
       enableReadability = enableReadability ?? true,
       enforceReadability = enforceReadability ?? false,
       autoDeleteBrowsingDataOnStart = autoDeleteBrowsingDataOnStart ?? true,
       confirmBeforeQuit = confirmBeforeQuit ?? true,
       screenshotProtectionEnabled = screenshotProtectionEnabled ?? false,
       allowPrivateTabScreenshots = allowPrivateTabScreenshots ?? false,
       defaultSearchProvider = defaultSearchProvider ?? _fallbackSearchProvider,
       pinnedBangs = pinnedBangs ?? const [],
       defaultSearchSuggestionsProvider =
           defaultSearchSuggestionsProvider ?? _fallbackAutocompleteProvider,
       createChildTabsOption = createChildTabsOption ?? false,
       enableLocalAiFeatures = enableLocalAiFeatures ?? false,
       showContainerUi = showContainerUi ?? true,
       showIsolatedTabUi = showIsolatedTabUi ?? true,
       showSearchCloseButton = showSearchCloseButton ?? false,
       // Defaults to `home`, which is exactly what the browser did before this
       // setting existed. Anything else would change startup for every user.
       homeTarget = homeTarget ?? HomeTarget.home,
       homeTargetOnLastTabClosed = homeTargetOnLastTabClosed ?? false,
       // Deliberately not a fixed edge: the placement that matches the user's
       // tab bar position is the one they can reach.
       homeSearchBarPlacement =
           homeSearchBarPlacement ?? HomeSearchBarPlacement.auto,
       searchFieldPlacement = searchFieldPlacement ?? SearchFieldPlacement.auto,
       searchBarButtons = searchBarButtons ?? defaultSearchBarButtons,
       // Clamped on the way in: these reach the widget tree as an ImageFilter
       // sigma and a colour alpha, and a value read back from a hand-edited
       // database must not be able to hand either one something invalid.
       homeWallpaperBlur = (homeWallpaperBlur ?? 0).clamp(
         0,
         maxHomeWallpaperBlur,
       ),
       homeWallpaperDim = (homeWallpaperDim ?? defaultHomeWallpaperDim).clamp(
         0,
         maxHomeWallpaperDim,
       ),
       storedDefaultCreateTabType =
           storedDefaultCreateTabType ?? TabType.regular,
       tabListDirection = tabListDirection ?? TabDirection.newestFirst,
       tabBarDirection = tabBarDirection ?? TabDirection.newestFirst,
       childTabPlacement = childTabPlacement ?? ChildTabPlacement.afterParent,
       autoSleepTabs = autoSleepTabs ?? false,
       autoSleepIdleMinutes = autoSleepIdleMinutes ?? 30,
       tabIntentOpenSetting = tabIntentOpenSetting ?? TabIntentOpenSetting.ask,
       bookmarkOpenSetting = bookmarkOpenSetting ?? BookmarkOpenSetting.ask,
       backgroundTabOpenAction =
           backgroundTabOpenAction ?? BackgroundTabOpenAction.prompt,
       autoHideTabBar = autoHideTabBar ?? true,
       autoHideTabBarDistance =
           autoHideTabBarDistance ?? defaultAutoHideTabBarDistance,
       sideRailWidth = sideRailWidth ?? defaultSideRailWidth,
       sideRailAutoHide = sideRailAutoHide ?? false,
       tabBarSwipeAction =
           tabBarSwipeAction ?? TabBarSwipeAction.switchLastOpened,
       // Defaults to the behavior sequential navigation shipped with: stepping
       // off a container's edge continues in the next one.
       sequentialTabNavigationCrossContainers =
           sequentialTabNavigationCrossContainers ?? true,
       sequentialTabNavigationLoop = sequentialTabNavigationLoop ?? false,
       historyAutoCleanInterval =
           historyAutoCleanInterval ?? const Duration(days: 90),
       tabViewBottomSheet = tabViewBottomSheet ?? false,
       tabBarShowContextualBar = tabBarShowContextualBar ?? true,
       tabBarPosition = tabBarPosition ?? TabBarPositionSetting.auto,
       tabBarLayout = tabBarLayout ?? TabBarLayout.compact,
       tabBarStackingMode = tabBarStackingMode ?? TabBarStackingMode.accordion,
       quickTabSwitcherPlacement =
           quickTabSwitcherPlacement ?? QuickTabSwitcherPlacement.auto,
       tabTrayActionsAtBottom = tabTrayActionsAtBottom ?? false,
       tabTrayShowTypeFilter = tabTrayShowTypeFilter ?? true,
       pullToRefreshEnabled = pullToRefreshEnabled ?? true,
       pullToRefreshTriggerDistance =
           pullToRefreshTriggerDistance ?? defaultPullToRefreshTriggerDistance,
       useExternalDownloadManager = useExternalDownloadManager ?? false,
       uploadMetadataReview =
           uploadMetadataReview ?? UploadMetadataReviewMode.ask,
       faviconLookup = faviconLookup ?? FaviconLookup.off,
       doubleBackCloseTab = doubleBackCloseTab ?? true,
       unassignedTabsAutoCleanInterval =
           unassignedTabsAutoCleanInterval ?? Duration.zero,
       maxSearchHistoryEntries = maxSearchHistoryEntries ?? 5,
       allowClipboardAccess = allowClipboardAccess ?? true,
       tabListShowFavicons = tabListShowFavicons ?? false,
       quickTabSwitcherShowTitles = quickTabSwitcherShowTitles ?? true,
       quickTabSwitcherHierarchyGlyphs =
           quickTabSwitcherHierarchyGlyphs ??
           defaultQuickTabSwitcherHierarchyGlyphs,
       quickTabSwitcherShowHistorySuggestions =
           quickTabSwitcherShowHistorySuggestions ?? true,
       quickTabSwitcherContainersByRecentUse =
           quickTabSwitcherContainersByRecentUse ?? false,
       quickTabSwitcherTitleWidth =
           quickTabSwitcherTitleWidth ?? defaultQuickTabSwitcherTitleWidth,
       quickTabSwitcherCloseButtonMode =
           quickTabSwitcherCloseButtonMode ??
           TabChipCloseButtonMode.activeTabOnly,
       syncServerOverride = syncServerOverride ?? '',
       syncTokenServerOverride = syncTokenServerOverride ?? '',
       urlCleanerEnabled = urlCleanerEnabled ?? true,
       urlCleanerAutoApply = urlCleanerAutoApply ?? true,
       urlCleanerAllowReferralMarketing =
           urlCleanerAllowReferralMarketing ?? false,
       urlCleanerCatalogUrl =
           urlCleanerCatalogUrl ??
           'https://rules2.clearurls.xyz/data.minify.json',
       urlCleanerHashUrl =
           urlCleanerHashUrl ??
           'https://rules2.clearurls.xyz/rules.minify.hash',
       urlCleanerAutoUpdate = urlCleanerAutoUpdate ?? false,
       urlCleanerLastUpdateWasAuto = urlCleanerLastUpdateWasAuto ?? false,
       smallWebTabType = smallWebTabType ?? TabType.private,
       tabBarLongPressUrlCopy = tabBarLongPressUrlCopy ?? true,
       unshortenerEnabled = unshortenerEnabled ?? false,
       unshortenerToken = unshortenerToken ?? '',
       allowNonManifestPwaInstall = allowNonManifestPwaInstall ?? true,
       blockExternalAppsEnabled = blockExternalAppsEnabled ?? false,
       externalAppIntentPolicies = externalAppIntentPolicies ?? const {},
       customTabsEnabled = customTabsEnabled ?? true,
       appLinksMode = appLinksMode ?? AppLinksMode.ask,
       appLinkRules = appLinkRules ?? const {},
       appLinkContextOverrides = appLinkContextOverrides ?? const {},
       appLinkMarketplaceFallback = appLinkMarketplaceFallback ?? false,
       appLinkAuthExceptionsEnabled = appLinkAuthExceptionsEnabled ?? true,
       appLinkBlockWhilePrompting = appLinkBlockWhilePrompting ?? false,
       enableLocalSearchIndex = enableLocalSearchIndex ?? true,
       indexPrivateTabs = indexPrivateTabs ?? false,
       acceptSuggestionOnSubmit = acceptSuggestionOnSubmit ?? true,
       popularSitesAutocompleteEnabled =
           popularSitesAutocompleteEnabled ?? true,
       historySuggestionsEnabled = historySuggestionsEnabled ?? true,
       privateSearchSuggestionsEnabled =
           privateSearchSuggestionsEnabled ?? false,
       pureBlack = pureBlack ?? false,
       globalDesktopMode = globalDesktopMode ?? false,
       desktopModeSites = desktopModeSites ?? const [],
       unmountGeckoViewOffRoute = unmountGeckoViewOffRoute ?? false,
       rememberedPrompts = rememberedPrompts ?? const {},
       visibilitySwitches = visibilitySwitches ?? const {};

  factory GeneralSettings.fromJson(Map<String, dynamic> json) {
    // Migrate legacy `newTabPosition` setting to direction settings.
    // Old `first` (new tabs at top) → newestFirst; `end` → oldestFirst.
    // TODO: Drop this fallback (and the `newTabPosition` row in the user
    // settings DB) once enough releases have shipped that rolling back to a
    // version without `tabListDirection`/`tabBarDirection` is no longer a
    // concern.
    final legacyNewTabPosition = json['newTabPosition'];
    if (legacyNewTabPosition != null) {
      final mapped = legacyNewTabPosition == 'end'
          ? 'oldestFirst'
          : 'newestFirst';
      json.putIfAbsent('tabListDirection', () => mapped);
      json.putIfAbsent('tabBarDirection', () => mapped);
    }

    // Migrate the legacy `tabBarShowQuickTabSwitcherBar` toggle and
    // `quickTabSwitcherMode` selection to the merged `tabBarStackingMode`.
    // The legacy mode names are a subset of the new enum's, so values map
    // verbatim.
    // TODO: Drop this fallback (and the legacy rows in the user settings DB)
    // once enough releases have shipped that rolling back to a version
    // without `tabBarStackingMode` is no longer a concern.
    final legacyShowSwitcherBar = json['tabBarShowQuickTabSwitcherBar'];
    final legacySwitcherMode = json['quickTabSwitcherMode'];
    if (json['tabBarStackingMode'] == null) {
      if (legacyShowSwitcherBar == false) {
        json['tabBarStackingMode'] = 'disabled';
      } else if (legacySwitcherMode != null) {
        json['tabBarStackingMode'] = legacySwitcherMode;
      }
    }

    // Migrate the legacy `quickTabSwitcherShowCloseButtonOnAllTabs` toggle to
    // the three-state `quickTabSwitcherCloseButtonMode`. The toggle could only
    // spell out `all` and `activeTabOnly`; `never` is new, so an unset mode
    // with the toggle off is just the default.
    // TODO: Drop this fallback (and the legacy row in the user settings DB)
    // once enough releases have shipped that rolling back to a version
    // without `quickTabSwitcherCloseButtonMode` is no longer a concern.
    if (json['quickTabSwitcherCloseButtonMode'] == null &&
        json['quickTabSwitcherShowCloseButtonOnAllTabs'] == true) {
      json['quickTabSwitcherCloseButtonMode'] = 'all';
    }

    return _$GeneralSettingsFromJson(json);
  }

  Map<String, dynamic> toJson() => _$GeneralSettingsToJson(this);

  /// These settings as they apply: every setting of a hidden feature at its
  /// hidden value, the value used while nothing is stored. The stored values
  /// are kept and apply again once the feature is shown. The visibility
  /// switches themselves are never changed.
  ///
  /// Exempt, and returned as stored: where data goes (connections, routes,
  /// the custom sync server), what the user created, and settings whose
  /// feature is always shown. Per-container options live with the
  /// containers and are projected where they are read
  /// (`containerAppLinksApply`, `watchStrictContextAssignments`).
  ///
  /// Behavior reads this through `generalSettingsWithDefaultsProvider`;
  /// settings screens read the stored values.
  GeneralSettings effective() {
    final defaults = GeneralSettings.withDefaults();
    var settings = this;

    if (!isFeatureShown(FeatureId.privacyBasicSwitches)) {
      settings = settings.copyWith(
        uploadMetadataReview: defaults.uploadMetadataReview,
      );
    }
    if (!isFeatureShown(FeatureId.urlCleanerReviewAndReferral)) {
      settings = settings.copyWith(
        urlCleanerAutoApply: defaults.urlCleanerAutoApply,
        urlCleanerAllowReferralMarketing:
            defaults.urlCleanerAllowReferralMarketing,
        urlCleanerCatalogUrl: defaults.urlCleanerCatalogUrl,
        urlCleanerHashUrl: defaults.urlCleanerHashUrl,
        urlCleanerAutoUpdate: defaults.urlCleanerAutoUpdate,
      );
    }
    if (!isFeatureShown(FeatureId.linksUnshortener)) {
      // The token is kept as stored: without the switch it does nothing.
      settings = settings.copyWith(
        unshortenerEnabled: defaults.unshortenerEnabled,
      );
    }
    if (!isFeatureShown(FeatureId.aiLocalAi)) {
      settings = settings.copyWith(
        enableLocalAiFeatures: defaults.enableLocalAiFeatures,
      );
    }
    if (!isFeatureShown(FeatureId.tabsHierarchyDisplay)) {
      settings = settings.copyWith(quickTabSwitcherHierarchyGlyphs: 0);
    }
    if (!isFeatureShown(FeatureId.tabsChildTabCreation)) {
      settings = settings.copyWith(
        createChildTabsOption: defaults.createChildTabsOption,
        childTabPlacement: defaults.childTabPlacement,
      );
    }
    if (!isFeatureShown(FeatureId.tabsIsolatedUi)) {
      // Only an isolated choice changes, to the nearest one without
      // isolated tabs: a regular new tab, a private small-web tab, and asking
      // for links and bookmarks.
      settings = settings.copyWith(
        storedDefaultCreateTabType: settings.effectiveDefaultCreateTabType,
        smallWebTabType: settings.effectiveSmallWebTabType,
        tabIntentOpenSetting: settings.effectiveTabIntentOpenSetting,
        bookmarkOpenSetting: settings.effectiveBookmarkOpenSetting,
      );
    }
    if (!isFeatureShown(FeatureId.containerCore)) {
      // Without containers there is no selected container to stay in.
      settings = settings.copyWith(
        sequentialTabNavigationCrossContainers: true,
      );
    }
    if (!isStackingModeShown(settings.tabBarStackingMode)) {
      // Not the code default (Accordion): that is a container mode itself.
      settings = settings.copyWith(
        tabBarStackingMode: TabBarStackingMode.lastUsedTabs,
      );
    }
    if (!isFeatureShown(FeatureId.inputTabSwipeRemap)) {
      settings = settings.copyWith(
        tabBarSwipeAction: defaults.tabBarSwipeAction,
      );
    }
    if (!isFeatureShown(FeatureId.advancedUnmountEngineOffscreen)) {
      settings = settings.copyWith(
        unmountGeckoViewOffRoute: defaults.unmountGeckoViewOffRoute,
      );
    }
    if (!isFeatureShown(FeatureId.tabsSleep)) {
      settings = settings
          .copyWith(
            autoSleepTabs: defaults.autoSleepTabs,
            autoSleepIdleMinutes: defaults.autoSleepIdleMinutes,
          )
          // Through the field: copyWith() ignores null, the limit's default.
          .copyWith
          .residentTabLimit(defaults.residentTabLimit);
    }

    return settings;
  }

  /// Whether a container's own app link settings apply: the container has
  /// them on, and per-container app links are shown.
  bool containerAppLinksApply({required bool isolatedAppLinkSettings}) =>
      isolatedAppLinkSettings && isFeatureShown(FeatureId.containerAppLinks);

  TabType get effectiveDefaultCreateTabType {
    if (!isolatedTabEntryPointsShown &&
        storedDefaultCreateTabType == TabType.isolated) {
      return TabType.regular;
    }
    return storedDefaultCreateTabType;
  }

  /// Whether [visibilitySwitch] is on.
  ///
  /// A switch nobody has written yet takes the policy's value for existing
  /// installs: `enabled` for UI that was always visible, a copy of the legacy
  /// setting users could already hide it with, or the value of the switch
  /// that guarded its features before ([VisibilitySwitch.startsLike]). Fresh
  /// installs never reach the fallback, because the onboarding commit writes
  /// every switch.
  bool isVisibilitySwitchEnabled(VisibilitySwitch visibilitySwitch) {
    if (visibilitySwitches[visibilitySwitch] case final stored?) return stored;

    if (visibilitySwitch.startsLike case final previous?) {
      return isVisibilitySwitchEnabled(previous);
    }
    return switch (visibilitySwitch.inherits) {
      final setting? => legacyVisibilitySetting(setting),
      null => true,
    };
  }

  /// The value of a legacy setting a [VisibilitySwitch] inherits.
  bool legacyVisibilitySetting(LegacyVisibilitySetting setting) =>
      switch (setting) {
        LegacyVisibilitySetting.showContainerUi => showContainerUi,
        LegacyVisibilitySetting.showIsolatedTabUi => showIsolatedTabUi,
      };

  /// Whether what [visibilitySwitch] guards is shown: the switch, and for one
  /// that [VisibilitySwitch.inherits] also the legacy setting it copies. A user who hid the
  /// container UI before the switch existed keeps it hidden even after
  /// something else writes the switch.
  bool isVisibilitySwitchShown(VisibilitySwitch visibilitySwitch) {
    if (!isVisibilitySwitchEnabled(visibilitySwitch)) return false;

    return switch (visibilitySwitch.inherits) {
      final setting? => legacyVisibilitySetting(setting),
      null => true,
    };
  }

  /// Whether the creation and configuration entry points of containers are
  /// shown (`switch.containers`, see [isVisibilitySwitchShown]).
  ///
  /// Only for entry points. Container indicators, tints and the way out of a
  /// selected container read [showContainerUi] alone (P5), and behavior reads
  /// the `effective*` getters.
  bool get containerEntryPointsShown => isFeatureShown(FeatureId.containerCore);

  /// Like [containerEntryPointsShown], for isolated-tab creation.
  bool get isolatedTabEntryPointsShown =>
      isFeatureShown(FeatureId.tabsIsolatedUi);

  /// [quickTabSwitcherHierarchyGlyphs] as drawn: none while the tab
  /// hierarchy display is hidden (`switch.tree_tabs`), like the tab view's
  /// `effectiveShowHierarchicalTabs`. The stored value is kept.
  int get effectiveQuickTabSwitcherHierarchyGlyphs =>
      isFeatureShown(FeatureId.tabsHierarchyDisplay)
      ? quickTabSwitcherHierarchyGlyphs
      : 0;

  /// Whether "Add child tab" is offered where tabs are created: the option is
  /// on and child tab creation is shown (`switch.tree_tabs`).
  bool get childTabEntryPointsShown =>
      createChildTabsOption && isFeatureShown(FeatureId.tabsChildTabCreation);

  /// Whether AI container suggestions are offered: an AI tool shown only with
  /// on-device AI *and* containers (`ai.container_suggestions`); the runtime
  /// switch still decides whether the model runs at all.
  bool get containerSuggestionsActive =>
      enableLocalAiFeatures && isFeatureShown(FeatureId.aiContainerSuggestions);

  /// These settings with [visibilitySwitch] set to [enabled].
  ///
  /// Turning a switch on also turns on what its newly shown features need to
  /// be configured ([FeaturePolicy.uiRequires]), and the legacy setting it
  /// [VisibilitySwitch.inherits], so a user who hid that UI before the switch
  /// existed gets it back. Turning one off touches nothing else: it hides,
  /// and never runs the clean-up the old Settings tiles did (P1).
  GeneralSettings withVisibilitySwitch(
    VisibilitySwitch visibilitySwitch, {
    required bool enabled,
  }) {
    final switches = {...visibilitySwitches, visibilitySwitch: enabled};
    if (!enabled) return copyWith(visibilitySwitches: switches);

    // Only what this call turns on: a switch the user turned off stays off
    // unless something newly shown needs it.
    // Every switch below only turns on, and each one turned on gets its
    // legacy setting too, so it is shown afterwards.
    final turnedOn = {visibilitySwitch};
    bool shownAfter(VisibilitySwitch s) =>
        turnedOn.contains(s) || isVisibilitySwitchShown(s);
    for (var changed = true; changed;) {
      changed = false;
      for (final feature in FeatureId.values) {
        final policy = feature.policy;
        if (!policy.isShownWith(shownAfter) ||
            policy.isShownWith(isVisibilitySwitchShown)) {
          continue;
        }
        for (final required in policy.uiRequires) {
          for (final needed in required.policy.switches) {
            if (!shownAfter(needed)) {
              switches[needed] = true;
              turnedOn.add(needed);
              changed = true;
            }
          }
        }
      }
    }

    var updated = copyWith(visibilitySwitches: switches);
    for (final s in turnedOn) {
      if (s.inherits != null) {
        updated = switch (s.inherits!) {
          LegacyVisibilitySetting.showContainerUi => updated.copyWith(
            showContainerUi: true,
          ),
          LegacyVisibilitySetting.showIsolatedTabUi => updated.copyWith(
            showIsolatedTabUi: true,
          ),
        };
      }
    }
    return updated;
  }

  /// Whether [feature] is shown: always for locked and always-available rows,
  /// otherwise when every switch it needs is shown.
  bool isFeatureShown(FeatureId feature) =>
      feature.policy.isShownWith(isVisibilitySwitchShown);

  /// Every feature shown with these settings.
  Set<FeatureId> get shownFeatures => {
    for (final feature in FeatureId.values)
      if (isFeatureShown(feature)) feature,
  };

  /// The visibility switches that hide [feature], empty when it is shown.
  List<VisibilitySwitch> hiddenSwitchesFor(FeatureId feature) {
    if (isFeatureShown(feature)) return const [];
    return [
      for (final visibilitySwitch in feature.policy.switches)
        if (!isVisibilitySwitchShown(visibilitySwitch)) visibilitySwitch,
    ];
  }

  /// Whether stacking [mode] is shown. The container modes need containers
  /// and the advanced layout options; Tab Groups only the advanced layout
  /// options, since they group by recorded tab relationships, not container.
  bool isStackingModeShown(TabBarStackingMode mode) => switch (mode) {
    TabBarStackingMode.containerTabs ||
    TabBarStackingMode.accordion ||
    TabBarStackingMode.twoLevel => isFeatureShown(
      FeatureId.layoutStackingContainerModes,
    ),
    TabBarStackingMode.tabGroups => isFeatureShown(
      FeatureId.layoutStackingTabGroups,
    ),
    TabBarStackingMode.lastUsedTabs || TabBarStackingMode.disabled => true,
  };

  /// The answer remembered for [prompt], or null while it should ask.
  ///
  /// [T] is the prompt's answer type, one of [RememberedPrompt.answers].
  T? rememberedAnswer<T extends Enum>(RememberedPrompt prompt) {
    final name = rememberedPrompts[prompt];
    if (name == null) return null;
    return prompt.answers.whereType<T>().asNameMap()[name];
  }

  TabType get effectiveSmallWebTabType {
    if (!isolatedTabEntryPointsShown && smallWebTabType == TabType.isolated) {
      return TabType.private;
    }
    return smallWebTabType;
  }

  TabIntentOpenSetting get effectiveTabIntentOpenSetting {
    if (!isolatedTabEntryPointsShown &&
        tabIntentOpenSetting == TabIntentOpenSetting.isolated) {
      return TabIntentOpenSetting.ask;
    }
    return tabIntentOpenSetting;
  }

  BookmarkOpenSetting get effectiveBookmarkOpenSetting {
    if (!isolatedTabEntryPointsShown &&
        bookmarkOpenSetting == BookmarkOpenSetting.isolated) {
      return BookmarkOpenSetting.ask;
    }
    return bookmarkOpenSetting;
  }

  /// [tabBarPosition] with [TabBarPositionSetting.auto] resolved against
  /// [window], so callers never have to. Never returns an unresolved choice —
  /// that is the point of the return type.
  ///
  /// [window] is required rather than defaulted on purpose. A default would
  /// let every existing call site keep compiling while quietly resolving
  /// against a phone, which is exactly the class of bug this split exists to
  /// prevent. Prefer `effectiveTabBarPositionProvider` over calling this
  /// directly.
  TabBarPosition effectiveTabBarPosition({required WindowSizeClass window}) =>
      tabBarPosition.resolve(window);

  /// [homeSearchBarPlacement] with [HomeSearchBarPlacement.auto] resolved
  /// against the tab bar's *resolved* position, so callers never have to.
  /// Never returns [HomeSearchBarPlacement.auto].
  ///
  /// Only a bottom tab bar resolves to [HomeSearchBarPlacement.tabBar]: a top
  /// bar puts its address field next to the pill's own position anyway, and on
  /// the vertical side rail the address field is rotated 90 degrees, which is
  /// a poor search entry to hand someone as their only one.
  HomeSearchBarPlacement effectiveHomeSearchBarPlacement({
    required WindowSizeClass window,
  }) => switch (homeSearchBarPlacement) {
    HomeSearchBarPlacement.auto =>
      effectiveTabBarPosition(window: window) == TabBarPosition.bottom
          ? HomeSearchBarPlacement.tabBar
          : HomeSearchBarPlacement.top,
    final placement => placement,
  };

  /// [searchFieldPlacement] with [SearchFieldPlacement.auto] resolved against
  /// the tab bar's *resolved* position. Never returns
  /// [SearchFieldPlacement.auto].
  ///
  /// Only a bottom tab bar resolves to [SearchFieldPlacement.bottom]. An
  /// explicit choice is returned untouched, side rail or not.
  SearchFieldPlacement effectiveSearchFieldPlacement({
    required WindowSizeClass window,
  }) => switch (searchFieldPlacement) {
    SearchFieldPlacement.auto =>
      effectiveTabBarPosition(window: window) == TabBarPosition.bottom
          ? SearchFieldPlacement.bottom
          : SearchFieldPlacement.top,
    final placement => placement,
  };

  /// Stacking modes whose feature is hidden degrade to a single recently-used
  /// row: the container modes while containers or the advanced layout options
  /// are hidden, Tab Groups while their own entry is. Tab Groups need no
  /// containers: they group by tab relations.
  ///
  /// Two-level stacking additionally degrades to accordion (the default mode,
  /// which has a vertical form) on a *narrow* vertical rail, where two stacked
  /// chip lists have no room. A rail wide enough to be a tab panel has room
  /// for both, so the degradation is keyed on the rail being narrow rather
  /// than on it being vertical. Tab groups degrade to container tabs there
  /// instead: the same tabs, in one row.
  ///
  /// A rail is narrow when the window cannot spare a tab panel, and also when
  /// it can but the user collapsed the panel to the icon rail. That is read
  /// from [sideRailWidthOverride] (the width of a resize in progress) or else
  /// the saved [sideRailWidth], the same widths the rail is drawn at, so the
  /// mode and the rail it is drawn in cannot disagree.
  ///
  /// Both also degrade in a short window: the bar stacks up to 56 + 54 + 48x2 =
  /// 206dp, which in a 480dp-tall window is over 40% of the viewport spent on
  /// chrome before the page gets any.
  TabBarStackingMode effectiveTabBarStackingMode({
    required WindowSizeClass window,
    double? sideRailWidthOverride,
  }) {
    var mode = tabBarStackingMode;

    final isNarrowRail =
        effectiveTabBarPosition(window: window).isVertical &&
        !(window.allowsWideRail &&
            (sideRailWidthOverride ?? sideRailWidth) >=
                minExpandedSideRailWidth);

    if (isNarrowRail || window.isHeightConstrained) {
      mode = switch (mode) {
        TabBarStackingMode.twoLevel => TabBarStackingMode.accordion,
        // Container Tabs, when containers are shown; otherwise the check
        // below draws the simple row, which needs no containers.
        TabBarStackingMode.tabGroups => TabBarStackingMode.containerTabs,
        _ => mode,
      };
    }

    // Hidden stacking modes are drawn as the simple row, without rewriting
    // the stored choice: it comes back with its visibility switch (P1).
    if (!isStackingModeShown(mode)) return TabBarStackingMode.lastUsedTabs;

    return mode;
  }

  @override
  List<Object?> get hashParameters => [
    themeMode,
    appLocale,
    uiScaleFactor,
    disableAnimations,
    refreshRateMode,
    showModalBarrier,
    enableReadability,
    enforceReadability,
    autoDeleteBrowsingData,
    autoDeleteBrowsingDataOnStart,
    confirmBeforeQuit,
    screenshotProtectionEnabled,
    allowPrivateTabScreenshots,
    defaultSearchProvider,
    pinnedBangs,
    defaultSearchSuggestionsProvider,
    createChildTabsOption,
    enableLocalAiFeatures,
    showContainerUi,
    showIsolatedTabUi,
    showSearchCloseButton,
    homeTarget,
    homeTargetUrl,
    homeTargetOnLastTabClosed,
    homeSearchBarPlacement,
    searchFieldPlacement,
    searchBarButtons,
    homeWallpaperFile,
    homeWallpaperBlur,
    homeWallpaperDim,
    storedDefaultCreateTabType,
    tabListDirection,
    tabBarDirection,
    childTabPlacement,
    autoSleepTabs,
    autoSleepIdleMinutes,
    residentTabLimit,
    tabIntentOpenSetting,
    bookmarkOpenSetting,
    backgroundTabOpenAction,
    autoHideTabBar,
    autoHideTabBarDistance,
    sideRailWidth,
    sideRailAutoHide,
    tabBarSwipeAction,
    sequentialTabNavigationCrossContainers,
    sequentialTabNavigationLoop,
    historyAutoCleanInterval,
    tabViewBottomSheet,
    tabBarShowContextualBar,
    tabBarPosition,
    tabBarLayout,
    tabBarStackingMode,
    quickTabSwitcherPlacement,
    tabTrayActionsAtBottom,
    tabTrayShowTypeFilter,
    pullToRefreshEnabled,
    pullToRefreshTriggerDistance,
    useExternalDownloadManager,
    uploadMetadataReview,
    faviconLookup,
    downloadDirectoryUri,
    doubleBackCloseTab,
    unassignedTabsAutoCleanInterval,
    maxSearchHistoryEntries,
    allowClipboardAccess,
    tabListShowFavicons,
    quickTabSwitcherShowTitles,
    quickTabSwitcherHierarchyGlyphs,
    quickTabSwitcherShowHistorySuggestions,
    quickTabSwitcherContainersByRecentUse,
    quickTabSwitcherTitleWidth,
    quickTabSwitcherCloseButtonMode,
    syncServerOverride,
    syncTokenServerOverride,
    urlCleanerEnabled,
    urlCleanerAutoApply,
    urlCleanerAllowReferralMarketing,
    urlCleanerCatalogUrl,
    urlCleanerHashUrl,
    urlCleanerAutoUpdate,
    urlCleanerLastCheckEpochMs,
    urlCleanerLastUpdateWasAuto,
    smallWebTabType,
    tabBarLongPressUrlCopy,
    unshortenerEnabled,
    unshortenerToken,
    allowNonManifestPwaInstall,
    blockExternalAppsEnabled,
    externalAppIntentPolicies,
    customTabsEnabled,
    appLinksMode,
    appLinkRules,
    appLinkContextOverrides,
    appLinkMarketplaceFallback,
    appLinkAuthExceptionsEnabled,
    appLinkBlockWhilePrompting,
    enableLocalSearchIndex,
    indexPrivateTabs,
    acceptSuggestionOnSubmit,
    popularSitesAutocompleteEnabled,
    historySuggestionsEnabled,
    privateSearchSuggestionsEnabled,
    pureBlack,
    globalDesktopMode,
    desktopModeSites,
    unmountGeckoViewOffRoute,
    rememberedPrompts,
    visibilitySwitches,
  ];
}

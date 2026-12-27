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
import 'dart:convert';
import 'dart:ui' show Locale;

import 'package:collection/collection.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/locale.dart' as intl;
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:nullability/nullability.dart';
import 'package:riverpod/riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:weblibre/core/providers/window_size_class.dart';
import 'package:weblibre/domain/entities/remembered_prompt.dart';
import 'package:weblibre/domain/feature_policy/feature_policy.dart';
import 'package:weblibre/domain/setup_draft/setup_draft.dart';
import 'package:weblibre/extensions/locale.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/data/providers.dart';
import 'package:weblibre/features/user/domain/repositories/onboarding.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

part 'general_settings.g.dart';

typedef UpdateGeneralSettingsFunc =
    GeneralSettings Function(GeneralSettings currentSettings);

/// Column type for every persisted `general` setting, keyed by its JSON name.
///
/// Also carries legacy keys that no longer exist on [GeneralSettings] but are
/// still read so the migrations in `GeneralSettings.fromJson` keep working.
///
/// **Every field on [GeneralSettings] must appear here or in
/// [generalSettingJsonKeys].** A missing entry means the setting writes fine
/// but silently reverts to its default on the next launch, because it is never
/// read back out of the database. `general_settings_deserialize_test.dart`
/// guards this.
@visibleForTesting
const generalSettingColumnTypes = <String, DriftSqlType>{
  'themeMode': DriftSqlType.string,
  'appLocale': DriftSqlType.string,
  'uiScaleFactor': DriftSqlType.double,
  'disableAnimations': DriftSqlType.bool,
  'refreshRateMode': DriftSqlType.string,
  'showModalBarrier': DriftSqlType.bool,
  'enableReadability': DriftSqlType.bool,
  'enforceReadability': DriftSqlType.bool,
  'autoDeleteBrowsingDataOnStart': DriftSqlType.bool,
  'confirmBeforeQuit': DriftSqlType.bool,
  'screenshotProtectionEnabled': DriftSqlType.bool,
  'allowPrivateTabScreenshots': DriftSqlType.bool,
  'defaultSearchProvider': DriftSqlType.string,
  'defaultSearchSuggestionsProvider': DriftSqlType.string,
  'createChildTabsOption': DriftSqlType.bool,
  'enableLocalAiFeatures': DriftSqlType.bool,
  'showContainerUi': DriftSqlType.bool,
  'showIsolatedTabUi': DriftSqlType.bool,
  'defaultCreateTabType': DriftSqlType.string,
  // Legacy: superseded by tabListDirection/tabBarDirection.
  'newTabPosition': DriftSqlType.string,
  'tabListDirection': DriftSqlType.string,
  'tabBarDirection': DriftSqlType.string,
  'childTabPlacement': DriftSqlType.string,
  'autoSleepTabs': DriftSqlType.bool,
  'autoSleepIdleMinutes': DriftSqlType.int,
  'residentTabLimit': DriftSqlType.int,
  'tabIntentOpenSetting': DriftSqlType.string,
  'bookmarkOpenSetting': DriftSqlType.string,
  'backgroundTabOpenAction': DriftSqlType.string,
  'autoHideTabBar': DriftSqlType.bool,
  'autoHideTabBarDistance': DriftSqlType.double,
  'sideRailWidth': DriftSqlType.double,
  'sideRailAutoHide': DriftSqlType.bool,
  'tabBarSwipeAction': DriftSqlType.string,
  'sequentialTabNavigationCrossContainers': DriftSqlType.bool,
  'sequentialTabNavigationLoop': DriftSqlType.bool,
  'historyAutoCleanInterval': DriftSqlType.int,
  'tabViewBottomSheet': DriftSqlType.bool,
  'tabBarShowContextualBar': DriftSqlType.bool,
  // Legacy: folded into tabBarStackingMode.
  'tabBarShowQuickTabSwitcherBar': DriftSqlType.bool,
  'tabBarPosition': DriftSqlType.string,
  'tabBarLayout': DriftSqlType.string,
  // Legacy: folded into tabBarStackingMode.
  'quickTabSwitcherMode': DriftSqlType.string,
  'tabBarStackingMode': DriftSqlType.string,
  'quickTabSwitcherPlacement': DriftSqlType.string,
  'tabTrayActionsAtBottom': DriftSqlType.bool,
  'tabTrayShowTypeFilter': DriftSqlType.bool,
  'pullToRefreshEnabled': DriftSqlType.bool,
  'pullToRefreshTriggerDistance': DriftSqlType.double,
  'useExternalDownloadManager': DriftSqlType.bool,
  'downloadDirectoryUri': DriftSqlType.string,
  'doubleBackCloseTab': DriftSqlType.bool,
  'unassignedTabsAutoCleanInterval': DriftSqlType.int,
  'maxSearchHistoryEntries': DriftSqlType.int,
  'allowClipboardAccess': DriftSqlType.bool,
  'tabListShowFavicons': DriftSqlType.bool,
  'quickTabSwitcherShowTitles': DriftSqlType.bool,
  'quickTabSwitcherHierarchyGlyphs': DriftSqlType.int,
  'quickTabSwitcherShowHistorySuggestions': DriftSqlType.bool,
  'quickTabSwitcherContainersByRecentUse': DriftSqlType.bool,
  'quickTabSwitcherTitleWidth': DriftSqlType.double,
  // Legacy: superseded by quickTabSwitcherCloseButtonMode.
  'quickTabSwitcherShowCloseButtonOnAllTabs': DriftSqlType.bool,
  'quickTabSwitcherCloseButtonMode': DriftSqlType.string,
  'syncServerOverride': DriftSqlType.string,
  'syncTokenServerOverride': DriftSqlType.string,
  'urlCleanerEnabled': DriftSqlType.bool,
  'urlCleanerAutoApply': DriftSqlType.bool,
  'urlCleanerAllowReferralMarketing': DriftSqlType.bool,
  'urlCleanerCatalogUrl': DriftSqlType.string,
  'urlCleanerHashUrl': DriftSqlType.string,
  'urlCleanerAutoUpdate': DriftSqlType.bool,
  'urlCleanerLastCheckEpochMs': DriftSqlType.int,
  'urlCleanerLastUpdateWasAuto': DriftSqlType.bool,
  'smallWebTabType': DriftSqlType.string,
  'tabBarLongPressUrlCopy': DriftSqlType.bool,
  'unshortenerEnabled': DriftSqlType.bool,
  'unshortenerToken': DriftSqlType.string,
  'allowNonManifestPwaInstall': DriftSqlType.bool,
  'blockExternalAppsEnabled': DriftSqlType.bool,
  'customTabsEnabled': DriftSqlType.bool,
  'appLinksMode': DriftSqlType.string,
  'uploadMetadataReview': DriftSqlType.string,
  'faviconLookup': DriftSqlType.string,
  'appLinkMarketplaceFallback': DriftSqlType.bool,
  'appLinkAuthExceptionsEnabled': DriftSqlType.bool,
  'appLinkBlockWhilePrompting': DriftSqlType.bool,
  'enableLocalSearchIndex': DriftSqlType.bool,
  'indexPrivateTabs': DriftSqlType.bool,
  'acceptSuggestionOnSubmit': DriftSqlType.bool,
  'popularSitesAutocompleteEnabled': DriftSqlType.bool,
  'historySuggestionsEnabled': DriftSqlType.bool,
  'privateSearchSuggestionsEnabled': DriftSqlType.bool,
  'pureBlack': DriftSqlType.bool,
  'showSearchCloseButton': DriftSqlType.bool,
  'homeTarget': DriftSqlType.string,
  'homeTargetUrl': DriftSqlType.string,
  'homeTargetOnLastTabClosed': DriftSqlType.bool,
  'homeSearchBarPlacement': DriftSqlType.string,
  'searchFieldPlacement': DriftSqlType.string,
  'homeWallpaperFile': DriftSqlType.string,
  'homeWallpaperBlur': DriftSqlType.double,
  'homeWallpaperDim': DriftSqlType.double,
  'globalDesktopMode': DriftSqlType.bool,
  'unmountGeckoViewOffRoute': DriftSqlType.bool,
};

/// Settings stored as a JSON document in a TEXT column. Their value has to be
/// decoded before it reaches `GeneralSettings.fromJson`, which expects the
/// already-parsed list/map.
@visibleForTesting
const generalSettingJsonKeys = <String>{
  'deleteBrowsingDataOnQuit',
  'externalAppIntentPolicies',
  'appLinkRules',
  'appLinkContextOverrides',
  'desktopModeSites',
  'pinnedBangs',
  'rememberedPrompts',
  'searchBarButtons',
  'visibilitySwitches',
};

@Riverpod(keepAlive: true)
class GeneralSettingsRepository extends _$GeneralSettingsRepository {
  final _partitionKey = 'general';

  GeneralSettings _deserializeSettings(
    List<MapEntry<String, DriftAny?>> entries,
  ) {
    final settings = Map.fromEntries(entries);

    final typeMapping = ref.read(userDatabaseProvider).typeMapping;

    return GeneralSettings.fromJson({
      for (final MapEntry(:key, value: type)
          in generalSettingColumnTypes.entries)
        key: settings[key]?.readAs(type, typeMapping),
      for (final key in generalSettingJsonKeys)
        key: settings[key]
            ?.readAs(DriftSqlType.string, typeMapping)
            .mapNotNull(jsonDecode),
    });
  }

  //Eager fetch, when up to date settings are required
  Future<GeneralSettings> fetchSettings() {
    return ref
        .read(userDatabaseProvider)
        .settingDao
        .getAllSettingsOfPartitionKey(_partitionKey)
        .get()
        .then(_deserializeSettings);
  }

  Future<void> updateSettings(
    UpdateGeneralSettingsFunc updateWithCurrent,
  ) async {
    final db = ref.read(userDatabaseProvider);

    final current = await fetchSettings();

    final oldJson = current.toJson();
    final newJson = updateWithCurrent(current).toJson();

    return await db.transaction(() async {
      for (final MapEntry(:key, :value) in newJson.entries) {
        // By content: `toJson` builds every list and map anew, so by identity
        // each save would write all of them back, over a change saved since
        // `current` was read.
        if (!const DeepCollectionEquality().equals(oldJson[key], value)) {
          await db.settingDao.updateSetting(key, _partitionKey, value);
        }
      }
    });
  }

  /// Remembers [answer] to [prompt], or forgets what was remembered when it is
  /// null, so [prompt] is asked again.
  ///
  /// The one way to change a remembered answer, whether a dialog's "Don't ask
  /// again" stores it or the confirmations screen changes it.
  Future<void> setRememberedAnswer(RememberedPrompt prompt, Enum? answer) {
    assert(
      answer == null || prompt.answers.contains(answer),
      '$answer is not an answer to ${prompt.name}',
    );

    return updateSettings(
      (current) => current.copyWith.rememberedPrompts(
        answer == null
            ? ({...current.rememberedPrompts}..remove(prompt))
            : {...current.rememberedPrompts, prompt: answer.name},
      ),
    );
  }

  @override
  Stream<GeneralSettings> build() {
    final db = ref.watch(userDatabaseProvider);

    return db.settingDao
        .getAllSettingsOfPartitionKey(_partitionKey)
        .watch()
        .map((event) {
          return _deserializeSettings(event);
        });
  }
}

/// The general settings of the profile as stored, hidden features included.
/// Never the onboarding draft.
///
/// The profile layer: what [generalSettingsWithDefaults] applies, and what the
/// onboarding's commit writes over. Screens that edit settings read
/// [storedGeneralSettings] instead.
@Riverpod(keepAlive: true)
GeneralSettings profileGeneralSettings(Ref ref) {
  return ref.watch(
    generalSettingsRepositoryProvider.select(
      (value) => value.value ?? GeneralSettings.withDefaults(),
    ),
  );
}

/// The general settings as stored, hidden features included, for the screens
/// that show and edit them: in the onboarding the draft's
/// (`draftGeneralSettings`), otherwise the profile's
/// ([profileGeneralSettings]).
///
/// The edit layer. Behavior reads [generalSettingsWithDefaults].
@Riverpod(keepAlive: true)
GeneralSettings storedGeneralSettings(Ref ref) {
  return ref.watch(draftGeneralSettingsProvider);
}

/// The general settings as they apply: the profile's settings with those of
/// hidden features at their hidden values ([GeneralSettings.effective]).
///
/// The live layer, which services and the browser behave by. It follows the
/// profile, never the onboarding draft.
@Riverpod(keepAlive: true)
GeneralSettings generalSettingsWithDefaults(Ref ref) {
  return ref.watch(profileGeneralSettingsProvider).effective();
}

/// The features shown with the current visibility switches.
///
/// For widgets that check many features at once (a list of actions, a set of
/// modules): one watch, and a rebuild only when the set changes rather than
/// on every settings write. The live layer: widgets that render settings read
/// [DisplayedShownFeatures].
@Riverpod(keepAlive: true)
class ShownFeatures extends _$ShownFeatures {
  @override
  Set<FeatureId> build() =>
      ref.watch(generalSettingsWithDefaultsProvider).shownFeatures;

  @override
  bool updateShouldNotify(Set<FeatureId> previous, Set<FeatureId> next) =>
      !setEquals(previous, next);
}

/// The tab bar edge to actually render on, with
/// [TabBarPositionSetting.auto] already resolved against the current window.
///
/// Lives beside [generalSettingsWithDefaults] rather than in the browser
/// feature because three features need it — the browser shell, the settings
/// preview and the home wallpaper — and none of them should have to know how
/// the resolution works or remember to perform it.
///
/// Watch this instead of `settings.tabBarPosition` anywhere the value drives
/// layout. The raw setting is only for the settings screen that writes it.
@Riverpod(keepAlive: true)
TabBarPosition effectiveTabBarPosition(Ref ref) {
  final window = ref.watch(windowSizeClassControllerProvider);

  return ref.watch(
    generalSettingsWithDefaultsProvider.select(
      (settings) => settings.effectiveTabBarPosition(window: window),
    ),
  );
}

/// [GeneralSettings.effectiveTabBarStackingMode] resolved against the current
/// window and the width the side panel is drawn at, including a resize in
/// progress.
///
/// Watching this rather than resolving at each call site also narrows
/// rebuilds: it fires when the *resolved* mode changes, not whenever any
/// setting or the window class does.
@Riverpod(keepAlive: true)
TabBarStackingMode effectiveTabBarStackingMode(Ref ref) {
  final window = ref.watch(windowSizeClassControllerProvider);
  final sideRailDragWidth = ref.watch(sideRailDragWidthProvider);

  return ref.watch(
    generalSettingsWithDefaultsProvider.select(
      (settings) => settings.effectiveTabBarStackingMode(
        window: window,
        sideRailWidthOverride: sideRailDragWidth,
      ),
    ),
  );
}

/// The width the side panel is being resized to, or null when the saved
/// [GeneralSettings.sideRailWidth] is the whole truth.
///
/// Kept past the end of a drag until the saved setting reports the released
/// width. Clearing it on release would put the panel back at its old width for
/// the frames the save takes, and every one of those frames resizes the page.
/// Lives with the settings rather than the rail because the effective
/// stacking mode depends on it: a panel dragged down to the icon rail has no
/// room for two lists.
@Riverpod(keepAlive: true)
class SideRailDragWidth extends _$SideRailDragWidth {
  var _dragging = false;

  @override
  double? build() {
    ref.listen(
      generalSettingsWithDefaultsProvider.select((s) => s.sideRailWidth),
      (previous, next) {
        if (!_dragging && state == next) {
          state = null;
        }
      },
    );

    return null;
  }

  void update(double width) {
    _dragging = true;
    state = width;
  }

  /// Ends the drag and returns the width to save, or null if there is nothing
  /// to save.
  ///
  /// A release at the width already saved clears immediately: saving an
  /// unchanged value reports nothing back, so waiting for it would hold the
  /// drag width forever and hide any later change to the setting.
  double? end() {
    _dragging = false;

    final width = state;
    if (width == null) return null;

    if (width == ref.read(generalSettingsWithDefaultsProvider).sideRailWidth) {
      state = null;
      return null;
    }
    return width;
  }

  /// Drops the drag without saving, for a save that failed.
  void cancel() {
    _dragging = false;
    state = null;
  }
}

/// The app UI locale the profile asks for ([_resolveAppLocale]), for text
/// made outside the widget tree. The app shell renders in
/// [displayedAppLocale].
@Riverpod(keepAlive: true)
Locale? effectiveAppLocale(Ref ref) => _resolveAppLocale(
  ref.watch(generalSettingsWithDefaultsProvider.select((s) => s.appLocale)),
);

/// The locale for a stored [GeneralSettings.appLocale], or for
/// [defaultAppLocale] when the user has not picked one.
///
/// Null means "let Flutter resolve the system locale" — both when the user
/// chose [appLocaleSystem], and defensively when a previously-picked tag is
/// no longer supported (e.g. a translation was dropped).
Locale? _resolveAppLocale(String? appLocale) {
  final tag = appLocale ?? defaultAppLocale;
  if (tag == appLocaleSystem) return null;

  final resolved = intl.Locale.tryParse(tag)?.toUiLocale();
  if (resolved == null ||
      !AppLocalizations.supportedLocales.contains(resolved)) {
    return null;
  }

  return resolved;
}

/// [GeneralSettings.effectiveSearchFieldPlacement] resolved against the
/// current window.
@Riverpod(keepAlive: true)
SearchFieldPlacement effectiveSearchFieldPlacement(Ref ref) {
  final window = ref.watch(windowSizeClassControllerProvider);

  return ref.watch(
    generalSettingsWithDefaultsProvider.select(
      (settings) => settings.effectiveSearchFieldPlacement(window: window),
    ),
  );
}

/// [GeneralSettings.effectiveHomeSearchBarPlacement] resolved against the
/// current window.
@Riverpod(keepAlive: true)
HomeSearchBarPlacement effectiveHomeSearchBarPlacement(Ref ref) {
  final window = ref.watch(windowSizeClassControllerProvider);

  return ref.watch(
    generalSettingsWithDefaultsProvider.select(
      (settings) => settings.effectiveHomeSearchBarPlacement(window: window),
    ),
  );
}

/// The general settings as the widgets that render settings draw them: in
/// the onboarding the draft's as they would apply, otherwise the live ones
/// ([generalSettingsWithDefaults]).
///
/// The displayed layer, for the layout preview, `HiddenFeatureGate`, the
/// module and menu views, the onboarding's pages, and the app shell's theme,
/// pure black and language ([displayedThemeMode], [displayedAppLocale]).
/// Never for behavior: services read [generalSettingsWithDefaults].
@Riverpod(keepAlive: true)
GeneralSettings displayedGeneralSettings(Ref ref) {
  final drafting = ref.watch(
    setupDraftControllerProvider.select((draft) => draft != null),
  );
  if (!drafting) return ref.watch(generalSettingsWithDefaultsProvider);
  return ref.watch(draftGeneralSettingsProvider).effective();
}

/// The theme mode for `MaterialApp.themeMode`: the displayed layer's, so the
/// onboarding shows a choice at once.
///
/// [ThemeMode.system] until the settings and the onboarding revision, which
/// decides whether there is a draft, have both answered, with a value or an
/// error. The start-up shell follows the system, so a first start goes on as
/// it began instead of passing through the code default (dark).
@Riverpod(keepAlive: true)
ThemeMode displayedThemeMode(Ref ref) {
  final settingsAnswered = ref.watch(
    generalSettingsRepositoryProvider.select(_hasAnswered),
  );
  final revisionAnswered = ref.watch(
    completedOnboardingRevisionProvider.select(_hasAnswered),
  );
  final themeMode = ref.watch(
    displayedGeneralSettingsProvider.select((s) => s.themeMode),
  );

  return settingsAnswered && revisionAnswered ? themeMode : ThemeMode.system;
}

bool _hasAnswered(AsyncValue<Object?> value) =>
    value.hasValue || value.hasError;

/// [effectiveAppLocale] for the displayed layer: the locale to pass to
/// `MaterialApp.locale`.
@Riverpod(keepAlive: true)
Locale? displayedAppLocale(Ref ref) => _resolveAppLocale(
  ref.watch(displayedGeneralSettingsProvider.select((s) => s.appLocale)),
);

/// The general settings a widget drawn both in the browser and in the
/// Toolbar & Layout preview shows: the live ones in the browser, the
/// displayed ones ([displayedGeneralSettings], in the onboarding the draft's)
/// in the preview. Behavior (what a tap does) always reads
/// [generalSettingsWithDefaults].
ProviderListenable<GeneralSettings> generalSettingsShownBy({
  required bool isPreview,
}) => isPreview
    ? displayedGeneralSettingsProvider
    : generalSettingsWithDefaultsProvider;

/// [ShownFeatures] for the displayed layer ([displayedGeneralSettings]).
@Riverpod(keepAlive: true)
class DisplayedShownFeatures extends _$DisplayedShownFeatures {
  @override
  Set<FeatureId> build() =>
      ref.watch(displayedGeneralSettingsProvider).shownFeatures;

  @override
  bool updateShouldNotify(Set<FeatureId> previous, Set<FeatureId> next) =>
      !setEquals(previous, next);
}

/// [effectiveTabBarPosition] for the displayed layer.
@Riverpod(keepAlive: true)
TabBarPosition displayedTabBarPosition(Ref ref) {
  final window = ref.watch(windowSizeClassControllerProvider);

  return ref.watch(
    displayedGeneralSettingsProvider.select(
      (settings) => settings.effectiveTabBarPosition(window: window),
    ),
  );
}

/// [effectiveTabBarStackingMode] for the displayed layer.
@Riverpod(keepAlive: true)
TabBarStackingMode displayedTabBarStackingMode(Ref ref) {
  final window = ref.watch(windowSizeClassControllerProvider);
  final sideRailDragWidth = ref.watch(sideRailDragWidthProvider);

  return ref.watch(
    displayedGeneralSettingsProvider.select(
      (settings) => settings.effectiveTabBarStackingMode(
        window: window,
        sideRailWidthOverride: sideRailDragWidth,
      ),
    ),
  );
}

/// [effectiveSearchFieldPlacement] for the displayed layer.
@Riverpod(keepAlive: true)
SearchFieldPlacement displayedSearchFieldPlacement(Ref ref) {
  final window = ref.watch(windowSizeClassControllerProvider);

  return ref.watch(
    displayedGeneralSettingsProvider.select(
      (settings) => settings.effectiveSearchFieldPlacement(window: window),
    ),
  );
}

/// [effectiveHomeSearchBarPlacement] for the displayed layer.
@Riverpod(keepAlive: true)
HomeSearchBarPlacement displayedHomeSearchBarPlacement(Ref ref) {
  final window = ref.watch(windowSizeClassControllerProvider);

  return ref.watch(
    displayedGeneralSettingsProvider.select(
      (settings) => settings.effectiveHomeSearchBarPlacement(window: window),
    ),
  );
}

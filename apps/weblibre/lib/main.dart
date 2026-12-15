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
import 'dart:developer';

import 'package:background_fetch/background_fetch.dart';
import 'package:country_codes/country_codes.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart'
    show
        GeckoBrowserService,
        GeckoEngineSettingsService,
        GeckoLoggingService,
        GeckoTabLockService,
        LogLevel,
        ProfileLockFlutterApi,
        WebExtensionActionType;
import 'package:home_widget/home_widget.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
// `ProviderListenable` — the type `listenManual` accepts — lives here rather
// than in the main barrel; see [_activateService].
import 'package:hooks_riverpod/misc.dart' show ProviderListenable;
import 'package:logger/logger.dart';
import 'package:material_color_utilities/material_color_utilities.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nullability/nullability.dart';
import 'package:simple_intent_receiver/simple_intent_receiver.dart' as sir;
import 'package:weblibre/core/design/app_colors.dart';
import 'package:weblibre/core/design/window_size_class.dart';
import 'package:weblibre/core/error_observer.dart';
import 'package:weblibre/core/filesystem.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/core/providers/app_state.dart';
import 'package:weblibre/core/providers/defaults.dart';
import 'package:weblibre/core/providers/router.dart';
import 'package:weblibre/core/rust_lib.dart';
import 'package:weblibre/core/secure_storage/secure_storage_migration.dart';
import 'package:weblibre/domain/services/app_initialization.dart';
import 'package:weblibre/domain/services/display_mode.dart';
import 'package:weblibre/features/account/domain/services/account_callback_handler.dart';
import 'package:weblibre/features/app_links/domain/services/app_link_policy_replication.dart';
import 'package:weblibre/features/app_widget/domain/services/home_widget.dart';
import 'package:weblibre/features/bangs/domain/services/search_history_cleanup.dart';
import 'package:weblibre/features/geckoview/domain/providers/web_extensions_state.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/controllers/media_tab_switch.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/providers/intent.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/browser_data.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/engine_settings_replication.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/proxy_settings_replication.dart';
import 'package:weblibre/features/geckoview/features/browser/features/contextual_toolbar/data/providers/toolbar_button_configs.dart';
import 'package:weblibre/features/geckoview/features/browser/features/contextual_toolbar/domain/entities/toolbar_config_location.dart';
import 'package:weblibre/features/geckoview/features/history/domain/services/history_exclusion_replication.dart';
import 'package:weblibre/features/geckoview/features/history/domain/services/visit_container_recorder.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/domain/services/url_cleaner_catalog_service.dart';
import 'package:weblibre/features/geckoview/features/preferences/data/repositories/preference_observer.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/selected_container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_membership_gate.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/local_index_pruner.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/local_index_settings_sync.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/tab_sleep_policy_replication.dart';
import 'package:weblibre/features/gestures/domain/repositories/gesture_settings.dart';
import 'package:weblibre/features/intent_gatekeeper/domain/services/native_gatekeeper_replicator.dart';
import 'package:weblibre/features/onboarding/domain/services/setup_steps.dart';
import 'package:weblibre/features/proxy/domain/repositories/singbox_proxy_logs.dart';
import 'package:weblibre/features/proxy/domain/repositories/singbox_proxy_profiles.dart';
import 'package:weblibre/features/proxy/domain/services/proxy_autostart.dart';
import 'package:weblibre/features/proxy/domain/services/proxy_demand.dart';
import 'package:weblibre/features/proxy/domain/services/proxy_health.dart';
import 'package:weblibre/features/proxy/domain/services/proxy_log_level_applier.dart';
import 'package:weblibre/features/proxy/domain/services/singbox_start_retry.dart';
import 'package:weblibre/features/settings/domain/services/legacy_container_options.dart';
import 'package:weblibre/features/share_intent/domain/services/sharing_intent.dart';
import 'package:weblibre/features/sync/domain/repositories/sync.dart';
import 'package:weblibre/features/user/data/database/riverpod_storage.dart';
import 'package:weblibre/features/user/data/providers.dart';
import 'package:weblibre/features/user/domain/providers/profile_auth.dart';
import 'package:weblibre/features/user/domain/repositories/cache.dart';
import 'package:weblibre/features/user/domain/repositories/engine_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/features/user/domain/services/external_window_password_check.dart';
import 'package:weblibre/features/user/domain/services/profile_restart_request.dart';
import 'package:weblibre/features/web_feed/presentation/controllers/fetch_articles.dart';
import 'package:weblibre/features/web_feed/utils/fetch_entrypoint.dart';
import 'package:weblibre/features/web_push/domain/services/web_notification_click.dart';
import 'package:weblibre/features/web_search/domain/controllers/sandbox_capture_controller.dart';
import 'package:weblibre/presentation/hooks/on_initialization.dart';
import 'package:weblibre/presentation/main_app.dart';
import 'package:weblibre/presentation/startup_phase_host.dart';
import 'package:weblibre/presentation/widgets/navigation_bar_protection.dart';

ColorScheme _fixSurfaceContainerColors(
  ColorScheme scheme,
  TonalPalette neutralPalette,
  Brightness brightness,
) {
  if (brightness == Brightness.light) {
    return scheme.copyWith(
      surfaceContainerLowest: Color(neutralPalette.get(100)),
      surfaceContainerLow: Color(neutralPalette.get(96)),
      surfaceContainer: Color(neutralPalette.get(94)),
      surfaceContainerHigh: Color(neutralPalette.get(92)),
      surfaceContainerHighest: Color(neutralPalette.get(90)),
    );
  } else {
    return scheme.copyWith(
      surfaceContainerLowest: Color(neutralPalette.get(4)),
      surfaceContainerLow: Color(neutralPalette.get(10)),
      surfaceContainer: Color(neutralPalette.get(12)),
      surfaceContainerHigh: Color(neutralPalette.get(17)),
      surfaceContainerHighest: Color(neutralPalette.get(22)),
    );
  }
}

/// Rewrites a dark [ColorScheme] to use pure-black ("OLED"/high-contrast)
/// surfaces.
///
/// Only the *base* tones (the scaffold/page background and the lowest
/// containers) become true black for the power saving. The elevated container
/// tones keep meaningful grey steps so cards, sheets and menus stay visibly
/// separated from the black background — Material elevation shadows are
/// invisible on black, so the surface-tint step is the only separation cue and
/// it must stay perceptible. Steps below ~`#12` are imperceptible near black, so
/// the elevated tones climb in larger increments than the default dark scheme.
ColorScheme _applyPureBlackSurfaces(ColorScheme scheme) {
  return scheme.copyWith(
    surface: const Color(0xFF000000),
    surfaceDim: const Color(0xFF000000),
    surfaceContainerLowest: const Color(0xFF000000),
    surfaceContainerLow: const Color(0xFF121212),
    surfaceContainer: const Color(0xFF1B1B1B),
    surfaceContainerHigh: const Color(0xFF242424),
    surfaceContainerHighest: const Color(0xFF2E2E2E),
  );
}

bool _hasBrokenSurfaceContainerColors(ColorScheme scheme) {
  return scheme.surfaceContainerLowest == scheme.surface &&
      scheme.surfaceContainerLow == scheme.surface &&
      scheme.surfaceContainer == scheme.surface &&
      scheme.surfaceContainerHigh == scheme.surface &&
      scheme.surfaceContainerHighest == scheme.surface;
}

class _NoAnimationPageTransitionsBuilder extends PageTransitionsBuilder {
  const _NoAnimationPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return child;
  }
}

const _noAnimationPageTransitionsTheme =
    NavigationBarProtectedPageTransitionsTheme(
      builders: {
        TargetPlatform.android: _NoAnimationPageTransitionsBuilder(),
        TargetPlatform.iOS: _NoAnimationPageTransitionsBuilder(),
        TargetPlatform.linux: _NoAnimationPageTransitionsBuilder(),
        TargetPlatform.macOS: _NoAnimationPageTransitionsBuilder(),
        TargetPlatform.windows: _NoAnimationPageTransitionsBuilder(),
      },
    );

/// Menus get the rounded corners dialogs and sheets already have (#651);
/// Material 3 leaves them at a near-square 4dp.
const _menuShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(12)),
);

const _popupMenuTheme = PopupMenuThemeData(shape: _menuShape);

/// The dim behind dialogs and bottom sheets, the same for every one of them.
///
/// `showDialog` and `showModalBottomSheet` would fall back to material_ui's
/// scrim at 32%, while `DialogPage` and a bare `ModalBottomSheetRoute` (the
/// bookmark folder picker) fall back to black54 on their own. Setting it here
/// keeps all of them at 54%, as before material_ui. The browser's in-stack
/// sheets read it too.
const _modalBarrierColor = Colors.black54;

const _menuTheme = MenuThemeData(
  style: MenuStyle(shape: WidgetStatePropertyAll(_menuShape)),
);

/// Starts a long-lived service provider **and keeps it reacting**.
///
/// [WidgetRef.read] is not enough, and the difference is invisible until it
/// isn't. Riverpod only recomputes elements that are *active*
/// (`ProviderScheduler._performRefresh` calls `flush()` only
/// `if (element.isActive)`, and `isActive` counts non-paused listeners), and a
/// `read` adds no listener at all. Worse, the inactivity is transitive: an
/// inactive service's own `watch`/`listen` subscriptions are deactivated in
/// turn, so everything upstream of it stops being flushed as well. Such a
/// service builds once and then silently stops seeing changes — no error, no
/// log, a stream that emits into nothing.
///
/// In the full browser that hides, because widgets watch the same upstream
/// providers and reactivate the chain. On the headless Custom Tab / PWA launch
/// path nothing does, which is how a cold start could sit forever with the
/// container routing gate reporting all five inputs unresolved while the
/// identical queries answered in single-digit milliseconds.
///
/// The listener is deliberately empty: the subscription exists to keep the
/// chain active, not to observe it.
void _activateService(WidgetRef ref, ProviderListenable<Object?> provider) {
  ref.listenManual(provider, (previous, next) {});
}

class _MainWidget extends HookConsumerWidget {
  const _MainWidget();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keep the sandbox capture controller alive for the lifetime of the app
    // so it can react to pigeon events even when no UI subscribes to it.
    ref.watch(sandboxCaptureControllerProvider);
    // Keep proxy/Tor log subscriptions active from app start so startup
    // messages reach the ring buffer before the browser view (or logs
    // screen) mounts and would otherwise drop them.
    ref.watch(singboxProxyLogsProvider);
    // Apply the configured display refresh rate from app start and keep it in
    // sync with the setting (Flutter defaults to 60Hz otherwise).
    ref.watch(displayModeApplierProvider);
    // Watch the proxy log level so changing it restarts a running runtime;
    // sing-box only reads `log.level` from the config it is started with.
    ref.watch(proxyLogLevelApplierProvider);

    final rootKey = ref.watch(appStateKeyProvider);

    final pauseTime = useRef<DateTime?>(null);
    useOnAppLifecycleStateChange((previous, current) async {
      switch (current) {
        case AppLifecycleState.resumed:
          if (pauseTime.value != null &&
              DateTime.now().difference(pauseTime.value!) >
                  const Duration(minutes: 30)) {
            final routerConfig = ref
                .read(routerProvider)
                .value
                ?.routerDelegate
                .currentConfiguration;

            //Rebuild widget tree after long time of inactivity
            ref.read(appStateKeyProvider.notifier).reset();

            //Wait for the new router to start
            await Future.delayed(
              const Duration(milliseconds: 250),
            ).whenComplete(() {
              routerConfig.mapNotNull(
                (routerConfig) =>
                    ref.read(routerProvider).value?.restore(routerConfig),
              );
            });

            logger.i('UI reset');
          }
          pauseTime.value = null;
        case AppLifecycleState.detached:
        case AppLifecycleState.inactive:
        case AppLifecycleState.hidden:
        case AppLifecycleState.paused:
          pauseTime.value ??= DateTime.now();
      }
    });

    final themeMode = ref.watch(
      generalSettingsWithDefaultsProvider.select((value) => value.themeMode),
    );
    final appLocale = ref.watch(effectiveAppLocaleProvider);
    final uiScaleFactor = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (value) => value.uiScaleFactor,
      ),
    );
    final disableAnimations = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (value) => value.disableAnimations,
      ),
    );
    final showModalBarrier = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (value) => value.showModalBarrier,
      ),
    );
    final pureBlack = ref.watch(
      generalSettingsWithDefaultsProvider.select((value) => value.pureBlack),
    );

    useOnInitialization(() async {
      // Starts the profile-local initialization work — intl symbols, package
      // info, the bundled bang import — so it runs alongside the engine bring-up
      // below instead of after it. `initialize()` further down awaits these same
      // futures, so the UI still mounts only once all of it is done; what changes
      // is that the two long stretches of a cold start overlap.
      ref.read(appInitializationServiceProvider.notifier).prewarm();

      // Claims this profile's pre-qualification secure records. Started here and
      // awaited before `initialize()` below, which is what gates the UI: it used
      // to live *inside* that call, so it completed before anything could read a
      // profile-scoped secret, and a proxy started in a window where it had not
      // would miss an unclaimed legacy credential. Overlapping the engine keeps
      // that guarantee without putting the secure-storage enumeration — which
      // decrypts every record — back on the critical path.
      //
      // `ignore()` because nothing listens until the await below, and the engine
      // bring-up sits in between; the migration swallows its own failures anyway.
      final secureStorageClaim = migrateSecureStorageForActiveProfile(
        ref.read(singboxProxyProfilesRepositoryProvider.notifier),
      )..ignore();

      // Independent of each other, and all three are needed before the engine
      // starts, so they run together rather than queueing: two database reads
      // and a platform round-trip.
      //
      // Started then awaited one by one, rather than through `.wait`: that
      // collects failures into a `ParallelWaitError`, so a settings read that
      // throws would be logged with a stack pointing at the join instead of at
      // the read. `ignore()` covers the gap between starting and awaiting, where
      // a rejection would otherwise be reported as unhandled.
      final countryCodes = CountryCodes.init()..ignore();
      final engineSettingsFuture =
          ref.read(engineSettingsRepositoryProvider.notifier).fetchSettings()
            ..ignore();
      final generalSettingsFuture =
          ref.read(generalSettingsRepositoryProvider.notifier).fetchSettings()
            ..ignore();

      // Every `persist()` provider built after this reads its saved state
      // synchronously, inside its first build, so its first frame is already
      // the saved one rather than the default it would snap away from (#665).
      // Joined here because it is one more small query beside two the engine
      // waits for anyway, and so that the providers built during the engine
      // bring-up below are already on the synchronous path.
      final riverpodStorage = ref.read(riverpodDatabaseStorageProvider);
      final persistedStatePreload = riverpodStorage is RiverpodStorage
          ? (riverpodStorage.preload()..ignore())
          : null;

      await countryCodes;
      var storedGeneralSettings = await generalSettingsFuture;
      // A profile that hid the container UI before visibility switches
      // existed keeps its strict containers and per-container app links
      // applying: shown again, before anything reads them. Reads the
      // containers only for such a profile, and runs at most once.
      try {
        if (await ref
            .read(legacyContainerOptionsProvider.notifier)
            .keepApplying(storedGeneralSettings)) {
          storedGeneralSettings = await ref
              .read(generalSettingsRepositoryProvider.notifier)
              .fetchSettings();
        }
      } catch (e, s) {
        logger.w(
          'Failed to keep legacy container options applying',
          error: e,
          stackTrace: s,
        );
      }

      // As they apply: what the engine starts with (add-on collection,
      // process options, content blocking, …) leaves out the settings of
      // hidden features, like everything that follows it at runtime.
      final generalSettings = storedGeneralSettings.effective();
      final engineSettings = (await engineSettingsFuture).effective(
        generalSettings.isFeatureShown,
      );

      try {
        await persistedStatePreload;
      } catch (e, s) {
        // Not fatal: reads keep going to the database, and the only cost is the
        // flash this is here to prevent.
        logger.w('Failed preloading persisted state', error: e, stackTrace: s);
      }

      final startupUBlockFilterListsPref =
          engineSettings.ublockFilterListSettings.enabled
          ? jsonEncode(
              engineSettings.ublockFilterListSettings.resolveFinalList(),
            )
          : null;
      final clearStartupUBlockFilterListsPref =
          !engineSettings.ublockFilterListSettings.enabled;

      // Push the hard exclude-from-history snapshot to native BEFORE the engine
      // starts — it records visits as soon as restored tabs load, so an excluded
      // ("incognito") container could otherwise leak to Places during the
      // startup window. Best-effort: on failure the keepAlive provider still
      // pushes once the databases are readable.
      Future<void> pushHistoryExclusions() async {
        try {
          final snapshot = await readHistoryExclusionSnapshot(
            ref.read(tabDatabaseProvider),
            ref.read(historyExclusionGenerationsProvider.notifier),
          );

          await GeckoEngineSettingsService().setHistoryExclusions(
            excludedTabIds: snapshot.excludedTabIds,
            knownTabIds: snapshot.knownTabIds,
            excludedContextIds: snapshot.excludedContextIds,
            excludedContainerIds: snapshot.excludedContainerIds,
            order: snapshot.order,
          );
        } catch (e, s) {
          logger.w(
            'Failed initial history-exclusion push at startup',
            error: e,
            stackTrace: s,
          );
        }
      }

      // Native's tab locks, before the engine starts as well: the session
      // restore brings back tabs that the engine must refuse to close (a
      // page's window.close(), an add-on's tabs.remove) before Dart has a say.
      // Trusted as it stands: the tabs are not restored yet. If this fails,
      // native keeps the set it persisted, which by the lock protocol holds
      // every lock the database does; the reconciliation after the restore
      // repairs the difference.
      Future<void> pushTabLocks() async {
        try {
          final lockedTabIds = await ref
              .read(tabDatabaseProvider)
              .tabDao
              .getLockedTabIds()
              .get();
          await GeckoTabLockService().bootstrapLockedTabs(lockedTabIds);
        } catch (e, s) {
          logger.w(
            'Failed initial tab-lock push at startup',
            error: e,
            stackTrace: s,
          );
        }
      }

      // Independent of each other; both land before the engine starts.
      await (pushHistoryExclusions(), pushTabLocks()).wait;

      // Keep that snapshot current for the rest of the session. Activated here,
      // at app scope, and never from a screen: the setting is edited from the
      // container editor and the tab set changes from everywhere, so a
      // replication tied to the browser view would stop pushing whenever that
      // view is gone — leaking visits after the toggle is enabled, or suppressing
      // them after it is disabled. keepAlive, so this single activation holds for
      // the whole session.
      ref.listenManual(
        fireImmediately: true,
        historyExclusionReplicationProvider,
        (previous, next) {},
        onError: (error, stackTrace) {
          logger.e(
            'Error listening to historyExclusionReplicationProvider',
            error: error,
            stackTrace: stackTrace,
          );
        },
      );

      // Automatic tab sleep's policy, kept current for the session. Native
      // keeps it process-wide, so it may land before the components exist.
      ref.listenManual(
        fireImmediately: true,
        tabSleepPolicyReplicationProvider,
        (previous, next) {},
        onError: (error, stackTrace) {
          logger.e(
            'Error listening to tabSleepPolicyReplicationProvider',
            error: error,
            stackTrace: stackTrace,
          );
        },
      );

      // The clears of container storage Gecko still runs in this process,
      // which a Dart run this one replaced may have started: held by the
      // membership gate as this run's own are, and opens, moves, restores and
      // notification taps into that storage wait until they are known.
      // Native answers only once `initialize()` below has set up its API:
      // asked before, the read fails and the waits sit out a retry (S4).
      final browserData = ref.read(browserDataServiceProvider.notifier);
      final browserInitialized = Completer<void>();
      ref
          .read(containerMembershipGateProvider.notifier)
          .recoverClears(
            browserData.unsettledClears,
            settled: (contextId) => browserData.untilClearsSettled([contextId]),
            readable: browserInitialized.future,
          );

      // Container freeze: seeds the membership gate from native's registry,
      // reconciles the registry with tab.db once the engine is up, and
      // answers the frozen placeholders' Resume buttons. App scope, like the
      // replications above, so it works whatever screen is up.
      ref.listenManual(
        fireImmediately: true,
        containerFreezeServiceProvider,
        (previous, next) {},
        onError: (error, stackTrace) {
          logger.e(
            'Error listening to containerFreezeServiceProvider',
            error: error,
            stackTrace: stackTrace,
          );
        },
      );

      // Web-notification taps: native parks a tap and opens the app, this
      // hands it to Gecko once the engine is up and the route is ready (E12).
      // App scope so a tap is answered whatever screen is up.
      ref.listenManual(
        fireImmediately: true,
        webNotificationClickServiceProvider,
        (previous, next) {},
        onError: (error, stackTrace) {
          logger.e(
            'Error listening to webNotificationClickServiceProvider',
            error: error,
            stackTrace: stackTrace,
          );
        },
      );

      // Register the visit→container recorder BEFORE the engine starts. It only
      // installs a Dart-side GeckoHistoryEvents handler (no native dependency),
      // while native visit events can already fire as restored tabs load during
      // initialize — Pigeon FlutterApi messages aren't buffered, so a recorder
      // registered afterwards would silently drop those early visits' container
      // relations.
      _activateService(ref, visitContainerRecorderProvider);

      // Start assembling the container routing snapshot BEFORE the engine, so
      // the push is already queued when the proxy extension comes up. The
      // extension blocks every request until it has one, so the sooner this is
      // installed the shorter the window in which protected containers cannot
      // load — and it is a barrier, never a leak, if it is late.
      _activateService(ref, proxySettingsReplicationProvider);

      // The app-link policy's twin of the routing push, from the same point
      // and for the same reason: native judges an isolated tab's links by
      // the policy it holds, and hands nothing off from a context that policy
      // does not name. Not from the browser view, which a start onto the home
      // surface, or a headless launch, never mounts.
      _activateService(ref, appLinkPolicyReplicationProvider);

      // What the proxy screens say about a connection beyond on or off: the
      // evidence has to be collected from the first failed load, not from when
      // a screen first shows it, and both clear their state through listeners
      // that a provider only ever `read` never receives.
      _activateService(ref, proxyTrafficHealthProvider);
      _activateService(ref, singboxStartRetriesProvider);

      // Same reason, for sync: registering the GeckoSyncStateEvents handler is what
      // makes the account state pushed during `accountManager.start()` reachable.
      // That push is the only thing that corrects the sync UI when the first read
      // of the account happens before the manager has finished restoring it, and it
      // used to be registered lazily — the first time a widget watched
      // syncRepositoryProvider — by which point the event was long gone and a
      // signed-in profile kept rendering as signed out until the next real auth
      // change. The repository picks the state up from the BehaviorSubject whenever
      // it does build.
      _activateService(ref, geckoSyncStateServiceProvider);

      // What the browser's first frame draws from, loaded before it mounts:
      // otherwise each one paints its default and then the saved state (#665) —
      // the stock toolbar buttons, the gestures toggle in the wrong state.
      // Activated, not just read: a read takes no listener. Started here, just
      // before the engine bring-up, because none of it needs the engine and
      // that is the longest wait left to hide it behind; not with the settings
      // reads above, so the engine does not wait on it for the database.
      for (final location in ToolbarConfigLocation.values) {
        _activateService(ref, toolbarButtonConfigsProvider(location));
      }
      _activateService(ref, gestureSettingsRepositoryProvider);
      final engineFreeFirstFrameState = Future.wait([
        for (final location in ToolbarConfigLocation.values)
          ref.read(toolbarButtonConfigsProvider(location).future),
        ref.read(gestureSettingsRepositoryProvider.future),
      ])..ignore();

      // Logged because it is the last long step of a cold start, and the one a
      // headless bootstrap waits on: a launch that never reaches full components
      // needs this line to say whether the app half got here and stalled, or
      // never got here at all.
      logger.i('Initializing the Gecko browser service');

      try {
        await GeckoBrowserService().initialize(
          filesystem.relativeProfilePath,
          kDebugMode ? LogLevel.debug : LogLevel.warn,
          engineSettings.contentBlocking,
          engineSettings.addonCollection,
          generalSettings.syncServerOverride,
          generalSettings.syncTokenServerOverride,
          engineSettings,
          startupUBlockFilterListsPref,
          clearStartupUBlockFilterListsPref,
        );
      } on PlatformException catch (e, s) {
        logger.e(
          'Platform exception during Gecko initialization',
          error: e,
          stackTrace: s,
        );
        rethrow;
      } catch (e, s) {
        logger.e(
          'Failed to initialize Gecko browser service',
          error: e,
          stackTrace: s,
        );
        rethrow;
      } finally {
        // Failed too: the read then fails and is asked again, as before.
        browserInitialized.complete();
      }

      // Takes the launch backlog from the host, and claims what the broker held
      // while the profile picker was up, now rather than when the intent
      // consumers are built after `initialize()`: whether the app was started
      // for a link has to be known before the router mounts, or the home surface
      // paints first (#612). Nothing is delivered early — the bus holds every
      // intent until `brokeredIntentDelivery` starts delivery and delivers the
      // broker's claim, as it always has.
      //
      // Not before the engine, though both would be answered sooner. The host
      // keeps a copy of what it hands over until delivery confirms it, and puts
      // it back if this isolate goes first; but the broker's claim keeps its
      // launches from any other engine until the `finally` below gives them
      // back, or for the claim's full minute if nothing gets to run that. Past
      // the engine bring-up, the stretch in which that can happen is short.
      _activateService(ref, intentBusProvider);
      final startupBacklog = ref.read(intentReceiverProvider).pendingIntents
        ..ignore();
      final brokeredLaunches =
          ref
              .read(brokeredLaunchClaimProvider.notifier)
              .claim()
              .then(
                (launches) => [for (final launch in launches) launch.intent],
              )
            ..ignore();

      // Mirror the startup uBO pref into the fixator so later pref changes are
      // still observed and enforced after native startup initialization.
      try {
        await syncUBlockFilterLists(
          ref.read(preferenceFixatorProvider.notifier),
          engineSettings,
        );
      } catch (e, s) {
        logger.w(
          'Failed to sync uBlock filter list pref at startup',
          error: e,
          stackTrace: s,
        );
      }

      // Everything that talks to the engine or to native belongs here, not to
      // the browser view. That widget is only mounted on the browser route, and
      // the default start lands on the home surface with no tab — so services
      // activated from there did not run at all until the user opened a tab.
      // Prefs stayed unenforced, the settings.json baseline unapplied, and the
      // extension action state unread.
      //
      // Order matters: the fixator has to exist before engine settings
      // replication registers pref overrides with it, and the uBO sync above
      // has to keep running first for the same reason.
      _activateService(ref, preferenceFixatorProvider);
      _activateService(ref, engineSettingsReplicationServiceProvider);
      _activateService(
        ref,
        webExtensionsStateProvider(WebExtensionActionType.browser),
      );
      _activateService(
        ref,
        webExtensionsStateProvider(WebExtensionActionType.page),
      );

      // Replicates the intent policy the native `IntentReceiverActivity` reads
      // to reject intents without launching Flutter. Left to the browser view
      // it stayed stale for any run that never showed it.
      _activateService(ref, nativeIntentGatekeeperReplicatorProvider);

      _activateService(ref, cacheRepositoryProvider);
      // Arms the "search history limit was reduced" listener; a reduction made
      // while the browser view was gone used to be missed entirely.
      _activateService(ref, searchHistoryCleanupServiceProvider);

      // Both answered long ago in practice: they were asked for right after the
      // engine came up. Bounded anyway, since a source that does not answer
      // only goes uncovered — which is how every start looked before. Waited
      // on alongside the first-frame preload below rather than after it, so a
      // slow start pays one bound, not both.
      final startupLaunchesRead = Future.wait([
        for (final launches in [startupBacklog, brokeredLaunches])
          launches.timeout(const Duration(seconds: 1)).catchError((
            Object e,
            StackTrace s,
          ) {
            logger.w(
              'Failed reading startup launches',
              error: e,
              stackTrace: s,
            );
            return const <sir.Intent>[];
          }),
      ]);

      // The rest of the first frame's state: the brand header and profile
      // wallpaper over a container's own (#665). After the engine, unlike the
      // part started before it, because the selected container follows the
      // selected tab, and that comes from the engine. Activated for the same
      // reason, and also because the auto-disposed container data would be
      // gone again before the first frame.
      _activateService(ref, selectedContainerDataProvider);

      try {
        await Future.wait([
          engineFreeFirstFrameState,
          ref.read(selectedContainerDataProvider.future),
        ])
        // Cosmetic, so it never holds the UI back for long: past this the
        // first frame shows defaults, as it always did.
        .timeout(const Duration(seconds: 2));
      } catch (e, s) {
        logger.w(
          'Failed preloading first-frame state',
          error: e,
          stackTrace: s,
        );
      }

      // Raised before the router mounts, so the spinner stays up until the
      // launch's tab is selected instead of handing over to the home surface.
      _activateService(ref, startupLaunchCoverProvider);
      final startupLaunches = await startupLaunchesRead;
      // The launches are another app's data, read synchronously from here:
      // nothing in deciding the cover may stop the app from starting.
      try {
        ref
            .read(startupLaunchCoverProvider.notifier)
            .raiseFor(startupLaunches.expand((l) => l).where(isOpenableLaunch));
      } catch (e, s) {
        logger.w('Failed raising the startup cover', error: e, stackTrace: s);
      }

      try {
        // Before `initialize()`, because that is what flips `initialized: true`
        // and lets the router mount.
        await secureStorageClaim;

        await ref.read(appInitializationServiceProvider.notifier).initialize();

        Future<void> preloadUrlCleanerCatalog() async {
          if (!generalSettings.urlCleanerEnabled) {
            return;
          }

          try {
            await ref.read(urlCleanerCatalogServiceProvider.future);
          } catch (e, s) {
            logger.w(
              'Failed preloading URL cleaner catalog',
              error: e,
              stackTrace: s,
            );
          }
        }

        unawaited(preloadUrlCleanerCatalog());

        // Wire settings → local_index_setting (tab.db) so the trigger gate
        // is in sync from the moment tabs start writing.
        _activateService(ref, localIndexSettingsSyncProvider);

        // Cold-start prune of the local search index — drops rows the engine
        // has forgotten (Places retention, user-initiated clears). Cheap and
        // background; failures are logged and ignored.
        unawaited(ref.read(localIndexPrunerProvider.notifier).prune());

        // Onboarding steps that reach outside the settings (installing
        // uBlock Origin) and did not finish: retried until they do, and
        // reported by the browser screen when they fail. Only the onboarding
        // commit ever schedules one.
        unawaited(ref.read(setupStepRunnerProvider.notifier).resume());

        // The secure-storage claim the account handler depends on completed
        // above, before the UI was allowed to mount.

        // Activate account callback deep link handler
        _activateService(ref, accountCallbackHandlerProvider);

        // Listen for "restart into the shortcut's profile" from the native
        // mismatch dialog. Only this isolate can shut the profile down cleanly.
        _activateService(ref, profileRestartRequestHandlerProvider);

        // Taps on the media notification, for the tab playing (#738).
        _activateService(ref, mediaTabSwitchControllerProvider);

        // Every consumer of `allIntents` has to exist before the intent bus starts
        // delivery and the broker is drained. The account-callback,
        // restart-request and media-tab consumers are alive from the reads
        // above; these two are otherwise built by the browser widget, far too
        // late.
        _activateService(ref, sharingIntentStreamProvider);
        _activateService(ref, appWidgetLaunchStreamProvider);
        await ref.read(brokeredIntentDeliveryProvider.future);
      } finally {
        // In a `finally`, and reached whatever happened above: what this
        // resolves is not just "start the autostart connections" but "startup
        // has decided which connections it starts by itself", and until that
        // lands every relation without a live endpoint is published as still
        // coming up. An exception on the way here would leave that answer in
        // force for the life of the process — every request for such a relation
        // held for the extension's full budget before failing, and every
        // headless launch told its route is starting when nothing is starting
        // it. The failure still propagates; it just no longer takes this with
        // it.
        //
        // The connections it brings up reach Gecko through the routing
        // snapshot mounted above, and the run is left unawaited so a slow Tor
        // bootstrap can't stall startup — tabs that need one of them wait on
        // the pending start instead of prompting, and stay blocked until it
        // resolves.
        unawaited(ref.read(proxyAutostartServiceProvider.notifier).run());

        // The other half of the same answer, and in the same `finally` for the
        // same reason: a Custom Tab or PWA can be waiting right now for a proxy
        // only this isolate can start, and until this has asked, every relation
        // without a live endpoint is published as still coming up. It does not
        // terminate — it keeps answering launches for the life of the isolate.
        unawaited(ref.read(proxyDemandServiceProvider.notifier).run());

        // What startup claimed from the broker and never got to deliver goes
        // back: left claimed, it would be kept from every other engine for the
        // claim's full minute. Nothing to do once delivery has taken it.
        unawaited(ref.read(brokeredLaunchClaimProvider.notifier).abandon());
      }

      if (!kDebugMode) {
        await BackgroundFetch.configure(
          BackgroundFetchConfig(
            minimumFetchInterval: 15,
            enableHeadless: true,
            stopOnTerminate: false,
            requiredNetworkType: NetworkType.ANY,
            startOnBoot: true,
          ),
          (String taskId) async {
            try {
              await ref
                  .read(fetchArticlesControllerProvider.notifier)
                  .fetchAllArticles();

              logger.i('Fetched articles in foreground');
            } catch (e, s) {
              logger.e('Failed fetching articles', error: e, stackTrace: s);
            } finally {
              await BackgroundFetch.finish(taskId);
            }
          },
        );
      }
    });

    final corePaletteSnapshot = useFuture(
      useMemoized(() => DynamicColorPlugin.getCorePalette()),
    );

    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) {
        ColorScheme lightColorScheme;
        ColorScheme darkColorScheme;

        if (lightDynamic != null && darkDynamic != null) {
          final corePalette = corePaletteSnapshot.data;

          // On Android S+ devices, use the provided dynamic color scheme.
          // (Recommended) Harmonize the dynamic color scheme' built-in semantic colors.
          final harmonizedLight = lightDynamic.harmonized();
          final harmonizedDark = darkDynamic.harmonized();

          // Workaround for https://github.com/material-foundation/flutter-packages/issues/649
          // dynamic_color package returns broken surfaceContainer* colors.
          // Fix them using the neutral tonal palette from CorePalette.
          if (corePalette != null) {
            lightColorScheme = _hasBrokenSurfaceContainerColors(harmonizedLight)
                ? _fixSurfaceContainerColors(
                    harmonizedLight,
                    corePalette.neutral,
                    Brightness.light,
                  )
                : harmonizedLight;
            darkColorScheme = _hasBrokenSurfaceContainerColors(harmonizedDark)
                ? _fixSurfaceContainerColors(
                    harmonizedDark,
                    corePalette.neutral,
                    Brightness.dark,
                  )
                : harmonizedDark;
          } else {
            lightColorScheme = harmonizedLight;
            darkColorScheme = harmonizedDark;
          }
        } else {
          // Otherwise, use fallback schemes.
          lightColorScheme = ColorScheme.fromSeed(
            seedColor: ref.read(lightSeedColorFallbackProvider),
          );
          darkColorScheme = ColorScheme.fromSeed(
            seedColor: ref.read(darkSeedColorFallbackProvider),
            brightness: Brightness.dark,
          );
        }

        if (pureBlack) {
          darkColorScheme = _applyPureBlackSurfaces(darkColorScheme);
        }

        return MainApp(
          key: rootKey,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: lightColorScheme,
            pageTransitionsTheme: disableAnimations
                ? _noAnimationPageTransitionsTheme
                : const NavigationBarProtectedPageTransitionsTheme(),
            dialogTheme: DialogThemeData(
              barrierColor: showModalBarrier
                  ? _modalBarrierColor
                  : Colors.transparent,
              // Material specifies a maximum dialog width but Flutter does not
              // apply one, so a dialog with long content stretches to fill a
              // tablet or desktop window. Unconditional because it cannot bind
              // on a phone: the dialog's own inset padding already leaves less
              // than this.
              constraints: const BoxConstraints(maxWidth: ContentWidth.dialog),
            ),
            bottomSheetTheme: BottomSheetThemeData(
              modalBarrierColor: showModalBarrier
                  ? _modalBarrierColor
                  : Colors.transparent,
            ),
            popupMenuTheme: _popupMenuTheme,
            menuTheme: _menuTheme,
            extensions: const <ThemeExtension<dynamic>>[AppColors.light],
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorScheme: darkColorScheme,
            pageTransitionsTheme: disableAnimations
                ? _noAnimationPageTransitionsTheme
                : const NavigationBarProtectedPageTransitionsTheme(),
            dialogTheme: DialogThemeData(
              barrierColor: showModalBarrier
                  ? _modalBarrierColor
                  : Colors.transparent,
              // Material specifies a maximum dialog width but Flutter does not
              // apply one, so a dialog with long content stretches to fill a
              // tablet or desktop window. Unconditional because it cannot bind
              // on a phone: the dialog's own inset padding already leaves less
              // than this.
              constraints: const BoxConstraints(maxWidth: ContentWidth.dialog),
            ),
            bottomSheetTheme: BottomSheetThemeData(
              modalBarrierColor: showModalBarrier
                  ? _modalBarrierColor
                  : Colors.transparent,
            ),
            popupMenuTheme: _popupMenuTheme,
            menuTheme: _menuTheme,
            extensions: <ThemeExtension<dynamic>>[
              if (pureBlack) AppColors.darkOled else AppColors.dark,
            ],
          ),
          themeMode: themeMode,
          locale: appLocale,
          uiScaleFactor: uiScaleFactor,
          disableAnimations: disableAnimations,
        );
      },
    );
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  FlutterError.onError = (e) {
    logger.e(e.toString(), error: e.exception, stackTrace: e.stack);
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    logger.e('Unhandled Error', error: error, stackTrace: stack);
    return true;
  };

  // Started, not awaited: nothing before the first frame uses it. See
  // `ensureRustLibInitialized`.
  unawaited(ensureRustLibInitialized());

  if (kDebugMode) {
    final serviceProtocolInfo = await Service.getInfo();
    logger.d('VM: ${serviceProtocolInfo.serverUri}');
  }

  //Ensure everything is ready
  await Future.delayed(Duration.zero);

  GeckoLoggingService.setUp((level, message) {
    logger.log(switch (level) {
      LogLevel.debug => Level.debug,
      LogLevel.info => Level.info,
      LogLevel.warn => Level.warning,
      LogLevel.error => Level.error,
    }, message);
  });

  // Before the profile is resolved: a Custom Tab or PWA window that started
  // this engine to check a password asks as soon as Dart runs, and is told to
  // ask again until a profile is active.
  ProfileLockFlutterApi.setUp(ExternalWindowPasswordCheck());

  // Before anything is drawn: a cover an earlier engine left on the window
  // would hide this engine's startup screens.
  unawaited(resetBrowserLockCoverForNewEngine());

  await HomeWidget.setAppGroupId('weblibre');

  // The host is the root, not the app. Nothing below it may exist before the
  // native arbiter has committed a profile and `filesystem.activate()` has bound
  // it: a `ProviderScope` opens databases, and the background-fetch headless task
  // would let a second isolate open the same ones from outside the decision.
  // ignore: riverpod_lint/missing_provider_scope
  runApp(
    StartupPhaseHost(
      onActivated: () async {
        if (!kDebugMode) {
          await BackgroundFetch.registerHeadlessTask(backgroundFetch);
        }
      },
      appBuilder: (context) => const ProviderScope(
        observers: [ErrorObserver()],
        child: _MainWidget(),
      ),
    ),
  );
}

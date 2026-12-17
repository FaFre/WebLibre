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

import 'package:collection/collection.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:riverpod/riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/features/geckoview/domain/providers/desktop_mode.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/browser_addon.dart';
import 'package:weblibre/features/geckoview/features/preferences/data/repositories/preference_observer.dart';
import 'package:weblibre/features/geckoview/features/preferences/data/repositories/preference_settings.dart';
import 'package:weblibre/features/user/data/models/engine_settings.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/engine_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';

part 'engine_settings_replication.g.dart';

const _safeBrowsingMalwarePref = 'browser.safebrowsing.malware.enabled';
const _safeBrowsingPhishingPref = 'browser.safebrowsing.phishing.enabled';
const ublockFilterListsPref = 'browser.weblibre.uBO.filterLists';

/// Checks if any Custom ETP setting changed between two EngineSettings instances.
bool _customEtpSettingsChanged(
  GeckoEngineSettings? previous,
  GeckoEngineSettings current,
) {
  if (previous == null) return true;
  return previous.blockCookies != current.blockCookies ||
      previous.customCookiePolicy != current.customCookiePolicy ||
      previous.blockTrackingContent != current.blockTrackingContent ||
      previous.trackingContentScope != current.trackingContentScope ||
      previous.blockCryptominers != current.blockCryptominers ||
      previous.blockFingerprinters != current.blockFingerprinters ||
      previous.blockRedirectTrackers != current.blockRedirectTrackers ||
      previous.blockSuspectedFingerprinters !=
          current.blockSuspectedFingerprinters ||
      previous.suspectedFingerprintersScope !=
          current.suspectedFingerprintersScope ||
      previous.allowListBaseline != current.allowListBaseline ||
      previous.allowListConvenience != current.allowListConvenience ||
      previous.blockAdsAnalyticsSocialTrackers !=
          current.blockAdsAnalyticsSocialTrackers;
}

Future<void> syncUBlockFilterLists(
  PreferenceFixator fixator,
  EngineSettings settings,
) async {
  if (!settings.ublockFilterListSettings.enabled) {
    await fixator.unregister(ublockFilterListsPref);
    await GeckoPrefService().resetPrefs([ublockFilterListsPref]);
    return;
  }

  await fixator.register(
    ublockFilterListsPref,
    jsonEncode(settings.ublockFilterListSettings.resolveFinalList()),
  );
}

@Riverpod(keepAlive: true)
class EngineSettingsReplicationService
    extends _$EngineSettingsReplicationService {
  final _service = GeckoEngineSettingsService();
  final _downloadsService = GeckoDownloadsService();

  @override
  void build() {
    var initialSettingsSent = false;

    ref.listen(
      fireImmediately: true,
      generalSettingsWithDefaultsProvider.select(
        (settings) => settings.themeMode,
      ),
      (previous, next) async {
        final theme = switch (next) {
          ThemeMode.system => ColorScheme.system,
          ThemeMode.light => ColorScheme.light,
          ThemeMode.dark => ColorScheme.dark,
        };

        await _service.preferredColorScheme(theme);
      },
      onError: (error, stackTrace) {
        logger.e(
          'Error listening to generalSettingsRepositoryProvider',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );

    ref.listen(
      fireImmediately: true,
      generalSettingsWithDefaultsProvider.select(
        (settings) => settings.pureBlack,
      ),
      (previous, next) async {
        await _service.setReaderViewPureBlack(next);
      },
      onError: (error, stackTrace) {
        logger.e(
          'Error listening to pureBlack',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );

    ref.listen(
      fireImmediately: true,
      generalSettingsWithDefaultsProvider.select(
        (settings) => settings.screenshotProtectionEnabled,
      ),
      (previous, next) async {
        await _service.setScreenshotProtectionEnabled(next);
      },
      onError: (error, stackTrace) {
        logger.e(
          'Error listening to screenshotProtectionEnabled',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );

    ref.listen(
      fireImmediately: true,
      generalSettingsWithDefaultsProvider.select(
        (settings) => settings.allowPrivateTabScreenshots,
      ),
      (previous, next) async {
        await _service.setAllowPrivateTabScreenshots(next);
      },
      onError: (error, stackTrace) {
        logger.e(
          'Error listening to allowPrivateTabScreenshots',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );

    ref.listen(
      fireImmediately: true,
      generalSettingsWithDefaultsProvider.select(
        (settings) => (
          enabled: settings.pullToRefreshEnabled,
          triggerDistanceDp: settings.pullToRefreshTriggerDistance.clamp(
            minPullToRefreshTriggerDistance,
            maxPullToRefreshTriggerDistance,
          ),
        ),
      ),
      (previous, next) async {
        await _service.setPullToRefreshSettings(
          enabled: next.enabled,
          triggerDistanceDp: next.triggerDistanceDp,
        );
      },
      onError: (error, stackTrace) {
        logger.e(
          'Error listening to pull-to-refresh settings',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );

    // The UI language, for Custom Tab and PWA windows: native resources
    // follow the system language unless told otherwise. The resolved one, so
    // a window shows what the browser shows; null follows the system.
    ref.listen(
      fireImmediately: true,
      effectiveAppLocaleProvider,
      (previous, next) async {
        await _service.setAppLocale(next?.toLanguageTag());
      },
      onError: (error, stackTrace) {
        logger.e(
          'Error listening to effectiveAppLocale',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );

    // Native code stores it per profile, so a Custom Tab or web app started
    // before Dart reads the last value; pushed on every start, since a
    // profile that has not committed yet drops the write.
    ref.listen(
      fireImmediately: true,
      generalSettingsWithDefaultsProvider.select(
        (settings) => settings.uploadMetadataReview,
      ),
      (previous, next) async {
        await _service.setUploadMetadataReviewMode(next);
      },
      onError: (error, stackTrace) {
        logger.e(
          'Error listening to uploadMetadataReview',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );

    ref.listen(
      fireImmediately: true,
      generalSettingsWithDefaultsProvider.select(
        (settings) => settings.useExternalDownloadManager,
      ),
      (previous, next) async {
        await _service.setUseExternalDownloadManager(next);
      },
      onError: (error, stackTrace) {
        logger.e(
          'Error listening to useExternalDownloadManager',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );

    // Native resolves the download folder on its own — the download service and
    // the Custom Tab / PWA activity have no engine to ask — so the choice is
    // pushed rather than fetched, and pushed on every start: the native copy is
    // profile-scoped and a profile that has not committed yet drops the write.
    ref.listen(
      fireImmediately: true,
      generalSettingsWithDefaultsProvider.select(
        (settings) => settings.downloadDirectoryUri,
      ),
      (previous, next) async {
        await _downloadsService.setDownloadDirectory(next);
      },
      onError: (error, stackTrace) {
        logger.e(
          'Error listening to downloadDirectoryUri',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );

    ref.listen(
      fireImmediately: true,
      generalSettingsWithDefaultsProvider.select(
        (settings) => settings.globalDesktopMode,
      ),
      (previous, next) async {
        // Only an actual toggle (not the initial startup fire) should rewrite
        // existing tabs; the initial fire just sets the default for new tabs.
        final isUserToggle = previous != null;

        await _service.setGlobalDesktopMode(
          next,
          applyToExistingTabs: isUserToggle,
        );

        if (isUserToggle) {
          // The native side applied the new value to all existing tabs.
          // Invalidate the per-tab desktop-mode notifiers so their menu
          // checkboxes re-seed and reflect it.
          ref.invalidate(desktopModeProvider);
        }
      },
      onError: (error, stackTrace) {
        logger.e(
          'Error listening to globalDesktopMode',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );

    // A Custom Tab, web app or push can start the engine without Dart, and
    // Gecko does not keep these settings itself: native stores them per profile.
    ref.listen(
      fireImmediately: true,
      loadedEngineSettingsProvider,
      (previous, settings) async {
        if (settings != null) {
          await _service.storeSettingsForStart(settings);
        }
      },
      onError: (error, stackTrace) {
        logger.e(
          'Error listening to loadedEngineSettingsProvider for the next start',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );

    ref.listen(
      fireImmediately: true,
      // The settings as they apply: a hidden feature's settings reach the
      // engine at their hidden values, and the stored ones again once it is
      // shown. Null until both settings partitions have loaded.
      loadedEngineSettingsProvider,
      (previous, settings) async {
        if (settings != null) {
          if (initialSettingsSent && previous != null) {
            if (previous.javascriptEnabled != settings.javascriptEnabled) {
              await _service.javascriptEnabled(settings.javascriptEnabled);
            }
            // Check if tracking protection policy mode changed OR any custom ETP setting changed
            final policyModeChanged =
                previous.trackingProtectionPolicy !=
                settings.trackingProtectionPolicy;
            final customSettingsChanged =
                settings.trackingProtectionPolicy ==
                    TrackingProtectionPolicy.custom &&
                _customEtpSettingsChanged(previous, settings);

            if (policyModeChanged || customSettingsChanged) {
              // Always send full custom settings when in CUSTOM mode
              if (settings.trackingProtectionPolicy ==
                  TrackingProtectionPolicy.custom) {
                await _service.customTrackingProtectionPolicy(
                  trackingProtectionPolicy: settings.trackingProtectionPolicy,
                  contentBlocking: settings.contentBlocking,
                  blockCookies: settings.blockCookies,
                  customCookiePolicy: settings.customCookiePolicy,
                  blockTrackingContent: settings.blockTrackingContent,
                  trackingContentScope: settings.trackingContentScope,
                  blockCryptominers: settings.blockCryptominers,
                  blockFingerprinters: settings.blockFingerprinters,
                  blockRedirectTrackers: settings.blockRedirectTrackers,
                  blockSuspectedFingerprinters:
                      settings.blockSuspectedFingerprinters,
                  suspectedFingerprintersScope:
                      settings.suspectedFingerprintersScope,
                  allowListBaseline: settings.allowListBaseline,
                  allowListConvenience: settings.allowListConvenience,
                  blockAdsAnalyticsSocialTrackers:
                      settings.blockAdsAnalyticsSocialTrackers,
                );
              } else {
                await _service.trackingProtectionPolicy(
                  settings.trackingProtectionPolicy,
                  contentBlocking: settings.contentBlocking,
                );
              }
            }
            if (previous.httpsOnlyMode != settings.httpsOnlyMode) {
              await _service.httpsOnlyMode(settings.httpsOnlyMode);
            }
            if (previous.globalPrivacyControlEnabled !=
                settings.globalPrivacyControlEnabled) {
              await _service.globalPrivacyControlEnabled(
                settings.globalPrivacyControlEnabled,
              );
            }
            if (previous.userAgent != settings.userAgent) {
              // An empty string clears the override natively, where null
              // would leave the old one in place. Tabs already open keep
              // theirs until the app restarts.
              await _service.userAgent(settings.userAgent ?? '');
            }
            if (previous.enterpriseRootsEnabled !=
                settings.enterpriseRootsEnabled) {
              await _service.enterpriseRootsEnabled(
                settings.enterpriseRootsEnabled,
              );
            }
            // Note: preferredColorScheme is intentionally NOT replicated from the
            // engine settings here. The app theme (generalSettings.themeMode) is the
            // sole source of truth for the color scheme; see the themeMode listener
            // above. EngineSettings.preferredColorScheme is always null, so the
            // full push in setDefaultSettings below leaves the theme alone
            // (issues #436, #657).
            if (previous.contentBlocking != settings.contentBlocking) {
              await _service.contentBlocking(settings.contentBlocking);
            }
            if (previous.dohSettings != settings.dohSettings) {
              await _service.dohSettings(settings.dohSettings);
            }
            if (previous.fingerprintingProtectionOverrides !=
                settings.fingerprintingProtectionOverrides) {
              await _service.fingerprintingProtectionOverrides(
                settings.fingerprintingProtectionOverrides,
              );
            }
            if (previous.enablePdfJs != settings.enablePdfJs) {
              await ref
                  .read(preferenceFixatorProvider.notifier)
                  .register('pdfjs.disabled', !settings.enablePdfJs);
            }
            if (previous.safeBrowsingMalwareEnabled !=
                settings.safeBrowsingMalwareEnabled) {
              await ref
                  .read(preferenceFixatorProvider.notifier)
                  .register(
                    _safeBrowsingMalwarePref,
                    settings.safeBrowsingMalwareEnabled,
                  );
            }
            if (previous.safeBrowsingPhishingEnabled !=
                settings.safeBrowsingPhishingEnabled) {
              await ref
                  .read(preferenceFixatorProvider.notifier)
                  .register(
                    _safeBrowsingPhishingPref,
                    settings.safeBrowsingPhishingEnabled,
                  );
            }
            if (!const DeepCollectionEquality.unordered().equals(
              previous.locales,
              settings.locales,
            )) {
              await ref
                  .read(preferenceFixatorProvider.notifier)
                  .register(
                    'intl.accept_languages',
                    settings.locales.join(','),
                  );
            }
            // Web Content Settings
            if (previous.webFontsEnabled != settings.webFontsEnabled) {
              await _service.webFontsEnabled(settings.webFontsEnabled);
            }
            if (previous.automaticFontSizeAdjustment !=
                settings.automaticFontSizeAdjustment) {
              await _service.automaticFontSizeAdjustment(
                settings.automaticFontSizeAdjustment,
              );
            }
            if (previous.fontSizeFactor != settings.fontSizeFactor) {
              await _service.fontSizeFactor(settings.fontSizeFactor);
            }
            if (previous.fontInflationEnabled !=
                settings.fontInflationEnabled) {
              await _service.fontInflationEnabled(
                settings.fontInflationEnabled,
              );
            }
            if (previous.inputAutoZoomEnabled !=
                settings.inputAutoZoomEnabled) {
              await _service.inputAutoZoomEnabled(
                settings.inputAutoZoomEnabled,
              );
            }
            if (previous.forceUserScalableContent !=
                settings.forceUserScalableContent) {
              await _service.forceUserScalableContent(
                settings.forceUserScalableContent,
              );
            }
            // LNA Settings
            if (previous.lnaBlocking != settings.lnaBlocking) {
              await _service.lnaBlocking(settings.lnaBlocking);
            }
            if (previous.lnaBlockTrackers != settings.lnaBlockTrackers) {
              await _service.lnaBlockTrackers(settings.lnaBlockTrackers);
            }
            if (previous.lnaEnabled != settings.lnaEnabled) {
              await _service.lnaEnabled(settings.lnaEnabled);
            }
            if (previous.ublockFilterListSettings !=
                settings.ublockFilterListSettings) {
              await syncUBlockFilterLists(
                ref.read(preferenceFixatorProvider.notifier),
                settings,
              );
            }
          } else {
            await _service.setDefaultSettings(settings);
            await ref
                .read(startupPreferenceEnforcementServiceProvider.notifier)
                .apply();
            await ref
                .read(preferenceFixatorProvider.notifier)
                .register('pdfjs.disabled', !settings.enablePdfJs);
            await ref
                .read(preferenceFixatorProvider.notifier)
                .register(
                  _safeBrowsingMalwarePref,
                  settings.safeBrowsingMalwareEnabled,
                );
            await ref
                .read(preferenceFixatorProvider.notifier)
                .register(
                  _safeBrowsingPhishingPref,
                  settings.safeBrowsingPhishingEnabled,
                );
            await ref
                .read(preferenceFixatorProvider.notifier)
                .register('intl.accept_languages', settings.locales.join(','));
            await syncUBlockFilterLists(
              ref.read(preferenceFixatorProvider.notifier),
              settings,
            );

            // Initialize unsigned extensions fixator from Gecko pref
            await ref.read(allowUnsignedExtensionsProvider.future);

            initialSettingsSent = true;
          }
        }
      },
      onError: (error, stackTrace) {
        logger.e(
          'Error listening to loadedEngineSettingsProvider',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );
  }
}

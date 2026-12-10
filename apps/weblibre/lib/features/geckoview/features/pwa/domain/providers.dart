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
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:weblibre/core/filesystem.dart' show filesystem;
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/extensions/uri.dart';
import 'package:weblibre/features/geckoview/domain/providers.dart';
import 'package:weblibre/features/geckoview/domain/providers/selected_tab.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/features/pwa/domain/pwa_installability.dart';
import 'package:weblibre/features/web_search/domain/controllers/sandbox_capture_controller.dart';

part 'providers.g.dart';

/// Stream of manifest update events from the event service.
@Riverpod(keepAlive: true)
Stream<ManifestUpdateEvent> manifestUpdateEventsStream(Ref ref) {
  final eventService = ref.watch(eventServiceProvider);
  return eventService.manifestUpdateEvents;
}

/// Manages PWA manifest state with a long-running subscription.
@Riverpod(keepAlive: true)
class PwaManifestState extends _$PwaManifestState {
  PwaManifest? getManifest(String tabId) => state[tabId];

  @override
  Map<String, PwaManifest?> build() {
    // Listen to manifest update events using ref.listenManual
    ref.listen(
      manifestUpdateEventsStreamProvider,
      (previous, next) {
        if (next.hasValue) {
          final event = next.value!;
          // Update state with new manifest - this triggers rebuilds
          state = {...state, event.tabId: event.manifest};
        }
      },
      onError: (error, stackTrace) {
        logger.e(
          'Error listening to manifest update events',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );

    return {};
  }
}

/// PWA manifest for [tabId]; null without a tab or a manifest.
@Riverpod()
PwaManifest? tabManifest(Ref ref, String? tabId) {
  final manifestState = ref.watch(pwaManifestStateProvider);

  if (tabId == null) return null;

  return manifestState[tabId];
}

/// PWA manifest for the currently selected tab.
@Riverpod()
PwaManifest? currentTabManifest(Ref ref) =>
    ref.watch(tabManifestProvider(ref.watch(selectedTabProvider)));

/// Whether [tabId] is installable as a PWA.
@Riverpod()
bool isTabInstallable(Ref ref, String? tabId) {
  // Sandbox-captured tabs serve a loopback page; "installing" it would
  // either pin the loopback URL (broken after the capture server cycles)
  // or, worse, silently navigate the source URL.
  final sandboxSourceUri = ref.watch(
    sandboxSourceUriForTabProvider(tabId: tabId),
  );
  if (sandboxSourceUri != null) return false;

  final manifest = ref.watch(tabManifestProvider(tabId));

  if (manifest == null) return false;

  return isManifestInstallable(manifest);
}

/// Boolean indicating if the current tab is installable as a PWA.
@Riverpod()
bool isCurrentTabInstallable(Ref ref) =>
    ref.watch(isTabInstallableProvider(ref.watch(selectedTabProvider)));

/// Installs [tabId] — the selected tab when null — as a PWA, embedding profile
/// and container context in the shortcut intent so the PWA reopens with the
/// same isolation.
@Riverpod()
Future<bool> installCurrentWebApp(
  Ref ref, {
  String? tabId,
  String? overrideName,
  String? contextId,
}) {
  final selectedTabId = tabId ?? ref.read(selectedTabProvider);

  if (selectedTabId == null) {
    throw StateError('No tab selected');
  }

  final profileUuid = filesystem.selectedProfile.uuid;

  // An isolated [contextId] must already be registered with the installed web
  // apps' contexts: the caller does it, as this body runs while the provider
  // builds, which may not write another provider.
  return GeckoPwaApi().installWebApp(
    selectedTabId,
    profileUuid,
    contextId,
    overrideName,
  );
}

/// Returns all installed PWAs.
@Riverpod()
Future<List<PwaManifest>> installedWebApps(Ref ref) {
  return GeckoPwaApi().getInstalledWebApps();
}

/// Whether [tabId] is on an HTTPS page (eligible for home screen shortcut).
@Riverpod()
bool isTabShortcutable(Ref ref, String? tabId) {
  if (tabId == null) return false;

  // Same reasoning as `isTabInstallable`: never offer to pin a
  // sandbox-captured tab to the home screen.
  final sandboxSourceUri = ref.watch(
    sandboxSourceUriForTabProvider(tabId: tabId),
  );
  if (sandboxSourceUri != null) return false;

  final tabState = ref.watch(tabStateProvider(tabId));
  if (tabState == null) return false;

  return tabState.url.isHttps ||
      (tabState.url.isHttp && tabState.url.isLocalhost);
}

/// Whether the current tab is on an HTTPS page (eligible for home screen shortcut).
@Riverpod()
bool isCurrentTabShortcutable(Ref ref) =>
    ref.watch(isTabShortcutableProvider(ref.watch(selectedTabProvider)));

/// Creates a basic bookmark shortcut on the home screen for [tabId], the
/// selected tab when null.
@Riverpod()
Future<bool> installBasicShortcut(
  Ref ref, {
  String? tabId,
  String? overrideName,
  String? contextId,
}) {
  final selectedTabId = tabId ?? ref.read(selectedTabProvider);

  if (selectedTabId == null) {
    throw StateError('No tab selected');
  }

  final profileUuid = filesystem.selectedProfile.uuid;

  return GeckoPwaApi().installBasicShortcut(
    selectedTabId,
    profileUuid,
    contextId,
    overrideName,
  );
}

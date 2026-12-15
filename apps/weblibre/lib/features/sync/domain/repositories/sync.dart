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

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_container_selection.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/selected_container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/pending_isolation_contexts.dart';
import 'package:weblibre/features/sync/domain/entities/sync_repository_state.dart';
import 'package:weblibre/features/sync/domain/entities/synced_tab_item.dart';

part 'sync.g.dart';

@Riverpod(keepAlive: true)
bool syncIsAuthenticated(Ref ref) {
  return ref.watch(
    syncRepositoryProvider.select(
      (value) => value.value?.account.authenticated == true,
    ),
  );
}

enum TabsTrayScope { local, synced }

@Riverpod(keepAlive: true)
class TabsTrayScopeController extends _$TabsTrayScopeController {
  @override
  TabsTrayScope build() => TabsTrayScope.local;

  void showLocal() {
    state = TabsTrayScope.local;
  }

  void showSynced() {
    state = TabsTrayScope.synced;
  }
}

@Riverpod(keepAlive: true)
TabsTrayScope effectiveTabsTrayScope(Ref ref) {
  final scope = ref.watch(tabsTrayScopeControllerProvider);
  final isAuthenticated = ref.watch(syncIsAuthenticatedProvider);

  if (!isAuthenticated && scope == TabsTrayScope.synced) {
    return TabsTrayScope.local;
  }

  return scope;
}

@Riverpod(keepAlive: true)
class SelectedSyncedTabsDeviceId extends _$SelectedSyncedTabsDeviceId {
  @override
  String? build() => null;

  // ignore: use_setters_to_change_properties
  void selectDevice(String? value) {
    state = value;
  }
}

@riverpod
Future<int> syncedTabsTotalCount(Ref ref) {
  return ref.watch(
    syncRemoteTabsProvider.selectAsync(
      (devices) =>
          devices.fold<int>(0, (count, device) => count + device.tabs.length),
    ),
  );
}

@riverpod
Future<String?> effectiveSyncedTabsDeviceId(Ref ref) async {
  final devices = await ref.watch(
    syncRemoteTabsProvider.selectAsync((tabs) => tabs),
  );
  final selectedDeviceId = ref.watch(selectedSyncedTabsDeviceIdProvider);

  if (devices.isEmpty) {
    return null;
  }

  if (selectedDeviceId != null &&
      devices.any((device) => device.deviceId == selectedDeviceId)) {
    return selectedDeviceId;
  }

  return devices.first.deviceId;
}

@riverpod
Future<List<SyncedTabItem>> syncedTabsForSelectedDevice(Ref ref) async {
  final devices = await ref.watch(
    syncRemoteTabsProvider.selectAsync((tabs) => tabs),
  );

  final selectedDeviceId = ref.watch(selectedSyncedTabsDeviceIdProvider);

  final effectiveSelectedDeviceId =
      selectedDeviceId != null &&
          devices.any((device) => device.deviceId == selectedDeviceId)
      ? selectedDeviceId
      : devices.firstOrNull?.deviceId;

  if (effectiveSelectedDeviceId == null) {
    return const <SyncedTabItem>[];
  }

  final device = devices.firstWhereOrNull(
    (item) => item.deviceId == effectiveSelectedDeviceId,
  );

  if (device == null) {
    return const <SyncedTabItem>[];
  }

  final tabs = device.tabs
      .map(
        (tab) => SyncedTabItem(
          deviceId: device.deviceId,
          deviceName: device.deviceName,
          tab: tab,
        ),
      )
      .toList(growable: false);

  tabs.sort((a, b) => b.tab.lastUsed.compareTo(a.tab.lastUsed));
  return tabs;
}

@Riverpod(keepAlive: true)
class SyncRepository extends _$SyncRepository {
  final _service = GeckoSyncService();

  StreamSubscription<SyncAccountInfo>? _authStateSub;
  StreamSubscription<void>? _syncStartedSub;
  StreamSubscription<void>? _syncCompletedSub;
  StreamSubscription<String?>? _syncErrorSub;

  Future<void> _awaitInitialized() => future;

  void _update(SyncRepositoryState Function(SyncRepositoryState) updater) {
    final current = state.value;
    if (current != null) {
      state = AsyncData(updater(current));
    }
  }

  Future<void> _refreshAccount() async {
    await _awaitInitialized();

    final account = await _service.getAccountInfo();
    _update((s) => s.copyWith(account: account));
  }

  Future<void> _refreshTabs() async {
    await _awaitInitialized();

    try {
      final tabs = await _service.getSyncedTabs();
      _update((s) => s.copyWith(remoteTabs: tabs));
    } on Exception catch (e) {
      logger.e('Failed to refresh synced tabs', error: e);
      _update(
        (s) => s.copyWith(
          lastSyncEvent: SyncEvent.error,
          lastSyncError: e.toString(),
        ),
      );
    }
  }

  Future<void> _refreshDevices() async {
    await _awaitInitialized();

    try {
      final devices = await _service.getDevices();
      _update((s) => s.copyWith(devices: devices));
    } on Exception catch (e) {
      logger.e('Failed to refresh devices', error: e);
      _update(
        (s) => s.copyWith(
          lastSyncEvent: SyncEvent.error,
          lastSyncError: e.toString(),
        ),
      );
    }
  }

  Future<void> _refreshDeviceName() async {
    await _awaitInitialized();

    try {
      final deviceName = await _service.getDeviceName();
      _update((s) => s.copyWith(deviceName: deviceName));
    } on Exception catch (e) {
      // Deliberately not surfaced as a sync error: the name is a label, and the
      // repository keeps whatever it already had rather than blanking it.
      logger.w('Failed to refresh sync device name', error: e);
    }
  }

  /// Refreshes the device list, then the device name, in that order.
  ///
  /// Never concurrently. `getDevices` forces a network refresh of the
  /// constellation, while `getDeviceName` deliberately reads whatever is already
  /// in memory — so run together, the name read wins the race and writes back the
  /// name from *before* the refresh. That is why a rename only appeared after a
  /// restart: a cold start has no in-memory constellation, so the name read is
  /// forced to fetch and gets the current one.
  Future<void> _refreshDevicesThenName() async {
    await _refreshDevices();
    await _refreshDeviceName();
  }

  Future<SyncAccountInfo> refresh() async {
    await _refreshAccount();
    return state.value!.account;
  }

  Future<void> signIn() async {
    await _service.beginAuthentication();
  }

  Future<void> signInWithPairing(String pairingUrl) async {
    await _service.beginPairingAuthentication(pairingUrl);
  }

  Future<void> signOut() async {
    await _service.logout();
  }

  Future<void> syncNow() async {
    // `syncNow` reports failure now that it waits for the account manager instead
    // of quietly no-opping against an unstarted one, and every caller is a plain
    // onTap. Record it the way a failed sync is recorded rather than letting it
    // escape into an unhandled async error.
    try {
      await _service.syncNow();
    } on Exception catch (e) {
      logger.e('Failed to start synchronization', error: e);
      _update(
        (s) => s.copyWith(
          lastSyncEvent: SyncEvent.error,
          lastSyncError: e.toString(),
        ),
      );
      return;
    }

    await Future.wait([
      _refreshAccount(),
      _refreshTabs(),
      _refreshDevicesThenName(),
    ]);
  }

  Future<void> setEngineEnabled(SyncEngineValue engine, bool enabled) async {
    await _service.setEngineEnabled(engine, enabled);
    await Future.wait([_refreshAccount(), _refreshTabs(), _refreshDevices()]);
  }

  Future<bool> sendTabToDevice({
    required String deviceId,
    required String title,
    required String url,
    required bool private,
  }) {
    return _service.sendTabToDevice(deviceId, title, url, private);
  }

  Future<bool> setDeviceName(String newName) async {
    try {
      return await _service.setDeviceName(newName);
    } finally {
      // Refreshed whatever the call reported. A rename can reach the server and
      // still come back as a failure — mozilla-components returns
      // `rename && refreshDevices()`, so a failed refresh hides a successful
      // rename — and in that case the local view is exactly what needs updating.
      await _refreshDevicesThenName();
    }
  }

  Future<void> refreshDevices() async {
    await _service.refreshDevices();
    await _refreshDevices();
  }

  /// Opens the tabs other devices sent, in the background ([openIncomingTabs]),
  /// and returns the ids of those that opened, in the order they arrived.
  Future<List<String>> pollIncomingTabsAndOpen() async {
    await _service.pollDeviceCommands();
    final incomingTabs = await _service.drainIncomingTabs();

    final opened = await openIncomingTabs([
      for (final tab in incomingTabs) tab.url,
    ]);

    await _refreshTabs();
    return opened;
  }

  /// Opens [urls], sent from other devices, each in the container its site is
  /// assigned to, without selecting any: a tab that arrives is passive, and
  /// leaves the current tab and screen alone (D3). Returns the ids of the tabs
  /// that opened.
  ///
  /// A tab its container refuses (frozen, being deleted) is reported as any
  /// open no screen asked for is, and the rest still open.
  ///
  /// In a session with no tab selected, the engine selects an added tab even
  /// when not asked to, which would take the home surface down. Home stays up
  /// instead (D5), until the user picks a tab or shows one of these: "stay on
  /// home" is set once, before the first tab opens, and never again during or
  /// after the batch, which would cover a tab the user picked meanwhile.
  @visibleForTesting
  Future<List<String>> openIncomingTabs(List<String> urls) async {
    if (urls.isEmpty) return const [];

    await _keepHomeInEmptySession();

    final tabs = ref.read(tabRepositoryProvider.notifier);
    final opened = <String>[];
    for (final url in urls) {
      if (!ref.mounted) break;
      final tabId = await tabs.openOrReportRefusal(
        () => _openUrlInAssignedContainer(url, selectTab: false),
      );
      if (tabId != null) opened.add(tabId);
    }
    return opened;
  }

  /// Sets "stay on home" when the engine's store has no tab selected, unless
  /// the user went somewhere while it was being asked
  /// ([ForceBrowserHome.clearCount]). The Dart selection can be behind the
  /// store, and would report no tab for a session that has one.
  Future<void> _keepHomeInEmptySession() async {
    final forceBrowserHome = ref.read(forceBrowserHomeProvider.notifier);
    final clearCount = forceBrowserHome.clearCount;

    final String? selectedTabId;
    try {
      selectedTabId = await ref.read(engineSelectedTabIdProvider)();
    } catch (error, stackTrace) {
      // Not held then: without an answer, home could be latched over a
      // session that has its tab on screen.
      logger.w(
        'Failed to read the selected tab before opening incoming tabs',
        error: error,
        stackTrace: stackTrace,
      );
      return;
    }

    if (selectedTabId == null &&
        ref.mounted &&
        forceBrowserHome.clearCount == clearCount) {
      forceBrowserHome.request();
    }
  }

  Future<void> openSyncedTab(SyncRemoteTab tab) async {
    await _openUrlInAssignedContainer(tab.url, selectTab: true);
  }

  /// Opens [url] in the container its site is assigned to, and returns the
  /// tab's id; null when [url] is no address.
  Future<String?> _openUrlInAssignedContainer(
    String url, {
    required bool selectTab,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null) {
      return null;
    }

    final containerRepository = ref.read(containerRepositoryProvider.notifier);

    final containerId = await containerRepository.siteAssignedContainerId(uri);

    final assignedContainer = containerId == null
        ? null
        : await containerRepository.getContainerData(containerId);

    return await ref
        .read(tabRepositoryProvider.notifier)
        .addTab(
          url: uri,
          selectTab: selectTab,
          tabMode: TabMode.regular,
          containerSelection: assignedContainer == null
              ? const TabContainerSelection.unassigned()
              : TabContainerSelection.specific(assignedContainer),
        );
  }

  @override
  Future<SyncRepositoryState> build() async {
    final syncStateService = ref.read(geckoSyncStateServiceProvider);

    _syncStartedSub = syncStateService.syncStartedEvents.listen((_) {
      _update(
        (s) =>
            s.copyWith(lastSyncEvent: SyncEvent.started, lastSyncError: null),
      );
    });

    _syncCompletedSub = syncStateService.syncCompletedEvents.listen((_) {
      _update(
        (s) =>
            s.copyWith(lastSyncEvent: SyncEvent.completed, lastSyncError: null),
      );
      // The device name goes along with the devices: a rename performed on another
      // client only reaches us through a refresh, and refreshing the list while
      // leaving the name behind is how it ended up stuck at its first value.
      //
      // The account is re-read too, for `lastSyncedAt`. The worker writes that
      // timestamp just before it reports success, so it is only ever current
      // *after* a completion — polling it here is what keeps "Last synced" from
      // showing the previous run's time.
      unawaited(
        Future.wait([
          _refreshAccount(),
          _refreshTabs(),
          _refreshDevicesThenName(),
        ]),
      );
    });

    _syncErrorSub = syncStateService.syncErrorEvents.listen((error) {
      logger.e('Sync failed', error: error ?? 'Unknown synchronization error');
      _update(
        (s) => s.copyWith(lastSyncEvent: SyncEvent.error, lastSyncError: error),
      );
      unawaited(Future.wait([_refreshTabs(), _refreshDevices()]));
    });

    _authStateSub = syncStateService.authStateEvents.listen((info) {
      final previous = state.value;

      if (previous == null) {
        state = AsyncData(SyncRepositoryState(account: info));
        return;
      }

      final unauthenticated = !info.authenticated;
      state = AsyncData(
        unauthenticated
            ? SyncRepositoryState(account: info)
            : previous.copyWith(account: info),
      );

      final authStateChanged =
          previous.account.authenticated != info.authenticated ||
          previous.account.needsReauth != info.needsReauth;

      if (authStateChanged && info.authenticated) {
        unawaited(
          Future.wait([
            _refreshAccount(),
            _refreshTabs(),
            _refreshDevicesThenName(),
          ]),
        );
      }
    });

    ref.onDispose(() {
      unawaited(_authStateSub?.cancel());
      unawaited(_syncStartedSub?.cancel());
      unawaited(_syncCompletedSub?.cancel());
      unawaited(_syncErrorSub?.cancel());
    });

    final (account, tabs, devices, deviceName) = await (
      _service.getAccountInfo(),
      _service.getSyncedTabs(),
      _service.getDevices(),
      _service.getDeviceName(),
    ).wait;

    return SyncRepositoryState(
      account: account,
      remoteTabs: tabs,
      devices: devices,
      deviceName: deviceName,
    );
  }
}

@Riverpod(keepAlive: true)
GeckoSyncStateService geckoSyncStateService(Ref ref) {
  final service = GeckoSyncStateService.setUp();
  ref.onDispose(() => service.dispose());
  return service;
}

@riverpod
Future<String?> syncDeviceName(Ref ref) {
  return ref.watch(
    syncRepositoryProvider.selectAsync((value) => value.deviceName),
  );
}

@riverpod
Future<List<SyncDeviceTabs>> syncRemoteTabs(Ref ref) {
  return ref.watch(
    syncRepositoryProvider.selectAsync((value) => value.remoteTabs),
  );
}

@riverpod
Future<List<SyncDevice>> syncDevices(Ref ref) {
  return ref.watch(
    syncRepositoryProvider.selectAsync((value) => value.devices),
  );
}

@riverpod
Future<(SyncEvent?, String?)> syncEvent(Ref ref) {
  return ref.watch(
    syncRepositoryProvider.selectAsync(
      (s) => (s.lastSyncEvent, s.lastSyncError),
    ),
  );
}

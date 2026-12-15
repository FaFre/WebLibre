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

import 'package:drift/drift.dart' show SingleSelectable, Value;
import 'package:drift/native.dart';
import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod/experimental/persist.dart';
import 'package:weblibre/data/database/functions/lexo_rank_functions.dart';
import 'package:weblibre/data/database/functions/url_functions.dart';
import 'package:weblibre/features/geckoview/domain/entities/states/tab.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_close_result.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_container_selection.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_lock.dart';
import 'package:weblibre/features/geckoview/domain/providers.dart';
import 'package:weblibre/features/geckoview/domain/providers/app_half_epoch.dart';
import 'package:weblibre/features/geckoview/domain/providers/restore_complete.dart';
import 'package:weblibre/features/geckoview/domain/providers/selected_tab.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_list.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/domain/providers/unlock_incomplete_tabs.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab/container_deletion.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab/isolation_context_cleanup.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/browser_data.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/browser_reveal_requests.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/daos/tab.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/database.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/definitions.drift.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_source.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/tab_summary.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/tab_parent_change.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/selected_container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_membership_gate.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/isolation_holds.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/pending_isolation_contexts.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/storage_owners.dart';
import 'package:weblibre/features/proxy/domain/repositories/singbox_proxy_profiles.dart';
import 'package:weblibre/features/user/data/database/definitions.drift.dart'
    show ProxyProfile;
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/data/models/proxy_routing_settings.dart';
import 'package:weblibre/features/user/data/providers.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/proxy_routing_settings.dart';

import '../../fake_isolation_holds_service.dart';
import '../../fake_tab_lifecycle_service.dart';

// Every API of gecko.g.dart shares one codec; this one is exported.
const _codec = GeckoTrackingProtectionApi.pigeonChannelCodec;
const _prefix = 'dev.flutter.pigeon.flutter_mozilla_components';

List<Object?> _ok([Object? value]) => <Object?>[value];
List<Object?> _error(String message) => <Object?>['error', message, null];

/// The native side of the tab locks and the tab store, answering the Pigeon
/// channels the close and lock paths use.
class _FakeNative {
  final open = <String>{};
  final private = <String>{};
  final locked = <String>{};
  String? selected;

  /// The session context each tab runs in, for the tabs that run in one.
  final contextOf = <String, String>{};

  /// The session context of each custom tab or web app window.
  final customTabContextOf = <String, String>{};

  /// Every id native was asked to remove, in order.
  final removalRequests = <String>[];

  /// The storages whose notification windows native was asked to end, by
  /// call.
  final notificationWindowsEnded = <List<String>>[];

  /// Native never answers when asked to end notification windows.
  bool silentNotificationWindows = false;

  /// Native refuses to remove these for some other reason than a lock.
  final refuseRemoval = <String>{};

  /// The tabs the pending undo close would reopen: those of the last removal,
  /// as `UndoMiddleware` keeps them.
  final undoHistory = <String>[];

  /// Called once, right after the next answer to `pendingUndoTabs`: a close
  /// that comes between an undo's check and the undo itself.
  void Function()? afterPendingUndoRead;

  /// Called with the ids of each removal request before it is carried out.
  void Function(List<String> ids)? onRemove;

  /// The tabs `addMultipleTabs` opened, in order.
  final added = <AddTabParams>[];

  /// `addMultipleTabs` fails.
  bool failAddTabs = false;

  /// The tabs removed as opened without a row (`removeUnsavedTab`), in order.
  final unsavedRemovals = <String>[];

  bool failLockWrites = false;
  bool throwOnUnlock = false;
  bool throwOnReconcile = false;
  bool throwOnLockRead = false;

  /// Awaited before the next answer to `lockedTabIdsAmong`, once: a close
  /// or deletion that read its tabs and has not closed them yet.
  Future<void> Function()? beforeNextLockRead;
  int reconcileCalls = 0;

  final _channels = <String>[];

  void _handle(String method, FutureOr<Object?> Function(List<Object?>) on) {
    final name = '$_prefix.$method';
    _channels.add(name);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockDecodedMessageHandler<Object?>(
          BasicMessageChannel<Object?>(name, _codec),
          (message) async => await on((message as List<Object?>?) ?? const []),
        );
  }

  TabRemovalResult _remove(List<String> ids) {
    onRemove?.call(ids);
    final present = [
      for (final id in ids)
        if (open.contains(id) || private.contains(id)) id,
    ];
    removalRequests.addAll(ids);
    final removed = [
      for (final id in present)
        if (!locked.contains(id) && !refuseRemoval.contains(id)) id,
    ];
    open.removeAll(removed);
    private.removeAll(removed);
    if (removed.isNotEmpty) {
      undoHistory
        ..clear()
        ..addAll(removed);
    }
    return TabRemovalResult(
      removedTabIds: removed,
      lockedTabIds: [
        for (final id in present)
          if (locked.contains(id)) id,
      ],
      missingTabIds: [
        for (final id in ids)
          if (!present.contains(id)) id,
      ],
    );
  }

  void install() {
    _handle('GeckoTabLockApi.setTabLocked', (args) {
      final tabId = args[0]! as String;
      final lock = args[1]! as bool;
      final previouslyLocked = locked.contains(tabId);
      if (!lock) {
        if (throwOnUnlock) return _error('unlock failed');
        locked.remove(tabId);
        return _ok(TabLockChange(previouslyLocked: previouslyLocked));
      }
      final TabLockRejection? rejection;
      if (private.contains(tabId)) {
        rejection = TabLockRejection.privateTab;
      } else if (!open.contains(tabId)) {
        rejection = TabLockRejection.unknownTab;
      } else if (failLockWrites) {
        rejection = TabLockRejection.notPersisted;
      } else {
        rejection = null;
        locked.add(tabId);
      }
      return _ok(
        TabLockChange(previouslyLocked: previouslyLocked, rejection: rejection),
      );
    });
    _handle('GeckoTabLockApi.lockedTabIdsAmong', (args) async {
      final before = beforeNextLockRead;
      beforeNextLockRead = null;
      await before?.call();
      if (throwOnLockRead) return _error('lock read failed');
      final ids = (args[0]! as List<Object?>).cast<String>();
      return _ok([
        for (final id in ids)
          if (locked.contains(id)) id,
      ]);
    });
    _handle('GeckoTabLockApi.reconcileLockedTabs', (args) {
      reconcileCalls++;
      if (throwOnReconcile) return _error('reconcile failed');
      final ids = (args[0]! as List<Object?>).cast<String>();
      final next = {
        for (final id in ids)
          if (open.contains(id)) id,
      };
      final pruned = locked.difference(next).toList();
      locked
        ..clear()
        ..addAll(next);
      return _ok(pruned);
    });
    _handle('GeckoTabsApi.getSelectedTabId', (_) => _ok(selected));
    _handle('GeckoTabsApi.getTabIdsInContext', (args) {
      final contextId = args[0]! as String;
      return _ok([
        for (final id in {...open, ...private})
          if (contextOf[id] == contextId) id,
      ]);
    });
    _handle('GeckoTabsApi.getCustomTabIdsInContexts', (args) {
      final contextIds = (args[0]! as List<Object?>).cast<String>();
      return _ok([
        for (final MapEntry(key: id, value: contextId)
            in customTabContextOf.entries)
          if (contextIds.contains(contextId)) id,
      ]);
    });
    _handle(
      'GeckoTabsApi.removeTab',
      (args) => _ok(_remove([args[0]! as String])),
    );
    _handle(
      'GeckoTabsApi.removeTabs',
      (args) => _ok(_remove((args[0]! as List<Object?>).cast<String>())),
    );
    _handle('GeckoTabsApi.removeUnsavedTab', (args) {
      final tabId = args[0]! as String;
      unsavedRemovals.add(tabId);
      final removed = open.remove(tabId) | private.remove(tabId);
      return _ok(removed);
    });
    _handle('GeckoRecentlyClosedTabsApi.keepOffRecentlyClosed', (_) => _ok());
    _handle('GeckoPushApi.endNotificationWindows', (args) async {
      notificationWindowsEnded.add((args[0]! as List<Object?>).cast<String>());
      if (silentNotificationWindows) await Completer<void>().future;
      return _ok();
    });
    // Answers once the tabs are back in the store; the app hears of them
    // through its tab list.
    _handle('GeckoTabsApi.pendingUndoTabs', (_) {
      final answer = [
        for (final id in undoHistory)
          PendingUndoTab(tabId: id, contextId: contextOf[id]),
      ];
      final after = afterPendingUndoRead;
      afterPendingUndoRead = null;
      after?.call();
      return _ok(answer);
    });
    _handle('GeckoTabsApi.undo', (args) {
      final expected = (args[0]! as List<Object?>).cast<String>().toSet();
      final pending = undoHistory.toSet();
      if (expected.length != pending.length || !expected.containsAll(pending)) {
        return _ok(<String>[]);
      }
      final restored = [...undoHistory];
      open.addAll(undoHistory);
      undoHistory.clear();
      return _ok(restored);
    });
    _handle('GeckoTabsApi.getTabIds', (_) => _ok([...open, ...private]));
    _handle('GeckoTabsApi.addMultipleTabs', (args) {
      if (failAddTabs) return _error('add failed');
      final ids = <String>[];
      for (final tab in (args[0]! as List<Object?>).cast<AddTabParams>()) {
        final id = 'added-${added.length}';
        added.add(tab);
        ids.add(id);
        (tab.private ? private : open).add(id);
        if (tab.contextId case final contextId?) contextOf[id] = contextId;
      }
      return _ok(ids);
    });
    _handle('GeckoTabsApi.discardUndoOf', (args) {
      final tabIds = (args[0]! as List<Object?>).cast<String>();
      final contextIds = (args[1]! as List<Object?>).cast<String>();
      final discards = undoHistory.any(
        (id) => tabIds.contains(id) || contextIds.contains(contextOf[id]),
      );
      if (discards) undoHistory.clear();
      return _ok(discards);
    });
  }

  void uninstall() {
    for (final name in _channels) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockDecodedMessageHandler<Object?>(
            BasicMessageChannel<Object?>(name, _codec),
            null,
          );
    }
  }
}

/// The routes an isolation group's cleanup drops, without the settings
/// database.
class _ProxyRoutes extends ProxyRoutingSettingsRepository {
  final cleared = <String>[];

  @override
  Stream<ProxyRoutingSettings> build() =>
      Stream.value(ProxyRoutingSettings.withDefaults());

  @override
  Future<void> clearIsolationContextRoute(String isolationContextId) async {
    cleared.add(isolationContextId);
  }
}

class _NoSingboxProfiles extends SingboxProxyProfilesRepository {
  @override
  Stream<List<ProxyProfile>> build() => Stream.value(const []);
}

/// The tab database, with reads that fail on demand.
class _TestTabDatabase extends TabDatabase {
  _TestTabDatabase(super.e);

  late final _faultyTabDao = _FaultyTabDao(this);

  @override
  _FaultyTabDao get tabDao => _faultyTabDao;
}

class _FaultyTabDao extends TabDao {
  _FaultyTabDao(super.db);

  /// [lockedTabIdsAmong] fails.
  bool failLockRead = false;

  /// [tabsInIsolationGroup] fails for these contexts.
  final failGroupCountOf = <String>{};

  @override
  Future<Set<String>> lockedTabIdsAmong(Iterable<String> tabIds) {
    if (failLockRead) return Future.error(StateError('lock read failed'));
    return super.lockedTabIdsAmong(tabIds);
  }

  @override
  SingleSelectable<int> tabsInIsolationGroup(String contextId) {
    if (failGroupCountOf.contains(contextId)) {
      throw StateError('group count failed');
    }
    return super.tabsInIsolationGroup(contextId);
  }
}

class _TestTabRepository extends TabRepository {
  @override
  void build() {}
}

/// The real gate, running a hook once just before the first change it lets
/// through: what happens between a caller's last look and its write.
class _HookedGate extends ContainerMembershipGate {
  _HookedGate(this._beforeChange);

  Future<void> Function()? _beforeChange;

  @override
  Future<T> whileChanging<T>(
    Iterable<String?> containerIds,
    Future<T> Function() change, {
    String? openedTabId,
    ContainerChange kind = ContainerChange.addition,
    bool refusedWhileClearing = false,
    Iterable<String?> contextIds = const [],
  }) => super.whileChanging(
    containerIds,
    () async {
      final hook = _beforeChange;
      _beforeChange = null;
      await hook?.call();
      return await change();
    },
    openedTabId: openedTabId,
    kind: kind,
    refusedWhileClearing: refusedWhileClearing,
    contextIds: contextIds,
  );
}

class _NoTabList extends TabList {
  @override
  EquatableValue<List<String>> build() => EquatableValue(const []);
}

class _NoTabStates extends TabStates {
  @override
  Map<String, TabState> build() => const {};
}

class _TabStatesOf extends TabStates {
  _TabStatesOf(this.states);

  final Map<String, TabState> states;

  @override
  Map<String, TabState> build() => states;
}

/// Records which storages were cleared instead of asking the engine.
class _RecordingBrowserData extends BrowserDataService {
  _RecordingBrowserData(this.cleared, this.clearedContexts);

  final List<List<String>> cleared;

  /// The contexts [clearDataForContext] cleared, in order.
  final List<String> clearedContexts;

  @override
  Future<void> clearContainerData(List<String> contextIds) async =>
      cleared.add(contextIds);

  /// Contexts whose [clearDataForContext] fails.
  static final failContexts = <String>{};

  @override
  Future<void> clearDataForContext(String contextId) async {
    if (failContexts.contains(contextId)) throw StateError('clear failed');
    clearedContexts.add(contextId);
  }
}

/// Settings that take every update without a database.
class _Settings extends GeneralSettingsRepository {
  var _settings = GeneralSettings.withDefaults();

  @override
  Stream<GeneralSettings> build() => Stream.value(_settings);

  @override
  Future<GeneralSettings> fetchSettings() => Future.value(_settings);

  @override
  Future<void> updateSettings(UpdateGeneralSettingsFunc updateWithCurrent) {
    _settings = updateWithCurrent(_settings);
    return Future.value();
  }
}

class _SelectedContainerOf extends SelectedContainer {
  _SelectedContainerOf(this.id);

  final String? id;

  @override
  String? build() => id;
}

/// No tab selected, without the engine's selection events.
class _NoSelectedTab extends SelectedTab {
  @override
  String? build() => null;
}

class _RestoreComplete extends BrowserRestoreComplete {
  _RestoreComplete(this.complete);

  final bool complete;

  @override
  bool build() => complete;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _TestTabDatabase db;
  late _FakeNative native;
  late ProviderContainer container;
  late Storage<String, String> storage;
  late FakeTabLifecycleService lifecycle;
  late List<List<String>> clearedStorages;
  late List<String> clearedContexts;

  /// The native process the Dart run talks to.
  var nativeProcessToken = 'process-1';

  /// Its isolation holds, kept across the Dart runs it hosts.
  late FakeIsolationHoldsService isolationHolds;

  ProviderContainer makeContainer({
    bool restoreComplete = true,
    Map<String, TabState>? states,
    String? selectedContainer,
    bool noSelectedTab = false,
    ContainerMembershipGate Function()? gate,
  }) {
    final created = ProviderContainer(
      overrides: [
        if (gate != null) containerMembershipGateProvider.overrideWith(gate),
        if (noSelectedTab) selectedTabProvider.overrideWith(_NoSelectedTab.new),
        nativeProcessTokenProvider.overrideWithValue(
          () async => nativeProcessToken,
        ),
        geckoIsolationHoldsServiceProvider.overrideWithValue(isolationHolds),
        appHalfEpochProvider.overrideWith(
          (ref) => isolationHolds.appHalfEpoch(),
        ),
        isolationHoldsTimeoutsProvider.overrideWithValue((
          load: const Duration(milliseconds: 200),
          reply: const Duration(milliseconds: 100),
        )),
        if (selectedContainer != null)
          selectedContainerProvider.overrideWith(
            () => _SelectedContainerOf(selectedContainer),
          ),
        tabDatabaseProvider.overrideWith((ref) => db),
        tabRepositoryProvider.overrideWith(_TestTabRepository.new),
        tabStatesProvider.overrideWith(
          states == null ? _NoTabStates.new : () => _TabStatesOf(states),
        ),
        tabListProvider.overrideWith(_NoTabList.new),
        browserRestoreCompleteProvider.overrideWith(
          () => _RestoreComplete(restoreComplete),
        ),
        generalSettingsWithDefaultsProvider.overrideWith(
          (ref) => GeneralSettings.withDefaults(),
        ),
        geckoTabLifecycleServiceProvider.overrideWithValue(lifecycle),
        proxyRoutingSettingsRepositoryProvider.overrideWith(_ProxyRoutes.new),
        // Read by the routing snapshot, from the profile's database, which
        // no test opens.
        singboxProxyProfilesRepositoryProvider.overrideWith(
          _NoSingboxProfiles.new,
        ),
        browserDataServiceProvider.overrideWith(
          () => _RecordingBrowserData(clearedStorages, clearedContexts),
        ),
        generalSettingsRepositoryProvider.overrideWith(_Settings.new),
        riverpodDatabaseStorageProvider.overrideWith((ref) => storage),
      ],
    );
    addTearDown(created.dispose);
    return created;
  }

  setUp(() {
    nativeProcessToken = 'process-1';
    isolationHolds = FakeIsolationHoldsService();
    _RecordingBrowserData.failContexts.clear();
    storage = Storage.inMemory();
    clearedStorages = [];
    clearedContexts = [];
    db = _TestTabDatabase(
      NativeDatabase.memory(
        setup: (database) {
          registerLexorankFunctions(database);
          registerUrlFunctions(database);
        },
      ),
    );
    addTearDown(db.close);
    native = _FakeNative()..install();
    addTearDown(native.uninstall);
    lifecycle = FakeTabLifecycleService();
    container = makeContainer();
  });

  TabRepository repository() => container.read(tabRepositoryProvider.notifier);

  ContainerDeletion deletion() =>
      container.read(containerDeletionProvider.notifier);

  IsolationContextCleanup isolationCleanup() =>
      container.read(isolationContextCleanupProvider.notifier);

  /// The groups whose own route is to go in a later run.
  List<String> retiredRoutes() =>
      container.read(retiredIsolationRoutesProvider).keys.toList();

  /// A tab open natively with a row.
  Future<void> addTab(String id, {String? containerId, TabMode? mode}) async {
    await db.tabDao.insertTab(
      id,
      source: TabSource.manual,
      parentId: const Value(null),
      containerId: Value(containerId),
      tabMode: mode == null ? const Value.absent() : Value(mode),
    );
    if (mode is PrivateTabMode) {
      native.private.add(id);
    } else {
      native.open.add(id);
    }
  }

  Future<void> addContainer(String id, {String? contextId}) =>
      db.containerDao.addContainer(
        ContainerData(
          id: id,
          name: id,
          color: Colors.blue,
          orderKey: 'a',
          metadata: ContainerMetadata.withDefaults(
            contextualIdentity: contextId,
          ),
        ),
      );

  Future<Set<String>> dbLocked() async =>
      (await db.tabDao.getLockedTabIds().get()).toSet();

  Set<String> unlockIncomplete() =>
      container.read(unlockIncompleteTabsProvider).value;

  group('locking', () {
    test('goes native first, then the database', () async {
      await addTab('a');

      expect(
        await repository().setTabLocked('a', locked: true),
        TabLockOutcome.applied,
      );
      expect(native.locked, {'a'});
      expect(await dbLocked(), {'a'});
    });

    test('a private tab is refused before native is asked', () async {
      await addTab('p', mode: TabMode.private);

      expect(
        await repository().setTabLocked('p', locked: true),
        TabLockOutcome.privateTab,
      );
      expect(native.locked, isEmpty);
      expect(await dbLocked(), isEmpty);
    });

    test('a lock native could not persist changes nothing, and is '
        'reconciled in case native kept it', () async {
      await addTab('a');
      native
        ..failLockWrites = true
        // Native kept it: taking it back failed as well.
        ..locked.add('a');

      expect(
        await repository().setTabLocked('a', locked: true),
        TabLockOutcome.notPersisted,
      );
      expect(await dbLocked(), isEmpty);
      expect(native.reconcileCalls, 1);
      expect(native.locked, isEmpty);
    });

    test(
      'a lock the database refuses (no row) is taken back natively',
      () async {
        // Open natively, but its row is not written yet.
        native.open.add('new');

        expect(
          await repository().setTabLocked('new', locked: true),
          TabLockOutcome.unavailable,
        );
        expect(native.locked, isEmpty);
      },
    );
  });

  group('unlocking', () {
    test('goes to the database first, then native', () async {
      await addTab('a');
      await repository().setTabLocked('a', locked: true);

      expect(
        await repository().setTabLocked('a', locked: false),
        TabLockOutcome.applied,
      );
      expect(native.locked, isEmpty);
      expect(await dbLocked(), isEmpty);
    });

    test('when native refuses, a reconciliation finishes it', () async {
      await addTab('a');
      await repository().setTabLocked('a', locked: true);
      native.throwOnUnlock = true;

      expect(
        await repository().setTabLocked('a', locked: false),
        TabLockOutcome.applied,
      );
      expect(native.reconcileCalls, 1);
      expect(native.locked, isEmpty);
      expect(unlockIncomplete(), isEmpty);
    });

    test('when native and the reconciliation both fail, the tab stays '
        'effectively locked and refuses to close', () async {
      await addTab('a');
      await addTab('b');
      native.selected = 'b';
      await repository().setTabLocked('a', locked: true);
      native
        ..throwOnUnlock = true
        ..throwOnReconcile = true;

      expect(
        await repository().setTabLocked('a', locked: false),
        TabLockOutcome.unlockIncomplete,
      );
      expect(await dbLocked(), isEmpty);
      expect(native.locked, {'a'});
      expect(unlockIncomplete(), {'a'});
      expect(await repository().isTabLocked('a'), isTrue);

      // The close preflight sees native's lock: nothing is removed.
      final result = await repository().closeTab('a');
      expect(result.removedTabIds, isEmpty);
      expect(result.skippedLockedTabIds, ['a']);
      expect(native.removalRequests, isEmpty);

      // Once native accepts again, the retry finishes the unlock.
      native.throwOnReconcile = false;
      expect(await repository().retryLockReconciliation(), isTrue);
      expect(native.locked, isEmpty);
      expect(unlockIncomplete(), isEmpty);
    });
  });

  group('closing', () {
    test('a locked tab is skipped before any side effect', () async {
      await addTab('locked');
      await addTab('other');
      native.selected = 'other';
      await repository().setTabLocked('locked', locked: true);

      final result = await repository().closeTab('locked');

      expect(result, CloseResult(skippedLockedTabIds: ['locked']));
      expect(result.closedAny, isFalse);
      expect(native.removalRequests, isEmpty);
      // No tombstone either, which would close it again after a restore.
      final restoredClosed = await db.tabDao.getStartupRestoredClosedTabIds([
        'locked',
      ], sessionStartedAt: DateTime.now().add(const Duration(minutes: 1)));
      expect(restoredClosed, isEmpty);
    });

    test('a bulk close removes the rest and reports exact counts', () async {
      for (final id in ['a', 'b', 'c']) {
        await addTab(id);
      }
      native.selected = 'c';
      await repository().setTabLocked('b', locked: true);

      final result = await repository().closeTabs(['a', 'b', 'gone']);

      expect(result.removedTabIds, ['a']);
      expect(result.skippedLockedTabIds, ['b']);
      expect(result.missingTabIds, ['gone']);
      expect(native.removalRequests, ['a', 'gone']);
    });

    test(
      'a lock only native holds is honoured, and reconciled after',
      () async {
        await addTab('a');
        await addTab('b');
        native
          ..selected = 'b'
          ..locked.add('a');

        final result = await repository().closeTab('a');

        expect(result.skippedLockedTabIds, ['a']);
        // The database never acknowledged it: the reconciliation drops it.
        expect(native.reconcileCalls, 1);
        expect(native.locked, isEmpty);
      },
    );

    test("a close does nothing while native's locks cannot be read", () async {
      await addTab('a');
      await addTab('b');
      native
        ..selected = 'a'
        ..throwOnLockRead = true;

      // Said, not thrown: a close from the UI or from the tab list sync
      // goes on without it.
      expect(
        await repository().closeTab('a'),
        CloseResult(locksUnavailable: true),
      );
      expect(native.removalRequests, isEmpty);
      final restoredClosed = await db.tabDao.getStartupRestoredClosedTabIds([
        'a',
      ], sessionStartedAt: DateTime.now().add(const Duration(minutes: 1)));
      expect(restoredClosed, isEmpty, reason: 'no tombstone was written');
    });

    test('a replacement whose close could not read the locks opens nothing, '
        'and says that rather than that the tab is locked', () async {
      await addTab('a');
      await addTab('b');
      native
        ..selected = 'a'
        ..throwOnLockRead = true;
      var opened = false;

      final result = await repository().replaceTabClosingFirst('a', () async {
        opened = true;
        return 'new';
      });

      expect(result, OriginalKept(locksUnavailable: true));
      expect(opened, isFalse);
    });

    test("a close does nothing while the database's locks cannot be read, "
        'and still reconciles', () async {
      await addTab('a');
      await addTab('b');
      native.selected = 'a';
      db.tabDao.failLockRead = true;

      expect(
        await repository().closeTab('a'),
        CloseResult(locksUnavailable: true),
      );
      expect(native.removalRequests, isEmpty);
      expect(native.reconcileCalls, 1);
    });

    test("private tabs close while native's locks cannot be read: they "
        'cannot be locked', () async {
      container = makeContainer(
        states: {
          'p': TabState.$default('p').copyWith(tabMode: TabMode.private),
        },
      );
      await addTab('p', mode: TabMode.private);
      await addTab('a');
      native
        ..selected = 'a'
        ..throwOnLockRead = true;

      expect(
        await repository().closeTab('p'),
        CloseResult(removedTabIds: ['p']),
      );
      expect(native.private, isEmpty);
    });

    test(
      'no reconciliation runs before the session restore is complete',
      () async {
        container = makeContainer(restoreComplete: false);
        await addTab('a');
        await addTab('b');
        native
          ..selected = 'b'
          ..locked.add('a');

        await repository().closeTab('a');

        expect(native.reconcileCalls, 0);
        expect(native.locked, {'a'});
      },
    );
  });

  group('replacing a tab, closing first', () {
    test('opens and records nothing when the original is locked', () async {
      await addTab('a');
      await addTab('b');
      native.selected = 'b';
      await repository().setTabLocked('a', locked: true);
      var opened = false;

      final result = await repository().replaceTabClosingFirst('a', () async {
        opened = true;
        return 'a2';
      });

      expect(result, OriginalKept());
      expect(result.replacementTabId, isNull);
      expect(opened, isFalse);
    });

    test('replaces an unlocked original', () async {
      await addTab('a');
      await addTab('b');
      native.selected = 'b';

      final result = await repository().replaceTabClosingFirst(
        'a',
        () async => 'a2',
      );

      expect(result, TabReplaced('a2'));
    });

    // The Send Tab message's Show holds the tab as it arrived.
    test('the tab standing for a replaced one is what replaced it, and none '
        'once that closed too', () async {
      await addTab('a');
      await addTab('b');
      native.selected = 'b';
      await repository().replaceTabClosingFirst('a', () async {
        native.open.add('a2');
        return 'a2';
      });

      expect(await repository().openTabStandingFor('a'), 'a2');
      expect(await repository().openTabStandingFor('b'), 'b');

      native.open.remove('a2');
      expect(await repository().openTabStandingFor('a'), isNull);
      expect(await repository().openTabStandingFor('a2'), isNull);
    });
  });

  group('deleting a container', () {
    Future<ContainerDeletionResult> deleteWithSiteData(String id) => container
        .read(containerRepositoryProvider.notifier)
        .deleteContainer(id, deleteSiteData: true);

    test('with its site data has native delete its own storage when only an '
        'isolation group of it has a record', () async {
      await addContainer('work', contextId: 'ctx-work');
      lifecycle
        ..restrict('work', ['iso1_gone'], phase: ContextFreezePhase.releasing)
        // Its release fails again: that is no reason to keep the rest.
        ..completeDeletionFails = true;

      expect(
        await deleteWithSiteData('work'),
        ContainerDeleted(siteDataCleanupPending: true),
      );
      // By the release procedure, which removes its push subscriptions too
      // and retries at every start, not by a clear nobody confirms.
      expect(lifecycle.calls, contains('beginDeletion work [ctx-work]'));
      expect(clearedStorages, isEmpty);
      expect(
        (await lifecycle.lifecycleSnapshot()).contexts.map(
          (context) => (context.contextId, context.phase),
        ),
        contains(('ctx-work', ContextFreezePhase.releasing)),
      );
    });

    test('with its site data has native delete the storage of a container '
        'that was never frozen, written down before its row goes', () async {
      await addContainer('work', contextId: 'ctx-work');
      // Before anything is closed or deleted: a process that ends after the
      // row delete still has it.
      Map<String, String>? writtenDown;
      lifecycle.onBeginDeletion = () =>
          writtenDown = {...lifecycle.dataDeletions};

      expect(await deleteWithSiteData('work'), ContainerDeleted());
      expect(writtenDown, {'ctx-work': 'work'});
      expect(lifecycle.calls, [
        'beginDeletion work [ctx-work]',
        'completeDeletion work',
      ]);
      expect(lifecycle.dataDeletions, isEmpty);
      expect(clearedStorages, isEmpty);
    });

    test('keeps a container never frozen when the site data to delete with '
        'it could not be written down', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native.selected = 'outside';
      lifecycle.beginDeletionFails = true;

      expect(
        await deleteWithSiteData('work'),
        const ContainerDeletionNotPersisted(),
      );
      // Deleted without it, nothing would be left to retry the cleanup.
      expect(native.removalRequests, isEmpty);
      expect(
        await db.containerDao.getContainerData('work').getSingleOrNull(),
        isNotNull,
      );
      expect(lifecycle.calls, [
        'beginDeletion work [ctx-work]',
        // An earlier write of it may still be in native's memory.
        'cancelDeletion work',
      ]);
    });

    test("leaves a frozen container's own storage to native's release, "
        'which deletes its data', () async {
      await addContainer('work', contextId: 'ctx-work');
      lifecycle.restrict('work', ['ctx-work']);

      expect(await deleteWithSiteData('work'), isA<ContainerDeleted>());
      expect(clearedStorages, isEmpty);
      expect(lifecycle.calls, contains('completeDeletion work'));
    });

    test('of a container frozen since the user kept its site data closes '
        'nothing and asks again: native would delete that data', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native.selected = 'outside';
      // Frozen after the dialog read it as not frozen, or before its
      // snapshot had loaded.
      lifecycle.restrict('work', ['ctx-work']);

      expect(
        await container
            .read(containerRepositoryProvider.notifier)
            .deleteContainer('work'),
        const ContainerDeletionNeedsSiteData(),
      );
      expect(native.removalRequests, isEmpty);
      expect(lifecycle.calls, isEmpty);
      expect(
        await db.containerDao.getContainerData('work').getSingleOrNull(),
        isNotNull,
      );

      expect(await deleteWithSiteData('work'), isA<ContainerDeleted>());
      expect(lifecycle.calls, contains('completeDeletion work'));
    });

    test(
      'is refused, closing nothing, while one of its tabs is locked',
      () async {
        await addContainer('work');
        await addTab('locked', containerId: 'work');
        await addTab('other', containerId: 'work');
        await addTab('outside');
        native.selected = 'outside';
        await repository().setTabLocked('locked', locked: true);

        final result = await deletion().delete('work');

        expect(result, ContainerDeletionBlockedByLockedTabs(['locked']));
        expect(native.removalRequests, isEmpty);
        expect(
          await db.containerDao.getContainerData('work').getSingleOrNull(),
          isNotNull,
        );
      },
    );

    test(
      'is refused for a lock only native holds after a failed unlock',
      () async {
        await addContainer('work');
        await addTab('a', containerId: 'work');
        await addTab('outside');
        native.selected = 'outside';
        await repository().setTabLocked('a', locked: true);
        native
          ..throwOnUnlock = true
          ..throwOnReconcile = true;
        await repository().setTabLocked('a', locked: false);

        final result = await deletion().delete('work');

        expect(result, isA<ContainerDeletionBlockedByLockedTabs>());
        expect(native.removalRequests, isEmpty);
      },
    );

    test('is refused while an isolated Custom Tab opened into it runs, whose '
        'context only its reservation knows', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('outside');
      native
        ..selected = 'outside'
        ..customTabContextOf['ct'] = 'iso-ct';
      // No row, no record: the route its open reserved for it.
      await container.read(pendingIsolationContextsProvider.notifier).reserve([
        'iso-ct',
      ], 'work');

      final result = await deletion().delete('work');

      expect(result, const ContainerDeletionBlockedByWebApps());
      expect(
        await db.containerDao.getContainerData('work').getSingleOrNull(),
        isNotNull,
      );
    });

    test('ends the windows of the taps delivered in its own storage before '
        'it reads what runs there: kept, that storage goes the general way, '
        'and no hold would refuse them', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native.selected = 'outside';
      native.onRemove = (_) => expect(native.notificationWindowsEnded, [
        contains('ctx-work'),
      ], reason: 'ended before its tabs are closed');

      final result = await deletion().delete('work');

      expect(result, isA<ContainerDeleted>());
      expect(native.notificationWindowsEnded, [
        ['ctx-work'],
      ]);
    });

    test("keeps a notification window the user moved out of its click's "
        'container before its tab-added event, when the container is deleted '
        'before the event arrives', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addContainer('home', contextId: 'ctx-home');
      await addTab('outside');
      await addTab('p', containerId: 'home');
      container = makeContainer(selectedContainer: 'home');
      native.selected = 'outside';
      final pending = container.read(pendingIsolationContextsProvider.notifier);
      final click = await pending.reserveClick('iso1_w', 'work');
      pending.awaitClickWindow(click, const Duration(minutes: 1));
      native
        ..open.add('window')
        ..contextOf['window'] = 'iso1_w';
      isolationHolds.recordTab(click.holdId, 'window');
      // The tab list reaches Dart first: a placeholder in no container.
      await repository().handleTabListChange(
        null,
        EquatableValue(['outside', 'p', 'window']),
      );
      expect(await db.tabDao.getTabSource('window'), TabSource.syncEvent);

      // The user moves it to 'home', then deletes 'work'.
      await container
          .read(tabDataRepositoryProvider.notifier)
          .setTabParent(tabId: 'window', newParentId: 'p');
      expect(await db.tabDao.isContainerChosen('window'), isTrue);
      expect(await deletion().delete('work'), isA<ContainerDeleted>());
      expect(native.removalRequests, isNot(contains('window')));

      // Only now its tab-added event, carrying the deleted container.
      await repository().handleTabAdded(
        'window',
        contextId: 'iso1_w',
        notificationWindow: NotificationWindowFiling(
          ownerContainerId: 'work',
          holdId: click.holdId,
        ),
      );
      await pumpEventQueue();

      expect(native.open, contains('window'));
      expect(native.removalRequests, isNot(contains('window')));
      expect(
        await db.tabDao.getTabContainerId('window').getSingleOrNull(),
        'home',
      );
    });

    test('leaves open a notification window the user moved to another '
        'container before its tab mode arrived, though its click held it '
        'here', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addContainer('home', contextId: 'ctx-home');
      await addTab('outside');
      await addTab('p', containerId: 'home');
      container = makeContainer(selectedContainer: 'home');
      native.selected = 'outside';
      final pending = container.read(pendingIsolationContextsProvider.notifier);
      final click = await pending.reserveClick('iso1_w', 'work');
      pending.awaitClickWindow(click, const Duration(minutes: 1));
      native
        ..open.add('window')
        ..contextOf['window'] = 'iso1_w';
      isolationHolds.recordTab(click.holdId, 'window');
      await repository().handleTabAdded(
        'window',
        contextId: 'iso1_w',
        notificationWindow: NotificationWindowFiling(
          ownerContainerId: 'work',
          holdId: click.holdId,
        ),
      );
      expect(
        await db.tabDao.getTabContainerId('window').getSingleOrNull(),
        'work',
      );

      // The user moves it before the tab list's sync writes its tab mode.
      await container
          .read(tabDataRepositoryProvider.notifier)
          .setTabParent(tabId: 'window', newParentId: 'p');
      expect(
        await db.tabDao.getTabContainerId('window').getSingleOrNull(),
        'home',
      );

      expect(await deletion().delete('work'), isA<ContainerDeleted>());
      expect(native.open, contains('window'));
      expect(native.removalRequests, isNot(contains('window')));
      expect(
        await db.tabDao.getTabContainerId('window').getSingleOrNull(),
        'home',
      );
    });

    test('leaves open a notification window the user moved to another '
        'container before its tab mode arrived, in a group a tab of the '
        'container still runs in: no row shows the group shared yet, but it '
        'is', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addContainer('home', contextId: 'ctx-home');
      await addTab('outside');
      await addTab('p', containerId: 'home');
      // The tab whose site the notification is from stays in the container.
      await addTab(
        'sibling',
        containerId: 'work',
        mode: TabMode.isolated('iso1_w'),
      );
      container = makeContainer(selectedContainer: 'home');
      native
        ..selected = 'outside'
        ..contextOf['sibling'] = 'iso1_w';
      final pending = container.read(pendingIsolationContextsProvider.notifier);
      final click = await pending.reserveClick('iso1_w', 'work');
      pending.awaitClickWindow(click, const Duration(minutes: 1));
      native
        ..open.add('window')
        ..contextOf['window'] = 'iso1_w';
      isolationHolds.recordTab(click.holdId, 'window');
      await repository().handleTabAdded(
        'window',
        contextId: 'iso1_w',
        notificationWindow: NotificationWindowFiling(
          ownerContainerId: 'work',
          holdId: click.holdId,
        ),
      );

      // The user moves it before the tab list's sync writes its tab mode.
      await container
          .read(tabDataRepositoryProvider.notifier)
          .setTabParent(tabId: 'window', newParentId: 'p');
      expect(
        await db.tabDao.getTabContainerId('window').getSingleOrNull(),
        'home',
      );
      expect(await db.tabDao.isolationContextIdsOnlyInContainer('work'), [
        'iso1_w',
      ], reason: 'what the rows say before the tab mode arrives');

      expect(await deletion().delete('work'), isA<ContainerDeleted>());
      expect(native.removalRequests, contains('sibling'));
      expect(native.open, contains('window'));
      expect(native.removalRequests, isNot(contains('window')));
      expect(
        await db.tabDao.getTabContainerId('window').getSingleOrNull(),
        'home',
      );
    });

    test("keeps a notification window where the user moved it after its "
        "click's hold could not be read as its tab arrived: the move is "
        'recorded all the same, and the read that ends the wait leaves it '
        'there', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addContainer('home', contextId: 'ctx-home');
      await addTab('outside');
      await addTab('p', containerId: 'home');
      container = makeContainer(selectedContainer: 'home');
      native.selected = 'outside';
      final pending = container.read(pendingIsolationContextsProvider.notifier);
      final click = await pending.reserveClick('iso1_w', 'work');
      // Ends a second from now, with a read of native's holds.
      pending.awaitClickWindow(click, Duration.zero);
      native
        ..open.add('window')
        ..contextOf['window'] = 'iso1_w';
      isolationHolds
        ..recordTab(click.holdId, 'window')
        ..unreachable = true;
      await repository().handleTabAdded(
        'window',
        contextId: 'iso1_w',
        notificationWindow: NotificationWindowFiling(
          ownerContainerId: 'work',
          holdId: click.holdId,
        ),
      );
      isolationHolds.unreachable = false;

      // The user moves it while this run does not know its click's hold
      // names it.
      expect(
        await container
            .read(tabDataRepositoryProvider.notifier)
            .setTabParent(tabId: 'window', newParentId: 'p'),
        isTrue,
      );
      expect(await db.tabDao.isContainerChosen('window'), isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 1300));
      await pumpEventQueue();
      expect(
        await db.tabDao.getTabContainerId('window').getSingleOrNull(),
        'home',
      );
      expect(await db.tabDao.tabIdsChosenOutside('work', ['window']), {
        'window',
      });
    });

    test('refuses a new parent in another container for one of its tabs '
        'once it read them: the tab would be closed in the container the '
        'user put it in', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addContainer('home', contextId: 'ctx-home');
      await addTab('a', containerId: 'work');
      await addTab('p', containerId: 'home');
      await addTab('outside');
      native.selected = 'outside';
      final tabData = container.read(tabDataRepositoryProvider.notifier);
      final read = Completer<void>();
      final carryOn = Completer<void>();
      native.beforeNextLockRead = () {
        read.complete();
        return carryOn.future;
      };

      final deleting = deletion().delete('work');
      await read.future;
      final reparent = tabData.setTabParent(tabId: 'a', newParentId: 'p');
      // Or dropped under it in the tab list.
      final dropped = tabData.reorderTabs(
        movingTabIds: ['a'],
        previousTabId: 'p',
        nextTabId: null,
        parentChange: const TabParentChange.toParent('p'),
      );
      await pumpEventQueue();
      carryOn.complete();

      expect(await deleting, isA<ContainerDeleted>());
      expect(await reparent, isFalse);
      expect(await dropped, ContainerMoveResult.containerBeingDeleted);
      expect(native.removalRequests, ['a']);
      expect(native.open, contains('p'));
      expect(await db.tabDao.getTabContainerId('p').getSingleOrNull(), 'home');
      expect(await db.tabDao.getTabDataById('a').getSingleOrNull(), isNull);
    });

    test("is refused, the container as it was, when native's answer to "
        'ending its notification windows never comes, and a close waiting '
        'for it goes on', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      await addTab('other');
      native
        ..selected = 'outside'
        ..silentNotificationWindows = true;

      final deleting = deletion().delete('work');
      await pumpEventQueue();
      // A close asked for while the deletion holds the close lock.
      final closing = repository().closeTab('other');

      expect(await deleting, const ContainerDeletionWindowsUnknown());
      expect(await closing, isA<CloseResult>());
      expect(native.open, containsAll(['a', 'outside']));
      expect(native.open, isNot(contains('other')));
      expect(
        await db.containerDao.getContainerData('work').getSingleOrNull(),
        isNotNull,
      );
    });

    test('ends the window a notification click held into it may still open '
        'before it reads what runs there, and closes one that click opened, '
        'whose row has not arrived', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('outside');
      native.selected = 'outside';
      // Two taps in groups with no tab left: one whose worker has not opened
      // its window yet, one whose window runs.
      final pending = container.read(pendingIsolationContextsProvider.notifier);
      final waiting = await pending.reserveClick('iso1_waiting', 'work');
      pending.awaitClickWindow(waiting, const Duration(minutes: 1));
      final opened = await pending.reserveClick('iso1_opened', 'work');
      pending.awaitClickWindow(opened, const Duration(minutes: 1));
      native
        ..open.add('window')
        ..contextOf['window'] = 'iso1_opened';
      isolationHolds.recordTab(opened.holdId, 'window');

      final result = await deletion().delete('work');

      expect(result, isA<ContainerDeleted>());
      // No window opens on the first from now on: native ended its hold.
      expect(isolationHolds.holds.keys, isNot(contains(waiting.holdId)));
      expect(
        isolationHolds.calls,
        contains(
          'release without tab '
          '${waiting.holdId},${opened.holdId}',
        ),
      );
      expect(native.removalRequests, contains('window'));
      expect(native.open, isNot(contains('window')));
    });

    test('is refused while an isolated Custom Tab an earlier Dart run opened '
        'into it runs: native holds its context', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('outside');
      native
        ..selected = 'outside'
        ..customTabContextOf['ct'] = 'iso-ct';
      // Flutter was recreated since; this run has not read the holds yet.
      isolationHolds.seed(
        IsolationHold(
          holdId: 'open:earlier',
          contextId: 'iso-ct',
          containerId: 'work',
          lifetime: IsolationHoldLifetime.process,
        ),
      );

      final result = await deletion().delete('work');

      expect(result, const ContainerDeletionBlockedByWebApps());
      expect(
        await db.containerDao.getContainerData('work').getSingleOrNull(),
        isNotNull,
      );
    });

    test("is refused, closing nothing, while native's isolation holds cannot "
        'be read', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native.selected = 'outside';
      isolationHolds.unreachable = true;

      final result = await deletion().delete('work');

      expect(result, const ContainerDeletionWindowsUnknown());
      expect(native.removalRequests, isEmpty);
      expect(
        await db.containerDao.getContainerData('work').getSingleOrNull(),
        isNotNull,
      );
    });

    test(
      'is refused, closing nothing, while a web app runs in its storage',
      () async {
        await addContainer('work', contextId: 'ctx-work');
        await addTab('a', containerId: 'work');
        await addTab('outside');
        native
          ..selected = 'outside'
          ..contextOf['a'] = 'ctx-work'
          ..customTabContextOf['pwa'] = 'ctx-work'
          ..customTabContextOf['elsewhere'] = 'ctx-other';

        final result = await deletion().delete('work');

        expect(result, const ContainerDeletionBlockedByWebApps());
        expect(native.removalRequests, isEmpty);
        expect(
          await db.containerDao.getContainerData('work').getSingleOrNull(),
          isNotNull,
        );

        // Closed, the deletion goes ahead.
        native.customTabContextOf.remove('pwa');
        expect(await deletion().delete('work'), isA<ContainerDeleted>());
      },
    );

    test('keeps the row when a tab survives its close', () async {
      await addContainer('work');
      await addTab('stuck', containerId: 'work');
      await addTab('outside');
      native
        ..selected = 'outside'
        ..refuseRemoval.add('stuck');

      final result = await deletion().delete('work');

      expect(result, ContainerDeletionIncomplete(['stuck']));
      expect(
        await db.containerDao.getContainerData('work').getSingleOrNull(),
        isNotNull,
      );
      expect(await db.tabDao.getExistingTabIds(['stuck']).get(), ['stuck']);
    });

    test('closes its tabs and deletes it otherwise', () async {
      await addContainer('work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native.selected = 'outside';

      final result = await deletion().delete('work');

      expect(result, ContainerDeleted());
      expect(native.removalRequests, ['a']);
      expect(
        await db.containerDao.getContainerData('work').getSingleOrNull(),
        isNull,
      );
    });

    test(
      'first files a tab an earlier Dart run opened into it, which its '
      "opener's container still lists, and closes it with its tabs",
      () async {
        await addContainer('work', contextId: 'ctx-work');
        await addContainer('home', contextId: 'ctx-home');
        await addTab('outside');
        native.selected = 'outside';
        isolationHolds.seed(
          IsolationHold(
            holdId: 'open:earlier',
            contextId: 'iso-new',
            containerId: 'work',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'restarted',
          ),
        );
        // Filed with its opener by the tab list's reconciliation.
        await addTab(
          'restarted',
          containerId: 'home',
          mode: TabMode.isolated('iso-new'),
        );

        final result = await deletion().delete('work');

        expect(result, ContainerDeleted());
        expect(native.removalRequests, ['restarted']);
      },
    );

    test('waits, closing nothing, while a window a closed tab opened runs '
        'with no row on the route its open still gives it there', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      isolationHolds.seed(
        IsolationHold(
          holdId: 'open:earlier',
          contextId: 'iso-new',
          containerId: 'work',
          lifetime: IsolationHoldLifetime.open,
          tabId: 'closed',
        ),
      );
      // An earlier Dart run's open: its tab, decided in this container,
      // closed, and a window it opened runs on, whose event has not arrived.
      await addTab(
        'closed',
        containerId: 'work',
        mode: TabMode.isolated('iso-new'),
      );
      await db.tabDao.recordOpensDecided(['closed']);
      await (db.delete(db.tab)..where((tab) => tab.id.equals('closed'))).go();
      native
        ..selected = 'outside'
        ..open.remove('closed')
        ..open.add('window')
        ..contextOf['window'] = 'iso-new';

      final result = await deletion().delete('work');

      expect(result, const ContainerDeletionWaitForOperation());
      expect(native.removalRequests, isEmpty);
      expect(
        await db.containerDao.getContainerData('work').getSingleOrNull(),
        isNotNull,
      );
    });

    test('waits, closing nothing, while a tab an earlier Dart run opened into '
        'it runs without its row there', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native
        ..selected = 'outside'
        ..open.add('restarted');
      isolationHolds.seed(
        IsolationHold(
          holdId: 'open:earlier',
          contextId: 'iso-new',
          containerId: 'work',
          lifetime: IsolationHoldLifetime.open,
          tabId: 'restarted',
        ),
      );

      final result = await deletion().delete('work');

      expect(result, const ContainerDeletionWaitForOperation());
      expect(native.removalRequests, isEmpty);
      expect(
        await db.containerDao.getContainerData('work').getSingleOrNull(),
        isNotNull,
      );
    });

    test('waits, closing nothing, for a container a tab an earlier Dart run '
        'opened into another is still filed in, while a move holds its filing '
        'up', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addContainer('home', contextId: 'ctx-home');
      await addTab('a', containerId: 'home');
      await addTab('outside');
      native.selected = 'outside';
      isolationHolds.seed(
        IsolationHold(
          holdId: 'open:earlier',
          contextId: 'iso-new',
          containerId: 'work',
          lifetime: IsolationHoldLifetime.open,
          tabId: 'restarted',
        ),
      );
      await addTab(
        'restarted',
        containerId: 'home',
        mode: TabMode.isolated('iso-new'),
      );
      final moving = Completer<void>();
      final move = container
          .read(tabDataRepositoryProvider.notifier)
          .whileNoTabMoves(() => moving.future);

      final result = await deletion().delete('home');

      expect(result, const ContainerDeletionWaitForOperation());
      expect(native.removalRequests, isEmpty);
      expect(
        await db.containerDao.getContainerData('home').getSingleOrNull(),
        isNotNull,
      );
      moving.complete();
      await move;
    });

    test(
      'waits, closing nothing, for a container a tab an earlier Dart run '
      'opened into another was filed in before its tab mode arrived',
      () async {
        await addContainer('work', contextId: 'ctx-work');
        await addContainer('home', contextId: 'ctx-home');
        await addTab('a', containerId: 'home');
        await addTab('outside');
        native.selected = 'outside';
        isolationHolds.seed(
          IsolationHold(
            holdId: 'open:earlier',
            contextId: 'iso-new',
            containerId: 'work',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'restarted',
          ),
        );
        // Its event filed it with its opener; its row has no context yet.
        await addTab('restarted', containerId: 'home');

        final result = await deletion().delete('home');

        expect(result, const ContainerDeletionWaitForOperation());
        expect(native.removalRequests, isEmpty);
      },
    );

    test('waits, closing nothing, for a container a window still is in that '
        'a tab an earlier Dart run opened into another opened before it '
        'closed', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addContainer('home', contextId: 'ctx-home');
      await addTab('a', containerId: 'home');
      await addTab('outside');
      native
        ..selected = 'outside'
        ..open.add('child');
      isolationHolds.seed(
        IsolationHold(
          holdId: 'open:earlier',
          contextId: 'iso-new',
          containerId: 'work',
          lifetime: IsolationHoldLifetime.open,
          tabId: 'restarted',
        ),
      );
      // The tab is closed; the window it opened, filed with it, lives on.
      await db.tabDao.insertTab(
        'child',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('restarted'),
        containerId: const Value('home'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      final moving = Completer<void>();
      final move = container
          .read(tabDataRepositoryProvider.notifier)
          .whileNoTabMoves(() => moving.future);

      final result = await deletion().delete('home');

      expect(result, const ContainerDeletionWaitForOperation());
      expect(native.removalRequests, isEmpty);
      moving.complete();
      await move;
    });

    test('of a frozen container is recorded before anything is closed, and '
        'its contexts are released after the row went', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native.selected = 'outside';
      lifecycle.restrict('work', ['ctx-work']);

      final result = await deletion().delete('work', deleteSiteData: true);

      expect(result, ContainerDeleted());
      expect(lifecycle.calls, ['beginDeletion work', 'completeDeletion work']);
      expect(native.removalRequests, ['a']);
      expect(
        await db.containerDao.getContainerData('work').getSingleOrNull(),
        isNull,
      );
    });

    test('of a frozen container is refused while a web app runs in storage '
        'it keeps for an isolation group without tabs', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native
        ..selected = 'outside'
        ..customTabContextOf['pwa'] = 'iso1_gone';
      lifecycle.restrict('work', ['ctx-work', 'iso1_gone']);

      expect(
        await deletion().delete('work', deleteSiteData: true),
        const ContainerDeletionBlockedByWebApps(),
      );
      expect(native.removalRequests, isEmpty);
      expect(lifecycle.calls, isEmpty);
    });

    test('an isolation group of a frozen container keeps its restriction '
        'when its last tab closes', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab(
        'iso',
        containerId: 'work',
        mode: TabMode.isolated('iso1_g'),
      );
      await addTab('outside');
      native.selected = 'outside';
      lifecycle.restrict('work', ['ctx-work', 'iso1_g']);

      await repository().closeTab('iso');
      await repository().handleTabListChange(null, EquatableValue(['outside']));

      // An undo close would bring the tab back into it: it stays held.
      expect(lifecycle.calls, isNot(contains('release [iso1_g]')));
      expect(
        (await lifecycle.lifecycleSnapshot()).contexts.map((c) => c.contextId),
        contains('iso1_g'),
      );
    });

    test('of a frozen container closes nothing when its deletion cannot be '
        'recorded', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native.selected = 'outside';
      lifecycle
        ..restrict('work', ['ctx-work'])
        ..beginDeletionFails = true;

      final result = await deletion().delete('work', deleteSiteData: true);

      expect(result, const ContainerDeletionNotPersisted());
      expect(native.removalRequests, isEmpty);
      expect(
        await db.containerDao.getContainerData('work').getSingleOrNull(),
        isNotNull,
      );
    });

    test(
      'of a frozen container that keeps its row puts its phase back',
      () async {
        await addContainer('work', contextId: 'ctx-work');
        await addTab('stuck', containerId: 'work');
        await addTab('outside');
        native
          ..selected = 'outside'
          ..refuseRemoval.add('stuck');
        lifecycle.restrict('work', ['ctx-work']);

        final result = await deletion().delete('work', deleteSiteData: true);

        expect(result, ContainerDeletionIncomplete(['stuck']));
        expect(lifecycle.calls, ['beginDeletion work', 'cancelDeletion work']);
        expect(
          (await lifecycle.lifecycleSnapshot()).contexts.single.phase,
          ContextFreezePhase.frozen,
        );
      },
    );

    test(
      'of a frozen container whose close throws puts its phase back',
      () async {
        await addContainer('work', contextId: 'ctx-work');
        await addTab('a', containerId: 'work');
        await addTab('outside');
        native.selected = 'outside';
        lifecycle
          ..restrict('work', ['ctx-work'])
          // Native's locks become unreadable once the deletion is recorded.
          ..onBeginDeletion = () => native.throwOnLockRead = true;

        final result = await deletion().delete('work', deleteSiteData: true);

        expect(result, ContainerDeletionIncomplete(const []));
        expect(lifecycle.calls, ['beginDeletion work', 'cancelDeletion work']);
        expect(
          (await lifecycle.lifecycleSnapshot()).contexts.single.phase,
          ContextFreezePhase.frozen,
        );
      },
    );

    test('is refused while the frozen containers are being restored', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native.selected = 'outside';
      lifecycle.recovery = true;

      expect(
        await deletion().delete('work'),
        const ContainerDeletionRecoveryPending(),
      );
      expect(native.removalRequests, isEmpty);
      expect(lifecycle.calls, isEmpty);
    });

    test('of a frozen container is refused while it holds an isolation group '
        'a tab of another container uses, and goes through once '
        'resumed', () async {
      // After a damaged registry, the group of two containers is restored
      // under one of them.
      await addContainer('work', contextId: 'ctx-work');
      await addContainer('home', contextId: 'ctx-home');
      await addTab('w', containerId: 'work', mode: TabMode.isolated('iso1_s'));
      await addTab('h', containerId: 'home', mode: TabMode.isolated('iso1_s'));
      await addTab('outside');
      native.selected = 'outside';
      lifecycle.restrict('work', ['ctx-work', 'iso1_s']);

      // Native would delete the group's data under home's tab.
      expect(
        await deletion().delete('work', deleteSiteData: true),
        const ContainerDeletionSharedStorage(),
      );
      expect(native.removalRequests, isEmpty);
      expect(lifecycle.calls, isEmpty);

      // Resumed, it holds nothing, and the group stays home's.
      await lifecycle.resumeContexts('work');
      await container.read(containerMembershipGateProvider.notifier).refresh();

      expect(await deletion().delete('work'), ContainerDeleted());
      expect(native.removalRequests, ['w']);
      expect(native.open, containsAll(['h', 'outside']));
    });

    test('is refused while the freeze registry cannot be read', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native
        ..selected = 'outside'
        ..customTabContextOf['pwa'] = 'iso1_gone';
      lifecycle
        ..restrict('work', ['ctx-work', 'iso1_gone'])
        ..snapshotFails = true;

      // Which contexts it holds is not known: the web app in one of them
      // would be missed.
      expect(
        await deletion().delete('work'),
        const ContainerDeletionFreezeStateUnknown(),
      );
      expect(native.removalRequests, isEmpty);
      expect(lifecycle.calls, isEmpty);
    });

    test('finishes an unlock left unfinished, as every close does', () async {
      await addContainer('work');
      await addTab('a', containerId: 'work');
      await addTab('x');
      native.selected = 'x';
      await repository().setTabLocked('x', locked: true);
      native
        ..throwOnUnlock = true
        ..throwOnReconcile = true;
      await repository().setTabLocked('x', locked: false);
      expect(unlockIncomplete(), {'x'});
      native
        ..throwOnUnlock = false
        ..throwOnReconcile = false;

      expect(await deletion().delete('work'), ContainerDeleted());
      expect(native.locked, isEmpty);
      expect(unlockIncomplete(), isEmpty);
    });

    test('an isolation group of a frozen container being deleted is left to '
        'the deletion', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab(
        'iso',
        containerId: 'work',
        mode: TabMode.isolated('iso1_g'),
      );
      await addTab('outside');
      native.selected = 'outside';
      lifecycle.restrict('work', [
        'ctx-work',
        'iso1_g',
      ], phase: ContextFreezePhase.deletionPending);
      final routes =
          container.read(proxyRoutingSettingsRepositoryProvider.notifier)
              as _ProxyRoutes;

      await repository().closeTab('iso');
      await repository().handleTabListChange(null, EquatableValue(['outside']));
      expect(lifecycle.calls, isNot(contains('release [iso1_g]')));
      expect(routes.cleared, isEmpty);

      // The deletion stopped: the group stays held with the container, its
      // data kept.
      await lifecycle.cancelContextDeletion('work');
      await container.read(containerMembershipGateProvider.notifier).refresh();
      await isolationCleanup().drain();

      expect(lifecycle.calls, isNot(contains('release [iso1_g]')));
      expect(routes.cleared, isEmpty);
      expect(
        (await lifecycle.lifecycleSnapshot()).contexts.map((c) => c.contextId),
        contains('iso1_g'),
      );
    });

    test('an isolation group a web app window still uses keeps its data, '
        'and is cleaned up once the window is gone', () async {
      await addTab('iso', mode: TabMode.isolated('iso1_g'));
      await addTab('outside');
      native
        ..selected = 'outside'
        ..customTabContextOf['pwa'] = 'iso1_g';
      final routes =
          container.read(proxyRoutingSettingsRepositoryProvider.notifier)
              as _ProxyRoutes;

      await repository().closeTab('iso');
      await repository().handleTabListChange(null, EquatableValue(['outside']));
      expect(clearedContexts, isEmpty);

      native.customTabContextOf.remove('pwa');
      await isolationCleanup().drain();

      expect(clearedContexts, ['iso1_g']);
      // Its own route goes in a later run.
      expect(routes.cleared, isEmpty);
      expect(retiredRoutes(), ['iso1_g']);
    });

    test('the last containers of an isolation group are forgotten once its '
        'data is deleted', () async {
      await addTab('iso', mode: TabMode.isolated('iso1_g'));
      await addTab('outside');
      native
        ..selected = 'outside'
        ..customTabContextOf['pwa'] = 'iso1_g';
      final owners = container.read(storageOwnersProvider.notifier);

      await repository().closeTab('iso');
      await repository().handleTabListChange(null, EquatableValue(['outside']));
      // Kept for a page its web app window opens.
      expect(await owners.lastContainersOf('iso1_g'), [null]);

      native.customTabContextOf.remove('pwa');
      await isolationCleanup().drain();

      expect(await owners.lastContainersOf('iso1_g'), isNull);
    });

    test('an isolation group native released with its record is not '
        'cleared again, and one without a record is', () async {
      await addTab('kept', mode: TabMode.isolated('iso1_g'));
      await addTab('plain', mode: TabMode.isolated('iso2_g'));
      await addTab('outside');
      native.selected = 'outside';
      // A release left over from an earlier Resume: native deletes its data
      // with an acknowledgment, and lifts it. Cleared again afterwards, a
      // web app opened in it meanwhile would lose its session.
      lifecycle.restrict(null, ['iso1_g'], phase: ContextFreezePhase.releasing);

      await repository().closeTabs(['kept', 'plain']);
      await repository().handleTabListChange(null, EquatableValue(['outside']));

      expect(lifecycle.calls, contains('release [iso1_g]'));
      expect(clearedContexts, ['iso2_g']);
    });

    test('an isolation group a web app window kept from its cleanup is '
        'cleaned up after a restart too', () async {
      await addTab('iso', mode: TabMode.isolated('iso1_g'));
      await addTab('outside');
      native
        ..selected = 'outside'
        ..customTabContextOf['pwa'] = 'iso1_g';
      await repository().closeTab('iso');
      await repository().handleTabListChange(null, EquatableValue(['outside']));
      await pumpEventQueue();

      // The next process: the group has no tab row left, and nothing of the
      // last one's memory.
      container = makeContainer();
      native.customTabContextOf.remove('pwa');
      await isolationCleanup().drain();

      expect(clearedContexts, ['iso1_g']);
      expect(isolationCleanup().state, isEmpty);
      expect(retiredRoutes(), ['iso1_g']);
    });

    test('an isolation group whose cleanup fails holds up no other, and is '
        'tried again', () async {
      await addTab('iso1', mode: TabMode.isolated('iso1_g'));
      await addTab('iso2', mode: TabMode.isolated('iso2_g'));
      await addTab('outside');
      native.selected = 'outside';
      db.tabDao.failGroupCountOf.add('iso1_g');
      final routes =
          container.read(proxyRoutingSettingsRepositoryProvider.notifier)
              as _ProxyRoutes;

      await repository().closeTabs(['iso1', 'iso2']);
      await repository().handleTabListChange(null, EquatableValue(['outside']));
      expect(clearedContexts, ['iso2_g']);

      db.tabDao.failGroupCountOf.clear();
      await isolationCleanup().drain();

      expect(clearedContexts, ['iso2_g', 'iso1_g']);
      expect(routes.cleared, isEmpty);
      expect(retiredRoutes(), ['iso2_g', 'iso1_g']);
    });

    test('an isolation group emptied before the frozen containers are '
        'restored is cleaned up once they are', () async {
      await addTab('iso', mode: TabMode.isolated('iso1_g'));
      await addTab('outside');
      native.selected = 'outside';
      lifecycle.recovery = true;
      final routes =
          container.read(proxyRoutingSettingsRepositoryProvider.notifier)
              as _ProxyRoutes;

      await repository().closeTab('iso');
      await repository().handleTabListChange(null, EquatableValue(['outside']));
      expect(routes.cleared, isEmpty);

      lifecycle.recovery = false;
      await container.read(containerMembershipGateProvider.notifier).refresh();
      await isolationCleanup().drain();

      expect(clearedContexts, ['iso1_g']);
      expect(routes.cleared, isEmpty);
      expect(retiredRoutes(), ['iso1_g']);
    });

    test('of a frozen container whose data could not be deleted yet says the '
        'cleanup is pending', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('outside');
      native.selected = 'outside';
      lifecycle
        ..restrict('work', ['ctx-work'])
        ..completeDeletionFails = true;

      final result = await deletion().delete('work', deleteSiteData: true);

      expect(result, ContainerDeleted(siteDataCleanupPending: true));
      expect(
        await db.containerDao.getContainerData('work').getSingleOrNull(),
        isNull,
      );
    });

    test('closes the tabs the engine runs in its cookie store, an empty '
        "container's too", () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('outside');
      // Opened natively a moment ago: no row, no event yet.
      native
        ..selected = 'outside'
        ..open.add('popup')
        ..contextOf['popup'] = 'ctx-work';

      final result = await deletion().delete('work');

      expect(result, ContainerDeleted());
      expect(native.removalRequests, ['popup']);
      expect(native.open, {'outside'});
    });

    test('is refused while a tab is being added to it', () async {
      await addContainer('work');
      await addTab('outside');
      native.selected = 'outside';
      final gate = container.read(containerMembershipGateProvider.notifier);

      // An addition in flight: past its decision, its row not written yet.
      final adding = Completer<void>();
      final addition = gate.whileChanging(['work'], () => adding.future);
      await Future<void>.delayed(Duration.zero);

      expect(
        await deletion().delete('work'),
        const ContainerDeletionWaitForOperation(),
      );
      expect(
        await db.containerDao.getContainerData('work').getSingleOrNull(),
        isNotNull,
      );

      adding.complete();
      await addition;
      expect(await deletion().delete('work'), ContainerDeleted());
    });

    test('takes no new tab, and no undo, while it runs', () async {
      await addContainer('work');
      await addTab('outside');
      native.selected = 'outside';
      final gate = container.read(containerMembershipGateProvider.notifier);

      final release = Completer<void>();
      final deleting = gate.whileDeleting('work', () => release.future);
      await Future<void>.delayed(Duration.zero);

      expect(gate.isBeingDeleted('work'), isTrue);
      await expectLater(
        gate.whileChanging(['work'], () async {}),
        throwsA(isA<ContainerBeingDeletedException>()),
      );
      // Changes to other containers, and to no container, go on.
      await gate.whileChanging(['other', null], () async {});
      expect(
        await deletion().delete('work'),
        const ContainerDeletionWaitForOperation(),
      );
      expect(await repository().undoClose(), UndoCloseOutcome.refused);

      release.complete();
      await deleting;
      expect(gate.isBeingDeleted('work'), isFalse);
      await gate.whileChanging(['work'], () async {});
    });

    test('a tab aimed at a container deleted after it was looked up is '
        'refused, and the engine is not asked', () async {
      await addContainer('work');
      await addTab('source');
      final looked = await db.containerDao
          .getContainerData('work')
          .getSingleOrNull();
      // The deletion finished between the lookup and the reservation, so the
      // gate has nothing in flight to refuse it with.
      await db.tabDao.deleteContainerIfOnlyClosedTabs('work', closedTabIds: {});

      await expectLater(
        repository().duplicateTab(
          selectTabId: 'source',
          containerData: looked,
          selectTab: false,
        ),
        throwsA(isA<ContainerBeingDeletedException>()),
      );
    });

    test(
      'a change nested in another passes and hands everything back',
      () async {
        final gate = container.read(containerMembershipGateProvider.notifier);

        final result = await gate.whileChanging([
          'work',
        ], () => gate.whileChanging(['work'], () async => 'reopened'));

        expect(result, 'reopened');
        expect(await gate.whileDeleting('work', () async => true), isTrue);
      },
    );
  });

  group('windows opened while a container is deleted', () {
    test(
      "are closed with it, for a container sharing the default cookie store",
      () async {
        await addContainer('work');
        await addTab('a', containerId: 'work');
        await addTab('outside');
        native.selected = 'outside';
        // 'a' opens a window just as it is closed; its event arrives while
        // the deletion runs. Native has no context to find it by.
        Future<void>? added;
        native.onRemove = (ids) {
          if (ids.contains('a') && added == null) {
            native.open.add('popup');
            added = repository().handleTabAdded('popup', openerId: 'a');
          }
        };

        final result = await deletion().delete('work');

        expect(result, ContainerDeleted());
        expect(native.open, {'outside'});
        await added;
        expect(native.open, {'outside'});
      },
    );

    test('are closed with it in the contexts of its isolated tabs, and no '
        'tab outside it is', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab(
        'iso',
        containerId: 'work',
        mode: const IsolatedTabMode('iso1_a'),
      );
      await addTab(
        'shared',
        containerId: 'work',
        mode: const IsolatedTabMode('iso1_b'),
      );
      // Moved out of the container, it kept its isolation context.
      await addTab('elsewhere', mode: const IsolatedTabMode('iso1_b'));
      await addTab('outside');
      native
        ..selected = 'outside'
        ..contextOf.addAll({
          'iso': 'iso1_a',
          'shared': 'iso1_b',
          'elsewhere': 'iso1_b',
        })
        // Opened by 'iso' a moment ago: no row, no event yet.
        ..open.add('popup')
        ..contextOf['popup'] = 'iso1_a';

      final result = await deletion().delete('work');

      expect(result, ContainerDeleted());
      expect(native.open, {'outside', 'elsewhere'});
    });

    test('are closed once it is over when it went through', () async {
      await addContainer('work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native.selected = 'outside';
      final gate = container.read(containerMembershipGateProvider.notifier);
      final release = Completer<void>();
      final deleting = gate.whileDeleting('work', () => release.future);
      await pumpEventQueue();

      // Its event arrives after the deletion's last look at the tabs.
      native.open.add('popup');
      final added = repository().handleTabAdded('popup', openerId: 'a');
      await pumpEventQueue();

      expect(gate.tabsOpenedDuringDeletion('work'), {'popup'});
      expect(await db.tabDao.getExistingTabIds(['popup']).get(), ['popup']);
      expect(
        await db.tabDao.getTabContainerId('popup').getSingleOrNull(),
        isNull,
      );
      expect(native.open, contains('popup'));

      await db.tabDao.deleteContainerIfOnlyClosedTabs(
        'work',
        closedTabIds: {'a'},
      );
      release.complete();
      await deleting;
      await added;

      expect(native.open, isNot(contains('popup')));
    });

    test('a window such a window opens is closed with it too', () async {
      await addContainer('work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native.selected = 'outside';
      // The refused window's row names no container, so the window it opens
      // can only be told apart by what the deletion remembers.
      Future<void>? added;
      native.onRemove = (ids) {
        if (ids.contains('a') && added == null) {
          native.open.add('popup');
          added = repository().handleTabAdded('popup', openerId: 'a').then((_) {
            native.open.add('grandchild');
            return repository().handleTabAdded('grandchild', openerId: 'popup');
          });
        }
      };

      final result = await deletion().delete('work');

      expect(result, ContainerDeleted());
      await added;
      expect(native.open, {'outside'});
    });

    test('a window reported after its opener went with the container is '
        'closed', () async {
      await addContainer('work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native.selected = 'outside';
      expect(await deletion().delete('work'), ContainerDeleted());
      // The cascade took the opener's row.
      expect(await db.tabDao.getExistingTabIds(['a']).get(), isEmpty);

      native.open.add('late');
      await repository().handleTabAdded('late', openerId: 'a');

      expect(native.open, {'outside'});
      // Undone, it would come back into the deleted container's storage,
      // with no container left to route it.
      expect(native.undoHistory, isEmpty);
    });

    test('are filed into it when its deletion did not go through', () async {
      await addContainer('work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native.selected = 'outside';
      final gate = container.read(containerMembershipGateProvider.notifier);
      final release = Completer<void>();
      final deleting = gate.whileDeleting('work', () => release.future);
      await pumpEventQueue();

      native.open.add('popup');
      final added = repository().handleTabAdded('popup', openerId: 'a');
      await pumpEventQueue();
      release.complete();
      await deleting;
      await added;

      expect(native.open, contains('popup'));
      expect(
        await db.tabDao.getTabContainerId('popup').getSingleOrNull(),
        'work',
      );
    });

    test('stay where the user moved them while its deletion ran, when it '
        'did not go through', () async {
      await addContainer('work');
      await addContainer('home');
      await addTab('a', containerId: 'work');
      await addTab('h', containerId: 'home');
      await addTab('outside');
      native.selected = 'outside';
      final gate = container.read(containerMembershipGateProvider.notifier);
      final release = Completer<void>();
      final deleting = gate.whileDeleting('work', () => release.future);
      await pumpEventQueue();

      native.open.add('popup');
      final added = repository().handleTabAdded('popup', openerId: 'a');
      await pumpEventQueue();
      expect(
        await db.tabDao.getTabContainerId('popup').getSingleOrNull(),
        isNull,
      );
      // The user moves it while it waits to be filed.
      await container
          .read(tabDataRepositoryProvider.notifier)
          .setTabParent(tabId: 'popup', newParentId: 'h');
      expect(
        await db.tabDao.getTabContainerId('popup').getSingleOrNull(),
        'home',
      );

      release.complete();
      await deleting;
      await added;

      expect(native.open, contains('popup'));
      expect(
        await db.tabDao.getTabContainerId('popup').getSingleOrNull(),
        'home',
      );
    });
  });

  group('windows whose opener has no row', () {
    test('go into the container the opener closed in', () async {
      await addContainer('work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native.selected = 'outside';
      await repository().closeTab('a');
      await db.tabDao.syncTabs(retainTabIds: ['outside']);

      native.open.add('late');
      await repository().handleTabAdded('late', openerId: 'a');

      expect(native.open, contains('late'));
      expect(
        await db.tabDao.getTabContainerId('late').getSingleOrNull(),
        'work',
      );
    });

    test('of an isolated opener whose container was decided go into the '
        'container it closed in', () async {
      await addContainer('work');
      await addTab('a', containerId: 'work', mode: TabMode.isolated('iso'));
      // An open native holds names it: its decision outlives its row, which
      // the recently closed list leaves out.
      await db.tabDao.recordOpensDecided(['a']);
      await (db.delete(db.tab)..where((tab) => tab.id.equals('a'))).go();
      native.open.remove('a');

      native.open.add('late');
      await repository().handleTabAdded('late', openerId: 'a');

      expect(native.open, contains('late'));
      expect(
        await db.tabDao.getTabContainerId('late').getSingleOrNull(),
        'work',
      );
    });

    test('of an opener that closes between the look at its row and the '
        "window's insert go into the container it closed in", () async {
      // Read with its row in place; gone by the time the window's row is
      // written.
      var closed = false;
      container = makeContainer(
        gate: () => _HookedGate(() async {
          await (db.delete(db.tab)..where((tab) => tab.id.equals('a'))).go();
          native.open.remove('a');
          closed = true;
        }),
      );
      await addContainer('work');
      await addTab('a', containerId: 'work', mode: TabMode.isolated('iso'));
      await db.tabDao.recordOpensDecided(['a']);

      native.open.add('late');
      await repository().handleTabAdded('late', openerId: 'a');

      expect(closed, isTrue);
      expect(native.open, contains('late'));
      expect(
        await db.tabDao.getTabContainerId('late').getSingleOrNull(),
        'work',
      );
    });

    test('of an unassigned opener stay unassigned', () async {
      await addContainer('work');
      await addTab('u');
      native.open.add('child');

      await repository().handleTabAdded('child', openerId: 'u');

      expect(
        await db.tabDao.getTabContainerId('child').getSingleOrNull(),
        isNull,
      );
    });
  });

  group('tabs an extension opens', () {
    test('go into the selected container, unless it is frozen: its freeze '
        'would not stop them', () async {
      await addContainer('work', contextId: 'ctx-work');
      container = makeContainer(selectedContainer: 'work');
      native.open.add('ext1');

      await repository().handleTabAdded('ext1');
      expect(
        await db.tabDao.getTabContainerId('ext1').getSingleOrNull(),
        'work',
      );

      lifecycle.restrict('work', ['ctx-work']);
      await container.read(containerMembershipGateProvider.notifier).refresh();
      native.open.add('ext2');

      await repository().handleTabAdded('ext2');
      expect(
        await db.tabDao.getTabContainerId('ext2').getSingleOrNull(),
        isNull,
      );
    });
  });

  group("tabs with no opener that run in a container's storage", () {
    // The page a notification's service worker opens, in the storage of the
    // container whose site it came from, whichever container is on screen.
    test('belong to that container, not the selected one', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addContainer('play', contextId: 'ctx-play');
      container = makeContainer(selectedContainer: 'play');
      native.open.add('notified');

      await repository().handleTabAdded('notified', contextId: 'ctx-work');

      expect(
        await db.tabDao.getTabContainerId('notified').getSingleOrNull(),
        'work',
      );
    });

    test('of an isolation group belong to the container of its tabs', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addContainer('play', contextId: 'ctx-play');
      await addTab(
        'iso',
        containerId: 'work',
        mode: TabMode.isolated('iso1_g'),
      );
      container = makeContainer(selectedContainer: 'play');
      native.open.add('notified');

      await repository().handleTabAdded('notified', contextId: 'iso1_g');

      expect(
        await db.tabDao.getTabContainerId('notified').getSingleOrNull(),
        'work',
      );
    });

    test(
      'in the default storage still go into the selected container',
      () async {
        await addContainer('work', contextId: 'ctx-work');
        container = makeContainer(selectedContainer: 'work');
        native.open.add('notified');

        await repository().handleTabAdded('notified', contextId: null);

        expect(
          await db.tabDao.getTabContainerId('notified').getSingleOrNull(),
          'work',
        );
      },
    );

    test(
      'of a context no container uses fall back to the selected one',
      () async {
        await addContainer('work', contextId: 'ctx-work');
        container = makeContainer(selectedContainer: 'work');
        native.open.add('notified');

        await repository().handleTabAdded('notified', contextId: 'ctx-gone');

        expect(
          await db.tabDao.getTabContainerId('notified').getSingleOrNull(),
          'work',
        );
      },
    );

    test('of an isolation group go by the tabs it has, also when none of '
        'them is in a container', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addContainer('play', contextId: 'ctx-play');
      container = makeContainer(selectedContainer: 'play');
      await addTab('a', containerId: 'work', mode: TabMode.isolated('iso1_g'));
      await addTab('b', mode: TabMode.isolated('iso1_g'));
      // 'a' closes; 'b', moved out of the container, stays in the group.
      container
          .read(storageOwnersProvider.notifier)
          .rememberDeletedTabs(
            (await db.tabDao.syncTabs(
              retainTabIds: ['b'],
            )).deletedIsolationContainers,
          );
      native.open.add('notified');

      await repository().handleTabAdded(
        'notified',
        contextId: 'iso1_g',
        // The click's approval named no container: its group has no tab
        // left in one when it was delivered.
        notificationWindow: NotificationWindowFiling(
          ownerContainerId: null,
          holdId: null,
        ),
      );

      // Filed under 'work', it would give the whole group that route.
      expect(
        await db.tabDao.getTabContainerId('notified').getSingleOrNull(),
        isNull,
      );
    });

    test("of an isolation group go into the container of their click's hold, "
        'which native recorded the tab on, and that hold waits for their row '
        'from then on', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addContainer('play', contextId: 'ctx-play');
      container = makeContainer(selectedContainer: 'play');
      // The group has no tab left, and nothing remembers the container of
      // its last one: by its tabs, the page would go in no container. The
      // click was delivered with a hold in 'work'.
      final pending = container.read(pendingIsolationContextsProvider.notifier);
      final [click] = await pending.reserve(['iso1_g'], 'work');
      pending.awaitClickWindow(click, const Duration(minutes: 1));
      isolationHolds.recordTab(click.holdId, 'notified');
      native.open.add('notified');

      await repository().handleTabAdded(
        'notified',
        contextId: 'iso1_g',
        notificationWindow: NotificationWindowFiling(
          ownerContainerId: 'work',
          holdId: click.holdId,
        ),
      );

      expect(
        await db.tabDao.getTabContainerId('notified').getSingleOrNull(),
        'work',
      );
      // Its hold stands for the tab until the row carries the group.
      expect(isolationHolds.holds.keys, [click.holdId]);
      expect(pending.isOpening('iso1_g'), isTrue);
    });

    test('are closed with their container when it is being deleted', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addContainer('play', contextId: 'ctx-play');
      container = makeContainer(selectedContainer: 'play');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native.selected = 'outside';
      final gate = container.read(containerMembershipGateProvider.notifier);
      final release = Completer<void>();
      final deleting = gate.whileDeleting('work', () => release.future);
      await pumpEventQueue();

      native.open.add('notified');
      final added = repository().handleTabAdded(
        'notified',
        contextId: 'ctx-work',
        notificationWindow: NotificationWindowFiling(
          ownerContainerId: 'work',
          holdId: null,
        ),
      );
      await pumpEventQueue();

      // Told to the deletion, as a window of one of its pages is.
      expect(gate.tabsOpenedDuringDeletion('work'), {'notified'});

      await db.tabDao.deleteContainerIfOnlyClosedTabs(
        'work',
        closedTabIds: {'a'},
      );
      release.complete();
      await deleting;
      await added;

      // Not left running in the deleted container's storage.
      expect(native.open, isNot(contains('notified')));
    });

    test('belong to that container when the tab list sync wrote their row '
        'first', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addContainer('play', contextId: 'ctx-play');
      container = makeContainer(selectedContainer: 'play');
      await addTab('outside');
      native
        ..selected = 'outside'
        ..open.add('notified');

      // The tab list reaches Dart before the tab added event: a placeholder.
      await repository().handleTabListChange(
        null,
        EquatableValue(['outside', 'notified']),
      );
      expect(await db.tabDao.getTabSource('notified'), TabSource.syncEvent);

      await repository().handleTabAdded(
        'notified',
        contextId: 'ctx-work',
        notificationWindow: NotificationWindowFiling(
          ownerContainerId: 'work',
          holdId: null,
        ),
      );

      expect(
        await db.tabDao.getTabContainerId('notified').getSingleOrNull(),
        'work',
      );
    });

    test('are told to a deletion of their container when the tab list sync '
        'wrote their row first', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addContainer('play', contextId: 'ctx-play');
      container = makeContainer(selectedContainer: 'play');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native
        ..selected = 'outside'
        ..open.add('notified');
      await repository().handleTabListChange(
        null,
        EquatableValue(['a', 'outside', 'notified']),
      );
      final gate = container.read(containerMembershipGateProvider.notifier);
      final release = Completer<void>();
      final deleting = gate.whileDeleting('work', () => release.future);
      await pumpEventQueue();

      final added = repository().handleTabAdded(
        'notified',
        contextId: 'ctx-work',
        notificationWindow: NotificationWindowFiling(
          ownerContainerId: 'work',
          holdId: null,
        ),
      );
      await pumpEventQueue();

      expect(gate.tabsOpenedDuringDeletion('work'), {'notified'});

      await db.tabDao.deleteContainerIfOnlyClosedTabs(
        'work',
        closedTabIds: {'a'},
      );
      release.complete();
      await deleting;
      await added;

      expect(native.open, isNot(contains('notified')));
    });

    test('a tab the app added keeps its row', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addContainer('play', contextId: 'ctx-play');
      container = makeContainer(selectedContainer: 'play');
      await addTab('added', containerId: 'play');

      await repository().handleTabAdded('added', contextId: 'ctx-work');

      expect(
        await db.tabDao.getTabContainerId('added').getSingleOrNull(),
        'play',
      );
    });
  });

  group('the page a notification click opens', () {
    // The engine creates and selects it on its own, so nothing in Dart picks
    // it the way a tab the user chose lifts a "stay on home": the startup home
    // target latches it over a cold start's session before the click is
    // handed to the engine, and the home button sets it. Native says which
    // tab it is: the one its service worker delegate opened.
    setUp(() async {
      await addContainer('work', contextId: 'ctx-work');
      container = makeContainer(selectedContainer: 'work');
    });

    bool homeForced() => container.read(forceBrowserHomeProvider);

    void latchHome() =>
        container.read(forceBrowserHomeProvider.notifier).request();

    /// The window of a click whose approval put it in [ownerContainerId],
    /// none when null, carried by its tab-added event.
    Future<void> openedByWorker(
      String tabId, {
      String? contextId,
      String? ownerContainerId,
    }) => repository().handleTabAdded(
      tabId,
      contextId: contextId,
      notificationWindow: NotificationWindowFiling(
        ownerContainerId: ownerContainerId,
        holdId: null,
      ),
    );

    test('lifts a latched home once it is filed', () async {
      native.open.add('notified');
      latchHome();

      await openedByWorker(
        'notified',
        contextId: 'ctx-work',
        ownerContainerId: 'work',
      );

      expect(homeForced(), isFalse);
    });

    test(
      'its click named no container for belongs to none, not the selected one',
      () async {
        native.open.add('notified');

        await openedByWorker('notified');

        expect(
          await db.tabDao.getTabContainerId('notified').getSingleOrNull(),
          isNull,
        );
      },
    );

    // Known limitation D11 (deferred by the recovery plan's revision 5):
    // the storage moved to 'play' between the click and its window. The
    // window still goes where the click's approval said, which splits the
    // storage between two containers until a move refuses or revokes that.
    test(
      "goes in the container its click named, whoever its storage's "
      'tabs say owns it now: never looked up again (I1; D11 limitation)',
      () async {
        await addContainer('play', contextId: 'ctx-play');
        // The group's tabs are all in 'play' now; the click was held into
        // 'work'.
        await addTab(
          'sibling',
          containerId: 'play',
          mode: TabMode.isolated('iso1_g'),
        );
        native.open.add('notified');
        await pumpEventQueue();
        int reads() =>
            isolationHolds.calls.where((call) => call == 'read').length;
        final readsBefore = reads();

        await openedByWorker(
          'notified',
          contextId: 'iso1_g',
          ownerContainerId: 'work',
        );

        expect(
          await db.tabDao.getTabContainerId('notified').getSingleOrNull(),
          'work',
        );
        expect(
          reads(),
          readsBefore,
          reason: "no read of native's holds decides it",
        );
      },
    );

    test("in a container's own storage, named none by its click, stays in "
        'none: the decision is not second-guessed', () async {
      await addContainer('play', contextId: 'ctx-play');
      native.open.add('notified');

      await openedByWorker('notified', contextId: 'ctx-play');

      expect(
        await db.tabDao.getTabContainerId('notified').getSingleOrNull(),
        isNull,
      );
    });

    test('whose container went before its event is closed with it, and '
        'lifts no latched home', () async {
      native
        ..open.addAll(['outside', 'notified'])
        ..selected = 'outside';
      await addTab('outside');
      latchHome();

      await openedByWorker(
        'notified',
        contextId: 'ctx-deleted',
        ownerContainerId: 'deleted',
      );

      expect(native.open, isNot(contains('notified')));
      expect(homeForced(), isTrue);
    });

    test('does not lift it for a tab no service worker opened', () async {
      native.open.add('ext');
      latchHome();

      await repository().handleTabAdded('ext', contextId: 'ctx-work');

      expect(homeForced(), isTrue);
    });

    test(
      'lifts it for every such tab, however late and however many',
      () async {
        // Nothing is waited for or used up: a second tap's page, or a slow
        // worker's, is the click's page as much as the first.
        native.open.addAll(['first', 'second']);
        latchHome();

        await openedByWorker('first');
        expect(homeForced(), isFalse);

        latchHome();
        await openedByWorker('second');
        expect(homeForced(), isFalse);
      },
    );

    test('is not a tab a page opened, which has an opener', () async {
      await addTab('a');
      native.open.add('popup');
      latchHome();

      await repository().handleTabAdded('popup', openerId: 'a');

      expect(homeForced(), isTrue);
    });

    group('asks for the browser to come forward', () {
      BrowserRevealKind? requested() =>
          container.read(browserRevealRequestsProvider);

      test('once it is filed', () async {
        native.open.add('notified');

        await openedByWorker(
          'notified',
          contextId: 'ctx-work',
          ownerContainerId: 'work',
        );

        expect(requested(), BrowserRevealKind.opened);
      });

      test('not for a tab no service worker opened', () async {
        native.open.add('ext');

        await repository().handleTabAdded('ext', contextId: 'ctx-work');

        expect(requested(), isNull);
      });

      test('not for one whose container went before its event', () async {
        native.open.add('notified');

        await openedByWorker(
          'notified',
          contextId: 'ctx-deleted',
          ownerContainerId: 'deleted',
        );

        expect(requested(), isNull);
      });

      test(
        'not for one its container refuses while it is being deleted',
        () async {
          native
            ..open.addAll(['outside', 'notified'])
            ..selected = 'outside';
          await addTab('outside');
          final release = Completer<void>();
          final deleting = container
              .read(containerMembershipGateProvider.notifier)
              .whileDeleting('work', () => release.future);
          await Future<void>.delayed(Duration.zero);

          var settled = false;
          final run = openedByWorker(
            'notified',
            contextId: 'ctx-work',
            ownerContainerId: 'work',
          ).whenComplete(() => settled = true);
          await pumpEventQueue();
          expect(
            settled,
            isFalse,
            reason: 'refused, it waits for the deletion',
          );

          release.complete();
          await deleting;
          await run;

          expect(requested(), isNull);
        },
      );
    });
  });

  test('an isolated tab carrying a context whose data is being deleted is '
      'not opened into another container, nor into none', () async {
    await addContainer('work', contextId: 'ctx-work');
    await addContainer('home', contextId: 'ctx-home');
    final release = await container
        .read(containerMembershipGateProvider.notifier)
        .holdClearing('work', ['ctx-work', 'iso1_g']);
    addTearDown(release);
    final home = (await db.containerDao
        .getContainerData('home')
        .getSingleOrNull())!;

    for (final selection in [
      TabContainerSelection.specific(home),
      const TabContainerSelection.unassigned(),
    ]) {
      await expectLater(
        repository().addTab(
          url: Uri.parse('https://g.example/'),
          tabMode: TabMode.isolated('iso1_g'),
          containerSelection: selection,
          selectTab: false,
        ),
        throwsA(isA<ContainerStorageClearingException>()),
      );
    }
    expect(native.added, isEmpty);
  });

  test('Recently Closed brings no tab back into a container whose data is '
      'being deleted, and keeps it on the list', () async {
    await addContainer('work', contextId: 'ctx-work');
    await addTab('a', containerId: 'work');
    await addTab('outside');
    native
      ..selected = 'outside'
      ..contextOf['a'] = 'ctx-work';
    await repository().closeTab('a');
    await repository().handleTabListChange(null, EquatableValue(['outside']));
    expect(
      (await db.tabDao.closedTabContainers(['a']))['a']?.containerId,
      'work',
    );
    final release = await container
        .read(containerMembershipGateProvider.notifier)
        .holdClearing('work', ['ctx-work']);
    addTearDown(release);

    await expectLater(
      repository().restoreClosedTab(
        RecentlyClosedTab(
          id: 'a',
          url: 'https://a.example/',
          title: 'a',
          lastAccess: 0,
        ),
        selectTab: false,
      ),
      throwsA(isA<ContainerStorageClearingException>()),
    );

    expect(native.open, {'outside'});
    expect(
      (await db.tabDao.closedTabContainers(['a']))['a']?.containerId,
      'work',
    );
  });

  group('undo close and a frozen container', () {
    Future<void> closeIsolatedTab() async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab(
        'iso',
        containerId: 'work',
        mode: TabMode.isolated('iso1_g'),
      );
      await addTab('outside');
      native
        ..selected = 'outside'
        ..contextOf['iso'] = 'iso1_g';
      await repository().closeTab('iso');
      // The last tab of its group: its row, and with it the group, left the
      // container.
      await repository().handleTabListChange(null, EquatableValue(['outside']));
    }

    for (final byStorage in [false, true]) {
      test('does not bring a tab back into storage whose data is being '
          'deleted, ${byStorage ? 'found by its storage, a clear of another '
                    "container's deleting it" : 'found by its container'}, '
          'and leaves the undo to be tried again', () async {
        await closeIsolatedTab();
        final gate = container.read(containerMembershipGateProvider.notifier);
        final release = byStorage
            ? await gate.holdClearing('home', ['ctx-home', 'iso1_g'])
            : await gate.holdClearing('work', ['ctx-work']);

        expect(await repository().undoClose(), UndoCloseOutcome.refused);

        expect(native.open, {'outside'});
        expect(native.undoHistory, ['iso']);
        expect(container.read(containerFreezeNoticesProvider), [
          isA<PageNotOpened>().having(
            (notice) => notice.refusal,
            'refusal',
            isA<ContainerStorageClearingException>().having(
              (refusal) => refusal.containerId,
              'containerId',
              byStorage ? 'home' : 'work',
            ),
          ),
        ]);

        release();
        final undo = repository().undoClose();
        await pumpEventQueue();
        expect(native.undoHistory, isEmpty);
        expect(native.open, contains('iso'));
        await repository().handleTabListChange(
          null,
          EquatableValue(['outside', 'iso']),
        );
        expect(await undo, UndoCloseOutcome.reopened);
      });
    }

    test('does not bring an isolated tab back into a container frozen since, '
        'whose freeze does not hold its storage', () async {
      await closeIsolatedTab();
      lifecycle.restrict('work', ['ctx-work']);
      await container.read(containerMembershipGateProvider.notifier).refresh();

      expect(await repository().undoClose(), UndoCloseOutcome.refused);

      expect(native.open, {'outside'});
      expect(native.undoHistory, ['iso']);
      expect(container.read(containerFreezeNoticesProvider), [
        isA<PageNotOpened>().having(
          (notice) => notice.refusal,
          'refusal',
          isA<ContainerFrozenException>(),
        ),
      ]);
    });

    test('does not bring it back into storage whose release has begun, '
        'whose data is being deleted', () async {
      await closeIsolatedTab();
      lifecycle
        ..restrict('work', ['ctx-work'])
        ..restrict('work', ['iso1_g'], phase: ContextFreezePhase.releasing);
      await container.read(containerMembershipGateProvider.notifier).refresh();

      expect(await repository().undoClose(), UndoCloseOutcome.refused);

      expect(native.open, {'outside'});
      expect(native.undoHistory, ['iso']);
    });

    test('does not bring it back into storage whose release did not '
        'finish, though its container resumed since', () async {
      await closeIsolatedTab();
      // A Resume released the group first, which failed: it waits for its
      // data to be deleted, which the next start retries, while the
      // container itself runs again.
      lifecycle.restrict('work', [
        'iso1_g',
      ], phase: ContextFreezePhase.releasing);
      await container.read(containerMembershipGateProvider.notifier).refresh();

      expect(await repository().undoClose(), UndoCloseOutcome.refused);

      expect(native.open, {'outside'});
      expect(native.undoHistory, ['iso']);
      expect(container.read(containerFreezeNoticesProvider), [
        isA<UndoWaitsForSiteDataDeletion>(),
      ]);
    });

    test("does not run beside a Resume's release of isolation groups, "
        'which has not marked them yet', () async {
      await closeIsolatedTab();
      lifecycle.restrict('work', ['ctx-work', 'iso1_g']);
      final gate = container.read(containerMembershipGateProvider.notifier);
      await gate.refresh();
      final release = Completer<void>();
      unawaited(gate.whileReleasing(() => release.future));

      expect(await repository().undoClose(), UndoCloseOutcome.refused);
      expect(native.open, {'outside'});
      expect(native.undoHistory, ['iso']);

      release.complete();
      await pumpEventQueue();
      final undo = repository().undoClose();
      await pumpEventQueue();
      await repository().handleTabListChange(
        null,
        EquatableValue(['outside', 'iso']),
      );
      expect(await undo, UndoCloseOutcome.reopened);
    });

    test('brings it back when the freeze holds its storage: it stays '
        'frozen', () async {
      await closeIsolatedTab();
      lifecycle.restrict('work', ['ctx-work', 'iso1_g']);
      await container.read(containerMembershipGateProvider.notifier).refresh();

      final undo = repository().undoClose();
      await pumpEventQueue();
      await repository().handleTabListChange(
        null,
        EquatableValue(['outside', 'iso']),
      );

      expect(await undo, UndoCloseOutcome.reopened);
      expect(
        await db.tabDao.getTabContainerId('iso').getSingleOrNull(),
        'work',
      );
    });
  });

  group('undo close and the undo history', () {
    test('a close between the check and the undo has the new tabs checked '
        'and undone, rather than an older tab reopened', () async {
      await addTab('a');
      await addTab('b');
      await addTab('outside');
      native.selected = 'outside';
      await repository().closeTab('a');
      // 'b' closes right after the undo read what there is to undo.
      native.afterPendingUndoRead = () {
        native.open.remove('b');
        native.undoHistory
          ..clear()
          ..add('b');
      };

      final undo = repository().undoClose();
      await pumpEventQueue();
      await repository().handleTabListChange(
        null,
        EquatableValue(['outside', 'b']),
      );

      expect(await undo, UndoCloseOutcome.reopened);
      expect(native.open, containsAll(['outside', 'b']));
      expect(native.open, isNot(contains('a')));
    });
  });

  group('undo close and container deletion', () {
    test('a deletion waits for a pending undo to land', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native
        ..selected = 'outside'
        ..contextOf['a'] = 'ctx-work';
      await repository().closeTab('a');
      // The close is synced: 'a' has no row until the undo's sync.
      await repository().handleTabListChange(null, EquatableValue(['outside']));

      // Native answers once 'a' is back; the app knows which container it is
      // back in once the tab list change has been synced into its row.
      final undo = repository().undoClose();
      await pumpEventQueue();
      expect(
        await deletion().delete('work'),
        const ContainerDeletionWaitForOperation(),
      );

      await repository().handleTabListChange(
        null,
        EquatableValue(['outside', 'a']),
      );
      expect(await undo, UndoCloseOutcome.reopened);

      expect(await deletion().delete('work'), ContainerDeleted());
      expect(native.open, {'outside'});
    });

    test('a second undo leaves the first one to land on its own', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('a', containerId: 'work');
      await addTab('b', containerId: 'work');
      await addTab('outside');
      native.selected = 'outside';
      await repository().closeTab('a');
      await repository().handleTabListChange(
        null,
        EquatableValue(['outside', 'b']),
      );
      final first = repository().undoClose();
      await pumpEventQueue();
      await repository().closeTab('b');
      final second = repository().undoClose();
      await pumpEventQueue();

      await repository().handleTabListChange(
        null,
        EquatableValue(['outside', 'a', 'b']),
      );

      // Not after the 30 s backstop: deletion is allowed again at once.
      expect(
        await first.timeout(const Duration(seconds: 5)),
        UndoCloseOutcome.reopened,
      );
      expect(
        await second.timeout(const Duration(seconds: 5)),
        UndoCloseOutcome.reopened,
      );
      expect(await deletion().delete('work'), ContainerDeleted());
    });

    test('a deletion leaves nothing for an undo to reopen', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native
        ..selected = 'outside'
        ..contextOf['a'] = 'ctx-work';

      expect(await deletion().delete('work'), ContainerDeleted());

      expect(await repository().undoClose(), UndoCloseOutcome.nothingToUndo);
      expect(native.open, {'outside'});
    });

    test('a tab closed in it just before is not reopened into its cookie '
        'store', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native
        ..selected = 'outside'
        ..contextOf['a'] = 'ctx-work';
      await repository().closeTab('a');
      // Its row synced away: the container is empty.
      await db.tabDao.syncTabs(retainTabIds: ['outside']);

      expect(await deletion().delete('work'), ContainerDeleted());

      expect(await repository().undoClose(), UndoCloseOutcome.nothingToUndo);
      expect(native.open, {'outside'});
    });

    test('a tab of a container sharing the default cookie store comes back '
        'under no container', () async {
      await addContainer('work');
      await addTab('a', containerId: 'work');
      await addTab('outside');
      native.selected = 'outside';
      await repository().closeTab('a');
      await db.tabDao.syncTabs(retainTabIds: ['outside']);
      expect(await deletion().delete('work'), ContainerDeleted());

      final undo = repository().undoClose();
      await pumpEventQueue();
      // The row kept for the undo pointed at the deleted container.
      await repository().handleTabListChange(
        null,
        EquatableValue(['outside', 'a']),
      );

      expect(await undo, UndoCloseOutcome.reopened);
      expect(await db.tabDao.getExistingTabIds(['a']).get(), ['a']);
      expect(await db.tabDao.getTabContainerId('a').getSingleOrNull(), isNull);
    });
  });

  group('the tab list sync', () {
    test('keeps the row of a tab opened after the list was taken, and drops '
        'the row of one the engine closed', () async {
      await addTab('a');
      await addTab('b');
      // The list is from before "b" opened, and arrives after its row.
      await repository().handleTabListChange(null, EquatableValue(['a']));
      expect(
        await db.tabDao.getExistingTabIds(['a', 'b']).get(),
        unorderedEquals(['a', 'b']),
      );

      native.open.remove('a');
      await repository().handleTabListChange(null, EquatableValue(['a', 'b']));
      expect(await db.tabDao.getExistingTabIds(['a', 'b']).get(), ['b']);
    });
  });

  group('isolation context cleanup', () {
    test('leaves a group a tab is being opened into with its data and its '
        'own route, and cleans it up once that open is over', () async {
      final pending = container.read(pendingIsolationContextsProvider.notifier);
      final routes =
          container.read(proxyRoutingSettingsRepositoryProvider.notifier)
              as _ProxyRoutes;
      // As "Clear data, reopen tabs" does: the group's last tab is closed,
      // and reopened into it.
      final reservation = (await pending.reserve(['iso1_g'], 'work')).single;

      isolationCleanup().add('iso1_g');
      await isolationCleanup().drain();
      expect(clearedContexts, isEmpty);
      expect(routes.cleared, isEmpty);
      expect(container.read(isolationContextCleanupProvider), ['iso1_g']);

      // The open failed: nothing uses the group any more.
      pending.release(reservation);
      await isolationCleanup().drain();
      expect(clearedContexts, ['iso1_g']);
      expect(routes.cleared, isEmpty);
      expect(retiredRoutes(), ['iso1_g']);
      expect(container.read(isolationContextCleanupProvider), isEmpty);
    });

    test("drops a group's own route only in another native process, not on a "
        'new Dart run: a worker of the group can outlive its tabs', () async {
      await addTab('iso', mode: TabMode.isolated('iso1_g'));
      await addTab('outside');
      native.selected = 'outside';
      await repository().closeTab('iso');
      await repository().handleTabListChange(null, EquatableValue(['outside']));
      await isolationCleanup().drain();
      _ProxyRoutes routes() =>
          container.read(proxyRoutingSettingsRepositoryProvider.notifier)
              as _ProxyRoutes;
      expect(routes().cleared, isEmpty);
      expect(retiredRoutes(), ['iso1_g']);
      await pumpEventQueue();

      // Flutter recreated, Gecko's process the same: the route stays.
      container = makeContainer();
      await isolationCleanup().drain();
      expect(routes().cleared, isEmpty);
      expect(retiredRoutes(), ['iso1_g']);
      await pumpEventQueue();

      // Another native process.
      nativeProcessToken = 'process-2';
      container = makeContainer();
      await isolationCleanup().drain();

      expect(routes().cleared, ['iso1_g']);
      expect(retiredRoutes(), isEmpty);
    });

    test(
      'a group whose data clear fails stays queued, its route kept',
      () async {
        _RecordingBrowserData.failContexts.add('iso1_g');

        isolationCleanup().add('iso1_g');
        await isolationCleanup().drain();
        expect(container.read(isolationContextCleanupProvider), ['iso1_g']);
        expect(retiredRoutes(), isEmpty);

        _RecordingBrowserData.failContexts.clear();
        await isolationCleanup().drain();
        expect(clearedContexts, ['iso1_g']);
        expect(container.read(isolationContextCleanupProvider), isEmpty);
        expect(retiredRoutes(), ['iso1_g']);
      },
    );

    test('keeps the route of a group in use again by the next run', () async {
      isolationCleanup().add('iso1_g');
      await isolationCleanup().drain();
      expect(retiredRoutes(), ['iso1_g']);
      await pumpEventQueue();

      // An undo close brought its tab back, in another native process.
      nativeProcessToken = 'process-2';
      container = makeContainer();
      await addTab('iso', mode: TabMode.isolated('iso1_g'));
      await isolationCleanup().drain();

      expect(
        (container.read(proxyRoutingSettingsRepositoryProvider.notifier)
                as _ProxyRoutes)
            .cleared,
        isEmpty,
      );
      expect(retiredRoutes(), isEmpty);
    });
    test('cleans up a group whose reservation only holds its route, as an '
        "isolated Custom Tab's does", () async {
      final pending = container.read(pendingIsolationContextsProvider.notifier);
      await pending.hold((await pending.reserve(['iso1_ct'], 'work')).single);

      isolationCleanup().add('iso1_ct');
      await isolationCleanup().drain();

      expect(clearedContexts, ['iso1_ct']);
      expect(container.read(isolationContextCleanupProvider), isEmpty);
      // The route stays: the context may still make requests.
      expect(container.read(pendingIsolationContextsProvider), {
        'iso1_ct': {'work'},
      });
    });
  });

  group("clearing a container's data with its tabs reopened", () {
    Future<List<TabSummary>> containerTabs(String id) => container
        .read(tabDataRepositoryProvider.notifier)
        .getContainerTabsData(id);

    test('leaves the data of a group alone that a notification window the '
        'user moved to another container before its tab mode arrived runs '
        'in: no row shows the group shared yet, but it is', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addContainer('home', contextId: 'ctx-home');
      await addTab('outside');
      await addTab('p', containerId: 'home');
      await db.tabDao.insertTab(
        'sibling',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('work'),
        url: Value(Uri.parse('https://sibling.example/')),
        tabMode: Value(TabMode.isolated('iso1_w')),
      );
      container = makeContainer(selectedContainer: 'home');
      native
        ..selected = 'outside'
        ..open.add('sibling')
        ..contextOf['sibling'] = 'iso1_w';
      final pending = container.read(pendingIsolationContextsProvider.notifier);
      final click = await pending.reserveClick('iso1_w', 'work');
      pending.awaitClickWindow(click, const Duration(minutes: 1));
      native
        ..open.add('window')
        ..contextOf['window'] = 'iso1_w';
      isolationHolds.recordTab(click.holdId, 'window');
      await repository().handleTabAdded(
        'window',
        contextId: 'iso1_w',
        notificationWindow: NotificationWindowFiling(
          ownerContainerId: 'work',
          holdId: click.holdId,
        ),
      );

      // The user moves it before the tab list's sync writes its tab mode.
      await container
          .read(tabDataRepositoryProvider.notifier)
          .setTabParent(tabId: 'window', newParentId: 'p');
      expect(await db.tabDao.isolationContextIdsOnlyInContainer('work'), [
        'iso1_w',
      ], reason: 'what the rows say before the tab mode arrives');
      // Held by a freeze, the reopened tab waits for no route.
      lifecycle.restrict('work', ['ctx-work', 'iso1_w']);
      await container.read(containerMembershipGateProvider.notifier).refresh();

      List<String>? owned;
      await repository().closeAndReopenContainerTabs(
        (await db.containerDao.getContainerData('work').getSingleOrNull())!,
        await containerTabs('work'),
        whileClosed: (contexts) async => owned = contexts,
      );

      expect(owned, isEmpty);
      expect(native.removalRequests, contains('sibling'));
      expect(native.open, contains('window'));
      expect(
        await db.tabDao.getTabContainerId('window').getSingleOrNull(),
        'home',
      );
    });

    test('closes nothing when a tab could not come back', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('a', containerId: 'work');
      await addTab(
        'iso',
        containerId: 'work',
        mode: TabMode.isolated('iso1_g'),
      );
      // Frozen without the isolation group: it would bring a new context in.
      lifecycle.restrict('work', ['ctx-work']);
      var cleared = false;

      await expectLater(
        repository().closeAndReopenContainerTabs(
          (await db.containerDao.getContainerData('work').getSingleOrNull())!,
          await containerTabs('work'),
          whileClosed: (_) async => cleared = true,
        ),
        throwsA(isA<ContainerFrozenException>()),
      );
      expect(cleared, isFalse);
      expect(native.open, containsAll(['a', 'iso']));
      expect(native.removalRequests, isEmpty);
    });

    test('reopens an isolated tab into storage the freeze holds, without '
        'waiting for its route', () async {
      await addContainer('work', contextId: 'ctx-work');
      await db.tabDao.insertTab(
        'iso',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('work'),
        url: Value(Uri.parse('https://iso.example/')),
        tabMode: Value(TabMode.isolated('iso1_g')),
      );
      native.open.add('iso');
      lifecycle.restrict('work', ['ctx-work', 'iso1_g']);

      await repository().closeAndReopenContainerTabs(
        (await db.containerDao.getContainerData('work').getSingleOrNull())!,
        await containerTabs('work'),
        whileClosed: (_) async {},
      );

      expect(native.added.single.contextId, 'iso1_g');
      expect(
        await db.tabDao.getTabMode('added-0').getSingleOrNull(),
        TabMode.isolated('iso1_g'),
      );
    });

    test('reopens what it closed, under the nearest parent still open, also '
        'when the clear fails', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('locked', containerId: 'work');
      await repository().setTabLocked('locked', locked: true);
      await db.tabDao.insertTab(
        'child',
        source: TabSource.manual,
        parentId: const Value('locked'),
        containerId: const Value('work'),
        url: Value(Uri.parse('https://child.example/')),
      );
      native.open.add('child');
      await db.tabDao.insertTab(
        'grandchild',
        source: TabSource.manual,
        parentId: const Value('child'),
        containerId: const Value('work'),
        url: Value(Uri.parse('https://grandchild.example/')),
      );
      native.open.add('grandchild');

      await expectLater(
        repository().closeAndReopenContainerTabs(
          (await db.containerDao.getContainerData('work').getSingleOrNull())!,
          await containerTabs('work'),
          whileClosed: (_) => Future.error(StateError('clear failed')),
        ),
        throwsStateError,
      );

      expect(native.open, contains('locked'));
      expect(native.open, isNot(contains('child')));
      expect(
        {for (final tab in native.added) tab.url: tab.parentId},
        {
          'https://child.example/': 'locked',
          'https://grandchild.example/': 'locked',
        },
      );
      expect(
        native.added.map((tab) => tab.contextId),
        everyElement('ctx-work'),
      );
      expect(
        await db.tabDao.getTabContainerId('added-0').getSingleOrNull(),
        'work',
      );
    });

    // S1 (pre-ship run 2026-12-10): reloaded at once, a container of 40
    // sites or isolated groups started 40 content processes, and the 41st
    // aborted the app (GeckoView has 40).
    test('reopens its tabs without loading them: each loads when it is first '
        'shown', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('a', containerId: 'work');
      await addTab('b', containerId: 'work');
      await addTab(
        'iso',
        containerId: 'work',
        mode: TabMode.isolated('iso1_g'),
      );
      lifecycle.restrict('work', ['ctx-work', 'iso1_g']);

      await repository().closeAndReopenContainerTabs(
        (await db.containerDao.getContainerData('work').getSingleOrNull())!,
        await containerTabs('work'),
        whileClosed: (_) async {},
      );

      expect(native.added, hasLength(3));
      expect(native.added.map((tab) => tab.startLoading), everyElement(false));
    });

    test('no tab moves while a step that needs the tabs where they are '
        'runs', () async {
      await addContainer('work');
      await addTab('a', containerId: 'work');
      // A move reads the selected tab.
      container = makeContainer(noSelectedTab: true);
      final tabData = container.read(tabDataRepositoryProvider.notifier);
      final release = Completer<void>();

      final held = tabData.whileNoTabMoves(() => release.future);
      final move = tabData.unassignContainer('a');
      await pumpEventQueue();
      expect(await db.tabDao.getTabContainerId('a').getSingleOrNull(), 'work');

      release.complete();
      await held;
      expect(await move, ContainerMoveResult.moved);
      expect(await db.tabDao.getTabContainerId('a').getSingleOrNull(), isNull);
    });

    test(
      'a new parent waits too: it takes the tab into its container',
      () async {
        await addContainer('work');
        await addContainer('home');
        await addTab('a', containerId: 'work');
        await addTab('p', containerId: 'home');
        final tabData = container.read(tabDataRepositoryProvider.notifier);
        final release = Completer<void>();

        final held = tabData.whileNoTabMoves(() => release.future);
        final reparent = tabData.setTabParent(tabId: 'a', newParentId: 'p');
        await pumpEventQueue();
        expect(
          await db.tabDao.getTabContainerId('a').getSingleOrNull(),
          'work',
        );

        release.complete();
        await held;
        expect(await reparent, isTrue);
        expect(
          await db.tabDao.getTabContainerId('a').getSingleOrNull(),
          'home',
        );
      },
    );

    test('leaves a tab that moved to another container since the tabs were '
        'read', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addContainer('home', contextId: 'ctx-home');
      await addTab('a', containerId: 'work');
      await addTab(
        'iso',
        containerId: 'work',
        mode: TabMode.isolated('iso1_g'),
      );
      final tabs = await containerTabs('work');
      // Moved meanwhile, keeping its id.
      await (db.update(db.tab)..where((tab) => tab.id.equals('iso'))).write(
        const TabCompanion(containerId: Value('home')),
      );
      lifecycle.restrict('work', ['ctx-work', 'iso1_g']);
      Map<String, Set<String>>? reservedWhileClosed;
      List<String>? owned;

      await repository().closeAndReopenContainerTabs(
        (await db.containerDao.getContainerData('work').getSingleOrNull())!,
        tabs,
        whileClosed: (contexts) async {
          owned = contexts;
          reservedWhileClosed = container.read(
            pendingIsolationContextsProvider,
          );
        },
      );

      expect(native.open, contains('iso'));
      expect(native.removalRequests, ['a']);
      expect(native.added.map((tab) => tab.contextId), ['ctx-work']);
      // Its context runs in home now: work's route was never lent to it,
      // and its data is not work's to clear.
      expect(reservedWhileClosed, isNot(contains('iso1_g')));
      expect(owned, isEmpty);
    });

    test('lets no tab move until the clear is done: a locked tab stays open, '
        'and moved meanwhile with its storage, an isolated one would lose '
        'its data to the clear', () async {
      await addContainer('work');
      await addTab('a', containerId: 'work');
      // A move reads the selected tab.
      container = makeContainer(noSelectedTab: true);
      await repository().setTabLocked('a', locked: true);
      final tabData = container.read(tabDataRepositoryProvider.notifier);
      final clearStarted = Completer<void>();
      final clearing = Completer<void>();
      var moved = false;

      final reopen = repository().closeAndReopenContainerTabs(
        (await db.containerDao.getContainerData('work').getSingleOrNull())!,
        await containerTabs('work'),
        whileClosed: (_) {
          clearStarted.complete();
          return clearing.future;
        },
      );
      await clearStarted.future;
      // From outside the close, as the user's move comes.
      final move = tabData.unassignContainer('a');
      unawaited(move.then((_) => moved = true));
      await pumpEventQueue();
      expect(moved, isFalse);
      expect(await db.tabDao.getTabContainerId('a').getSingleOrNull(), 'work');

      clearing.complete();
      await reopen;
      expect(await move, ContainerMoveResult.moved);
      expect(await db.tabDao.getTabContainerId('a').getSingleOrNull(), isNull);
    });

    test('a clear Gecko has not ended in time holds only its container: the '
        'tabs are not reopened into its storage, a move out of it and an '
        'open into it are refused until Gecko ends it, and moves elsewhere '
        'go on', () async {
      await addContainer('work');
      await addContainer('home');
      await addTab('a', containerId: 'work');
      await addTab('locked', containerId: 'work');
      await addTab('b', containerId: 'home');
      // A move reads the selected tab.
      container = makeContainer(noSelectedTab: true);
      await repository().setTabLocked('locked', locked: true);
      final tabData = container.read(tabDataRepositoryProvider.notifier);
      final gate = container.read(containerMembershipGateProvider.notifier);
      final work = (await db.containerDao
          .getContainerData('work')
          .getSingleOrNull())!;
      void Function()? release;

      final failure = await repository()
          .closeAndReopenContainerTabs(
            work,
            await containerTabs('work'),
            whileClosed: (_) async {
              // As `BrowserDataService.clearContainerStorage` leaves it.
              release = await gate.holdClearing('work', const []);
              throw const ContainerDataClearPendingException('work');
            },
          )
          .then<TabsNotReopenedException?>(
            (_) => null,
            onError: (Object error) => error as TabsNotReopenedException,
          );

      expect(failure, isNotNull);
      expect(
        failure!.clearFailure?.$1,
        isA<ContainerDataClearPendingException>(),
      );
      expect(failure.tabs, hasLength(1));
      expect(native.added, isEmpty);
      expect(native.removalRequests, ['a']);
      // Out of the container whose storage is being deleted: refused, and
      // not held up; elsewhere: moved.
      expect(
        await tabData.unassignContainer('locked'),
        ContainerMoveResult.containerStorageClearing,
      );
      expect(await tabData.unassignContainer('b'), ContainerMoveResult.moved);
      // Retry, as the message offers it.
      await expectLater(
        repository().addMultipleTabs(
          tabs: failure.tabs,
          containerSelection: TabContainerSelection.specific(work),
        ),
        throwsA(isA<ContainerStorageClearingException>()),
      );
      expect(native.added, isEmpty);

      // Gecko confirms the clear ended.
      release!();
      await pumpEventQueue();
      await repository().addMultipleTabs(
        tabs: failure.tabs,
        containerSelection: TabContainerSelection.specific(work),
      );
      expect(native.added, hasLength(1));
      expect(
        await tabData.unassignContainer('locked'),
        ContainerMoveResult.moved,
      );
    });

    test("clears the isolation contexts only the container's tabs use, "
        'which the reopened tabs come back into', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addContainer('home', contextId: 'ctx-home');
      await addTab(
        'iso',
        containerId: 'work',
        mode: TabMode.isolated('iso1_g'),
      );
      await addTab(
        'shared-work',
        containerId: 'work',
        mode: TabMode.isolated('iso1_shared'),
      );
      await addTab(
        'shared-home',
        containerId: 'home',
        mode: TabMode.isolated('iso1_shared'),
      );
      lifecycle.restrict('work', ['ctx-work', 'iso1_g', 'iso1_shared']);
      List<String>? owned;

      await repository().closeAndReopenContainerTabs(
        (await db.containerDao.getContainerData('work').getSingleOrNull())!,
        await containerTabs('work'),
        whileClosed: (contexts) async => owned = contexts,
      );

      expect(owned, ['iso1_g']);
      expect(
        native.added.map((tab) => tab.contextId),
        containsAll(['iso1_g', 'iso1_shared']),
      );
    });

    test('keeps the data of an isolation group a web app window runs in, '
        'which the reopened tab comes back into', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab(
        'iso',
        containerId: 'work',
        mode: TabMode.isolated('iso1_g'),
      );
      await addTab(
        'iso-app',
        containerId: 'work',
        mode: TabMode.isolated('iso1_app'),
      );
      native.customTabContextOf['pwa'] = 'iso1_app';
      lifecycle.restrict('work', ['ctx-work', 'iso1_g', 'iso1_app']);
      List<String>? owned;

      await repository().closeAndReopenContainerTabs(
        (await db.containerDao.getContainerData('work').getSingleOrNull())!,
        await containerTabs('work'),
        whileClosed: (contexts) async => owned = contexts,
      );

      expect(owned, ['iso1_g']);
      expect(
        native.added.map((tab) => tab.contextId),
        containsAll(['iso1_g', 'iso1_app']),
      );
    });

    test('reads which isolation groups are its own under the hold of the '
        'storage the clear may delete: an open let in before, which shares '
        "one with another container, is waited for, and that group's data "
        'stays', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addContainer('home', contextId: 'ctx-home');
      await addTab(
        'iso',
        containerId: 'work',
        mode: TabMode.isolated('iso1_g'),
      );
      lifecycle.restrict('work', ['ctx-work', 'iso1_g']);
      final gate = container.read(containerMembershipGateProvider.notifier);
      final opening = Completer<void>();
      // An open into home in the group, let in before the clear starts, its
      // tab not there yet.
      final open = gate.whileChanging(
        ['home'],
        refusedWhileClearing: true,
        contextIds: ['iso1_g'],
        () async {
          await opening.future;
          await addTab(
            'shared',
            containerId: 'home',
            mode: TabMode.isolated('iso1_g'),
          );
          native.contextOf['shared'] = 'iso1_g';
        },
      );
      await pumpEventQueue();
      List<String>? owned;

      final clear = repository().closeAndReopenContainerTabs(
        (await db.containerDao.getContainerData('work').getSingleOrNull())!,
        await containerTabs('work'),
        whileClosed: (contexts) async => owned = contexts,
      );
      await pumpEventQueue();
      expect(owned, isNull);
      expect(native.removalRequests, isEmpty);
      // Another open into the group is refused from now on.
      await expectLater(
        gate.whileChanging(
          ['home'],
          refusedWhileClearing: true,
          contextIds: ['iso1_g'],
          () async {},
        ),
        throwsA(isA<ContainerStorageClearingException>()),
      );

      opening.complete();
      await open;
      await clear;

      expect(owned, isEmpty);
      expect(native.removalRequests, ['iso']);
      // Free again once the clear is done.
      await gate.whileChanging(
        ['home'],
        refusedWhileClearing: true,
        contextIds: ['iso1_g'],
        () async {},
      );
    });

    test(
      'hands the tabs back for a retry when they cannot be reopened',
      () async {
        await addContainer('work', contextId: 'ctx-work');
        await db.tabDao.insertTab(
          'a',
          source: TabSource.manual,
          parentId: const Value(null),
          containerId: const Value('work'),
          url: Value(Uri.parse('https://a.example/')),
        );
        native.open.add('a');
        native.failAddTabs = true;

        final failure = await repository()
            .closeAndReopenContainerTabs(
              (await db.containerDao
                  .getContainerData('work')
                  .getSingleOrNull())!,
              await containerTabs('work'),
              whileClosed: (_) async {},
            )
            .then<TabsNotReopenedException?>((_) => null)
            .catchError((Object error) => error as TabsNotReopenedException);

        expect(failure?.tabs.map((tab) => tab.url), ['https://a.example/']);
        expect(failure?.clearFailure, isNull);
        expect(native.open, isNot(contains('a')));
      },
    );

    test('keeps the route of an isolated tab the engine was asked to reopen '
        'and failed: it may run although its id never came back', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab(
        'iso',
        containerId: 'work',
        mode: TabMode.isolated('iso1_g'),
      );
      native.open.add('iso');
      native.failAddTabs = true;
      // Held by the freeze: its reopening does not wait for its route, and
      // fails at the engine.
      lifecycle.restrict('work', ['ctx-work', 'iso1_g']);

      final failure = await repository()
          .closeAndReopenContainerTabs(
            (await db.containerDao.getContainerData('work').getSingleOrNull())!,
            await containerTabs('work'),
            whileClosed: (_) async {},
          )
          .then<Object?>((_) => null)
          .catchError((Object error) => error);

      expect(failure, isA<TabsNotReopenedException>());
      expect(isolationHolds.containersOf('iso1_g'), {'work'});
      expect(isolationHolds.lifetimesOf('iso1_g'), {
        IsolationHoldLifetime.process,
      });
    });

    test('carries a failed clear when the tabs cannot be reopened either, '
        'so it is not taken for done', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('a', containerId: 'work');
      native.failAddTabs = true;
      final clearError = StateError('clear failed');

      final failure = await repository()
          .closeAndReopenContainerTabs(
            (await db.containerDao.getContainerData('work').getSingleOrNull())!,
            await containerTabs('work'),
            whileClosed: (_) => Future.error(clearError),
          )
          .then<TabsNotReopenedException?>((_) => null)
          .catchError((Object error) => error as TabsNotReopenedException);

      expect(failure?.tabs, hasLength(1));
      expect(failure?.clearFailure?.$1, same(clearError));
    });

    test('closes the tabs it opened again when their rows cannot be written, '
        'so a retry opens no second copy', () async {
      await addContainer('work', contextId: 'ctx-work');
      await addTab('a', containerId: 'work');
      await addTab(
        'iso',
        containerId: 'work',
        mode: TabMode.isolated('iso1_g'),
      );
      final tabs = await containerTabs('work');
      // Held by the freeze: the isolated tab's reopening does not wait for
      // its route.
      lifecycle.restrict('work', ['ctx-work', 'iso1_g']);
      await db.customStatement(
        'CREATE TEMP TRIGGER fail_tab_insert BEFORE INSERT ON tab '
        "BEGIN SELECT RAISE(ABORT, 'row write failed'); END",
      );

      final failure = await repository()
          .closeAndReopenContainerTabs(
            (await db.containerDao.getContainerData('work').getSingleOrNull())!,
            tabs,
            whileClosed: (_) async {},
          )
          .then<TabsNotReopenedException?>((_) => null)
          .catchError((Object error) => error as TabsNotReopenedException);

      expect(failure?.tabs, hasLength(2));
      expect(native.added, hasLength(2));
      expect(native.unsavedRemovals, unorderedEquals(['added-0', 'added-1']));
      expect(native.open, isNot(contains('added-0')));
      expect(native.open, isNot(contains('added-1')));
    });
  });
}

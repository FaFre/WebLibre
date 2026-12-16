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

import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:riverpod/experimental/persist.dart';
import 'package:weblibre/features/geckoview/domain/entities/states/tab.dart';
import 'package:weblibre/features/geckoview/domain/providers/restore_complete.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_list.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/startup_browsing_data_cleanup.dart';
import 'package:weblibre/features/geckoview/features/split_view/domain/entities/split_pair.dart';
import 'package:weblibre/features/geckoview/features/split_view/domain/providers/saved_split_pairs.dart';
import 'package:weblibre/features/geckoview/features/split_view/domain/providers/split_view.dart';
import 'package:weblibre/features/geckoview/features/split_view/domain/services/split_view_native_sync.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/pending_isolation_contexts.dart';
import 'package:weblibre/features/user/data/providers.dart';

class _RestoreComplete extends BrowserRestoreComplete {
  @override
  bool build() => false;

  void complete() => state = true;
}

class _TabList extends TabList {
  final List<String> initial;

  _TabList(this.initial);

  @override
  EquatableValue<List<String>> build() => EquatableValue(initial);

  void close(String tabId) =>
      state = EquatableValue([...state.value]..remove(tabId));
}

class _TabStates extends TabStates {
  final Map<String, TabState> initial;

  _TabStates(this.initial);

  @override
  Map<String, TabState> build() => initial;

  @override
  bool isClosed(String tabId) => false;

  @override
  Future<TabState?> awaitContentState(
    String tabId, {
    Duration timeout = const Duration(seconds: 10),
  }) async => state[tabId];
}

class _TabRepository extends TabRepository {
  final routing = <String, Completer<bool>>{};

  @override
  void build() {}

  @override
  Future<bool> ensureRoutingReady(String tabId) async =>
      await routing[tabId]?.future ?? true;
}

class _Cleanup extends StartupBrowsingDataCleanup {
  Future<void> _running = Future.value();

  // ignore: use_setters_to_change_properties
  void runUntil(Future<void> done) => _running = done;

  @override
  Future<void> waitUntilDone() => _running;
}

class _Sync extends SplitViewNativeSync {
  @override
  SplitViewState build() => SplitViewState(
    epoch: 'test',
    revision: 0,
    minPaneWidthDp: 280,
    minPaneHeightDp: 200,
    dragMinPaneWidthDp: 120,
    dragMinPaneHeightDp: 100,
    dividerColorArgb: 0,
    gripColorArgb: 0,
    dragPreviewColorArgb: 0,
    placeholderColorArgb: 0,
    onPlaceholderColorArgb: 0,
    labels: SplitViewLabels(
      dividerDescription: '',
      dividerOptionsAction: '',
      crashedTitle: '',
      crashedReload: '',
      sleepingTitle: '',
      sleepingWake: '',
      frozenTitle: '',
      frozenResume: '',
      frozenContainers: const [],
    ),
  );

  bool _delivers = true;

  /// From now on native takes nothing that is pushed to it.
  void fail() => _delivers = false;

  @override
  Future<bool> flush() async => _delivers;
}

/// One run of the app, on [storage] kept from the last one, with [tabIds] open
/// in the engine. Tabs whose id starts with `p` are private.
class _Run {
  final _restoreComplete = _RestoreComplete();
  final cleanup = _Cleanup();
  final tabs = _TabRepository();
  final sync = _Sync();
  final _TabList _tabList;
  late final ProviderContainer container;

  _Run(Storage<String, String> storage, List<String> tabIds)
    : _tabList = _TabList(tabIds) {
    container = ProviderContainer(
      overrides: [
        riverpodDatabaseStorageProvider.overrideWith((ref) => storage),
        browserRestoreCompleteProvider.overrideWith(() => _restoreComplete),
        startupBrowsingDataCleanupProvider.overrideWith(() => cleanup),
        engineTabIdsProvider.overrideWithValue(() async => tabIds),
        tabListProvider.overrideWith(() => _tabList),
        tabStatesProvider.overrideWith(
          () => _TabStates({
            for (final id in tabIds)
              id: TabState.$default(id).copyWith(
                tabMode: id.startsWith('p') ? TabMode.private : TabMode.regular,
                hasContentState: true,
              ),
          }),
        ),
        tabRepositoryProvider.overrideWith(() => tabs),
        splitViewNativeSyncProvider.overrideWith(() => sync),
      ],
    );
    addTearDown(container.dispose);
    container
      ..listen(splitViewReconciliationProvider, (_, _) {})
      ..listen(splitViewPersistenceProvider, (_, _) {});
  }

  SplitViewController get split =>
      container.read(splitViewControllerProvider.notifier);

  SplitPair? get pair => container.read(splitViewControllerProvider);

  Future<void> restoreTabs() async {
    _restoreComplete.complete();
    await pumpEventQueue();
  }

  void closeTab(String tabId) => _tabList.close(tabId);

  Future<void> quit() async {
    await pumpEventQueue();
    container.dispose();
  }
}

(String, String)? _members(SplitPair? pair) =>
    pair == null ? null : (pair.firstTabId, pair.secondTabId);

void main() {
  late Storage<String, String> storage;

  setUp(() => storage = Storage.inMemory());

  Future<_Run> start(List<String> tabIds, {bool restore = true}) async {
    final run = _Run(storage, tabIds);
    if (restore) await run.restoreTabs();
    return run;
  }

  test('the pair comes back after a restart as it was left', () async {
    var run = await start(['a', 'b', 'c']);
    await run.split.pair('a', 'b');
    run.split
      ..setLayout(SplitLayoutPreference.stacked)
      ..setRatio(run.pair!.pairId, SplitRatioAxis.stacked, 0.3)
      ..swap()
      ..setFocusedOnly(true);
    final left = run.pair!;
    await run.quit();

    run = await start(['a', 'b', 'c']);
    final back = run.pair!;
    expect(_members(back), ('b', 'a'));
    expect(back.layout, SplitLayoutPreference.stacked);
    expect(back.stackedRatio, left.stackedRatio);
    expect(back.focusedOnly, isTrue);
    // A pair of its own: late native events of the old one do not touch it.
    expect(back.pairId, isNot(left.pairId));
  });

  test(
    'not before the tabs are restored and the startup cleanup is done',
    () async {
      var run = await start(['a', 'b']);
      await run.split.pair('a', 'b');
      await run.quit();

      run = await start(['a', 'b'], restore: false);
      final cleanup = Completer<void>();
      run.cleanup.runUntil(cleanup.future);
      await pumpEventQueue();
      expect(run.pair, isNull);

      await run.restoreTabs();
      // Its second page would load with cookies about to be deleted.
      expect(run.pair, isNull);

      cleanup.complete();
      await pumpEventQueue();
      expect(_members(run.pair), ('a', 'b'));
    },
  );

  test('not before the routing of both tabs is installed', () async {
    var run = await start(['a', 'b']);
    await run.split.pair('a', 'b');
    await run.quit();

    run = await start(['a', 'b'], restore: false);
    final routing = run.tabs.routing['b'] = Completer<bool>();
    await run.restoreTabs();
    expect(run.pair, isNull);

    routing.complete(true);
    await pumpEventQueue();
    expect(_members(run.pair), ('a', 'b'));
  });

  test('a pair that could not come back this time does the next', () async {
    var run = await start(['a', 'b']);
    await run.split.pair('a', 'b');
    await run.quit();

    run = await start(['a', 'b'], restore: false);
    run.tabs.routing['b'] = Completer<bool>()..complete(false);
    await run.restoreTabs();
    expect(run.pair, isNull);
    // Nor is it lost until then.
    expect(_members(run.split.lastPairOf('a')), ('a', 'b'));
    await run.quit();

    run = await start(['a', 'b']);
    expect(_members(run.pair), ('a', 'b'));
  });

  test('nor is it lost when native does not take it at the start', () async {
    var run = await start(['a', 'b']);
    await run.split.pair('a', 'b');
    run.split.setLayout(SplitLayoutPreference.stacked);
    await run.quit();

    run = await start(['a', 'b'], restore: false);
    run.sync.fail();
    await run.restoreTabs();
    expect(run.pair, isNull);
    await run.quit();

    run = await start(['a', 'b']);
    expect(_members(run.pair), ('a', 'b'));
    expect(run.pair!.layout, SplitLayoutPreference.stacked);
    run.split.end();
    await run.quit();

    run = await start(['a', 'b']);
    expect(run.pair, isNull);
  });

  test('a split that was ended stays ended, but the toggle still knows each '
      "tab's last partner", () async {
    var run = await start(['a', 'b', 'c', 'd']);
    await run.split.pair('a', 'b');
    await run.split.pair('c', 'd');
    run.split.end();
    await run.quit();

    run = await start(['a', 'b', 'c', 'd']);
    expect(run.pair, isNull);
    expect(_members(run.split.lastPairOf('b')), ('a', 'b'));
    expect(_members(run.split.lastPairOf('c')), ('c', 'd'));
  });

  test('a tab remembers its latest partner', () async {
    var run = await start(['a', 'b', 'c']);
    await run.split.pair('a', 'b');
    await run.split.pair('c', 'b');
    run.split.end();
    await run.quit();

    run = await start(['a', 'b', 'c']);
    expect(_members(run.split.lastPairOf('b')), ('c', 'b'));
    expect(_members(run.split.lastPairOf('a')), ('a', 'b'));
  });

  test('closing a member ends the pair for good', () async {
    var run = await start(['a', 'b']);
    await run.split.pair('a', 'b');
    run.closeTab('b');
    await run.quit();

    run = await start(['a', 'b']);
    expect(run.pair, isNull);
  });

  test('a pair is not shown without one of its tabs, and forgotten without '
      'both', () async {
    var run = await start(['a', 'b']);
    await run.split.pair('a', 'b');
    await run.quit();

    run = await start(['a']);
    expect(run.pair, isNull);
    expect(run.container.read(savedSplitPairsProvider).current, isNull);
    await run.quit();

    run = await start(['c']);
    expect(run.container.read(savedSplitPairsProvider).remembered, isEmpty);
  });

  test(
    'a tab whose last partner closed does not go back to an older one',
    () async {
      var run = await start(['a', 'b', 'c']);
      await run.split.pair('a', 'b');
      await run.split.pair('c', 'b');
      run.closeTab('c');
      await run.quit();

      run = await start(['a', 'b']);
      // As before the restart: c, which the toggle finds closed.
      expect(_members(run.split.lastPairOf('b')), ('c', 'b'));
      expect(_members(run.split.lastPairOf('a')), ('a', 'b'));
    },
  );

  test('a private pair is not stored', () async {
    final run = await start(['a', 'b', 'p1', 'p2']);
    await run.split.pair('a', 'b');
    await run.split.pair('p1', 'p2');
    expect(_members(run.pair), ('p1', 'p2'));
    await run.quit();

    final stored = await storage.read('SavedSplitPairs');
    expect(stored!.data, isNot(contains('p1')));
    expect(stored.expireAt, isNull);

    // Nor does the pair it replaced come back as the current one.
    final next = await start(['a', 'b']);
    expect(next.pair, isNull);
  });

  test('a pair formed before the saved one is back wins', () async {
    var run = await start(['a', 'b', 'c']);
    await run.split.pair('a', 'b');
    await run.quit();

    run = await start(['a', 'b', 'c'], restore: false);
    await run.split.pair('c', 'b');
    final formed = run.pair!;
    await run.restoreTabs();
    expect(run.pair, same(formed));
    expect(_members(run.split.lastPairOf('b')), ('c', 'b'));
    expect(_members(run.split.lastPairOf('a')), ('a', 'b'));
  });

  test('so does one only asked for, still waiting for its routing', () async {
    var run = await start(['a', 'b', 'c']);
    await run.split.pair('a', 'b');
    await run.quit();

    run = await start(['a', 'b', 'c'], restore: false);
    final routing = run.tabs.routing['c'] = Completer<bool>();
    final asked = run.split.pair('c', 'b');
    await run.restoreTabs();

    routing.complete(true);
    // Not superseded by the saved pair.
    await asked;
    expect(_members(run.pair), ('c', 'b'));
  });
}

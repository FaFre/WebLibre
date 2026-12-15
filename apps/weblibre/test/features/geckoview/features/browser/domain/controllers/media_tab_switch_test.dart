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

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:weblibre/features/geckoview/domain/providers.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/controllers/media_tab_switch.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/providers/intent.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/browser_reveal_requests.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/startup_browsing_data_cleanup.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/pending_isolation_contexts.dart';
import 'package:weblibre/features/share_intent/domain/services/sharing_intent.dart';

/// Ready once [ready] completes.
class _EngineReady extends EngineReadyState {
  _EngineReady(this.ready);

  final Future<void> ready;

  @override
  bool build() => false;

  @override
  Future<bool> waitUntilReady({Duration timeout = Duration.zero}) async {
    await ready;
    return true;
  }
}

/// Runs until [done] completes. As the real one, waits only once started.
class _Cleanup extends StartupBrowsingDataCleanup {
  _Cleanup(this.done);

  final Future<void> done;
  var _started = false;

  @override
  void build() {}

  @override
  Future<void> start() {
    _started = true;
    return done;
  }

  @override
  Future<void> waitUntilDone() async {
    if (_started) await done;
  }
}

/// Records the tabs selected, and whether a launch was claimed meanwhile.
class _Tabs extends TabRepository {
  // A test fake: the tests read back what it was asked.
  // ignore: riverpod_lint/avoid_public_notifier_properties
  final selected = <({String tabId, bool claimed})>[];

  // ignore: riverpod_lint/avoid_public_notifier_properties
  /// What [selectTab] reports: false as when the tab's routing is not ready.
  bool selects = true;

  @override
  void build() {}

  @override
  Future<bool> selectTab(String requestedTabId) async {
    selected.add((
      tabId: requestedTabId,
      claimed: ref.read(intentLaunchClaimProvider),
    ));
    return selects;
  }
}

void main() {
  late StreamController<String> taps;
  late _Tabs tabs;
  late Completer<void> engineReady;
  late Completer<void> cleanedUp;
  late List<String> openTabIds;
  late ProviderContainer container;

  setUp(() {
    taps = StreamController<String>.broadcast();
    tabs = _Tabs();
    engineReady = Completer<void>()..complete();
    cleanedUp = Completer<void>()..complete();
    openTabIds = ['tab-a', 'tab-b'];
    container = ProviderContainer(
      overrides: [
        mediaTabSwitchStreamProvider.overrideWithValue(taps.stream),
        engineReadyStateProvider.overrideWith(
          () => _EngineReady(engineReady.future),
        ),
        startupBrowsingDataCleanupProvider.overrideWith(
          () => _Cleanup(cleanedUp.future),
        ),
        engineTabIdsProvider.overrideWithValue(() async => openTabIds),
        tabRepositoryProvider.overrideWith(() => tabs),
      ],
    );
    container.listen(mediaTabSwitchControllerProvider, (_, _) {});
  });
  tearDown(() async {
    container.dispose();
    await taps.close();
  });

  BrowserRevealKind? requested() =>
      container.read(browserRevealRequestsProvider);

  test(
    'a tap for an open tab selects it and asks to show the browser',
    () async {
      taps.add('tab-a');
      await pumpEventQueue();

      expect(tabs.selected.map((selection) => selection.tabId), ['tab-a']);
      expect(requested(), BrowserRevealKind.switched);
    },
  );

  test('a tap for a tab Gecko no longer lists does nothing', () async {
    taps.add('closed');
    await pumpEventQueue();

    expect(tabs.selected, isEmpty);
    expect(requested(), isNull);
  });

  test('a tab that could not be selected asks for nothing', () async {
    tabs.selects = false;
    taps.add('tab-a');
    await pumpEventQueue();

    expect(tabs.selected, hasLength(1));
    expect(requested(), isNull);
  });

  test('the launch is claimed until the selection is done', () async {
    engineReady = Completer<void>();
    taps.add('tab-a');
    // Claimed as the tap arrives, while the engine is waited for.
    await pumpEventQueue();
    expect(container.read(intentLaunchClaimProvider), isTrue);

    engineReady.complete();
    await pumpEventQueue();

    expect(tabs.selected.single.claimed, isTrue);
    expect(container.read(intentLaunchClaimProvider), isFalse);
  });

  // The previous session's cookies go with it: the page must not load
  // before.
  test('a tap during the startup cleanup waits for it', () async {
    cleanedUp = Completer<void>();
    taps.add('tab-a');
    await pumpEventQueue();
    expect(tabs.selected, isEmpty);

    cleanedUp.complete();
    await pumpEventQueue();

    expect(tabs.selected.single.tabId, 'tab-a');
    expect(requested(), BrowserRevealKind.switched);
  });

  test('a tap for a tab the startup cleanup deletes does nothing', () async {
    cleanedUp = Completer<void>();
    taps.add('tab-a');
    await pumpEventQueue();
    openTabIds = ['tab-b'];
    cleanedUp.complete();
    await pumpEventQueue();

    expect(tabs.selected, isEmpty);
    expect(requested(), isNull);
  });
}

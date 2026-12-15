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
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_container_selection.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/selected_container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/pending_isolation_contexts.dart';
import 'package:weblibre/features/sync/domain/entities/sync_repository_state.dart';
import 'package:weblibre/features/sync/domain/repositories/sync.dart';

/// No native sync: only [SyncRepository.openIncomingTabs] is under test.
class _Sync extends SyncRepository {
  @override
  Future<SyncRepositoryState> build() =>
      Completer<SyncRepositoryState>().future;
}

/// No site is assigned to a container.
class _NoAssignments extends ContainerRepository {
  @override
  void build() {}

  @override
  Future<String?> siteAssignedContainerId(Uri uri) async => null;
}

typedef _Added = ({Uri? url, bool selectTab, bool homeForcedBefore});

/// Opens tabs as `tab-1`, `tab-2`, …; `frozen.example` is refused, as a
/// frozen container refuses it. [onAdd] runs before each tab opens.
class _Tabs extends TabRepository {
  // A test fake: the tests read back what it was asked.
  // ignore: riverpod_lint/avoid_public_notifier_properties
  final added = <_Added>[];
  // ignore: riverpod_lint/avoid_public_notifier_properties
  void Function()? onAdd;

  @override
  void build() {}

  @override
  Future<String> addTab({
    required TabMode tabMode,
    Uri? url,
    String? verbatimUrl,
    required bool selectTab,
    bool startLoading = true,
    String? parentId,
    LoadUrlFlags flags = LoadUrlFlags.NONE,
    Source source = Internal.newTab,
    HistoryMetadataKey? historyMetadata,
    Map<String, String>? additionalHeaders,
    TabContainerSelection containerSelection =
        const TabContainerSelection.useSelected(),
    bool launchedFromIntent = false,
    TabBackBehavior? onBackBehavior,
    void Function(String tabId)? onCreated,
    bool parentIsReferrer = true,
    FutureOr<bool> Function()? stillWanted,
    String? routeOf,
  }) async {
    added.add((
      url: url,
      selectTab: selectTab,
      homeForcedBefore: ref.read(forceBrowserHomeProvider),
    ));
    onAdd?.call();
    if (url?.host == 'frozen.example') {
      throw const ContainerFrozenException('frozen');
    }
    return 'tab-${added.length}';
  }
}

void main() {
  late ProviderContainer container;
  late _Tabs tabs;
  // What the engine's store reports as selected.
  late Future<String?> Function() engineSelected;

  setUp(() {
    tabs = _Tabs();
    engineSelected = () async => 'restored';
    container = ProviderContainer(
      overrides: [
        syncRepositoryProvider.overrideWith(_Sync.new),
        tabRepositoryProvider.overrideWith(() => tabs),
        containerRepositoryProvider.overrideWith(_NoAssignments.new),
        engineSelectedTabIdProvider.overrideWithValue(() => engineSelected()),
      ],
    );
  });
  tearDown(() => container.dispose());

  Future<List<String>> open(List<String> urls) =>
      container.read(syncRepositoryProvider.notifier).openIncomingTabs(urls);

  bool homeForced() => container.read(forceBrowserHomeProvider);

  test(
    'incoming tabs open in the background, and their ids come back',
    () async {
      final opened = await open(['https://a.example/', 'https://b.example/']);

      expect(opened, ['tab-1', 'tab-2']);
      expect(tabs.added.map((tab) => tab.selectTab), [false, false]);
      expect(homeForced(), isFalse, reason: 'a tab is selected');
    },
  );

  test(
    'a refused tab is reported and skipped, and the rest still open',
    () async {
      final opened = await open([
        'https://a.example/',
        'https://frozen.example/',
        'https://b.example/',
      ]);

      expect(opened, ['tab-1', 'tab-3']);
      expect(container.read(containerFreezeNoticesProvider), [
        isA<PageNotOpened>().having(
          (notice) => notice.refusal.containerId,
          'container',
          'frozen',
        ),
      ]);
    },
  );

  test('nothing incoming changes nothing', () async {
    engineSelected = () async => null;

    expect(await open([]), isEmpty);
    expect(homeForced(), isFalse);
  });

  group('in a session with no tab selected', () {
    setUp(() => engineSelected = () async => null);

    test(
      'home is held before the first tab opens, and after the batch',
      () async {
        await open(['https://a.example/', 'https://b.example/']);

        expect(tabs.added.map((tab) => tab.homeForcedBefore), [true, true]);
        expect(homeForced(), isTrue);
      },
    );

    test('a tab the user picks while the batch opens stays shown', () async {
      // The user's pick clears the flag, as selecting a tab does.
      tabs.onAdd = () {
        container.read(forceBrowserHomeProvider.notifier).clear();
        tabs.onAdd = null;
      };

      await open(['https://a.example/', 'https://b.example/']);

      expect(homeForced(), isFalse);
    });

    test(
      'a pick while the store is asked keeps home from being held',
      () async {
        engineSelected = () async {
          container.read(forceBrowserHomeProvider.notifier).clear();
          return null;
        };

        await open(['https://a.example/']);

        expect(homeForced(), isFalse);
      },
    );
  });

  test(
    'the store is asked, not the Dart selection, which can lag it',
    () async {
      // The Dart selection reports none (it is never set here); the store
      // has the restored tab selected.
      engineSelected = () async => 'restored';

      await open(['https://a.example/']);

      expect(homeForced(), isFalse);
    },
  );
}

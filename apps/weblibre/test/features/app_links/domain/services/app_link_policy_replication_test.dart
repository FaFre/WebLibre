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

import 'package:flutter/services.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:weblibre/features/app_links/domain/entities/context_app_link_policy.dart';
import 'package:weblibre/features/app_links/domain/services/app_link_policy_replication.dart';
import 'package:weblibre/features/geckoview/domain/providers/app_half_epoch.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/isolation_holds.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/pending_isolation_contexts.dart';
import 'package:weblibre/features/proxy/data/proxy_connection.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/data/models/proxy_routing_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/proxy_routing_settings.dart';
import '../../../geckoview/fake_isolation_holds_service.dart';

// Every API of gecko.g.dart shares one codec; this one is exported.
const _codec = GeckoTrackingProtectionApi.pigeonChannelCodec;
const _channel =
    'dev.flutter.pigeon.flutter_mozilla_components.GeckoAppLinksApi.setAppLinkPolicy';

/// Native's app-link store: each policy pushed, held open while [hold] is,
/// and refused as it commits once a newer app half than its own is named.
class _FakeNative {
  final pushed = <AppLinkPolicySnapshot>[];
  Completer<void>? hold;

  /// The newest app half native has named.
  int Function() newestEpoch = () => 1;

  /// Pushes refused as a replaced app half's.
  int staleRefusals = 0;

  /// Pushes refused before one is taken, as before a profile is bound.
  int refusals = 0;

  /// Runs as native takes a policy, before its reply goes back.
  void Function()? onTaken;

  void install() => TestDefaultBinaryMessengerBinding
      .instance
      .defaultBinaryMessenger
      .setMockDecodedMessageHandler<Object?>(
        const BasicMessageChannel<Object?>(_channel, _codec),
        (message) async {
          final [epoch as int, snapshot as AppLinkPolicySnapshot] =
              message! as List<Object?>;
          await hold?.future;
          if (refusals > 0) {
            refusals--;
            return <Object?>['no-profile', 'No profile is bound', null];
          }
          if (epoch != newestEpoch()) {
            staleRefusals++;
            return <Object?>[
              GeckoBrowserService.staleEpoch,
              'A newer app half has been named',
              null,
            ];
          }
          pushed.add(snapshot);
          onTaken?.call();
          return <Object?>[null];
        },
      );

  void uninstall() => TestDefaultBinaryMessengerBinding
      .instance
      .defaultBinaryMessenger
      .setMockDecodedMessageHandler<Object?>(
        const BasicMessageChannel<Object?>(_channel, _codec),
        null,
      );
}

class _Settings extends GeneralSettingsRepository {
  _Settings([this._rows]);

  /// The settings as they change; else the defaults, once.
  final Stream<GeneralSettings>? _rows;

  @override
  Stream<GeneralSettings> build() =>
      _rows ?? Stream.value(GeneralSettings.withDefaults());
}

class _Routes extends ProxyRoutingSettingsRepository {
  @override
  Stream<ProxyRoutingSettings> build() =>
      Stream.value(ProxyRoutingSettings.withDefaults());
}

/// Isolated tabs being opened, reserved as the tab repository reserves them,
/// without the rows and tab list that end a reservation.
class _Pending extends PendingIsolationContexts {
  @override
  Map<String, Set<String>> build() => const {};
}

class _NothingHeld extends HeldIsolationRoutes {
  @override
  Future<Map<String, Map<String, String?>>> build() async => const {};
}

ContainerDataWithCount _container({
  required String id,
  required String contextId,
  ProxyConnectionId? proxyConnectionId,
  bool strictMode = false,
  bool ownAppLinks = false,
}) => ContainerDataWithCount(
  id: id,
  name: 'Container',
  color: const Color(0xFF336699),
  orderKey: 'a',
  metadata: ContainerMetadata.withDefaults(
    contextualIdentity: contextId,
    proxyConnectionId: proxyConnectionId,
    strictMode: strictMode,
    isolatedAppLinkSettings: ownAppLinks,
  ),
  tabCount: 0,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeNative native;
  setUp(() => (native = _FakeNative()).install());
  tearDown(() => native.uninstall());

  ProviderContainer containerWith(
    List<ContainerDataWithCount> containers, {
    Map<String, List<String>> strict = const {},
    FakeIsolationHoldsService? isolationHolds,

    /// The containers as they change; else [containers], once.
    Stream<List<ContainerDataWithCount>>? containerRows,

    /// The settings as they change; else the defaults, once.
    Stream<GeneralSettings>? settingsRows,
  }) {
    final holds = isolationHolds ?? FakeIsolationHoldsService();
    native.newestEpoch = () => holds.epoch;
    final container = ProviderContainer(
      overrides: [
        generalSettingsRepositoryProvider.overrideWith(
          () => _Settings(settingsRows),
        ),
        proxyRoutingSettingsRepositoryProvider.overrideWith(_Routes.new),
        watchContainersWithCountProvider.overrideWith(
          (ref) => containerRows ?? Stream.value(containers),
        ),
        watchIsolatedTabMembershipsProvider.overrideWith(
          (ref) => Stream.value(const []),
        ),
        watchStrictContextAssignmentsProvider.overrideWith(
          (ref) => Stream.value(strict),
        ),
        watchAllAssignedSitesProvider.overrideWith(
          (ref) => Stream.value(const []),
        ),
        pendingIsolationContextsProvider.overrideWith(_Pending.new),
        heldIsolationRoutesProvider.overrideWith(_NothingHeld.new),
        geckoIsolationHoldsServiceProvider.overrideWithValue(holds),
        appHalfEpochProvider.overrideWith((ref) => holds.appHalfEpoch()),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<AppLinkPolicyReplication> started(ProviderContainer container) async {
    // Mounted, as the browser view mounts it.
    container.listen(appLinkPolicyReplicationProvider, (_, _) {});
    final replication = container.read(
      appLinkPolicyReplicationProvider.notifier,
    );
    // Until the inputs have loaded and the first policy went out.
    while (native.pushed.isEmpty) {
      await pumpEventQueue();
    }
    return replication;
  }

  const profileId = SingboxProxyConnectionId('profile-1');

  test('no policy goes out before the holds native keeps without a row are '
      'read: their links would follow the global policy', () async {
    final gate = Completer<void>();
    final container = containerWith([
      _container(
        id: 'container-1',
        contextId: 'context-a',
        proxyConnectionId: profileId,
      ),
    ], isolationHolds: FakeIsolationHoldsService()..bindGate = gate);
    container.listen(appLinkPolicyReplicationProvider, (_, _) {});
    await pumpEventQueue();

    expect(container.read(appLinkPolicySnapshotProvider), isNull);
    expect(native.pushed, isEmpty);

    gate.complete();
    await started(container);
    expect(native.pushed, isNotEmpty);
  });

  test("a proxied container's isolated tab being opened is protected before "
      'it has a row, once native holds that', () async {
    final container = containerWith([
      _container(
        id: 'container-1',
        contextId: 'context-a',
        proxyConnectionId: profileId,
      ),
    ]);
    final replication = await started(container);
    expect(native.pushed.last.protectedContextIds, isNot(contains('iso-new')));
    native.hold = Completer<void>();

    await container.read(pendingIsolationContextsProvider.notifier).reserve([
      'iso-new',
    ], 'container-1');

    // Computed, but native has not taken it yet.
    expect(
      container.read(appLinkPolicySnapshotProvider)!.protectedContextIds,
      contains('iso-new'),
    );
    expect(
      await replication.waitUntilContextCovered(
        'iso-new',
        timeout: const Duration(milliseconds: 100),
      ),
      isFalse,
    );

    final covered = replication.waitUntilContextCovered(
      'iso-new',
      timeout: const Duration(seconds: 1),
    );
    native.hold!.complete();
    expect(await covered, isTrue);
    expect(native.pushed.last.protectedContextIds, contains('iso-new'));
  });

  test(
    "a strict container's isolated tab being opened takes its rule",
    () async {
      final container = containerWith(
        [
          _container(
            id: 'container-1',
            contextId: 'context-a',
            strictMode: true,
          ),
        ],
        strict: const {
          'context-a': ['context-a'],
        },
      );
      final replication = await started(container);

      await container.read(pendingIsolationContextsProvider.notifier).reserve([
        'iso-new',
      ], 'container-1');

      expect(
        await replication.waitUntilContextCovered(
          'iso-new',
          timeout: const Duration(seconds: 1),
        ),
        isTrue,
      );
      expect(native.pushed.last.strictContextIds, contains('iso-new'));
    },
  );

  test('a context the policy says nothing of waits for nothing', () async {
    final container = containerWith([
      _container(id: 'container-1', contextId: 'context-a'),
    ]);
    final replication = await started(container);
    native.hold = Completer<void>();

    await container.read(pendingIsolationContextsProvider.notifier).reserve([
      'iso-new',
    ], 'container-1');

    expect(
      await replication.waitUntilContextCovered(
        'iso-new',
        timeout: const Duration(milliseconds: 100),
      ),
      isTrue,
    );
    native.hold!.complete();
  });

  test('a new isolated context the policy says nothing else of waits for '
      'native to take the policy that names it: native hands nothing off '
      'from one it does not know, which the reservation makes known and '
      'held', () async {
    final container = containerWith([
      _container(id: 'container-1', contextId: 'context-a'),
    ]);
    final replication = await started(container);
    expect(native.pushed.last.knownIsolationContexts, isEmpty);
    native.hold = Completer<void>();

    await container.read(pendingIsolationContextsProvider.notifier).reserve([
      'iso1_new',
    ], 'container-1');

    final computed = container.read(appLinkPolicySnapshotProvider)!;
    expect(computed.knownIsolationContexts, ['iso1_new']);
    expect(computed.heldIsolationContexts, ['iso1_new']);
    expect(replication.coversContext('iso1_new'), isFalse);
    expect(
      await replication.waitUntilContextCovered(
        'iso1_new',
        timeout: const Duration(milliseconds: 100),
      ),
      isFalse,
    );

    final covered = replication.waitUntilContextCovered(
      'iso1_new',
      timeout: const Duration(seconds: 1),
    );
    native.hold!.complete();
    expect(await covered, isTrue);
    expect(native.pushed.last.knownIsolationContexts, ['iso1_new']);
  });

  test('an isolated context the policy does not know is never covered, '
      'though it says nothing else of it either', () async {
    final container = containerWith([
      _container(id: 'container-1', contextId: 'context-a'),
    ]);
    final replication = await started(container);

    expect(replication.coversContext('iso1_unknown'), isFalse);
    expect(replication.coversContext('context-a'), isTrue);
  });

  test("a reused context whose container's own app-link policy was switched "
      "off waits for native to take the override away: it would open apps by "
      'the old one meanwhile', () async {
    final rows = StreamController<List<ContainerDataWithCount>>();
    addTearDown(rows.close);
    // Its own mode is Always; the global one, which it follows without it,
    // is Ask.
    final container = containerWith(
      const [],
      containerRows: rows.stream,
      settingsRows: Stream.value(
        GeneralSettings.withDefaults(
          appLinkContextOverrides: {
            'context-a': ContextAppLinkPolicy(
              mode: AppLinksMode.always,
              rules: const {},
            ),
          },
        ),
      ),
    );
    rows.add([
      _container(id: 'container-1', contextId: 'context-a', ownAppLinks: true),
    ]);
    final replication = await started(container);
    expect(
      native.pushed.last.contextOverrides['context-a']?.mode,
      AppLinksMode.always,
    );

    // Back to the global policy; native does not take it yet.
    native.hold = Completer<void>();
    rows.add([_container(id: 'container-1', contextId: 'context-a')]);
    await pumpEventQueue();
    expect(
      container.read(appLinkPolicySnapshotProvider)!.contextOverrides,
      isNot(contains('context-a')),
    );

    expect(replication.coversContext('context-a'), isFalse);
    expect(
      await replication.waitUntilContextCovered(
        'context-a',
        timeout: const Duration(milliseconds: 100),
      ),
      isFalse,
    );

    final covered = replication.waitUntilContextCovered(
      'context-a',
      timeout: const Duration(seconds: 1),
    );
    native.hold!.complete();
    expect(await covered, isTrue);
    expect(native.pushed.last.contextOverrides, isNot(contains('context-a')));
  });

  test('a context without an override of its own waits for native to take '
      'a change of the global mode it follows: from Always to Never, it '
      'would open apps by Always meanwhile', () async {
    final settings = StreamController<GeneralSettings>();
    addTearDown(settings.close);
    final container = containerWith([
      _container(id: 'container-1', contextId: 'context-a'),
    ], settingsRows: settings.stream);
    settings.add(
      GeneralSettings.withDefaults(appLinksMode: AppLinksMode.always),
    );
    final replication = await started(container);
    expect(native.pushed.last.globalMode, AppLinksMode.always);
    expect(native.pushed.last.contextOverrides, isNot(contains('context-a')));
    expect(replication.coversContext('context-a'), isTrue);

    // Never; native does not take it yet.
    native.hold = Completer<void>();
    settings.add(
      GeneralSettings.withDefaults(appLinksMode: AppLinksMode.never),
    );
    await pumpEventQueue();
    expect(
      container.read(appLinkPolicySnapshotProvider)!.globalMode,
      AppLinksMode.never,
    );

    expect(replication.coversContext('context-a'), isFalse);
    final covered = replication.waitUntilContextCovered(
      'context-a',
      timeout: const Duration(seconds: 1),
    );
    native.hold!.complete();
    expect(await covered, isTrue);
    expect(native.pushed.last.globalMode, AppLinksMode.never);
  });

  test('a context the policy says nothing of waits, in a Dart run that '
      "replaced another, for native to take this run's first policy: until "
      "then native holds the earlier run's, which may still carry an "
      'override for it', () async {
    // The earlier run left native an override for context-a, persisted;
    // this run's policy has none, and native does not take it yet.
    native.hold = Completer<void>();
    final container = containerWith([
      _container(id: 'container-1', contextId: 'context-a'),
    ]);
    container.listen(appLinkPolicyReplicationProvider, (_, _) {});
    final replication = container.read(
      appLinkPolicyReplicationProvider.notifier,
    );
    while (container.read(appLinkPolicySnapshotProvider) == null) {
      await pumpEventQueue();
    }
    expect(
      container.read(appLinkPolicySnapshotProvider)!.contextOverrides,
      isNot(contains('context-a')),
    );
    expect(native.pushed, isEmpty);

    expect(replication.coversContext('context-a'), isFalse);
    expect(
      await replication.waitUntilContextCovered(
        'context-a',
        timeout: const Duration(milliseconds: 100),
      ),
      isFalse,
    );

    final covered = replication.waitUntilContextCovered(
      'context-a',
      timeout: const Duration(seconds: 1),
    );
    native.hold!.complete();
    expect(await covered, isTrue);
    expect(native.pushed.single.contextOverrides, isNot(contains('context-a')));
  });

  group('a policy computed while a push is under way', () {
    final plain = _container(id: 'container-1', contextId: 'context-a');
    final own = _container(
      id: 'container-1',
      contextId: 'context-a',
      ownAppLinks: true,
    );
    final second = _container(
      id: 'container-2',
      contextId: 'context-b',
      ownAppLinks: true,
    );

    /// Lets [hops] microtasks pass, after [turns] event-loop turns.
    Future<void> after({required int turns, required int hops}) async {
      for (var i = 0; i < turns; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      for (var i = 0; i < hops; i++) {
        await Future<void>.microtask(() {});
      }
    }

    // Riverpod refreshes the policy in a task of its own, after the reply,
    // the push loop's last check and its release of the lock have run in
    // one go. Read in between, by a tab waiting for its context's policy
    // as native takes one, the policy is refreshed there and then, and
    // pushed from within that read. Sweeping the change from well before
    // the reply to well after it lands it, both ways, at every point.
    test('reaches native wherever it lands around the reply to the push '
        'before it, with no input after it', () async {
      for (var turns = 0; turns <= 2; turns++) {
        for (var offset = -40; offset <= 40; offset++) {
          final reason = 'turns: $turns, offset: $offset';
          native
            ..pushed.clear()
            ..hold = null
            ..onTaken = null;
          final rows = StreamController<List<ContainerDataWithCount>>();
          final container = containerWith(const [], containerRows: rows.stream);
          rows.add([plain]);
          await started(container);

          final replication = container.read(
            appLinkPolicyReplicationProvider.notifier,
          );
          native.hold = Completer<void>();
          rows.add([own]);
          await pumpEventQueue();
          // A tab being opened in context-a, whose override the push under
          // way carries.
          final covered = replication.waitUntilContextCovered(
            'context-a',
            timeout: const Duration(seconds: 1),
          );
          void changeInput() => rows.add([own, second]);
          if (offset < 0) {
            // Changed before native replies to the push under way.
            changeInput();
            await after(turns: turns, hops: -offset);
          } else {
            native.onTaken = () {
              native.onTaken = null;
              unawaited(
                after(turns: turns, hops: offset).then((_) => changeInput()),
              );
            };
          }
          native.hold!.complete();
          expect(await covered, isTrue, reason: reason);
          await pumpEventQueue();

          expect(
            container
                .read(appLinkPolicySnapshotProvider)!
                .contextOverrides
                .keys,
            unorderedEquals(['context-a', 'context-b']),
            reason: reason,
          );
          expect(
            native.pushed.last.contextOverrides.keys,
            unorderedEquals(['context-a', 'context-b']),
            reason: reason,
          );
          container.dispose();
          await rows.close();
        }
      }
    });

    test('during the delay before a refused push is retried is what the '
        'retry pushes', () async {
      final rows = StreamController<List<ContainerDataWithCount>>();
      addTearDown(rows.close);
      final container = containerWith(const [], containerRows: rows.stream);
      rows.add([plain]);
      await started(container);
      expect(native.pushed, hasLength(1));

      native.refusals = 1;
      rows.add([own]);
      await pumpEventQueue();
      expect(native.refusals, 0);
      expect(native.pushed, hasLength(1));

      // Within the retry's delay.
      rows.add([own, second]);
      await pumpEventQueue();
      expect(native.pushed, hasLength(1));

      while (native.pushed.length < 2) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
      // The refused policy is not replayed over the newer one.
      expect(native.pushed, hasLength(2));
      expect(
        native.pushed.last.contextOverrides.keys,
        unorderedEquals(['context-a', 'context-b']),
      );
    });
  });

  test('a replication disposed while its push is under way pushes nothing '
      'after it', () async {
    final rows = StreamController<List<ContainerDataWithCount>>();
    addTearDown(rows.close);
    final container = containerWith(const [], containerRows: rows.stream);
    rows.add([_container(id: 'container-1', contextId: 'context-a')]);
    await started(container);

    native.hold = Completer<void>();
    rows.add([
      _container(id: 'container-1', contextId: 'context-a', ownAppLinks: true),
    ]);
    await pumpEventQueue();
    container.dispose();
    native.hold!.complete();
    await pumpEventQueue();
    final pushes = native.pushed.length;

    await Future<void>.delayed(const Duration(milliseconds: 2500));
    expect(native.pushed, hasLength(pushes));
  });

  test("a policy the replaced Dart run was still committing when its "
      "replacement's landed is refused, and not tried again", () async {
    final plain = _container(id: 'container-1', contextId: 'context-a');
    final own = _container(
      id: 'container-1',
      contextId: 'context-a',
      ownAppLinks: true,
    );
    final second = _container(
      id: 'container-2',
      contextId: 'context-b',
      ownAppLinks: true,
    );
    // Native's, shared by both Dart runs.
    final holds = FakeIsolationHoldsService();

    final replacedRows = StreamController<List<ContainerDataWithCount>>();
    addTearDown(replacedRows.close);
    final replaced = containerWith(
      const [],
      containerRows: replacedRows.stream,
      isolationHolds: holds,
    );
    replacedRows.add([plain]);
    await started(replaced);

    // Its next policy is still committing as Flutter is recreated.
    final committing = native.hold = Completer<void>();
    replacedRows.add([own]);
    await pumpEventQueue();
    native.hold = null;

    final replacementRows = StreamController<List<ContainerDataWithCount>>();
    addTearDown(replacementRows.close);
    final replacement = containerWith(
      const [],
      containerRows: replacementRows.stream,
      isolationHolds: holds,
    );
    replacementRows.add([plain, second]);
    replacement.listen(appLinkPolicyReplicationProvider, (_, _) {});
    final replication = replacement.read(
      appLinkPolicyReplicationProvider.notifier,
    );
    while (native.pushed.length < 2) {
      await pumpEventQueue();
    }
    expect(native.pushed.last.contextOverrides.keys, ['context-b']);

    // The replaced run's write lands last.
    committing.complete();
    await pumpEventQueue();
    expect(native.staleRefusals, 1);
    expect(native.pushed, hasLength(2));
    expect(native.pushed.last.contextOverrides.keys, ['context-b']);
    expect(replication.coversContext('context-b'), isTrue);

    // Past a retry's delay.
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    expect(native.staleRefusals, 1);
    expect(native.pushed, hasLength(2));

    // A later change in the replaced run, still mounted, pushes nothing
    // either, and it no longer counts what it took as native's.
    final replacedReplication = replaced.read(
      appLinkPolicyReplicationProvider.notifier,
    );
    replacedRows.add([own, second]);
    await pumpEventQueue();
    expect(native.staleRefusals, 1);
    expect(native.pushed, hasLength(2));
    expect(replacedReplication.coversContext('context-a'), isFalse);
  });
}

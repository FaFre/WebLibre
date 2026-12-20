// ignore_for_file: riverpod_lint/avoid_public_notifier_properties

import 'dart:async';

import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Colors;
import 'package:weblibre/features/app_links/domain/services/app_link_policy_replication.dart';
import 'package:weblibre/features/geckoview/domain/providers.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/proxy_settings_replication.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/startup_browsing_data_cleanup.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_membership_gate.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/pending_isolation_contexts.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/storage_owners.dart';
import 'package:weblibre/features/proxy/data/proxy_connection.dart';
import 'package:weblibre/features/proxy/domain/services/container_routing_snapshot.dart';
import 'package:weblibre/features/user/data/models/proxy_routing_settings.dart';
import 'package:weblibre/features/user/domain/repositories/proxy_routing_settings.dart';
import 'package:weblibre/features/web_push/domain/providers.dart';
import 'package:weblibre/features/web_push/domain/services/web_notification_click.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakePushService push;
  late _FakeTabRepository tabs;
  late _FakeFreezeService freeze;
  late _FakeCleanup cleanup;
  late _FakeGate gate;
  late _FakeStorageOwners owners;
  late _FakeReplication replication;
  late _FakePendingContexts pending;
  late _FakeAppLinks appLinks;
  late ContainerRoutingSnapshot? routing;
  late ProxyRoutingSettings routingSettings;
  late ProviderContainer container;
  late List<String> calls;

  setUp(() {
    calls = [];
    push = _FakePushService(calls);
    tabs = _FakeTabRepository(calls);
    freeze = _FakeFreezeService(calls);
    cleanup = _FakeCleanup(calls);
    gate = _FakeGate(calls);
    owners = _FakeStorageOwners();
    replication = _FakeReplication(calls, () => routing);
    pending = _FakePendingContexts(tabs);
    appLinks = _FakeAppLinks();
    routing = _routing({});
    routingSettings = ProxyRoutingSettings.withDefaults();
    container = ProviderContainer(
      overrides: [
        pushServiceProvider.overrideWithValue(push),
        engineReadyStateProvider.overrideWith(_EngineReady.new),
        tabRepositoryProvider.overrideWith(() => tabs),
        containerFreezeServiceProvider.overrideWith(() => freeze),
        startupBrowsingDataCleanupProvider.overrideWith(() => cleanup),
        containerMembershipGateProvider.overrideWith(() => gate),
        storageOwnersProvider.overrideWith(() => owners),
        containerRoutingSnapshotProvider.overrideWith((ref) => routing),
        proxyRoutingSettingsWithDefaultsProvider.overrideWith(
          (ref) => routingSettings,
        ),
        proxySettingsReplicationProvider.overrideWith(() => replication),
        pendingIsolationContextsProvider.overrideWith(() => pending),
        appLinkPolicyReplicationProvider.overrideWith(() => appLinks),
        notificationClickReplyWaitProvider.overrideWithValue(_replyWait),
      ],
    );
    addTearDown(container.dispose);
  });

  List<ContainerFreezeNotice> notices() =>
      container.read(containerFreezeNoticesProvider);

  /// Starts the service as main.dart does, with the engine not ready yet.
  void start() {
    container.listen(webNotificationClickServiceProvider, (_, _) {});
  }

  void engineReady() =>
      (container.read(engineReadyStateProvider.notifier) as _EngineReady)
          .ready();

  test('a tap waits for the engine', () async {
    push.waiting.add(_click('a', 'gvctx.work'));

    start();
    await pumpEventQueue();

    expect(push.taken, 0);
    expect(push.delivered, isEmpty);

    engineReady();
    await pumpEventQueue();

    expect(push.delivered, ['a']);
  });

  test(
    "the route of the tap's storage is checked before it is delivered",
    () async {
      push.waiting.add(_click('a', 'gvctx.work'));

      start();
      engineReady();
      await pumpEventQueue();

      expect(tabs.routingAsked, [
        ['gvctx.work'],
      ]);
      expect(push.delivered, ['a']);
    },
  );

  test('a tap of the default storage checks the general route', () async {
    push.waiting.add(_click('a', null));

    start();
    engineReady();
    await pumpEventQueue();

    expect(tabs.routingAsked, [
      [generalContextId],
    ]);
    expect(push.delivered, ['a']);
  });

  test(
    'a tap is not delivered while no route is ready for its storage',
    () async {
      tabs.routingReady = false;
      push.waiting.add(_click('a', 'gvctx.work'));

      start();
      engineReady();
      await pumpEventQueue();

      expect(tabs.routingAsked, isNotEmpty);
      expect(push.delivered, isEmpty);
    },
  );

  test('every waiting tap is delivered, oldest first', () async {
    push.waiting.addAll([_click('a', null), _click('b', 'gvctx.work')]);

    start();
    engineReady();
    await pumpEventQueue();

    expect(push.delivered, ['a', 'b']);
  });

  test(
    'a tap that lands while another is being delivered is not left',
    () async {
      final gate = Completer<bool>();
      tabs.routingGate = gate;
      push.waiting.add(_click('a', null));

      start();
      engineReady();
      await pumpEventQueue();
      expect(push.delivered, isEmpty);

      // Parked after the loop's last take would have found nothing.
      push.waiting.add(_click('b', null));
      unawaited(
        container
            .read(webNotificationClickServiceProvider.notifier)
            .deliverWaitingClicks(),
      );

      tabs.routingGate = null;
      gate.complete(true);
      await pumpEventQueue();

      expect(push.delivered, ['a', 'b']);
    },
  );

  test('a failing pick-up is survived and the next one works', () async {
    push.failNextTake = true;
    push.waiting.add(_click('a', null));

    start();
    engineReady();
    await pumpEventQueue();
    expect(push.delivered, isEmpty);

    await container
        .read(webNotificationClickServiceProvider.notifier)
        .deliverWaitingClicks();

    expect(push.delivered, ['a']);
  });

  test('a refusal by native does not stop the taps behind it', () async {
    push.outcomes['a'] = NotificationClickOutcome.contextRestricted;
    push.waiting.addAll([_click('a', null), _click('b', null)]);

    start();
    engineReady();
    await pumpEventQueue();

    expect(push.delivered, ['a', 'b']);
  });

  group('a tap that fails', () {
    test('in the hand-over is released, its notification kept, and the taps '
        'behind it are delivered', () async {
      push.failDeliver.add('a');
      push.waiting.addAll([_click('a', null), _click('b', null)]);

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, ['a', 'b']);
      expect(push.released, [('a', false)]);
    });

    test('before the hand-over is released all the same', () async {
      freeze.fail = true;
      push.waiting.addAll([_click('a', 'gvctx.work'), _click('b', null)]);

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, ['b']);
      expect(push.released, [('a', false)]);
    });

    test('and cannot be released does not stop the taps behind it', () async {
      push
        ..failDeliver.add('a')
        ..failRelease = true;
      push.waiting.addAll([_click('a', null), _click('b', null)]);

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, ['a', 'b']);
    });
  });

  group('the startup cleanup of browsing data', () {
    test('is started and waited for before a tap is handed over', () async {
      final done = Completer<void>();
      cleanup.done = done;
      push.waiting.add(_click('a', null));

      start();
      engineReady();
      await pumpEventQueue();

      // A cold start's tap can come before the browser screen starts it.
      expect(calls, ['cleanup start', 'cleanup wait']);
      expect(push.delivered, isEmpty);

      done.complete();
      await pumpEventQueue();

      expect(push.delivered, ['a']);
    });

    test('is not waited for by a tap that is not delivered', () async {
      tabs.routingReady = false;
      push.waiting.add(_click('a', null));

      start();
      engineReady();
      await pumpEventQueue();

      expect(calls, isEmpty);
    });
  });

  test('a tap with no route tells the user', () async {
    tabs.routingReady = false;
    push.waiting.add(_click('a', null));

    start();
    engineReady();
    await pumpEventQueue();

    expect(notices(), [isA<NotificationWaitsForRouting>()]);
  });

  test('a tap native refuses for a frozen storage reads the registry again '
      'and tells the user', () async {
    push.outcomes['a'] = NotificationClickOutcome.contextRestricted;
    push.waiting.add(_click('a', 'gvctx.work'));

    start();
    engineReady();
    await pumpEventQueue();

    // So that the next tap asks to resume.
    expect(calls, contains('gate refresh'));
    expect(notices(), [isA<NotificationContainerFrozen>()]);
    expect(push.released, [('a', false)]);
  });

  test('a delivered tap tells the user nothing', () async {
    push.waiting.add(_click('a', 'gvctx.work'));

    start();
    engineReady();
    await pumpEventQueue();

    expect(notices(), isEmpty);
  });

  group('a storage a freeze restricts', () {
    test(
      'is asked about before the route is checked, and a yes delivers',
      () async {
        push.waiting.add(_click('a', 'gvctx.work'));

        start();
        engineReady();
        await pumpEventQueue();

        expect(calls, [
          'freeze gvctx.work',
          'cleanup start',
          'cleanup wait',
          'route installed',
          'deliver a',
        ]);
        expect(push.released, isEmpty);
      },
    );

    test('the default storage is never asked about', () async {
      push.waiting.add(_click('a', null));

      start();
      engineReady();
      await pumpEventQueue();

      expect(freeze.asked, isEmpty);
      expect(push.delivered, ['a']);
    });

    test('a no leaves the notification showing and checks no route', () async {
      freeze.opening = StorageOpening.declined;
      push.waiting.add(_click('a', 'gvctx.work'));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, isEmpty);
      expect(tabs.routingAsked, isEmpty);
      expect(push.released, [('a', false)]);
    });

    test('recovery leaves the notification showing', () async {
      freeze.opening = StorageOpening.waitsForRecovery;
      push.waiting.add(_click('a', 'gvctx.work'));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, isEmpty);
      expect(push.released, [('a', false)]);
    });

    test('data waiting to be deleted takes the notification with it', () async {
      freeze.opening = StorageOpening.dataBeingDeleted;
      push.waiting.add(_click('a', 'gvctx.work'));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, isEmpty);
      expect(tabs.routingAsked, isEmpty);
      expect(push.released, [('a', true)]);
    });

    test('a refusal does not stop the taps behind it', () async {
      freeze.opening = StorageOpening.declined;
      push.waiting.addAll([_click('a', 'gvctx.work'), _click('b', null)]);

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, ['b']);
      expect(push.released, [('a', false)]);
    });
  });

  test('a tap with no route is released, its notification kept', () async {
    tabs.routingReady = false;
    push.waiting.add(_click('a', null));

    start();
    engineReady();
    await pumpEventQueue();

    expect(push.released, [('a', false)]);
  });

  test('a tap native refuses is released, its notification kept', () async {
    push.outcomes['a'] = NotificationClickOutcome.contextRestricted;
    push.waiting.add(_click('a', null));

    start();
    engineReady();
    await pumpEventQueue();

    expect(push.released, [('a', false)]);
  });

  test('a delivered tap is not released', () async {
    push.waiting.add(_click('a', null));

    start();
    engineReady();
    await pumpEventQueue();

    expect(push.released, isEmpty);
  });

  test('a private tap checks the private route', () async {
    push.waiting.add(_click('a', null, private: true));

    start();
    engineReady();
    await pumpEventQueue();

    expect(tabs.routingAsked, [
      [privateContextId],
    ]);
    expect(push.delivered, ['a']);
  });

  group('an isolation group with no tab left', () {
    const group = 'iso1_group';

    test(
      "is not delivered while it would take another route than its container's",
      () async {
        routing = _routing({
          generalContextId: ['tor'],
          'gvctx.work': ['proxy-1'],
        });
        owners.lastContainers = [_container('work', 'gvctx.work')];
        push.waiting.add(_click('a', group));

        start();
        engineReady();
        await pumpEventQueue();

        expect(push.delivered, isEmpty);
        expect(push.released, [('a', false)]);
        expect(notices(), [isA<NotificationGroupWithoutRoute>()]);
      },
    );

    test('is delivered when its container takes the general route', () async {
      routing = _routing({
        generalContextId: ['tor'],
      });
      owners.lastContainers = [_container('work', 'gvctx.work')];
      push.waiting.add(_click('a', group));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, ['a']);
    });

    test('is not delivered while its containers are not known', () async {
      routing = _routing({
        generalContextId: ['tor'],
      });
      push.waiting.add(_click('a', group));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, isEmpty);
      expect(push.released, [('a', false)]);
      expect(notices(), [isA<NotificationGroupWithoutRoute>()]);
    });

    test('is not delivered while routing decides nothing for it: nothing holds '
        'it, and its worker cannot reach the network', () async {
      routing = _routing({
        generalContextId: ['tor'],
      }, known: const []);
      owners.lastContainers = [null];
      push.waiting.add(_click('a', group));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, isEmpty);
      expect(push.released, [('a', false)]);
      expect(notices(), [isA<NotificationGroupWithoutRoute>()]);
    });

    test('is not delivered on a route of its own routing decides nothing '
        'for', () async {
      routing = _routing({
        generalContextId: ['tor'],
        group: ['proxy-1'],
      }, known: const []);
      owners.lastContainers = [_container('work', 'gvctx.work')];
      push.waiting.add(_click('a', group));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, isEmpty);
      expect(notices(), [isA<NotificationGroupWithoutRoute>()]);
    });

    test('is delivered when it belongs to no container', () async {
      routing = _routing({
        generalContextId: ['tor'],
      });
      owners.lastContainers = [null];
      push.waiting.add(_click('a', group));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, ['a']);
    });

    test('is not delivered while its last containers took different '
        'routes', () async {
      routing = _routing({
        generalContextId: ['tor'],
        'gvctx.work': ['proxy-1'],
      });
      owners.lastContainers = [
        _container('home', 'gvctx.home'),
        _container('work', 'gvctx.work'),
      ];
      push.waiting.add(_click('a', group));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, isEmpty);
      expect(notices(), [isA<NotificationGroupWithoutRoute>()]);
    });

    // The tap's own hold gives the group a relation, its container's: that
    // is no route of the group's own, and another of its last containers
    // may take another route.
    test('is not delivered on the relation its hold gives it while its last '
        'containers took different routes', () async {
      routing = _routing({
        generalContextId: ['tor'],
        'gvctx.work': ['proxy-1'],
        group: ['proxy-1'],
      });
      owners.lastContainers = [null, _container('work', 'gvctx.work')];
      push.waiting.add(_click('a', group));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, isEmpty);
      expect(push.released, [('a', false)]);
      expect(notices(), [isA<NotificationGroupWithoutRoute>()]);
    });

    test('is delivered on the relation its hold gives it when its last '
        'containers took that route', () async {
      routing = _routing({
        generalContextId: ['tor'],
        'gvctx.work': ['proxy-1'],
        group: ['proxy-1'],
      });
      owners.lastContainers = [_container('work', 'gvctx.work')];
      push.waiting.add(_click('a', group));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, ['a']);
    });

    test('is not delivered while no routing is computed', () async {
      routing = null;
      owners.lastContainers = [_container('work', 'gvctx.work')];
      push.waiting.add(_click('a', group));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, isEmpty);
      expect(push.released, [('a', false)]);
    });
  });

  group('the route Gecko enforces', () {
    test(
      'is checked after the startup cleanup, right before delivery',
      () async {
        push.waiting.add(_click('a', 'gvctx.work'));

        start();
        engineReady();
        await pumpEventQueue();

        expect(calls, [
          'freeze gvctx.work',
          'cleanup start',
          'cleanup wait',
          'route installed',
          'deliver a',
        ]);
      },
    );

    test(
      'holds a tap back while it is older than the routing Dart computes',
      () async {
        // The group's route is computed from its tabs, but Gecko still holds
        // a snapshot in which it inherits the direct general route.
        routing = _routing({
          generalContextId: [],
          'iso1_group': ['proxy-1'],
        });
        owners.tabs = true;
        replication.installed = _routing({generalContextId: []});
        push.waiting.add(_click('a', 'iso1_group'));

        start();
        engineReady();
        await pumpEventQueue();

        expect(push.delivered, isEmpty);
        expect(push.released, [('a', false)]);
        expect(notices(), [isA<NotificationWaitsForRouting>()]);
      },
    );

    test('holds a tap back while native says its route cannot carry '
        'traffic', () async {
      push.outcomes['a'] = NotificationClickOutcome.routeUnavailable;
      push.waiting.add(_click('a', 'gvctx.work'));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.released, [('a', false)]);
      expect(notices(), [isA<NotificationWaitsForRouting>()]);
    });

    test('holds a tap back when the routing changed while it waited for '
        'Gecko', () async {
      // Direct when the tap started waiting; the user switched to a proxy
      // before Gecko acknowledged anything newer than the direct route.
      routing = _routing({generalContextId: []});
      replication
        ..installed = _routing({generalContextId: []})
        ..whileWaiting = () {
          routing = _routing({
            generalContextId: ['proxy-1'],
          });
          container.invalidate(containerRoutingSnapshotProvider);
        };
      push.waiting.add(_click('a', 'gvctx.work'));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, isEmpty);
      expect(push.released, [('a', false)]);
      expect(notices(), [isA<NotificationWaitsForRouting>()]);
    });

    test('delivers a tap once Gecko holds the routing that changed while it '
        'waited', () async {
      routing = _routing({generalContextId: []});
      replication.whileWaiting = () {
        routing = _routing({
          generalContextId: ['proxy-1'],
        });
        container.invalidate(containerRoutingSnapshotProvider);
        replication.installed = routing;
      };
      push.waiting.add(_click('a', 'gvctx.work'));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, ['a']);
    });

    test('a private tap waits for the private route', () async {
      routing = _routing({
        privateContextId: ['tor'],
      });
      replication.installed = _routing({});
      push.waiting.add(_click('a', null, private: true));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, isEmpty);
    });
  });

  test('a group with tabs takes the route routing derives from them', () async {
    routing = _routing({
      generalContextId: ['tor'],
      'gvctx.work': ['proxy-1'],
    });
    owners.tabs = true;
    push.waiting.add(_click('a', 'iso1_group'));

    start();
    engineReady();
    await pumpEventQueue();

    expect(push.delivered, ['a']);
  });

  test('a group with a route the user set on it is delivered, whatever its '
      'last containers took', () async {
    routingSettings = ProxyRoutingSettings.withDefaults(
      isolationContextRoutes: {
        'iso1_group': const SingboxProxyConnectionId('proxy-1'),
      },
    );
    routing = _routing({
      generalContextId: ['tor'],
      'iso1_group': ['proxy-1'],
    });
    owners.lastContainers = [_container('work', 'gvctx.work')];
    push.waiting.add(_click('a', 'iso1_group'));

    start();
    engineReady();
    await pumpEventQueue();

    expect(push.delivered, ['a']);
  });

  test(
    "a tap of a container's own storage is not handed over while the "
    'container is being deleted: no hold would refuse its window after',
    () async {
      final ending = Completer<void>();
      final deleting = gate.whileDeleting('owner', () => ending.future);
      push.waiting.add(_click('a', 'gvctx.work'));

      start();
      engineReady();
      await pumpEventQueue();

      ending.complete();
      await deleting;
      expect(push.delivered, isEmpty);
      expect(push.released, [('a', false)]);
      expect(notices(), [isA<NotificationContainerDeleted>()]);
    },
  );

  group('a deleted container whose site data was kept', () {
    test('takes its notification with it, and the user is told', () async {
      owners.deleted.add('gvctx.gone');
      routing = _routing({generalContextId: []});
      push.waiting.add(_click('a', 'gvctx.gone'));

      start();
      engineReady();
      await pumpEventQueue();

      // Routing has no route of its own for it, and the general one is not
      // the one its pages took.
      expect(push.delivered, isEmpty);
      expect(push.released, [('a', true)]);
      expect(notices(), [isA<NotificationContainerDeleted>()]);
    });

    test('while the tap waits takes its notification with it, though the '
        'general route it falls back to is installed', () async {
      routing = _routing({
        'gvctx.work': ['proxy-1'],
      });
      replication.whileWaiting = () {
        // Deleted, its data kept: routing has no entry for it any more.
        owners.deleted.add('gvctx.work');
        routing = _routing({generalContextId: []});
        container.invalidate(containerRoutingSnapshotProvider);
        replication.installed = routing;
      };
      push.waiting.add(_click('a', 'gvctx.work'));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, isEmpty);
      expect(push.released, [('a', true)]);
      expect(notices(), [isA<NotificationContainerDeleted>()]);
    });

    test('is not the default storage, which has no container', () async {
      owners.deleted.add(generalContextId);
      push.waiting.add(_click('a', null));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, ['a']);
    });
  });

  group('the routing generation', () {
    test('Gecko acknowledged the route in is handed to native', () async {
      replication.generation = 41;
      push.waiting.add(_click('a', 'gvctx.work'));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.generations, {'a': 41});
    });

    test(
      'moving on while ownership is read again holds the tap back',
      () async {
        var lookUps = 0;
        owners.onLookUp = () {
          // The third look-up is the one after the generation was read,
          // past the wait and the container's owner for the gate: a push
          // lands then.
          if (++lookUps == 3) replication.generation++;
        };
        push.waiting.add(_click('a', 'gvctx.work'));

        start();
        engineReady();
        await pumpEventQueue();

        expect(push.delivered, isEmpty);
        expect(push.released, [('a', false)]);
        expect(notices(), [isA<NotificationWaitsForRouting>()]);
      },
    );

    test("is the newest one's, not that of an older one with the same route, "
        'which a cold start has just replaced', () async {
      // The tap's container is routed already when a second push follows,
      // for something else. Native acknowledges it at once, and Dart hears
      // of it later.
      routing = _routing({generalContextId: []});
      replication
        ..installed = routing
        ..generation = 1
        ..waitForAcknowledgement = true;
      routing = _routing({generalContextId: []}, held: ['iso2_other']);
      container.invalidate(containerRoutingSnapshotProvider);
      push.nativeGeneration = 2;
      push.waiting.add(_click('a', 'gvctx.work'));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, isEmpty);

      replication.acknowledge(routing!, 2);
      await pumpEventQueue();

      expect(push.delivered, ['a']);
      expect(push.generations, {'a': 2});
      expect(push.released, isEmpty);
      expect(notices(), isEmpty);
    });

    group("of a tap that takes a hold for its storage's window", () {
      setUp(() {
        // The tab is open in the storage: the snapshot Gecko acknowledged
        // gives it its route already.
        owners.tabs = true;
        routing = _routing({
          generalContextId: ['tor'],
        });
        replication
          ..installed = routing
          ..generation = 7
          ..waitForAcknowledgement = true;
        push.nativeGeneration = 7;
      });

      test("is the one Gecko acknowledged with the hold, not an older one "
          'with the same route', () async {
        // Taking the hold lists the storage as held: the snapshot changes,
        // the route does not. Native acknowledges it at once, and Dart
        // hears of it later.
        pending.onReserve = () {
          routing = _routing(
            {
              generalContextId: ['tor'],
            },
            held: ['iso1_group'],
          );
          container.invalidate(containerRoutingSnapshotProvider);
          push.nativeGeneration = 8;
        };
        push.waiting.add(_click('a', 'iso1_group'));

        start();
        engineReady();
        await pumpEventQueue();

        expect(push.delivered, isEmpty);

        replication.acknowledge(routing!, 8);
        await pumpEventQueue();

        expect(push.delivered, ['a']);
        expect(push.generations, {'a': 8});
        expect(push.released, isEmpty);
        expect(notices(), isEmpty);
        expect(pending.released, isEmpty);
      });

      test(
        'is the one Gecko holds when the hold changes no snapshot',
        () async {
          // Another hold lists the storage already.
          routing = _routing(
            {
              generalContextId: ['tor'],
            },
            held: ['iso1_group'],
          );
          replication.installed = routing;
          push.waiting.add(_click('a', 'iso1_group'));

          start();
          engineReady();
          await pumpEventQueue();

          expect(push.delivered, ['a']);
          expect(push.generations, {'a': 7});
        },
      );

      test("keeps the notification when Gecko does not acknowledge the hold's "
          'snapshot in time, and lets the hold go', () async {
        replication.waitForAcknowledgement = false;
        pending.onReserve = () {
          routing = _routing(
            {
              generalContextId: ['tor'],
            },
            held: ['iso1_group'],
          );
          container.invalidate(containerRoutingSnapshotProvider);
          push.nativeGeneration = 8;
        };
        push.waiting.add(_click('a', 'iso1_group'));

        start();
        engineReady();
        await pumpEventQueue();

        expect(push.delivered, isEmpty);
        expect(push.released, [('a', false)]);
        expect(notices(), [isA<NotificationWaitsForRouting>()]);
        expect(pending.released, hasLength(1));
      });
    });

    test('native no longer holds keeps the notification', () async {
      push.outcomes['a'] = NotificationClickOutcome.routingChanged;
      push.waiting.add(_click('a', 'gvctx.work'));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.released, [('a', false)]);
      expect(notices(), [isA<NotificationWaitsForRouting>()]);
    });
  });

  test('a tap whose notification was replaced or closed is not released and '
      'tells the user nothing', () async {
    push.outcomes['a'] = NotificationClickOutcome.superseded;
    push.waiting.add(_click('a', 'gvctx.work'));

    start();
    engineReady();
    await pumpEventQueue();

    // Native ended it, and left the replacement showing.
    expect(push.released, isEmpty);
    expect(notices(), isEmpty);
  });

  group("the window an isolated storage's worker opens", () {
    test('is held in its container before its route is checked, and the '
        'hold goes with the tap for the window', () async {
      owners.tabs = true;
      push.waiting.add(_click('a', 'iso1_group'));

      start();
      engineReady();
      await pumpEventQueue();

      final [(reservation, routeChecksBefore)] = pending.reserved;
      expect(
        (reservation.contextId, reservation.containerId),
        ('iso1_group', 'owner'),
      );
      // The route checked is the one the hold keeps.
      expect(routeChecksBefore, 0);
      expect(push.delivered, ['a']);
      expect(push.holdIds['a'], reservation.holdId);
      // Native's window time, which the hold then waits out for the window.
      expect(pending.awaiting, [
        (reservation, const Duration(milliseconds: _windowMillis)),
      ]);
      expect(pending.released, isEmpty);
    });

    test("carries its container's history exclusion to the window", () async {
      owners.tabs = true;
      owners.excludingHistory.add('iso1_excluded');
      push.waiting.addAll([
        _click('a', 'iso1_excluded'),
        _click('b', 'iso1_group'),
      ]);

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, ['a', 'b']);
      expect(push.historyExclusions, {'a': true, 'b': false});
      // Asked again as the window opens, and where its tab is filed.
      expect(push.historyOwners, {'a': 'owner', 'b': 'owner'});
    });

    test('names no container for the window of a tap in the default or a '
        'private storage: its tab is filed in none', () async {
      push.waiting.addAll([
        _click('a', null),
        _click('b', null, private: true),
      ]);

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, ['a', 'b']);
      expect(push.historyOwners, {'a': null, 'b': null});
      expect(push.holdIds['a'], isNull);
      expect(push.holdIds['b'], isNull);
    });

    test('lets the hold go when the tap is not delivered', () async {
      owners.tabs = true;
      push.outcomes['a'] = NotificationClickOutcome.routeUnavailable;
      push.outcomes['b'] = NotificationClickOutcome.routingChanged;
      tabs.routingReady = true;
      push.waiting.addAll([
        _click('a', 'iso1_group'),
        _click('b', 'iso1_group'),
      ]);

      start();
      engineReady();
      await pumpEventQueue();

      expect(pending.released, [
        for (final (reservation, _) in pending.reserved) reservation,
      ]);
      expect(pending.released, hasLength(2));
      expect(pending.awaiting, isEmpty);
    });

    test('lets the hold go when the route check refuses the tap', () async {
      tabs.routingReady = false;
      push.waiting.add(_click('a', 'iso1_group'));

      start();
      engineReady();
      await pumpEventQueue();

      final [(reservation, _)] = pending.reserved;
      expect(pending.released, [reservation]);
      expect(pending.awaiting, isEmpty);
    });

    test("keeps the hold for the window time when the delivery's answer is "
        'lost: native may have delivered the tap, and recorded its window on '
        'the hold', () async {
      owners.tabs = true;
      push.failDeliver.add('a');
      push.waiting.add(_click('a', 'iso1_group'));

      start();
      engineReady();
      await pumpEventQueue();

      final [(reservation, _)] = pending.reserved;
      expect(push.holdIds['a'], reservation.holdId);
      expect(pending.released, isEmpty);
      // The wait then reads which window native recorded on it.
      expect(pending.awaiting, [
        (reservation, const Duration(milliseconds: _windowMillis)),
      ]);
      // The tap itself is released as after any failure.
      expect(push.released, [('a', false)]);
    });

    test("waits for its container's whole policy before the tap is "
        'delivered', () async {
      owners.tabs = true;
      final installing = tabs.isolationRoutesGate = Completer<bool>();
      push.waiting.add(_click('a', 'iso1_group'));

      start();
      engineReady();
      await pumpEventQueue();

      // The route, direct scope, strict rule and app-link protection of
      // the container for the group: a window opened the moment the tap is
      // delivered loads under them.
      final [(contexts, owner)] = tabs.isolationRoutesAsked;
      expect(contexts, ['iso1_group']);
      expect(owner, 'owner');
      expect(push.delivered, isEmpty);

      installing.complete(true);
      await pumpEventQueue();

      expect(push.delivered, ['a']);
    });

    test("asks whether its route can carry traffic only once its hold's "
        'policy is installed: until then Gecko enforces the route the '
        'storage has without the hold, which may be a blocked one its hold '
        'replaces', () async {
      owners.tabs = true;
      final installing = tabs.isolationRoutesGate = Completer<bool>();
      push.waiting.add(_click('a', 'iso1_group'));

      start();
      engineReady();
      await pumpEventQueue();

      expect(tabs.isolationRoutesAsked, hasLength(1));
      expect(tabs.routingAsked, isEmpty);
      expect(pending.released, isEmpty);

      installing.complete(true);
      await pumpEventQueue();

      expect(tabs.routingAsked, [
        ['iso1_group'],
      ]);
      expect(push.delivered, ['a']);
    });

    test("is not delivered while its container's whole policy is not "
        'installed, and lets the hold go', () async {
      owners.tabs = true;
      tabs.isolationRoutesInstalled = false;
      push.waiting.add(_click('a', 'iso1_group'));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, isEmpty);
      expect(push.released, [('a', false)]);
      expect(notices(), [isA<NotificationWaitsForRouting>()]);
      expect(pending.released, hasLength(1));
    });

    test('is not held into a container being deleted, frozen, or being '
        'frozen', () async {
      owners.tabs = true;
      final ending = Completer<void>();
      final deleting = gate.whileDeleting('owner', () => ending.future);
      push.waiting.add(_click('a', 'iso1_group'));

      start();
      engineReady();
      await pumpEventQueue();

      ending.complete();
      await deleting;
      expect(notices(), [isA<NotificationContainerDeleted>()]);

      gate.restricted.add('owner');
      push.waiting.add(_click('b', 'iso1_group'));
      await container
          .read(webNotificationClickServiceProvider.notifier)
          .deliverWaitingClicks();
      gate.restricted.clear();

      final freezing = Completer<void>();
      final operating = gate.whileOperating('owner', () => freezing.future);
      push.waiting.add(_click('c', 'iso1_group'));
      await container
          .read(webNotificationClickServiceProvider.notifier)
          .deliverWaitingClicks();
      freezing.complete();
      await operating;

      expect(pending.reserved, isEmpty);
      expect(push.delivered, isEmpty);
      // Kept showing, to be tapped again.
      expect(push.released, [('a', false), ('b', false), ('c', false)]);
      expect(notices().skip(1), [
        isA<NotificationContainerFrozen>(),
        isA<NotificationContainerFrozen>(),
      ]);
    });

    test('is not held into a container whose data is being deleted: its '
        'worker would wake in storage Gecko is deleting', () async {
      owners.tabs = true;
      final release = await gate.holdClearing('owner', [
        'ctx-owner',
        'iso1_group',
      ]);
      addTearDown(release);
      push.waiting.add(_click('a', 'iso1_group'));

      start();
      engineReady();
      await pumpEventQueue();

      expect(pending.reserved, isEmpty);
      expect(push.delivered, isEmpty);
      // Kept showing, to be tapped again.
      expect(push.released, [('a', false)]);
      expect(notices(), [isA<NotificationStorageClearing>()]);
    });

    test('handed to Gecko before a clear of its storage starts goes first: '
        'the clear waits for the hand-over to end', () async {
      owners.tabs = true;
      final answering = push.holdDeliver['a'] = Completer<void>();
      push.waiting.add(_click('a', 'iso1_group'));

      start();
      engineReady();
      await pumpEventQueue();
      expect(push.delivered, ['a']);

      var held = false;
      final holding = gate
          .holdClearing('owner', ['ctx-owner', 'iso1_group'])
          .then((release) {
            held = true;
            return release;
          });
      await pumpEventQueue();
      expect(held, isFalse);

      answering.complete();
      final release = await holding;
      addTearDown(release);
      expect(notices(), isEmpty);
    });

    test("is refused, the notification kept, when native's own record says "
        'its storage is being cleared', () async {
      owners.tabs = true;
      push.outcomes['a'] = NotificationClickOutcome.contextClearing;
      push.waiting.add(_click('a', 'iso1_group'));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.released, [('a', false)]);
      expect(notices(), [isA<NotificationStorageClearing>()]);
      expect(pending.released, hasLength(1));
    });

    test('is not handed to Gecko when a clear of its storage started while it '
        'waited, and lets the hold go', () async {
      owners.tabs = true;
      final installing = tabs.isolationRoutesGate = Completer<bool>();
      push.waiting.add(_click('a', 'iso1_group'));

      start();
      engineReady();
      await pumpEventQueue();
      expect(pending.reserved, hasLength(1));

      final release = await gate.holdClearing('owner', [
        'ctx-owner',
        'iso1_group',
      ]);
      addTearDown(release);
      installing.complete(true);
      await pumpEventQueue();

      expect(push.delivered, isEmpty);
      expect(push.released, [('a', false)]);
      expect(notices(), [isA<NotificationStorageClearing>()]);
      expect(pending.released, hasLength(1));
    });

    test('holds the tap back when a strict rule changed during the startup '
        'cleanup, until Gecko holds it', () async {
      owners.tabs = true;
      routing = _routing({generalContextId: []});
      replication.installed = routing;
      final cleaning = cleanup.done = Completer<void>();
      push.waiting.add(_click('a', 'iso1_group'));

      start();
      engineReady();
      await pumpEventQueue();

      // The container turns strict while the cleanup runs: the same
      // proxies, a rule Gecko does not hold yet.
      routing = _routing(
        {generalContextId: []},
        strictContexts: {
          'iso1_group': ['gvctx.work'],
        },
      );
      container.invalidate(containerRoutingSnapshotProvider);
      cleaning.complete();
      await pumpEventQueue();

      expect(push.delivered, isEmpty);
      expect(notices(), [isA<NotificationWaitsForRouting>()]);
      expect(pending.released, hasLength(1));

      replication.installed = routing;
      push.waiting.add(_click('b', 'iso1_group'));
      await container
          .read(webNotificationClickServiceProvider.notifier)
          .deliverWaitingClicks();

      expect(push.delivered, ['b']);
    });

    test('holds the tap back while native does not protect its app links as '
        'computed now, and lets the hold go', () async {
      owners.tabs = true;
      appLinks.covers = false;
      push.waiting.add(_click('a', 'iso1_group'));

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, isEmpty);
      expect(notices(), [isA<NotificationWaitsForRouting>()]);
      expect(pending.released, hasLength(1));
    });

    test(
      "counts a delivery native never answers as lost by the deadline: "
      'the hold waits for the window time, and the next tap goes on',
      () async {
        owners.tabs = true;
        push.silentDeliver.add('a');
        push.waiting.addAll([_click('a', 'iso1_group'), _click('b', null)]);

        start();
        engineReady();
        await pumpEventQueue();
        await Future<void>.delayed(_replyWait * 3);
        await pumpEventQueue();

        final [(reservation, _)] = pending.reserved;
        expect(pending.awaiting, [
          (reservation, const Duration(milliseconds: _windowMillis)),
        ]);
        expect(pending.released, isEmpty);
        expect(push.delivered, ['a', 'b']);
      },
    );

    test("is refused when native says a freeze ended its window's hold, and "
        'lets the hold go', () async {
      owners.tabs = true;
      push.outcomes['a'] = NotificationClickOutcome.windowHoldEnded;
      push.waiting.add(_click('a', 'iso1_group'));

      start();
      engineReady();
      await pumpEventQueue();

      expect(notices(), [isA<NotificationContainerFrozen>()]);
      expect(push.released, [('a', false)]);
      expect(pending.released, hasLength(1));
      expect(pending.awaiting, isEmpty);
    });

    test('takes no hold for a storage that needs none', () async {
      owners
        ..tabs = true
        ..deleted.add('iso1_loose');
      push.waiting.addAll([
        // A container's own storage, the default one, a private one, and
        // an isolated one in no container.
        _click('a', 'gvctx.work'),
        _click('b', null),
        _click('c', 'iso1_group', private: true),
        _click('d', 'iso1_loose'),
      ]);

      start();
      engineReady();
      await pumpEventQueue();

      expect(push.delivered, ['a', 'b', 'c', 'd']);
      expect(push.holdIds, {'a': null, 'b': null, 'c': null, 'd': null});
      expect(pending.reserved, isEmpty);
    });
  });
}

NotificationClickHandoff _click(
  String id,
  String? contextId, {
  bool private = false,
}) => NotificationClickHandoff(
  clickId: id,
  contextId: contextId,
  private: private,
  windowMillis: _windowMillis,
);

/// How long a delivered tap lets its worker open a window, as native says.
const _windowMillis = 60000;

/// How long a delivery waits for native's answer here.
const _replyWait = Duration(milliseconds: 50);

/// Every proxy [relations] name is starting. Routing decided the isolated
/// contexts [known] (a row, a hold or a web app names each), which by default
/// are those the taps here run in.
ContainerRoutingSnapshot _routing(
  Map<String, List<String>> relations, {
  Map<String, List<String>> strictContexts = const {},
  List<String> known = const ['iso1_excluded', 'iso1_group', 'iso1_loose'],
  List<String> held = const [],
}) => ContainerRoutingSnapshot(
  proxies: const [],
  relations: relations,
  directScopes: const {},
  siteAssignments: const {},
  strictContexts: strictContexts,
  awaitingProxyIds: {for (final route in relations.values) ...route}.toList(),
  knownIsolationContexts: known,
  heldIsolationContexts: held,
);

ContainerData _container(
  String id,
  String contextId, {
  bool excludeFromHistory = false,
}) => ContainerData(
  id: id,
  name: id,
  color: Colors.blue,
  orderKey: id,
  metadata: ContainerMetadata.withDefaults(
    contextualIdentity: contextId,
    excludeFromHistory: excludeFromHistory,
  ),
);

class _FakeStorageOwners extends StorageOwners {
  bool tabs = false;
  List<ContainerData?>? lastContainers;
  final asked = <String>[];

  /// Storages whose container was deleted; every other has one.
  final deleted = <String>{};

  /// Storages whose container keeps its tabs out of history.
  final excludingHistory = <String>{};

  /// Runs on every look-up of an owner, before it answers.
  void Function()? onLookUp;

  @override
  void build() {}

  @override
  Future<ContainerData?> containerOwning(String contextId) async {
    onLookUp?.call();
    return deleted.contains(contextId)
        ? null
        : _container(
            'owner',
            contextId,
            excludeFromHistory: excludingHistory.contains(contextId),
          );
  }

  @override
  Future<bool> hasTabs(String contextId) async {
    asked.add(contextId);
    return tabs;
  }

  @override
  Future<List<ContainerData?>?> lastContainersOf(String contextId) async =>
      lastContainers;
}

/// Gecko holds [installed], or by default the snapshot Dart computes.
class _FakeReplication extends ProxySettingsReplication {
  _FakeReplication(this.calls, this.computed);

  final List<String> calls;
  final ContainerRoutingSnapshot? Function() computed;
  ContainerRoutingSnapshot? installed;

  /// Runs while a tap waits for its route, before Gecko acknowledges.
  void Function()? whileWaiting;

  @override
  void build() {}

  /// Whether a wait lasts until [acknowledge] satisfies it, rather than
  /// timing out at once.
  bool waitForAcknowledgement = false;
  final _waiting =
      <(bool Function(ContainerRoutingSnapshot), Completer<bool>)>[];

  @override
  Future<bool> waitUntilInstalled(
    bool Function(ContainerRoutingSnapshot installed) test, {
    required Duration timeout,
  }) async {
    calls.add('route installed');
    whileWaiting?.call();
    if (installedSatisfies(test) || !waitForAcknowledgement) {
      return installedSatisfies(test);
    }
    final waiter = Completer<bool>();
    _waiting.add((test, waiter));
    return await waiter.future;
  }

  /// Dart hears that Gecko acknowledged [snapshot] under [generation].
  void acknowledge(ContainerRoutingSnapshot snapshot, int generation) {
    installed = snapshot;
    this.generation = generation;
    for (final entry in [..._waiting]) {
      final (test, waiter) = entry;
      if (!test(snapshot)) continue;
      _waiting.remove(entry);
      waiter.complete(true);
    }
  }

  @override
  bool installedSatisfies(
    bool Function(ContainerRoutingSnapshot snapshot) test,
  ) {
    final snapshot = installed ?? computed();
    return snapshot != null && test(snapshot);
  }

  /// The generation of what Gecko holds.
  int generation = 7;

  @override
  int? installedGenerationIf(
    bool Function(ContainerRoutingSnapshot snapshot) test,
  ) => installedSatisfies(test) ? generation : null;
}

class _EngineReady extends EngineReadyState {
  @override
  bool build() => false;

  void ready() => state = true;
}

class _FakeTabRepository extends TabRepository {
  _FakeTabRepository(this.calls);

  final List<String> calls;
  final routingAsked = <List<String>>[];
  bool routingReady = true;
  Completer<bool>? routingGate;

  @override
  void build() {}

  @override
  Future<bool> ensureRoutingReadyForContexts(Iterable<String> contextIds) {
    routingAsked.add(contextIds.toList());
    final gate = routingGate;
    return gate?.future ?? Future.value(routingReady);
  }

  /// Each wait for isolation contexts' whole policy, with their container.
  final isolationRoutesAsked = <(List<String>, String?)>[];
  bool isolationRoutesInstalled = true;
  Completer<bool>? isolationRoutesGate;

  @override
  Future<bool> ensureIsolationRoutesInstalled(
    Iterable<String> contextIds,
    ContainerData? container,
  ) {
    isolationRoutesAsked.add((contextIds.toList(), container?.id));
    calls.add('isolation routes installed');
    final gate = isolationRoutesGate;
    return gate?.future ?? Future.value(isolationRoutesInstalled);
  }
}

class _FakeCleanup extends StartupBrowsingDataCleanup {
  _FakeCleanup(this.calls);

  final List<String> calls;
  Completer<void>? done;

  @override
  void build() {}

  @override
  Future<void> start() async => calls.add('cleanup start');

  @override
  Future<void> waitUntilDone() async {
    calls.add('cleanup wait');
    await done?.future;
  }
}

class _FakeGate extends ContainerMembershipGate {
  _FakeGate(this.calls);

  final List<String> calls;

  /// Containers frozen as far as native's registry says.
  final restricted = <String>{};

  @override
  void build() {}

  @override
  Future<void> seed() async {}

  @override
  Future<void> refresh() async => calls.add('gate refresh');

  @override
  bool isRestricted(String? containerId) =>
      containerId != null &&
      (restricted.contains(containerId) || operationsOn(containerId) > 0);
}

class _FakeFreezeService extends ContainerFreezeService {
  _FakeFreezeService(this.calls);

  final List<String> calls;
  final List<String> asked = [];
  StorageOpening opening = StorageOpening.open;
  bool fail = false;

  @override
  void build() {}

  @override
  Future<StorageOpening> resumeStorageToOpen(
    String contextId, {
    Duration waitForScreen = Duration.zero,
  }) async {
    asked.add(contextId);
    calls.add('freeze $contextId');
    if (fail) throw StateError('registry unreadable');
    return opening;
  }
}

class _FakePushService extends GeckoPushService {
  _FakePushService(this.calls);

  final List<String> calls;
  final List<NotificationClickHandoff> waiting = [];
  final List<String> delivered = [];
  final List<(String, bool)> released = [];
  final Map<String, NotificationClickOutcome> outcomes = {};
  int taken = 0;
  bool failNextTake = false;
  final Set<String> failDeliver = {};
  bool failRelease = false;

  @override
  Future<NotificationClickHandoff?> takeNotificationClick() async {
    taken++;
    if (failNextTake) {
      failNextTake = false;
      throw StateError('channel not up');
    }
    return waiting.isEmpty ? null : waiting.removeAt(0);
  }

  @override
  Future<void> releaseNotificationClick(
    String clickId, {
    required bool dismissNotification,
  }) async {
    if (failRelease) throw StateError('channel not up');
    released.add((clickId, dismissNotification));
  }

  /// The routing generation each delivery named, by tap.
  final Map<String, int> generations = {};

  /// The hold each delivery named for its window, by tap.
  final Map<String, String?> holdIds = {};

  /// Whether each delivery kept its window out of history, by tap.
  final Map<String, bool> historyExclusions = {};

  /// The container each delivery named for its window's history, by tap.
  final Map<String, String?> historyOwners = {};

  @override
  Future<NotificationClickOutcome> deliverNotificationClick(
    String clickId, {
    required int routingGeneration,
    String? holdId,
    bool excludeFromHistory = false,
    String? ownerContainerId,
  }) async {
    generations[clickId] = routingGeneration;
    holdIds[clickId] = holdId;
    historyExclusions[clickId] = excludeFromHistory;
    historyOwners[clickId] = ownerContainerId;
    delivered.add(clickId);
    calls.add('deliver $clickId');
    if (failDeliver.contains(clickId)) throw StateError('channel not up');
    if (nativeGeneration case final acknowledged?
        when acknowledged != routingGeneration) {
      return NotificationClickOutcome.routingChanged;
    }
    if (silentDeliver.contains(clickId)) {
      return await Completer<NotificationClickOutcome>().future;
    }
    await holdDeliver[clickId]?.future;
    return outcomes[clickId] ?? NotificationClickOutcome.delivered;
  }

  /// Taps whose delivery native answers once their completer completes.
  final Map<String, Completer<void>> holdDeliver = {};

  /// Taps whose delivery native never answers.
  final Set<String> silentDeliver = {};

  /// The routing generation native acknowledged, which a delivery has to
  /// name; any when null.
  int? nativeGeneration;
}

/// Native's app-link protection, as far as the hand-over asks.
class _FakeAppLinks extends AppLinkPolicyReplication {
  bool covers = true;

  @override
  void build() {}

  @override
  bool coversContext(String contextId) => covers;
}

/// The holds taps take for their windows, without native.
class _FakePendingContexts extends PendingIsolationContexts {
  _FakePendingContexts(this.tabs);

  final _FakeTabRepository tabs;

  /// Each reservation handed out, with how many route checks came before it.
  final reserved = <(IsolationContextReservation, int)>[];
  final released = <IsolationContextReservation>[];
  final awaiting = <(IsolationContextReservation, Duration)>[];

  @override
  Map<String, Set<String>> build() => const {};

  /// Runs as a hold is taken, as its change of the routing would.
  void Function()? onReserve;

  @override
  Future<IsolationContextReservation> reserveClick(
    String contextId,
    String containerId,
  ) async {
    final reservation = IsolationContextReservation.forTest(
      contextId,
      containerId,
    );
    reserved.add((reservation, tabs.routingAsked.length));
    onReserve?.call();
    return reservation;
  }

  @override
  void release(IsolationContextReservation reservation) =>
      released.add(reservation);

  @override
  void awaitClickWindow(
    IsolationContextReservation reservation,
    Duration window,
  ) => awaiting.add((reservation, window));
}

// The notifier subclasses below are test doubles: recording what a collaborator
// was asked to do is their whole purpose, and mutable public fields are how the
// tests read it back.
// ignore_for_file: riverpod_lint/avoid_public_notifier_properties

import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart'
    show
        GeckoTrackingProtectionApi,
        IsolationHold,
        IsolationHoldLifetime,
        NotificationWindowFiling;
import 'package:flutter_singbox_proxy/flutter_singbox_proxy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tor/flutter_tor.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:riverpod/experimental/persist.dart';
import 'package:weblibre/core/storage_options.dart';
import 'package:weblibre/data/database/functions/lexo_rank_functions.dart';
import 'package:weblibre/data/database/functions/url_functions.dart';
import 'package:weblibre/features/app_links/domain/services/app_link_policy_replication.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_container_selection.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_open_withdrawn.dart';
import 'package:weblibre/features/geckoview/domain/providers/app_half_epoch.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_list.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/proxy_settings_replication.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/daos/tab.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/database.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/definitions.drift.dart'
    show HistoryExclusionTabsResult, TabCompanion;
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_source.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/site_assignment.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_membership_gate.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/decided_isolation_contexts.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/isolation_holds.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/isolation_membership.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/pending_isolation_contexts.dart';
import 'package:weblibre/features/proxy/data/proxy_connection.dart';
import 'package:weblibre/features/proxy/domain/repositories/container_proxy.dart';
import 'package:weblibre/features/proxy/domain/repositories/singbox_proxy_profiles.dart';
import 'package:weblibre/features/proxy/domain/repositories/singbox_proxy_runtime.dart';
import 'package:weblibre/features/proxy/domain/services/container_routing_snapshot.dart';
import 'package:weblibre/features/proxy/domain/services/proxy_autostart.dart';
import 'package:weblibre/features/proxy/domain/services/proxy_demand.dart';
import 'package:weblibre/features/proxy/domain/services/proxy_pref_baseline.dart';
import 'package:weblibre/features/tor/domain/services/tor_proxy.dart';
import 'package:weblibre/features/user/data/database/definitions.drift.dart'
    show ProxyProfile;
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/data/models/proxy_routing_settings.dart';
import 'package:weblibre/features/user/data/providers.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/proxy_routing_settings.dart';
import '../../../../fake_isolation_holds_service.dart';
import '../../../../held_writes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'container assignments reach the snapshot as explicit relations',
    () async {
      const profileId = SingboxProxyConnectionId('profile-1');
      final assignedContainer = _container(
        id: 'container-1',
        contextId: 'context-a',
        proxyConnectionId: profileId,
      );
      final harness = await _harness(containers: [assignedContainer]);

      final snapshot = await harness.awaitSnapshot();

      expect(snapshot.relations['context-a'], [profileId.encode()]);
    },
  );

  test('bypassed containers get an explicit direct relation', () async {
    final bypassedContainer = _container(
      id: 'container-1',
      contextId: 'context-a',
      bypassGlobalProxy: true,
    );
    final harness = await _harness(
      containers: [bypassedContainer],
      routingSettings: ProxyRoutingSettings.withDefaults(
        regularTabsMode: ProxyRegularTabRoutingMode.all,
        regularTabsProxyConnectionId: const TorProxyConnectionId(),
      ),
    );

    final snapshot = await harness.awaitSnapshot();

    expect(snapshot.relations['context-a'], isEmpty);
    expect(snapshot.directScopes['context-a'], 'context-a');
    expect(snapshot.relations[generalContextId], [
      const TorProxyConnectionId().encode(),
    ]);
  });

  test(
    'mixed bypassed and inherited isolated containers do not bypass globally',
    () async {
      final bypassedContainer = _container(
        id: 'container-direct',
        contextId: 'context-direct',
        bypassGlobalProxy: true,
      );
      final inheritedContainer = _container(
        id: 'container-inherit',
        contextId: 'context-inherit',
      );
      final harness = await _harness(
        containers: [bypassedContainer, inheritedContainer],
        routingSettings: ProxyRoutingSettings.withDefaults(
          regularTabsMode: ProxyRegularTabRoutingMode.all,
          regularTabsProxyConnectionId: const TorProxyConnectionId(),
        ),
        isolationContexts: const {
          'isolation-a': {'container-direct', 'container-inherit'},
        },
        seedIsolatedTabs: true,
      );

      final snapshot = await harness.awaitSnapshot();

      expect(snapshot.relations['context-direct'], isEmpty);
      expect(snapshot.relations[generalContextId], [
        const TorProxyConnectionId().encode(),
      ]);
      // The isolation context inherits rather than aliasing to the bypass, so
      // the globally-proxied container in it keeps its proxy.
      expect(snapshot.relations.containsKey('isolation-a'), isFalse);
    },
  );

  test('a relation whose backend is not running has no endpoint', () async {
    const profileId = SingboxProxyConnectionId('profile-1');
    final harness = await _harness(
      containers: [
        _container(
          id: 'container-1',
          contextId: 'context-a',
          proxyConnectionId: profileId,
        ),
      ],
    );

    final snapshot = await harness.awaitSnapshot();

    // The relation stays, so the extension blocks the container instead of
    // letting it fall through to a direct connection.
    expect(snapshot.relations['context-a'], [profileId.encode()]);
    expect(snapshot.proxies, isEmpty);
  });

  test(
    'an endpoint the startup sequence may still bring up is announced',
    () async {
      const profileId = SingboxProxyConnectionId('profile-1');
      final harness = await _harness(
        containers: [
          _container(
            id: 'container-1',
            contextId: 'context-a',
            proxyConnectionId: profileId,
          ),
        ],
      );

      final snapshot = await harness.awaitSnapshot();

      // Routing is published before autostart has even been asked what it will
      // start, so this relation is "blocked, but possibly only for a moment" —
      // and the extension is told which proxy that applies to.
      expect(snapshot.awaitingProxyIds, [profileId.encode()]);
    },
  );

  test(
    'an endpoint-less relation is a settled block once startup has run',
    () async {
      const profileId = SingboxProxyConnectionId('profile-1');
      final harness = await _harness(
        autostartSettled: true,
        containers: [
          _container(
            id: 'container-1',
            contextId: 'context-a',
            proxyConnectionId: profileId,
          ),
        ],
      );

      final snapshot = await harness.awaitSnapshot();

      // Nothing is bringing this backend up any more, so the extension must stop
      // holding requests for it and let the error page and its "start this
      // proxy?" prompt through.
      expect(snapshot.relations['context-a'], [profileId.encode()]);
      expect(snapshot.awaitingProxyIds, isEmpty);
    },
  );

  test('a sing-box profile nobody is starting is a settled block', () async {
    const starting = SingboxProxyConnectionId('profile-1');
    const idle = SingboxProxyConnectionId('profile-2');
    final harness = await _harness(
      autostartSettled: true,
      // One profile is coming up; the other is stopped and nothing is bringing
      // it up. Reading "sing-box is starting" as one flag for the runtime held
      // the second one behind the first for the extension's whole budget.
      startingSingboxIds: {starting.encode()},
      containers: [
        _container(
          id: 'container-1',
          contextId: 'context-a',
          proxyConnectionId: starting,
        ),
        _container(
          id: 'container-2',
          contextId: 'context-b',
          proxyConnectionId: idle,
        ),
      ],
    );

    final snapshot = await harness.awaitSnapshot();

    expect(snapshot.awaitingProxyIds, [starting.encode()]);
  });

  test(
    'a start autostart has decided on but not yet called is announced',
    () async {
      const profileId = SingboxProxyConnectionId('profile-1');
      final harness = await _harness(
        // The lookups have landed, so the startup as a whole is no longer
        // unknown — but the start itself has not reached the runtime yet, and a
        // gap there would classify this relation as a settled block.
        autostartSettled: true,
        autostartPending: {profileId.encode()},
        containers: [
          _container(
            id: 'container-1',
            contextId: 'context-a',
            proxyConnectionId: profileId,
          ),
        ],
      );

      final snapshot = await harness.awaitSnapshot();

      expect(snapshot.awaitingProxyIds, [profileId.encode()]);
    },
  );

  test(
    'a proxy a waiting launch asked for is announced as still starting',
    () async {
      const profileId = SingboxProxyConnectionId('profile-1');
      final harness = await _harness(
        autostartSettled: true,
        // A Custom Tab or PWA is waiting for this backend right now. Startup is
        // over, so nothing else vouches for it — and calling it a settled block
        // releases the very requests that launch is waiting on into an error
        // page, seconds before its endpoint appears.
        demandPending: {profileId.encode()},
        containers: [
          _container(
            id: 'container-1',
            contextId: 'context-a',
            proxyConnectionId: profileId,
          ),
        ],
      );

      final snapshot = await harness.awaitSnapshot();

      expect(snapshot.awaitingProxyIds, [profileId.encode()]);
    },
  );

  test('nothing is a settled block until the demand read has landed', () async {
    const profileId = SingboxProxyConnectionId('profile-1');
    final harness = await _harness(
      autostartSettled: true,
      // The isolate has not yet asked native whether a launch is waiting. Until
      // it has, "nothing is being started" is a guess, not an answer.
      demandSettled: false,
      containers: [
        _container(
          id: 'container-1',
          contextId: 'context-a',
          proxyConnectionId: profileId,
        ),
      ],
    );

    final snapshot = await harness.awaitSnapshot();

    expect(snapshot.awaitingProxyIds, [profileId.encode()]);
  });

  test('a live endpoint is never announced as still starting', () async {
    const profileId = SingboxProxyConnectionId('profile-1');
    final runtime = _FakeSingboxRuntimeRepository(
      SingboxProxyRuntimeState(
        status: SingboxProxyRuntimeStatus.running,
        endpoints: [
          SingboxProxyRuntimeEndpoint(
            profileId: profileId.encode(),
            host: '127.0.0.1',
            port: 12080,
            username: 'user',
            password: 'pass',
          ),
        ],
      ),
    );
    final harness = await _harness(
      runtimeRepository: runtime,
      containers: [
        _container(
          id: 'container-1',
          contextId: 'context-a',
          proxyConnectionId: profileId,
        ),
      ],
    );

    final snapshot = await harness.awaitSnapshot();

    expect(snapshot.proxies.single.id, profileId.encode());
    expect(snapshot.awaitingProxyIds, isEmpty);
  });

  test('a bootstrapping Tor publishes no endpoint but is announced', () async {
    final harness = await _harness(
      containers: const [],
      autostartSettled: true,
      // Tor opens its SOCKS port long before the bootstrap that makes it
      // usable; publishing it here would tell the extension to route traffic
      // into a port that cannot carry it yet.
      torStatus: TorStatus(
        isRunning: true,
        bootstrapProgress: 40,
        socksPort: 9050,
      ),
      routingSettings: ProxyRoutingSettings.withDefaults(
        regularTabsMode: ProxyRegularTabRoutingMode.all,
        regularTabsProxyConnectionId: const TorProxyConnectionId(),
      ),
    );

    final snapshot = await harness.awaitSnapshot();

    expect(snapshot.proxies, isEmpty);
    expect(snapshot.awaitingProxyIds, [const TorProxyConnectionId().encode()]);
  });

  test('endpoints from a runtime that is not running are dropped', () async {
    const profileId = SingboxProxyConnectionId('profile-1');
    final runtime = _FakeSingboxRuntimeRepository(
      // The addresses of the last run, still attached to a runtime that has
      // fallen over. Nothing owns those loopback ports any more.
      SingboxProxyRuntimeState(
        status: SingboxProxyRuntimeStatus.error,
        endpoints: [
          SingboxProxyRuntimeEndpoint(
            profileId: profileId.encode(),
            host: '127.0.0.1',
            port: 12080,
            username: 'user',
            password: 'pass',
          ),
        ],
      ),
    );
    final harness = await _harness(
      autostartSettled: true,
      runtimeRepository: runtime,
      containers: [
        _container(
          id: 'container-1',
          contextId: 'context-a',
          proxyConnectionId: profileId,
        ),
      ],
    );

    final snapshot = await harness.awaitSnapshot();

    expect(snapshot.proxies, isEmpty);
    expect(snapshot.relations['context-a'], [profileId.encode()]);
    expect(snapshot.awaitingProxyIds, isEmpty);
  });

  test('a stopped sing-box endpoint drops out of the snapshot', () async {
    const profileId = SingboxProxyConnectionId('profile-1');
    final runtime = _FakeSingboxRuntimeRepository(
      SingboxProxyRuntimeState(
        status: SingboxProxyRuntimeStatus.running,
        endpoints: [
          SingboxProxyRuntimeEndpoint(
            profileId: profileId.encode(),
            host: '127.0.0.1',
            port: 12080,
            username: 'user',
            password: 'pass',
          ),
        ],
      ),
    );
    final harness = await _harness(
      containers: [
        _container(
          id: 'container-1',
          contextId: 'context-a',
          proxyConnectionId: profileId,
        ),
      ],
      runtimeRepository: runtime,
    );

    final running = await harness.awaitSnapshot();
    expect(running.proxies.map((proxy) => proxy.id), [profileId.encode()]);
    expect(running.proxies.single.port, 12080);

    runtime.emit(
      SingboxProxyRuntimeState(
        status: SingboxProxyRuntimeStatus.stopped,
        endpoints: const [],
      ),
    );
    await pumpEventQueue();

    final stopped = harness.readSnapshot();
    expect(stopped.proxies, isEmpty);
    expect(stopped.relations['context-a'], [profileId.encode()]);
  });

  test(
    'waitUntilProxyInstalled resolves once the extension holds the endpoint',
    () async {
      const profileId = SingboxProxyConnectionId('profile-1');
      final runtime = _FakeSingboxRuntimeRepository(null);
      final harness = await _harness(
        containers: [
          _container(
            id: 'container-1',
            contextId: 'context-a',
            proxyConnectionId: profileId,
          ),
        ],
        runtimeRepository: runtime,
      );
      await harness.awaitSnapshot();
      final replication = harness.container.read(
        proxySettingsReplicationProvider.notifier,
      );

      bool? installed;
      unawaited(
        replication
            .waitUntilProxyInstalled(
              profileId.encode(),
              timeout: const Duration(seconds: 5),
            )
            .then((value) => installed = value),
      );
      await pumpEventQueue();

      // The block that failed the page is what the extension still holds.
      expect(installed, isNull);

      runtime.emit(
        SingboxProxyRuntimeState(
          status: SingboxProxyRuntimeStatus.running,
          endpoints: [
            SingboxProxyRuntimeEndpoint(
              profileId: profileId.encode(),
              host: '127.0.0.1',
              port: 12080,
              username: 'user',
              password: 'pass',
            ),
          ],
        ),
      );
      await pumpEventQueue();

      expect(installed, isTrue);
      expect(
        await replication.waitUntilProxyInstalled(
          profileId.encode(),
          timeout: Duration.zero,
        ),
        isTrue,
        reason: 'an already installed snapshot answers without waiting',
      );
    },
  );

  test(
    'the installed snapshot carries the generation it was acknowledged under',
    () async {
      const profileId = SingboxProxyConnectionId('profile-1');
      final runtime = _FakeSingboxRuntimeRepository(null);
      final harness = await _harness(
        containers: [
          _container(
            id: 'container-1',
            contextId: 'context-a',
            proxyConnectionId: profileId,
          ),
        ],
        runtimeRepository: runtime,
      );
      await harness.awaitSnapshot();
      final replication = harness.container.read(
        proxySettingsReplicationProvider.notifier,
      );
      final first = replication.installedGenerationIf((_) => true);
      expect(first, harness.containerProxy.applied.length);
      expect(replication.installedGenerationIf((_) => false), isNull);

      runtime.emit(
        SingboxProxyRuntimeState(
          status: SingboxProxyRuntimeStatus.running,
          endpoints: [
            SingboxProxyRuntimeEndpoint(
              profileId: profileId.encode(),
              host: '127.0.0.1',
              port: 12080,
              username: 'user',
              password: 'pass',
            ),
          ],
        ),
      );
      await pumpEventQueue();

      // A push since: native holds another generation now.
      expect(
        replication.installedGenerationIf((_) => true),
        allOf(isNotNull, isNot(first)),
      );
    },
  );

  test(
    'waitUntilProxyInstalled is not satisfied by the endpoint a start replaced',
    () async {
      const profileId = SingboxProxyConnectionId('profile-1');
      final runtime = _FakeSingboxRuntimeRepository(null);
      final harness = await _harness(
        containers: [
          _container(
            id: 'container-1',
            contextId: 'context-a',
            proxyConnectionId: profileId,
          ),
        ],
        runtimeRepository: runtime,
      );
      await harness.awaitSnapshot();
      final replication = harness.container.read(
        proxySettingsReplicationProvider.notifier,
      );

      SingboxProxyRuntimeState running(int port, String password) =>
          SingboxProxyRuntimeState(
            status: SingboxProxyRuntimeStatus.running,
            endpoints: [
              SingboxProxyRuntimeEndpoint(
                profileId: profileId.encode(),
                host: '127.0.0.1',
                port: port,
                username: 'user',
                password: password,
              ),
            ],
          );

      runtime.emit(running(12080, 'old'));
      await pumpEventQueue();

      // The proxy came back with new credentials; the push carrying them has
      // not been acknowledged, so the extension still lists the old ones.
      final hold = harness.containerProxy.hold = Completer<void>();
      runtime.emit(running(12081, 'new'));
      await pumpEventQueue();

      bool? installed;
      unawaited(
        replication
            .waitUntilProxyInstalled(
              profileId.encode(),
              timeout: const Duration(seconds: 5),
            )
            .then((value) => installed = value),
      );
      await pumpEventQueue();
      expect(installed, isNull);

      hold.complete();
      await pumpEventQueue();
      expect(installed, isTrue);
    },
  );

  test(
    'waitUntilProxyInstalled gives up when the routing never arrives',
    () async {
      final harness = await _harness(
        containers: [
          _container(
            id: 'container-1',
            contextId: 'context-a',
            proxyConnectionId: const SingboxProxyConnectionId('profile-1'),
          ),
        ],
      );
      await harness.awaitSnapshot();

      final installed = await harness.container
          .read(proxySettingsReplicationProvider.notifier)
          .waitUntilProxyInstalled(
            const SingboxProxyConnectionId('profile-1').encode(),
            timeout: const Duration(milliseconds: 50),
          );

      expect(installed, isFalse);
    },
  );

  test(
    'proxied routing arms the fail-closed prefs before installing',
    () async {
      final harness = await _harness(
        containers: [
          _container(
            id: 'container-1',
            contextId: 'context-a',
            proxyConnectionId: const SingboxProxyConnectionId('profile-1'),
          ),
        ],
      );
      await harness.awaitSnapshot();
      await pumpEventQueue();

      // The prefs must be in place before routing that relies on them, and must
      // never be disarmed while a proxy is in use.
      expect(harness.baseline.events, ['baseline:on', 'snapshot']);
    },
  );

  test(
    'fully direct routing disarms the prefs without waiting for the install',
    () async {
      final harness = await _harness(
        containers: [_container(id: 'container-1', contextId: 'context-a')],
      );
      await harness.awaitSnapshot();
      await pumpEventQueue();

      // Routing that uses no proxy leaves the prefs protecting nothing, so
      // disarming them deliberately does not wait for the push to land. Gating
      // it on an install that may never happen — an extension that fails to
      // load never acknowledges one — would stand the browser up on a dead
      // proxy pref on every launch, with no in-app way back.
      expect(harness.baseline.events, ['baseline:off', 'snapshot']);
    },
  );

  test('an isolation route reaches the snapshot as its own relation', () async {
    final harness = await _harness(
      containers: const [],
      routingSettings: ProxyRoutingSettings.withDefaults(
        isolationContextRoutes: const {'iso1_a': TorProxyConnectionId()},
      ),
    );

    final snapshot = await harness.awaitSnapshot();

    expect(snapshot.relations['iso1_a'], [
      const TorProxyConnectionId().encode(),
    ]);
  });

  test('an isolation route overrides the route of its container', () async {
    const profileId = SingboxProxyConnectionId('profile-1');
    final harness = await _harness(
      containers: [
        _container(
          id: 'container-1',
          contextId: 'context-a',
          proxyConnectionId: profileId,
        ),
      ],
      isolationContexts: const {
        'iso1_a': {'container-1'},
      },
      seedIsolatedTabs: true,
      routingSettings: ProxyRoutingSettings.withDefaults(
        isolationContextRoutes: const {'iso1_a': TorProxyConnectionId()},
      ),
    );

    final snapshot = await harness.awaitSnapshot();

    // The container keeps its own route; only the isolation group departs from
    // it.
    expect(snapshot.relations['context-a'], [profileId.encode()]);
    expect(snapshot.relations['iso1_a'], [
      const TorProxyConnectionId().encode(),
    ]);
  });

  test('an explicitly direct isolation route beats its container', () async {
    final harness = await _harness(
      containers: [
        _container(
          id: 'container-1',
          contextId: 'context-a',
          proxyConnectionId: const TorProxyConnectionId(),
        ),
      ],
      isolationContexts: const {
        'iso1_a': {'container-1'},
      },
      seedIsolatedTabs: true,
      routingSettings: ProxyRoutingSettings.withDefaults(
        isolationContextRoutes: const {'iso1_a': null},
      ),
    );

    final snapshot = await harness.awaitSnapshot();

    // Empty, not absent: absent would inherit the general relation instead of
    // connecting directly.
    expect(snapshot.relations['iso1_a'], isEmpty);
    expect(snapshot.directScopes['iso1_a'], 'iso1_a');
  });

  test('a group without a route still follows its container', () async {
    const profileId = SingboxProxyConnectionId('profile-1');
    final harness = await _harness(
      containers: [
        _container(
          id: 'container-1',
          contextId: 'context-a',
          proxyConnectionId: profileId,
        ),
      ],
      isolationContexts: const {
        'iso1_a': {'container-1'},
      },
      seedIsolatedTabs: true,
    );

    final snapshot = await harness.awaitSnapshot();

    expect(snapshot.relations['iso1_a'], [profileId.encode()]);
  });

  // D11: in container mode the general route is direct, so a container that
  // inherits it is a direct one. Without a scope of its own its isolated tabs
  // (and a web app inheriting their storage) do not count as the same context
  // for its site assignments, and the extension cancels them.
  test(
    "an inheriting container's isolated tabs share its site assignments "
    'when the general route is direct, and no other container does',
    () async {
      final harness = await _harness(
        containers: [
          _container(id: 'container-1', contextId: 'context-a'),
          _container(id: 'container-2', contextId: 'context-b'),
        ],
        isolationContexts: const {
          'iso1_a': {'container-1'},
        },
        seedIsolatedTabs: true,
      );

      final snapshot = await harness.awaitSnapshot();

      // Still routed directly, as before.
      expect(effectiveRelationFor(snapshot, 'context-a'), isEmpty);
      expect(effectiveRelationFor(snapshot, 'iso1_a'), isEmpty);
      final scope = effectiveDirectScopeFor(snapshot, 'context-a');
      expect(scope, isNotNull);
      expect(effectiveDirectScopeFor(snapshot, 'iso1_a'), scope);
      expect(effectiveDirectScopeFor(snapshot, 'context-b'), isNot(scope));
    },
  );

  // Two tabs that share isolated storage, one of them moved to another
  // container: either scope would let a tab of the other container load the
  // first one's sites without being sent to it.
  test('an isolation group of two inheriting containers takes the scope of '
      'neither', () async {
    final harness = await _harness(
      containers: [
        _container(id: 'container-1', contextId: 'context-a'),
        _container(id: 'container-2', contextId: 'context-b'),
      ],
      isolationContexts: const {
        'iso1_g': {'container-1', 'container-2'},
      },
    );

    final snapshot = await harness.awaitSnapshot();

    expect(effectiveRelationFor(snapshot, 'iso1_g'), isEmpty);
    expect(effectiveDirectScopeFor(snapshot, 'iso1_g'), isNull);
    expect(effectiveDirectScopeFor(snapshot, 'context-a'), 'context-a');
    expect(effectiveDirectScopeFor(snapshot, 'context-b'), 'context-b');
  });

  group("an installed web app's group no tab carries", () {
    final plain = _container(id: 'container-1', contextId: 'context-a');

    /// The snapshot with web app [contextId] installed, recorded in
    /// [recorded] by an earlier run, and the isolated tabs [rows].
    Future<ContainerRoutingSnapshot> snapshotOf(
      String contextId, {
      required List<String?> recorded,
      List<ContainerDataWithCount>? containers,
      List<IsolatedTabMembership> rows = const [],
    }) async {
      final storage = Storage<String, String>.inMemory();
      await storage.write(
        'InstalledWebAppStorages',
        jsonEncode({contextId: recorded}),
        foreverStorageOptions,
      );
      final harness = await _harness(
        containers: containers ?? [plain],
        isolatedTabRows: Stream.value(rows),
        storage: storage,
      );
      harness.container
          .read(webAppIsolationContextsProvider.notifier)
          .add(contextId);
      await harness.awaitSnapshot();
      // The web app's context may land after the first snapshot.
      await pumpEventQueue();
      return harness.readSnapshot();
    }

    // Launched from the home screen after its tabs closed: the record of its
    // install is all that says which container it belongs to.
    test("takes its recorded container's direct scope when the general route "
        'is direct', () async {
      final snapshot = await snapshotOf('iso1_app', recorded: ['container-1']);

      expect(snapshot.knownIsolationContexts, contains('iso1_app'));
      expect(effectiveRelationFor(snapshot, 'iso1_app'), isEmpty);
      expect(effectiveDirectScopeFor(snapshot, 'iso1_app'), 'context-a');
    });

    // Its window falls back to the general route, not the container's proxy
    // (PWA plan §7.2, option B, the owner's to decide): the container's sites
    // stay refused rather than loading over the wrong route.
    test('takes nothing from a container with a proxy of its own', () async {
      final snapshot = await snapshotOf(
        'iso1_app',
        recorded: ['container-1'],
        containers: [
          _container(
            id: 'container-1',
            contextId: 'context-a',
            proxyConnectionId: const TorProxyConnectionId(),
          ),
        ],
      );

      expect(snapshot.relations['iso1_app'], isNull);
      expect(effectiveDirectScopeFor(snapshot, 'iso1_app'), isNull);
    });

    test('takes nothing when its record names a container and none', () async {
      final snapshot = await snapshotOf(
        'iso1_app',
        recorded: ['container-1', null],
      );

      expect(effectiveDirectScopeFor(snapshot, 'iso1_app'), isNull);
    });

    // A group with tabs goes by them alone: in no container now, whatever
    // its install was in.
    test('does not apply to a group whose tabs are in no container', () async {
      final snapshot = await snapshotOf(
        'iso1_app',
        recorded: ['container-1'],
        rows: [
          (
            tabId: 'tab-1',
            contextId: 'iso1_app',
            containerId: null,
            chosen: true,
            engineOpenerId: null,
            closed: false,
            closes: null,
            settled: true,
          ),
        ],
      );

      expect(effectiveDirectScopeFor(snapshot, 'iso1_app'), isNull);
    });
  });

  test(
    'no snapshot is produced while routing inputs are still loading',
    () async {
      final harness = await _harness(
        containers: [_container(id: 'container-1', contextId: 'context-a')],
        withholdSiteAssignments: true,
      );

      expect(harness.container.read(containerRoutingSnapshotProvider), isNull);
    },
  );

  /// The defect behind the cold-start PWA/Custom Tab hang.
  ///
  /// `main.dart` used to start this service with `ref.read(...)`, which builds
  /// the notifier and then leaves it with zero listeners. Riverpod only
  /// recomputes *active* elements — `ProviderScheduler._performRefresh` calls
  /// `flush()` only `if (element.isActive)` — and inactivity propagates
  /// upstream through the subscriptions the inactive element itself made. So
  /// the gate never recomputed when its inputs resolved: the snapshot stayed
  /// null, the extension kept failing closed, and nothing was logged because
  /// nothing had failed.
  ///
  /// Every other test here activates the service correctly, which is precisely
  /// why they all passed while a headless launch blocked forever. This one
  /// pins the activation itself.
  test('a service started with `read` alone never opens the gate', () async {
    final harness = await _harness(
      containers: [
        _container(
          id: 'container-1',
          contextId: 'context-a',
          proxyConnectionId: const SingboxProxyConnectionId('profile-1'),
        ),
      ],
      activateWithReadOnly: true,
    );

    await pumpEventQueue();

    // Not an aspiration — the observed behaviour, pinned. Every input above
    // is an already-resolved `Stream.value`, so there is nothing left to wait
    // for, and the gate still reports all five unresolved forever. That is
    // the whole defect, reproduced without a device.
    expect(
      harness.container.read(containerRoutingSnapshotProvider),
      isNull,
      reason:
          'read-only activation leaves the chain inactive; main.dart must '
          'activate services with listenManual instead',
    );
  });

  group('the isolated contexts routing decided', () {
    final plain = _container(id: 'container-1', contextId: 'context-a');

    test("a new isolated tab's context is decided from its reservation on, "
        'and held by this process; the wait for its route passes only once '
        'the extension took a snapshot naming it, though the general route '
        'it takes is the same in the one it holds', () async {
      final harness = await _harness(
        containers: [plain],
        isolationContextsFromRows: true,
      );
      final replication = harness.container.read(
        proxySettingsReplicationProvider.notifier,
      );
      expect(
        (await harness.awaitSnapshot()).knownIsolationContexts,
        isNot(contains('iso1_new')),
      );
      harness.containerProxy.hold = Completer<void>();

      await harness.container
          .read(pendingIsolationContextsProvider.notifier)
          .reserve(['iso1_new'], 'container-1');

      expect(harness.readSnapshot().knownIsolationContexts, ['iso1_new']);
      expect(harness.readSnapshot().heldIsolationContexts, ['iso1_new']);
      expect(
        await replication.waitUntilContextRouted(
          'iso1_new',
          container: plain,
          timeout: const Duration(milliseconds: 100),
        ),
        isFalse,
      );

      harness.containerProxy.hold!.complete();
      expect(
        await replication.waitUntilContextRouted(
          'iso1_new',
          container: plain,
          timeout: const Duration(seconds: 1),
        ),
        isTrue,
      );
      expect(harness.containerProxy.applied.last.knownIsolationContexts, [
        'iso1_new',
      ]);
    });

    test('a row decides its context, one in no container included, but a '
        'placeholder the tab list sync wrote does not until its container '
        'is resolved; rows are not held', () async {
      final harness = await _harness(
        containers: [plain],
        isolationContextsFromRows: true,
      );
      await harness.awaitSnapshot();

      await harness.db.tabDao.insertTab(
        'unassigned',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value(null),
        tabMode: Value(TabMode.isolated('iso1_none')),
      );
      await harness.db.tabDao.insertTab(
        'placeholder',
        source: TabSource.syncEvent,
        parentId: const Value(null),
        containerId: const Value(null),
        tabMode: Value(TabMode.isolated('iso1_sync')),
      );
      var snapshot = await harness.awaitSnapshot();
      expect(snapshot.knownIsolationContexts, ['iso1_none']);
      expect(snapshot.heldIsolationContexts, isEmpty);

      // The tab's event resolves its container: none.
      await harness.db.tabDao.insertTab(
        'placeholder',
        source: TabSource.addedEvent,
        parentId: const Value(null),
        containerId: const Value(null),
        tabMode: Value(TabMode.isolated('iso1_sync')),
      );
      snapshot = await harness.awaitSnapshot();
      expect(snapshot.knownIsolationContexts, ['iso1_none', 'iso1_sync']);
      expect(snapshot.heldIsolationContexts, isEmpty);
    });

    test("a context native holds in no container, an isolated Custom Tab's, "
        'is decided and held', () async {
      final holds = FakeIsolationHoldsService();
      holds.holds['custom'] = IsolationHold(
        holdId: 'custom',
        contextId: 'iso1_custom',
        containerId: null,
        lifetime: IsolationHoldLifetime.process,
      );
      final harness = await _harness(
        containers: [plain],
        isolationContextsFromRows: true,
        isolationHolds: holds,
      );

      final snapshot = await harness.awaitSnapshot();
      expect(snapshot.knownIsolationContexts, ['iso1_custom']);
      expect(snapshot.heldIsolationContexts, ['iso1_custom']);
      expect(snapshot.relations['iso1_custom'], isNull);
    });

    test("an interrupted open in no container, whose tab's row is a "
        'placeholder the tab list sync wrote, hands its hold over to that row '
        'once it records the decision, which settles the row: the context '
        'stays decided once the decision is forgotten', () async {
      final holds = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open',
            contextId: 'iso1_dup',
            containerId: null,
            lifetime: IsolationHoldLifetime.open,
            tabId: 'duplicate',
          ),
        );
      final harness = await _harness(
        containers: [plain],
        isolationContextsFromRows: true,
        isolationHolds: holds,
      );
      harness.engineRuns('duplicate', 'iso1_dup');
      await harness.db.tabDao.insertTab(
        'duplicate',
        source: TabSource.syncEvent,
        parentId: const Value(null),
        containerId: const Value(null),
        tabMode: Value(TabMode.isolated('iso1_dup')),
      );
      for (var i = 0; i < 20 && holds.holds.isNotEmpty; i++) {
        await pumpEventQueue();
      }

      expect(holds.holds, isEmpty);
      // Settled on the row: the decision went with the hold.
      expect(await harness.db.tabDao.isContainerChosen('duplicate'), isFalse);
      expect(
        await harness.db.tabDao.getTabSource('duplicate'),
        TabSource.addedEvent,
      );
      final snapshot = harness.readSnapshot();
      expect(snapshot.knownIsolationContexts, ['iso1_dup']);
      expect(snapshot.heldIsolationContexts, isEmpty);
    });

    test("an installed web app's context is in the first push, which waits "
        'for them to be read, and is not held', () async {
      final holds = FakeIsolationHoldsService()
        ..webApps.add('iso1_app')
        ..webAppsGate = Completer<void>();
      final harness = await _harness(
        containers: [plain],
        isolationContextsFromRows: true,
        isolationHolds: holds,
      );
      await pumpEventQueue();
      expect(harness.container.read(containerRoutingSnapshotProvider), isNull);
      expect(harness.containerProxy.applied, isEmpty);

      holds.webAppsGate!.complete();
      final snapshot = await harness.awaitSnapshot();
      expect(snapshot.knownIsolationContexts, ['iso1_app']);
      expect(snapshot.heldIsolationContexts, isEmpty);
      expect(harness.containerProxy.applied.first.knownIsolationContexts, [
        'iso1_app',
      ]);
    });

    test('an install adds its context before native answers, and it stays '
        'once the read that missed it lands', () async {
      final holds = FakeIsolationHoldsService()
        ..webAppsGate = Completer<void>();
      final harness = await _harness(
        containers: [plain],
        isolationContextsFromRows: true,
        isolationHolds: holds,
      );
      harness.container
          .read(webAppIsolationContextsProvider.notifier)
          .add('iso1_installed');

      holds.webAppsGate!.complete();
      expect((await harness.awaitSnapshot()).knownIsolationContexts, [
        'iso1_installed',
      ]);
    });
  });

  group('a new isolated tab', () {
    const profileId = SingboxProxyConnectionId('profile-1');
    final proxied = _container(
      id: 'container-1',
      contextId: 'context-a',
      proxyConnectionId: profileId,
    );
    final plain = _container(id: 'container-1', contextId: 'context-a');
    final strict = _container(
      id: 'container-1',
      contextId: 'context-a',
      strictMode: true,
    );

    test("takes its container's route before it has a row", () async {
      final harness = await _harness(containers: [proxied]);
      final replication = harness.container.read(
        proxySettingsReplicationProvider.notifier,
      );
      expect((await harness.awaitSnapshot()).relations['iso-new'], isNull);

      await harness.container
          .read(pendingIsolationContextsProvider.notifier)
          .reserve(['iso-new'], 'container-1');

      expect(harness.readSnapshot().relations['iso-new'], [profileId.encode()]);
      expect(
        await replication.waitUntilContextRouted(
          'iso-new',
          container: proxied,
          timeout: const Duration(seconds: 1),
        ),
        isTrue,
      );
      expect(harness.containerProxy.applied.last.relations['iso-new'], [
        profileId.encode(),
      ]);
    });

    test('is not routed while the extension has not taken that up', () async {
      final harness = await _harness(containers: [proxied]);
      final replication = harness.container.read(
        proxySettingsReplicationProvider.notifier,
      );
      await harness.awaitSnapshot();
      harness.containerProxy.hold = Completer<void>();

      await harness.container
          .read(pendingIsolationContextsProvider.notifier)
          .reserve(['iso-new'], 'container-1');

      expect(
        await replication.waitUntilContextRouted(
          'iso-new',
          container: proxied,
          timeout: const Duration(milliseconds: 100),
        ),
        isFalse,
      );
      harness.containerProxy.hold!.complete();
    });

    // Routed directly either way, but its site assignments are its
    // container's only once the extension has the scope they share (D11).
    test('in a container without a route of its own waits for the direct '
        'scope it shares with its container', () async {
      final harness = await _harness(containers: [plain]);
      final replication = harness.container.read(
        proxySettingsReplicationProvider.notifier,
      );
      await harness.awaitSnapshot();
      harness.containerProxy.hold = Completer<void>();

      await harness.container
          .read(pendingIsolationContextsProvider.notifier)
          .reserve(['iso-new'], 'container-1');

      expect(
        await replication.waitUntilContextRouted(
          'iso-new',
          container: plain,
          timeout: const Duration(milliseconds: 100),
        ),
        isFalse,
      );

      harness.containerProxy.hold!.complete();
      expect(
        await replication.waitUntilContextRouted(
          'iso-new',
          container: plain,
          timeout: const Duration(seconds: 1),
        ),
        isTrue,
      );
      expect(
        effectiveDirectScopeFor(harness.containerProxy.applied.last, 'iso-new'),
        'context-a',
      );
    });

    test("takes its strict container's rule before it has a row", () async {
      final harness = await _harness(
        containers: [strict],
        seedContainers: true,
      );
      final replication = harness.container.read(
        proxySettingsReplicationProvider.notifier,
      );
      final before = await harness.awaitSnapshot();
      expect(before.strictContexts['context-a'], ['context-a']);
      expect(before.strictContexts['iso-new'], isNull);
      // No route of its own: only the rule makes this one wait.
      harness.containerProxy.hold = Completer<void>();

      await harness.container
          .read(pendingIsolationContextsProvider.notifier)
          .reserve(['iso-new'], 'container-1');

      expect(harness.readSnapshot().strictContexts['iso-new'], ['context-a']);
      expect(
        await replication.waitUntilContextRouted(
          'iso-new',
          container: strict,
          timeout: const Duration(milliseconds: 100),
        ),
        isFalse,
      );

      harness.containerProxy.hold!.complete();
      expect(
        await replication.waitUntilContextRouted(
          'iso-new',
          container: strict,
          timeout: const Duration(seconds: 1),
        ),
        isTrue,
      );
      expect(harness.containerProxy.applied.last.strictContexts['iso-new'], [
        'context-a',
      ]);
    });

    test('in a container that is not strict takes no rule', () async {
      final harness = await _harness(
        containers: [_container(id: 'container-1', contextId: 'context-a')],
        seedContainers: true,
      );
      await harness.awaitSnapshot();

      await harness.container
          .read(pendingIsolationContextsProvider.notifier)
          .reserve(['iso-new'], 'container-1');

      expect(harness.readSnapshot().strictContexts['iso-new'], isNull);
    });

    test(
      'is listed until its row carries the context, and keeps its route',
      () async {
        final tabs = StreamController<List<IsolatedTabMembership>>();
        addTearDown(tabs.close);
        final harness = await _harness(
          containers: [proxied],
          isolatedTabRows: tabs.stream,
        );
        tabs.add(const []);
        await harness.awaitSnapshot();
        final pending = harness.container.read(
          pendingIsolationContextsProvider.notifier,
        );
        final reservation = (await pending.reserve([
          'iso-new',
        ], 'container-1')).single;
        // Its tab's row is written; the rows have not been read since.
        await harness.writeTabRow('tab-new');
        pending.written(reservation, tabId: 'tab-new');
        await pumpEventQueue();
        expect(harness.container.read(pendingIsolationContextsProvider), {
          'iso-new': {'container-1'},
        });

        tabs.add(const [
          (
            tabId: 'tab-new',
            contextId: 'iso-new',
            containerId: 'container-1',
            chosen: false,
            engineOpenerId: null,
            closed: false,
            closes: null,
            settled: true,
          ),
        ]);
        await pumpEventQueue();

        expect(
          harness.container.read(pendingIsolationContextsProvider),
          isEmpty,
        );
        expect(harness.readSnapshot().relations['iso-new'], [
          profileId.encode(),
        ]);
        // Released once is released.
        pending.release(reservation);
        expect(
          harness.container.read(pendingIsolationContextsProvider),
          isEmpty,
        );
      },
    );

    test('is held for each tab opened into the same pair on its own', () async {
      final rows = StreamController<Map<String, Set<String>>>();
      addTearDown(rows.close);
      final harness = await _harness(
        containers: [proxied],
        isolationContextRows: rows.stream,
      );
      rows.add(const {});
      await harness.awaitSnapshot();
      final pending = harness.container.read(
        pendingIsolationContextsProvider.notifier,
      );

      // Two children of one isolated tab, opened into the same container.
      final first = (await pending.reserve(['iso-new'], 'container-1')).single;
      final second = (await pending.reserve(['iso-new'], 'container-1')).single;

      // The first one's wait times out.
      pending.release(first);
      expect(harness.readSnapshot().relations['iso-new'], [profileId.encode()]);

      // Another tab's row carries the pair, and that tab closes again,
      // all before the second one's row is written.
      rows.add(const {
        'iso-new': {'container-1'},
      });
      await pumpEventQueue();
      rows.add(const {});
      await pumpEventQueue();
      expect(harness.readSnapshot().relations['iso-new'], [profileId.encode()]);

      pending.release(second);
      // Once native has let its hold go.
      await pumpEventQueue();
      expect(harness.readSnapshot().relations['iso-new'], isNull);
    });

    test(
      'ends when its tab closes before a read of the rows sees it',
      () async {
        final rows = StreamController<Map<String, Set<String>>>();
        addTearDown(rows.close);
        final harness = await _harness(
          containers: [proxied],
          isolationContextRows: rows.stream,
        );
        rows.add(const {});
        await harness.awaitSnapshot();
        final pending = harness.container.read(
          pendingIsolationContextsProvider.notifier,
        );
        final reservation = (await pending.reserve([
          'iso-new',
        ], 'container-1')).single;
        await harness.writeTabRow('tab-new');
        pending.written(reservation, tabId: 'tab-new');
        await pumpEventQueue();
        expect(harness.readSnapshot().relations['iso-new'], [
          profileId.encode(),
        ]);

        // Closed: its row goes, and no read of the rows ever had it.
        await (harness.db.delete(
          harness.db.tab,
        )..where((tab) => tab.id.equals('tab-new'))).go();
        await pumpEventQueue();

        expect(
          harness.container.read(pendingIsolationContextsProvider),
          isEmpty,
        );
        expect(harness.readSnapshot().relations['iso-new'], isNull);
      },
    );

    test('keeps its route when a stale tab list deletes the row of a tab still '
        'open', () async {
      final rows = StreamController<Map<String, Set<String>>>();
      addTearDown(rows.close);
      final harness = await _harness(
        containers: [proxied],
        isolationContextRows: rows.stream,
      );
      rows.add(const {});
      await harness.awaitSnapshot();
      final pending = harness.container.read(
        pendingIsolationContextsProvider.notifier,
      );
      final reservation = (await pending.reserve([
        'iso-new',
      ], 'container-1')).single;
      harness.engineTabIds.add('tab-new');
      harness.reportTabList();
      await harness.writeTabRow('tab-new');
      pending.written(reservation, tabId: 'tab-new');
      await pumpEventQueue();

      // A tab list from before the tab, applied after its insert, deletes
      // the row of a tab the engine still has.
      await (harness.db.delete(
        harness.db.tab,
      )..where((tab) => tab.id.equals('tab-new'))).go();
      await pumpEventQueue();

      expect(harness.readSnapshot().relations['iso-new'], [profileId.encode()]);

      // Then it really closes: no row changes, the engine's list does.
      harness.engineTabIds.remove('tab-new');
      harness.reportTabList();
      await pumpEventQueue();

      expect(harness.container.read(pendingIsolationContextsProvider), isEmpty);
      expect(harness.readSnapshot().relations['iso-new'], isNull);
    });

    test(
      'keeps its strict rule when its row arrives before the rule does',
      () async {
        final tabs = StreamController<List<IsolatedTabMembership>>();
        final strictRows = StreamController<Map<String, List<String>>>();
        addTearDown(tabs.close);
        addTearDown(strictRows.close);
        final harness = await _harness(
          containers: [
            _container(
              id: 'container-1',
              contextId: 'context-a',
              strictMode: true,
            ),
          ],
          isolatedTabRows: tabs.stream,
          strictContextRows: strictRows.stream,
        );
        tabs.add(const []);
        strictRows.add(const {
          'context-a': ['context-a'],
        });
        await harness.awaitSnapshot();
        final pending = harness.container.read(
          pendingIsolationContextsProvider.notifier,
        );
        await harness.writeTabRow('tab-new');
        pending.written(
          (await pending.reserve(['iso-new'], 'container-1')).single,
          tabId: 'tab-new',
        );
        await pumpEventQueue();
        expect(harness.readSnapshot().strictContexts['iso-new'], ['context-a']);

        // The row reaches the isolation map, which ends the reservation; the
        // strict-mode stream has not caught up and still lacks the context.
        tabs.add(const [
          (
            tabId: 'tab-new',
            contextId: 'iso-new',
            containerId: 'container-1',
            chosen: false,
            engineOpenerId: null,
            closed: false,
            closes: null,
            settled: true,
          ),
        ]);
        await pumpEventQueue();

        expect(
          harness.container.read(pendingIsolationContextsProvider),
          isEmpty,
        );
        expect(harness.readSnapshot().strictContexts['iso-new'], ['context-a']);
        // Once installed, the rule never left the extension.
        final installed = harness.containerProxy.applied;
        final first = installed.indexWhere(
          (snapshot) => snapshot.strictContexts['iso-new'] != null,
        );
        expect(first, isNot(-1));
        expect(
          installed
              .skip(first)
              .map((snapshot) => snapshot.strictContexts['iso-new']),
          everyElement(['context-a']),
        );
      },
    );

    test('an isolated Custom Tab opens on its route, which stays once its '
        'window is open', () async {
      final harness = await _harness(
        containers: [proxied],
        seedContainers: true,
      );
      await harness.awaitSnapshot();

      final opened = await harness.container
          .read(tabRepositoryProvider.notifier)
          .openIsolatedCustomTab(
            'iso-custom',
            proxied,
            launch: () async {
              // The route is in force before the window loads anything.
              expect(
                harness.containerProxy.applied.last.relations['iso-custom'],
                [profileId.encode()],
              );
              return 'ct';
            },
          );
      expect(opened, 'ct');

      // Nothing says when the context stops making requests: its windows
      // closing does not, as Gecko tears their sessions down later and a
      // service worker can outlive them.
      await pumpEventQueue();
      expect(harness.container.read(pendingIsolationContextsProvider), {
        'iso-custom': {'container-1'},
      });
      expect(harness.readSnapshot().relations['iso-custom'], [
        profileId.encode(),
      ]);
    });

    test("an isolated Custom Tab's route outlives the Dart run for as long as "
        "Gecko's process runs", () async {
      final native = FakeIsolationHoldsService();
      final first = await _harness(
        containers: [proxied],
        seedContainers: true,
        isolationHolds: native,
      );
      await first.awaitSnapshot();
      await first.container
          .read(tabRepositoryProvider.notifier)
          .openIsolatedCustomTab(
            'iso-custom',
            proxied,
            launch: () async => 'ct',
          );
      await pumpEventQueue();

      // Android recreates Flutter, and Gecko lives on with the window's
      // service worker: the new run's first snapshot routes the context.
      final second = await _harness(
        containers: [proxied],
        isolationHolds: native,
      );
      await second.awaitSnapshot();
      expect(second.containerProxy.applied.first.relations['iso-custom'], [
        profileId.encode(),
      ]);
      expect(second.container.read(pendingIsolationContextsProvider), {
        'iso-custom': {'container-1'},
      });
      // A Resume holding the pair, twice, adds one hold of its own and
      // changes no pair.
      final pending = second.container.read(
        pendingIsolationContextsProvider.notifier,
      );
      await pending.holdPairs(['iso-custom'], 'container-1');
      await pending.holdPairs(['iso-custom'], 'container-1');
      expect(native.holds, hasLength(2));
      expect(native.containersOf('iso-custom'), {'container-1'});

      // Gecko's process started again: the context went with the old one.
      final third = await _harness(containers: [proxied]);
      await third.awaitSnapshot();
      expect(third.readSnapshot().relations['iso-custom'], isNull);
      expect(third.container.read(pendingIsolationContextsProvider), isEmpty);
    });

    test('a hold an earlier version saved for this process is adopted by '
        'native, once; one of another process is dropped', () async {
      final storage = Storage<String, String>.inMemory();
      await storage.write(
        'HeldIsolationRoutes',
        jsonEncode({
          'iso-live': {'container-1': 'process-1'},
          'iso-unknown': {'container-1': null},
          'iso-gone': {'container-1': 'process-0'},
        }),
        foreverStorageOptions,
      );
      final native = FakeIsolationHoldsService();

      final harness = await _harness(
        containers: [proxied],
        storage: storage,
        isolationHolds: native,
      );
      await harness.awaitSnapshot();

      final first = harness.containerProxy.applied.first;
      expect(first.relations['iso-live'], [profileId.encode()]);
      expect(first.relations['iso-unknown'], [profileId.encode()]);
      expect(first.relations['iso-gone'], isNull);
      expect(native.holds.keys, {
        'rowless:container-1:iso-live',
        'rowless:container-1:iso-unknown',
      });
      expect(
        harness.container.read(heldIsolationRoutesProvider).value,
        isEmpty,
      );

      // The next Dart run finds nothing left to adopt.
      final next = await _harness(
        containers: [proxied],
        storage: storage,
        isolationHolds: native,
      );
      await next.awaitSnapshot();
      expect(
        native.calls.where((call) => call.startsWith('hold')),
        hasLength(1),
      );
      expect(next.readSnapshot().relations['iso-live'], [profileId.encode()]);
    });

    test('a launch native holds survives the Dart run being recreated before '
        'it completes', () async {
      final native = FakeIsolationHoldsService();
      final first = await _harness(
        containers: [proxied],
        seedContainers: true,
        isolationHolds: native,
      );
      await first.awaitSnapshot();
      final launched = Completer<String?>();
      unawaited(
        first.container
            .read(tabRepositoryProvider.notifier)
            .openIsolatedCustomTab(
              'iso-custom',
              proxied,
              launch: () => launched.future,
            ),
      );
      await pumpEventQueue();
      // Native has created the window; the Dart run goes before it hears.
      expect(native.containersOf('iso-custom'), {'container-1'});

      final second = await _harness(
        containers: [proxied],
        isolationHolds: native,
      );
      await second.awaitSnapshot();
      expect(second.containerProxy.applied.first.relations['iso-custom'], [
        profileId.encode(),
      ]);
    });

    test('a hold whose reply was lost is not asked for twice, and one that '
        'never landed is asked for again', () async {
      final native = FakeIsolationHoldsService();
      final harness = await _harness(
        containers: [proxied],
        seedContainers: true,
        isolationHolds: native,
      );
      await harness.awaitSnapshot();
      final tabs = harness.container.read(tabRepositoryProvider.notifier);

      native.loseNextHoldReply = true;
      expect(
        await tabs.openIsolatedCustomTab(
          'iso-a',
          proxied,
          launch: () async => 'ct-a',
        ),
        'ct-a',
      );
      expect(
        native.calls.where((call) => call.startsWith('hold')),
        hasLength(1),
      );

      native.dropNextHold = true;
      expect(
        await tabs.openIsolatedCustomTab(
          'iso-b',
          proxied,
          launch: () async => 'ct-b',
        ),
        'ct-b',
      );
      expect(native.containersOf('iso-b'), {'container-1'});
      expect(native.holds, hasLength(2));
    });

    test('a launch native cannot hold for does not open', () async {
      final native = FakeIsolationHoldsService();
      final harness = await _harness(
        containers: [proxied],
        seedContainers: true,
        isolationHolds: native,
      );
      await harness.awaitSnapshot();

      native.unreachable = true;
      var launched = false;
      await expectLater(
        harness.container
            .read(tabRepositoryProvider.notifier)
            .openIsolatedCustomTab(
              'iso-custom',
              proxied,
              launch: () async {
                launched = true;
                return 'ct';
              },
            ),
        throwsA(isA<ContainerRoutingNotReadyException>()),
      );
      expect(launched, isFalse);
      expect(harness.container.read(pendingIsolationContextsProvider), isEmpty);
    });

    test('a replaced app half can no longer hold anything', () async {
      final native = FakeIsolationHoldsService();
      final old = await _harness(
        containers: [proxied],
        seedContainers: true,
        isolationHolds: native,
      );
      await old.awaitSnapshot();

      // A hot restart: the new half binds native's holds.
      final replacement = await _harness(
        containers: [proxied],
        isolationHolds: native,
      );
      await replacement.awaitSnapshot();

      var launched = false;
      await expectLater(
        old.container
            .read(tabRepositoryProvider.notifier)
            .openIsolatedCustomTab(
              'iso-custom',
              proxied,
              launch: () async {
                launched = true;
                return 'ct';
              },
            ),
        throwsA(isA<ContainerRoutingNotReadyException>()),
      );
      expect(launched, isFalse);
      expect(native.holds, isEmpty);
    });

    test('an open an earlier Dart run did not see through ends once its own '
        "tab's row has settled; a placeholder or a sibling's row does not end "
        'it', () async {
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:earlier',
            contextId: 'iso-new',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-new',
          ),
        )
        ..seed(
          IsolationHold(
            holdId: 'rowless:container-1:iso-window',
            contextId: 'iso-window',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.process,
          ),
        );

      // Flutter was recreated after the engine created the tab, before its
      // row was written. A sibling of the context has a row in the pair.
      final harness = await _harness(
        containers: [proxied],
        seedContainers: true,
        isolationContextsFromRows: true,
        isolationHolds: native,
      );
      await harness.db.tabDao.insertTab(
        'sibling',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-1'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      await harness.awaitSnapshot();
      await pumpEventQueue();
      expect(native.holds.keys, {
        'open:earlier',
        'rowless:container-1:iso-window',
      });

      // The tab list sync writes a placeholder for it, which says nothing of
      // its context or container yet.
      await harness.db.tabDao.insertTab(
        'tab-new',
        source: TabSource.syncEvent,
        parentId: const Value(null),
      );
      await pumpEventQueue();
      expect(native.holds.keys, {
        'open:earlier',
        'rowless:container-1:iso-window',
      });

      // Its row settles in the context: the row routes it from now on.
      await harness.db.tabDao.insertTab(
        'tab-new',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-1'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      await pumpEventQueue();
      expect(native.holds.keys, ['rowless:container-1:iso-window']);
    });

    test("a restarted open's tab, recovered under an opener in no container, "
        'is filed in the container its open named, and keeps its hold until '
        'the row the snapshots read is', () async {
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:earlier',
            contextId: 'iso-new',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-new',
          ),
        );
      // The rows the snapshots read, which follow the database later.
      final tabs = StreamController<List<IsolatedTabMembership>>();
      addTearDown(tabs.close);
      final harness = await _harness(
        containers: [proxied],
        seedContainers: true,
        isolatedTabRows: tabs.stream,
        isolationHolds: native,
      );
      tabs.add(const []);
      await harness.awaitSnapshot();
      await pumpEventQueue();

      // Reconciliation links the recovered row to its opener, which is in no
      // container, and fills in the context: written as the app's own.
      await harness.db.tabDao.insertTab(
        'tab-new',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value(null),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      tabs.add(const [
        (
          tabId: 'tab-new',
          contextId: 'iso-new',
          containerId: null,
          chosen: false,
          engineOpenerId: null,
          closed: false,
          closes: null,
          settled: true,
        ),
      ]);
      await pumpEventQueue();
      expect(
        await harness.db.tabDao.getTabContainerId('tab-new').getSingleOrNull(),
        'container-1',
      );
      // Filed, but the row the snapshots read is not yet: the hold stays,
      // and the tab counts in its open's container meanwhile.
      expect(native.holds.keys, ['open:earlier']);
      expect(harness.readSnapshot().relations['iso-new'], [profileId.encode()]);

      // Handed over: the snapshots route it from its row, which the filing
      // recorded its open decided.
      tabs.add(const [
        (
          tabId: 'tab-new',
          contextId: 'iso-new',
          containerId: 'container-1',
          chosen: true,
          engineOpenerId: null,
          closed: false,
          closes: null,
          settled: true,
        ),
      ]);
      await pumpEventQueue();
      expect(native.holds, isEmpty);
      expect(harness.readSnapshot().relations['iso-new'], [profileId.encode()]);
    });

    test("a restarted open's lone tab, filed in its open's container before "
        "its tab mode arrives, keeps that container's proxy on every push, "
        'and its hold lasts until the mode arrives', () async {
      final opener = _container(
        id: 'container-2',
        contextId: 'context-b',
        proxyConnectionId: const SingboxProxyConnectionId('profile-2'),
      );
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:earlier',
            contextId: 'iso-new',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-new',
          ),
        );
      final harness = await _harness(
        containers: [proxied, opener],
        seedContainers: true,
        isolationContextsFromRows: true,
        isolationHolds: native,
      );
      await harness.db.tabDao.insertTab(
        'opener',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-2'),
      );
      await harness.awaitSnapshot();
      await pumpEventQueue();
      final before = harness.containerProxy.applied.length;

      // Its event, after Flutter was recreated: filed with its opener, its
      // tab mode on its way, and nothing else of its context there.
      await harness.db.tabDao.insertTab(
        'tab-new',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('opener'),
      );
      await pumpEventQueue();
      expect(
        await harness.db.tabDao.getTabContainerId('tab-new').getSingleOrNull(),
        'container-1',
      );
      expect(await harness.db.tabDao.isContainerChosen('tab-new'), isTrue);
      // Its row routes nothing yet: the hold does.
      expect(native.holds.keys, ['open:earlier']);
      expect(harness.readSnapshot().relations['iso-new'], [profileId.encode()]);

      // Its tab mode arrives: its row routes it from now on.
      await _tabModeArrives(harness.db, 'tab-new', 'iso-new');
      await pumpEventQueue();
      expect(native.holds, isEmpty);
      for (final snapshot in harness.containerProxy.applied.skip(before)) {
        expect(snapshot.relations['iso-new'], [profileId.encode()]);
      }
      expect(harness.readSnapshot().relations['iso-new'], [profileId.encode()]);
    });

    for (final (opened, openerId) in [
      ('filed with its opener', 'opener'),
      ('opened from no tab', null),
    ]) {
      test("a restarted open's tab $opened, which the user moves before its "
          'tab mode arrives, is routed by the container the user chose, and '
          'its hold lasts until the mode arrives', () async {
        final opener = _container(
          id: 'container-2',
          contextId: 'context-b',
          proxyConnectionId: const SingboxProxyConnectionId('profile-2'),
        );
        const thirdProfileId = SingboxProxyConnectionId('profile-3');
        final third = _container(
          id: 'container-3',
          contextId: 'context-c',
          proxyConnectionId: thirdProfileId,
        );
        final native = FakeIsolationHoldsService()
          ..seed(
            IsolationHold(
              holdId: 'open:earlier',
              contextId: 'iso-new',
              containerId: 'container-1',
              lifetime: IsolationHoldLifetime.open,
              tabId: 'tab-new',
            ),
          );
        final harness = await _harness(
          containers: [proxied, opener, third],
          seedContainers: true,
          isolationContextsFromRows: true,
          isolationHolds: native,
        );
        for (final (id, containerId) in [
          ('opener', 'container-2'),
          ('parent-3', 'container-3'),
        ]) {
          await harness.db.tabDao.insertTab(
            id,
            source: TabSource.manual,
            parentId: const Value(null),
            containerId: Value(containerId),
          );
        }
        await harness.awaitSnapshot();
        await pumpEventQueue();

        final tabData = harness.container.read(
          tabDataRepositoryProvider.notifier,
        );
        await tabData.whileNoTabMoves(() async {
          // Its event, its tab mode on its way; the user moves it before it
          // is filed.
          await harness.db.tabDao.insertTab(
            'tab-new',
            source: TabSource.addedEvent,
            parentId: const Value.absent(),
            openerId: Value(openerId),
          );
          await pumpEventQueue();
          await tabData.setTabParent(tabId: 'tab-new', newParentId: 'parent-3');
        });
        await pumpEventQueue();
        expect(
          await harness.db.tabDao
              .getTabContainerId('tab-new')
              .getSingleOrNull(),
          'container-3',
        );
        // Its row routes nothing yet, but says where the user put it: the
        // hold routes it there.
        expect(
          harness.container
              .read(watchIsolatedTabMembershipsProvider)
              .value
              ?.firstWhereOrNull((row) => row.tabId == 'tab-new'),
          (
            tabId: 'tab-new',
            contextId: null,
            containerId: 'container-3',
            chosen: true,
            engineOpenerId: openerId,
            closed: false,
            closes: 0,
            settled: true,
          ),
        );
        expect(native.holds.keys, ['open:earlier']);
        expect(harness.readSnapshot().relations['iso-new'], [
          thirdProfileId.encode(),
        ]);

        // Its tab mode arrives: its row routes it from now on.
        await _tabModeArrives(harness.db, 'tab-new', 'iso-new');
        await pumpEventQueue();
        expect(native.holds, isEmpty);
        expect(harness.readSnapshot().relations['iso-new'], [
          thirdProfileId.encode(),
        ]);
      });
    }

    test("a restarted open's tab, filed with its opener in a container with "
        'another proxy, and a window it opened there, are routed by its '
        "open's container's proxy on every push until they are filed "
        'there', () async {
      // Sorted first: of two proxies a context's containers have, the
      // routing takes this one.
      const otherProfileId = SingboxProxyConnectionId('profile-0');
      final opener = _container(
        id: 'container-2',
        contextId: 'context-b',
        proxyConnectionId: otherProfileId,
      );
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:earlier',
            contextId: 'iso-new',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-new',
          ),
        );
      final harness = await _harness(
        containers: [proxied, opener],
        seedContainers: true,
        isolationContextsFromRows: true,
        isolationHolds: native,
      );
      await harness.db.tabDao.insertTab(
        'opener',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-2'),
      );
      await harness.awaitSnapshot();
      await pumpEventQueue();
      expect(harness.readSnapshot().relations['iso-new'], [profileId.encode()]);
      final before = harness.containerProxy.applied.length;

      // A move the user asked for runs, which its filing waits for.
      final moving = Completer<void>();
      final move = harness.container
          .read(tabDataRepositoryProvider.notifier)
          .whileNoTabMoves(() => moving.future);

      // Its event, after Flutter was recreated: the tab is filed with its
      // opener, the open's container being nowhere in the rows.
      await harness.db.tabDao.insertTab(
        'tab-new',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('opener'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      // A window it opens is filed with it, and runs in its context.
      await harness.db.tabDao.insertTab(
        'child',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('tab-new'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      await pumpEventQueue();
      expect(
        await harness.db.tabDao.getTabContainerId('tab-new').getSingleOrNull(),
        'container-2',
      );
      expect(
        await harness.db.tabDao.getTabContainerId('child').getSingleOrNull(),
        'container-2',
      );
      expect(native.holds.keys, ['open:earlier']);
      expect(harness.readSnapshot().relations['iso-new'], [profileId.encode()]);

      moving.complete();
      await move;
      await pumpEventQueue();

      expect(
        await harness.db.tabDao.getTabContainerId('tab-new').getSingleOrNull(),
        'container-1',
      );
      expect(
        await harness.db.tabDao.getTabContainerId('child').getSingleOrNull(),
        'container-1',
      );
      expect(native.holds, isEmpty);
      // No push routed it otherwise: by the opener's proxy, or by both.
      for (final snapshot in harness.containerProxy.applied.skip(before)) {
        expect(snapshot.relations['iso-new'], [profileId.encode()]);
      }
      expect(harness.readSnapshot().relations['iso-new'], [profileId.encode()]);
    });

    test("a restarted open's tab, filed with its opener in a strict "
        "container, is held to no strict rule of the opener's while its open "
        'named a container without one', () async {
      final strictOpener = _container(
        id: 'container-2',
        contextId: 'context-b',
        strictMode: true,
      );
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:earlier',
            contextId: 'iso-new',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-new',
          ),
        );
      final harness = await _harness(
        containers: [proxied, strictOpener],
        seedContainers: true,
        isolationContextsFromRows: true,
        isolationHolds: native,
      );
      await harness.db.tabDao.insertTab(
        'opener',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-2'),
      );
      await harness.awaitSnapshot();
      await pumpEventQueue();
      final before = harness.containerProxy.applied.length;

      // A move the user asked for runs, which its filing waits for.
      final moving = Completer<void>();
      final move = harness.container
          .read(tabDataRepositoryProvider.notifier)
          .whileNoTabMoves(() => moving.future);
      await harness.db.tabDao.insertTab(
        'tab-new',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('opener'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      await pumpEventQueue();
      expect(
        await harness.db.tabDao.getTabContainerId('tab-new').getSingleOrNull(),
        'container-2',
      );
      expect(harness.readSnapshot().strictContexts['context-b'], ['context-b']);
      expect(harness.readSnapshot().strictContexts['iso-new'], isNull);
      expect(harness.readSnapshot().relations['iso-new'], [profileId.encode()]);

      moving.complete();
      await move;
      await pumpEventQueue();
      expect(native.holds, isEmpty);
      for (final snapshot in harness.containerProxy.applied.skip(before)) {
        expect(snapshot.strictContexts['iso-new'], isNull);
      }
    });

    test('a move of a tab this Dart run opened, before the rows the '
        'snapshots read first show it, ends its open: its context is routed '
        'by the container it was moved to alone', () async {
      const otherProfileId = SingboxProxyConnectionId('profile-2');
      final other = _container(
        id: 'container-2',
        contextId: 'context-b',
        proxyConnectionId: otherProfileId,
      );
      final native = FakeIsolationHoldsService();
      final tabs = StreamController<List<IsolatedTabMembership>>();
      addTearDown(tabs.close);
      final harness = await _harness(
        containers: [proxied, other],
        seedContainers: true,
        isolatedTabRows: tabs.stream,
        isolationHolds: native,
      );
      tabs.add(const []);
      await harness.db.tabDao.insertTab(
        'parent-2',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-2'),
      );
      await harness.awaitSnapshot();

      final pending = harness.container.read(
        pendingIsolationContextsProvider.notifier,
      );
      final [reservation] = await pending.reserve(['iso-new'], 'container-1');
      native.recordTab(reservation.holdId, 'tab-new');
      await harness.db.tabDao.insertTab(
        'tab-new',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-1'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      pending.written(reservation, tabId: 'tab-new');
      await pumpEventQueue();
      expect(harness.readSnapshot().relations['iso-new'], [profileId.encode()]);

      // Moved before the rows the snapshots read first show the tab: the pair
      // it was opened in never reaches them.
      await harness.container
          .read(tabDataRepositoryProvider.notifier)
          .setTabParent(tabId: 'tab-new', newParentId: 'parent-2');
      tabs.add(const [
        (
          tabId: 'tab-new',
          contextId: 'iso-new',
          containerId: 'container-2',
          chosen: true,
          engineOpenerId: null,
          closed: false,
          closes: null,
          settled: true,
        ),
      ]);
      await pumpEventQueue();

      expect(native.holds, isEmpty);
      expect(harness.container.read(pendingIsolationContextsProvider), isEmpty);
      expect(harness.readSnapshot().relations['iso-new'], [
        otherProfileId.encode(),
      ]);
    });

    test("a window a restarted open's tab opened keeps the open's proxy on "
        'every push when that tab is closed before the filing, and is filed '
        'there', () async {
      // Sorted first: of two proxies a context's containers have, the
      // routing takes this one.
      const otherProfileId = SingboxProxyConnectionId('profile-0');
      final opener = _container(
        id: 'container-2',
        contextId: 'context-b',
        proxyConnectionId: otherProfileId,
      );
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:earlier',
            contextId: 'iso-new',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-new',
          ),
        );
      final harness = await _harness(
        containers: [proxied, opener],
        seedContainers: true,
        isolationContextsFromRows: true,
        isolationHolds: native,
      );
      await harness.db.tabDao.insertTab(
        'opener',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-2'),
      );
      await harness.awaitSnapshot();
      await pumpEventQueue();
      final before = harness.containerProxy.applied.length;

      // A move the user asked for runs, which the filing waits for.
      final moving = Completer<void>();
      final move = harness.container
          .read(tabDataRepositoryProvider.notifier)
          .whileNoTabMoves(() => moving.future);
      await harness.db.tabDao.insertTab(
        'tab-new',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('opener'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      await harness.db.tabDao.insertTab(
        'child',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('tab-new'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      await pumpEventQueue();
      // The tab closes; the window it opened lives on in its context.
      await (harness.db.delete(
        harness.db.tab,
      )..where((tab) => tab.id.equals('tab-new'))).go();
      await pumpEventQueue();
      expect(
        await harness.db.tabDao.getTabContainerId('child').getSingleOrNull(),
        'container-2',
      );
      expect(harness.readSnapshot().relations['iso-new'], [profileId.encode()]);

      moving.complete();
      await move;
      await pumpEventQueue();
      expect(
        await harness.db.tabDao.getTabContainerId('child').getSingleOrNull(),
        'container-1',
      );
      for (final snapshot in harness.containerProxy.applied.skip(before)) {
        expect(snapshot.relations['iso-new'], [profileId.encode()]);
      }
    });

    test("a window a restarted open's tab opened that the user moved out of "
        "the opener's container and back keeps it: the filing takes the tab "
        'alone', () async {
      const otherProfileId = SingboxProxyConnectionId('profile-2');
      final opener = _container(
        id: 'container-2',
        contextId: 'context-b',
        proxyConnectionId: otherProfileId,
      );
      final third = _container(id: 'container-3', contextId: 'context-c');
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:earlier',
            contextId: 'iso-new',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-new',
          ),
        );
      final harness = await _harness(
        containers: [proxied, opener, third],
        seedContainers: true,
        isolationContextsFromRows: true,
        isolationHolds: native,
      );
      for (final (id, containerId) in [
        ('opener', 'container-2'),
        ('parent-3', 'container-3'),
      ]) {
        await harness.db.tabDao.insertTab(
          id,
          source: TabSource.manual,
          parentId: const Value(null),
          containerId: Value(containerId),
        );
      }
      await harness.awaitSnapshot();
      await pumpEventQueue();

      final tabData = harness.container.read(
        tabDataRepositoryProvider.notifier,
      );
      // The user's moves run before the filing gets its turn.
      await tabData.whileNoTabMoves(() async {
        await harness.db.tabDao.insertTab(
          'tab-new',
          source: TabSource.addedEvent,
          parentId: const Value.absent(),
          openerId: const Value('opener'),
          tabMode: Value(TabMode.isolated('iso-new')),
        );
        await harness.db.tabDao.insertTab(
          'child',
          source: TabSource.addedEvent,
          parentId: const Value.absent(),
          openerId: const Value('tab-new'),
          tabMode: Value(TabMode.isolated('iso-new')),
        );
        await pumpEventQueue();
        await tabData.setTabParent(tabId: 'child', newParentId: 'parent-3');
        expect(
          await harness.db.tabDao.getTabContainerId('child').getSingleOrNull(),
          'container-3',
        );
        await tabData.setTabParent(tabId: 'child', newParentId: 'opener');
      });
      await pumpEventQueue();

      expect(
        await harness.db.tabDao.getTabContainerId('tab-new').getSingleOrNull(),
        'container-1',
      );
      expect(
        await harness.db.tabDao.getTabContainerId('child').getSingleOrNull(),
        'container-2',
      );
      expect(native.holds, isEmpty);
    });

    /// Two opens an earlier Dart run did not see through: `open:earlier`,
    /// whose tab `tab-new` is in its open's container, `container-1`, and
    /// `open:second`, whose tab `tab-b` is in `container-3`. Their tab modes
    /// are on their way, so their branches are still the opens' to file.
    /// [arrange] runs before a look at the opens that will prune the
    /// choices, which is held once it read tab-new's branch: a window tab-b
    /// opens, changing the tabs whose choices are kept. Returns once it is
    /// held, with what lets it go on.
    Future<(_Harness, TabDatabase, Completer<void>)> twoRestartedOpens({
      Future<void> Function(_Harness harness, TabDatabase db)? arrange,
    }) async {
      final opener = _container(id: 'container-2', contextId: 'context-b');
      final third = _container(id: 'container-3', contextId: 'context-c');
      // Holds back, once set, the read of what tab-b opened, which comes
      // after that of what tab-new opened.
      final reads = HeldWrites(
        (_) => false,
        reads: (sql, args) =>
            sql.contains('WITH RECURSIVE opened (id, chosen)') &&
            args.first == 'tab-b',
      );
      final db = TabDatabase(
        NativeDatabase.memory(
          setup: (database) {
            registerLexorankFunctions(database);
            registerUrlFunctions(database);
          },
        ).interceptWith(reads),
      );
      addTearDown(db.close);
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:earlier',
            contextId: 'iso-new',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-new',
          ),
        )
        ..seed(
          IsolationHold(
            holdId: 'open:second',
            contextId: 'iso-b',
            containerId: 'container-3',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-b',
          ),
        );
      final harness = await _harness(
        containers: [proxied, opener, third],
        seedContainers: true,
        isolationContextsFromRows: true,
        isolationHolds: native,
        database: db,
      );
      for (final (id, containerId) in [
        ('opener', 'container-2'),
        ('parent-3', 'container-3'),
      ]) {
        await db.tabDao.insertTab(
          id,
          source: TabSource.manual,
          parentId: const Value(null),
          containerId: Value(containerId),
        );
      }
      await harness.awaitSnapshot();
      await pumpEventQueue();
      await db.tabDao.insertTab(
        'tab-new',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-1'),
      );
      await db.tabDao.insertTab(
        'tab-b',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('parent-3'),
      );
      await pumpEventQueue();
      expect(native.holds.keys, ['open:earlier', 'open:second']);
      expect(await db.tabDao.isContainerChosen('tab-new'), isFalse);
      await arrange?.call(harness, db);
      await pumpEventQueue();

      final paused = reads.held = Completer<void>();
      await db.tabDao.insertTab(
        'child-b',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('tab-b'),
      );
      while (reads.heldBack == 0) {
        await pumpEventQueue();
      }
      reads.held = null;
      return (harness, db, paused);
    }

    test("a window a restarted open's tab opened, which the user moved, keeps "
        "its move when it opened and moved while a look at the opens had read "
        "that tab's branch and not yet kept the choices: no hold changed, but "
        'the rows did', () async {
      final (harness, db, paused) = await twoRestartedOpens();

      // Meanwhile tab-new opens a window, which the user moves out of the
      // open's container: the move reads tab-new's branch again, with the
      // window in it, and records its choice.
      await db.tabDao.insertTab(
        'popup',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('tab-new'),
      );
      expect(
        await harness.container
            .read(tabDataRepositoryProvider.notifier)
            .setTabParent(tabId: 'popup', newParentId: 'parent-3'),
        isTrue,
      );
      expect(await db.tabDao.isContainerChosen('popup'), isTrue);

      // The look at the opens goes on, with tab-new's branch as it read it.
      paused.complete();
      await pumpEventQueue();

      expect(await db.tabDao.tabIdsChosenOutside('container-1', ['popup']), {
        'popup',
      });
      expect(
        await db.tabDao.getTabContainerId('popup').getSingleOrNull(),
        'container-3',
      );
    });

    test("a window the user moved before it was known to be of a restarted "
        "open's branch, and moves again once it is, keeps that move while a "
        "look at the opens had read that branch and not yet kept the "
        'choices: its decision was there before, and the move gave it the '
        'next revision', () async {
      final (harness, db, paused) = await twoRestartedOpens(
        arrange: (harness, db) async {
          // A window whose opener's row has not arrived: in no branch yet.
          await db.tabDao.insertTab(
            'popup',
            source: TabSource.addedEvent,
            parentId: const Value.absent(),
            openerId: const Value('mid'),
          );
          // Moved by the user, recorded as a move while a notification
          // click waits records every tab it takes
          // ([PendingIsolationContexts.watchedAmong]).
          await db.tabDao.recordingContainerChoices(
            {'popup'},
            () =>
                db.tabDao.assignContainer('popup', containerId: 'container-2'),
          );
          expect(await db.tabDao.containerChoiceRevisions(), {'popup': 0});
        },
      );

      // Meanwhile its opener's row arrives, opened by tab-new: the window
      // is of tab-new's branch from now on. The user moves it again; that
      // move reads the branch with it and records the move.
      await db.tabDao.insertTab(
        'mid',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('tab-new'),
      );
      expect(
        await harness.container
            .read(tabDataRepositoryProvider.notifier)
            .setTabParent(tabId: 'popup', newParentId: 'parent-3'),
        isTrue,
      );
      expect(await db.tabDao.containerChoiceRevisions(), {'popup': 1});

      // The look at the opens goes on, with tab-new's branch as it read it.
      paused.complete();
      await pumpEventQueue();

      expect(await db.tabDao.containerChoiceRevisions(), {'popup': 1});
      expect(await db.tabDao.tabIdsChosenOutside('container-1', ['popup']), {
        'popup',
      });
      expect(
        await db.tabDao.getTabContainerId('popup').getSingleOrNull(),
        'container-3',
      );
    });

    test("a restarted open's hold, its tab filed, lasts until a window that "
        'window opened is too, through one whose tab mode has not arrived, '
        "and that window keeps the open's proxy meanwhile", () async {
      // Sorted first: of two proxies a context's containers have, the
      // routing takes this one.
      const otherProfileId = SingboxProxyConnectionId('profile-0');
      final opener = _container(
        id: 'container-2',
        contextId: 'context-b',
        proxyConnectionId: otherProfileId,
      );
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:earlier',
            contextId: 'iso-new',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-new',
          ),
        );
      final harness = await _harness(
        containers: [proxied, opener],
        seedContainers: true,
        isolationContextsFromRows: true,
        isolationHolds: native,
      );
      await harness.awaitSnapshot();
      await pumpEventQueue();
      final before = harness.containerProxy.applied.length;

      final moving = Completer<void>();
      final move = harness.container
          .read(tabDataRepositoryProvider.notifier)
          .whileNoTabMoves(() => moving.future);
      // A window it opened while filed elsewhere, its tab mode on its way,
      // and one that window opened; then the tab, already in its open's
      // container.
      await harness.db.tabDao.insertTab(
        'pending',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('tab-new'),
        containerId: const Value('container-2'),
      );
      await harness.db.tabDao.insertTab(
        'grandchild',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('pending'),
        containerId: const Value('container-2'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      await harness.db.tabDao.insertTab(
        'tab-new',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-1'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      await pumpEventQueue();
      expect(native.holds.keys, ['open:earlier']);
      expect(harness.readSnapshot().relations['iso-new'], [profileId.encode()]);

      moving.complete();
      await move;
      await pumpEventQueue();
      for (final tabId in ['pending', 'grandchild']) {
        expect(
          await harness.db.tabDao.getTabContainerId(tabId).getSingleOrNull(),
          'container-1',
        );
      }
      expect(native.holds, isEmpty);
      for (final snapshot in harness.containerProxy.applied.skip(before)) {
        expect(snapshot.relations['iso-new'], [profileId.encode()]);
      }
    });

    test("a restarted open's tab the user moved keeps its windows out of the "
        "open's container after it closes, while native still holds the "
        'open', () async {
      final opener = _container(
        id: 'container-2',
        contextId: 'context-b',
        proxyConnectionId: const SingboxProxyConnectionId('profile-2'),
      );
      final third = _container(id: 'container-3', contextId: 'context-c');
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:earlier',
            contextId: 'iso-new',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-new',
          ),
        );
      final harness = await _harness(
        containers: [proxied, opener, third],
        seedContainers: true,
        isolationContextsFromRows: true,
        isolationHolds: native,
      );
      for (final (id, containerId) in [
        ('opener', 'container-2'),
        ('parent-3', 'container-3'),
      ]) {
        await harness.db.tabDao.insertTab(
          id,
          source: TabSource.manual,
          parentId: const Value(null),
          containerId: Value(containerId),
        );
      }
      await harness.awaitSnapshot();
      await pumpEventQueue();

      final tabData = harness.container.read(
        tabDataRepositoryProvider.notifier,
      );
      await tabData.whileNoTabMoves(() async {
        await harness.db.tabDao.insertTab(
          'tab-new',
          source: TabSource.addedEvent,
          parentId: const Value.absent(),
          openerId: const Value('opener'),
          tabMode: Value(TabMode.isolated('iso-new')),
        );
        // Opened from it, but placed elsewhere in the tree: the move takes
        // the tab alone.
        await harness.db.tabDao.insertTab(
          'child',
          source: TabSource.addedEvent,
          parentId: const Value('opener'),
          openerId: const Value('tab-new'),
          containerId: const Value('container-2'),
          tabMode: Value(TabMode.isolated('iso-new')),
        );
        await pumpEventQueue();
        // The user moves the tab; native cannot be told its open is over.
        await tabData.setTabParent(tabId: 'tab-new', newParentId: 'parent-3');
        native.unreachable = true;
      });
      await pumpEventQueue();
      expect(native.holds.keys, ['open:earlier']);
      expect(
        await harness.db.tabDao.getTabContainerId('tab-new').getSingleOrNull(),
        'container-3',
      );

      // The tab closes; the window it opened lives on.
      await (harness.db.delete(
        harness.db.tab,
      )..where((tab) => tab.id.equals('tab-new'))).go();
      await pumpEventQueue();

      expect(
        await harness.db.tabDao.getTabContainerId('child').getSingleOrNull(),
        'container-2',
      );
      expect(
        harness.container.read(isolatedContextContainerMapProvider).value,
        {
          'iso-new': {'container-2'},
        },
      );
    });

    test("a restarted open's tab that closes before the tab mode of a window "
        "it opened arrived keeps its open's proxy on every push, until the "
        'window carries it', () async {
      final opener = _container(
        id: 'container-2',
        contextId: 'context-b',
        proxyConnectionId: const SingboxProxyConnectionId('profile-2'),
      );
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:earlier',
            contextId: 'iso-new',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-new',
          ),
        );
      final harness = await _harness(
        containers: [proxied, opener],
        seedContainers: true,
        isolationContextsFromRows: true,
        isolationHolds: native,
      );
      await harness.db.tabDao.insertTab(
        'opener',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-2'),
      );
      await harness.awaitSnapshot();
      await pumpEventQueue();
      final before = harness.containerProxy.applied.length;

      // Its event, after Flutter was recreated: filed with its opener, its
      // tab mode on its way, then filed in its open's container.
      harness.engineRuns('tab-new', 'iso-new');
      await harness.db.tabDao.insertTab(
        'tab-new',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('opener'),
      );
      await pumpEventQueue();
      expect(await harness.db.tabDao.isContainerChosen('tab-new'), isTrue);
      // A window it opens, filed with it, its tab mode on its way too.
      harness.engineRuns('window', 'iso-new');
      await harness.db.tabDao.insertTab(
        'window',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('tab-new'),
      );
      await pumpEventQueue();
      expect(
        await harness.db.tabDao.getTabContainerId('window').getSingleOrNull(),
        'container-1',
      );

      // The tab closes; the window runs on in its context.
      harness.engineCloses('tab-new');
      await (harness.db.delete(
        harness.db.tab,
      )..where((tab) => tab.id.equals('tab-new'))).go();
      harness.reportTabList();
      await pumpEventQueue();
      expect(native.holds.keys, ['open:earlier']);
      expect(harness.readSnapshot().relations['iso-new'], [profileId.encode()]);

      // The window's tab mode arrives: its row carries the context.
      await _tabModeArrives(harness.db, 'window', 'iso-new');
      await pumpEventQueue();
      expect(native.holds, isEmpty);
      for (final snapshot in harness.containerProxy.applied.skip(before)) {
        expect(snapshot.relations['iso-new'], [profileId.encode()]);
      }
      expect(harness.readSnapshot().relations['iso-new'], [profileId.encode()]);
    });

    test(
      'a tab this Dart run opened that closes before the rows the '
      'snapshots read carry it, while a window it opened has no tab mode '
      'yet, keeps its proxy on every push until the window carries it',
      () async {
        final native = FakeIsolationHoldsService();
        final tabs = StreamController<List<IsolatedTabMembership>>();
        addTearDown(tabs.close);
        final harness = await _harness(
          containers: [proxied],
          seedContainers: true,
          isolatedTabRows: tabs.stream,
          isolationHolds: native,
        );
        tabs.add(const []);
        await harness.awaitSnapshot();

        final pending = harness.container.read(
          pendingIsolationContextsProvider.notifier,
        );
        final [reservation] = await pending.reserve(['iso-new'], 'container-1');
        native.recordTab(reservation.holdId, 'tab-new');
        harness.engineRuns('tab-new', 'iso-new');
        await harness.db.tabDao.insertTab(
          'tab-new',
          source: TabSource.manual,
          parentId: const Value(null),
          containerId: const Value('container-1'),
          tabMode: Value(TabMode.isolated('iso-new')),
        );
        pending.written(reservation, tabId: 'tab-new');
        await pumpEventQueue();
        final before = harness.containerProxy.applied.length;
        expect(harness.readSnapshot().relations['iso-new'], [
          profileId.encode(),
        ]);

        // A window it opens, its tab mode on its way: the rows the snapshots
        // read show it, not yet the tab's own.
        harness.engineRuns('window', 'iso-new');
        IsolatedTabMembership window(String? contextId) => (
          tabId: 'window',
          contextId: contextId,
          containerId: 'container-1',
          chosen: false,
          engineOpenerId: 'tab-new',
          closed: false,
          closes: null,
          settled: true,
        );
        tabs.add([window(null)]);
        await pumpEventQueue();

        // The tab closes; the window runs on in its context.
        harness.engineCloses('tab-new');
        await (harness.db.delete(
          harness.db.tab,
        )..where((tab) => tab.id.equals('tab-new'))).go();
        harness.reportTabList();
        await pumpEventQueue();
        expect(native.holds.keys, [reservation.holdId]);
        expect(harness.readSnapshot().relations['iso-new'], [
          profileId.encode(),
        ]);

        // The window's tab mode arrives: its row carries the context.
        tabs.add([window('iso-new')]);
        await pumpEventQueue();
        expect(native.holds, isEmpty);
        expect(
          harness.container.read(pendingIsolationContextsProvider),
          isEmpty,
        );
        for (final snapshot in harness.containerProxy.applied.skip(before)) {
          expect(snapshot.relations['iso-new'], [profileId.encode()]);
        }
      },
    );

    test('a tab this Dart run opened that closes while a window it opened '
        'has no row yet ends its open once the engine runs no such '
        'window', () async {
      final native = FakeIsolationHoldsService();
      final tabs = StreamController<List<IsolatedTabMembership>>();
      addTearDown(tabs.close);
      final harness = await _harness(
        containers: [proxied],
        seedContainers: true,
        isolatedTabRows: tabs.stream,
        isolationHolds: native,
      );
      tabs.add(const []);
      await harness.awaitSnapshot();

      final pending = harness.container.read(
        pendingIsolationContextsProvider.notifier,
      );
      final [reservation] = await pending.reserve(['iso-new'], 'container-1');
      native.recordTab(reservation.holdId, 'tab-new');
      harness.engineRuns('tab-new', 'iso-new');
      await harness.db.tabDao.insertTab(
        'tab-new',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-1'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      pending.written(reservation, tabId: 'tab-new');
      // A window it opens, whose row has not arrived.
      harness.engineRuns('window', 'iso-new');
      await pumpEventQueue();

      harness.engineCloses('tab-new');
      await (harness.db.delete(
        harness.db.tab,
      )..where((tab) => tab.id.equals('tab-new'))).go();
      harness.reportTabList();
      await pumpEventQueue();
      expect(native.holds.keys, [reservation.holdId]);
      expect(harness.readSnapshot().relations['iso-new'], [profileId.encode()]);

      // The window closes too: nothing runs in the context any more.
      harness.engineCloses('window');
      harness.reportTabList();
      await pumpEventQueue();
      expect(native.holds, isEmpty);
    });

    test(
      "a restarted open's tab the user moved, closed while a window it "
      'opened has no row yet, keeps the route of where the user put it, '
      "and its hold lasts until that window's container is settled",
      () async {
        final opener = _container(
          id: 'container-2',
          contextId: 'context-b',
          proxyConnectionId: const SingboxProxyConnectionId('profile-2'),
        );
        const thirdProfileId = SingboxProxyConnectionId('profile-3');
        final third = _container(
          id: 'container-3',
          contextId: 'context-c',
          proxyConnectionId: thirdProfileId,
        );
        final native = FakeIsolationHoldsService()
          ..seed(
            IsolationHold(
              holdId: 'open:earlier',
              contextId: 'iso-new',
              containerId: 'container-1',
              lifetime: IsolationHoldLifetime.open,
              tabId: 'tab-new',
            ),
          );
        final harness = await _harness(
          containers: [proxied, opener, third],
          seedContainers: true,
          isolationContextsFromRows: true,
          isolationHolds: native,
        );
        for (final (id, containerId) in [
          ('opener', 'container-2'),
          ('parent-3', 'container-3'),
        ]) {
          await harness.db.tabDao.insertTab(
            id,
            source: TabSource.manual,
            parentId: const Value(null),
            containerId: Value(containerId),
          );
        }
        await harness.awaitSnapshot();
        await pumpEventQueue();

        // Its event, after Flutter was recreated, its tab mode on its way:
        // filed in its open's container, then moved by the user.
        harness.engineRuns('tab-new', 'iso-new');
        await harness.db.tabDao.insertTab(
          'tab-new',
          source: TabSource.addedEvent,
          parentId: const Value.absent(),
          openerId: const Value('opener'),
        );
        await pumpEventQueue();
        await harness.container
            .read(tabDataRepositoryProvider.notifier)
            .setTabParent(tabId: 'tab-new', newParentId: 'parent-3');
        await pumpEventQueue();
        expect(harness.isolationOf('iso-new'), {'container-3'});
        final before = harness.containerProxy.applied.length;

        // A window it opens, whose row has not arrived; then the tab closes.
        harness.engineRuns('window', 'iso-new');
        harness.engineCloses('tab-new');
        await (harness.db.delete(
          harness.db.tab,
        )..where((tab) => tab.id.equals('tab-new'))).go();
        harness.reportTabList();
        await pumpEventQueue();
        expect(native.holds.keys, ['open:earlier']);
        expect(harness.isolationOf('iso-new'), {'container-3'});

        // The window's row arrives in no container, its opener's row gone, and
        // then its context: no container yet is not settled.
        await harness.db.tabDao.insertTab(
          'window',
          source: TabSource.addedEvent,
          parentId: const Value.absent(),
          openerId: const Value('tab-new'),
        );
        await pumpEventQueue();
        expect(harness.isolationOf('iso-new'), {'container-3'});
        await _tabModeArrives(harness.db, 'window', 'iso-new');
        await pumpEventQueue();
        expect(native.holds.keys, ['open:earlier']);
        expect(harness.isolationOf('iso-new'), {'container-3'});

        // Filed in the container its opener closed in: it carries the context.
        await harness.db.tabDao.assignContainer(
          'window',
          containerId: 'container-3',
        );
        await pumpEventQueue();
        expect(native.holds, isEmpty);
        expect(harness.isolationOf('iso-new'), {'container-3'});
        for (final snapshot in harness.containerProxy.applied.skip(before)) {
          expect(snapshot.relations['iso-new'], [thirdProfileId.encode()]);
        }
      },
    );

    test(
      'a tab this Dart run opened whose closed decision the rows the '
      "snapshots read show before its window's row keeps the route of the "
      'container it closed in, until that window settles or closes',
      () async {
        const thirdProfileId = SingboxProxyConnectionId('profile-3');
        final third = _container(
          id: 'container-3',
          contextId: 'context-c',
          proxyConnectionId: thirdProfileId,
        );
        final native = FakeIsolationHoldsService();
        final tabs = StreamController<List<IsolatedTabMembership>>();
        addTearDown(tabs.close);
        final harness = await _harness(
          containers: [proxied, third],
          seedContainers: true,
          isolatedTabRows: tabs.stream,
          isolationHolds: native,
        );
        tabs.add(const []);
        await harness.awaitSnapshot();

        final pending = harness.container.read(
          pendingIsolationContextsProvider.notifier,
        );
        final [reservation] = await pending.reserve(['iso-new'], 'container-1');
        native.recordTab(reservation.holdId, 'tab-new');
        harness.engineRuns('tab-new', 'iso-new');
        await harness.db.tabDao.insertTab(
          'tab-new',
          source: TabSource.manual,
          parentId: const Value(null),
          containerId: const Value('container-1'),
          tabMode: Value(TabMode.isolated('iso-new')),
        );
        pending.written(reservation, tabId: 'tab-new');
        // A window it opens, whose row has not arrived.
        harness.engineRuns('window', 'iso-new');
        await pumpEventQueue();
        final before = harness.containerProxy.applied.length;

        // Moved by the user, then closed; the rows the snapshots read show its
        // decision, with the container it closed in, before anything else of
        // it.
        harness.engineCloses('tab-new');
        await (harness.db.delete(
          harness.db.tab,
        )..where((tab) => tab.id.equals('tab-new'))).go();
        harness.reportTabList();
        tabs.add(const [
          (
            tabId: 'tab-new',
            contextId: null,
            containerId: 'container-3',
            chosen: true,
            engineOpenerId: null,
            closed: true,
            closes: null,
            settled: true,
          ),
        ]);
        await pumpEventQueue();
        expect(native.holds.keys, [reservation.holdId]);
        expect(harness.isolationOf('iso-new'), {'container-3'});
        final moved = harness.containerProxy.applied.length;

        // The window's row arrives with its context but no container: not
        // settled.
        tabs.add(const [
          (
            tabId: 'tab-new',
            contextId: null,
            containerId: 'container-3',
            chosen: true,
            engineOpenerId: null,
            closed: true,
            closes: null,
            settled: true,
          ),
          (
            tabId: 'window',
            contextId: 'iso-new',
            containerId: null,
            chosen: false,
            engineOpenerId: 'tab-new',
            closed: false,
            closes: null,
            settled: true,
          ),
        ]);
        await pumpEventQueue();
        expect(native.holds.keys, [reservation.holdId]);
        expect(harness.isolationOf('iso-new'), {'container-3'});

        final running = harness.containerProxy.applied.length;

        // The window closes: nothing runs in the context any more.
        harness.engineCloses('window');
        harness.reportTabList();
        await pumpEventQueue();
        expect(native.holds, isEmpty);
        // Routed on every push while the window ran: by the open's container
        // until the rows showed the move, by the user's since.
        final pushes = harness.containerProxy.applied.toList();
        for (final snapshot in pushes.sublist(before, running)) {
          expect(snapshot.relations['iso-new'], isNotNull);
        }
        for (final snapshot in pushes.sublist(moved, running)) {
          expect(snapshot.relations['iso-new'], [thirdProfileId.encode()]);
        }
      },
    );

    test("a restarted open's closed tab stops standing for the container it "
        'closed in once the window it opened is settled in another, though '
        'native cannot release its hold, in the next Dart run too while '
        'native has not answered for the window yet', () async {
      final opener = _container(
        id: 'container-2',
        contextId: 'context-b',
        proxyConnectionId: const SingboxProxyConnectionId('profile-2'),
      );
      // Sorted first: of two proxies a context's containers have, the
      // routing takes this one.
      const oldProfileId = SingboxProxyConnectionId('profile-0');
      final old = _container(
        id: 'container-0',
        contextId: 'context-0',
        proxyConnectionId: oldProfileId,
      );
      const newProfileId = SingboxProxyConnectionId('profile-4');
      final settled = _container(
        id: 'container-4',
        contextId: 'context-4',
        proxyConnectionId: newProfileId,
      );
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:earlier',
            contextId: 'iso-new',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-new',
          ),
        );
      final db = TabDatabase(
        NativeDatabase.memory(
          setup: (database) {
            registerLexorankFunctions(database);
            registerUrlFunctions(database);
          },
        ),
      );
      addTearDown(db.close);
      final harness = await _harness(
        containers: [proxied, opener, old, settled],
        seedContainers: true,
        isolationContextsFromRows: true,
        isolationHolds: native,
        database: db,
      );
      for (final (id, containerId) in [
        ('opener', 'container-2'),
        ('parent-0', 'container-0'),
        ('parent-4', 'container-4'),
      ]) {
        await harness.db.tabDao.insertTab(
          id,
          source: TabSource.manual,
          parentId: const Value(null),
          containerId: Value(containerId),
        );
      }
      await harness.awaitSnapshot();
      await pumpEventQueue();
      final tabData = harness.container.read(
        tabDataRepositoryProvider.notifier,
      );

      // Its event, after Flutter was recreated, its tab mode on its way:
      // filed in its open's container, moved by the user, then closed while
      // a window it opened runs on.
      harness.engineRuns('tab-new', 'iso-new');
      await harness.db.tabDao.insertTab(
        'tab-new',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('opener'),
      );
      await pumpEventQueue();
      await tabData.setTabParent(tabId: 'tab-new', newParentId: 'parent-0');
      await pumpEventQueue();
      harness.engineRuns('window', 'iso-new');
      harness.engineCloses('tab-new');
      await (harness.db.delete(
        harness.db.tab,
      )..where((tab) => tab.id.equals('tab-new'))).go();
      harness.reportTabList();
      await harness.db.tabDao.insertTab(
        'window',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('tab-new'),
      );
      await _tabModeArrives(harness.db, 'window', 'iso-new');
      await pumpEventQueue();
      expect(native.holds.keys, ['open:earlier']);
      expect(harness.isolationOf('iso-new'), {'container-0'});
      expect(harness.readSnapshot().relations['iso-new'], [
        oldProfileId.encode(),
      ]);

      // The user moves the window elsewhere; native cannot be told the open
      // is over.
      native.unreachable = true;
      final before = harness.containerProxy.applied.length;
      await tabData.setTabParent(tabId: 'window', newParentId: 'parent-4');
      await pumpEventQueue();

      expect(native.holds.keys, ['open:earlier']);
      expect(harness.isolationOf('iso-new'), {'container-4'});
      for (final snapshot in harness.containerProxy.applied.skip(before)) {
        expect(snapshot.relations['iso-new'], [newProfileId.encode()]);
      }
      expect(harness.readSnapshot().relations['iso-new'], [
        newProfileId.encode(),
      ]);
      // Kept for the next Dart run: the closed tab's container is in force
      // no more.
      expect(await db.tabDao.closedDecisionOf('tab-new'), (
        containerId: null,
        closes: 1,
      ));

      // Flutter is recreated with the hold still listed, and native is slow
      // to say what runs in the context.
      harness.container.dispose();
      native.unreachable = false;
      final answer = Completer<void>();
      final next =
          await _harness(
              containers: [proxied, opener, old, settled],
              isolationContextsFromRows: true,
              isolationHolds: native,
              database: db,
              engineAnswers: () => answer.future,
            )
            ..engineRuns('window', 'iso-new');
      await next.awaitSnapshot();
      await pumpEventQueue();
      expect(native.holds.keys, ['open:earlier']);
      expect(next.isolationOf('iso-new'), {'container-4'});

      answer.complete();
      await pumpEventQueue();
      expect(native.holds, isEmpty);
      expect(next.containerProxy.applied, isNotEmpty);
      for (final snapshot in next.containerProxy.applied) {
        expect(snapshot.relations['iso-new'], [newProfileId.encode()]);
      }
    });

    test("native's late answer about one close of a restarted open's tab "
        'settles nothing once an undo and another close came first: the '
        "decision and the hold of that close stay", () async {
      final opener = _container(
        id: 'container-2',
        contextId: 'context-b',
        proxyConnectionId: const SingboxProxyConnectionId('profile-2'),
      );
      const fifthProfileId = SingboxProxyConnectionId('profile-5');
      final fifth = _container(
        id: 'container-5',
        contextId: 'context-5',
        proxyConnectionId: fifthProfileId,
      );
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:earlier',
            contextId: 'iso-new',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-new',
          ),
        );
      // Native's answers about the first close, then about the second.
      final aboutFirst = Completer<void>();
      final aboutSecond = Completer<void>();
      var answering = aboutFirst;
      final harness = await _harness(
        containers: [proxied, opener, fifth],
        seedContainers: true,
        isolationContextsFromRows: true,
        isolationHolds: native,
        engineAnswers: () => answering.future,
      );
      for (final (id, containerId) in [
        ('opener', 'container-2'),
        ('parent-5', 'container-5'),
      ]) {
        await harness.db.tabDao.insertTab(
          id,
          source: TabSource.manual,
          parentId: const Value(null),
          containerId: Value(containerId),
        );
      }
      await harness.awaitSnapshot();
      await pumpEventQueue();
      Future<void> close() async {
        harness.engineCloses('tab-new');
        await (harness.db.delete(
          harness.db.tab,
        )..where((tab) => tab.id.equals('tab-new'))).go();
        harness.reportTabList();
        await pumpEventQueue();
      }

      // Its event, after Flutter was recreated: filed in its open's
      // container. Native cannot be told the open is over.
      harness.engineRuns('tab-new', 'iso-new');
      await harness.db.tabDao.insertTab(
        'tab-new',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('opener'),
      );
      await pumpEventQueue();
      native.unreachable = true;

      // It closes with nothing of its context left running; native's answer
      // about that is on its way.
      await close();
      expect(await harness.db.tabDao.closedDecisionOf('tab-new'), (
        containerId: 'container-1',
        closes: 1,
      ));

      // Undone, moved by the user, and closed again, while a window it
      // opened runs on, whose row has not arrived.
      answering = aboutSecond;
      harness.engineRuns('tab-new', 'iso-new');
      await harness.db.tabDao.insertTab(
        'tab-new',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-1'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      await pumpEventQueue();
      await harness.container
          .read(tabDataRepositoryProvider.notifier)
          .setTabParent(tabId: 'tab-new', newParentId: 'parent-5');
      await pumpEventQueue();
      harness.engineRuns('window', 'iso-new');
      await close();
      expect(await harness.db.tabDao.closedDecisionOf('tab-new'), (
        containerId: 'container-5',
        closes: 2,
      ));

      // The answers arrive, the first close's last.
      aboutSecond.complete();
      await pumpEventQueue();
      aboutFirst.complete();
      await pumpEventQueue();
      expect(native.holds.keys, ['open:earlier']);
      expect(await harness.db.tabDao.closedDecisionOf('tab-new'), (
        containerId: 'container-5',
        closes: 2,
      ));
      expect(harness.isolationOf('iso-new'), {'container-5'});
      expect(harness.readSnapshot().relations['iso-new'], [
        fifthProfileId.encode(),
      ]);
    });

    for (final earlierFirst in [false, true]) {
      test("native's answer about a restarted open's closed tab, listing a "
          'window that settles in another container, '
          '${earlierFirst ? 'arriving before a later check that sees a second window with no row starts' : 'arriving after the answer of a later check that saw a second window with no row'}'
          ', settles nothing: every push keeps the held route until that '
          'window closes', () async {
        final opener = _container(
          id: 'container-2',
          contextId: 'context-b',
          proxyConnectionId: const SingboxProxyConnectionId('profile-2'),
        );
        // The held container's proxy sorts first: of two proxies a
        // context's containers have, the routing takes that one.
        const thirdProfileId = SingboxProxyConnectionId('profile-3');
        final third = _container(
          id: 'container-3',
          contextId: 'context-c',
          proxyConnectionId: thirdProfileId,
        );
        final native = FakeIsolationHoldsService()
          ..seed(
            IsolationHold(
              holdId: 'open:earlier',
              contextId: 'iso-new',
              containerId: 'container-1',
              lifetime: IsolationHoldLifetime.open,
              tabId: 'tab-new',
            ),
          );
        // Native's answers to what is asked before the second window
        // starts, then to what is asked after.
        final earlier = Completer<void>();
        final later = Completer<void>();
        var answering = earlier;
        final harness = await _harness(
          containers: [proxied, opener, third],
          seedContainers: true,
          isolationContextsFromRows: true,
          isolationHolds: native,
          engineAnswers: () => answering.future,
        );
        await harness.db.tabDao.insertTab(
          'opener',
          source: TabSource.manual,
          parentId: const Value(null),
          containerId: const Value('container-2'),
        );
        await harness.awaitSnapshot();
        await pumpEventQueue();

        // Its event, after Flutter was recreated: filed in its open's
        // container. A window it opened runs on, whose row has not
        // arrived.
        harness.engineRuns('tab-new', 'iso-new');
        await harness.db.tabDao.insertTab(
          'tab-new',
          source: TabSource.addedEvent,
          parentId: const Value.absent(),
          openerId: const Value('opener'),
        );
        await pumpEventQueue();
        harness.engineRuns('first', 'iso-new');

        // It closes; native's answers about what runs on are on their
        // way.
        harness.engineCloses('tab-new');
        await (harness.db.delete(
          harness.db.tab,
        )..where((tab) => tab.id.equals('tab-new'))).go();
        harness.reportTabList();
        await pumpEventQueue();
        expect(await harness.db.tabDao.closedDecisionOf('tab-new'), (
          containerId: 'container-1',
          closes: 1,
        ));
        final before = harness.containerProxy.applied.length;
        if (earlierFirst) {
          // They arrive: the first window has no row yet.
          earlier.complete();
          await pumpEventQueue();
          expect(native.holds.keys, ['open:earlier']);
        }

        // A second window starts, with no row yet, and native is asked
        // anew.
        answering = later;
        harness.engineRuns('second', 'iso-new');
        harness.reportTabList();
        await pumpEventQueue();
        // The first window's row arrives in a container of its own, its
        // tab mode with it: it carries the context.
        await harness.db.tabDao.insertTab(
          'first',
          source: TabSource.manual,
          parentId: const Value(null),
          openerId: const Value('tab-new'),
          containerId: const Value('container-3'),
          tabMode: Value(TabMode.isolated('iso-new')),
        );
        await pumpEventQueue();
        expect(native.holds.keys, ['open:earlier']);
        expect(harness.isolationOf('iso-new'), {'container-1', 'container-3'});

        // The later answers, which list the second window, arrive; then,
        // unless they came first, the earlier ones, which list only the
        // first window, settled by now.
        later.complete();
        await pumpEventQueue();
        if (!earlierFirst) {
          expect(native.holds.keys, ['open:earlier']);
          earlier.complete();
          await pumpEventQueue();
        }
        expect(native.holds.keys, ['open:earlier']);
        expect(await harness.db.tabDao.closedDecisionOf('tab-new'), (
          containerId: 'container-1',
          closes: 1,
        ));
        expect(harness.isolationOf('iso-new'), {'container-1', 'container-3'});
        for (final snapshot in harness.containerProxy.applied.skip(before)) {
          expect(snapshot.relations['iso-new'], [profileId.encode()]);
        }
        expect(harness.readSnapshot().relations['iso-new'], [
          profileId.encode(),
        ]);

        // The second window closes: what runs on carries the context.
        harness.engineCloses('second');
        harness.reportTabList();
        await pumpEventQueue();
        expect(native.holds, isEmpty);
        expect(harness.isolationOf('iso-new'), {'container-3'});
        expect(harness.readSnapshot().relations['iso-new'], [
          thirdProfileId.encode(),
        ]);
      });
    }

    for (final reported in [true, false]) {
      test(
        "a restarted open's closed tab, whose last window settles in another "
        'container, keeps its hold, and its route throughout, when a second '
        'window with no row starts while the hand-over is held back: '
        '${reported ? 'its tab-list event changes nothing, while native is slow to answer' : 'its tab-list event comes late, and the hand-over, landing first, clears nothing'}',
        () async {
          final opener = _container(
            id: 'container-2',
            contextId: 'context-b',
            proxyConnectionId: const SingboxProxyConnectionId('profile-2'),
          );
          // The held container's proxy sorts first: of two proxies a
          // context's containers have, the routing takes that one.
          const thirdProfileId = SingboxProxyConnectionId('profile-3');
          final third = _container(
            id: 'container-3',
            contextId: 'context-c',
            proxyConnectionId: thirdProfileId,
          );
          final handOvers = HeldWrites.handOvers();
          final db = TabDatabase(
            NativeDatabase.memory(
              setup: (database) {
                registerLexorankFunctions(database);
                registerUrlFunctions(database);
              },
            ).interceptWith(handOvers),
          );
          addTearDown(db.close);
          final native = FakeIsolationHoldsService()
            ..seed(
              IsolationHold(
                holdId: 'open:earlier',
                contextId: 'iso-new',
                containerId: 'container-1',
                lifetime: IsolationHoldLifetime.open,
                tabId: 'tab-new',
              ),
            );
          // Native answers what runs in the context at once, until the
          // second window starts.
          var answering = Completer<void>()..complete();
          final harness = await _harness(
            containers: [proxied, opener, third],
            seedContainers: true,
            isolationContextsFromRows: true,
            isolationHolds: native,
            database: db,
            engineAnswers: () => answering.future,
          );
          await db.tabDao.insertTab(
            'opener',
            source: TabSource.manual,
            parentId: const Value(null),
            containerId: const Value('container-2'),
          );
          await harness.awaitSnapshot();
          await pumpEventQueue();

          // Its event, after Flutter was recreated: filed in its open's
          // container. It closes while a window it opened runs on, whose
          // row has not arrived.
          harness.engineRuns('tab-new', 'iso-new');
          await db.tabDao.insertTab(
            'tab-new',
            source: TabSource.addedEvent,
            parentId: const Value.absent(),
            openerId: const Value('opener'),
          );
          await pumpEventQueue();
          harness
            ..engineRuns('first', 'iso-new')
            ..engineCloses('tab-new');
          await (db.delete(
            db.tab,
          )..where((tab) => tab.id.equals('tab-new'))).go();
          harness.reportTabList();
          await pumpEventQueue();
          expect(native.holds.keys, ['open:earlier']);

          // The window's row arrives in a container of its own, its tab
          // mode with it: native answers that nothing else runs in the
          // context, and the hand-over that follows is held back. Until it
          // commits, the held route stands: a window started since native's
          // first answer, whose tab-list event has not come, may be running
          // on it.
          final before = harness.containerProxy.applied.length;
          final handingOver = handOvers.held = Completer<void>();
          await db.tabDao.insertTab(
            'first',
            source: TabSource.manual,
            parentId: const Value(null),
            openerId: const Value('tab-new'),
            containerId: const Value('container-3'),
            tabMode: Value(TabMode.isolated('iso-new')),
          );
          await pumpEventQueue();
          expect(handOvers.heldBack, isPositive);
          handOvers.held = null;
          expect(harness.isolationOf('iso-new'), {
            'container-1',
            'container-3',
          });
          expect(harness.readSnapshot().relations['iso-new'], [
            profileId.encode(),
          ]);

          // A second window starts, with no row yet. Native is slow to say
          // what runs in the context from now on.
          final slow = answering = Completer<void>();
          harness.engineRuns('second', 'iso-new');
          if (reported) {
            harness.reportTabList();
            await pumpEventQueue();
            expect(harness.isolationOf('iso-new'), {
              'container-1',
              'container-3',
            });
            expect(harness.readSnapshot().relations['iso-new'], [
              profileId.encode(),
            ]);
          }

          // The held hand-over lands, then native answers.
          handingOver.complete();
          await pumpEventQueue();
          expect(native.holds.keys, ['open:earlier']);
          slow.complete();
          await pumpEventQueue();
          expect(native.holds.keys, ['open:earlier']);
          expect(await db.tabDao.closedDecisionOf('tab-new'), (
            containerId: 'container-1',
            closes: 1,
          ));
          expect(harness.isolationOf('iso-new'), {
            'container-1',
            'container-3',
          });
          if (!reported) {
            // The late event changes nothing.
            harness.reportTabList();
            await pumpEventQueue();
            expect(native.holds.keys, ['open:earlier']);
            expect(harness.isolationOf('iso-new'), {
              'container-1',
              'container-3',
            });
          }
          // Nothing pushed since the window's row arrived routed the context
          // otherwise than the hold does.
          final pushes = harness.containerProxy.applied.skip(before).toList();
          for (final snapshot in pushes) {
            expect(snapshot.relations['iso-new'], [profileId.encode()]);
          }

          // The second window closes: what runs on carries the context.
          harness
            ..engineCloses('second')
            ..reportTabList();
          await pumpEventQueue();
          expect(native.holds, isEmpty);
          expect(harness.isolationOf('iso-new'), {'container-3'});
          expect(harness.readSnapshot().relations['iso-new'], [
            thirdProfileId.encode(),
          ]);
        },
      );
    }

    test("a restarted open's closed tab whose hand-over loses native's "
        'reply rolls it back by the reply deadline: the decision and the '
        'hold stay, a tab write queued behind it lands, and the next check '
        'hands it over', () async {
      final opener = _container(
        id: 'container-2',
        contextId: 'context-b',
        proxyConnectionId: const SingboxProxyConnectionId('profile-2'),
      );
      const thirdProfileId = SingboxProxyConnectionId('profile-3');
      final third = _container(
        id: 'container-3',
        contextId: 'context-c',
        proxyConnectionId: thirdProfileId,
      );
      final handOvers = HeldWrites.handOvers();
      final db = TabDatabase(
        NativeDatabase.memory(
          setup: (database) {
            registerLexorankFunctions(database);
            registerUrlFunctions(database);
          },
        ).interceptWith(handOvers),
      );
      addTearDown(db.close);
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:earlier',
            contextId: 'iso-new',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-new',
          ),
        );
      // Native answers what runs in the context at once, but for the
      // answer the hand-over waits for, which is lost.
      final lost = Completer<void>();
      addTearDown(lost.complete);
      var answering = Completer<void>()..complete();
      final harness = await _harness(
        containers: [proxied, opener, third],
        seedContainers: true,
        isolationContextsFromRows: true,
        isolationHolds: native,
        database: db,
        engineAnswers: () => answering.future,
      );
      await db.tabDao.insertTab(
        'opener',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-2'),
      );
      await harness.awaitSnapshot();
      await pumpEventQueue();

      // Its event, after Flutter was recreated: filed in its open's
      // container. It closes while a window it opened runs on, whose row
      // has not arrived.
      harness.engineRuns('tab-new', 'iso-new');
      await db.tabDao.insertTab(
        'tab-new',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('opener'),
      );
      await pumpEventQueue();
      harness
        ..engineRuns('first', 'iso-new')
        ..engineCloses('tab-new');
      await (db.delete(db.tab)..where((tab) => tab.id.equals('tab-new'))).go();
      harness.reportTabList();
      await pumpEventQueue();
      expect(native.holds.keys, ['open:earlier']);

      // The window's row arrives in a container of its own, its tab mode
      // with it: native answers that nothing else runs in the context, and
      // the hand-over that follows waits for its write.
      final handingOver = handOvers.held = Completer<void>();
      await db.tabDao.insertTab(
        'first',
        source: TabSource.manual,
        parentId: const Value(null),
        openerId: const Value('tab-new'),
        containerId: const Value('container-3'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      await pumpEventQueue();
      expect(handOvers.heldBack, isPositive);
      handOvers.held = null;

      // The write is made; native's answer to what runs now is lost, with
      // the tab database held. A tab write queues behind it.
      answering = lost;
      handingOver.complete();
      await pumpEventQueue();
      var queuedLanded = false;
      final queued = db.tabDao
          .insertTab(
            'queued',
            source: TabSource.manual,
            parentId: const Value(null),
          )
          .then((_) => queuedLanded = true);
      await pumpEventQueue();
      expect(queuedLanded, isFalse);

      // By the reply deadline the hand-over is rolled back, and the queued
      // write lands.
      await queued.timeout(_isolationHoldsTimeouts.reply * 10);
      expect(
        await db.tabDao.getTabContainerId('queued').getSingleOrNull(),
        isNull,
      );
      await pumpEventQueue();
      expect(native.holds.keys, ['open:earlier']);
      expect(await db.tabDao.closedDecisionOf('tab-new'), (
        containerId: 'container-1',
        closes: 1,
      ));
      expect(harness.isolationOf('iso-new'), {'container-1', 'container-3'});
      expect(harness.readSnapshot().relations['iso-new'], [profileId.encode()]);

      // Native answers again. A tab starts elsewhere: the check it starts
      // hands the hold over.
      answering = Completer<void>()..complete();
      harness
        ..engineRuns('elsewhere', 'iso-other')
        ..reportTabList();
      await pumpEventQueue();
      expect(native.holds, isEmpty);
      expect(harness.isolationOf('iso-new'), {'container-3'});
      expect(harness.readSnapshot().relations['iso-new'], [
        thirdProfileId.encode(),
      ]);
    });

    /// A harness whose native holds an earlier Dart run's open of `tab-new`
    /// into container-1, its tab filed there and closed with no window left,
    /// and a notification click delivered into its context, `iso-new`, with
    /// the hold [_clickHold] for its window.
    ///
    /// [held] holds back the statements it matches when set, such as the
    /// closed tab's hand-over, and [answers] native's answers about what
    /// runs in the context.
    Future<(_Harness, FakeIsolationHoldsService, IsolationContextReservation)>
    clickIntoClosedTabsContext({
      HeldWrites? held,
      Future<void> Function()? answers,
      Duration window = const Duration(minutes: 1),

      /// Whether the delivery was answered ([PendingIsolationContexts.awaitClickWindow]).
      bool answered = true,
    }) async {
      final opener = _container(
        id: 'container-2',
        contextId: 'context-b',
        proxyConnectionId: const SingboxProxyConnectionId('profile-2'),
      );
      final db = TabDatabase(
        NativeDatabase.memory(
          setup: (database) {
            registerLexorankFunctions(database);
            registerUrlFunctions(database);
          },
        ).interceptWith(held ?? HeldWrites((_) => false)),
      );
      addTearDown(db.close);
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:earlier',
            contextId: 'iso-new',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-new',
          ),
        );
      final harness = await _harness(
        containers: [proxied, opener],
        seedContainers: true,
        isolationContextsFromRows: true,
        isolationHolds: native,
        database: db,
        engineAnswers: answers,
      );
      await db.tabDao.insertTab(
        'opener',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-2'),
      );
      await harness.awaitSnapshot();
      await pumpEventQueue();

      // Its event, after Flutter was recreated: filed in its open's
      // container. Its tab mode never arrives: its hold stands for it.
      harness.engineRuns('tab-new', 'iso-new');
      await db.tabDao.insertTab(
        'tab-new',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('opener'),
      );
      await pumpEventQueue();
      expect(native.holds.keys, ['open:earlier']);
      expect(harness.isolationOf('iso-new'), {'container-1'});

      // A tap on a notification of the context, delivered with a hold of
      // its own (`WebNotificationClickService`).
      final pending = harness.container.read(
        pendingIsolationContextsProvider.notifier,
      );
      final reservation = await pending.reserveClick('iso-new', 'container-1');
      if (answered) pending.awaitClickWindow(reservation, window);
      await pumpEventQueue();
      return (harness, native, reservation);
    }

    test("a notification click's window that starts after the final read of "
        "a closed tab's hand-over keeps its container through the release, "
        "by the click's own hold, until its row carries the context", () async {
      final handOvers = HeldWrites.handOvers();
      var answering = Completer<void>()..complete();
      final (harness, native, click) = await clickIntoClosedTabsContext(
        held: handOvers,
        answers: () => answering.future,
      );
      final db = harness.db;

      // The tab closes with no window left. The hand-over is held back
      // before its write.
      final handingOver = handOvers.held = Completer<void>();
      harness.engineCloses('tab-new');
      await (db.delete(db.tab)..where((tab) => tab.id.equals('tab-new'))).go();
      harness.reportTabList();
      await pumpEventQueue();
      expect(handOvers.heldBack, isPositive);
      handOvers.held = null;
      final before = harness.containerProxy.applied.length;

      // The write lands, and native's final answer is that nothing runs in
      // the context. Right after it, the click's worker opens its window:
      // native adds the tab and records it on the click's hold.
      final finalRead = answering = Completer<void>();
      handingOver.complete();
      await pumpEventQueue();
      harness.engineRuns('window', 'iso-new');
      native.recordTab(click.holdId, 'window');
      finalRead.complete();
      await pumpEventQueue();

      // The closed tab's hold is handed over and released. The click's
      // hold keeps the context in container-1, which both routing and the
      // app-link and strict rules take from these pairs.
      expect(native.holds.keys, [click.holdId]);
      expect(harness.isolationOf('iso-new'), {'container-1'});
      expect(harness.readSnapshot().relations['iso-new'], [profileId.encode()]);
      final pushes = harness.containerProxy.applied.skip(before).toList();
      for (final snapshot in pushes) {
        expect(snapshot.relations['iso-new'], [profileId.encode()]);
      }

      // The window's tab-added event, with the decision of the click's
      // approval: filed in the click's container, its tab mode with it. The
      // click's hold ends once the row carries it.
      harness.reportTabList();
      harness.container
          .read(pendingIsolationContextsProvider.notifier)
          .clickWindowOpened(click.holdId, 'window');
      await db.tabDao.insertTab(
        'window',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        containerId: const Value('container-1'),
      );
      await _tabModeArrives(db, 'window', 'iso-new');
      await pumpEventQueue();
      expect(native.holds, isEmpty);
      expect(harness.isolationOf('iso-new'), {'container-1'});
      expect(harness.readSnapshot().relations['iso-new'], [profileId.encode()]);
    });

    test("a notification click whose worker opens no window lets its hold go "
        'once its window time has passed', () async {
      final (harness, native, click) = await clickIntoClosedTabsContext(
        window: Duration.zero,
      );
      expect(native.holds.keys, containsAll(['open:earlier', click.holdId]));

      // Its time and the second for the clocks' rounding.
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      await pumpEventQueue();

      expect(native.holds.keys, ['open:earlier']);
    });

    test(
      "a notification click's window whose tab-added event comes before "
      "the delivery's answer goes by the decision its event carries",
      () async {
        final (harness, native, click) = await clickIntoClosedTabsContext(
          answered: false,
        );
        harness.engineRuns('window', 'iso-new');
        native.recordTab(click.holdId, 'window');
        final pending = harness.container.read(
          pendingIsolationContextsProvider.notifier,
        );

        pending.clickWindowOpened(click.holdId, 'window');
        // The answer then changes nothing: the hold waits for the window's
        // row, not for the window time.
        pending.awaitClickWindow(click, Duration.zero);
        await Future<void>.delayed(const Duration(milliseconds: 1100));
        await pumpEventQueue();
        expect(native.holds.keys, contains(click.holdId));

        await harness.db.tabDao.insertTab(
          'window',
          source: TabSource.addedEvent,
          parentId: const Value.absent(),
          containerId: const Value('container-1'),
        );
        await _tabModeArrives(harness.db, 'window', 'iso-new');
        harness.reportTabList();
        await pumpEventQueue();
        expect(native.holds.keys, isNot(contains(click.holdId)));
      },
    );

    test("a notification click's window whose tab-added event comes after "
        "the wait for it ended, which native's record ended, keeps its hold "
        'until its row carries the context', () async {
      final (harness, native, click) = await clickIntoClosedTabsContext(
        window: Duration.zero,
      );
      harness.engineRuns('window', 'iso-new');
      native.recordTab(click.holdId, 'window');
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      await pumpEventQueue();

      harness.container
          .read(pendingIsolationContextsProvider.notifier)
          .clickWindowOpened(click.holdId, 'window');
      await pumpEventQueue();
      expect(native.holds.keys, contains(click.holdId));

      await harness.db.tabDao.insertTab(
        'window',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        containerId: const Value('container-1'),
      );
      await _tabModeArrives(harness.db, 'window', 'iso-new');
      harness.reportTabList();
      await pumpEventQueue();
      expect(native.holds.keys, isNot(contains(click.holdId)));
    });

    test(
      "a notification click's window whose tab-added event was lost keeps "
      "its click's hold (I4), and the tab list sync's placeholder is filed "
      "in its click's container once the wait reads native's record",
      () async {
        final (harness, native, click) = await clickIntoClosedTabsContext(
          window: Duration.zero,
        );
        harness.engineRuns('window', 'iso-new');
        native.recordTab(click.holdId, 'window');
        // No event: only the tab list sync's placeholder, in no container.
        await harness.db.tabDao.insertTab(
          'window',
          source: TabSource.syncEvent,
          parentId: const Value.absent(),
        );
        await pumpEventQueue();
        expect(native.holds.keys, contains(click.holdId));
        expect(harness.isolationOf('iso-new'), {'container-1'});
        await pumpEventQueue();

        await Future<void>.delayed(const Duration(milliseconds: 1100));
        await pumpEventQueue();

        expect(
          await harness.db.tabDao.getTabContainerId('window').getSingleOrNull(),
          'container-1',
        );
        await _tabModeArrives(harness.db, 'window', 'iso-new');
        harness.reportTabList();
        await pumpEventQueue();
        expect(native.holds.keys, isNot(contains(click.holdId)));
        expect(harness.isolationOf('iso-new'), {'container-1'});
      },
    );

    test(
      "a notification click's window the user moved before its tab-added "
      'event reached this run stays where the user put it: the move is '
      'recorded, and a look at the opens before the wait ends keeps it',
      () async {
        final (harness, native, click) = await clickIntoClosedTabsContext(
          window: Duration.zero,
        );
        final db = harness.db;
        harness.engineRuns('window', 'iso-new');
        native.recordTab(click.holdId, 'window');
        // Only the tab list sync's placeholder: its event has not come.
        await db.tabDao.insertTab(
          'window',
          source: TabSource.syncEvent,
          parentId: const Value.absent(),
        );
        await pumpEventQueue();

        expect(
          await harness.container
              .read(tabDataRepositoryProvider.notifier)
              .setTabParent(tabId: 'window', newParentId: 'opener'),
          isTrue,
        );
        expect(await db.tabDao.isContainerChosen('window'), isTrue);

        // An isolated tab's mode arrives elsewhere: the opens are looked at
        // again with native's holds as last read, which do not name the
        // window yet.
        await db.tabDao.insertTab(
          'other',
          source: TabSource.manual,
          parentId: const Value(null),
          containerId: const Value('container-2'),
        );
        await _tabModeArrives(db, 'other', 'iso-other');
        await pumpEventQueue();
        expect(await db.tabDao.isContainerChosen('window'), isTrue);

        await Future<void>.delayed(const Duration(milliseconds: 1100));
        await pumpEventQueue();
        expect(
          await db.tabDao.getTabContainerId('window').getSingleOrNull(),
          'container-2',
        );
      },
    );

    test("a notification click's window the user moved keeps its move when "
        "native names it to this run while a look at the opens reads the "
        'holds from before: that look starts over rather than forget the '
        'move', () async {
      // Holds back, once set, the read of what tab later opened.
      final reads = HeldWrites(
        (_) => false,
        reads: (sql, args) =>
            sql.contains('WITH RECURSIVE opened (id, chosen)') &&
            args.first == 'later',
      );
      final (harness, native, click) = await clickIntoClosedTabsContext(
        held: reads,
      );
      final db = harness.db;
      final pending = harness.container.read(
        pendingIsolationContextsProvider.notifier,
      );
      // An isolated tab this run opened since the click, whose hold comes
      // after the click's.
      final [later] = await pending.reserve(['iso-later'], 'container-2');
      harness.engineRuns('later', 'iso-later');
      pending.written(later, tabId: 'later');
      await pumpEventQueue();
      // The click's window, which native records on its hold unread.
      harness.engineRuns('window', 'iso-new');
      native.recordTab(click.holdId, 'window');
      // Only the tab list sync's placeholder: its event has not come.
      await db.tabDao.insertTab(
        'window',
        source: TabSource.syncEvent,
        parentId: const Value.absent(),
      );
      await pumpEventQueue();
      expect(
        await harness.container
            .read(tabDataRepositoryProvider.notifier)
            .setTabParent(tabId: 'window', newParentId: 'opener'),
        isTrue,
      );
      expect(await db.tabDao.isContainerChosen('window'), isTrue);

      // A look at the opens, paused in its read of what that tab opened:
      // the holds as it read them do not name the window yet, and it has
      // passed the click's.
      final paused = reads.held = Completer<void>();
      await db.tabDao.insertTab(
        'other',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-2'),
      );
      await _tabModeArrives(db, 'other', 'iso-other');
      while (reads.heldBack == 0) {
        await pumpEventQueue();
      }

      // Meanwhile its tab-added event arrives: its click waits no more.
      pending.clickWindowOpened(click.holdId, 'window');
      reads.held = null;
      paused.complete();
      await pumpEventQueue();

      expect(await db.tabDao.tabIdsChosenOutside('container-1', ['window']), {
        'window',
      });
      expect(
        await db.tabDao.getTabContainerId('window').getSingleOrNull(),
        'container-2',
      );
    });

    test("a notification click's window whose event was lost and whose tab "
        "list placeholder lands only after the wait read native's holds is "
        "filed in its click's container once it lands", () async {
      final (harness, native, click) = await clickIntoClosedTabsContext(
        window: Duration.zero,
      );
      harness.engineRuns('window', 'iso-new');
      native.recordTab(click.holdId, 'window');
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      await pumpEventQueue();

      // Only the tab list sync's placeholder, late.
      await harness.db.tabDao.insertTab(
        'window',
        source: TabSource.syncEvent,
        parentId: const Value.absent(),
      );
      await pumpEventQueue();

      expect(
        await harness.db.tabDao.getTabContainerId('window').getSingleOrNull(),
        'container-1',
      );
    });

    test("a notification click's window that native added at the last "
        'moment of its time, its tab-added event not heard yet, keeps the '
        "click's hold until its row carries the context", () async {
      final (harness, native, click) = await clickIntoClosedTabsContext(
        window: Duration.zero,
      );
      harness.engineRuns('window', 'iso-new');
      native.recordTab(click.holdId, 'window');

      await Future<void>.delayed(const Duration(milliseconds: 1100));
      await pumpEventQueue();

      // Read again when the wait ended: the hold names the window.
      expect(native.holds.keys, containsAll(['open:earlier', click.holdId]));

      await harness.db.tabDao.insertTab(
        'window',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        containerId: const Value('container-1'),
      );
      await _tabModeArrives(harness.db, 'window', 'iso-new');
      harness.reportTabList();
      await pumpEventQueue();
      expect(native.holds.keys, isNot(contains(click.holdId)));
      expect(harness.isolationOf('iso-new'), {'container-1'});
    });

    test("native's late answer about the first close of a tab this Dart run "
        'opened, closed before the record that its open decided its '
        'container landed, settles nothing once an undo, a move and another '
        'close came first, before native was asked about that close: the '
        'hold and the route of where the user put it stay', () async {
      const fifthProfileId = SingboxProxyConnectionId('profile-5');
      final fifth = _container(
        id: 'container-5',
        contextId: 'context-5',
        proxyConnectionId: fifthProfileId,
      );
      final writes = HeldWrites.decisions();
      final db = TabDatabase(
        NativeDatabase.memory(
          setup: (database) {
            registerLexorankFunctions(database);
            registerUrlFunctions(database);
          },
        ).interceptWith(writes),
      );
      addTearDown(db.close);
      final native = FakeIsolationHoldsService();
      // Native's answers about what runs in the context after the first
      // close, and about which tabs it has after the second.
      final aboutFirst = Completer<void>();
      var listing = Completer<void>()..complete();
      final harness = await _harness(
        containers: [proxied, fifth],
        seedContainers: true,
        isolationContextsFromRows: true,
        isolationHolds: native,
        database: db,
        engineAnswers: () => aboutFirst.future,
        engineListAnswers: () => listing.future,
      );
      await db.tabDao.insertTab(
        'parent-5',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-5'),
      );
      await harness.awaitSnapshot();
      final pending = harness.container.read(
        pendingIsolationContextsProvider.notifier,
      );
      final [reservation] = await pending.reserve(['iso-new'], 'container-1');
      native.recordTab(reservation.holdId, 'tab-new');

      // Its row carries the context; the record that its open decided its
      // container is held back.
      final decisionWrite = writes.held = Completer<void>();
      harness.engineRuns('tab-new', 'iso-new');
      await db.tabDao.insertTab(
        'tab-new',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-1'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      pending.written(reservation, tabId: 'tab-new');
      await pumpEventQueue();
      expect(writes.heldBack, isPositive);
      expect(native.holds.keys, [reservation.holdId]);
      Future<void> close() async {
        harness.engineCloses('tab-new');
        await (db.delete(
          db.tab,
        )..where((tab) => tab.id.equals('tab-new'))).go();
        harness.reportTabList();
        await pumpEventQueue();
      }

      // It closes with nothing of its context left running; native's answer
      // about that is on its way. The held record lands after the close.
      await close();
      writes.held = null;
      decisionWrite.complete();
      await pumpEventQueue();

      // Undone, its tab mode on its way, moved by the user, and closed
      // again, while a window it opened runs on whose row has not arrived.
      // Native is slow to say which tabs it has.
      harness.engineRuns('tab-new', 'iso-new');
      await db.tabDao.insertTab(
        'tab-new',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-1'),
      );
      await pumpEventQueue();
      await harness.container
          .read(tabDataRepositoryProvider.notifier)
          .setTabParent(tabId: 'tab-new', newParentId: 'parent-5');
      await pumpEventQueue();
      harness.engineRuns('window', 'iso-new');
      listing = Completer<void>();
      await close();
      expect(await db.tabDao.closedDecisionOf('tab-new'), (
        containerId: 'container-5',
        closes: 1,
      ));

      // The answer about the first close arrives.
      aboutFirst.complete();
      await pumpEventQueue();
      expect(native.holds.keys, [reservation.holdId]);
      expect(await db.tabDao.closedDecisionOf('tab-new'), (
        containerId: 'container-5',
        closes: 1,
      ));
      expect(harness.isolationOf('iso-new'), {'container-5'});
      expect(harness.readSnapshot().relations['iso-new'], [
        fifthProfileId.encode(),
      ]);

      // Native says which tabs it has, then what runs in the context: the
      // window, whose row has not arrived.
      listing.complete();
      await pumpEventQueue();
      expect(native.holds.keys, [reservation.holdId]);
      expect(harness.isolationOf('iso-new'), {'container-5'});
      expect(harness.readSnapshot().relations['iso-new'], [
        fifthProfileId.encode(),
      ]);
    });

    test("a tab another open created from a restarted open's tab, into "
        'another container, keeps that container once its own open is over: '
        'its hold lasts until the rows the snapshots read show that, and that '
        "container's proxy is on every push meanwhile", () async {
      final opener = _container(
        id: 'container-2',
        contextId: 'context-b',
        proxyConnectionId: const SingboxProxyConnectionId('profile-2'),
      );
      // Sorted first: of two proxies a context's containers have, the
      // routing takes this one.
      const thirdProfileId = SingboxProxyConnectionId('profile-0');
      final third = _container(
        id: 'container-3',
        contextId: 'context-c',
        proxyConnectionId: thirdProfileId,
      );
      // The rows the snapshots read lag behind the record that the other
      // open decided its tab's container.
      final rows = _LaggingRows(
        (rows) => rows.any((row) => row.tabId == 'tab-b' && row.chosen),
      );
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:a',
            contextId: 'iso-new',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-a',
          ),
        )
        // Opened from it into another container, in its context.
        ..seed(
          IsolationHold(
            holdId: 'open:b',
            contextId: 'iso-new',
            containerId: 'container-3',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-b',
          ),
        );
      final harness = await _harness(
        containers: [proxied, opener, third],
        seedContainers: true,
        isolationContextsFromRows: true,
        relayRows: rows.relay,
        isolationHolds: native,
      );
      await harness.db.tabDao.insertTab(
        'opener',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-2'),
      );
      await harness.awaitSnapshot();
      await pumpEventQueue();
      final before = harness.containerProxy.applied.length;

      final moving = Completer<void>();
      final move = harness.container
          .read(tabDataRepositoryProvider.notifier)
          .whileNoTabMoves(() => moving.future);
      await harness.db.tabDao.insertTab(
        'tab-a',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('opener'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      // Recovered with the engine's link to the tab it was opened from, and
      // already in its own open's container.
      await harness.db.tabDao.insertTab(
        'tab-b',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('tab-a'),
        containerId: const Value('container-3'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      await pumpEventQueue();
      // Its own open is over, which the rows the snapshots read do not
      // show yet: native's hold keeps its tab out of the other open
      // meanwhile, whose filing waits.
      expect(await harness.db.tabDao.isContainerChosen('tab-b'), isTrue);
      expect(native.holds.keys.toSet(), {'open:a', 'open:b'});
      expect(
        harness.container.read(isolatedContextContainerMapProvider).value,
        {
          'iso-new': {'container-1', 'container-3'},
        },
      );

      moving.complete();
      await move;
      await pumpEventQueue();
      expect(
        await harness.db.tabDao.getTabContainerId('tab-a').getSingleOrNull(),
        'container-1',
      );
      expect(
        await harness.db.tabDao.getTabContainerId('tab-b').getSingleOrNull(),
        'container-3',
      );
      expect(native.holds.keys.toSet(), {'open:a', 'open:b'});

      rows.catchUp();
      await pumpEventQueue();
      expect(native.holds, isEmpty);
      expect(
        harness.container.read(isolatedContextContainerMapProvider).value,
        {
          'iso-new': {'container-1', 'container-3'},
        },
      );
      for (final snapshot in harness.containerProxy.applied.skip(before)) {
        expect(snapshot.relations['iso-new'], [thirdProfileId.encode()]);
      }
    });

    test("a tab this Dart run opens from a restarted open's tab, into another "
        "container, keeps that container once its open is over: the other's "
        'filing leaves it', () async {
      final opener = _container(
        id: 'container-2',
        contextId: 'context-b',
        proxyConnectionId: const SingboxProxyConnectionId('profile-2'),
      );
      final third = _container(id: 'container-3', contextId: 'context-c');
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:a',
            contextId: 'iso-new',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-a',
          ),
        );
      final harness = await _harness(
        containers: [proxied, opener, third],
        seedContainers: true,
        isolationContextsFromRows: true,
        isolationHolds: native,
      );
      await harness.db.tabDao.insertTab(
        'opener',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-2'),
      );
      await harness.awaitSnapshot();
      await pumpEventQueue();

      final moving = Completer<void>();
      final move = harness.container
          .read(tabDataRepositoryProvider.notifier)
          .whileNoTabMoves(() => moving.future);
      await harness.db.tabDao.insertTab(
        'tab-a',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('opener'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      await pumpEventQueue();

      // Opened from it into another container, in its context: the engine's
      // event links it to the tab it was opened from, then the app writes
      // its row.
      final pending = harness.container.read(
        pendingIsolationContextsProvider.notifier,
      );
      final [reservation] = await pending.reserve(['iso-new'], 'container-3');
      native.recordTab(reservation.holdId, 'tab-b');
      await harness.db.tabDao.insertTab(
        'tab-b',
        source: TabSource.addedEvent,
        parentId: const Value.absent(),
        openerId: const Value('tab-a'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      await harness.db.tabDao.insertTab(
        'tab-b',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-3'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      pending.written(reservation, tabId: 'tab-b');
      await pumpEventQueue();
      // Its open is over, and recorded: the other's filing waits.
      expect(await harness.db.tabDao.isContainerChosen('tab-b'), isTrue);
      expect(native.holds.keys, ['open:a']);

      moving.complete();
      await move;
      await pumpEventQueue();
      expect(
        await harness.db.tabDao.getTabContainerId('tab-a').getSingleOrNull(),
        'container-1',
      );
      expect(
        await harness.db.tabDao.getTabContainerId('tab-b').getSingleOrNull(),
        'container-3',
      );
      expect(native.holds, isEmpty);
      expect(
        harness.container.read(isolatedContextContainerMapProvider).value,
        {
          'iso-new': {'container-1', 'container-3'},
        },
      );
    });

    test("a sibling of the context in the opener's container keeps counting "
        "while a restarted open's tab counts in its open's", () async {
      const otherProfileId = SingboxProxyConnectionId('profile-2');
      final opener = _container(
        id: 'container-2',
        contextId: 'context-b',
        proxyConnectionId: otherProfileId,
      );
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:earlier',
            contextId: 'iso-new',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-new',
          ),
        );
      final tabs = StreamController<List<IsolatedTabMembership>>();
      addTearDown(tabs.close);
      final harness = await _harness(
        containers: [proxied, opener],
        seedContainers: true,
        isolatedTabRows: tabs.stream,
        isolationHolds: native,
      );
      // Filed with its opener; a sibling of its context really is there.
      tabs.add(const [
        (
          tabId: 'sibling',
          contextId: 'iso-new',
          containerId: 'container-2',
          chosen: false,
          engineOpenerId: null,
          closed: false,
          closes: null,
          settled: true,
        ),
        (
          tabId: 'tab-new',
          contextId: 'iso-new',
          containerId: 'container-2',
          chosen: false,
          engineOpenerId: null,
          closed: false,
          closes: null,
          settled: true,
        ),
      ]);
      await harness.awaitSnapshot();

      expect(
        harness.container.read(isolatedContextContainerMapProvider).value,
        {
          'iso-new': {'container-1', 'container-2'},
        },
      );
    });

    test("a move the user asks for before a restarted open's handover "
        'decides its container, in the next Dart run too: its hold ends once '
        'the rows carry that, and the tab is not taken back', () async {
      const otherProfileId = SingboxProxyConnectionId('profile-2');
      final other = _container(
        id: 'container-2',
        contextId: 'context-b',
        proxyConnectionId: otherProfileId,
      );
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:earlier',
            contextId: 'iso-new',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-new',
          ),
        )
        ..bindGate = Completer();
      final db = TabDatabase(
        NativeDatabase.memory(
          setup: (database) {
            registerLexorankFunctions(database);
            registerUrlFunctions(database);
          },
        ),
      );
      addTearDown(db.close);

      // A run that has not read native's holds yet.
      final first = await _harness(
        containers: [proxied, other],
        seedContainers: true,
        isolationHolds: native,
        database: db,
      );
      await db.tabDao.insertTab(
        'parent-2',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-2'),
      );
      // Recovered under an opener in no container, and moved under a tab of
      // another container.
      await db.tabDao.insertTab(
        'tab-new',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value(null),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      await first.container
          .read(tabDataRepositoryProvider.notifier)
          .setTabParent(tabId: 'tab-new', newParentId: 'parent-2');

      // Flutter is recreated before that run read native's holds.
      first.container.dispose();
      native.bindGate!.complete();
      native.bindGate = null;
      await pumpEventQueue();
      expect(native.holds.keys, ['open:earlier']);

      final second = await _harness(
        containers: [proxied, other],
        isolationContextsFromRows: true,
        isolationHolds: native,
        database: db,
      );
      await second.awaitSnapshot();
      await pumpEventQueue();

      expect(
        await db.tabDao.getTabContainerId('tab-new').getSingleOrNull(),
        'container-2',
      );
      expect(native.holds, isEmpty);
      expect(second.readSnapshot().relations['iso-new'], [
        otherProfileId.encode(),
      ]);
    });

    test('a misfiled open that shows up while a handover files another runs '
        'the handover again, which files it', () async {
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:a',
            contextId: 'iso-a',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-a',
          ),
        )
        ..seed(
          IsolationHold(
            holdId: 'open:b',
            contextId: 'iso-b',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-b',
          ),
        );
      // The rows the snapshots read, which change only as the test says:
      // nothing the filings write starts another handover.
      final tabs = StreamController<List<IsolatedTabMembership>>();
      addTearDown(tabs.close);
      final other = _container(id: 'container-2', contextId: 'context-b');
      final harness = await _harness(
        containers: [proxied, other],
        seedContainers: true,
        isolatedTabRows: tabs.stream,
        isolationHolds: native,
      );
      for (final (id, contextId) in [('tab-a', 'iso-a'), ('tab-b', 'iso-b')]) {
        await harness.db.tabDao.insertTab(
          id,
          source: TabSource.manual,
          parentId: const Value(null),
          containerId: const Value('container-2'),
          tabMode: Value(TabMode.isolated(contextId)),
        );
      }
      IsolatedTabMembership misfiled(String tabId, String contextId) => (
        tabId: tabId,
        contextId: contextId,
        containerId: 'container-2',
        chosen: false,
        engineOpenerId: null,
        closed: false,
        closes: null,
        settled: true,
      );
      tabs.add(const []);
      await harness.awaitSnapshot();
      await pumpEventQueue();

      // A handover sees one misfiled tab, and its filing waits for a move the
      // user asked for.
      final moving = Completer<void>();
      final move = harness.container
          .read(tabDataRepositoryProvider.notifier)
          .whileNoTabMoves(() => moving.future);
      tabs.add([misfiled('tab-a', 'iso-a')]);
      await pumpEventQueue();
      // The other shows up meanwhile.
      tabs.add([misfiled('tab-a', 'iso-a'), misfiled('tab-b', 'iso-b')]);
      await pumpEventQueue();
      for (final tabId in ['tab-a', 'tab-b']) {
        expect(
          await harness.db.tabDao.getTabContainerId(tabId).getSingleOrNull(),
          'container-2',
        );
      }

      moving.complete();
      await move;
      await pumpEventQueue();
      for (final tabId in ['tab-a', 'tab-b']) {
        expect(
          await harness.db.tabDao.getTabContainerId(tabId).getSingleOrNull(),
          'container-1',
        );
      }
    });

    test('a move the user asks for of a tab this Dart run opened, whose hold '
        'native has not released yet, decides its container in the next Dart '
        'run', () async {
      const otherProfileId = SingboxProxyConnectionId('profile-2');
      final other = _container(
        id: 'container-2',
        contextId: 'context-b',
        proxyConnectionId: otherProfileId,
      );
      final native = FakeIsolationHoldsService();
      final db = TabDatabase(
        NativeDatabase.memory(
          setup: (database) {
            registerLexorankFunctions(database);
            registerUrlFunctions(database);
          },
        ),
      );
      addTearDown(db.close);
      final first = await _harness(
        containers: [proxied, other],
        seedContainers: true,
        isolationContextsFromRows: true,
        isolationHolds: native,
        database: db,
      );
      await db.tabDao.insertTab(
        'parent-2',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-2'),
      );
      await first.awaitSnapshot();

      // An open of this run: held, its tab created, its row written. Native
      // cannot be reached when its hold is to be released.
      final pending = first.container.read(
        pendingIsolationContextsProvider.notifier,
      );
      final [reservation] = await pending.reserve(['iso-new'], 'container-1');
      native.recordTab(reservation.holdId, 'tab-new');
      await db.tabDao.insertTab(
        'tab-new',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-1'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );
      native.unreachable = true;
      pending.written(reservation, tabId: 'tab-new');
      await pumpEventQueue();
      expect(native.holds.keys, [reservation.holdId]);

      await first.container
          .read(tabDataRepositoryProvider.notifier)
          .setTabParent(tabId: 'tab-new', newParentId: 'parent-2');
      await pumpEventQueue();

      // Flutter is recreated before native released the hold.
      first.container.dispose();
      native.unreachable = false;
      final second = await _harness(
        containers: [proxied, other],
        isolationContextsFromRows: true,
        isolationHolds: native,
        database: db,
      );
      await second.awaitSnapshot();
      await pumpEventQueue();

      expect(
        await db.tabDao.getTabContainerId('tab-new').getSingleOrNull(),
        'container-2',
      );
      expect(native.holds, isEmpty);
      expect(second.readSnapshot().relations['iso-new'], [
        otherProfileId.encode(),
      ]);
    });

    test("an earlier run's open the engine created no tab for ends at once; "
        'one whose tab has no row stays', () async {
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:never-created',
            contextId: 'iso-a',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
          ),
        )
        ..seed(
          IsolationHold(
            holdId: 'open:rowless',
            contextId: 'iso-b',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'tab-b',
          ),
        );
      final harness = await _harness(
        containers: [proxied],
        isolationHolds: native,
      );
      await harness.awaitSnapshot();
      await pumpEventQueue();

      expect(native.holds.keys, ['open:rowless']);
      expect(harness.readSnapshot().relations['iso-a'], isNull);
      // Its tab may run without a row, its teardown and service workers
      // reporting nothing: still routed by the container.
      expect(harness.readSnapshot().relations['iso-b'], [profileId.encode()]);
    });

    test('a release whose reply was lost takes the pair out at once, and one '
        'that never landed is asked for again', () async {
      final native = FakeIsolationHoldsService();
      final harness = await _harness(
        containers: [proxied],
        isolationHolds: native,
      );
      await harness.awaitSnapshot();
      final pending = harness.container.read(
        pendingIsolationContextsProvider.notifier,
      );

      final lost = (await pending.reserve(['iso-a'], 'container-1')).single;
      native.loseNextReleaseReply = true;
      pending.release(lost);
      await pumpEventQueue();
      expect(native.containersOf('iso-a'), isEmpty);
      expect(harness.readSnapshot().relations['iso-a'], isNull);

      final dropped = (await pending.reserve(['iso-b'], 'container-1')).single;
      native.dropNextRelease = true;
      pending.release(dropped);
      await pumpEventQueue();
      expect(native.containersOf('iso-b'), isEmpty);
      expect(harness.readSnapshot().relations['iso-b'], isNull);
    });

    test(
      'a hold whose reply never comes is read back instead of waited for',
      () async {
        final native = FakeIsolationHoldsService();
        final harness = await _harness(
          containers: [proxied],
          seedContainers: true,
          isolationHolds: native,
        );
        await harness.awaitSnapshot();

        native.silenceNextHoldReply = true;
        expect(
          await harness.container
              .read(tabRepositoryProvider.notifier)
              .openIsolatedCustomTab(
                'iso-custom',
                proxied,
                launch: () async => 'ct',
              ),
          'ct',
        );
        expect(
          native.calls.where((call) => call.startsWith('hold')),
          hasLength(1),
        );
      },
    );

    test('an open whose hold native never answers fails in bounded time, '
        'without launching', () async {
      final native = FakeIsolationHoldsService();
      final harness = await _harness(
        containers: [proxied],
        seedContainers: true,
        isolationHolds: native,
      );
      await harness.awaitSnapshot();

      native.silent = true;
      var launched = false;
      await expectLater(
        harness.container
            .read(tabRepositoryProvider.notifier)
            .openIsolatedCustomTab(
              'iso-custom',
              proxied,
              launch: () async {
                launched = true;
                return 'ct';
              },
            )
            .timeout(const Duration(seconds: 2)),
        throwsA(isA<ContainerRoutingNotReadyException>()),
      );
      expect(launched, isFalse);
    });

    test("the routing waits for native's holds, and stays blocked while "
        'they cannot be read', () async {
      final native = FakeIsolationHoldsService()..unreachable = true;
      final harness = await _harness(
        containers: [proxied],
        isolationHolds: native,
      );
      await pumpEventQueue();
      expect(harness.container.read(containerRoutingSnapshotProvider), isNull);
      expect(harness.containerProxy.applied, isEmpty);

      final gate = Completer<void>();
      final slow = FakeIsolationHoldsService()..bindGate = gate;
      final waiting = await _harness(
        containers: [proxied],
        isolationHolds: slow,
      );
      await pumpEventQueue();
      expect(waiting.container.read(containerRoutingSnapshotProvider), isNull);

      gate.complete();
      await waiting.awaitSnapshot();
      expect(waiting.containerProxy.applied, isNotEmpty);
    });

    test('the routing waits for the routes an earlier Dart run held', () async {
      final storage = Storage<String, String>.inMemory();
      final loaded = Completer<void>();
      final harness = await _harness(
        containers: [proxied],
        storage: _SlowStorage(storage, loaded.future),
      );
      await pumpEventQueue();
      expect(harness.container.read(containerRoutingSnapshotProvider), isNull);
      expect(harness.containerProxy.applied, isEmpty);

      loaded.complete();
      await harness.awaitSnapshot();
      expect(harness.containerProxy.applied, isNotEmpty);
    });

    test("a context its container's freeze holds is reserved without waiting "
        'for its route: what opens there loads nothing until Resume, which '
        'checks the routing first', () async {
      final settings = StreamController<ProxyRoutingSettings>();
      addTearDown(settings.close);
      final harness = await _harness(
        containers: [proxied],
        seedContainers: true,
        // Never sent: no snapshot is ever installed.
        routingSettingsRows: settings.stream,
        frozenHolding: {
          'container-1': ['context-a', 'iso-held'],
        },
      );

      final opened = await harness.container
          .read(tabRepositoryProvider.notifier)
          .openIsolatedCustomTab('iso-held', proxied, launch: () async => 'ct')
          .timeout(const Duration(seconds: 2));

      expect(opened, 'ct');
      expect(harness.container.read(pendingIsolationContextsProvider), {
        'iso-held': {'container-1'},
      });
    });

    test('an isolated Custom Tab that does not open keeps no route', () async {
      final native = FakeIsolationHoldsService();
      final harness = await _harness(
        containers: [proxied],
        seedContainers: true,
        isolationHolds: native,
      );
      await harness.awaitSnapshot();
      final tabs = harness.container.read(tabRepositoryProvider.notifier);

      // The sheet was dismissed during the wait.
      expect(
        await tabs.openIsolatedCustomTab(
          'iso-custom',
          proxied,
          launch: () async => null,
        ),
        isNull,
      );
      await pumpEventQueue();
      expect(harness.container.read(pendingIsolationContextsProvider), isEmpty);
      expect(native.holds, isEmpty);
    });

    test('an isolated Custom Tab in no container is held for no container '
        'before it opens, and takes the general route', () async {
      final native = FakeIsolationHoldsService();
      final harness = await _harness(
        containers: [proxied],
        isolationHolds: native,
      );
      await harness.awaitSnapshot();
      final tabs = harness.container.read(tabRepositoryProvider.notifier);

      expect(
        await tabs.openIsolatedCustomTab(
          'iso-custom',
          null,
          launch: () async {
            expect(native.containersOf('iso-custom'), {null});
            return 'ct';
          },
        ),
        'ct',
      );
      await pumpEventQueue();
      expect(native.lifetimesOf('iso-custom'), {IsolationHoldLifetime.process});
      expect(harness.readSnapshot().relations['iso-custom'], isNull);

      // A sheet dismissed during the wait opens none, and holds nothing.
      expect(
        await tabs.openIsolatedCustomTab(
          'iso-other',
          null,
          launch: () async => null,
        ),
        isNull,
      );
      expect(native.containersOf('iso-other'), isEmpty);
    });

    test('an isolated Custom Tab whose launch fails keeps its route: the '
        'window may have opened before the error', () async {
      final native = FakeIsolationHoldsService();
      final harness = await _harness(
        containers: [proxied],
        seedContainers: true,
        isolationHolds: native,
      );
      await harness.awaitSnapshot();

      // Native starts the window before it loads the page, and the reply
      // that would say so is an error.
      await expectLater(
        harness.container
            .read(tabRepositoryProvider.notifier)
            .openIsolatedCustomTab(
              'iso-custom',
              proxied,
              launch: () => Future.error(StateError('load failed')),
            ),
        throwsStateError,
      );
      await pumpEventQueue();

      expect(harness.readSnapshot().relations['iso-custom'], [
        profileId.encode(),
      ]);
      expect(native.lifetimesOf('iso-custom'), {IsolationHoldLifetime.process});
    });

    test(
      "a duplicate's group route is waited for, also in no container",
      () async {
        final settings = StreamController<ProxyRoutingSettings>();
        addTearDown(settings.close);
        final harness = await _harness(
          containers: [plain],
          routingSettingsRows: settings.stream,
        );
        final replication = harness.container.read(
          proxySettingsReplicationProvider.notifier,
        );
        settings.add(ProxyRoutingSettings.withDefaults());
        await harness.awaitSnapshot();

        // Stored, and not yet in the settings the snapshot is computed from.
        const groupRoute = (proxy: profileId);
        expect(
          await replication.waitUntilContextRouted(
            'iso-dup',
            container: null,
            groupRoute: groupRoute,
            timeout: const Duration(milliseconds: 100),
          ),
          isFalse,
        );

        final routed = replication.waitUntilContextRouted(
          'iso-dup',
          container: null,
          groupRoute: groupRoute,
          timeout: const Duration(seconds: 1),
        );
        settings.add(
          ProxyRoutingSettings.withDefaults().copyWith(
            isolationContextRoutes: {'iso-dup': profileId},
          ),
        );
        expect(await routed, isTrue);
        expect(harness.containerProxy.applied.last.relations['iso-dup'], [
          profileId.encode(),
        ]);
      },
    );

    test("a duplicate of an isolated tab in no container holds its context "
        'there, decided for both snapshots, and opens once the extension '
        "enforces its group's route; its row decides the context from then "
        'on, and the hold ends', () async {
      final settings = StreamController<ProxyRoutingSettings>();
      addTearDown(settings.close);
      var current = ProxyRoutingSettings.withDefaults().copyWith(
        isolationContextRoutes: {'iso1_source': profileId},
      );
      final holds = FakeIsolationHoldsService();
      final harness = await _harness(
        containers: [plain],
        isolationContextsFromRows: true,
        isolationHolds: holds,
        routingSettingsRows: settings.stream,
        copyIsolationContextRoute: (from, to) async {
          final route = current.isolationContextRoutes[from];
          current = current.copyWith(
            isolationContextRoutes: {
              ...current.isolationContextRoutes,
              to: route,
            },
          );
          settings.add(current);
          return (proxy: route);
        },
      );
      settings.add(current);
      await harness.db.tabDao.insertTab(
        'source',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value(null),
        tabMode: Value(TabMode.isolated('iso1_source')),
      );
      await harness.awaitSnapshot();

      ({String contextId, IsolationHold? hold, ContainerRoutingSnapshot sent})?
      atEngine;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = BasicMessageChannel<Object?>(
        'dev.flutter.pigeon.flutter_mozilla_components.GeckoTabsApi.duplicateTab',
        // The codec every Pigeon API of the package shares.
        GeckoTrackingProtectionApi.pigeonChannelCodec,
      );
      messenger.setMockDecodedMessageHandler<Object?>(channel, (message) async {
        final args = message! as List<Object?>;
        final contextId = args[2]! as String;
        atEngine = (
          contextId: contextId,
          hold: holds.holds[args[4]],
          sent: harness.containerProxy.applied.last,
        );
        return <Object?>['duplicate'];
      });
      addTearDown(
        () => messenger.setMockDecodedMessageHandler<Object?>(channel, null),
      );

      final tabId = await harness.container
          .read(tabRepositoryProvider.notifier)
          .duplicateTab(
            selectTabId: 'source',
            containerData: null,
            selectTab: false,
          );

      expect(tabId, 'duplicate');
      final (:contextId, :hold, :sent) = atEngine!;
      expect(hold?.contextId, contextId);
      expect(hold?.containerId, isNull);
      expect(sent.knownIsolationContexts, contains(contextId));
      expect(sent.relations[contextId], [profileId.encode()]);

      bool held() => holds.holds.values.any((h) => h.contextId == contextId);
      for (var i = 0; i < 20 && held(); i++) {
        await pumpEventQueue();
      }
      expect(held(), isFalse);
      final snapshot = harness.readSnapshot();
      expect(snapshot.knownIsolationContexts, contains(contextId));
      expect(snapshot.heldIsolationContexts, isNot(contains(contextId)));
    });

    group('an isolated copy of an isolated tab opened as a new tab', () {
      const groupProfile = SingboxProxyConnectionId('profile-group');

      /// A harness whose routing settings give `iso1_source`'s group
      /// [groupProfile], with the source's row in [containerId], and native
      /// answering `addTab` with `clone` as [onAddTab] says, recording what
      /// it was asked with.
      Future<
        ({
          _Harness harness,
          FakeIsolationHoldsService holds,
          List<
            ({
              String contextId,
              IsolationHold? hold,
              ContainerRoutingSnapshot sent,
            })
          >
          atEngine,
          ProxyRoutingSettings Function() routes,
        })
      >
      cloneHarness({
        required List<ContainerDataWithCount> containers,
        String? containerId,
      }) async {
        final settings = StreamController<ProxyRoutingSettings>();
        addTearDown(settings.close);
        var current = ProxyRoutingSettings.withDefaults().copyWith(
          isolationContextRoutes: {'iso1_source': groupProfile},
        );
        final holds = FakeIsolationHoldsService();
        final harness = await _harness(
          containers: containers,
          seedContainers: containerId != null,
          isolationContextsFromRows: true,
          isolationHolds: holds,
          routingSettingsRows: settings.stream,
          copyIsolationContextRoute: (from, to) async {
            if (!current.isolationContextRoutes.containsKey(from)) return null;
            final route = current.isolationContextRoutes[from];
            current = current.copyWith(
              isolationContextRoutes: {
                ...current.isolationContextRoutes,
                to: route,
              },
            );
            settings.add(current);
            return (proxy: route);
          },
          clearIsolationContextRoute: (contextId) async {
            current = current.copyWith(
              isolationContextRoutes: {...current.isolationContextRoutes}
                ..remove(contextId),
            );
            settings.add(current);
          },
        );
        settings.add(current);
        await harness.db.tabDao.insertTab(
          'source',
          source: TabSource.manual,
          parentId: const Value(null),
          containerId: Value(containerId),
          tabMode: Value(TabMode.isolated('iso1_source')),
        );
        await harness.awaitSnapshot();

        final atEngine =
            <
              ({
                String contextId,
                IsolationHold? hold,
                ContainerRoutingSnapshot sent,
              })
            >[];
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const channel = BasicMessageChannel<Object?>(
          'dev.flutter.pigeon.flutter_mozilla_components.GeckoTabsApi.addTab',
          // The codec every Pigeon API of the package shares.
          GeckoTrackingProtectionApi.pigeonChannelCodec,
        );
        messenger.setMockDecodedMessageHandler<Object?>(channel, (
          message,
        ) async {
          final args = message! as List<Object?>;
          atEngine.add((
            contextId: args[5]! as String,
            hold: holds.holds[args[12]],
            sent: harness.containerProxy.applied.last,
          ));
          return <Object?>['clone'];
        });
        addTearDown(
          () => messenger.setMockDecodedMessageHandler<Object?>(channel, null),
        );
        return (
          harness: harness,
          holds: holds,
          atEngine: atEngine,
          routes: () => current,
        );
      }

      Future<String> clone(
        _Harness harness, {
        ContainerData? container,
        FutureOr<bool> Function()? stillWanted,
      }) => harness.container
          .read(tabRepositoryProvider.notifier)
          .addTab(
            tabMode: TabMode.isolated('iso1_clone'),
            url: Uri.parse('https://clone.example/'),
            selectTab: false,
            containerSelection: container == null
                ? const TabContainerSelection.unassigned()
                : TabContainerSelection.specific(container),
            stillWanted: stillWanted,
            routeOf: 'iso1_source',
          );

      // "Clone Tab → Isolated" opens the page in a new isolated tab rather
      // than duplicating the session: it used to leave the source group's
      // route behind, so in no container the copy went direct.
      test("takes the source group's route before the engine opens it, in "
          'no container', () async {
        final (:harness, holds: _, :atEngine, :routes) = await cloneHarness(
          containers: [plain],
        );

        expect(await clone(harness), 'clone');

        final (:contextId, :hold, :sent) = atEngine.single;
        expect(contextId, 'iso1_clone');
        expect(hold?.contextId, 'iso1_clone');
        expect(hold?.containerId, isNull);
        expect(sent.knownIsolationContexts, contains('iso1_clone'));
        expect(sent.relations['iso1_clone'], [groupProfile.encode()]);
        expect(routes().isolationContextRoutes['iso1_clone'], groupProfile);
      });

      test("takes the source group's route over its container's", () async {
        final (:harness, holds: _, :atEngine, routes: _) = await cloneHarness(
          containers: [proxied],
          containerId: proxied.id,
        );

        expect(await clone(harness, container: proxied), 'clone');

        final (:contextId, :hold, :sent) = atEngine.single;
        expect(hold?.containerId, proxied.id);
        expect(sent.relations[contextId], [groupProfile.encode()]);
      });

      test('drops the copied route when the engine is never asked', () async {
        final (:harness, :holds, :atEngine, :routes) = await cloneHarness(
          containers: [plain],
        );

        await expectLater(
          clone(harness, stillWanted: () => false),
          throwsA(isA<TabOpenWithdrawnException>()),
        );

        expect(atEngine, isEmpty);
        expect(routes().isolationContextRoutes, {'iso1_source': groupProfile});
        expect(
          holds.holds.values.where((h) => h.contextId == 'iso1_clone'),
          isEmpty,
        );
      });

      test('copies nothing from a source group without a route of its own, '
          'and opens without a wait in no container', () async {
        final (:harness, holds: _, :atEngine, :routes) = await cloneHarness(
          containers: [plain],
        );

        expect(
          await harness.container
              .read(tabRepositoryProvider.notifier)
              .addTab(
                tabMode: TabMode.isolated('iso1_clone'),
                url: Uri.parse('https://clone.example/'),
                selectTab: false,
                containerSelection: const TabContainerSelection.unassigned(),
                routeOf: 'iso1_other',
              ),
          'clone',
        );

        expect(atEngine.single.hold, isNull);
        expect(routes().isolationContextRoutes.keys, ['iso1_source']);
      });
    });

    test('an open in no container whose tab closes before the rows the '
        'snapshots read carry it ends its reservation, and native its hold, '
        'once no window survives it', () async {
      final native = FakeIsolationHoldsService();
      final tabs = StreamController<List<IsolatedTabMembership>>();
      addTearDown(tabs.close);
      final harness = await _harness(
        containers: [plain],
        isolatedTabRows: tabs.stream,
        isolationHolds: native,
      );
      tabs.add(const []);
      await harness.awaitSnapshot();

      final pending = harness.container.read(
        pendingIsolationContextsProvider.notifier,
      );
      final [reservation] = await pending.reserve(['iso1_dup'], null);
      native.recordTab(reservation.holdId, 'duplicate');
      harness.engineRuns('duplicate', 'iso1_dup');
      await harness.db.tabDao.insertTab(
        'duplicate',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value(null),
        tabMode: Value(TabMode.isolated('iso1_dup')),
      );
      pending.written(reservation, tabId: 'duplicate');
      await pumpEventQueue();
      expect(harness.readSnapshot().knownIsolationContexts, ['iso1_dup']);
      expect(pending.isOpening('iso1_dup'), isTrue);

      // Closed before the rows the snapshots read show it: its open's
      // decision was never recorded.
      harness.engineCloses('duplicate');
      await (harness.db.delete(
        harness.db.tab,
      )..where((tab) => tab.id.equals('duplicate'))).go();
      harness.reportTabList();
      await pumpEventQueue();

      expect(native.holds, isEmpty);
      expect(pending.isOpening('iso1_dup'), isFalse);
      expect(harness.readSnapshot().knownIsolationContexts, isEmpty);
    });

    test('an open in no container whose tab closes before the rows the '
        'snapshots read carry it, while a window it opened has only a '
        'placeholder the tab list sync wrote, keeps its hold until that row '
        'settles: the context stays decided throughout', () async {
      final native = FakeIsolationHoldsService();
      final tabs = StreamController<List<IsolatedTabMembership>>();
      addTearDown(tabs.close);
      final harness = await _harness(
        containers: [plain],
        isolatedTabRows: tabs.stream,
        isolationHolds: native,
      );
      tabs.add(const []);
      await harness.awaitSnapshot();

      final pending = harness.container.read(
        pendingIsolationContextsProvider.notifier,
      );
      final [reservation] = await pending.reserve(['iso1_dup'], null);
      native.recordTab(reservation.holdId, 'duplicate');
      harness.engineRuns('duplicate', 'iso1_dup');
      await harness.db.tabDao.insertTab(
        'duplicate',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value(null),
        tabMode: Value(TabMode.isolated('iso1_dup')),
      );
      pending.written(reservation, tabId: 'duplicate');

      // A window it opened, whose row the tab list sync wrote: no opener, no
      // container, and nothing has said its container yet.
      harness.engineRuns('window', 'iso1_dup');
      IsolatedTabMembership window({required bool settled}) => (
        tabId: 'window',
        contextId: 'iso1_dup',
        containerId: null,
        chosen: false,
        engineOpenerId: null,
        closed: false,
        closes: null,
        settled: settled,
      );
      tabs.add([window(settled: false)]);
      await pumpEventQueue();
      expect(harness.readSnapshot().knownIsolationContexts, ['iso1_dup']);

      // The duplicate closes before the rows the snapshots read show it.
      harness.engineCloses('duplicate');
      await (harness.db.delete(
        harness.db.tab,
      )..where((tab) => tab.id.equals('duplicate'))).go();
      harness.reportTabList();
      await pumpEventQueue();

      expect(native.holds.keys, [reservation.holdId]);
      expect(harness.readSnapshot().knownIsolationContexts, ['iso1_dup']);

      // The window's row settles: it decides the context, and the hold ends.
      tabs.add([window(settled: true)]);
      await pumpEventQueue();

      expect(native.holds, isEmpty);
      expect(pending.isOpening('iso1_dup'), isFalse);
      expect(harness.readSnapshot().knownIsolationContexts, ['iso1_dup']);
      expect(harness.readSnapshot().heldIsolationContexts, isEmpty);
    });

    test('a route whose inputs arrive together is waited for once', () async {
      // Each input's change is listened to. Reading the settings, derived
      // from their repository, from within the containers' listener
      // refreshes them there and then, which runs their own listener within
      // that read.
      for (final settingsFirst in [true, false]) {
        final reason = settingsFirst ? 'settings first' : 'containers first';
        final settings = StreamController<ProxyRoutingSettings>();
        final containers = StreamController<List<ContainerDataWithCount>>();
        final harness = await _harness(
          containers: [plain],
          containerRows: containers.stream,
          routingSettingsRows: settings.stream,
        );
        final replication = harness.container.read(
          proxySettingsReplicationProvider.notifier,
        );
        settings.add(ProxyRoutingSettings.withDefaults());
        containers.add([plain]);
        await harness.awaitSnapshot();

        const groupRoute = (proxy: profileId);
        final routed = replication.waitUntilContextRouted(
          'iso-new',
          container: proxied,
          groupRoute: groupRoute,
          timeout: const Duration(seconds: 1),
        );
        void route() => settings.add(
          ProxyRoutingSettings.withDefaults().copyWith(
            isolationContextRoutes: {'iso-new': profileId},
          ),
        );
        void proxy() => containers.add([proxied]);
        if (settingsFirst) {
          route();
          proxy();
        } else {
          proxy();
          route();
        }
        expect(await routed, isTrue, reason: reason);
        harness.container.dispose();
        await settings.close();
        await containers.close();
      }
    });

    test('routing the extension lost is installed again', () async {
      final harness = await _harness(
        containers: [proxied],
        readinessProbeInterval: const Duration(milliseconds: 20),
      );
      final applied = harness.containerProxy.applied;
      await harness.awaitSnapshot();
      while (applied.isEmpty) {
        await pumpEventQueue();
      }
      final installed = applied.single;

      harness.containerProxy.readiness = Completer<bool>()..complete(false);
      await harness.containerProxy.readinessAsked.future;
      while (applied.length < 2) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(applied, everyElement(same(installed)));
    });

    test('a replication disposed while its install is under way probes '
        'nothing after it', () async {
      final harness = await _harness(
        containers: [proxied],
        readinessProbeInterval: const Duration(milliseconds: 20),
      );
      final proxy = harness.containerProxy..hold = Completer<void>();
      await harness.awaitSnapshot();

      harness.container.dispose();
      proxy.hold!.complete();
      await pumpEventQueue();
      final asks = proxy.readinessAsks;
      final installs = proxy.applied.length;
      // Past a retry's delay too.
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      expect(proxy.readinessAsks, asks);
      expect(proxy.applied, hasLength(installs));
    });

    test("the extension's answer that it lost the routing, about a snapshot "
        'since replaced, neither reinstalls that one nor forgets the newer '
        'install', () async {
      final containers = StreamController<List<ContainerDataWithCount>>();
      addTearDown(containers.close);
      final harness = await _harness(
        containers: [plain],
        containerRows: containers.stream,
        readinessProbeInterval: const Duration(milliseconds: 20),
      );
      final replication = harness.container.read(
        proxySettingsReplicationProvider.notifier,
      );
      final applied = harness.containerProxy.applied;
      containers.add([plain]);
      await harness.awaitSnapshot();
      while (applied.isEmpty) {
        await pumpEventQueue();
      }
      expect(applied.last.relations['context-a'], isNot([profileId.encode()]));

      // The probe asks; the extension's answer is on its way.
      final answer = harness.containerProxy.readiness = Completer<bool>();
      await harness.containerProxy.readinessAsked.future;

      // Meanwhile a proxy is saved for the container, and installed.
      containers.add([proxied]);
      while (!const ListEquality<String>().equals(
        applied.last.relations['context-a'],
        [profileId.encode()],
      )) {
        await pumpEventQueue();
      }
      final newer = applied.last;
      final installs = applied.length;

      // Its answer, from before that install: it held nothing.
      answer.complete(false);
      // Several probes later.
      await Future<void>.delayed(const Duration(milliseconds: 150));

      expect(applied.skip(installs), everyElement(same(newer)));
      expect(applied.last.relations['context-a'], [profileId.encode()]);
      expect(
        replication.installedSatisfies((s) => identical(s, newer)),
        isTrue,
      );
    });

    test('waits for a proxy saved a moment ago to reach the routing', () async {
      final containers = StreamController<List<ContainerDataWithCount>>();
      addTearDown(containers.close);
      final harness = await _harness(
        containers: [proxied],
        containerRows: containers.stream,
      );
      final replication = harness.container.read(
        proxySettingsReplicationProvider.notifier,
      );
      // The proxy is saved, and read back by the tab being opened; the
      // containers stream still has the container as it was.
      containers.add([plain]);
      await harness.awaitSnapshot();
      await harness.container
          .read(pendingIsolationContextsProvider.notifier)
          .reserve(['iso-new'], 'container-1');
      expect(effectiveRelationFor(harness.readSnapshot(), 'iso-new'), isEmpty);

      // Both the installed and the computed snapshot say "no proxy" here.
      expect(
        await replication.waitUntilContextRouted(
          'iso-new',
          container: proxied,
          timeout: const Duration(milliseconds: 100),
        ),
        isFalse,
      );

      final routed = replication.waitUntilContextRouted(
        'iso-new',
        container: proxied,
        timeout: const Duration(seconds: 1),
      );
      containers.add([proxied]);
      expect(await routed, isTrue);
      expect(harness.containerProxy.applied.last.relations['iso-new'], [
        profileId.encode(),
      ]);
    });

    test(
      'waits for a global proxy switched a moment ago to be installed',
      () async {
        final settings = StreamController<ProxyRoutingSettings>();
        addTearDown(settings.close);
        final harness = await _harness(
          containers: [plain],
          routingSettingsRows: settings.stream,
        );
        final replication = harness.container.read(
          proxySettingsReplicationProvider.notifier,
        );
        // A global proxy from the start: with a direct general route the
        // context would have a direct entry of its own (D11).
        settings.add(
          ProxyRoutingSettings.withDefaults(
            regularTabsMode: ProxyRegularTabRoutingMode.all,
            regularTabsProxyConnectionId: const TorProxyConnectionId(),
          ),
        );
        await harness.awaitSnapshot();
        await harness.container
            .read(pendingIsolationContextsProvider.notifier)
            .reserve(['iso-new'], 'container-1');
        await pumpEventQueue();
        harness.containerProxy.hold = Completer<void>();

        // Switched; the push carrying it is not acknowledged yet.
        settings.add(
          ProxyRoutingSettings.withDefaults(
            regularTabsMode: ProxyRegularTabRoutingMode.all,
            regularTabsProxyConnectionId: profileId,
          ),
        );
        await pumpEventQueue();
        final computed = harness.readSnapshot();
        expect(computed.relations[generalContextId], [profileId.encode()]);
        // Neither snapshot has an entry of the context's own.
        expect(computed.relations['iso-new'], isNull);
        expect(
          harness.containerProxy.applied.last.relations['iso-new'],
          isNull,
        );

        expect(
          await replication.waitUntilContextRouted(
            'iso-new',
            container: plain,
            timeout: const Duration(milliseconds: 100),
          ),
          isFalse,
        );

        harness.containerProxy.hold!.complete();
        expect(
          await replication.waitUntilContextRouted(
            'iso-new',
            container: plain,
            timeout: const Duration(seconds: 1),
          ),
          isTrue,
        );
      },
    );

    test(
      "reused from a tab in another container takes the new container's route",
      () async {
        final other = _container(id: 'container-0', contextId: 'context-o');
        final harness = await _harness(
          containers: [other, proxied],
          // The parent's row, in a container without a proxy.
          isolationContexts: const {
            'iso-parent': {'container-0'},
          },
        );
        final replication = harness.container.read(
          proxySettingsReplicationProvider.notifier,
        );
        expect(
          effectiveRelationFor(await harness.awaitSnapshot(), 'iso-parent'),
          isEmpty,
        );

        await harness.container
            .read(pendingIsolationContextsProvider.notifier)
            .reserve(['iso-parent'], 'container-1');

        expect(harness.readSnapshot().relations['iso-parent'], [
          profileId.encode(),
        ]);
        expect(
          await replication.waitUntilContextRouted(
            'iso-parent',
            container: proxied,
            timeout: const Duration(seconds: 1),
          ),
          isTrue,
        );
        expect(harness.containerProxy.applied.last.relations['iso-parent'], [
          profileId.encode(),
        ]);
      },
    );
  });

  // Track B: a notification window is filed by the decision its click's
  // approval carries, at its own creation, and a popup is an ordinary child.
  group('a notification window and its popups', () {
    const profileId = SingboxProxyConnectionId('profile-1');
    // Excluded from history, so the popup's first visit has to stay out.
    final proxied = _container(
      id: 'container-1',
      contextId: 'context-a',
      proxyConnectionId: profileId,
      excludeFromHistory: true,
    );
    final other = _container(id: 'container-2', contextId: 'context-b');

    test(
      "a popup whose event comes while its window is being filed waits "
      "for the window's row and takes its container (D5); from before "
      "either row, the installed routing gives the storage its click's "
      'route, and history comes from the rows once they are there (I3)',
      () async {
        // Holds back, once set, the window's look at its click's container.
        final reads = HeldWrites(
          (_) => false,
          reads: (sql, args) =>
              sql.contains('FROM "container"') &&
              args.length == 1 &&
              args.single == 'container-1',
        );
        final db = TabDatabase(
          NativeDatabase.memory(
            setup: (database) {
              registerLexorankFunctions(database);
              registerUrlFunctions(database);
            },
          ).interceptWith(reads),
        );
        addTearDown(db.close);
        final native = FakeIsolationHoldsService();
        final harness = await _harness(
          containers: [proxied, other],
          seedContainers: true,
          isolationContextsFromRows: true,
          isolationHolds: native,
          database: db,
        );
        await harness.awaitSnapshot();
        final pending = harness.container.read(
          pendingIsolationContextsProvider.notifier,
        );
        final click = await pending.reserveClick('iso1_w', 'container-1');
        pending.awaitClickWindow(click, const Duration(minutes: 1));
        await pumpEventQueue();
        // Before the worker opens anything: the hold's route is installed.
        expect(harness.containerProxy.applied.last.relations['iso1_w'], [
          profileId.encode(),
        ]);

        // The worker's window, and at once a popup its page opens: native
        // adds both, the window recorded on the click's hold first.
        harness.engineRuns('window', 'iso1_w');
        native.recordTab(click.holdId, 'window');
        harness.engineRuns('popup', 'iso1_w');
        final tabs = harness.container.read(tabRepositoryProvider.notifier);
        final paused = reads.held = Completer<void>();
        final window = tabs.handleTabAdded(
          'window',
          contextId: 'iso1_w',
          notificationWindow: NotificationWindowFiling(
            ownerContainerId: 'container-1',
            holdId: click.holdId,
          ),
        );
        while (reads.heldBack == 0) {
          await pumpEventQueue();
        }
        final popup = tabs.handleTabAdded(
          'popup',
          openerId: 'window',
          contextId: 'iso1_w',
        );
        await pumpEventQueue();

        // Neither has a row: the popup's first request goes by what is
        // installed, which routes the storage, not a row, by the hold; its
        // first visit by the mark native carried over from the window, which
        // no history snapshot retires while it lists neither as known
        // (`HistoryDelegateBindingMiddleware.inheritExclusion`).
        expect(
          await harness.db.tabDao.getExistingTabIds(['window', 'popup']).get(),
          isEmpty,
        );
        Future<Map<String, HistoryExclusionTabsResult>> historyRows() async => {
          for (final row
              in await harness.db.tabDao.historyExclusionTabs().get())
            row.tabId: row,
        };
        expect((await historyRows()).keys, isNot(contains('popup')));
        expect(
          isContextKnown(harness.containerProxy.applied.last, 'iso1_w'),
          isTrue,
        );
        expect(harness.containerProxy.applied.last.relations['iso1_w'], [
          profileId.encode(),
        ]);

        reads.held = null;
        paused.complete();
        await window;
        await popup;

        for (final id in ['window', 'popup']) {
          expect(
            await harness.db.tabDao.getTabContainerId(id).getSingleOrNull(),
            'container-1',
            reason: id,
          );
        }
        // Once known, known as excluded: never known and recorded.
        final history = await historyRows();
        for (final id in ['window', 'popup']) {
          expect(history[id]?.containerId, 'container-1', reason: id);
          expect(history[id]?.settled, isTrue, reason: id);
          expect(history[id]?.excluded, isNot(0), reason: id);
        }

        // Their tab modes arrive: the rows carry the storage, and the click's
        // hold ends (I4) without the route ever having moved.
        await _tabModeArrives(db, 'window', 'iso1_w');
        await _tabModeArrives(db, 'popup', 'iso1_w');
        harness.reportTabList();
        await pumpEventQueue();
        expect(native.holds.keys, isNot(contains(click.holdId)));
        expect(harness.isolationOf('iso1_w'), {'container-1'});
        for (final snapshot in harness.containerProxy.applied) {
          if (snapshot.knownIsolationContexts.contains('iso1_w')) {
            expect(snapshot.relations['iso1_w'], [profileId.encode()]);
          }
        }
      },
    );

    // The storage's other tab in container-1 is the D11 limitation (a move
    // between the click and the window, deferred by revision 5): the
    // carried decision is not second-guessed.
    test('a window whose click named no container is filed in none, and its '
        "popup with it, whatever the storage's other tabs say", () async {
      final harness = await _harness(
        containers: [proxied, other],
        seedContainers: true,
        isolationContextsFromRows: true,
      );
      await harness.db.tabDao.insertTab(
        'sibling',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: const Value('container-1'),
        tabMode: Value(TabMode.isolated('iso1_u')),
      );
      await harness.awaitSnapshot();
      final tabs = harness.container.read(tabRepositoryProvider.notifier);
      harness
        ..engineRuns('window', 'iso1_u')
        ..engineRuns('popup', 'iso1_u');

      final window = tabs.handleTabAdded(
        'window',
        contextId: 'iso1_u',
        notificationWindow: NotificationWindowFiling(
          ownerContainerId: null,
          holdId: null,
        ),
      );
      final popup = tabs.handleTabAdded(
        'popup',
        openerId: 'window',
        contextId: 'iso1_u',
      );
      await window;
      await popup;

      for (final id in ['window', 'popup']) {
        expect(
          await harness.db.tabDao.getTabContainerId(id).getSingleOrNull(),
          isNull,
          reason: id,
        );
      }
    });
  });

  // I3, I5, scoped to what goes through Dart: while one input of the routing
  // has not been read, nothing this run installs routes a context less
  // protectively than the input will say, and the check that authorizes an
  // open or launch (`waitUntilContextRouted`, `installedSatisfies`) does not
  // take the snapshot the extension still holds from the previous app half
  // for this run's: it fails closed until this run's own push. That snapshot
  // is the worst case here: it knows the context, on the general direct
  // route, while the input will put it in the proxied container.
  //
  // Not covered, and not claimed: the requests of a session that is already
  // running. They go by whatever the extension holds, this stale snapshot
  // included, until the next push is acknowledged; no request is sent here.
  // See "I5 at the request level" in plans/BOOKMARK_BRANCH_RECOVERY_LOG.md.
  group('what is installed while an input of the routing is unread', () {
    const profileId = SingboxProxyConnectionId('profile-1');
    final proxied = _container(
      id: 'container-1',
      contextId: 'context-a',
      proxyConnectionId: profileId,
    );

    ContainerRoutingSnapshot staleDirect(String contextId) =>
        ContainerRoutingSnapshot(
          proxies: const [],
          relations: const {'general': []},
          directScopes: const {},
          siteAssignments: const {},
          strictContexts: const {},
          knownIsolationContexts: [contextId],
        );

    /// What this run installed: every snapshot after the one the extension
    /// held before it.
    List<ContainerRoutingSnapshot> installedByThisRun(_Harness harness) =>
        harness.containerProxy.applied.skip(1).toList();

    /// None of this run's snapshots routes [contextId] otherwise than the
    /// profile; with [named], at least one names it.
    void expectNeverRoutedOtherwise(
      _Harness harness,
      String contextId, {
      bool named = false,
    }) {
      var naming = 0;
      for (final snapshot in installedByThisRun(harness)) {
        if (!isContextKnown(snapshot, contextId)) continue;
        naming++;
        expect(effectiveRelationFor(snapshot, contextId), [
          profileId.encode(),
        ], reason: 'installed snapshot naming $contextId');
      }
      if (named) expect(naming, isPositive, reason: 'never named $contextId');
    }

    /// While the input is unread: nothing of this run names [contextId]
    /// wrongly, and the route check refuses rather than accept the stale
    /// snapshot.
    Future<void> expectFailsClosed(_Harness harness, String contextId) async {
      expectNeverRoutedOtherwise(harness, contextId);
      final replication = harness.container.read(
        proxySettingsReplicationProvider.notifier,
      );
      expect(
        replication.installedSatisfies(
          (snapshot) => isContextKnown(snapshot, contextId),
        ),
        isFalse,
        reason: "the previous half's snapshot is not this run's",
      );
      expect(
        await replication.waitUntilContextRouted(
          contextId,
          container: proxied,
          timeout: const Duration(milliseconds: 200),
        ),
        isFalse,
      );
    }

    /// Once the input is read: routed through the profile, and the check
    /// passes.
    Future<void> expectRouted(_Harness harness, String contextId) async {
      expect(
        effectiveRelationFor(harness.containerProxy.applied.last, contextId),
        [profileId.encode()],
      );
      expectNeverRoutedOtherwise(harness, contextId, named: true);
      expect(
        await harness.container
            .read(proxySettingsReplicationProvider.notifier)
            .waitUntilContextRouted(
              contextId,
              container: proxied,
              timeout: const Duration(seconds: 1),
            ),
        isTrue,
      );
    }

    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await pumpEventQueue();
      }
    }

    test('the tab rows', () async {
      final rows = StreamController<List<IsolatedTabMembership>>();
      addTearDown(rows.close);
      final harness = await _harness(
        containers: [proxied],
        seedContainers: true,
        isolatedTabRows: rows.stream,
        installedBefore: staleDirect('iso1_a'),
      );
      await settle();
      await expectFailsClosed(harness, 'iso1_a');

      rows.add(
        _tabsCarrying({
          'iso1_a': {'container-1'},
        }),
      );
      await settle();
      await expectRouted(harness, 'iso1_a');
    });

    test("native's holds", () async {
      // An earlier Dart run held the context for a window with no row.
      final native = FakeIsolationHoldsService()
        ..seed(
          IsolationHold(
            holdId: 'open:earlier',
            contextId: 'iso1_h',
            containerId: 'container-1',
            lifetime: IsolationHoldLifetime.open,
            tabId: 'window',
          ),
        )
        ..bindGate = Completer<void>();
      final harness = await _harness(
        containers: [proxied],
        seedContainers: true,
        isolationContextsFromRows: true,
        isolationHolds: native,
        installedBefore: staleDirect('iso1_h'),
      );
      harness.engineRuns('window', 'iso1_h');
      await settle();
      await expectFailsClosed(harness, 'iso1_h');

      native.bindGate!.complete();
      await settle();
      await expectRouted(harness, 'iso1_h');
    });

    test('the containers that own the contexts', () async {
      final containers = StreamController<List<ContainerDataWithCount>>();
      addTearDown(containers.close);
      final harness = await _harness(
        containers: [proxied],
        containerRows: containers.stream,
        isolationContexts: const {
          'iso1_a': {'container-1'},
        },
        installedBefore: staleDirect('iso1_a'),
      );
      await settle();
      await expectFailsClosed(harness, 'iso1_a');

      containers.add([proxied]);
      await settle();
      await expectRouted(harness, 'iso1_a');
    });
  });
}

/// Short, so a native call that never answers fails the test quickly.
const _isolationHoldsTimeouts = (
  load: Duration(milliseconds: 200),
  reply: Duration(milliseconds: 100),
);

class _Harness {
  final ProviderContainer container;
  final _FakeProxyPrefBaseline baseline;
  final _FakeContainerProxyRepository containerProxy;
  final TabDatabase db;

  /// The tabs the engine has open, as native would answer.
  final Set<String> engineTabIds;

  /// The contexts of those tabs, as native would answer.
  final Map<String, String> engineTabContexts;

  _Harness(
    this.container,
    this.baseline,
    this.containerProxy,
    this.db,
    this.engineTabIds,
    this.engineTabContexts,
  );

  /// The containers both routing snapshots take [contextId] in: those of its
  /// tabs' rows and those the opens being held stand for
  /// ([withPendingIsolationContexts]); null for none, the general route.
  Set<String>? isolationOf(String contextId) => withPendingIsolationContexts(
    container.read(isolatedContextContainerMapProvider).value ?? const {},
    container.read(pendingIsolationContextsProvider),
  )[contextId];

  /// The engine runs tab [id] in [contextId].
  void engineRuns(String id, String contextId) {
    engineTabIds.add(id);
    engineTabContexts[id] = contextId;
  }

  /// The engine closed tab [id].
  void engineCloses(String id) {
    engineTabIds.remove(id);
    engineTabContexts.remove(id);
  }

  /// The engine's tab list changes, as its event reports it.
  void reportTabList() =>
      (container.read(tabListProvider.notifier) as _FakeTabList).report(
        engineTabIds.toList(),
      );

  /// A row for tab [id] that says nothing of its context or container, for
  /// what only asks whether the row exists.
  Future<void> writeTabRow(String id) => db.tabDao.insertTab(
    id,
    source: TabSource.manual,
    parentId: const Value(null),
  );

  ContainerRoutingSnapshot readSnapshot() {
    final snapshot = container.read(containerRoutingSnapshotProvider);
    expect(snapshot, isNotNull, reason: 'expected a routing snapshot');
    return snapshot!;
  }

  Future<ContainerRoutingSnapshot> awaitSnapshot() async {
    await pumpEventQueue();
    return readSnapshot();
  }
}

Future<_Harness> _harness({
  required List<ContainerDataWithCount> containers,
  ProxyRoutingSettings? routingSettings,
  Map<String, Set<String>> isolationContexts = const {},

  /// The isolation contexts tab rows carry, as they change; else
  /// [isolationContexts], once.
  Stream<Map<String, Set<String>>>? isolationContextRows,

  /// Reads the isolation contexts from the tab rows written to the database,
  /// as the app does, instead of [isolationContextRows] or
  /// [isolationContexts].
  bool isolationContextsFromRows = false,

  /// Relays those rows to the routing snapshots, which can then lag behind
  /// the database ([_LaggingRows]).
  Stream<List<IsolatedTabMembership>> Function(
    Stream<List<IsolatedTabMembership>> rows,
  )?
  relayRows,

  /// The isolated tabs' rows as the routing snapshots read them, as they
  /// change; instead of [isolationContextRows] or [isolationContexts].
  Stream<List<IsolatedTabMembership>>? isolatedTabRows,
  bool seedIsolatedTabs = false,

  /// Writes [containers] to the database without tabs, for what is read from
  /// there rather than from the overridden stream (strict-mode rules).
  bool seedContainers = false,

  /// The strict-mode rules, as they change; else read from the database.
  Stream<Map<String, List<String>>>? strictContextRows,

  /// The containers, as they change; else [containers], once.
  Stream<List<ContainerDataWithCount>>? containerRows,

  /// The routing settings, as they change; else [routingSettings], once.
  Stream<ProxyRoutingSettings>? routingSettingsRows,

  /// Stores a duplicate's group route as the routing settings repository
  /// does, into [routingSettingsRows]; else that writes to its database.
  Future<({ProxyConnectionId? proxy})?> Function(String from, String to)?
  copyIsolationContextRoute,

  /// Drops a group route as the routing settings repository does, from
  /// [routingSettingsRows]; else that writes to its database.
  Future<void> Function(String contextId)? clearIsolationContextRoute,
  bool withholdSiteAssignments = false,

  /// For each frozen container, the contexts its freeze holds.
  Map<String, List<String>> frozenHolding = const {},
  bool autostartSettled = false,
  Set<String> autostartPending = const {},

  /// Whether the launch-demand read has landed. Defaults to "it has", so every
  /// test that is about autostart's window keeps describing only that window.
  bool demandSettled = true,
  Set<String> demandPending = const {},
  Set<String> startingSingboxIds = const {},
  TorStatus? torStatus,
  _FakeSingboxRuntimeRepository? runtimeRepository,

  /// How `main.dart` starts the service.
  ///
  /// A bare `read` creates the notifier and gives it no listener, which in
  /// Riverpod 3 leaves it — and transitively everything it watches —
  /// permanently inactive and never flushed. Defaults to the correct
  /// `listen`; the regression test below is the one case that uses `read`.
  bool activateWithReadOnly = false,

  /// The persisted state, kept across "Dart runs" of one test.
  Storage<String, String>? storage,

  /// The native process this run talks to.
  String processToken = 'process-1',

  /// What the extension already holds when this run starts: the previous app
  /// half's routing, as native left it.
  ContainerRoutingSnapshot? installedBefore,

  /// Native's isolation holds, kept across "Dart runs" of one test as
  /// Gecko's process keeps them.
  FakeIsolationHoldsService? isolationHolds,

  /// The tab database, kept across "Dart runs" of one test as the app's file
  /// is; closed by the test.
  TabDatabase? database,

  /// Holds each of native's answers about the tabs that run in a context, as
  /// the engine ran them when it was asked, until what this gives at that
  /// moment completes.
  Future<void> Function()? engineAnswers,

  /// Holds each of native's answers about which tabs the engine has, as it
  /// had them when it was asked, until what this gives at that moment
  /// completes.
  Future<void> Function()? engineListAnswers,

  /// How often the extension is asked whether it still holds the routing;
  /// else as in the app.
  Duration? readinessProbeInterval,
}) async {
  final db =
      database ??
      TabDatabase(
        NativeDatabase.memory(
          setup: (database) {
            registerLexorankFunctions(database);
            registerUrlFunctions(database);
          },
        ),
      );

  if (seedContainers) {
    for (final container in containers) {
      await db.containerDao.addContainer(container);
    }
  }

  if (seedIsolatedTabs) {
    for (final container in containers) {
      await db.containerDao.addContainer(container);
      await db.tabDao.insertTab(
        'tab-${container.id}',
        source: TabSource.manual,
        parentId: const Value(null),
        containerId: Value(container.id),
        tabMode: Value(TabMode.isolated('isolation-a')),
      );
    }
  }

  final baseline = _FakeProxyPrefBaseline();
  final containerProxy = _FakeContainerProxyRepository()
    ..events = baseline.events;
  if (installedBefore != null) containerProxy.applied.add(installedBefore);
  final engineTabIds = <String>{};
  final engineTabContexts = <String, String>{};

  final holds = isolationHolds ?? FakeIsolationHoldsService();
  final providerContainer = ProviderContainer(
    overrides: [
      tabDatabaseProvider.overrideWith((ref) => db),
      riverpodDatabaseStorageProvider.overrideWith(
        (ref) => storage ?? Storage.inMemory(),
      ),
      nativeProcessTokenProvider.overrideWithValue(() async => processToken),
      geckoIsolationHoldsServiceProvider.overrideWithValue(holds),
      appHalfEpochProvider.overrideWith((ref) => holds.appHalfEpoch()),
      isolationHoldsTimeoutsProvider.overrideWithValue(_isolationHoldsTimeouts),
      if (readinessProbeInterval != null)
        proxyReadinessProbeIntervalProvider.overrideWithValue(
          readinessProbeInterval,
        ),
      // Only its own methods are used; its build talks to native.
      tabRepositoryProvider.overrideWith(_TestTabRepository.new),
      containerMembershipGateProvider.overrideWith(
        () => _OpenGate(frozenHolding),
      ),
      appLinkPolicyReplicationProvider.overrideWith(
        _CoveredAppLinkPolicyReplication.new,
      ),
      engineTabIdsProvider.overrideWithValue(() async {
        final ids = engineTabIds.toList();
        await engineListAnswers?.call();
        return ids;
      }),
      engineTabIdsInContextProvider.overrideWithValue((contextId) async {
        final running = [
          for (final id in engineTabIds)
            if (engineTabContexts[id] == contextId) id,
        ];
        await engineAnswers?.call();
        return running;
      }),
      tabListProvider.overrideWith(_FakeTabList.new),
      // Strict mode follows its visibility switches; everything is shown.
      generalSettingsWithDefaultsProvider.overrideWithValue(
        GeneralSettings.withDefaults(),
      ),
      containerProxyRepositoryProvider.overrideWith(() => containerProxy),
      containerRepositoryProvider.overrideWith(
        () => _FakeContainerRepository(containers),
      ),
      torProxyServiceProvider.overrideWith(
        () => _FakeTorProxyService(torStatus),
      ),
      proxyAutostartServiceProvider.overrideWith(
        () => _FakeProxyAutostartService(
          settled: autostartSettled,
          pending: autostartPending,
        ),
      ),
      proxyDemandServiceProvider.overrideWith(
        () => _FakeProxyDemandService(
          settled: demandSettled,
          pending: demandPending,
        ),
      ),
      singboxProxyStartingConnectionsProvider.overrideWith(
        () => _FakeSingboxStartingConnections(startingSingboxIds),
      ),
      proxyPrefBaselineProvider.overrideWith(() => baseline),
      singboxProxyProfilesRepositoryProvider.overrideWith(
        _FakeProfilesRepository.new,
      ),
      singboxProxyRuntimeRepositoryProvider.overrideWith(
        () => runtimeRepository ?? _FakeSingboxRuntimeRepository(null),
      ),
      proxyRoutingSettingsRepositoryProvider.overrideWith(
        () => _FakeProxyRoutingSettingsRepository(
          routingSettingsRows ??
              Stream.value(
                routingSettings ?? ProxyRoutingSettings.withDefaults(),
              ),
          copyRoute: copyIsolationContextRoute,
          clearRoute: clearIsolationContextRoute,
        ),
      ),
      // Derived from the repository, as in the app, when that changes.
      if (routingSettingsRows == null)
        proxyRoutingSettingsWithDefaultsProvider.overrideWith(
          (ref) => routingSettings ?? ProxyRoutingSettings.withDefaults(),
        ),
      watchContainersWithCountProvider.overrideWith(
        (ref) => containerRows ?? Stream.value(containers),
      ),
      watchAllAssignedSitesProvider.overrideWith(
        (ref) => withholdSiteAssignments
            ? const Stream<List<SiteAssignment>>.empty()
            : Stream.value(const <SiteAssignment>[]),
      ),
      if (isolationContextsFromRows && relayRows != null)
        watchIsolatedTabMembershipsProvider.overrideWith(
          (ref) => relayRows(
            db.tabDao.isolatedMemberships().watch().distinct(
              const ListEquality<IsolatedTabMembership>().equals,
            ),
          ),
        ),
      if (!isolationContextsFromRows)
        watchIsolatedTabMembershipsProvider.overrideWith(
          (ref) =>
              isolatedTabRows ??
              (isolationContextRows ?? Stream.value(isolationContexts)).map(
                _tabsCarrying,
              ),
        ),
      if (strictContextRows != null)
        watchStrictContextAssignmentsProvider.overrideWith(
          (ref) => strictContextRows,
        ),
    ],
  );

  addTearDown(() async {
    providerContainer.dispose();
    if (database == null) await db.close();
  });

  if (activateWithReadOnly) {
    providerContainer.read(proxySettingsReplicationProvider);
  } else {
    final subscription = providerContainer.listen<void>(
      proxySettingsReplicationProvider,
      (previous, next) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);
  }

  return _Harness(
    providerContainer,
    baseline,
    containerProxy,
    db,
    engineTabIds,
    engineTabContexts,
  );
}

/// The tab list sync writes the tab mode of [tabId] as the engine reports it,
/// isolated in [contextId] (`TabDao.syncTabs`).
Future<void> _tabModeArrives(TabDatabase db, String tabId, String contextId) {
  final tabMode = TabMode.isolated(contextId);
  return (db.update(db.tab)..where((tab) => tab.id.equals(tabId))).write(
    TabCompanion(
      tabMode: Value(tabMode.toDbValue()),
      isolationContextId: Value(tabMode.isolationContextId),
    ),
  );
}

/// Relays the rows the routing snapshots read ([_harness]'s `relayRows`),
/// holding them back from the first one [holdsBack] matches until [catchUp]:
/// a stream that lags behind the database.
final class _LaggingRows {
  _LaggingRows(this.holdsBack);

  final bool Function(List<IsolatedTabMembership> rows) holdsBack;
  final _relayed = StreamController<List<IsolatedTabMembership>>();
  List<IsolatedTabMembership>? _held;
  var _lagging = false;
  var _caughtUp = false;

  Stream<List<IsolatedTabMembership>> relay(
    Stream<List<IsolatedTabMembership>> rows,
  ) {
    StreamSubscription<List<IsolatedTabMembership>>? source;
    _relayed
      ..onListen = () {
        source = rows.listen((value) {
          if (_lagging || (!_caughtUp && holdsBack(value))) {
            _lagging = true;
            _held = value;
          } else {
            _relayed.add(value);
          }
        }, onError: _relayed.addError);
      }
      ..onCancel = () => source?.cancel();
    return _relayed.stream;
  }

  /// Relays the rows held back, and every later one as it comes.
  void catchUp() {
    _caughtUp = true;
    _lagging = false;
    if (_held case final held?) _relayed.add(held);
    _held = null;
  }
}

/// One tab for each pair of [isolationContexts], none of them an open's: what
/// gives a routing snapshot those containers for each context.
List<IsolatedTabMembership> _tabsCarrying(
  Map<String, Set<String>> isolationContexts,
) => [
  for (final MapEntry(key: contextId, value: containerIds)
      in isolationContexts.entries)
    for (final containerId in containerIds)
      (
        tabId: 'row:$contextId:$containerId',
        contextId: contextId,
        containerId: containerId,
        chosen: false,
        engineOpenerId: null,
        closed: false,
        closes: null,
        settled: true,
      ),
];

ContainerDataWithCount _container({
  required String id,
  required String contextId,
  ProxyConnectionId? proxyConnectionId,
  bool bypassGlobalProxy = false,
  bool strictMode = false,
  bool excludeFromHistory = false,
}) {
  return ContainerDataWithCount(
    id: id,
    name: 'Container',
    color: const Color(0xFF336699),
    orderKey: 'a',
    metadata: ContainerMetadata.withDefaults(
      contextualIdentity: contextId,
      proxyConnectionId: proxyConnectionId,
      bypassGlobalProxy: bypassGlobalProxy,
      strictMode: strictMode,
      excludeFromHistory: excludeFromHistory,
    ),
    tabCount: 0,
  );
}

class _FakeTabList extends TabList {
  @override
  EquatableValue<List<String>> build() => EquatableValue(const []);

  void report(List<String> tabIds) => state = EquatableValue(tabIds);
}

class _FakeContainerProxyRepository extends ContainerProxyRepository {
  final applied = <ContainerRoutingSnapshot>[];
  List<String>? events;

  /// Holds every push open until completed, as an extension that has not
  /// acknowledged yet.
  Completer<void>? hold;

  @override
  Future<void> applySnapshot(ContainerRoutingSnapshot snapshot) async {
    await hold?.future;
    applied.add(snapshot);
    events?.add('snapshot');
  }

  /// The next readiness answer, held until completed; later ones say
  /// whether a snapshot was acknowledged.
  Completer<bool>? readiness;

  /// Completes once the extension is asked for [readiness].
  final readinessAsked = Completer<void>();

  /// How often the extension was asked whether it holds the routing.
  int readinessAsks = 0;

  @override
  Future<bool> isRoutingReady() async {
    readinessAsks++;
    final answer = readiness;
    if (answer == null) return applied.isNotEmpty;
    readiness = null;
    readinessAsked.complete();
    return await answer.future;
  }

  /// One generation per acknowledged push, as the real repository counts.
  @override
  int? appliedGeneration() => applied.isEmpty ? null : applied.length;

  @override
  void build() {}
}

class _TestTabRepository extends TabRepository {
  @override
  void build() {}
}

/// Lets every change through: the gate has its own tests, and reads native's
/// freeze registry.
class _OpenGate extends ContainerMembershipGate {
  _OpenGate([this.holding = const {}]);

  /// For each frozen container, the contexts its freeze holds.
  final Map<String, List<String>> holding;

  @override
  void build() {}

  @override
  bool isFrozen(String? containerId) => holding.containsKey(containerId);

  @override
  List<String> contextsHolding(String containerId) =>
      holding[containerId] ?? const [];

  @override
  Future<void> refresh() async {}

  @override
  Future<T> whileChanging<T>(
    Iterable<String?> containerIds,
    Future<T> Function() change, {
    String? openedTabId,
    ContainerChange kind = ContainerChange.addition,
    bool refusedWhileClearing = false,
    Iterable<String?> contextIds = const [],
  }) => change();
}

/// App-link protection is covered by its own tests.
class _CoveredAppLinkPolicyReplication extends AppLinkPolicyReplication {
  @override
  void build() {}

  @override
  Future<bool> waitUntilContextCovered(
    String contextId, {
    required Duration timeout,
  }) async => true;
}

class _FakeContainerRepository extends ContainerRepository {
  final List<ContainerDataWithCount> containers;

  _FakeContainerRepository(this.containers);

  @override
  Future<List<ContainerDataWithCount>> getAllContainersWithCount() async {
    return containers;
  }

  @override
  void build() {}
}

/// Stands in for the startup autostart sequence, which in production decides
/// whether an endpoint-less relation is still waiting for its backend.
class _FakeProxyAutostartService extends ProxyAutostartService {
  _FakeProxyAutostartService({required this.settled, this.pending = const {}});

  final bool settled;

  /// What autostart still intends to bring up once [settled] says its lookups
  /// have landed.
  final Set<String> pending;

  @override
  Set<String>? build() => settled ? pending : null;
}

class _FakeProxyDemandService extends ProxyDemandService {
  _FakeProxyDemandService({required this.settled, this.pending = const {}});

  final bool settled;

  /// Connections a waiting Custom Tab or PWA launch has asked to be started.
  final Set<String> pending;

  @override
  Set<String>? build() => settled ? pending : null;
}

class _FakeTorProxyService extends TorProxyService {
  _FakeTorProxyService([this._status]);

  final TorStatus? _status;

  @override
  Stream<TorStatus> build() async* {
    // Mirror production: the real TorProxyService seeds the provider with the
    // current status so downstream `selectAsync` paths don't stay in
    // AsyncLoading forever. Tor is stopped unless a test says otherwise.
    yield _status ?? TorStatus(isRunning: false, bootstrapProgress: 0);
  }
}

class _FakeSingboxStartingConnections extends SingboxProxyStartingConnections {
  _FakeSingboxStartingConnections(this._starting);

  final Set<String> _starting;

  @override
  Set<String> build() => _starting;
}

class _FakeSingboxRuntimeRepository extends SingboxProxyRuntimeRepository {
  _FakeSingboxRuntimeRepository(this._initial);

  final SingboxProxyRuntimeState? _initial;

  void emit(SingboxProxyRuntimeState next) => state = AsyncData(next);

  @override
  Future<SingboxProxyRuntimeState> build() async {
    return _initial ??
        SingboxProxyRuntimeState(
          status: SingboxProxyRuntimeStatus.stopped,
          endpoints: const [],
        );
  }
}

class _FakeProxyPrefBaseline extends ProxyPrefBaseline {
  /// Every setRequired call, interleaved with snapshot installs via
  /// [_FakeContainerProxyRepository.events] so ordering can be asserted.
  final events = <String>[];

  @override
  Future<void> setRequired({required bool required}) async {
    events.add(required ? 'baseline:on' : 'baseline:off');
  }

  @override
  void build() {}
}

class _FakeProfilesRepository extends SingboxProxyProfilesRepository {
  @override
  Stream<List<ProxyProfile>> build() => Stream.value(const []);
}

class _FakeProxyRoutingSettingsRepository
    extends ProxyRoutingSettingsRepository {
  _FakeProxyRoutingSettingsRepository(
    this._settings, {
    this.copyRoute,
    this.clearRoute,
  });

  final Stream<ProxyRoutingSettings> _settings;

  /// [copyIsolationContextRoute], when given.
  final Future<({ProxyConnectionId? proxy})?> Function(String from, String to)?
  copyRoute;

  /// [clearIsolationContextRoute], when given.
  final Future<void> Function(String contextId)? clearRoute;

  @override
  Future<void> clearIsolationContextRoute(String isolationContextId) =>
      clearRoute?.call(isolationContextId) ??
      super.clearIsolationContextRoute(isolationContextId);

  @override
  Stream<ProxyRoutingSettings> build() => _settings;

  @override
  Future<({ProxyConnectionId? proxy})?> copyIsolationContextRoute(
    String from,
    String to,
  ) => copyRoute?.call(from, to) ?? super.copyIsolationContextRoute(from, to);
}

/// [storage], answering reads only once [loaded] completes, as the database
/// does when nothing preloaded it.
final class _SlowStorage extends Storage<String, String> {
  final Storage<String, String> storage;
  final Future<void> loaded;

  _SlowStorage(this.storage, this.loaded);

  @override
  void deleteOutOfDate() {}

  @override
  Future<PersistedData<String>?> read(String key) async {
    await loaded;
    return await storage.read(key);
  }

  @override
  Future<void> write(String key, String value, StorageOptions options) async {
    await storage.write(key, value, options);
  }

  @override
  Future<void> delete(String key) async {
    await storage.delete(key);
  }
}

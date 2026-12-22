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
import 'package:flutter_singbox_proxy/flutter_singbox_proxy.dart';
import 'package:riverpod/riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:synchronized/synchronized.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/domain/feature_policy/feature_policy.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/decided_isolation_contexts.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/isolation_holds.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/isolation_membership.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/pending_isolation_contexts.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/storage_owners.dart';
import 'package:weblibre/features/proxy/data/models/singbox_proxy_profile.dart';
import 'package:weblibre/features/proxy/data/proxy_connection.dart';
import 'package:weblibre/features/proxy/domain/repositories/container_proxy.dart';
import 'package:weblibre/features/proxy/domain/repositories/singbox_proxy_profiles.dart';
import 'package:weblibre/features/proxy/domain/repositories/singbox_proxy_runtime.dart';
import 'package:weblibre/features/proxy/domain/services/container_routing_snapshot.dart';
import 'package:weblibre/features/proxy/domain/services/proxy_pref_baseline.dart';
import 'package:weblibre/features/proxy/domain/services/proxy_start_expectation.dart';
import 'package:weblibre/features/tor/domain/extensions/tor_status_x.dart';
import 'package:weblibre/features/tor/domain/services/tor_proxy.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/proxy_routing_settings.dart';

part 'proxy_settings_replication.g.dart';

/// How long to wait before retrying a snapshot that failed to install.
const _retryDelay = Duration(seconds: 1);

/// How often to re-check that the extension still holds the snapshot this
/// notifier believes it installed, as one keepAlive instance so tests can
/// replace it.
///
/// Everything else here is edge-driven: a snapshot is pushed when its inputs
/// change. The extension can lose one without any input changing — its
/// background script restarts and the native replay fails, or its
/// acknowledgement never arrives — and an extension with no snapshot blocks
/// every request. Without a probe that state persists until the user happens to
/// change a container setting, or restarts the app.
@Riverpod(keepAlive: true)
Duration proxyReadinessProbeInterval(Ref ref) => const Duration(seconds: 30);

/// The routing state to install, or null while the inputs that decide it are
/// still loading.
///
/// Waiting is what keeps startup fail-closed. Every routing input defaults to
/// empty while its stream loads, and an empty routing state reads as "every
/// container connects directly" — pushing that would tell the extension to
/// unproxy the very containers it is meant to protect, for as long as it takes
/// the databases to answer. Until then no snapshot exists, the extension holds
/// none, and it blocks rather than guesses.
///
/// Proxy *endpoints* are deliberately not waited on. A relation whose backend
/// is not running yet stays in the snapshot with no matching endpoint, which
/// the extension blocks — so a slow Tor bootstrap costs the containers that use
/// Tor their connectivity, not the whole browser its routing. What the snapshot
/// does carry is whether such an endpoint is still *coming*
/// ([ProxyStartExpectation]), which is the difference between blocking a
/// container and holding its requests for the second it takes its backend to
/// finish starting.
///
/// Waiting forever is a different matter: see [containerRoutingInputProviders].
@Riverpod(keepAlive: true)
ContainerRoutingSnapshot? containerRoutingSnapshot(Ref ref) {
  // The `...WithDefaults` view substitutes defaults while the row loads, which
  // resolves to "no global proxy" — the exact misconfiguration this guards.
  final routingSettings = ref.watch(proxyRoutingSettingsRepositoryProvider);
  final containers = ref.watch(watchContainersWithCountProvider);
  final isolationContexts = ref.watch(isolatedContextContainerMapProvider);
  // Not an input to wait on: empty until a tab is being opened, but for what
  // this native process holds, an earlier Dart run's holds included, which
  // is waited on below.
  final pendingIsolationContexts = ref.watch(pendingIsolationContextsProvider);
  // Only whether it is read: the holds themselves arrive through
  // [pendingIsolationContextsProvider], and watching them here too would
  // recompute the snapshot twice for every change.
  final isolationHolds = ref.watch(
    isolationHoldsProvider.select((value) => value.whenData((_) {})),
  );
  final strictContexts = ref.watch(watchStrictContextAssignmentsProvider);
  final siteAssignments = ref.watch(watchAllAssignedSitesProvider);
  // The isolated contexts this snapshot decides, from the same rows and holds
  // as [isolationContexts]: one left out has its traffic held by the
  // extension, and blocked if no snapshot lists it in time.
  final decidedIsolationContexts = ref.watch(decidedIsolationContextsProvider);
  final webAppContexts = ref.watch(
    webAppIsolationContextsProvider.select((value) => value.whenData((_) {})),
  );
  // Where an installed web app's group with no tab belongs. Waited for while
  // it loads, so a first push does not take away a scope the seed native
  // holds gives it. One that fails is read as no records, which leaves those
  // groups without a scope (their containers' sites refused) rather than
  // blocking every request; so it is not among
  // [containerRoutingInputProviders].
  final installedWebApps = ref.watch(installedWebAppStoragesProvider);

  final inputs = <String, AsyncValue<Object?>>{
    _routingSettingsInput: routingSettings,
    _containersInput: containers,
    _isolationContextsInput: isolationContexts,
    _strictContextsInput: strictContexts,
    _siteAssignmentsInput: siteAssignments,
    // A context native holds for an earlier Dart run, a closed isolated
    // Custom Tab's whose service worker lives on, would be routed by the
    // general route until the holds are read.
    _isolationHoldsInput: isolationHolds,
    // An installed web app's context is launched by native with no row: one
    // left out of the first push would have its traffic held.
    _webAppContextsInput: webAppContexts,
    _installedWebAppsInput: installedWebApps.hasError
        ? const AsyncData<Object?>(null)
        : installedWebApps,
  };

  final unresolved = [
    for (final entry in inputs.entries)
      if (!entry.value.hasValue) entry,
  ];

  if (unresolved.isNotEmpty) {
    // Trace every change in the unresolved set. A gate that logs this once and
    // never again is not waiting on its inputs — it is not being recomputed at
    // all, which is a wiring fault rather than a database one, and the two look
    // identical from the recovery timer.
    final signature = unresolved.map((entry) => entry.key).join(',');
    if (signature != _lastUnresolvedSignature) {
      _lastUnresolvedSignature = signature;
      logger.d('Container routing gate still waiting on: $signature');
    }

    // An input that *errored* is the one failure here that never resolves on
    // its own, and it is otherwise completely silent: the error leaves
    // `hasValue` false, this returns null, and `ProviderObserver.providerDidFail`
    // only reports build failures, not errors a stream emits. Without this the
    // symptom is a browser that blocks every request with nothing in the log
    // saying why.
    for (final entry in unresolved) {
      final value = entry.value;
      if (value.hasError) {
        logger.e(
          'Container routing input "${entry.key}" failed; until it produces a '
          'value the extension blocks every request',
          error: value.error,
          stackTrace: value.stackTrace,
        );
      }
    }

    return null;
  }

  final singboxProfiles =
      ref.watch(
        singboxProxyProfilesRepositoryProvider.select((value) => value.value),
      ) ??
      const [];

  final resolvedRoutingSettings = ref.watch(
    proxyRoutingSettingsWithDefaultsProvider,
  );

  final singboxRuntime = ref.watch(
    singboxProxyRuntimeRepositoryProvider.select((value) => value.value),
  );

  // One membership for an isolation context's route and its strict-mode rule:
  // taken from two streams, a tab row would reach one before the other, and
  // a snapshot in between gives the new tab its route but not its rule.
  final isolationMembership = withPendingIsolationContexts(
    isolationContexts.requireValue,
    pendingIsolationContexts,
  );

  return computeContainerRoutingSnapshot(
    // `usableSocksPort`, not the raw port: Tor publishes one long before its
    // bootstrap reaches 100%, and an endpoint in the snapshot is a promise that
    // traffic sent there will be carried. Publishing it early would also end
    // the extension's wait — the relation would resolve to a live proxy — and
    // spend it on a port that cannot answer yet.
    torSocksPort: ref.watch(torProxyServiceProvider).usableSocksPort,
    // Endpoints only while the runtime says it is running. A stopped, stopping
    // or errored runtime can still be carrying the addresses of its last run,
    // and those name loopback ports nothing owns any more — or that something
    // else has since taken. Dropping them blocks the relation instead, which is
    // the fail-closed answer.
    singboxEndpoints:
        singboxRuntime?.status == SingboxProxyRuntimeStatus.running
        ? singboxRuntime!.endpoints
        : const [],
    singboxProfileNames: {
      for (final profile in singboxProfiles)
        profile.proxyConnectionId: profile.name,
    },
    routingSettings: resolvedRoutingSettings,
    startExpectation: ref.watch(proxyStartExpectationProvider),
    // Carried by the same settings partition as the rest of routing, so it is
    // already covered by the gate above.
    isolationContextRoutes: resolvedRoutingSettings.isolationContextRoutes,
    containers: containers.requireValue,
    isolationContextContainers: isolationMembership,
    // Resolved once the inputs above are: it derives from the same rows,
    // holds and web apps.
    decidedIsolationContexts: decidedIsolationContexts.requireValue,
    installedWebAppContainers: installedWebApps.value ?? const {},
    siteAssignments: siteAssignments.requireValue,
    strictContexts: strictWithIsolationContexts(
      strictContexts.requireValue,
      isolationMembership,
      containers.requireValue,
    ),
    onConflict: logger.w,
  );
}

/// Exactly the inputs [containerRoutingSnapshot] refuses to produce a snapshot
/// without.
///
/// Each of them is a single point of failure for the whole browser's
/// connectivity: one that ends in an error never produces a first value, so the
/// gate above never opens and the extension blocks every request. Nothing
/// re-subscribes a drift stream that ended, which would make one failed query
/// at startup an unrecoverable browser for the lifetime of the process. Listed
/// here so recovery can re-create precisely what the gate waits on — an input
/// added to one and not the other is a bug this pairing is meant to make
/// obvious.
final containerRoutingInputProviders = <ProviderOrFamily>[
  proxyRoutingSettingsRepositoryProvider,
  watchContainersWithCountProvider,
  // What [isolatedContextContainerMapProvider] derives the gate's input from.
  watchIsolatedTabMembershipsProvider,
  watchStrictContextAssignmentsProvider,
  watchAllAssignedSitesProvider,
  isolationHoldsProvider,
  webAppIsolationContextsProvider,
];

/// Last set of unresolved inputs reported, so the trace only fires on change.
String? _lastUnresolvedSignature;

const _routingSettingsInput = 'proxyRoutingSettings';
const _containersInput = 'containers';
const _isolationContextsInput = 'isolationContexts';
const _strictContextsInput = 'strictContexts';
const _siteAssignmentsInput = 'siteAssignments';
const _isolationHoldsInput = 'isolationHolds';
const _webAppContextsInput = 'webAppContexts';
const _installedWebAppsInput = 'installedWebApps';

/// Which gate inputs have still not produced a value.
///
/// Reads rather than watches: [containerRoutingSnapshot] already subscribes
/// every one of these whenever this is called, so this only samples what is
/// there and adds no dependency of its own.
List<String> unresolvedContainerRoutingInputs(Ref ref) => [
  if (!ref.read(proxyRoutingSettingsRepositoryProvider).hasValue)
    _routingSettingsInput,
  if (!ref.read(watchContainersWithCountProvider).hasValue) _containersInput,
  if (!ref.read(isolatedContextContainerMapProvider).hasValue)
    _isolationContextsInput,
  if (!ref.read(watchStrictContextAssignmentsProvider).hasValue)
    _strictContextsInput,
  if (!ref.read(watchAllAssignedSitesProvider).hasValue) _siteAssignmentsInput,
  if (!ref.read(isolationHoldsProvider).hasValue) _isolationHoldsInput,
  if (!ref.read(webAppIsolationContextsProvider).hasValue) _webAppContextsInput,
];

/// How long the inputs may stay unresolved before they are re-created.
///
/// Longer than a cold start's database work, because re-creating them mid-load
/// only restarts that work.
const _inputRecoveryDelay = Duration(seconds: 15);

/// Ceiling for the backoff between recovery attempts. Retrying forever is the
/// point — the alternative is a browser that stays unusable until restarted —
/// but a database that is genuinely broken should not be hammered.
const _maxInputRecoveryDelay = Duration(minutes: 2);

/// How long a reload or a Resume after a proxy start waits for the extension to
/// hold the proxy's endpoint. Past it either goes ahead anyway: what was left
/// undone is no better than what fails again.
const proxyRoutingInstallTimeout = Duration(seconds: 10);

/// A caller of [ProxySettingsReplication.waitUntilProxyInstalled], completed
/// with true by the first installed snapshot that passes [test].
class _InstalledWaiter {
  final bool Function(ContainerRoutingSnapshot snapshot) test;
  final completer = Completer<bool>();

  _InstalledWaiter(this.test);
}

/// Single serialised writer that installs [containerRoutingSnapshotProvider]
/// into Gecko's proxy extension.
///
/// Side-effect-only and `keepAlive`, mounted from app startup rather than from
/// a widget: routing must not depend on any part of the UI being built, and
/// must survive it being torn down.
@Riverpod(keepAlive: true)
class ProxySettingsReplication extends _$ProxySettingsReplication {
  final _pushLock = Lock();

  /// Most recent snapshot to install, coalescing anything that arrives while a
  /// push is in flight. Genuinely nullable (nothing pushed yet).
  // ignore: use_late_for_private_fields_and_variables
  ContainerRoutingSnapshot? _latest;
  var _pushDirty = false;
  Timer? _readinessProbe;
  Timer? _inputRecovery;

  /// The snapshot the extension last acknowledged, as far as this writer knows.
  /// Null until the first install, and again once the extension is found to
  /// have lost its routing. With the generation it was acknowledged under, as
  /// native records it too ([ContainerProxyRepository.appliedGeneration]).
  ({ContainerRoutingSnapshot snapshot, int? generation})? _installed;
  final _installedWaiters = <_InstalledWaiter>[];

  /// Completes true once the extension has acknowledged the endpoint the app
  /// now computes for [encodedProxyId], or false when [timeout] passes first.
  ///
  /// What the app computes and what the extension enforces are a push and an
  /// acknowledgement apart. Anything that acts *on* the routing — reloading a
  /// page that failed because a proxy was not up yet, say — has to wait for
  /// the second, or it acts on routing the extension does not hold yet and
  /// fails the same way again (issue #672).
  ///
  /// The endpoint has to be the current one, not just one for that proxy: a
  /// start gives a proxy a new port and credentials, and until the push that
  /// removed its old endpoint is acknowledged, the extension still lists that
  /// one. Matching on the id alone took it for the new routing.
  Future<bool> waitUntilProxyInstalled(
    String encodedProxyId, {
    required Duration timeout,
  }) {
    bool test(ContainerRoutingSnapshot installed) {
      final current = ref
          .read(containerRoutingSnapshotProvider)
          ?.proxyEndpoint(encodedProxyId);
      return current != null &&
          installed.proxyEndpoint(encodedProxyId) == current;
    }

    return waitUntilInstalled(test, timeout: timeout);
  }

  /// Completes true once the extension routes [contextId] as [container],
  /// read just now, makes the app compute it, its strict-mode rule included:
  /// at once when it already does, or false when [timeout] passes first. For
  /// a new isolated tab in [container]: its context is in no snapshot the
  /// extension holds until the tab is listed ([PendingIsolationContexts]) and
  /// the snapshot with it acknowledged.
  ///
  /// The snapshot the app computes comes from streams that can lag behind
  /// [container]: a proxy saved a moment ago is in the database, and not yet
  /// in the containers this snapshot was computed from. Compared with that
  /// one, an installed snapshot just as old would pass, routing the context
  /// as if the proxy were not set. So it waits for the inputs to carry
  /// [container]'s routing first.
  ///
  /// The installed snapshot has to know the context too
  /// ([isContextKnown]): one that does not has decided nothing about it, and
  /// the extension holds its traffic. A context the app gives no route or
  /// rule of its own is then handled rightly by the general route the
  /// extension falls back to for it. None installed yet is waited for, since
  /// a native seed the extension may hold instead knows no context created
  /// since.
  ///
  /// [groupRoute] is the route the user set on [contextId]'s isolation group
  /// and just stored (a duplicate takes its source's): the routing settings
  /// have to carry it too. [container] is null for a context in none.
  Future<bool> waitUntilContextRouted(
    String contextId, {
    required ContainerData? container,
    ({ProxyConnectionId? proxy})? groupRoute,
    required Duration timeout,
  }) async {
    final stopwatch = Stopwatch()..start();
    if (!await _waitUntilInputsCarry(
      contextId,
      container: container,
      groupRoute: groupRoute,
      timeout: timeout,
    )) {
      return false;
    }

    // The route each snapshot gives the context, not only its own entry: one
    // that inherits takes the global route, and a global proxy turned on a
    // moment ago is in the computed snapshot and not yet in the installed one
    // while neither has an entry of the context's own.
    bool test(ContainerRoutingSnapshot installed) {
      final current = ref.read(containerRoutingSnapshotProvider);
      return current != null &&
          isContextKnown(current, contextId) &&
          isContextKnown(installed, contextId) &&
          const ListEquality<String>().equals(
            effectiveRelationFor(installed, contextId),
            effectiveRelationFor(current, contextId),
          ) &&
          sameContextRules(installed, current, contextId);
    }

    final left = timeout - stopwatch.elapsed;
    if (left <= Duration.zero) return installedSatisfies(test);
    return await waitUntilInstalled(test, timeout: left);
  }

  /// Completes true once the routing inputs carry [container]'s routing: its
  /// cookie store, proxy and bypass in the containers, and its strict mode in
  /// the strict-mode rules; and [groupRoute] as [contextId]'s isolation group
  /// route. False when [timeout] passes first.
  Future<bool> _waitUntilInputsCarry(
    String contextId, {
    required ContainerData? container,
    required ({ProxyConnectionId? proxy})? groupRoute,
    required Duration timeout,
  }) async {
    bool groupRouteCarried() {
      if (groupRoute == null) return true;
      final routes = ref
          .read(proxyRoutingSettingsWithDefaultsProvider)
          .isolationContextRoutes;
      return routes.containsKey(contextId) &&
          routes[contextId]?.encode() == groupRoute.proxy?.encode();
    }

    bool carried() {
      if (!groupRouteCarried()) return false;
      if (container == null) return true;
      final wanted = container.metadata;
      final known = ref
          .read(watchContainersWithCountProvider)
          .value
          ?.firstWhereOrNull((candidate) => candidate.id == container.id)
          ?.metadata;
      if (known == null ||
          known.contextualIdentity != wanted.contextualIdentity ||
          known.proxyConnectionId?.encode() !=
              wanted.proxyConnectionId?.encode() ||
          known.bypassGlobalProxy != wanted.bypassGlobalProxy) {
        return false;
      }

      final base = wanted.contextualIdentity;
      if (base == null) return true;
      final strict = ref.read(watchStrictContextAssignmentsProvider).value;
      if (strict == null) return false;
      // The rules the stream gives: none while the feature is hidden.
      final strictApplies =
          wanted.strictMode &&
          ref
              .read(generalSettingsWithDefaultsProvider)
              .isFeatureShown(FeatureId.containerStrictMode);
      return strict.containsKey(base) == strictApplies;
    }

    if (carried()) return true;

    final done = Completer<bool>();
    void check(Object? _, Object? _) {
      // Asked before [done] is: a read in [carried] refreshes a provider
      // listened to below when its inputs changed, which runs this within it.
      if (carried() && !done.isCompleted) done.complete(true);
    }

    final subscriptions = [
      ref.listen(watchContainersWithCountProvider, check),
      ref.listen(watchStrictContextAssignmentsProvider, check),
      ref.listen(generalSettingsWithDefaultsProvider, check),
      ref.listen(proxyRoutingSettingsWithDefaultsProvider, check),
    ];
    try {
      return await done.future.timeout(timeout, onTimeout: () => false);
    } finally {
      for (final subscription in subscriptions) {
        subscription.close();
      }
    }
  }

  /// Completes true once the snapshot the extension holds passes [test], at
  /// once when the one it holds already does, or false when [timeout] passes
  /// first. For acting on a route only once the extension enforces it, not
  /// once the app computed it.
  Future<bool> waitUntilInstalled(
    bool Function(ContainerRoutingSnapshot installed) test, {
    required Duration timeout,
  }) {
    if (installedSatisfies(test)) return Future.value(true);

    final waiter = _InstalledWaiter(test);
    _installedWaiters.add(waiter);

    return waiter.completer.future.timeout(
      timeout,
      onTimeout: () {
        _installedWaiters.remove(waiter);
        return false;
      },
    );
  }

  /// Whether the snapshot the extension holds satisfies [test]; false while it
  /// holds none.
  bool installedSatisfies(
    bool Function(ContainerRoutingSnapshot snapshot) test,
  ) {
    final installed = _installed;
    return installed != null && test(installed.snapshot);
  }

  /// The generation of the snapshot the extension holds when it satisfies
  /// [test], else null. For an action native carries out later: native can
  /// then refuse it when the routing it holds by then is another one.
  int? installedGenerationIf(
    bool Function(ContainerRoutingSnapshot snapshot) test,
  ) => installedSatisfies(test) ? _installed?.generation : null;

  void _markInstalled(ContainerRoutingSnapshot snapshot, int? generation) {
    _installed = (snapshot: snapshot, generation: generation);

    final satisfied = _installedWaiters
        .where((waiter) => waiter.test(snapshot))
        .toList();
    for (final waiter in satisfied) {
      _installedWaiters.remove(waiter);
      if (!waiter.completer.isCompleted) waiter.completer.complete(true);
    }
  }

  Future<void> _queuePush(ContainerRoutingSnapshot snapshot) async {
    _latest = snapshot;
    _pushDirty = true;

    // Every caller queues on the lock, including one that arrives while a push
    // is in flight. Returning early on `inLock` instead would drop a snapshot
    // that lands between the holder's last `_pushDirty` check and its release:
    // it sets the flag, sees the lock held, and nothing ever drains it. A
    // waiter that finds the flag already cleared simply falls through.
    await _pushLock.synchronized(() async {
      // Not once disposed, a push under way then included: its install would
      // restart the probe [build]'s disposal cancelled.
      while (_pushDirty && ref.mounted) {
        _pushDirty = false;
        final pending = _latest!;
        final requiresProxy = routingRequiresProxy(pending);
        final baseline = ref.read(proxyPrefBaselineProvider.notifier);
        try {
          // Arming has to happen before the routing that depends on it exists.
          // Disarming deliberately does not wait for the push: a snapshot that
          // needs no proxy leaves the prefs protecting nothing, and gating them
          // on a push that may never land (an extension that fails to install
          // never acknowledges one) would stand a browser up on a dead proxy
          // pref on every launch, with no in-app way back.
          await baseline.setRequired(required: requiresProxy);

          final repository = ref.read(
            containerProxyRepositoryProvider.notifier,
          );
          await repository.applySnapshot(pending);
          if (!ref.mounted) return;

          _markInstalled(pending, repository.appliedGeneration());
          _startReadinessProbe();
        } catch (error, stackTrace) {
          // Until this lands the extension blocks everything, so retrying is
          // about restoring connectivity, not about closing a leak.
          logger.w(
            'Failed to install container routing snapshot; will retry',
            error: error,
            stackTrace: stackTrace,
          );
          _pushDirty = true;
          await Future<void>.delayed(_retryDelay);
        }
      }
    });
  }

  /// Re-creates the routing inputs if they still have not produced a snapshot,
  /// then schedules the next attempt with a longer delay.
  ///
  /// Only ever runs while [containerRoutingSnapshotProvider] is null, i.e. while
  /// the extension is blocking everything anyway, so the churn of invalidating
  /// providers other parts of the app watch costs nothing that is not already
  /// broken.
  void _scheduleInputRecovery(Duration delay) {
    _inputRecovery?.cancel();
    _inputRecovery = Timer(delay, () {
      if (!ref.mounted) return;
      if (ref.read(containerRoutingSnapshotProvider) != null) return;

      logger.e(
        'Container routing inputs have not resolved after ${delay.inSeconds}s; '
        'all traffic is blocked. Still unresolved: '
        '${unresolvedContainerRoutingInputs(ref).join(', ')}. Re-creating them.',
      );

      for (final provider in containerRoutingInputProviders) {
        ref.invalidate(provider);
      }

      final next = delay * 2;
      _scheduleInputRecovery(
        next > _maxInputRecoveryDelay ? _maxInputRecoveryDelay : next,
      );
    });
  }

  /// Starts probing once something has actually been installed — before that
  /// there is nothing to compare the extension against.
  void _startReadinessProbe() {
    _readinessProbe ??= Timer.periodic(
      ref.read(proxyReadinessProbeIntervalProvider),
      (_) => unawaited(_probeReadiness()),
    );
  }

  Future<void> _probeReadiness() async {
    final pending = _latest;
    // A push already in flight will settle readiness on its own, and its own
    // failures are retried by the loop.
    if (pending == null || _pushLock.locked) return;

    final bool ready;
    try {
      ready = await ref
          .read(containerProxyRepositoryProvider.notifier)
          .isRoutingReady();
    } catch (error, stackTrace) {
      logger.w(
        'Failed to read container routing status',
        error: error,
        stackTrace: stackTrace,
      );
      return;
    }

    if (ready) return;
    // A snapshot queued while the extension answered was pushed, or is being
    // pushed, after what it answered about: that push installs the routing
    // again, and the answer says nothing of it. Acted on, it would forget
    // that install and put [pending], older, back over it. The next probe
    // asks again.
    if (!identical(_latest, pending) || _pushLock.locked) return;

    // The extension is holding no snapshot, so it is blocking everything.
    logger.w('Container routing was lost by the extension; reinstalling');
    _installed = null;
    await _queuePush(pending);
  }

  @override
  void build() {
    ref.onDispose(() {
      _readinessProbe?.cancel();
      _readinessProbe = null;
      _inputRecovery?.cancel();
      _inputRecovery = null;
      for (final waiter in _installedWaiters) {
        if (!waiter.completer.isCompleted) waiter.completer.complete(false);
      }
      _installedWaiters.clear();
    });

    _scheduleInputRecovery(_inputRecoveryDelay);

    ref.listen(
      fireImmediately: true,
      containerRoutingSnapshotProvider,
      (previous, next) {
        if (next == null) return;

        // The inputs answered, so the gate is open for good: an [AsyncValue]
        // that has produced a value keeps `hasValue` true even if its stream
        // later errors.
        _inputRecovery?.cancel();
        _inputRecovery = null;

        unawaited(_queuePush(next));
      },
      onError: (error, stackTrace) {
        logger.e(
          'Error computing container routing snapshot',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );
  }
}

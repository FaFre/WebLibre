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
import 'package:flutter/services.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart'
    hide ProtectedTargetPattern;
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart'
    as pigeon
    show ProtectedTargetPattern;
import 'package:riverpod/riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:synchronized/synchronized.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/features/app_links/domain/entities/app_link_rule.dart';
import 'package:weblibre/features/app_links/domain/entities/context_app_link_policy.dart';
import 'package:weblibre/features/app_links/domain/services/effective_routing.dart';
import 'package:weblibre/features/geckoview/domain/providers/app_half_epoch.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/isolation_context.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/decided_isolation_contexts.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/isolation_holds.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/isolation_membership.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/pending_isolation_contexts.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/data/models/proxy_routing_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/proxy_routing_settings.dart';

part 'app_link_policy_replication.g.dart';

/// Effective app-link protection (§2.3), recomputed whenever routing, strict
/// mode, contextual identities, or site assignments change.
@Riverpod(keepAlive: true)
AppLinkProtection appLinkProtection(Ref ref) {
  final routing = ref.watch(proxyRoutingSettingsWithDefaultsProvider);
  final protectGeneralContext =
      routing.regularTabsMode == ProxyRegularTabRoutingMode.all &&
      routing.regularTabsProxyConnectionId != null;

  final containers =
      ref.watch(
        watchContainersWithCountProvider.select((value) => value.value),
      ) ??
      const [];
  final isolationMap = _isolationMembership(ref);
  final strict =
      ref.watch(
        watchStrictContextAssignmentsProvider.select((value) => value.value),
      ) ??
      const {};
  final sites =
      ref.watch(watchAllAssignedSitesProvider.select((value) => value.value)) ??
      const [];

  return computeAppLinkProtection(
    protectGeneralContext: protectGeneralContext,
    containers: containers,
    isolationContextContainerMap: isolationMap,
    // With the rule of a strict container's isolated tab still being
    // opened, as the proxy routing derives it.
    strictContextIds: strictWithIsolationContexts(
      strict,
      isolationMap,
      containers,
    ).keys.toSet(),
    siteAssignments: sites,
    isolationContextRoutes: routing.isolationContextRoutes,
  );
}

/// The containers of each isolation context, with those of tabs still being
/// opened: a new isolated tab's first navigation runs before its row is
/// written, and is protected like its container's (see
/// [AppLinkPolicyReplication.waitUntilContextCovered]).
Map<String, Set<String>> _isolationMembership(Ref ref) =>
    withPendingIsolationContexts(
      ref.watch(
            isolatedContextContainerMapProvider.select((value) => value.value),
          ) ??
          const {},
      ref.watch(pendingIsolationContextsProvider),
    );

/// The complete policy snapshot to push, or null until the real persisted
/// settings have loaded (the `...WithDefaults` loading placeholder is not valid
/// input, §2.8). Combines the user-intent settings with computed protection.
@Riverpod(keepAlive: true)
AppLinkPolicySnapshot? appLinkPolicySnapshot(Ref ref) {
  // As they apply: while per-container app links are hidden, every
  // container follows the global policy (`containerAppLinksApply`).
  final settings = ref
      .watch(generalSettingsRepositoryProvider.select((value) => value.value))
      ?.effective();
  if (settings == null) return null;

  // Don't push a snapshot until the protection/override inputs have actually
  // loaded (§2.8). `appLinkProtection` and `_computeContextOverrides` fall back to
  // empty collections while these streams are still loading; pushing that would
  // briefly persist "no protected contexts / no overrides" to native and let a
  // protected or isolated container's links leak out during startup. Native keeps
  // last session's persisted snapshot until the real one is ready.
  final containersLoaded = ref.watch(watchContainersWithCountProvider).hasValue;
  final isolationLoaded = ref
      .watch(isolatedContextContainerMapProvider)
      .hasValue;
  final strictLoaded = ref
      .watch(watchStrictContextAssignmentsProvider)
      .hasValue;
  final sitesLoaded = ref.watch(watchAllAssignedSitesProvider).hasValue;
  // The real proxy-routing settings drive `protectGeneralContext`; the
  // `...WithDefaults` view silently substitutes defaults while the row loads,
  // which would compute "general context not proxied" and let a globally-proxied
  // setup auto-launch during startup. Wait for the actual value.
  final routingLoaded = ref
      .watch(proxyRoutingSettingsRepositoryProvider)
      .hasValue;
  // The contexts native holds without a row (a closed isolated Custom Tab's,
  // a group a Resume let run), an earlier Dart run's included: until they are
  // read, their links would follow the global policy.
  final holdsLoaded = ref.watch(
    isolationHoldsProvider.select((value) => value.hasValue),
  );
  if (!containersLoaded ||
      !isolationLoaded ||
      !strictLoaded ||
      !sitesLoaded ||
      !routingLoaded ||
      !holdsLoaded) {
    return null;
  }

  // The isolated contexts this policy decides, from the same rows and holds
  // as the membership above: native hands nothing off from one it leaves out.
  final decided = ref.watch(
    decidedIsolationContextsProvider.select((value) => value.value),
  );
  if (decided == null) return null;

  final protection = ref.watch(appLinkProtectionProvider);

  return AppLinkPolicySnapshot(
    globalMode: settings.appLinksMode,
    rules: {
      for (final MapEntry(:key, :value) in settings.appLinkRules.entries)
        key: _toNativeRule(value),
    },
    marketplaceFallbackEnabled: settings.appLinkMarketplaceFallback,
    authExceptionsEnabled: settings.appLinkAuthExceptionsEnabled,
    blockWhilePrompting: settings.appLinkBlockWhilePrompting,
    protectGeneralContext: protection.protectGeneralContext,
    protectedContextIds: protection.protectedContextIds.toList(),
    strictContextIds: protection.strictContextIds.toList(),
    protectedTargetPatterns: protection.protectedTargetPatterns
        .map(_toNativePattern)
        .toList(),
    contextOverrides: _computeContextOverrides(ref, settings),
    knownIsolationContexts: decided.known,
    heldIsolationContexts: decided.held,
  );
}

/// Build the per-container override map (§ container isolation): one entry per
/// container whose "isolated app link settings" toggle is on and which has a
/// contextId. A freshly isolated container with no stored override still gets a
/// blank-slate entry so its "replace" behaviour takes effect immediately rather
/// than silently falling back to the global policy.
///
/// The override is published under the container's base contextId **and** under
/// every active isolation context id belonging to that container: isolated tabs
/// (`tab_mode = 2`) load under their own `isolation_context_id`, which is the
/// `session.contextId` the native interceptor keys the lookup on — so without the
/// fan-out isolated tabs would silently fall back to the global policy (mirrors
/// how `computeAppLinkProtection` expands protection to isolation contexts). When
/// an isolation context is shared by several isolated-app-link containers, the
/// container with the lowest sorted base contextId wins (deterministic).
Map<String, NativeContextAppLinkPolicy> _computeContextOverrides(
  Ref ref,
  GeneralSettings settings,
) {
  final containers =
      ref.watch(
        watchContainersWithCountProvider.select((value) => value.value),
      ) ??
      const [];
  final isolationMap = _isolationMembership(ref);

  NativeContextAppLinkPolicy toNative(ContextAppLinkPolicy policy) {
    return NativeContextAppLinkPolicy(
      mode: policy.mode,
      rules: {
        for (final MapEntry(:key, :value) in policy.rules.entries)
          key: _toNativeRule(value),
      },
    );
  }

  // Base contextId -> native override, plus containerId -> base contextId for the
  // isolation-context fan-out below (only isolated-app-link containers).
  final overrideByBaseContextId = <String, NativeContextAppLinkPolicy>{};
  final baseContextIdByContainerId = <String, String>{};
  for (final container in containers) {
    final contextId = container.metadata.contextualIdentity;
    if (contextId == null ||
        !settings.containerAppLinksApply(
          isolatedAppLinkSettings: container.metadata.isolatedAppLinkSettings,
        )) {
      continue;
    }
    overrideByBaseContextId[contextId] = toNative(
      settings.appLinkContextOverrides[contextId] ??
          ContextAppLinkPolicy.blank(),
    );
    baseContextIdByContainerId[container.id] = contextId;
  }

  final overrides = <String, NativeContextAppLinkPolicy>{
    ...overrideByBaseContextId,
  };

  for (final MapEntry(key: isolationContextId, value: containerIds)
      in isolationMap.entries) {
    final baseIds =
        containerIds
            .map((id) => baseContextIdByContainerId[id])
            .nonNulls
            .toList()
          ..sort();
    if (baseIds.isEmpty) continue;
    // A base contextId never collides with an isolation context id, but guard
    // so a real container's own entry always wins if one ever did.
    overrides.putIfAbsent(
      isolationContextId,
      () => overrideByBaseContextId[baseIds.first]!,
    );
  }

  return overrides;
}

NativeAppLinkRule _toNativeRule(PersistedAppLinkRule rule) {
  return NativeAppLinkRule(
    decision: switch (rule.decision) {
      AppLinkRuleDecision.alwaysOpen => NativeAppLinkRuleDecision.alwaysOpen,
      AppLinkRuleDecision.neverOpen => NativeAppLinkRuleDecision.neverOpen,
    },
    scope: rule.scope,
    packageName: rule.packageName,
  );
}

pigeon.ProtectedTargetPattern _toNativePattern(ProtectedTargetPattern pattern) {
  return pigeon.ProtectedTargetPattern(
    scheme: pattern.scheme,
    hostOrSuffix: pattern.hostOrSuffix,
    includeSubdomains: pattern.includeSubdomains,
    port: pattern.port,
  );
}

/// Single serialised writer that mirrors the Dart-owned app-link policy to the
/// native profile-scoped store (§2.8), the sole policy source consulted by the
/// interceptor. Structured like `ProxySettingsReplication`; mounted from app root
/// after initialisation.
@Riverpod(keepAlive: true)
class AppLinkPolicyReplication extends _$AppLinkPolicyReplication {
  final _appLinks = GeckoAppLinksService();

  final _pushLock = Lock();
  // Coalesces the most recent snapshot while a push is in flight; genuinely
  // nullable (no snapshot pushed yet).
  // ignore: use_late_for_private_fields_and_variables
  AppLinkPolicySnapshot? _latest;
  var _pushDirty = false;

  /// The last snapshot native took, and each one as it does.
  AppLinkPolicySnapshot? _pushed;

  /// Whether native refused a push because a newer app half has been named:
  /// what native holds from then on is that half's, and this one pushes
  /// nothing more.
  var _replaced = false;
  final _pushes = StreamController<AppLinkPolicySnapshot>.broadcast();

  Future<void> _queuePush(AppLinkPolicySnapshot snapshot) async {
    if (_replaced) return;
    _latest = snapshot;
    _pushDirty = true;
    if (_pushLock.inLock) return;

    await _pushLock.synchronized(() async {
      // Not once disposed, a push under way then included: a retired
      // replication would retry every second, as [_pushes] is closed. Native
      // refuses its writes from the moment a newer app half is named, one
      // still committing on a worker thread included, which would otherwise
      // land over the newer half's.
      while (_pushDirty && ref.mounted) {
        _pushDirty = false;
        final pending = _latest!;
        try {
          final epoch = await ref.read(appHalfEpochProvider).epoch;
          await _appLinks.setAppLinkPolicy(epoch, pending);
        } catch (error, stackTrace) {
          if (error is PlatformException &&
              error.code == GeckoBrowserService.staleEpoch) {
            // For good, later changes included: the newer half pushes its
            // own, and what this one took last is no longer what native has.
            logger.w(
              'App-link policy refused: a newer app half has been named',
            );
            _replaced = true;
            _pushed = null;
            return;
          }
          // `setAppLinkPolicy` before a profile is bound is an error the
          // replicator retries after initialisation (§2.8).
          logger.w(
            'Failed to push app-link policy; will retry',
            error: error,
            stackTrace: stackTrace,
          );
          _pushDirty = true;
          await Future<void>.delayed(const Duration(seconds: 1));
          continue;
        }
        if (!ref.mounted) return;
        _pushed = pending;
        _pushes.add(pending);
      }
    });
  }

  /// Whether native holds [contextId]'s policy as computed now, waiting up to
  /// [timeout] for the push that carries it: the protection, strict rule and
  /// override a new isolated tab takes from its container while it is still
  /// being opened. Once the engine starts the tab's load, its first
  /// navigation is judged by what native holds; a context native does not
  /// know gets the general policy, and an app could open on its own.
  ///
  /// An isolated [contextId] has to be known to both
  /// ([AppLinkPolicySnapshot.knownIsolationContexts]): native hands nothing
  /// off from one it does not know, and the policy knows a new tab's
  /// context from its reservation on. A reused context whose override,
  /// protection or strict rule was taken away waits for the push that takes
  /// it away: native would judge its links by the old one meanwhile. False
  /// until the policy has loaded, and until native took this Dart run's
  /// first push: what it holds before is an earlier run's, persisted, which
  /// may still name a context this run's policy says nothing of.
  Future<bool> waitUntilContextCovered(
    String contextId, {
    required Duration timeout,
  }) async {
    bool covered() => coversContext(contextId);

    if (covered()) return true;
    final done = Completer<bool>();
    void check() {
      // Asked before [done] is: the read in [covered] refreshes the policy
      // when its inputs changed, which runs the listener below within it.
      if (covered() && !done.isCompleted) done.complete(true);
    }

    final pushes = _pushes.stream.listen((_) => check());
    final snapshots = ref.listen(appLinkPolicySnapshotProvider, (_, _) {
      check();
    });
    try {
      return await done.future.timeout(timeout, onTimeout: () => covered());
    } finally {
      await pushes.cancel();
      snapshots.close();
    }
  }

  /// Whether native holds [contextId]'s policy as computed now, without
  /// waiting ([waitUntilContextCovered]): for a check at the moment something
  /// is let run in the context.
  bool coversContext(String contextId) {
    final computed = ref.read(appLinkPolicySnapshotProvider);
    final pushed = _pushed;
    // Before this Dart run's first push, native holds what an earlier run
    // left it (`AppLinkPolicyStore`), Gecko's process outliving Flutter's:
    // not known here, it may name any context.
    if (computed == null || pushed == null) return false;
    // Known to both, and judged alike: not by a native policy that still
    // names an override, protection or strict rule the push it has not taken
    // yet took away, nor by the global mode and rules one without an
    // override still follows from before a change of them.
    final coverage = _AppLinkCoverage.of(computed, contextId);
    return coverage.decided &&
        _AppLinkCoverage.of(pushed, contextId) == coverage;
  }

  @override
  void build() {
    ref.onDispose(_pushes.close);
    ref.listen(
      fireImmediately: true,
      appLinkPolicySnapshotProvider,
      (previous, next) {
        if (next == null) return;
        unawaited(_queuePush(next));
      },
      onError: (error, stackTrace) {
        logger.e(
          'Error computing app-link policy snapshot',
          error: error,
          stackTrace: stackTrace,
        );
      },
    );
  }
}

/// What native enforces for a navigation in a context by a snapshot
/// ([AppLinkPolicySnapshot]), as `WebLibreAppLinksInterceptor` reads it.
class _AppLinkCoverage with FastEquatable {
  /// Whether the snapshot decided the context at all: every context but an
  /// isolated one it does not list.
  final bool decided;
  final bool protected;
  final bool strict;

  /// The mode and rules the context is judged by: its override's, else the
  /// global ones, which a context without one inherits.
  final AppLinksMode mode;
  final Map<String, NativeAppLinkRule> rules;

  /// The switches every context shares.
  final bool marketplaceFallbackEnabled;
  final bool authExceptionsEnabled;
  final bool blockWhilePrompting;

  /// The protected targets, which apply whatever the context.
  final List<pigeon.ProtectedTargetPattern> protectedTargetPatterns;

  _AppLinkCoverage({
    required this.decided,
    required this.protected,
    required this.strict,
    required this.mode,
    required this.rules,
    required this.marketplaceFallbackEnabled,
    required this.authExceptionsEnabled,
    required this.blockWhilePrompting,
    required this.protectedTargetPatterns,
  });

  factory _AppLinkCoverage.of(
    AppLinkPolicySnapshot snapshot,
    String contextId,
  ) {
    final override = snapshot.contextOverrides[contextId];
    return _AppLinkCoverage(
      decided:
          !isIsolatedContextId(contextId) ||
          snapshot.knownIsolationContexts.contains(contextId),
      protected: snapshot.protectedContextIds.contains(contextId),
      strict: snapshot.strictContextIds.contains(contextId),
      mode: override?.mode ?? snapshot.globalMode,
      rules: override?.rules ?? snapshot.rules,
      marketplaceFallbackEnabled: snapshot.marketplaceFallbackEnabled,
      authExceptionsEnabled: snapshot.authExceptionsEnabled,
      blockWhilePrompting: snapshot.blockWhilePrompting,
      protectedTargetPatterns: snapshot.protectedTargetPatterns,
    );
  }

  @override
  List<Object?> get hashParameters => [
    decided,
    protected,
    strict,
    mode,
    rules,
    marketplaceFallbackEnabled,
    authExceptionsEnabled,
    blockWhilePrompting,
    protectedTargetPatterns,
  ];
}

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
import 'package:collection/collection.dart';
import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_singbox_proxy/flutter_singbox_proxy.dart';
import 'package:weblibre/core/branding/proxy_brands.dart';
import 'package:weblibre/features/app_links/domain/services/effective_routing.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/isolation_context.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/site_assignment.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/isolation_membership.dart';
import 'package:weblibre/features/proxy/data/proxy_connection.dart';
import 'package:weblibre/features/proxy/domain/services/proxy_start_expectation.dart';
import 'package:weblibre/features/user/data/models/proxy_routing_settings.dart';

/// Gecko's cookie-store context for regular, non-container tabs. Also the
/// context that contextless engine traffic is routed under.
const generalContextId = 'general';

/// Gecko's cookie-store context for private tabs. Deliberately never inherits
/// the general relation.
const privateContextId = 'private';

/// The complete container routing state, as the app knows it.
///
/// This is the whole of what the proxy extension is told: it replaces the
/// extension's state rather than amending it. That matters because the
/// extension's store is memory-only and starts empty, and an empty store means
/// "connect directly" — so a routing state assembled from incremental messages
/// is indistinguishable from one that was lost.
class ContainerRoutingSnapshot with FastEquatable {
  /// Every proxy endpoint that is currently live, sorted by id.
  ///
  /// A relation may name a proxy that is absent here (its backend is not
  /// running). The extension blocks those contexts rather than falling back to
  /// a direct connection, which is what makes "the proxy is not up yet" safe.
  final List<GeckoProxySettings> proxies;

  /// Context id to the proxies it routes through. An empty list is an explicit
  /// direct connection; an absent key inherits [generalContextId].
  final Map<String, List<String>> relations;

  /// Scope ids for explicitly-direct contexts, deciding which direct contexts
  /// count as the same context for site-assignment purposes.
  final Map<String, String> directScopes;

  /// Assigned site origin to the context it belongs in.
  final Map<String, String> siteAssignments;

  /// Strict-mode enforcement map: enforced context to the base contexts whose
  /// site assignments it honours.
  final Map<String, List<String>> strictContexts;

  /// Proxy ids a relation names, that have no endpoint here *yet*, and that the
  /// app is in the middle of bringing up. Sorted.
  ///
  /// Endpoints are deliberately not waited on before publishing routing, so
  /// every startup begins with relations whose backends are still coming up.
  /// The extension blocks a relation with no endpoint, which is right when the
  /// backend is simply not running and wrong while it is still starting: the
  /// first case is an error page the user can act on, the second is a page that
  /// would have loaded a second later. This is the difference, and it is the
  /// app's to declare — the extension cannot see a proxy that has not published
  /// an endpoint yet.
  ///
  /// Named ids rather than one flag for the whole snapshot: a container routed
  /// through a sing-box profile nobody is starting has to fail at once, even
  /// while Tor is bootstrapping for a different container.
  final List<String> awaitingProxyIds;

  /// The isolated contexts whose policy this snapshot decided, sorted: their
  /// membership, assignments and overrides are in it
  /// ([DecidedIsolationContexts]). An isolated context it does not list is
  /// unknown, which is neither direct nor the general route
  /// (`shared/routing/README.md` in flutter_mozilla_components): the
  /// extension holds its traffic until a snapshot lists it.
  final List<String> knownIsolationContexts;

  /// Those of [knownIsolationContexts] whose policy depends on what only this
  /// native process holds, sorted. Native files no seed that lists them as
  /// known for a later process.
  final List<String> heldIsolationContexts;

  ContainerRoutingSnapshot({
    required this.proxies,
    required this.relations,
    required this.directScopes,
    required this.siteAssignments,
    required this.strictContexts,
    this.awaitingProxyIds = const [],
    this.knownIsolationContexts = const [],
    this.heldIsolationContexts = const [],
  });

  /// The live endpoint for [encodedProxyId], or null when it has none here.
  GeckoProxySettings? proxyEndpoint(String encodedProxyId) {
    for (final proxy in proxies) {
      if (proxy.id == encodedProxyId) return proxy;
    }
    return null;
  }

  @override
  List<Object?> get hashParameters => [
    proxies,
    relations,
    directScopes,
    siteAssignments,
    strictContexts,
    // Part of the identity, so the push that clears it actually happens: it is
    // what releases requests the extension is holding for a start that has
    // since settled.
    awaitingProxyIds,
    knownIsolationContexts,
    heldIsolationContexts,
  ];

  GeckoProxyRoutingSnapshot toPigeon(int generation) {
    return GeckoProxyRoutingSnapshot(
      generation: generation,
      proxies: proxies,
      relations: relations,
      directScopes: directScopes,
      siteAssignments: siteAssignments,
      strictContexts: strictContexts,
      awaitingProxyIds: awaitingProxyIds,
      knownIsolationContexts: knownIsolationContexts,
      heldIsolationContexts: heldIsolationContexts,
    );
  }
}

/// The proxy ids that carry [contextId], mirroring the extension's
/// `Store.getEffectiveRelation`: an explicit relation wins, every context
/// except `private` inherits the general one, and no relation at all resolves
/// to no proxies — a direct connection.
///
/// An empty result therefore means "direct", never "blocked": whether a named
/// proxy is actually running is a separate question, answered against
/// [ContainerRoutingSnapshot.proxies] by the caller.
List<String> effectiveRelationFor(
  ContainerRoutingSnapshot snapshot,
  String contextId,
) {
  return snapshot.relations[contextId] ??
      (contextId != privateContextId
          ? snapshot.relations[generalContextId]
          : null) ??
      const <String>[];
}

/// The scope [contextId]'s direct connection counts as when deciding whether
/// two contexts are the same one for a site assignment, mirroring the
/// extension's `Store.getEffectiveDirectScope`: its own when its own relation
/// is direct, else the general one's when [contextId] inherits that and it is
/// direct. Null when [contextId] is not direct.
///
/// [effectiveRelationFor] answers an empty list for both an explicit and an
/// inherited direct connection; this is what still tells them apart.
String? effectiveDirectScopeFor(
  ContainerRoutingSnapshot snapshot,
  String contextId,
) {
  if (snapshot.relations[contextId] case final own?) {
    return own.isEmpty ? snapshot.directScopes[contextId] ?? contextId : null;
  }
  final general = snapshot.relations[generalContextId];
  if (contextId != privateContextId && general != null && general.isEmpty) {
    return snapshot.directScopes[generalContextId] ?? generalContextId;
  }
  return null;
}

/// Whether [a] and [b] give [contextId] the same policy besides its route:
/// the scope of its direct connection ([effectiveDirectScopeFor]), its
/// strict rule, and which assigned sites load in it
/// ([_assignedSitesAllowedIn]). A change of any would otherwise pass on the
/// same proxies.
bool sameContextRules(
  ContainerRoutingSnapshot a,
  ContainerRoutingSnapshot b,
  String contextId,
) =>
    effectiveDirectScopeFor(a, contextId) ==
        effectiveDirectScopeFor(b, contextId) &&
    const ListEquality<String>().equals(
      a.strictContexts[contextId],
      b.strictContexts[contextId],
    ) &&
    const MapEquality<String, bool>().equals(
      _assignedSitesAllowedIn(a, contextId),
      _assignedSitesAllowedIn(b, contextId),
    );

/// Every site [snapshot] assigns to a context, with whether the extension
/// lets a navigation to it load in [contextId], mirroring its
/// `BackgroundMain.onBeforeRequest`: in a strict context only a site
/// assigned to one of the base contexts it enforces, elsewhere one assigned
/// to the same context ([_inSameContext]), and in the private one every
/// site. A site no snapshot assigns loads anywhere but in a strict context,
/// which the strict rule says.
Map<String, bool> _assignedSitesAllowedIn(
  ContainerRoutingSnapshot snapshot,
  String contextId,
) {
  final strict = snapshot.strictContexts[contextId];
  return {
    for (final MapEntry(key: site, value: assigned)
        in snapshot.siteAssignments.entries)
      site: strict != null
          ? strict.contains(assigned)
          : contextId == privateContextId ||
                _inSameContext(snapshot, assigned, contextId),
  };
}

/// Whether a site assigned to [assignedContextId] counts as in [contextId]
/// for [snapshot], mirroring the extension's
/// `Store.isSiteOriginInSameContext`: the same context, the same scope of a
/// direct connection, or else the same proxies, when both have some.
bool _inSameContext(
  ContainerRoutingSnapshot snapshot,
  String assignedContextId,
  String contextId,
) {
  if (assignedContextId == contextId) return true;
  final assignedScope = effectiveDirectScopeFor(snapshot, assignedContextId);
  final currentScope = effectiveDirectScopeFor(snapshot, contextId);
  if (assignedScope != null || currentScope != null) {
    return assignedScope != null && assignedScope == currentScope;
  }
  final assignedRelation = effectiveRelationFor(snapshot, assignedContextId);
  return assignedRelation.isNotEmpty &&
      const ListEquality<String>().equals(
        assignedRelation,
        effectiveRelationFor(snapshot, contextId),
      );
}

/// Whether [snapshot] decided [contextId]'s policy. Every context but an
/// isolated one is decided by any snapshot; an isolated one only by a snapshot
/// that lists it ([ContainerRoutingSnapshot.knownIsolationContexts]).
bool isContextKnown(ContainerRoutingSnapshot snapshot, String contextId) {
  if (!isIsolatedContextId(contextId)) return true;
  return snapshot.knownIsolationContexts.contains(contextId);
}

/// Assemble the routing snapshot from every input that feeds it.
///
/// Pure, so the whole of routing resolution — global mode, per-container
/// overrides, isolation aliases — is testable without an engine. Collections
/// come out in a deterministic order so that recomputing from unchanged inputs
/// produces an equal snapshot and pushes nothing.
///
/// [installedWebAppContainers] are the containers each installed web app's
/// isolation group was recorded in (`InstalledWebAppStorages`), read for a
/// group no tab carries.
ContainerRoutingSnapshot computeContainerRoutingSnapshot({
  required int? torSocksPort,
  required List<SingboxProxyRuntimeEndpoint> singboxEndpoints,
  required Map<String, String> singboxProfileNames,
  required ProxyRoutingSettings routingSettings,
  required List<ContainerDataWithCount> containers,
  required Map<String, Set<String>> isolationContextContainers,
  required List<SiteAssignment> siteAssignments,
  required Map<String, List<String>> strictContexts,
  required DecidedIsolationContexts decidedIsolationContexts,
  Map<String, Set<String?>> installedWebAppContainers = const {},
  Map<String, ProxyConnectionId?> isolationContextRoutes = const {},
  ProxyStartExpectation? startExpectation,
  void Function(String message)? onConflict,
}) {
  final proxies = <GeckoProxySettings>[
    if (torSocksPort != null)
      GeckoProxySettings(
        id: const TorProxyConnectionId().encode(),
        title: torBrand,
        type: 'socks',
        host: '127.0.0.1',
        port: torSocksPort,
        proxyDNS: true,
        doNotProxyLocal: true,
      ),
    for (final endpoint in singboxEndpoints)
      GeckoProxySettings(
        id: endpoint.profileId,
        title: singboxProfileNames[endpoint.profileId] ?? endpoint.profileId,
        type: 'socks',
        host: endpoint.host,
        port: endpoint.port,
        username: endpoint.username,
        password: endpoint.password,
        proxyDNS: true,
        doNotProxyLocal: true,
      ),
  ]..sort((a, b) => a.id.compareTo(b.id));

  final relations = <String, List<String>>{};
  final directScopes = <String, String>{};

  void applyAssignment(String contextId, ProxyAssignment assignment) {
    switch (assignment) {
      case ExplicitProxyAssignment(:final proxyId):
        relations[contextId] = [proxyId];
      case DirectProxyAssignment(:final scopeId):
        relations[contextId] = const [];
        directScopes[contextId] = scopeId;
      case InheritProxyAssignment():
        // No entry: the extension falls back to the general relation.
        break;
    }
  }

  // Private tabs never inherit the general relation, so an unset connection
  // simply leaves them direct.
  if (routingSettings.privateTabsProxyConnectionId case final privateProxy?) {
    relations[privateContextId] = [privateProxy.encode()];
  }

  switch (routingSettings.regularTabsMode) {
    case ProxyRegularTabRoutingMode.container:
      break;
    case ProxyRegularTabRoutingMode.all:
      if (routingSettings.regularTabsProxyConnectionId
          case final generalProxy?) {
        relations[generalContextId] = [generalProxy.encode()];
      }
  }

  // Where the general route is direct, a container that inherits it is a
  // direct one, and is scoped to itself as a bypassing container is. It is
  // routed the same either way: no relation and an empty one both resolve to
  // a direct connection while `general` has none. The scope is what lets its
  // isolated tabs, and a web app on their storage, count as the same context
  // for its site assignments; without it the extension cancelled them (D11).
  // Other inheriting containers keep scopes of their own, so none becomes
  // another's. App-link protection is unaffected: inherit and direct are both
  // unprotected while the general route is direct.
  final generalIsDirect = relations[generalContextId] == null;

  final assignmentByContainerId = <String, ProxyAssignment>{};
  final contextIdByContainerId = <String, String>{};
  ProxyAssignment scopedIn(String containerId) {
    final assignment = assignmentByContainerId[containerId]!;
    return generalIsDirect && assignment is InheritProxyAssignment
        ? ProxyAssignment.direct(contextIdByContainerId[containerId]!)
        : assignment;
  }

  for (final container in containers) {
    final contextId = container.metadata.contextualIdentity;
    if (contextId == null || contextId.isEmpty) continue;

    assignmentByContainerId[container.id] = resolveContainerAssignment(
      contextId: contextId,
      proxyConnectionId: container.metadata.proxyConnectionId,
      bypassGlobalProxy: container.metadata.bypassGlobalProxy,
    );
    contextIdByContainerId[container.id] = contextId;
    applyAssignment(contextId, scopedIn(container.id));
  }

  for (final MapEntry(key: isolationContextId, value: containerIds)
      in isolationContextContainers.entries) {
    final assignments = containerIds
        .map((containerId) => assignmentByContainerId[containerId])
        .nonNulls
        .toList();
    if (assignments.isEmpty) continue;

    // Collapsed as the containers resolve, unscoped. A group of one
    // container takes that container's scope too; a group of several takes
    // none of theirs, as either would let a tab of the other container load
    // the first one's sites without being sent there. The tabs of a group in
    // no container are not among its containers: the group's route, strict
    // rule and app-link protection go by the others, and so does its scope.
    final routing = resolveIsolationContextRouting(assignments);
    applyAssignment(
      isolationContextId,
      containerIds.length == 1 && assignments.length == 1
          ? scopedIn(containerIds.single)
          : routing.chosen,
    );

    if (routing.distinctAssignmentCount > 1) {
      // Isolation contexts can hold multiple containers; if they disagree on
      // routing, the alias is forced to pick one. Surface this so the user can
      // split the containers across isolation contexts.
      onConflict?.call(
        'Isolation context $isolationContextId has containers with multiple '
        'proxy routing assignments '
        '(${routing.assignmentLabels.join(', ')}); using ${routing.chosenLabel}',
      );
    }
  }

  // An installed web app's group no tab carries is launched with no row, and
  // falls back to the general route. Its install's record names where it
  // belongs: one container, whose scope it takes when that is a direct one
  // and the general route it falls back to is direct too, so its route is
  // that container's. Under a container's proxy its window would still take
  // the general route (PWA plan §7.2, option B), and that container's sites
  // stay refused rather than load over another route. A record of several
  // containers, or of one and none, names no owner.
  if (generalIsDirect) {
    for (final contextId in decidedIsolationContexts.webAppsWithoutTabs) {
      if (isolationContextContainers.containsKey(contextId)) continue;
      final recorded = installedWebAppContainers[contextId];
      if (recorded == null || recorded.length != 1) continue;
      final containerId = recorded.single;
      if (containerId == null ||
          !assignmentByContainerId.containsKey(containerId)) {
        continue;
      }
      if (scopedIn(containerId) case final DirectProxyAssignment direct) {
        applyAssignment(contextId, direct);
      }
    }
  }

  // Applied last, so an isolation group the user routed explicitly wins over
  // the assignment derived from its container above — including over the
  // conflict collapse, which is a guess where this is a decision.
  //
  // Entries for contexts no tab uses any more are applied too rather than
  // filtered: the set of live isolation contexts is not among the inputs this
  // snapshot waits on, and an inert relation routes nothing. They are pruned
  // when the group's last tab closes.
  for (final MapEntry(key: isolationContextId, value: proxyConnectionId)
      in isolationContextRoutes.entries) {
    applyAssignment(isolationContextId, switch (proxyConnectionId) {
      final proxy? => ProxyAssignment.explicit(proxy.encode()),
      // An explicit direct connection, scoped to the group itself so it
      // shares site assignments with no other direct context.
      null => ProxyAssignment.direct(isolationContextId),
    });
  }

  final liveProxyIds = {for (final proxy in proxies) proxy.id};
  final expectation = startExpectation ?? ProxyStartExpectation.none;

  return ContainerRoutingSnapshot(
    proxies: proxies,
    relations: relations,
    directScopes: directScopes,
    siteAssignments: {
      for (final assignment in siteAssignments)
        assignment.assignedSite.origin:
            assignment.contextualIdentity ?? generalContextId,
    },
    strictContexts: strictContexts,
    // Only relations that are *routed but not yet live*. A proxy that is
    // starting while nothing routes through it changes nothing, and one that is
    // already live is not waiting for anything.
    awaitingProxyIds: {
      for (final proxyIds in relations.values)
        for (final proxyId in proxyIds)
          if (!liveProxyIds.contains(proxyId) && expectation.covers(proxyId))
            proxyId,
    }.toList()..sort(),
    knownIsolationContexts: decidedIsolationContexts.known,
    heldIsolationContexts: decidedIsolationContexts.held,
  );
}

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
import 'dart:convert';
import 'dart:io';

import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:weblibre/features/proxy/domain/services/container_routing_snapshot.dart';

/// The fixture native's `RoutingResolution` and the extension's `Store` are
/// held to as well. See its README for why there are several readers.
const _fixturePath =
    '../../packages/flutter_mozilla_components/shared/routing/routing_verdicts.json';

/// A fixture snapshot as the app holds it.
ContainerRoutingSnapshot _snapshotFrom(Map<String, dynamic> json) {
  Map<String, List<String>> lists(Object? value) => {
    for (final MapEntry(:key, :value)
        in (value as Map<String, dynamic>? ?? {}).entries)
      key: (value as List<dynamic>).cast<String>(),
  };

  return ContainerRoutingSnapshot(
    proxies: [
      for (final proxy in json['proxies'] as List<dynamic>)
        GeckoProxySettings(
          id: (proxy as Map<String, dynamic>)['id'] as String,
          title: '',
          type: proxy['type'] as String,
          host: proxy['host'] as String,
          port: proxy['port'] as int,
          proxyDNS: true,
          doNotProxyLocal: proxy['doNotProxyLocal'] as bool,
        ),
    ],
    relations: lists(json['relations']),
    directScopes: (json['directScopes'] as Map<String, dynamic>)
        .cast<String, String>(),
    siteAssignments: (json['siteAssignments'] as Map<String, dynamic>)
        .cast<String, String>(),
    strictContexts: lists(json['strictContexts']),
    awaitingProxyIds:
        (json['awaitingProxies'] as List<dynamic>?)?.cast<String>() ?? [],
    knownIsolationContexts:
        (json['knownIsolationContexts'] as List<dynamic>?)?.cast<String>() ??
        const [],
  );
}

/// The verdict the other readers answer with, from what the app resolves.
///
/// [effectiveRelationFor] answers an empty list for no relation at all as
/// well as for an explicit direct one: both are a direct connection.
String _verdictFor(ContainerRoutingSnapshot snapshot, String contextId) {
  if (!isContextKnown(snapshot, contextId)) return 'UNKNOWN_ISOLATION';

  final relation = effectiveRelationFor(snapshot, contextId);
  if (relation.isEmpty) return 'DIRECT';

  final live = {for (final proxy in snapshot.proxies) proxy.id};
  if (relation.any(live.contains)) return 'LIVE';

  return relation.any(snapshot.awaitingProxyIds.contains)
      ? 'STARTING'
      : 'BLOCKED';
}

void main() {
  final fixture =
      jsonDecode(File(_fixturePath).readAsStringSync()) as Map<String, dynamic>;
  final cases = (fixture['cases'] as List<dynamic>)
      .cast<Map<String, dynamic>>();

  test('the shared fixture carries cases', () {
    expect(cases, isNotEmpty);
  });

  group('routing resolution parity with the extension and native', () {
    for (final verdictCase in cases) {
      test(verdictCase['name'] as String, () {
        final snapshot = _snapshotFrom(
          verdictCase['snapshot'] as Map<String, dynamic>,
        );
        final contextId = verdictCase['contextId'] as String;

        expect(_verdictFor(snapshot, contextId), verdictCase['expected']);
        if (verdictCase.containsKey('expectedRelation')) {
          expect(
            effectiveRelationFor(snapshot, contextId),
            (verdictCase['expectedRelation'] as List<dynamic>?) ?? const [],
          );
        }
        if (verdictCase.containsKey('expectedDirectScope')) {
          expect(
            effectiveDirectScopeFor(snapshot, contextId),
            verdictCase['expectedDirectScope'],
          );
        }
      });
    }
  });

  test('a snapshot without known isolation contexts knows none', () {
    final snapshot = ContainerRoutingSnapshot(
      proxies: [],
      relations: {
        generalContextId: ['tor'],
      },
      directScopes: {},
      siteAssignments: {},
      strictContexts: {},
    );

    expect(isContextKnown(snapshot, 'iso1_new'), isFalse);
    expect(_verdictFor(snapshot, 'iso1_new'), 'UNKNOWN_ISOLATION');
    expect(isContextKnown(snapshot, generalContextId), isTrue);
  });
}

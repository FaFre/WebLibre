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
import 'package:flutter_test/flutter_test.dart';
import 'package:weblibre/features/proxy/domain/services/container_routing_snapshot.dart';

ContainerRoutingSnapshot _snapshot({
  Map<String, List<String>> relations = const {},
  Map<String, String> siteAssignments = const {},
  Map<String, List<String>> strictContexts = const {},
}) => ContainerRoutingSnapshot(
  proxies: const [],
  relations: relations,
  directScopes: const {},
  siteAssignments: siteAssignments,
  strictContexts: strictContexts,
);

void main() {
  group('sameContextRules', () {
    test('a strict context whose base gained a site is not ruled the same: '
        'the site would be refused by the older snapshot', () {
      const strict = {
        'iso1_a': ['ctx-work'],
      };
      final installed = _snapshot(strictContexts: strict);
      final current = _snapshot(
        strictContexts: strict,
        siteAssignments: {'https://a.example': 'ctx-work'},
      );

      expect(sameContextRules(installed, current, 'iso1_a'), isFalse);
      expect(sameContextRules(current, current, 'iso1_a'), isTrue);
    });

    test('a strict context is ruled the same when a site it refuses either '
        'way moved between bases it does not enforce', () {
      const strict = {
        'iso1_a': ['ctx-work'],
      };

      expect(
        sameContextRules(
          _snapshot(
            strictContexts: strict,
            siteAssignments: {
              'https://a.example': 'ctx-work',
              'https://b.example': 'ctx-home',
            },
          ),
          _snapshot(
            strictContexts: strict,
            siteAssignments: {
              'https://a.example': 'ctx-work',
              'https://b.example': 'ctx-play',
            },
          ),
          'iso1_a',
        ),
        isTrue,
      );
    });

    test('a site moved to a container on another proxy is not ruled the '
        'same for a context that let it load', () {
      const relations = {
        'ctx-work': ['proxy-1'],
        'ctx-home': ['proxy-1'],
        'ctx-play': ['proxy-2'],
      };
      final installed = _snapshot(
        relations: relations,
        siteAssignments: {'https://a.example': 'ctx-home'},
      );
      final current = _snapshot(
        relations: relations,
        siteAssignments: {'https://a.example': 'ctx-play'},
      );

      // In work, a loads while it is home's (same proxy), not play's.
      expect(sameContextRules(installed, current, 'ctx-work'), isFalse);
    });

    test('a site moved between two containers on the same proxy is ruled '
        'the same: it loads in either', () {
      const relations = {
        'ctx-work': ['proxy-1'],
        'ctx-home': ['proxy-1'],
        'ctx-play': ['proxy-1'],
      };

      expect(
        sameContextRules(
          _snapshot(
            relations: relations,
            siteAssignments: {'https://a.example': 'ctx-home'},
          ),
          _snapshot(
            relations: relations,
            siteAssignments: {'https://a.example': 'ctx-play'},
          ),
          'ctx-work',
        ),
        isTrue,
      );
    });
  });
}

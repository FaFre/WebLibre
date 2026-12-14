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
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Colors;
import 'package:weblibre/features/geckoview/features/tabs/data/database/daos/tab.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/isolation_membership.dart';

void main() {
  IsolatedTabMembership tab(
    String tabId,
    String? containerId, {
    String contextId = 'iso',
    bool chosen = false,
    String? openedFrom,
    bool modePending = false,
  }) => (
    tabId: tabId,
    contextId: modePending ? null : contextId,
    containerId: containerId,
    chosen: chosen,
    engineOpenerId: openedFrom,
    closed: false,
    closes: null,
    settled: true,
  );

  final opened = IsolationHold(
    holdId: 'open:a',
    contextId: 'iso',
    containerId: 'proxied',
    lifetime: IsolationHoldLifetime.open,
    tabId: 'restarted',
  );
  const containers = {'proxied', 'opener'};

  group('isolationMembershipOf', () {
    test("counts an open's tab in the container the open named, not the one "
        'its row has', () {
      expect(
        isolationMembershipOf(
          [tab('restarted', 'opener')],
          [opened],
          containerIds: containers,
        ),
        {
          'iso': {'proxied'},
        },
      );
    });

    test('keeps the sibling of the context its row puts in the other '
        'container', () {
      expect(
        isolationMembershipOf(
          [tab('restarted', 'opener'), tab('sibling', 'opener')],
          [opened],
          containerIds: containers,
        ),
        {
          'iso': {'proxied', 'opener'},
        },
      );
    });

    test('counts what the engine opened from the tab, transitively and '
        'wherever it was filed, where the open named, also once the tab is '
        'gone', () {
      expect(
        isolationMembershipOf(
          [
            tab('restarted', 'opener'),
            tab('child', 'opener', openedFrom: 'restarted'),
            tab('grandchild', 'elsewhere', openedFrom: 'child'),
          ],
          [opened],
          containerIds: {...containers, 'elsewhere'},
        ),
        {
          'iso': {'proxied'},
        },
      );
      expect(
        isolationMembershipOf(
          [tab('child', 'opener', openedFrom: 'restarted')],
          [opened],
          containerIds: containers,
        ),
        {
          'iso': {'proxied'},
        },
      );
    });

    test('a window whose container the user chose goes by its row, and so '
        "does what it opened; one in another context is not the tab's", () {
      expect(
        isolationMembershipOf(
          [
            tab('restarted', 'opener'),
            tab('chosen', 'opener', openedFrom: 'restarted', chosen: true),
            tab('of-chosen', 'opener', openedFrom: 'chosen'),
            tab(
              'other-context',
              'opener',
              openedFrom: 'restarted',
              contextId: 'other',
            ),
          ],
          [opened],
          containerIds: containers,
        ),
        {
          'iso': {'proxied', 'opener'},
          'other': {'opener'},
        },
      );
    });

    test('walks through a window whose tab mode has not arrived, which '
        'routes nothing itself', () {
      expect(
        isolationMembershipOf(
          [
            tab('restarted', 'proxied'),
            tab(
              'pending',
              'opener',
              openedFrom: 'restarted',
              modePending: true,
            ),
            tab('grandchild', 'opener', openedFrom: 'pending'),
          ],
          [opened],
          containerIds: containers,
        ),
        {
          'iso': {'proxied'},
        },
      );
    });

    test("stops at the tab of another open, which goes by its own open's "
        'container', () {
      final other = IsolationHold(
        holdId: 'open:b',
        contextId: 'iso',
        containerId: 'elsewhere',
        lifetime: IsolationHoldLifetime.open,
        tabId: 'other-open',
      );
      expect(
        isolationMembershipOf(
          [
            tab('restarted', 'opener'),
            tab('other-open', 'opener', openedFrom: 'restarted'),
            tab('of-other', 'opener', openedFrom: 'other-open'),
          ],
          [opened, other],
          containerIds: {...containers, 'elsewhere'},
        ),
        {
          'iso': {'proxied', 'elsewhere'},
        },
      );
    });

    test('a decision that outlived its tab still ends its branch', () {
      expect(
        isolationMembershipOf(
          [
            (
              tabId: 'restarted',
              contextId: null,
              containerId: null,
              chosen: true,
              engineOpenerId: null,
              closed: true,
              closes: null,
              settled: true,
            ),
            tab('child', 'opener', openedFrom: 'restarted'),
          ],
          [opened],
          containerIds: containers,
        ),
        {
          'iso': {'opener'},
        },
      );
    });

    test('counts a row in no container in the container the open named', () {
      expect(
        isolationMembershipOf(
          [tab('restarted', null)],
          [opened],
          containerIds: containers,
        ),
        {
          'iso': {'proxied'},
        },
      );
    });

    test("goes by the row once the user chose the tab's container, or the "
        "open's container is gone", () {
      expect(
        isolationMembershipOf(
          [tab('restarted', 'opener', chosen: true)],
          [opened],
          containerIds: containers,
        ),
        {
          'iso': {'opener'},
        },
      );
      expect(
        isolationMembershipOf(
          [tab('restarted', 'opener')],
          [opened],
          containerIds: {'opener'},
        ),
        {
          'iso': {'opener'},
        },
      );
    });

    test('a hold of another context, or with no tab, stands in for no '
        'row', () {
      expect(
        isolationMembershipOf(
          [tab('restarted', 'opener', contextId: 'other')],
          [
            opened,
            IsolationHold(
              holdId: 'rowless:proxied:iso',
              contextId: 'iso',
              containerId: 'proxied',
              lifetime: IsolationHoldLifetime.process,
            ),
          ],
          containerIds: containers,
        ),
        {
          'other': {'opener'},
        },
      );
    });
  });

  group('OpenedTabs.windowsOf', () {
    test('walks what the engine opened from a tab, through windows whose '
        'container was decided and those whose tab mode has not arrived, '
        'and stops at another context and at the tab of another open', () {
      final rows = OpenedTabs([
        tab('decided', 'opener', chosen: true, openedFrom: 'closed'),
        tab('behind', 'opener', modePending: true, openedFrom: 'decided'),
        tab('elsewhere', 'opener', contextId: 'other', openedFrom: 'closed'),
        tab('beyond', 'opener', openedFrom: 'elsewhere'),
        tab('other-open', 'opener', openedFrom: 'closed'),
        tab('of-other', 'opener', openedFrom: 'other-open'),
      ]);

      expect([
        for (final window in rows.windowsOf(
          'closed',
          'iso',
          boundaries: {'other-open'},
        ))
          window.tabId,
      ], unorderedEquals(['decided', 'behind']));
      // The walk an open files by stops at the decided window.
      expect([
        for (final tab in rows.of('closed', 'iso')) tab.tabId,
      ], unorderedEquals(['decided', 'other-open', 'of-other']));
    });
  });

  group('strictWithIsolationContexts', () {
    ContainerData container(String id, String contextId) => ContainerData(
      id: id,
      name: id,
      color: Colors.blue,
      orderKey: id,
      metadata: ContainerMetadata.withDefaults(contextualIdentity: contextId),
    );
    final containers = [
      container('proxied', 'ctx-proxied'),
      container('opener', 'ctx-opener'),
    ];
    // The opener's container is strict: its own rule, and the one the raw
    // rows give an isolation context whose tab is filed with it.
    const strict = {
      'ctx-opener': ['ctx-opener'],
      'iso1_a': ['ctx-opener'],
    };

    test("drops a raw row's rule of an isolation context the corrected "
        'membership puts elsewhere', () {
      expect(
        strictWithIsolationContexts(strict, {
          'iso1_a': {'proxied'},
        }, containers),
        {
          'ctx-opener': ['ctx-opener'],
        },
      );
    });

    test("keeps the rule a sibling's membership in the strict container "
        'gives', () {
      expect(
        strictWithIsolationContexts(strict, {
          'iso1_a': {'proxied', 'opener'},
        }, containers),
        {
          'ctx-opener': ['ctx-opener'],
          'iso1_a': ['ctx-opener'],
        },
      );
    });

    test('drops a raw rule the membership has not caught up with yet', () {
      expect(strictWithIsolationContexts(strict, const {}, containers), {
        'ctx-opener': ['ctx-opener'],
      });
    });
  });

  group('decideIsolationContexts', () {
    IsolatedTabMembership row(
      String tabId,
      String? contextId, {
      String? containerId,
      bool settled = true,
    }) => (
      tabId: tabId,
      contextId: contextId,
      containerId: containerId,
      chosen: false,
      engineOpenerId: null,
      closed: false,
      closes: null,
      settled: settled,
    );

    IsolationHold hold(String contextId, String? containerId) => IsolationHold(
      holdId: 'hold:$contextId',
      contextId: contextId,
      containerId: containerId,
      lifetime: IsolationHoldLifetime.process,
    );

    test('decides a settled row, one in no container included, and not a '
        'placeholder the tab list sync wrote', () {
      final decided = decideIsolationContexts(
        tabs: [
          row('in-container', 'iso1_a', containerId: 'proxied'),
          row('in-none', 'iso1_b'),
          row('placeholder', 'iso1_c', settled: false),
          row('mode-pending', null),
          row('container-tab', 'ctx-opener', containerId: 'opener'),
        ],
        holds: const [],
        reserved: const [],
        webApps: const [],
      );

      expect(decided.known, ['iso1_a', 'iso1_b']);
      expect(decided.held, isEmpty);
    });

    test('decides what native holds, in no container too, and what an open '
        'reserved, and counts them held, a row of the same context '
        'included', () {
      final decided = decideIsolationContexts(
        tabs: [row('tab', 'iso1_a', containerId: 'proxied')],
        holds: [hold('iso1_a', 'opener'), hold('iso1_custom', null)],
        reserved: const ['iso1_open'],
        webApps: const [],
      );

      expect(decided.known, ['iso1_a', 'iso1_custom', 'iso1_open']);
      expect(decided.held, ['iso1_a', 'iso1_custom', 'iso1_open']);
    });

    test("decides an installed web app's context without counting it held, "
        'and leaves out contexts that are not isolated', () {
      final decided = decideIsolationContexts(
        tabs: const [],
        holds: const [],
        reserved: const [],
        webApps: const ['iso1_app', 'ctx-container'],
      );

      expect(decided.known, ['iso1_app']);
      expect(decided.held, isEmpty);
    });
  });
}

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

import 'package:drift/drift.dart' show ApplyInterceptor, Value;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart' show Colors;
import 'package:flutter_test/flutter_test.dart';
import 'package:weblibre/data/database/functions/lexo_rank_functions.dart';
import 'package:weblibre/data/database/functions/url_functions.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/daos/tab.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/database.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/opened_container_filing.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_source.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';

import '../../features/geckoview/held_writes.dart';

/// `TabDao.fileInOpenedContainer`: a restarted open's tab, filed by the tab
/// list's reconciliation with its opener, back in the container its open
/// named.
void main() {
  late TabDatabase db;
  late HeldWrites writes;

  setUp(() async {
    writes = HeldWrites.decisions();
    db = TabDatabase(
      NativeDatabase.memory(
        setup: (database) {
          registerLexorankFunctions(database);
          registerUrlFunctions(database);
        },
      ).interceptWith(writes),
    );

    for (final id in ['proxied', 'direct', 'elsewhere']) {
      await db.containerDao.addContainer(
        ContainerData(
          id: id,
          name: id,
          color: Colors.blue,
          orderKey: id,
          metadata: ContainerMetadata.withDefaults(contextualIdentity: id),
        ),
      );
    }
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> addTab(String id, {String? containerId, String? openerId}) {
    return db.tabDao.insertTab(
      id,
      source: TabSource.addedEvent,
      parentId: const Value.absent(),
      openerId: Value(openerId),
      containerId: containerId == null
          ? const Value.absent()
          : Value(containerId),
      tabMode: Value(TabMode.isolated('iso-new')),
    );
  }

  Future<String?> containerOf(String id) =>
      db.tabDao.getTabContainerId(id).getSingleOrNull();

  test('takes along what the engine opened from the tab, wherever it was '
      'filed, but not a window whose container the user chose, nor what '
      'that one opened', () async {
    await addTab('opener', containerId: 'direct');
    // Filed with its opener, as reconciliation does.
    await addTab('restarted', openerId: 'opener');
    await addTab('popup', openerId: 'restarted');
    await addTab('grandchild', openerId: 'popup', containerId: 'elsewhere');
    await addTab('chosen', openerId: 'restarted');
    await addTab('of-chosen', openerId: 'chosen');
    await db.tabDao.recordingContainerChoices({
      'chosen',
    }, () => db.tabDao.assignContainer('chosen', containerId: 'elsewhere'));
    expect(await containerOf('restarted'), 'direct');
    expect(await containerOf('popup'), 'direct');

    expect(
      await db.tabDao.fileInOpenedContainer('restarted', 'iso-new', 'proxied'),
      OpenedContainerFiling.filed,
    );

    expect(await containerOf('restarted'), 'proxied');
    // Run in the restarted tab's context.
    expect(await containerOf('popup'), 'proxied');
    expect(await containerOf('grandchild'), 'proxied');
    // The user's choice, and what that window opened.
    expect(await containerOf('chosen'), 'elsewhere');
    expect(await containerOf('of-chosen'), 'direct');
    // The opener runs in its own context.
    expect(await containerOf('opener'), 'direct');
  });

  test(
    'takes along what the tab opened once the tab itself is closed',
    () async {
      await addTab('opener', containerId: 'direct');
      await addTab('restarted', openerId: 'opener');
      await addTab('popup', openerId: 'restarted');
      await (db.delete(
        db.tab,
      )..where((tab) => tab.id.equals('restarted'))).go();

      expect(
        await db.tabDao.fileInOpenedContainer(
          'restarted',
          'iso-new',
          'proxied',
        ),
        OpenedContainerFiling.filed,
      );

      expect(await containerOf('popup'), 'proxied');
    },
  );

  test('files a tab in no container', () async {
    await addTab('restarted');

    expect(
      await db.tabDao.fileInOpenedContainer('restarted', 'iso-new', 'proxied'),
      OpenedContainerFiling.filed,
    );

    expect(await containerOf('restarted'), 'proxied');
  });

  test('leaves a tab whose container the user chose since', () async {
    await addTab('opener', containerId: 'direct');
    await addTab('restarted', openerId: 'opener');
    await db.tabDao.recordingContainerChoices({
      'restarted',
    }, () => db.tabDao.assignContainer('restarted', containerId: 'elsewhere'));

    expect(
      await db.tabDao.fileInOpenedContainer('restarted', 'iso-new', 'proxied'),
      OpenedContainerFiling.superseded,
    );

    expect(await containerOf('restarted'), 'elsewhere');
  });

  test('records the choice of a move only for a tab it took elsewhere, and '
      'forgets it once no open names the tab', () async {
    await addTab('moved', containerId: 'direct');
    await addTab('stayed', containerId: 'direct');
    Future<List<String>> chosen() async => [
      for (final row in await db.tabDao.isolatedMemberships().get())
        if (row.chosen) row.tabId,
    ];

    await db.tabDao.recordingContainerChoices({
      'moved',
      'stayed',
    }, () => db.tabDao.assignContainer('moved', containerId: 'elsewhere'));
    expect(await chosen(), ['moved']);

    await db.tabDao.forgetContainerChoices(
      except: {'moved'},
      among: await db.tabDao.containerChoiceRevisions(),
    );
    expect(await chosen(), ['moved']);
    await db.tabDao.forgetContainerChoices(
      except: const {},
      among: await db.tabDao.containerChoiceRevisions(),
    );
    expect(await chosen(), isEmpty);
  });

  test('forgets no choice recorded after the choices it forgets among were '
      'read: a move that recorded it read the tabs later', () async {
    await addTab('earlier', containerId: 'direct');
    await addTab('later', containerId: 'direct');
    await db.tabDao.recordingContainerChoices({
      'earlier',
    }, () => db.tabDao.assignContainer('earlier', containerId: 'elsewhere'));
    final among = await db.tabDao.containerChoiceRevisions();
    expect(among, {'earlier': 0});
    await db.tabDao.recordingContainerChoices({
      'later',
    }, () => db.tabDao.assignContainer('later', containerId: 'elsewhere'));

    await db.tabDao.forgetContainerChoices(except: const {}, among: among);

    expect(await db.tabDao.isContainerChosen('earlier'), isFalse);
    expect(await db.tabDao.isContainerChosen('later'), isTrue);
  });

  test(
    "forgets no decision a tab's later move recorded after the decisions "
    'it forgets among were read: that move gave it the next revision',
    () async {
      await addTab('moved', containerId: 'direct');
      await addTab('stayed', containerId: 'direct');
      for (final tabId in ['moved', 'stayed']) {
        await db.tabDao.recordingContainerChoices({
          tabId,
        }, () => db.tabDao.assignContainer(tabId, containerId: 'elsewhere'));
      }
      final among = await db.tabDao.containerChoiceRevisions();
      expect(among, {'moved': 0, 'stayed': 0});
      // Moved again: its decision is there already.
      await db.tabDao.recordingContainerChoices({
        'moved',
      }, () => db.tabDao.assignContainer('moved', containerId: 'proxied'));
      expect(await db.tabDao.containerChoiceRevisions(), {
        'moved': 1,
        'stayed': 0,
      });

      await db.tabDao.forgetContainerChoices(except: const {}, among: among);

      expect(await db.tabDao.isContainerChosen('moved'), isTrue);
      expect(await db.tabDao.isContainerChosen('stayed'), isFalse);
    },
  );

  test("leaves a tab of another open, and what it opened, to that open's "
      'container', () async {
    await addTab('opener', containerId: 'direct');
    await addTab('restarted', openerId: 'opener');
    await addTab('other-open', openerId: 'restarted');
    await addTab('of-other', openerId: 'other-open');

    expect(
      await db.tabDao.fileInOpenedContainer(
        'restarted',
        'iso-new',
        'proxied',
        boundaries: {'restarted', 'other-open'},
      ),
      OpenedContainerFiling.filed,
    );

    expect(await containerOf('restarted'), 'proxied');
    expect(await containerOf('other-open'), 'direct');
    expect(await containerOf('of-other'), 'direct');
  });

  test('records that its open decided the filed tab, which outlives the '
      "tab's row until forgotten", () async {
    await addTab('opener', containerId: 'direct');
    await addTab('restarted', openerId: 'opener');
    await addTab('popup', openerId: 'restarted');

    Future<IsolatedTabMembership?> membershipOf(String tabId) async => {
      for (final row in await db.tabDao.isolatedMemberships().get())
        row.tabId: row,
    }[tabId];

    await db.tabDao.fileInOpenedContainer('restarted', 'iso-new', 'proxied');
    expect(await db.tabDao.isContainerChosen('restarted'), isTrue);
    expect(await membershipOf('restarted'), (
      tabId: 'restarted',
      contextId: 'iso-new',
      containerId: 'proxied',
      chosen: true,
      engineOpenerId: 'opener',
      closed: false,
      closes: 0,
      settled: true,
    ));

    await (db.delete(db.tab)..where((tab) => tab.id.equals('restarted'))).go();
    expect(await db.tabDao.isContainerChosen('restarted'), isTrue);
    // What the routing reads keeps the decision, of a tab that closed, with
    // the container its row had when it went.
    expect(await membershipOf('restarted'), (
      tabId: 'restarted',
      contextId: null,
      containerId: 'proxied',
      chosen: true,
      engineOpenerId: null,
      closed: true,
      closes: 1,
      settled: true,
    ));
    // Its windows stay where they were filed: it ends their branch.
    expect(
      await db.tabDao.fileInOpenedContainer('restarted', 'iso-new', 'direct'),
      OpenedContainerFiling.superseded,
    );
    expect(await containerOf('popup'), 'proxied');

    await db.tabDao.forgetContainerChoices(
      except: const {},
      among: await db.tabDao.containerChoiceRevisions(),
    );
    expect(await db.tabDao.isContainerChosen('restarted'), isFalse);
  });

  test(
    'keeps the container a decided tab was moved to when its row went',
    () async {
      await addTab('opener', containerId: 'direct');
      await addTab('restarted', openerId: 'opener');
      await db.tabDao.fileInOpenedContainer('restarted', 'iso-new', 'proxied');
      await db.tabDao.recordingContainerChoices(
        {'restarted'},
        () => db.tabDao.assignContainer('restarted', containerId: 'elsewhere'),
      );
      expect(await db.tabDao.closedDecisionOf('restarted'), isNull);

      await (db.delete(
        db.tab,
      )..where((tab) => tab.id.equals('restarted'))).go();
      expect(await db.tabDao.closedDecisionOf('restarted'), (
        containerId: 'elsewhere',
        closes: 1,
      ));
      await db.tabDao.forgetContainerChoices(
        except: const {},
        among: await db.tabDao.containerChoiceRevisions(),
      );
      expect(await db.tabDao.closedDecisionOf('restarted'), isNull);
    },
  );

  test('files a tab in no container late only while its row still names '
      'none and its container was not decided', () async {
    await addTab('late');
    await addTab('moved', containerId: 'elsewhere');
    await addTab('chosen');
    await db.tabDao.recordingContainerChoices({
      'chosen',
    }, () => db.tabDao.assignContainer('chosen', containerId: 'direct'));
    await db.tabDao.assignContainer('chosen', containerId: null);

    expect(await db.tabDao.fileUnassignedTab('late', 'proxied'), isTrue);
    expect(await db.tabDao.fileUnassignedTab('moved', 'proxied'), isFalse);
    expect(await db.tabDao.fileUnassignedTab('chosen', 'proxied'), isFalse);

    expect(await containerOf('late'), 'proxied');
    expect(await containerOf('moved'), 'elsewhere');
    expect(await containerOf('chosen'), isNull);
  });

  test('hands over a closed decision after the close it was checked for '
      'only, and a later close keeps its container again', () async {
    await addTab('opener', containerId: 'direct');
    await addTab('restarted', openerId: 'opener');
    await db.tabDao.fileInOpenedContainer('restarted', 'iso-new', 'proxied');
    Future<void> close() =>
        (db.delete(db.tab)..where((tab) => tab.id.equals('restarted'))).go();

    await close();
    final first = (await db.tabDao.checkClosedDecision('restarted'))!;
    expect((first.containerId, first.closes), ('proxied', 1));

    // Reopened by an undo, moved, then closed again: what was learned of
    // the first close settles nothing.
    await addTab('restarted', containerId: 'elsewhere');
    expect(
      await db.tabDao.handOverClosedDecision(
        'restarted',
        first,
        stillAsChecked: _asChecked,
      ),
      isFalse,
    );
    await close();
    expect(
      await db.tabDao.handOverClosedDecision(
        'restarted',
        first,
        stillAsChecked: _asChecked,
      ),
      isFalse,
    );
    expect(await db.tabDao.closedDecisionOf('restarted'), (
      containerId: 'elsewhere',
      closes: 2,
    ));

    final second = (await db.tabDao.checkClosedDecision('restarted'))!;
    expect((second.containerId, second.closes), ('elsewhere', 2));
    expect(
      await db.tabDao.handOverClosedDecision(
        'restarted',
        second,
        stillAsChecked: _asChecked,
      ),
      isTrue,
    );
    expect(await db.tabDao.closedDecisionOf('restarted'), (
      containerId: null,
      closes: 2,
    ));
  });

  test('hands over a closed decision for its last check only, whether that '
      "one's answer is in or not", () async {
    await addTab('restarted', containerId: 'proxied');
    await db.tabDao.recordOpensDecided(['restarted']);
    await (db.delete(db.tab)..where((tab) => tab.id.equals('restarted'))).go();

    final earlier = (await db.tabDao.checkClosedDecision('restarted'))!;
    final later = (await db.tabDao.checkClosedDecision('restarted'))!;
    expect(later.check, greaterThan(earlier.check));
    expect(
      await db.tabDao.handOverClosedDecision(
        'restarted',
        earlier,
        stillAsChecked: _asChecked,
      ),
      isFalse,
    );
    expect(await db.tabDao.closedDecisionOf('restarted'), (
      containerId: 'proxied',
      closes: 1,
    ));

    // What the later check found no longer holds once the write is made:
    // nothing is kept of it.
    var asked = false;
    expect(
      await db.tabDao.handOverClosedDecision(
        'restarted',
        later,
        stillAsChecked: () async {
          asked = true;
          return false;
        },
      ),
      isFalse,
    );
    expect(asked, isTrue);
    expect(await db.tabDao.closedDecisionOf('restarted'), (
      containerId: 'proxied',
      closes: 1,
    ));

    expect(
      await db.tabDao.handOverClosedDecision(
        'restarted',
        later,
        stillAsChecked: _asChecked,
      ),
      isTrue,
    );
  });

  test("records an open's decision only for a tab whose row is there when "
      'the record lands: one closed first gets none', () async {
    await addTab('opened', containerId: 'proxied');
    final held = writes.held = Completer<void>();
    final recording = db.tabDao.recordOpensDecided(['opened']);
    await pumpEventQueue();
    expect(writes.heldBack, 1);

    await (db.delete(db.tab)..where((tab) => tab.id.equals('opened'))).go();
    held.complete();
    await recording;

    expect(await db.tabDao.isContainerChosen('opened'), isFalse);
    expect(await db.tabDao.closedDecisionOf('opened'), isNull);
  });

  test('records with its close that the open of a tab with no decision '
      'decided the container it named, keeps a decision made before, and '
      'counts the closes from then on', () async {
    await addTab('opened', containerId: 'proxied');
    Future<void> close() =>
        (db.delete(db.tab)..where((tab) => tab.id.equals('opened'))).go();

    // Nothing while its row is there, nor without the container its open
    // named.
    expect(
      await db.tabDao.checkClosedDecision(
        'opened',
        openedIn: (containerId: 'proxied'),
      ),
      isNull,
    );
    await close();
    expect(await db.tabDao.checkClosedDecision('opened'), isNull);
    expect(await db.tabDao.isContainerChosen('opened'), isFalse);

    final first = (await db.tabDao.checkClosedDecision(
      'opened',
      openedIn: (containerId: 'proxied'),
    ))!;
    expect((first.containerId, first.closes), ('proxied', 0));
    final again = (await db.tabDao.checkClosedDecision(
      'opened',
      openedIn: (containerId: 'elsewhere'),
    ))!;
    expect((again.containerId, again.closes), ('proxied', 0));

    // Undone, moved, and closed again: what was learned of the first close
    // settles nothing, and the move stands.
    await addTab('opened', containerId: 'elsewhere');
    await close();
    expect(
      await db.tabDao.handOverClosedDecision(
        'opened',
        again,
        stillAsChecked: _asChecked,
      ),
      isFalse,
    );
    final second = (await db.tabDao.checkClosedDecision(
      'opened',
      openedIn: (containerId: 'proxied'),
    ))!;
    expect((second.containerId, second.closes), ('elsewhere', 1));
  });

  test('raises a placeholder the tab list sync wrote to an event row as it '
      "records its open's decision, and leaves other rows' sources", () async {
    await db.tabDao.insertTab(
      'placeholder',
      source: TabSource.syncEvent,
      parentId: const Value.absent(),
      tabMode: Value(TabMode.isolated('iso-new')),
    );
    await db.tabDao.insertTab(
      'manual',
      source: TabSource.manual,
      parentId: const Value.absent(),
      tabMode: Value(TabMode.isolated('iso-new')),
    );

    await db.tabDao.recordOpensDecided(['placeholder', 'manual']);

    expect(await db.tabDao.getTabSource('placeholder'), TabSource.addedEvent);
    expect(await db.tabDao.getTabSource('manual'), TabSource.manual);
    expect(await db.tabDao.isContainerChosen('placeholder'), isTrue);
  });

  test('records with its close that an open in no container decided none, '
      'so that its hold can be handed over', () async {
    await addTab('opened');
    await (db.delete(db.tab)..where((tab) => tab.id.equals('opened'))).go();

    final check = (await db.tabDao.checkClosedDecision(
      'opened',
      openedIn: (containerId: null),
    ))!;
    expect((check.containerId, check.closes), (null, 0));
    expect(await db.tabDao.isContainerChosen('opened'), isTrue);
    expect(
      await db.tabDao.handOverClosedDecision(
        'opened',
        check,
        stillAsChecked: _asChecked,
      ),
      isTrue,
    );
  });

  test('writes nothing when the container is gone', () async {
    await addTab('restarted', containerId: 'direct');

    expect(
      await db.tabDao.fileInOpenedContainer('restarted', 'iso-new', 'gone'),
      OpenedContainerFiling.containerGone,
    );

    expect(await containerOf('restarted'), 'direct');
  });

  test("a placeholder the user moved before its tab's added event keeps "
      'their container and place when the event raises it, and takes the '
      "rest of the event's", () async {
    await addTab('opener', containerId: 'direct');
    await addTab('p', containerId: 'elsewhere');
    // The tab list's sync writes the window before its event comes.
    await db.tabDao.insertTab(
      'window',
      source: TabSource.syncEvent,
      parentId: const Value(null),
    );
    await db.tabDao.recordingContainerChoices({
      'window',
    }, () => db.tabDao.assignContainer('window', containerId: 'elsewhere'));
    Future<String?> orderKey() async => {
      for (final entry in await db.tabDao.getTabOrderKeys().get())
        entry.key: entry.value,
    }['window'];
    final placed = await orderKey();

    // The event names the container of the click it was opened for.
    await db.tabDao.insertTab(
      'window',
      source: TabSource.addedEvent,
      parentId: const Value('opener'),
      containerId: const Value('direct'),
      orderKey: const Value('0|zzzzzz:'),
      url: Value(Uri.parse('https://window.example/')),
      tabMode: Value(TabMode.isolated('iso-new')),
    );

    expect(await containerOf('window'), 'elsewhere');
    expect(await orderKey(), placed);
    expect(
      await db.tabDao.getTabMode('window').getSingleOrNull(),
      TabMode.isolated('iso-new'),
    );
    final row = await (db.select(
      db.tab,
    )..where((tab) => tab.id.equals('window'))).getSingle();
    expect(row.parentId, isNull);
    expect(row.source, TabSource.addedEvent);
    expect(row.url, Uri.parse('https://window.example/'));
  });

  test('tabIdsChosenOutside answers for more tabs than one statement can '
      'bind', () async {
    await addTab('first', containerId: 'direct');
    await addTab('last', containerId: 'direct');
    await addTab('kept', containerId: 'direct');
    await db.tabDao.recordingContainerChoices(
      {'first', 'last', 'kept'},
      () async {
        await db.tabDao.assignContainer('first', containerId: 'elsewhere');
        await db.tabDao.assignContainer('last', containerId: 'elsewhere');
      },
    );

    // A container deletion asks about every tab of its isolation groups at
    // once: more than SQLite's bound-variable limit (32766), with the tabs
    // the user moved out at both ends.
    final tabIds = [
      'first',
      for (var i = 0; i < 40000; i++) 'gone-$i',
      'kept',
      'last',
    ];
    expect(await db.tabDao.tabIdsChosenOutside('direct', tabIds), {
      'first',
      'last',
    });
  });
  test('gives the tabs it files order keys of their own behind the '
      "container's tabs", () async {
    // Both appended to an empty list: the same middle rank.
    await addTab('first', containerId: 'proxied');
    await addTab('restarted');
    final first =
        (await db.tabDao.getTabDataById('first').getSingleOrNull())!.orderKey;
    expect(
      (await db.tabDao.getTabDataById('restarted').getSingleOrNull())!.orderKey,
      first,
    );

    await db.tabDao.fileInOpenedContainer('restarted', 'iso-new', 'proxied');

    final filed =
        (await db.tabDao.getTabDataById('restarted').getSingleOrNull())!
            .orderKey;
    expect(filed.compareTo(first), greaterThan(0));
  });

  test(
    'a popup whose parent a resync linked late goes with its opener',
    () async {
      await addTab('restarted', containerId: 'direct');
      // Its add event was missed: the tab list's sync gave it a row, without
      // its opener.
      await db.tabDao.insertTab(
        'popup',
        source: TabSource.syncEvent,
        parentId: const Value.absent(),
        containerId: const Value('direct'),
        tabMode: Value(TabMode.isolated('iso-new')),
      );

      expect(
        await db.tabDao.seedParentFromEngineState(
          childId: 'popup',
          parentId: 'restarted',
          contextId: 'iso-new',
        ),
        isTrue,
      );
      expect(
        (await db.tabDao.getTabDataById('popup').getSingleOrNull())!
            .engineOpenerId,
        'restarted',
      );

      await db.tabDao.fileInOpenedContainer('restarted', 'iso-new', 'proxied');

      expect(await containerOf('popup'), 'proxied');
    },
  );
}

/// What a check found still holds when its hand-over lands.
Future<bool> _asChecked() async => true;

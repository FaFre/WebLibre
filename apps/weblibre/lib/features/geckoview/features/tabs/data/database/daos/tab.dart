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
import 'package:drift/drift.dart';
import 'package:lexo_rank/lexo_rank.dart';
import 'package:nullability/nullability.dart';
import 'package:weblibre/features/geckoview/domain/entities/states/tab.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/daos/tab.drift.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/database.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/definitions.drift.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/projections/tab_summary.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/child_tab_placement.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/opened_container_filing.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_source.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/tab_query_result.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/tab_summary.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/tab_parent_change.dart';

class SyncTabsResult {
  /// The isolation contexts of the deleted rows, each with the containers of
  /// its deleted rows (null for rows in none).
  final Map<String, Set<String?>> deletedIsolationContainers;
  final int deletedCount;

  const SyncTabsResult({
    required this.deletedIsolationContainers,
    required this.deletedCount,
  });
}

/// A tab's context and container, as its row has them, whether its container
/// was decided after the open that created the tab, and the tab the engine
/// opened it from (`engine_opener_id`), whose context it runs in
/// (`TabDao.isolatedMemberships`). [contextId] is null for a tab whose tab
/// mode has not arrived, and for the decision of a tab without a row:
/// [closed], always [chosen]. [closes] counts how often the row of a tab
/// whose container was decided went while its decision was kept, which
/// tells one close from the next after an undo; null without a decision.
/// [settled] is false only for a placeholder the tab list sync wrote before
/// anything said the tab's container: its context, if it has one, is not
/// decided by it.
typedef IsolatedTabMembership = ({
  String tabId,
  String? contextId,
  String? containerId,
  bool chosen,
  String? engineOpenerId,
  bool closed,
  int? closes,
  bool settled,
});

/// A check of what runs on after a tab closed with its container decided
/// (`TabDao.checkClosedDecision`): the container its row had when it went,
/// which close that was, and which check this is of the tab's decision.
typedef ClosedDecisionCheck = ({String? containerId, int closes, int check});

@DriftAccessor()
class TabDao extends DatabaseAccessor<TabDatabase> with $TabDaoMixin {
  final _undoHistory = <String, TabData>{};
  final _pendingParentIds = <String, String>{};
  Timer? _clearHistoryTimer;

  /// The row [tabId] gets back if an undo reopens it within a few seconds of
  /// its row going ([syncTabs]); null once that passed, or for a tab whose
  /// row did not go.
  TabData? undoRowOf(String tabId) => _undoHistory[tabId];

  static const closedTabTombstoneTtl = Duration(hours: 24);

  /// How many closed tabs' containers [_recordClosedTabContainers] keeps. The
  /// engine's list holds ten; the margin covers closes it never keeps.
  static const closedTabContainerLimit = 1000;

  /// Soft cap for stored extracted/full content bytes (UTF-16 code units).
  /// The trigram FTS index expansion is roughly 5–10x the source size, so an
  /// uncapped multi-MB page DOM blows up the shadow tables disproportionately.
  /// Anything above the cap is truncated at write time; the tail is rarely
  /// useful for in-page text search anyway.
  static const _contentSizeCap = 256 * 1024;

  static String? _capContent(String? value) {
    if (value == null) return null;
    if (value.length <= _contentSizeCap) return value;
    return value.substring(0, _contentSizeCap);
  }

  TabDao(super.db);

  UpdateStatement<Tab, TabData> _updateByIdStatement(String id) =>
      db.tab.update()..where((t) => t.id.equals(id));

  /// The full row, page text included. Only for the one caller that renders
  /// stored content ([showContentSelectionDialog]); everything that lists or
  /// watches tabs wants [TabSummary] instead — see that class for why.
  SingleOrNullSelectable<TabData> getTabDataById(String id) =>
      db.tab.select()..where((t) => t.id.equals(id));

  /// A `selectOnly` over [tabSummaryColumns], mapped to [TabSummary].
  ///
  /// [refine] adds the `where`/`orderBy`/`limit` — a callback rather than a
  /// cascade on the return value, because mapping has to come last.
  JoinedSelectStatement<Tab, TabData> _tabSummaryQuery(
    void Function(JoinedSelectStatement<Tab, TabData> query) refine,
  ) {
    final query = selectTabSummaries(this, db.tab);
    refine(query);
    return query;
  }

  Selectable<TabSummary> _tabSummaries(
    void Function(JoinedSelectStatement<Tab, TabData> query) refine,
  ) => _tabSummaryQuery(refine).map((row) => readTabSummary(row, db.tab));

  /// [getTabDataById] without the content columns.
  SingleOrNullSelectable<TabSummary> getTabSummaryById(String id) =>
      _tabSummaryQuery(
        (q) => q..where(db.tab.id.equals(id)),
      ).map((row) => readTabSummary(row, db.tab));

  SingleOrNullSelectable<TabMode> getTabMode(String tabId) {
    final query = selectOnly(db.tab)
      ..addColumns([db.tab.tabMode, db.tab.isolationContextId])
      ..where(db.tab.id.equals(tabId));

    return query.map(
      (row) => TabMode.fromDbValue(
        row.readWithConverter(db.tab.tabMode)!,
        isolationContextId: row.read(db.tab.isolationContextId),
      ),
    );
  }

  SingleOrNullSelectable<String?> getTabIsolationContextId(String tabId) {
    final query = selectOnly(db.tab)
      ..addColumns([db.tab.isolationContextId])
      ..where(db.tab.id.equals(tabId));

    return query.map((row) => row.read(db.tab.isolationContextId));
  }

  Selectable<String> getAllTabIds() {
    final query = selectOnly(db.tab)
      ..addColumns([db.tab.id])
      ..orderBy([OrderingTerm.asc(db.tab.orderKey)]);

    return query.map((row) => row.read(db.tab.id)!);
  }

  /// Validates multiple tab IDs and returns only those that exist in the database.
  Selectable<String> getExistingTabIds(Iterable<String> tabIds) {
    final query = selectOnly(db.tab)
      ..addColumns([db.tab.id])
      ..where(db.tab.id.isIn(tabIds));

    return query.map((row) => row.read(db.tab.id)!);
  }

  /// Every isolated tab, every tab with no context yet that the engine opened
  /// or whose container was decided after its open, and every decision of a
  /// tab with no row (`isolatedTabMemberships`), by
  /// tab id: what the routing reads the isolation contexts from
  /// (`isolatedContextContainerMap`).
  Selectable<IsolatedTabMembership> isolatedMemberships() =>
      db.definitionsDrift.isolatedTabMemberships().map(
        (row) => (
          tabId: row.tabId,
          contextId: row.contextId,
          containerId: row.containerId,
          chosen: row.chosen,
          engineOpenerId: row.engineOpenerId,
          closed: row.closed,
          closes: row.closes,
          settled: row.settled,
        ),
      );

  /// Whether the container of [tabId] was decided after its open
  /// (`open_container_choice`), the tab's row there or not.
  Future<bool> isContainerChosen(String tabId) async =>
      await _choiceOf(tabId) != null;

  /// [tabId]'s decision of its container after its open, if there is one.
  Future<OpenContainerChoiceData?> _choiceOf(String tabId) => (select(
    db.openContainerChoice,
  )..where((choice) => choice.tabId.equals(tabId))).getSingleOrNull();

  /// Those of [tabIds] whose container was decided after their open
  /// ([isContainerChosen]) to be another than [containerId]: their row is
  /// elsewhere, or in none, or went from elsewhere. The user moved them out
  /// before their tab mode arrived, so no row may yet carry the isolation
  /// context they run in to show that its group is shared.
  ///
  /// Read in slices, in one transaction: a container deletion asks about
  /// every tab of its isolation groups at once, which can be more ids than
  /// one `IN (?, ?, …)` may bind (as `VisitContainerDao.relationsForCanonicalUrls`).
  Future<Set<String>> tabIdsChosenOutside(
    String containerId,
    Iterable<String> tabIds,
  ) async {
    final ids = tabIds.toSet();
    if (ids.isEmpty) return const {};
    // Well under SQLite's SQLITE_MAX_VARIABLE_NUMBER (999 on older builds,
    // 32766 on newer ones).
    const sliceSize = 500;
    final choice = db.openContainerChoice;
    return await transaction(() async {
      final chosenOutside = <String>{};
      for (final slice in ids.slices(sliceSize)) {
        final query =
            selectOnly(
                choice,
              ).join([leftOuterJoin(db.tab, db.tab.id.equalsExp(choice.tabId))])
              ..addColumns([choice.tabId, choice.containerId, db.tab.id])
              ..addColumns([db.tab.containerId])
              ..where(choice.tabId.isIn(slice));
        for (final row in await query.get()) {
          // A row that went leaves the container it had with the decision
          // (`open_container_choice_keeps_container`).
          if ((row.read(db.tab.id) == null
                  ? row.read(choice.containerId)
                  : row.read(db.tab.containerId)) !=
              containerId) {
            chosenOutside.add(row.read(choice.tabId)!);
          }
        }
      }
      return chosenOutside;
    });
  }

  /// Runs [move], which moves rows between containers at the user's request,
  /// in one transaction with the record of which of [tabIds] it took to
  /// another container (`open_container_choice`): tabs whose open an earlier
  /// Dart run did not see through, whose container the move decides from now
  /// on rather than the one their open named ([fileInOpenedContainer]). A
  /// tab decided already gets the next revision of its decision, which a
  /// pruning that read the one before leaves ([forgetContainerChoices]).
  Future<T> recordingContainerChoices<T>(
    Set<String> tabIds,
    Future<T> Function() move,
  ) {
    if (tabIds.isEmpty) return move();
    return transaction(() async {
      Future<Map<String, String?>> containers() =>
          getTabsContainerId(tabIds).get().then(Map.fromEntries);
      final before = await containers();
      final result = await move();
      final after = await containers();
      final chosen = [
        for (final MapEntry(key: tabId, value: containerId) in after.entries)
          if (before[tabId] != containerId)
            OpenContainerChoiceCompanion.insert(tabId: tabId),
      ];
      if (chosen.isNotEmpty) {
        await batch((batch) {
          for (final choice in chosen) {
            batch.insert(
              db.openContainerChoice,
              choice,
              onConflict:
                  DoUpdate<OpenContainerChoice, OpenContainerChoiceData>(
                    (old) => OpenContainerChoiceCompanion.custom(
                      revision: old.revision + const Constant(1),
                    ),
                  ),
            );
          }
        });
      }
      return result;
    });
  }

  /// The revision of each container decision (`open_container_choice`), by
  /// tab, with a row or not.
  Future<Map<String, int>> containerChoiceRevisions() async => {
    for (final choice in await select(db.openContainerChoice).get())
      choice.tabId: choice.revision,
  };

  /// Forgets the container decisions [among] of every tab but [except], with
  /// a row or not: no open native holds names them, nor what they were
  /// opened from, any more. [among] is what [containerChoiceRevisions] read
  /// before the caller read [except]. A decision recorded since stays,
  /// whatever its tab, as a move that recorded it read the tabs after the
  /// caller did: a tab's first, or a later one, which gave its decision the
  /// next revision ([recordingContainerChoices]).
  Future<void> forgetContainerChoices({
    required Set<String> except,
    required Map<String, int> among,
  }) async {
    // By revision, which few decisions differ in, rather than one term a
    // tab.
    final byRevision = <int, List<String>>{};
    for (final MapEntry(key: tabId, value: revision) in among.entries) {
      (byRevision[revision] ??= []).add(tabId);
    }
    if (byRevision.isEmpty) return;
    await (delete(db.openContainerChoice)..where(
          (choice) =>
              choice.tabId.isNotIn(except) &
              Expression.or([
                for (final MapEntry(key: revision, value: tabIds)
                    in byRevision.entries)
                  choice.revision.equals(revision) & choice.tabId.isIn(tabIds),
              ]),
        ))
        .go();
  }

  /// Tab [tabId], created by an open native holds [contextId] for, and what
  /// the engine opened from it, transitively (`openedTabs`): what the open's
  /// container decides, unless a tab's container was decided otherwise, which
  /// ends its branch, or a tab is one of another open, [boundaries], which
  /// goes by that one. The routing counts them the same way
  /// (`OpenedTabs.of`).
  Selectable<OpenedTabsResult> openedTabs(
    String tabId,
    String contextId, {
    Iterable<String> boundaries = const [],
  }) => db.definitionsDrift.openedTabs(
    tabId: tabId,
    contextId: contextId,
    boundaries: boundaries.toList(),
  );

  /// The containers [fileInOpenedContainer] takes tabs out of.
  Future<Set<String?>> openedTabContainers(
    String tabId,
    String contextId, {
    Iterable<String> boundaries = const [],
  }) async => {
    for (final tab in await openedTabs(
      tabId,
      contextId,
      boundaries: boundaries,
    ).get())
      if (!tab.chosen) tab.containerId,
  };

  /// Files tab [tabId], created by an open native holds [contextId] for, in
  /// [containerId], the container that open named, with what the engine
  /// opened from it, which runs in its context ([openedTabs]), wherever the
  /// tab list's reconciliation filed them; and records that its open decided
  /// [tabId]'s container, so another open it was opened from does not take
  /// it ([recordOpensDecided]). Nothing whose container was decided, and
  /// nothing at all if [tabId]'s was, checked in the same transaction, the
  /// tab's row there or not; nor when [containerId] is gone.
  Future<OpenedContainerFiling> fileInOpenedContainer(
    String tabId,
    String contextId,
    String containerId, {
    Iterable<String> boundaries = const [],
  }) {
    return transaction(() async {
      if (await isContainerChosen(tabId)) {
        return OpenedContainerFiling.superseded;
      }
      final exists = await db.containerDao
          .getContainerData(containerId)
          .getSingleOrNull();
      if (exists == null) return OpenedContainerFiling.containerGone;
      await _fileBehind([
        for (final tab in await openedTabs(
          tabId,
          contextId,
          boundaries: boundaries,
        ).get())
          if (!tab.chosen) tab.id,
      ], containerId);
      await recordOpensDecided([tabId]);
      return OpenedContainerFiling.filed;
    });
  }

  /// Files the rows of [tabIds] in [containerId], none included, behind its
  /// tabs in their current order, each with an order key of its own there: a
  /// row keeping the key it had elsewhere can tie with one of
  /// [containerId]'s (both the middle rank of an empty list, say), and a drop
  /// between the two then finds no key between them. Rows already in
  /// [containerId] keep theirs, and so do those [only] leaves out. How many
  /// rows it filed.
  Future<int> _fileBehind(
    Iterable<String> tabIds,
    String? containerId, {
    Expression<bool> Function(Tab t)? only,
  }) async {
    final ids = tabIds.toSet();
    if (ids.isEmpty) return 0;
    final target = Variable<String>(containerId);
    final moving =
        await (selectOnly(db.tab)
              ..addColumns([db.tab.id])
              ..where(
                db.tab.id.isIn(ids) &
                    db.tab.containerId.isNotExp(target) &
                    (only?.call(db.tab) ?? const Constant(true)),
              )
              ..orderBy([OrderingTerm.asc(db.tab.orderKey)]))
            .map((row) => row.read(db.tab.id)!)
            .get();
    if (moving.isEmpty) return 0;
    final lastKey = db.tab.orderKey.max();
    final last =
        await (selectOnly(db.tab)
              ..addColumns([lastKey])
              ..where(db.tab.containerId.isExp(target)))
            .map((row) => row.read(lastKey))
            .getSingle();
    final orderKeys = _generateOrderKeysBetween(
      count: moving.length,
      previousRank: last == null ? null : LexoRank.parse(last),
      nextRank: null,
    );
    await batch((batch) {
      for (final (i, id) in moving.indexed) {
        batch.update(
          db.tab,
          TabCompanion(
            containerId: Value(containerId),
            orderKey: Value(orderKeys[i]),
          ),
          where: (t) => t.id.equals(id),
        );
      }
    });
    return moving.length;
  }

  /// Files tab [tabId], whose row names no container, in [containerId], a
  /// container it belongs to though its row could not name it when written
  /// (`TabRepository._settleTabOfContainer`). Not when its row names one by
  /// now, or its container was decided ([recordingContainerChoices]): a move
  /// the user asked for meanwhile stands. Whether it filed the tab.
  Future<bool> fileUnassignedTab(String tabId, String containerId) =>
      transaction(() async {
        if (await isContainerChosen(tabId)) return false;
        final filed = await _fileBehind(
          [tabId],
          containerId,
          only: (tab) => tab.containerId.isNull(),
        );
        return filed > 0;
      });

  /// The container tab [tabId], closed, had when its row went, and which
  /// close that was, when its container was decided after its open and an
  /// open native holds still names it
  /// (`open_container_choice_keeps_container`); null otherwise.
  Future<({String? containerId, int closes})?> closedDecisionOf(
    String tabId,
  ) async {
    final choice = await _choiceOf(tabId);
    if (choice == null) return null;
    if ((await getExistingTabIds([tabId]).get()).isNotEmpty) return null;
    return (containerId: choice.containerId, closes: choice.closes);
  }

  /// Hands over the hold of closed tab [tabId] after the check [check]
  /// ([checkClosedDecision]): its decision keeps no container any more,
  /// which its open's hold stood for until the windows the tab opened carried
  /// the context (`open_container_choice`). Kept so, a later Dart run's hold
  /// stands for it no more either, whether native released the hold or not.
  /// Nothing while the tab has a row, after another close, or after a later
  /// check, even one whose answer has not arrived: what was learned of this
  /// close, or by this check, does not settle that. Nor unless
  /// [stillAsChecked] confirms what the check found, asked once the write is
  /// made and before it is committed, as late as the write lands. Whether it
  /// handed it over.
  Future<bool> handOverClosedDecision(
    String tabId,
    ClosedDecisionCheck check, {
    required Future<bool> Function() stillAsChecked,
  }) async {
    try {
      return await transaction(() async {
        final handedOver = await customUpdate(
          'UPDATE open_container_choice SET container_id = NULL '
          'WHERE tab_id = ? AND closes = ? AND checks = ? '
          'AND NOT EXISTS (SELECT 1 FROM tab WHERE id = ?)',
          variables: [
            Variable.withString(tabId),
            Variable.withInt(check.closes),
            Variable.withInt(check.check),
            Variable.withString(tabId),
          ],
          updates: {db.openContainerChoice},
          updateKind: UpdateKind.update,
        );
        if (handedOver == 0) return false;
        if (!await stillAsChecked()) throw const _NotAsChecked();
        return true;
      });
    } on _NotAsChecked {
      return false;
    }
  }

  /// Records that their own opens decided the containers of [tabIds], those
  /// with a row when the record lands, checked in the same statement: handed
  /// over, each ends the branch of an open it was opened from ([openedTabs]),
  /// so that one's container does not take it. A tab whose row went first
  /// gets no decision with no container, which would stand for none: its
  /// open's is recorded with its close ([checkClosedDecision]).
  ///
  /// A placeholder the tab list sync wrote ([TabSource.syncEvent]) is raised
  /// to an event's row first: the open's decision says its container, no
  /// container included, which is what such a row waits for to decide its
  /// context (`isolatedTabMemberships`' `settled`). That is the row of an
  /// open interrupted before it wrote its own (Flutter recreated), whose hold
  /// then hands over to it. On the row, as the decision is forgotten once no
  /// open native holds names the tab ([forgetContainerChoices]); before the
  /// decision, as the hold ends once the rows the routing reads show that,
  /// and the context must not go undecided between the two writes. The
  /// tab-added event that may still come no longer replaces the row,
  /// container and all.
  Future<void> recordOpensDecided(Iterable<String> tabIds) async {
    final ids = tabIds.toList();
    if (ids.isEmpty) return;
    await (update(db.tab)..where(
          (tab) =>
              tab.id.isIn(ids) & tab.source.equalsValue(TabSource.syncEvent),
        ))
        .write(const TabCompanion(source: Value(TabSource.addedEvent)));
    await into(db.openContainerChoice).insertFromSelect(
      selectOnly(db.tab)
        ..addColumns([db.tab.id])
        ..where(db.tab.id.isIn(ids)),
      columns: {db.openContainerChoice.tabId: db.tab.id},
      mode: InsertMode.insertOrIgnore,
    );
  }

  /// Starts a check of what runs on after tab [tabId] closed with its
  /// container decided: its decision, as [closedDecisionOf], numbered by this
  /// check, which counts every check of it in the same transaction. Only the
  /// last check hands its hold over ([handOverClosedDecision]): native is
  /// asked after the check is counted, and a later one may see a window an
  /// earlier one missed. When nothing was decided, records first that the
  /// tab's own open decided [openedIn], the container that open named, none
  /// included, if given: a tab of this Dart run's open that closed before its
  /// row carried its context ([recordOpensDecided]). Recorded so, the
  /// decision keeps that container for the open's hold, and counts the tab's
  /// closes from then on: what is learned of this close does not settle
  /// another after an undo. An open in no container records a decision that
  /// keeps none, which hands its hold over once no window survives it. Null
  /// while the tab has a row, or when nothing was decided.
  Future<ClosedDecisionCheck?> checkClosedDecision(
    String tabId, {
    ({String? containerId})? openedIn,
  }) => transaction(() async {
    if ((await getExistingTabIds([tabId]).get()).isNotEmpty) return null;
    // Written only when missing: the rows the routing reads are read
    // again on every write, and each read checks this again.
    if (openedIn != null && !await isContainerChosen(tabId)) {
      await into(db.openContainerChoice).insert(
        OpenContainerChoiceCompanion.insert(
          tabId: tabId,
          containerId: Value(openedIn.containerId),
        ),
      );
    }
    // Not announced for the same reason: nothing reads the count but this.
    await customUpdate(
      'UPDATE open_container_choice SET checks = checks + 1 WHERE tab_id = ?',
      variables: [Variable.withString(tabId)],
    );
    final choice = await _choiceOf(tabId);
    if (choice == null) return null;
    return (
      containerId: choice.containerId,
      closes: choice.closes,
      check: choice.checks,
    );
  });

  /// Most recently used tabs first.
  ///
  /// [excludedTabIds] skips tabs that are on their way out: tab rows are only
  /// deleted after the next selection has been made, so a tab being closed is
  /// still present here — and, having just been active, sorts first.
  Selectable<TabSummary> getTabsFifo({
    int limit = 25,
    Set<String> excludedTabIds = const {},
  }) {
    return _tabSummaries((query) {
      query
        ..limit(limit)
        ..orderBy([
          OrderingTerm.desc(db.tab.timestamp),
          // Total order, and the reason is in `idx_tab_timestamp`: timestamps
          // have one-second resolution, so ties are ordinary.
          OrderingTerm.desc(db.tab.id),
        ]);

      if (excludedTabIds.isNotEmpty) {
        query.where(db.tab.id.isNotIn(excludedTabIds));
      }
    });
  }

  /// As [getTabsFifo], restricted to one container. A null [containerId] is the
  /// unassigned container, not "any container".
  Selectable<TabSummary> getContainerTabsFifo(
    String? containerId, {
    int limit = 25,
    Set<String> excludedTabIds = const {},
  }) {
    return _tabSummaries((query) {
      query
        ..where(
          containerId != null
              ? db.tab.containerId.equals(containerId)
              : db.tab.containerId.isNull(),
        )
        ..limit(limit)
        ..orderBy([
          OrderingTerm.desc(db.tab.timestamp),
          OrderingTerm.desc(db.tab.id),
        ]);

      if (excludedTabIds.isNotEmpty) {
        query.where(db.tab.id.isNotIn(excludedTabIds));
      }
    });
  }

  /// What wrote tab [tabId]'s row; null when it has none.
  Future<TabSource?> getTabSource(String tabId) {
    final query = selectOnly(db.tab)
      ..addColumns([db.tab.source])
      ..where(db.tab.id.equals(tabId));
    return query
        .map((row) => row.readWithConverter(db.tab.source))
        .getSingleOrNull();
  }

  SingleOrNullSelectable<String?> getTabContainerId(String tabId) {
    final query = selectOnly(db.tab)
      ..addColumns([db.tab.containerId])
      ..where(db.tab.id.equals(tabId));

    return query.map((row) => row.read(db.tab.containerId));
  }

  /// Only the container is read, so only the container's columns are selected —
  /// driving this off `select(db.tab)` would pull the tab's page text along with
  /// it for nothing.
  SingleOrNullSelectable<ContainerData?> getTabContainerData(String tabId) {
    // `useColumns: true` is what makes the container readable. `selectOnly`
    // leaves joined tables out of the parsed result unless a join asks to be
    // in it, and `readTableOrNull` only sees parsed tables — selecting the
    // container's columns with `addColumns` instead left this returning null
    // for every tab, so every caller took every tab for one in no container.
    final query = selectOnly(db.tab)
      ..join([
        innerJoin(
          db.container,
          db.container.id.equalsExp(db.tab.containerId),
          useColumns: true,
        ),
      ])
      ..where(db.tab.id.equals(tabId));

    return query.map((row) => row.readTableOrNull(db.container));
  }

  Selectable<MapEntry<String, String?>> getTabsContainerId(
    Iterable<String> tabIds,
  ) {
    final query = selectOnly(db.tab)
      ..addColumns([db.tab.id, db.tab.containerId])
      ..where(db.tab.id.isIn(tabIds));

    return query.map(
      (row) => MapEntry(row.read(db.tab.id)!, row.read(db.tab.containerId)),
    );
  }

  Selectable<MapEntry<String, String>> getTabOrderKeys() {
    final query = selectOnly(db.tab)..addColumns([db.tab.id, db.tab.orderKey]);

    return query.map(
      (row) => MapEntry(row.read(db.tab.id)!, row.read(db.tab.orderKey)!),
    );
  }

  Future<void> _resolvePendingParents({
    required ChildTabPlacement childPlacement,
  }) async {
    if (_pendingParentIds.isEmpty) return;

    // Current order, so rows linked in this pass keep their relative order:
    // each is placed behind the siblings linked before it.
    final pendingChildren = selectOnly(db.tab)
      ..addColumns([db.tab.id, db.tab.containerId])
      ..where(
        db.tab.id.isIn(_pendingParentIds.keys) &
            db.tab.parentId.isNull() &
            db.tab.source.isNotValue(TabSource.manual.index),
      )
      ..orderBy([OrderingTerm.asc(db.tab.orderKey)]);
    final pendingChildContainers = {
      for (final row in await pendingChildren.get())
        row.read(db.tab.id)!: row.read(db.tab.containerId),
    };
    final pendingChildIds = pendingChildContainers.keys.toSet();

    if (pendingChildIds.isEmpty) {
      _pendingParentIds.clear();
      return;
    }

    final parentIds = pendingChildIds
        .map((childId) => _pendingParentIds[childId]!)
        .toSet();
    // Existence is the only requirement: a parent_id pointing at a row that is
    // not there yet would abort the batch on the self-referential FK. The
    // parent's container is deliberately *not* compared — a tab opened from a
    // tab in another container keeps pointing at its opener (see the
    // cross-container note on [seedParentFromEngineState]).
    final resolvableParentIds = await getExistingTabIds(
      parentIds,
    ).get().then((ids) => ids.toSet());

    // One at a time rather than batched: see [_linkLateParent].
    for (final MapEntry(key: childId, value: containerId)
        in pendingChildContainers.entries) {
      final parentId = _pendingParentIds[childId];
      if (parentId == null || !resolvableParentIds.contains(parentId)) {
        continue;
      }

      await _linkLateParent(
        childId,
        parentId: parentId,
        containerId: containerId,
        reposition: childPlacement == ChildTabPlacement.afterParent,
      );
    }

    _pendingParentIds.removeWhere(
      (childId, parentId) =>
          !pendingChildIds.contains(childId) ||
          resolvableParentIds.contains(parentId),
    );
  }

  Future<bool> seedParentFromEngineState({
    required String childId,
    required String? parentId,
    required String? contextId,
    ChildTabPlacement childPlacement = ChildTabPlacement.afterParent,
  }) {
    return db.transaction(() async {
      if (parentId == null || parentId == childId) {
        // A null or self-referential engine parent can never seed a hierarchy
        // link (the latter would create a cycle), so drop any pending retry.
        _pendingParentIds.remove(childId);
        return false;
      }

      final child = await getTabDataById(childId).getSingleOrNull();
      if (child == null) {
        _pendingParentIds[childId] = parentId;
        return false;
      }
      // A row that already carries *this* parent is still seedable while it
      // is unclaimed: `insertTab` records an engine opener as the parent at
      // insert time, and the container repair and the claim below still have
      // to happen for it. A different local parent always wins.
      if (child.source == TabSource.manual ||
          (child.parentId != null && child.parentId != parentId)) {
        _pendingParentIds.remove(childId);
        return false;
      }

      final parent = await getTabDataById(parentId).getSingleOrNull();
      if (parent == null) {
        _pendingParentIds[childId] = parentId;
        return false;
      }

      final repairedContainerId = child.containerId == null && contextId != null
          ? (await _containerIdsByContextualIdentity({contextId}))[contextId]
          : null;

      // The parent's container is deliberately not compared against the
      // child's. A link followed into a container-assigned site is reopened in
      // that container (see the site-assignment listener), and the opener is
      // the only thing that can bring the user back once the reopened tab runs
      // out of history — so provenance has to survive the container boundary.
      // Hierarchical views stay container-scoped regardless: a child whose
      // parent lives elsewhere renders as a local root (`tabsWithRootAndDepth`)
      // and appends at the end of its own container (`_generateOrderKey`).
      //
      // A row already carrying this parent was placed by it at insert and only
      // needs claiming; a row without one was appended because its opener had
      // no row yet, so it is moved as well.
      await _linkLateParent(
        childId,
        parentId: parentId,
        containerId: repairedContainerId ?? child.containerId,
        reposition:
            child.parentId == null &&
            childPlacement == ChildTabPlacement.afterParent,
        repairedContainerId:
            repairedContainerId.mapNotNull(Value.new) ?? const Value.absent(),
      );
      _pendingParentIds.remove(childId);
      return true;
    });
  }

  /// The row a new child of [parentId] goes behind in [containerId]: the end
  /// of the last existing child's subtree, or the parent itself when it has
  /// no children there yet.
  Future<String> _lastRowOfParentSubtree(
    String parentId, {
    required String? containerId,
  }) async {
    final lastChildId = await db.containerDao
        .getLastChildTabId(containerId, parentId)
        .getSingleOrNull();

    final lastChildSubtreeId = lastChildId == null
        ? null
        : await lastSubtreeTabIdByOrderKey(
            lastChildId,
            containerId: containerId,
          ).getSingleOrNull();

    return lastChildSubtreeId ?? lastChildId ?? parentId;
  }

  /// The key that places a child of [parentId] behind the parent and the
  /// children it already has, or null when [parentId] is not a row of
  /// [containerId] (missing, or living in another container).
  Future<String?> _orderKeyAfterParentSubtree(
    String parentId, {
    required String? containerId,
  }) async {
    final anchorTabId = await _lastRowOfParentSubtree(
      parentId,
      containerId: containerId,
    );

    return await db.containerDao
        .generateOrderKeyAfterTabId(containerId, anchorTabId)
        .getSingleOrNull();
  }

  /// Re-ranks [blockIds] — a container-local subtree, root first — as one
  /// compact block behind [parentId]'s existing children in [containerId],
  /// keeping the block's current relative order. Returns `(id, orderKey)`
  /// pairs in that order: empty when none of [blockIds] exist, null when the
  /// anchor is not a row of [containerId]. Order keys only mean something
  /// within one container, so a parent living elsewhere has no position to
  /// follow here.
  ///
  /// Must run before the block root's parent_id points at [parentId], or the
  /// root counts as one of the parent's children and anchors on itself.
  Future<List<(String, String)>?> _rankBlockBehindParent(
    Set<String> blockIds, {
    required String parentId,
    required String? containerId,
  }) async {
    final blockRows = await _tabSummaries(
      (q) => q
        ..where(db.tab.id.isIn(blockIds))
        ..orderBy([OrderingTerm.asc(db.tab.orderKey)]),
    ).get();
    if (blockRows.isEmpty) {
      return const [];
    }

    final anchorId = await _lastRowOfParentSubtree(
      parentId,
      containerId: containerId,
    );
    final anchorRow = await getTabSummaryById(anchorId).getSingleOrNull();
    if (anchorRow == null || anchorRow.containerId != containerId) {
      return null;
    }
    final previousRank = LexoRank.parse(anchorRow.orderKey);

    // Next-rank = first non-block tab in the container with order_key strictly
    // greater than the anchor. Skipping block members keeps the moved block
    // compact even when its old keys sat near the anchor in storage.
    final nextRow = await _tabSummaries((q) {
      final containerEq = containerId != null
          ? db.tab.containerId.equals(containerId)
          : db.tab.containerId.isNull();

      q
        ..where(
          containerEq &
              db.tab.orderKey.isBiggerThanValue(anchorRow.orderKey) &
              db.tab.id.isNotIn(blockIds),
        )
        ..orderBy([OrderingTerm.asc(db.tab.orderKey)])
        ..limit(1);
    }).getSingleOrNull();
    final nextRank = nextRow == null ? null : LexoRank.parse(nextRow.orderKey);

    final orderKeys = _generateOrderKeysBetween(
      count: blockRows.length,
      previousRank: previousRank,
      nextRank: nextRank,
    );

    return [
      for (var i = 0; i < blockRows.length; i++)
        (blockRows[i].id, orderKeys[i]),
    ];
  }

  /// Links an engine-opened row to its opener after the fact and claims it,
  /// recording the opener as its engine provenance when it has none yet.
  ///
  /// Such a row was inserted before its opener's row existed, so it was
  /// appended without a parent — and anything opened from it since has been
  /// recorded as *its* child. With [reposition] (pass it for
  /// [ChildTabPlacement.afterParent]) the row moves, together with that
  /// container-local subtree as one block, to where it would have landed had
  /// the opener been known at insert. A parent outside the row's container
  /// resolves no anchor and leaves the position alone, rather than sending the
  /// row to the end a second time.
  ///
  /// A row still without a container, which [repairedContainerId] (the engine
  /// context's container) could not place, takes its opener's. The context
  /// cannot name a container that shares the general cookie store, or the one
  /// an isolated context belongs to, and the row had no opener to inherit from
  /// at insert. A row that already has a container keeps it, so a tab moved
  /// out by a site assignment stays where it was moved.
  ///
  /// A repaired container moves, repositioned or not, the row together with
  /// everything the engine opened from it, transitively, that is still in
  /// the row's empty container: those run in the row's context, which is
  /// what the container stands for. Claimed or not makes no difference —
  /// engine provenance (`engine_opener_id`) survives the claim. A tab the app
  /// created runs in the context it was created with — an "open in new tab"
  /// while the row was filed in no container ran in none — so it keeps its
  /// container and its position, and so does everything opened from it.
  ///
  /// Callers linking several rows must go one at a time, in current order, so
  /// each sees the previous as a sibling.
  Future<void> _linkLateParent(
    String childId, {
    required String parentId,
    required String? containerId,
    required bool reposition,
    Value<String?> repairedContainerId = const Value.absent(),
  }) async {
    final containerRepair = repairedContainerId.present || containerId != null
        ? repairedContainerId
        : Value.absentIfNull(
            await getTabContainerId(parentId).getSingleOrNull(),
          );

    // Moving container, only what runs in the row's context goes along; staying
    // in it, the whole container-local subtree keeps together as one block.
    final blockIds = containerRepair.present
        ? await _engineOpenedContainerDescendantIds(childId)
        : reposition
        ? await containerSubtreeIds(childId)
        : const <String>{};

    final ranked = reposition
        ? await _rankBlockBehindParent(
            blockIds,
            parentId: parentId,
            containerId: containerRepair.present
                ? containerRepair.value
                : containerId,
          )
        : null;

    await batch((batch) {
      batch.update(
        db.tab,
        TabCompanion(
          parentId: Value(parentId),
          source: const Value(TabSource.manual),
        ),
        where: (t) => t.id.equals(childId),
      );
      // The parent comes from the engine (only unclaimed engine-event rows
      // are linked late), so it is the row's engine opener as well. Recorded
      // when the tab-added event that carries it was missed: without it the
      // filing walks (`engineOpenedContainerDescendants`, `openedTabs`) would
      // not see the row run in its opener's context, and a recovery of the
      // opener's container would leave it behind. Provenance already
      // recorded is kept.
      batch.update(
        db.tab,
        TabCompanion(engineOpenerId: Value(parentId)),
        where: (t) => t.id.equals(childId) & t.engineOpenerId.isNull(),
      );
      if (containerRepair.present && ranked != null) {
        batch.update(
          db.tab,
          TabCompanion(containerId: containerRepair),
          where: (t) => t.id.isIn(blockIds),
        );
      }
      for (final (id, orderKey) in ranked ?? const <(String, String)>[]) {
        batch.update(
          db.tab,
          TabCompanion(orderKey: Value(orderKey)),
          where: (t) => t.id.equals(id),
        );
      }
    });
    // Not placed behind the parent: the block goes behind the container's
    // tabs, with keys of its own there ([_fileBehind]).
    if (containerRepair.present && ranked == null) {
      await _fileBehind(blockIds, containerRepair.value);
    }
  }

  /// [tabId] and what the engine opened from it, transitively, while it stays
  /// in [tabId]'s container: the rows that run in [tabId]'s context.
  Future<Set<String>> _engineOpenedContainerDescendantIds(String tabId) async {
    final ids = await db.definitionsDrift
        .engineOpenedContainerDescendants(tabId: tabId)
        .get();
    return ids.toSet();
  }

  Future<String> _generateOrderKey({
    required Value<String?> parentId,
    required Value<String?> containerId,
    Value<String?> afterTabId = const Value.absent(),
    ChildTabPlacement childPlacement = ChildTabPlacement.afterParent,
  }) async {
    // Explicit "place after this tab" wins regardless of parent.
    if (afterTabId.present && afterTabId.value != null) {
      final key = await db.containerDao
          .generateOrderKeyAfterTabId(containerId.value, afterTabId.value!)
          .getSingleOrNull();
      if (key != null) {
        return key;
      }
    }

    // `ChildTabPlacement.endOfList` keeps the parent relation but drops the
    // positional tie to it, so the tab lands at the end like any other new
    // tab. An explicit `afterTabId` above still wins: a duplicate belongs
    // beside its source no matter where new children go.
    if (parentId.value.isNotEmpty &&
        childPlacement == ChildTabPlacement.afterParent) {
      final key = await _orderKeyAfterParentSubtree(
        parentId.value!,
        containerId: containerId.value,
      );
      if (key != null) {
        return key;
      }
      // Defensive fallback: covers both "parent row not present" *and* the
      // cross-container case where the parent lives in a different container
      // than `containerId.value` (then `getLastChildTabId` and
      // `generateOrderKeyAfterTabId` both yield null because they filter on
      // the new container). In either case append to the end.
    }

    // Root tabs, an unresolved parent, and children placed by
    // [ChildTabPlacement.endOfList] all append to the end of the list.
    // Display direction is applied at render time via TabListDirection /
    // TabBarDirection settings, so we never need to insert at the front.
    return await db.containerDao
        .generateTrailingOrderKey(containerId.value)
        .getSingle();
  }

  Future<String> upsertTabTransactional(
    Future<String> Function() createTab, {
    required Value<String?> parentId,
    Value<String?> containerId = const Value.absent(),
    Value<String?> orderKey = const Value.absent(),
    Value<String?> afterTabId = const Value.absent(),
    Value<Uri?> url = const Value.absent(),
    Value<String?> title = const Value.absent(),
    Value<TabMode> tabMode = const Value.absent(),
    ChildTabPlacement childPlacement = ChildTabPlacement.afterParent,
  }) {
    return db.transaction(() async {
      final tabId = await createTab();
      // Read again in the transaction that writes the row: the parent can
      // close while the engine creates the tab, and an insert naming it would
      // fail after the engine has started the tab. Its child is then a tab
      // without a parent.
      final liveParentId = parentId.present && parentId.value != null
          ? await getTabDataById(parentId.value!).getSingleOrNull() != null
                ? parentId
                : const Value<String?>(null)
          : parentId;
      final currentOrderKey =
          orderKey.value ??
          await _generateOrderKey(
            parentId: liveParentId,
            containerId: containerId,
            afterTabId: afterTabId,
            childPlacement: childPlacement,
          );
      final Value<TabModeDbValue> persistedTabMode = tabMode.present
          ? Value(tabMode.value.toDbValue())
          : const Value.absent();
      final Value<String?> isolationContextId = tabMode.present
          ? Value(tabMode.value.isolationContextId)
          : const Value.absent();

      await db.tab.insertOne(
        TabCompanion.insert(
          id: tabId,
          parentId: liveParentId,
          source: TabSource.manual,
          timestamp: DateTime.now(),
          containerId: containerId,
          url: url,
          title: title,
          orderKey: currentOrderKey,
          tabMode: persistedTabMode,
          isolationContextId: isolationContextId,
        ),
        onConflict: DoUpdate(
          (old) => TabCompanion(
            source: const Value(TabSource.manual),
            parentId: liveParentId,
            containerId: containerId,
            url: url,
            title: title,
            orderKey: Value.absentIfNull(orderKey.value),
            tabMode: persistedTabMode,
            isolationContextId: isolationContextId,
          ),
        ),
      );

      return tabId;
    });
  }

  //Upsert an tab only if there is no container assigned yet
  //
  // [openerId] is the engine's opener for an engine-opened tab
  // (`window.open`, `target="_blank"`). It is recorded as the parent right
  // away when its row exists — not just used for positioning — so the next tab
  // from the same opener finds this one as a sibling and lands after it, rather
  // than on the opener itself and therefore *before* it. The row keeps its
  // unclaimed [source], so [seedParentFromEngineState] still does the container
  // repair and claims it. A missing opener is left out (parent_id is a
  // self-referential FK) and linked later by the seeding paths. Ignored as a
  // parent when [parentId] is set. Either way it is kept as the row's engine
  // provenance (`engine_opener_id`), which the claim does not erase.
  //
  // Without a [containerId], a row whose opener exists is filed in the
  // opener's container: the engine runs the tab in the opener's context, and
  // only the opener's row can say which container that is — a container that
  // shares the general cookie store, or an isolated context, cannot be found
  // from the context id. Without an opener row the container stays empty
  // until [_linkLateParent] inherits it.
  Future<String> insertTab(
    String tabId, {
    required TabSource source,
    required Value<String?> parentId,
    Value<String?> openerId = const Value.absent(),
    Value<String?> containerId = const Value.absent(),
    Value<String?> orderKey = const Value.absent(),
    Value<String?> afterTabId = const Value.absent(),
    Value<Uri?> url = const Value.absent(),
    Value<String?> title = const Value.absent(),
    Value<TabMode> tabMode = const Value.absent(),
    ChildTabPlacement childPlacement = ChildTabPlacement.afterParent,
  }) {
    return db.transaction(() async {
      final openerRowExists =
          parentId.value == null &&
          openerId.value != null &&
          await getExistingTabIds({
            openerId.value!,
          }).get().then((ids) => ids.isNotEmpty);
      final effectiveParentId = openerRowExists
          ? Value<String?>(openerId.value)
          : parentId;
      final effectiveContainerId = containerId.present || !openerRowExists
          ? containerId
          : Value(await getTabContainerId(openerId.value!).getSingleOrNull());

      final currentOrderKey =
          orderKey.value ??
          await _generateOrderKey(
            parentId: effectiveParentId,
            containerId: effectiveContainerId,
            afterTabId: afterTabId,
            childPlacement: childPlacement,
          );
      final Value<TabModeDbValue> persistedTabMode = tabMode.present
          ? Value(tabMode.value.toDbValue())
          : const Value.absent();
      final Value<String?> isolationContextId = tabMode.present
          ? Value(tabMode.value.isolationContextId)
          : const Value.absent();
      // A row this raises keeps the container the user moved it to, and
      // where in it they put it, when that was decided after its open
      // (`open_container_choice`): a placeholder the tab list sync wrote can
      // be moved before the event that raises it arrives, and the event still
      // names the container the open did. The rest of the event is taken.
      final chosen = await isContainerChosen(tabId);

      await db.tab.insertOne(
        TabCompanion.insert(
          id: tabId,
          parentId: effectiveParentId,
          engineOpenerId: openerId,
          source: source,
          timestamp: DateTime.now(),
          containerId: effectiveContainerId,
          orderKey: currentOrderKey,
          url: url,
          title: title,
          tabMode: persistedTabMode,
          isolationContextId: isolationContextId,
        ),
        onConflict: DoUpdate(
          (old) => TabCompanion(
            source: Value(source),
            parentId: chosen ? const Value.absent() : effectiveParentId,
            engineOpenerId: openerId,
            containerId: chosen ? const Value.absent() : effectiveContainerId,
            url: url,
            title: title,
            orderKey: chosen
                ? const Value.absent()
                : Value.absentIfNull(orderKey.value),
            tabMode: persistedTabMode,
            isolationContextId: isolationContextId,
          ),
          where: (old) => old.source.isSmallerThanValue(source.index),
        ),
      );

      return tabId;
    });
  }

  Future<void> assignContainer(String id, {required String? containerId}) {
    final statement = _updateByIdStatement(id);
    return statement.write(TabCompanion(containerId: Value(containerId)));
  }

  /// Puts every tab that has no container here, yet runs in a container's
  /// cookie-store context in the engine, back into that container, and returns
  /// the ids it moved.
  ///
  /// [engineContextIds] maps tab ids to the context the engine reports for
  /// them. A context no container owns — the general one, isolation and private
  /// contexts — moves nothing, and a tab that already has a container keeps it.
  ///
  /// The engine is right and this table is wrong whenever the two disagree this
  /// way: cookies and routing follow the engine's context. The disagreement is
  /// what taking a tab out of its container produced while
  /// [getTabContainerData] read null for every tab — the move saw no context to
  /// leave and only cleared this row, so the tab kept running in the
  /// container's context while being listed under none. Moving the row back
  /// changes nothing about how the tab loads; it only stops misdescribing it.
  Future<List<String>> reattachTabsToContextContainers(
    Map<String, String> engineContextIds,
  ) {
    return transaction(() async {
      if (engineContextIds.isEmpty) return const <String>[];

      final containerIds = await _containerIdsByContextualIdentity(
        engineContextIds.values,
      );
      final candidateIds = [
        for (final MapEntry(key: tabId, value: contextId)
            in engineContextIds.entries)
          if (containerIds.containsKey(contextId)) tabId,
      ];
      if (candidateIds.isEmpty) return const <String>[];

      final unassignedQuery = selectOnly(db.tab)
        ..addColumns([db.tab.id])
        ..where(db.tab.id.isIn(candidateIds) & db.tab.containerId.isNull());
      final unassignedIds = await unassignedQuery
          .map((row) => row.read(db.tab.id)!)
          .get();

      for (final tabId in unassignedIds) {
        await assignContainer(
          tabId,
          containerId: containerIds[engineContextIds[tabId]],
        );
      }

      return unassignedIds;
    });
  }

  Future<void> addClosedTabTombstones(
    Iterable<String> tabIds, {
    DateTime? closedAt,
  }) async {
    final uniqueIds = tabIds.toSet();
    if (uniqueIds.isEmpty) {
      return;
    }

    final effectiveClosedAt = closedAt ?? DateTime.now();

    await batch((batch) {
      for (final tabId in uniqueIds) {
        batch.insert(
          db.closedTabTombstone,
          ClosedTabTombstoneCompanion.insert(
            tabId: tabId,
            closedAt: effectiveClosedAt,
          ),
          onConflict: DoUpdate(
            (_) =>
                ClosedTabTombstoneCompanion(closedAt: Value(effectiveClosedAt)),
          ),
        );
      }
    });
  }

  /// Remembers the container of each regular tab in [closed], rows just
  /// deleted, for reopening it from the recently closed list. Private and
  /// isolated tabs never go on that list.
  ///
  /// Every deleted row is recorded, also of tabs the list will not keep (an
  /// undone close, tabs removed without undo): which ones it keeps is decided
  /// natively, later. [retainClosedTabContainers] drops the rest, and only the
  /// newest [closedTabContainerLimit] rows are kept in any case.
  Future<void> _recordClosedTabContainers(List<TabData> closed) async {
    final regular = [
      for (final tab in closed)
        if (tab.tabMode == TabModeDbValue.regular) tab,
    ];
    if (regular.isEmpty) return;

    final closedAt = DateTime.now();
    await batch((batch) {
      batch.insertAll(db.closedTabContainer, [
        for (final tab in regular)
          ClosedTabContainerCompanion.insert(
            tabId: tab.id,
            containerId: Value(tab.containerId),
            closedAt: closedAt,
          ),
      ], mode: InsertMode.insertOrReplace);
    });

    await db.customStatement(
      'DELETE FROM closed_tab_container WHERE tab_id NOT IN '
      '(SELECT tab_id FROM closed_tab_container '
      'ORDER BY closed_at DESC LIMIT ?)',
      [closedTabContainerLimit],
    );
  }

  /// The recorded rows for [tabIds], by tab id. A tab without one was closed
  /// before it was recorded and has no known container.
  Future<Map<String, ClosedTabContainerData>> closedTabContainers(
    Iterable<String> tabIds,
  ) async {
    final ids = tabIds.toSet();
    if (ids.isEmpty) return const {};

    final rows = await (db.select(
      db.closedTabContainer,
    )..where((t) => t.tabId.isIn(ids))).get();
    return {for (final row in rows) row.tabId: row};
  }

  /// Every recorded row, again whenever one is added, replaced or dropped.
  Stream<List<ClosedTabContainerData>> watchClosedTabContainers() {
    return (db.select(db.closedTabContainer)
          ..orderBy([(t) => OrderingTerm.asc(t.tabId)]))
        .watch()
        .distinct(const ListEquality<ClosedTabContainerData>().equals);
  }

  /// Drops every recorded container but those of [tabIds], the tabs on the
  /// recently closed list, and those recorded since [recordedSince].
  ///
  /// The engine adds a tab to the list only once its close can no longer be
  /// undone, seconds after its row went. A record newer than that is of a tab
  /// that may yet arrive, and [recordedSince] keeps it.
  Future<void> retainClosedTabContainers(
    Iterable<String> tabIds, {
    DateTime? recordedSince,
  }) {
    final ids = tabIds.toSet();
    return (db.delete(db.closedTabContainer)..where((t) {
          final notListed = t.tabId.isNotIn(ids);
          return recordedSince == null
              ? notListed
              : notListed & t.closedAt.isSmallerThanValue(recordedSince);
        }))
        .go();
  }

  Future<void> deleteClosedTabContainers(Iterable<String> tabIds) {
    return (db.delete(
      db.closedTabContainer,
    )..where((t) => t.tabId.isIn(tabIds.toSet()))).go();
  }

  Future<void> deleteClosedTabTombstones(Iterable<String> tabIds) {
    final uniqueIds = tabIds.toSet();
    if (uniqueIds.isEmpty) {
      return Future.value();
    }

    return (db.closedTabTombstone.delete()
          ..where((t) => t.tabId.isIn(uniqueIds)))
        .go();
  }

  Future<void> pruneExpiredClosedTabTombstones({
    Duration ttl = closedTabTombstoneTtl,
    DateTime? now,
  }) {
    final cutoff = (now ?? DateTime.now()).subtract(ttl);

    return (db.closedTabTombstone.delete()
          ..where((t) => t.closedAt.isSmallerOrEqualValue(cutoff)))
        .go();
  }

  Future<Set<String>> getStartupRestoredClosedTabIds(
    Iterable<String> tabIds, {
    required DateTime sessionStartedAt,
    Duration ttl = closedTabTombstoneTtl,
    DateTime? now,
  }) async {
    final uniqueIds = tabIds.toSet();
    if (uniqueIds.isEmpty) {
      return const <String>{};
    }

    final freshnessCutoff = (now ?? DateTime.now()).subtract(ttl);
    final query = selectOnly(db.closedTabTombstone)
      ..addColumns([db.closedTabTombstone.tabId])
      ..where(
        db.closedTabTombstone.tabId.isIn(uniqueIds) &
            db.closedTabTombstone.closedAt.isSmallerThanValue(
              sessionStartedAt,
            ) &
            db.closedTabTombstone.closedAt.isBiggerOrEqualValue(
              freshnessCutoff,
            ),
      );

    return await query
        .map((row) => row.read(db.closedTabTombstone.tabId)!)
        .get()
        .then((rows) => rows.toSet());
  }

  Future<Map<String, String>> _containerIdsByContextualIdentity(
    Iterable<String> contextIds,
  ) async {
    final uniqueContextIds = contextIds.toSet();
    if (uniqueContextIds.isEmpty) {
      return const <String, String>{};
    }

    final rows = await db.definitionsDrift
        .containerIdsByContextualIdentities(
          contextIds: uniqueContextIds.toList(growable: false),
        )
        .get();

    return {for (final row in rows) row.contextualIdentity: row.id};
  }

  Future<void> reorderTabs({
    required List<String> movingTabIds,
    required String? previousTabId,
    required String? nextTabId,
    TabParentChange parentChange = const TabParentChange.unchanged(),
  }) {
    if (movingTabIds.isEmpty) {
      return Future.value();
    }

    return db.transaction(() async {
      final anchorIds = [?previousTabId, ?nextTabId];

      final anchors = anchorIds.isEmpty
          ? const <String, TabSummary>{}
          : {
              for (final tab in await _tabSummaries(
                (q) => q..where(db.tab.id.isIn(anchorIds)),
              ).get())
                tab.id: tab,
            };

      final previousTab = previousTabId == null ? null : anchors[previousTabId];
      final nextTab = nextTabId == null ? null : anchors[nextTabId];
      final previousRank = previousTab == null
          ? null
          : LexoRank.parse(previousTab.orderKey);
      final nextRank = nextTab == null
          ? null
          : LexoRank.parse(nextTab.orderKey);

      final orderKeys = _generateOrderKeysBetween(
        count: movingTabIds.length,
        previousRank: previousRank,
        nextRank: nextRank,
      );

      // Resolve the parent_id / container_id companion values once.
      //
      // For a `TabParentToSpecific` whose target row is missing, fall back
      // to "unchanged" so we don't issue a parent_id FK violation — the
      // caller passed a stale id, but the order_key change is still
      // useful. The container cascade fires whenever the parent_id is
      // being assigned to a concrete tab (including unassigned parents,
      // container_id = null), since `tabsWithRootAndDepth` is
      // container-scoped and a divergent child would vanish from
      // hierarchical views.
      Value<String?> parentValue = const Value.absent();
      Value<String?> containerValue = const Value.absent();
      Value<TabSource> rootSource = const Value.absent();
      switch (parentChange) {
        case TabParentUnchanged():
          break;
        case TabParentDetach():
          parentValue = const Value(null);
          rootSource = const Value(TabSource.manual);
        case TabParentToSpecific(:final parentTabId):
          final parent =
              anchors[parentTabId] ??
              await getTabSummaryById(parentTabId).getSingleOrNull();
          if (parent != null) {
            parentValue = Value(parentTabId);
            containerValue = Value(parent.containerId);
            rootSource = const Value(TabSource.manual);
          }
      }

      await batch((batch) {
        for (var i = 0; i < movingTabIds.length; i++) {
          final isRoot = i == 0;
          batch.update(
            db.tab,
            TabCompanion(
              source: isRoot ? rootSource : const Value.absent(),
              orderKey: Value(orderKeys[i]),
              // parent_id change applies only to the moving root;
              // descendants keep their existing parent_id pointers.
              parentId: isRoot ? parentValue : const Value.absent(),
              // Container cascade applies to the whole subtree.
              containerId: containerValue,
            ),
            where: (t) => t.id.equals(movingTabIds[i]),
          );
        }
      });
    });
  }

  /// Returns the recursive set of [tabId] and its descendants across every
  /// container. Use this for hierarchy validation, not container-local moves.
  Future<Set<String>> _collectSubtreeIds(String tabId) async {
    final rows = await db.definitionsDrift
        .unorderedTabDescendants(tabId: tabId)
        .get();
    return {for (final r in rows) r.id};
  }

  /// [tabId] and its descendants within its container: those a new parent
  /// takes along into the parent's container ([setTabParent]).
  Future<Set<String>> containerSubtreeIds(String tabId) async {
    final rows = await db.definitionsDrift
        .unorderedContainerTabDescendants(tabId: tabId)
        .get();
    return {for (final r in rows) r.id};
  }

  /// Re-parents [tabId] to [newParentId] (or detaches when null).
  ///
  /// Returns `true` on success, `false` when the move was rejected
  /// (cycle, unknown tab, or no-op).
  ///
  /// - Cycle-safe: rejects when [newParentId] is the moving tab itself or
  ///   any of its descendants.
  /// - When attaching to a non-null parent, the container-local moving subtree
  ///   adopts the new parent's `container_id`. Descendants already rendered in
  ///   another container remain local roots there.
  /// - Slots the container-local moving subtree immediately after the new
  ///   parent's last existing child (or after the parent itself if it has
  ///   none), as an atomic order_key block. When detaching, order_keys are left
  ///   untouched — the tab simply becomes a root in its current slot.
  Future<bool> setTabParent({
    required String tabId,
    required String? newParentId,
  }) {
    if (tabId == newParentId) {
      return Future.value(false);
    }

    return db.transaction(() async {
      final movingTab = await getTabDataById(tabId).getSingleOrNull();
      if (movingTab == null) {
        return false;
      }
      if (movingTab.parentId == newParentId) {
        return false;
      }

      // Parent links may cross containers, so cycle detection must see the
      // global hierarchy even though the moving order block is local.
      final descendantIds = await _collectSubtreeIds(tabId);

      String? targetContainerId;
      if (newParentId != null) {
        if (descendantIds.contains(newParentId)) {
          return false;
        }
        final newParent = await getTabDataById(newParentId).getSingleOrNull();
        if (newParent == null) {
          return false;
        }
        targetContainerId = newParent.containerId;
      } else {
        targetContainerId = movingTab.containerId;
      }

      // Resolve this before changing any container IDs. Crossing a boundary
      // must not pull descendants that currently render as roots elsewhere.
      final movingSubtreeIds = await containerSubtreeIds(tabId);

      // Cascade container updates only through the rendered local subtree.
      if (targetContainerId != movingTab.containerId) {
        await (update(db.tab)..where((t) => t.id.isIn(movingSubtreeIds))).write(
          TabCompanion(containerId: Value(targetContainerId)),
        );
      }

      if (newParentId == null) {
        // Detach: keep existing order_keys. The row becomes a root in its
        // current slot and the subtree under it stays intact.
        await _updateByIdStatement(tabId).write(
          const TabCompanion(
            source: Value(TabSource.manual),
            parentId: Value(null),
          ),
        );
        return true;
      }

      // Re-rank the (now container-adjusted) subtree as an atomic block. This
      // runs BEFORE writing the new parent_id, otherwise the moving root would
      // count as one of newParentId's children.
      final ranked = await _rankBlockBehindParent(
        movingSubtreeIds,
        parentId: newParentId,
        containerId: targetContainerId,
      );
      if (ranked == null) {
        return false;
      }
      if (ranked.isEmpty) {
        return true;
      }
      final orderedIds = [for (final (id, _) in ranked) id];
      final orderKeys = [for (final (_, orderKey) in ranked) orderKey];

      await batch((batch) {
        // parent_id change is applied on the moving root only; subtree
        // descendants keep their existing parent_id pointers.
        batch.update(
          db.tab,
          TabCompanion(
            source: const Value(TabSource.manual),
            parentId: Value(newParentId),
            orderKey: Value(orderKeys[0]),
          ),
          where: (t) => t.id.equals(orderedIds[0]),
        );
        for (var i = 1; i < orderedIds.length; i++) {
          batch.update(
            db.tab,
            TabCompanion(orderKey: Value(orderKeys[i])),
            where: (t) => t.id.equals(orderedIds[i]),
          );
        }
      });

      return true;
    });
  }

  /// Swaps a direct child with its parent: the child takes the parent's
  /// slot in the tree (parent_id + order_key), and the parent becomes a
  /// child of the (formerly) child, placed after its existing siblings.
  ///
  /// Returns `false` when [childId] has no parent or the tabs cross a
  /// container boundary (which would imply data corruption).
  Future<bool> promoteChildToParent(String childId) {
    return db.transaction(() async {
      final child = await getTabDataById(childId).getSingleOrNull();
      if (child == null || child.parentId == null) {
        return false;
      }
      final parentId = child.parentId!;
      final parent = await getTabDataById(parentId).getSingleOrNull();
      if (parent == null) {
        return false;
      }
      if (parent.containerId != child.containerId) {
        return false;
      }

      final containerId = child.containerId;

      // The (about-to-be-demoted) parent gets placed after the new
      // parent's (= former child's) existing other children. We read the
      // anchor's order_key BEFORE any writes — `generateOrderKeyAfterTabId`
      // reads from storage, so the captured key reflects pre-swap state.
      final lastChildOfChild = await db.containerDao
          .getLastChildTabId(containerId, childId)
          .getSingleOrNull();
      final lastChildSubtreeId = lastChildOfChild == null
          ? null
          : await lastSubtreeTabIdByOrderKey(
              lastChildOfChild,
              containerId: containerId,
            ).getSingleOrNull();
      final anchorId = lastChildSubtreeId ?? lastChildOfChild ?? childId;
      final newParentOrderKey = await db.containerDao
          .generateOrderKeyAfterTabId(containerId, anchorId)
          .getSingleOrNull();
      if (newParentOrderKey == null) {
        return false;
      }

      await batch((batch) {
        batch.update(
          db.tab,
          TabCompanion(
            source: const Value(TabSource.manual),
            parentId: Value(parent.parentId),
            orderKey: Value(parent.orderKey),
          ),
          where: (t) => t.id.equals(childId),
        );
        batch.update(
          db.tab,
          TabCompanion(
            source: const Value(TabSource.manual),
            parentId: Value(childId),
            orderKey: Value(newParentOrderKey),
          ),
          where: (t) => t.id.equals(parentId),
        );
      });

      return true;
    });
  }

  /// Moves [tabId] one sibling slot up (or down) within its parent scope,
  /// carrying its whole subtree as an atomic block. With [toEdge] it moves all
  /// the way to the first (or last) slot instead.
  ///
  /// Returns `false` when the tab is unknown or already at the relevant
  /// end of its sibling list.
  Future<bool> moveTabAmongSiblings(
    String tabId, {
    required bool down,
    bool toEdge = false,
  }) {
    // Transactional so the sibling-list read, subtree resolution, and the
    // anchor lookup all observe the same DB snapshot. `reorderTabs` opens
    // a nested savepoint internally, which is fine.
    return db.transaction(() async {
      final tab = await getTabDataById(tabId).getSingleOrNull();
      if (tab == null) {
        return false;
      }

      final parentContainerId = tab.parentId == null
          ? null
          : await getTabContainerId(tab.parentId!).getSingleOrNull();
      final renderedParentId =
          tab.parentId != null && parentContainerId == tab.containerId
          ? tab.parentId
          : null;
      final siblingIds = await db.definitionsDrift
          .containerScopeSiblings(
            containerId: tab.containerId,
            parentId: renderedParentId,
          )
          .get()
          .then((siblings) => siblings.map((sibling) => sibling.id).toList());

      final idx = siblingIds.indexOf(tabId);
      if (idx < 0) {
        return false;
      }
      final newIdx = switch ((down, toEdge)) {
        (true, false) => idx + 1,
        (false, false) => idx - 1,
        (true, true) => siblingIds.length - 1,
        (false, true) => 0,
      };
      if (newIdx == idx || newIdx < 0 || newIdx >= siblingIds.length) {
        return false;
      }

      final reorderedIds = siblingIds..removeAt(idx);
      reorderedIds.insert(newIdx, tabId);

      final previousIdx = newIdx - 1;
      final nextIdx = newIdx + 1;
      final previousSiblingId = previousIdx >= 0
          ? reorderedIds[previousIdx]
          : null;
      final previousTabId = previousSiblingId == null
          ? null
          : await lastSubtreeTabIdByOrderKey(
                  previousSiblingId,
                  containerId: tab.containerId,
                ).getSingleOrNull() ??
                previousSiblingId;
      final nextTabId = nextIdx < reorderedIds.length
          ? reorderedIds[nextIdx]
          : null;

      final subtreeIds = await containerSubtreeIds(tabId);
      final subtreeRows = await _tabSummaries(
        (q) => q
          ..where(db.tab.id.isIn(subtreeIds))
          ..orderBy([OrderingTerm.asc(db.tab.orderKey)]),
      ).get();
      final movingTabIds = subtreeRows.map((r) => r.id).toList();

      await reorderTabs(
        movingTabIds: movingTabIds,
        previousTabId: previousTabId,
        nextTabId: nextTabId,
      );
      return true;
    });
  }

  List<String> _generateOrderKeysBetween({
    required int count,
    required LexoRank? previousRank,
    required LexoRank? nextRank,
  }) {
    if (count <= 0) {
      return const [];
    }

    if (previousRank == null && nextRank == null) {
      var rank = LexoRank.middle();
      return [
        for (var i = 0; i < count; i++)
          () {
            final value = rank.value;
            rank = rank.genNext();
            return value;
          }(),
      ];
    }

    if (nextRank == null) {
      var rank = previousRank!.genNext();
      return [
        for (var i = 0; i < count; i++)
          () {
            final value = rank.value;
            rank = rank.genNext();
            return value;
          }(),
      ];
    }

    if (previousRank == null) {
      var rank = nextRank;
      final reversed = <String>[];
      for (var i = 0; i < count; i++) {
        rank = rank.genPrev();
        reversed.add(rank.value);
      }
      return reversed.reversed.toList();
    }

    var upperBound = nextRank;
    final reversed = <String>[];
    for (var i = 0; i < count; i++) {
      upperBound = previousRank.genBetween(upperBound);
      reversed.add(upperBound.value);
    }
    return reversed.reversed.toList();
  }

  /// Reassigns `order_key` for grandchildren whose parent is being closed so
  /// they slot into the closing scope at the position previously occupied by
  /// their (closing) parent. Run *before* the close itself.
  ///
  /// Edge cases worth knowing about:
  ///
  /// - When the first batch of pending grandchildren has no surviving sibling
  ///   strictly before them, [previousRank] is `null` (rather than a tab in
  ///   the parent of the scope's parent). The assigned keys are correct
  ///   relative to siblings in this scope, but in a flat-by-order_key view
  ///   (e.g. the tab bar) the promoted children may now sort before unrelated
  ///   tabs from other scopes that originally sat before the closing tab in
  ///   storage. Hierarchical views mask this via `tabsWithRootAndDepth`.
  ///
  /// - Within a scope, grandchildren are emitted in DFS order through the
  ///   closing chain (`childrenByParent[closingId]` recursively), not by raw
  ///   storage order. If a user manually reordered a grandchild to sit after
  ///   one of its uncles in storage and the uncle is also closing, the DFS
  ///   walk will re-emit them in tree order — silently overriding the manual
  ///   key. This is treated as "rebuild the scope on close".
  ///
  /// - Only `order_key` is rewritten. `parent_id` is left untouched and is
  ///   normalised lazily by the `tab_maintain_parent_chain_on_delete` trigger
  ///   when the close itself runs.
  ///
  /// - Children in a *different* container than the closing tab are skipped
  ///   entirely. `order_key` is only meaningful within one container, so
  ///   slotting such a child into the closing scope would drop a foreign rank
  ///   into its list; it is already a local root over there and keeps its
  ///   place.
  ///
  /// - A scope is the set of tabs *rendered* as siblings, which is not the same
  ///   as sharing a `parent_id` now that a parent may live in another container
  ///   (see `containerScopeSiblings`). A closing tab with such a parent holds a
  ///   slot among its own container's roots, and is grouped and anchored there.
  ///   Matching `parent_id` raw would give it a scope with no other members, so
  ///   its promoted children would rank against nothing and land at
  ///   `LexoRank.middle()` instead of in the slot it vacated.
  Future<void> preservePromotedChildOrderOnClose(Iterable<String> tabIds) {
    final closingIds = tabIds.toSet();
    if (closingIds.isEmpty) {
      return Future.value();
    }

    return db.transaction(() async {
      final closingTabs = await _tabSummaries(
        (q) => q..where(db.tab.id.isIn(closingIds)),
      ).get();

      if (closingTabs.isEmpty) {
        return;
      }

      final directChildren = await _tabSummaries(
        (q) => q
          ..where(db.tab.parentId.isIn(closingIds))
          ..orderBy([OrderingTerm.asc(db.tab.orderKey)]),
      ).get();

      final closingTabById = {for (final tab in closingTabs) tab.id: tab};
      final childrenByParent = <String, List<TabSummary>>{};
      for (final child in directChildren) {
        final parentId = child.parentId;
        if (parentId == null) continue;
        childrenByParent.putIfAbsent(parentId, () => []).add(child);
      }

      final promotedBoundaryCache = <String, List<TabSummary>>{};
      List<TabSummary> promotedBoundaryChildren(String closingTabId) {
        return promotedBoundaryCache.putIfAbsent(closingTabId, () {
          final result = <TabSummary>[];
          for (final child
              in childrenByParent[closingTabId] ?? const <TabSummary>[]) {
            if (closingIds.contains(child.id)) {
              result.addAll(promotedBoundaryChildren(child.id));
            } else {
              result.add(child);
            }
          }
          return result;
        });
      }

      // A stored parent only groups its child when both live in the same
      // container. Otherwise `tabsWithRootAndDepth` draws the child as a local
      // root, and that root scope — not a scope of its own under an
      // out-of-container parent — is the one it holds a slot in.
      final closingParentIds = {for (final tab in closingTabs) ?tab.parentId};
      final closingParentContainerIds = closingParentIds.isEmpty
          ? const <String, String?>{}
          : await getTabsContainerId(
              closingParentIds,
            ).get().then(Map.fromEntries);

      String? renderedParentId(TabSummary tab) {
        final parentId = tab.parentId;
        if (parentId == null) {
          return null;
        }

        return closingParentContainerIds[parentId] == tab.containerId
            ? parentId
            : null;
      }

      // Absorbed into the parent's pass only when that parent re-ranks this
      // tab's container at all — a closing parent elsewhere has its promoted
      // children filtered down to its own container, so this tab has to stand
      // in for its own scope instead of silently losing its pass.
      final representativeClosingTabs = closingTabs.where((tab) {
        final closingParent = closingTabById[tab.parentId];
        return closingParent == null ||
            closingParent.containerId != tab.containerId;
      });

      final closingTabsByScope = groupBy(
        representativeClosingTabs,
        (TabSummary tab) =>
            (containerId: tab.containerId, parentId: renderedParentId(tab)),
      );

      for (final entry in closingTabsByScope.entries) {
        final scope = entry.key;
        final scopedClosingTabs = entry.value.sorted(
          (a, b) => a.orderKey.compareTo(b.orderKey),
        );

        // Survivors are matched on the scope they *render* in, so a sibling
        // whose parent sits in another container still anchors the root scope
        // it is drawn in rather than dropping out of the pass.
        final sameScopeTabs = await db.definitionsDrift
            .containerScopeSiblings(
              containerId: scope.containerId,
              parentId: scope.parentId,
            )
            .get()
            .then(
              (tabs) =>
                  tabs.where((tab) => !closingIds.contains(tab.id)).toList(),
            );

        var closingIndex = 0;
        var survivorIndex = 0;
        LexoRank? previousRank;
        final pendingChildren = <TabSummary>[];

        Future<void> assignPendingChildren(LexoRank? nextRank) async {
          if (pendingChildren.isEmpty) {
            return;
          }

          final orderKeys = _generateOrderKeysBetween(
            count: pendingChildren.length,
            previousRank: previousRank,
            nextRank: nextRank,
          );

          for (var i = 0; i < pendingChildren.length; i++) {
            await _updateByIdStatement(
              pendingChildren[i].id,
            ).write(TabCompanion(orderKey: Value(orderKeys[i])));
          }

          pendingChildren.clear();
        }

        while (closingIndex < scopedClosingTabs.length ||
            survivorIndex < sameScopeTabs.length) {
          final nextClosing = closingIndex < scopedClosingTabs.length
              ? scopedClosingTabs[closingIndex]
              : null;
          final nextSurvivor = survivorIndex < sameScopeTabs.length
              ? sameScopeTabs[survivorIndex]
              : null;

          final takeClosing =
              nextClosing != null &&
              (nextSurvivor == null ||
                  nextClosing.orderKey.compareTo(nextSurvivor.orderKey) < 0);

          if (takeClosing) {
            pendingChildren.addAll(
              promotedBoundaryChildren(
                nextClosing.id,
              ).where((child) => child.containerId == scope.containerId),
            );
            closingIndex++;
            continue;
          }

          final survivor = nextSurvivor!;
          final survivorRank = LexoRank.parse(survivor.orderKey);
          await assignPendingChildren(survivorRank);
          previousRank = survivorRank;
          survivorIndex++;
        }

        await assignPendingChildren(null);
      }
    });
  }

  Future<void> touchTab(String id, {required DateTime timestamp}) {
    final statement = _updateByIdStatement(id);
    return statement.write(TabCompanion(timestamp: Value(timestamp)));
  }

  Future<void> updateTabContent(
    String id, {
    required bool isProbablyReaderable,
    required String? extractedContentMarkdown,
    required String? extractedContentPlain,
    required String? fullContentMarkdown,
    required String? fullContentPlain,
  }) async {
    final statement = _updateByIdStatement(id);

    await statement.write(
      TabCompanion(
        isProbablyReaderable: Value(isProbablyReaderable),
        extractedContentMarkdown: Value(_capContent(extractedContentMarkdown)),
        extractedContentPlain: Value(_capContent(extractedContentPlain)),
        fullContentMarkdown: Value(_capContent(fullContentMarkdown)),
        fullContentPlain: Value(_capContent(fullContentPlain)),
      ),
    );
  }

  Future<void> updateTabs(
    Map<String, TabState>? previous,
    Map<String, TabState> next, {
    ChildTabPlacement childPlacement = ChildTabPlacement.afterParent,
  }) {
    return db.transaction(() async {
      // Gecko exposes a parentId in content-state events, but local DB tab
      // hierarchy becomes authoritative once a row has a DB parent or has
      // been manually created/reparented. Only use Gecko parent data to seed
      // engine-event rows that have not been claimed by local hierarchy yet.
      // Keep retrying while the row remains unclaimed so out-of-order tab-list
      // inserts can seed the parent later without needing another parentId
      // change from Gecko.
      final parentSyncEligibleIds = next.isEmpty
          ? const <String>{}
          : await (() async {
              final query = selectOnly(db.tab)
                ..addColumns([db.tab.id, db.tab.source])
                ..where(db.tab.id.isIn(next.keys) & db.tab.parentId.isNull());
              return {
                for (final row in await query.get())
                  if (row.readWithConverter(db.tab.source) != TabSource.manual)
                    row.read(db.tab.id)!,
              };
            })();

      // Validate every candidate parent against the database — a parentId
      // present in `next` is not proof the row has been persisted yet (e.g.
      // engine state snapshot arriving before the matching tab-list insert).
      // Without the DB check we could write a parent_id pointing at a row
      // that does not exist, triggering the self-referential FK violation
      // and aborting the whole batch.
      final parentIdsToValidate = <String>{
        for (final state in next.values)
          if (parentSyncEligibleIds.contains(state.id) &&
              state.parentId != null)
            state.parentId!,
      };
      final existingParentIds = await getExistingTabIds(
        parentIdsToValidate,
      ).get().then((ids) => ids.toSet());
      final validatedParentIds = <String, String?>{};

      final containerRepairCandidates = {
        for (final state in next.values)
          if (state.contextId != null &&
              (previous?[state.id]?.contextId != state.contextId ||
                  previous?[state.id] == null))
            state.id: state.contextId!,
      };
      final currentContainerIds = containerRepairCandidates.isEmpty
          ? const <String, String?>{}
          : await getTabsContainerId(
              containerRepairCandidates.keys,
            ).get().then(Map.fromEntries);
      final repairableContexts = containerRepairCandidates.entries
          .where((entry) => currentContainerIds[entry.key] == null)
          .map((entry) => entry.value)
          .toSet();
      final containerIdsByContext = await _containerIdsByContextualIdentity(
        repairableContexts,
      );
      final repairedContainerIds = <String, String>{
        for (final entry in containerRepairCandidates.entries)
          if (currentContainerIds[entry.key] == null)
            entry.key: ?containerIdsByContext[entry.value],
      };

      for (final state in next.values) {
        if (!parentSyncEligibleIds.contains(state.id)) {
          _pendingParentIds.remove(state.id);
          continue;
        }

        if (state.parentId == null) {
          _pendingParentIds.remove(state.id);
          continue;
        }

        final parentId = state.parentId!;
        if (parentId == state.id) {
          // A self-referential engine parent would create a hierarchy cycle.
          _pendingParentIds.remove(state.id);
          continue;
        }
        // Existence is the only gate — the parent's container is not compared
        // against the child's, see [seedParentFromEngineState].
        if (existingParentIds.contains(parentId)) {
          validatedParentIds[state.id] = parentId;
          _pendingParentIds.remove(state.id);
        } else {
          _pendingParentIds[state.id] = parentId;
        }
      }

      // Every parent written here is a late link — eligibility requires a row
      // without one — so it goes through [_linkLateParent], one row at a time
      // in current order, before the batch below.
      if (validatedParentIds.isNotEmpty) {
        final linkQuery = selectOnly(db.tab)
          ..addColumns([db.tab.id, db.tab.containerId])
          ..where(db.tab.id.isIn(validatedParentIds.keys))
          ..orderBy([OrderingTerm.asc(db.tab.orderKey)]);
        for (final row in await linkQuery.get()) {
          final childId = row.read(db.tab.id)!;
          final repairedContainerId = repairedContainerIds[childId];
          await _linkLateParent(
            childId,
            parentId: validatedParentIds[childId]!,
            containerId: repairedContainerId ?? row.read(db.tab.containerId),
            reposition: childPlacement == ChildTabPlacement.afterParent,
            repairedContainerId:
                repairedContainerId.mapNotNull(Value.new) ??
                const Value.absent(),
          );
        }
      }

      await batch((batch) {
        for (final state in next.values) {
          final previousState = previous?[state.id];
          final hasContainerRepair = repairedContainerIds.containsKey(state.id);
          final hasUrlChange = previousState?.url != state.url;
          final hasTitleChange = previousState?.title != state.title;
          final hasTabModeChange = previousState?.tabMode != state.tabMode;

          if (hasUrlChange ||
              hasTitleChange ||
              hasTabModeChange ||
              hasContainerRepair) {
            batch.update(
              db.tab,
              TabCompanion(
                containerId:
                    repairedContainerIds[state.id].mapNotNull(Value.new) ??
                    const Value.absent(),
                url: hasUrlChange ? Value(state.url) : const Value.absent(),
                title: hasTitleChange
                    ? Value(state.title)
                    : const Value.absent(),
                tabMode: hasTabModeChange
                    ? Value(state.tabMode.toDbValue())
                    : const Value.absent(),
                isolationContextId: hasTabModeChange
                    ? Value(state.isolationContextId)
                    : const Value.absent(),
              ),
              where: (t) => t.id.equals(state.id),
            );
          }
        }
      });
    });
  }

  /// [syncTabs] against the tab ids [readTabIds] returns, read inside the same
  /// transaction.
  ///
  /// For a snapshot of the native tab list: a tab is created natively inside
  /// the transaction that inserts its row ([upsertTabTransactional]), so the
  /// read here either sees that tab or happens before its creation starts. A
  /// snapshot read outside could miss a tab whose row then lands just before
  /// the deletion.
  Future<SyncTabsResult> syncTabsToSnapshot(
    Future<List<String>> Function() readTabIds, {
    ChildTabPlacement childPlacement = ChildTabPlacement.afterParent,
  }) {
    return db.transaction(
      () async => await syncTabs(
        retainTabIds: await readTabIds(),
        childPlacement: childPlacement,
      ),
    );
  }

  /// Syncs DB tab rows with the engine's active tab list.
  /// Returns metadata about deleted rows for follow-up cleanup.
  Future<SyncTabsResult> syncTabs({
    required List<String> retainTabIds,
    ChildTabPlacement childPlacement = ChildTabPlacement.afterParent,
  }) {
    return db.transaction(() async {
      final deleted =
          await (db.tab.delete()..where((t) => t.id.isNotIn(retainTabIds)))
              .goAndReturn();

      final deletedIsolationContainers = <String, Set<String?>>{};
      for (final tab in deleted) {
        if (tab.isolationContextId case final contextId?) {
          (deletedIsolationContainers[contextId] ??= {}).add(tab.containerId);
        }
      }

      await _recordClosedTabContainers(deleted);

      if (deleted.isNotEmpty) {
        _clearHistoryTimer?.cancel();

        _undoHistory.addAll({for (final tab in deleted) tab.id: tab});

        _clearHistoryTimer = Timer(const Duration(seconds: 5), () {
          //Dont keep things in memory
          _undoHistory.clear();
        });
      }

      final retainedTabIds = retainTabIds.toSet();
      _pendingParentIds.removeWhere(
        (childId, parentId) =>
            !retainedTabIds.contains(childId) ||
            !retainedTabIds.contains(parentId),
      );

      var currentOrderKey = await db.containerDao
          .generateLeadingOrderKey(null)
          .getSingle();

      await db.tab.insertAll(
        retainTabIds.map((id) {
          final insertable =
              _undoHistory[id] ??
              TabCompanion.insert(
                id: id,
                source: TabSource.syncEvent,
                orderKey: currentOrderKey,
                timestamp: DateTime.now(),
              );

          currentOrderKey = LexoRank.parse(currentOrderKey).genPrev().value;

          return insertable;
        }),
        onConflict: DoNothing(),
      );

      await _resolvePendingParents(childPlacement: childPlacement);

      return SyncTabsResult(
        deletedIsolationContainers: deletedIsolationContainers,
        deletedCount: deleted.length,
      );
    });
  }

  Selectable<TabQueryResult> queryTabs({
    required String matchPrefix,
    required String matchSuffix,
    required String ellipsis,
    required int snippetLength,
    required String searchString,
    int limit = 25,
  }) {
    final ftsQuery = db.buildFtsQuery(searchString);

    if (ftsQuery.isNotEmpty) {
      return db.definitionsDrift.queryTabsFullContent(
        query: ftsQuery,
        snippetLength: snippetLength,
        beforeMatch: matchPrefix,
        afterMatch: matchSuffix,
        ellipsis: ellipsis,
        limit: limit,
      );
    } else {
      return db.definitionsDrift.queryTabsBasic(
        query: db.buildLikeQuery(searchString),
        limit: limit,
      );
    }
  }

  SingleSelectable<int> tabsInIsolationGroup(String contextId) {
    return db.definitionsDrift.tabsInIsolationGroup(contextId: contextId);
  }

  /// The containers of isolation group [contextId]'s tabs, null for tabs in
  /// none; empty when it has no tab.
  Future<List<String?>> containerIdsInIsolationGroup(String contextId) {
    return db.definitionsDrift
        .isolationGroupContainerIds(contextId: contextId)
        .get();
  }

  Selectable<String?> allIsolationContextIds() {
    return db.definitionsDrift.allIsolationContextIds();
  }

  Selectable<IsolatedContextContainerPairsResult>
  isolatedContextContainerPairs() {
    return db.definitionsDrift.isolatedContextContainerPairs();
  }

  /// Every isolation context container [containerId]'s tabs use, shared with
  /// tabs outside it or not.
  Future<List<String>> isolationContextIdsInContainer(String containerId) {
    return db.definitionsDrift
        .isolationContextIdsInContainer(containerId: containerId)
        .get()
        .then((ids) => ids.nonNulls.toList());
  }

  /// The isolation contexts only container [containerId]'s tabs use.
  Future<List<String>> isolationContextIdsOnlyInContainer(String containerId) {
    return db.definitionsDrift
        .isolationContextIdsOnlyInContainer(containerId: containerId)
        .get()
        .then((ids) => ids.nonNulls.toList());
  }

  Selectable<HistoryExclusionTabsResult> historyExclusionTabs() {
    return db.definitionsDrift.historyExclusionTabs();
  }

  Future<void> setPinned(String id, {required bool pinned}) {
    final statement = _updateByIdStatement(id);
    return statement.write(TabCompanion(isPinned: Value(pinned)));
  }

  /// Sets "Keep awake" (D30) on [id].
  Future<void> setSleepExempt(String id, {required bool exempt}) {
    final statement = _updateByIdStatement(id);
    return statement.write(TabCompanion(sleepExempt: Value(exempt)));
  }

  /// Every "Keep awake" tab, which automatic sleep leaves alone.
  Selectable<String> getSleepExemptTabIds() {
    final query = selectOnly(db.tab)
      ..addColumns([db.tab.id])
      ..where(db.tab.sleepExempt.equals(true));

    return query.map((row) => row.read(db.tab.id)!);
  }

  Selectable<String> getPinnedTabIds() {
    final query = selectOnly(db.tab)
      ..addColumns([db.tab.id])
      ..where(db.tab.isPinned.equals(true));

    return query.map((row) => row.read(db.tab.id)!);
  }

  /// Locks [id] and returns how many rows changed: 0 when the tab has no row
  /// yet or is private, which the caller counts as a failure.
  ///
  /// Also deletes the tab's closed-tab tombstone. A locked tab that comes back
  /// from an undo or a restore must not be closed again as a stale restore.
  Future<int> lockTab(String id) {
    return transaction(() async {
      final updated =
          await (db.tab.update()..where(
                (t) =>
                    t.id.equals(id) &
                    t.tabMode.equalsValue(TabModeDbValue.private).not(),
              ))
              .write(const TabCompanion(isLocked: Value(true)));
      if (updated > 0) {
        await deleteClosedTabTombstones([id]);
      }
      return updated;
    });
  }

  /// Unlocks [id] and returns how many rows changed.
  Future<int> unlockTab(String id) => _updateByIdStatement(
    id,
  ).write(const TabCompanion(isLocked: Value(false)));

  /// Every locked tab, again whenever a lock changes.
  Selectable<String> getLockedTabIds() {
    final query = selectOnly(db.tab)
      ..addColumns([db.tab.id])
      ..where(db.tab.isLocked.equals(true));

    return query.map((row) => row.read(db.tab.id)!);
  }

  /// Which of [tabIds] are locked.
  Future<Set<String>> lockedTabIdsAmong(Iterable<String> tabIds) async {
    final ids = tabIds.toSet();
    if (ids.isEmpty) return const {};

    final query = selectOnly(db.tab)
      ..addColumns([db.tab.id])
      ..where(db.tab.id.isIn(ids) & db.tab.isLocked.equals(true));

    return (await query.map((row) => row.read(db.tab.id)!).get()).toSet();
  }

  /// Deletes container [id] only when every tab row still in it is one of
  /// [closedTabIds] and none is locked, and returns how many rows went.
  ///
  /// The cascade on `tab.container_id` takes the rows still in the container
  /// with it. A closed tab's row lingers until the next tab list sync, so the
  /// caller names the tabs it closed; any other row is of a tab that is still
  /// open (it joined after the caller last looked), and deleting the container
  /// would leave that tab without its row. One statement, so nothing can join
  /// between the check and the delete. The last guard behind the checks
  /// `ContainerDeletion.delete` makes first.
  Future<int> deleteContainerIfOnlyClosedTabs(
    String id, {
    required Set<String> closedTabIds,
  }) async {
    final deleted =
        await (db.container.delete()..where(
              (container) =>
                  container.id.equals(id) &
                  notExistsQuery(
                    db.tab.select()..where(
                      (tab) =>
                          tab.containerId.equals(id) &
                          (tab.isLocked.equals(true) |
                              tab.id.isNotIn(closedTabIds)),
                    ),
                  ),
            ))
            .go();
    if (deleted > 0) {
      // A row kept for an undo would come back pointing at the deleted
      // container, and the foreign key would fail the whole sync it is
      // written in. An undone tab of it comes back under no container.
      _undoHistory.removeWhere((_, tab) => tab.containerId == id);
    }
    return deleted;
  }

  Selectable<MapEntry<String, DateTime>> getTabTimestamps() {
    final query = selectOnly(db.tab)..addColumns([db.tab.id, db.tab.timestamp]);

    return query.map(
      (row) => MapEntry(row.read(db.tab.id)!, row.read(db.tab.timestamp)!),
    );
  }

  SingleOrNullSelectable<String> lastSubtreeTabIdByOrderKey(
    String tabId, {
    required String? containerId,
  }) {
    return db.definitionsDrift.lastSubtreeTabIdByOrderKey(
      tabId: tabId,
      containerId: containerId,
    );
  }

  Future<List<String>> getUnassignedRegularTabsOlderThan(DateTime threshold) {
    final query = selectOnly(db.tab)
      ..addColumns([db.tab.id])
      ..where(
        db.tab.containerId.isNull() &
            db.tab.timestamp.isSmallerThanValue(threshold) &
            db.tab.tabMode.equalsValue(TabModeDbValue.regular) &
            // The automatic cleanup keeps locked tabs.
            db.tab.isLocked.equals(false),
      );

    return query.map((row) => row.read(db.tab.id)!).get();
  }
}

/// Rolls a hand-over back whose check no longer holds
/// (`TabDao.handOverClosedDecision`).
class _NotAsChecked implements Exception {
  const _NotAsChecked();
}

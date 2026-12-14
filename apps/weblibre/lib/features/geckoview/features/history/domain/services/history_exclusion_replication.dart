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
import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:riverpod/riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:weblibre/features/geckoview/domain/providers/app_half_epoch.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/database.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/definitions.drift.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/providers.dart';

part 'history_exclusion_replication.g.dart';

/// The exclude-from-history state native needs to decide, per session, whether a
/// visit may reach Mozilla Places.
///
/// Keyed on tabs rather than Gecko contextIds: a container without cookie
/// isolation shares the default context with every other uncontained tab, so a
/// contextId cannot tell its sessions apart — the tab always can.
/// [knownTabIds] is what lets native distinguish "WebLibre says this tab is not
/// excluded" from "WebLibre hasn't seen this tab yet" (a `window.open` child),
/// where it falls back to inheriting the opener's exclusion.
class HistoryExclusionSnapshot with FastEquatable {
  /// Tabs whose container has exclude-from-history enabled.
  final List<String> excludedTabIds;

  /// Every tab WebLibre holds a row for whose container is decided, excluded
  /// or not. Not a placeholder the tab list sync wrote before anything said
  /// its container: it is in no container yet, and listed here it would
  /// retire the provisional mark native holds for the tab (an isolated
  /// notification window's, while the window waits to be filed in its
  /// container) before Dart can answer for it.
  final List<String> knownTabIds;

  /// Gecko contextual identities of excluded containers. Only cookie-isolated
  /// containers have one; native uses these before the first snapshot lands
  /// (cold start, headless path).
  final List<String> excludedContextIds;

  /// Ids of the excluded containers. Native follows them for the Custom Tabs
  /// it keeps associated with a container, which have no tab row.
  final List<String> excludedContainerIds;

  // ignore: fast_equatable_lint/missing_field_in_equatable_props
  /// Where the read of [excludedContainerIds] began among the reads
  /// [HistoryExclusionGenerations] orders. Not part of equality: a read that
  /// finds nothing changed is no news.
  final HistoryExclusionReadOrder order;

  /// The same projection as a tab → container map, for [VisitContainerRecorder],
  /// which has to resolve a tab the instant a visit is reported. Absent key = a
  /// tab WebLibre holds no row for; present with a null value = uncontained.
  ///
  /// Carried here rather than in a provider of its own so the underlying join is
  /// watched once. It participates in equality, so a tab moving between two
  /// containers with the same exclusion state re-emits (and re-pushes an
  /// identical snapshot to native) — rare, and cheaper than a second
  /// subscription to the same query.
  final Map<String, String?> tabContainerIds;

  HistoryExclusionSnapshot({
    required this.excludedTabIds,
    required this.knownTabIds,
    required this.excludedContextIds,
    required this.excludedContainerIds,
    required this.tabContainerIds,
    required this.order,
  });

  @override
  List<Object?> get hashParameters => [
    excludedTabIds,
    knownTabIds,
    excludedContextIds,
    excludedContainerIds,
    tabContainerIds,
  ];
}

/// Orders the reads of whether containers are excluded from history, so that
/// native can tell a snapshot read before a Custom Tab opened from one read
/// after (see `HistoryExclusions.registerCustomTab`).
///
/// A snapshot takes its generation before it reads, a Custom Tab after: a
/// snapshot of a higher generation then began its read after the tab's
/// ended, and knows at least what the tab did.
///
/// Generations count from one in each app half. Custom Tabs outlive it
/// (a hot restart, or Android recreating Flutter while Gecko lives on), so
/// native names each half with an epoch ([AppHalfEpoch]), taken before its
/// first read: the first snapshot of a new epoch takes over from the marks
/// every earlier one left, and a late update from a replaced half is ignored.
@Riverpod(keepAlive: true)
class HistoryExclusionGenerations extends _$HistoryExclusionGenerations {
  var _last = 0;

  @override
  void build() {}

  /// Where a snapshot about to be read stands among this app half's reads.
  Future<HistoryExclusionReadOrder> next() async {
    final epoch = await ref.read(appHalfEpochProvider).epoch;
    return HistoryExclusionReadOrder(epoch: epoch, generation: ++_last);
  }

  /// Opens [url] in a Custom Tab that stays out of history while any of the
  /// containers [containerIds] is excluded, as it does when it opens: read
  /// now, ordered among the snapshots ([GeckoBrowserService.openInCustomTab]),
  /// as a container passed in may be older than the snapshots native has had
  /// since. Completes with the tab's id, or with null, opening nothing, when
  /// [stillWanted] says no once that is read. [verbatimUrl] is loaded in place
  /// of [url]'s serialisation (`TabRepository.addTab`).
  Future<String?> openCustomTab({
    required Uri url,
    String? verbatimUrl,
    required bool private,
    required String? contextId,
    required List<String> containerIds,
    bool Function()? stillWanted,
  }) async {
    final exclusion = await _readForCustomTab(containerIds);
    if (!(stillWanted?.call() ?? true)) return null;
    return await GeckoBrowserService().openInCustomTab(
      url: url,
      verbatimUrl: verbatimUrl,
      private: private,
      contextId: contextId,
      containerIds: containerIds,
      excludeFromHistory: exclusion.excluded,
      exclusionOrder: exclusion.order,
    );
  }

  /// Whether any of the containers [containerIds] is excluded from history,
  /// read now, with where this read stands. Not excluded, and no order, for
  /// none.
  Future<({bool excluded, HistoryExclusionReadOrder? order})> _readForCustomTab(
    List<String> containerIds,
  ) async {
    if (containerIds.isEmpty) return (excluded: false, order: null);
    final epoch = await ref.read(appHalfEpochProvider).epoch;
    final excludedIds = {
      for (final container
          in await ref
              .read(tabDatabaseProvider)
              .containerDao
              .excludedHistoryContainers()
              .get())
        container.id,
    };
    return (
      excluded: containerIds.any(excludedIds.contains),
      order: HistoryExclusionReadOrder(epoch: epoch, generation: ++_last),
    );
  }
}

/// Read the snapshot once, outside the provider graph. Used at startup, before
/// the engine is initialized, where awaiting the streams below would be circular.
Future<HistoryExclusionSnapshot> readHistoryExclusionSnapshot(
  TabDatabase db,
  HistoryExclusionGenerations generations,
) async {
  final tabs = await db.tabDao.historyExclusionTabs().get();
  return await _readSnapshot(db, generations, tabs);
}

/// The snapshot of [tabs], with the excluded containers read now, after its
/// generation is taken ([HistoryExclusionGenerations]).
Future<HistoryExclusionSnapshot> _readSnapshot(
  TabDatabase db,
  HistoryExclusionGenerations generations,
  List<HistoryExclusionTabsResult> tabs,
) async {
  final order = await generations.next();
  final containers = await db.containerDao.excludedHistoryContainers().get();
  return _buildSnapshot(tabs, containers, order);
}

/// The tab → container map from the latest snapshot, for consumers that need to
/// resolve a tab synchronously.
@Riverpod(keepAlive: true)
Map<String, String?> tabContainerIds(Ref ref) {
  return ref
          .watch(
            watchHistoryExclusionSnapshotProvider.select(
              (value) => value.value,
            ),
          )
          ?.tabContainerIds ??
      const {};
}

HistoryExclusionSnapshot _buildSnapshot(
  List<HistoryExclusionTabsResult> tabs,
  List<ExcludedHistoryContainersResult> containers,
  HistoryExclusionReadOrder order,
) {
  final knownTabIds = <String>[];
  final excludedTabIds = <String>[];
  final tabContainerIds = <String, String?>{};

  for (final tab in tabs) {
    if (tab.settled) knownTabIds.add(tab.tabId);
    tabContainerIds[tab.tabId] = tab.containerId;
    if (tab.excluded != 0) {
      excludedTabIds.add(tab.tabId);
    }
  }

  return HistoryExclusionSnapshot(
    // Sorted so an unchanged set compares equal and doesn't re-push.
    excludedTabIds: excludedTabIds..sort(),
    knownTabIds: knownTabIds..sort(),
    excludedContextIds: containers.map((c) => c.contextId).nonNulls.toList()
      ..sort(),
    excludedContainerIds: containers.map((c) => c.id).toList()..sort(),
    tabContainerIds: tabContainerIds,
    order: order,
  );
}

/// The single subscription to the tab↔container projection; both the native
/// snapshot and [tabContainerIds] are derived from it.
///
/// Emits on every tab or container change, skipping repeats — the tab table is
/// written far more often (content, timestamps) than any of this changes. The
/// underlying query joins `container`, so flipping the setting on a container
/// re-runs it without touching any tab.
///
/// The wasted scans are deliberate. Coalescing tab writes (throttled table-update
/// ticks instead of `watch()`) does cut them, but a tab's `container_id` moving
/// into an excluded container *is* one of those writes, and it is indistinguishable
/// from a title or timestamp write until the projection has been read. Any delay
/// is therefore a window in which native still holds the pre-move exclusion state
/// and a load in that tab reaches Places — paying for a background query with a
/// leak, which is the wrong trade for this projection.
@Riverpod(keepAlive: true)
Stream<HistoryExclusionSnapshot> watchHistoryExclusionSnapshot(Ref ref) {
  final db = ref.watch(tabDatabaseProvider);
  final generations = ref.watch(historyExclusionGenerationsProvider.notifier);

  return db.tabDao
      .historyExclusionTabs()
      .watch()
      .asyncMap((tabs) => _readSnapshot(db, generations, tabs))
      .distinct();
}

/// Keeps native's exclude-from-history snapshot in sync with WebLibre's
/// containers and tabs. Activated eagerly at startup (and pushed once more
/// before engine init) so an excluded container never leaks a restored tab's
/// visit to Places.
@Riverpod(keepAlive: true)
Future<void> historyExclusionReplication(Ref ref) async {
  final snapshot = await ref.watch(
    watchHistoryExclusionSnapshotProvider.future,
  );

  await GeckoEngineSettingsService().setHistoryExclusions(
    excludedTabIds: snapshot.excludedTabIds,
    knownTabIds: snapshot.knownTabIds,
    excludedContextIds: snapshot.excludedContextIds,
    excludedContainerIds: snapshot.excludedContainerIds,
    order: snapshot.order,
  );
}

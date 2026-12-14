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
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/features/geckoview/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_freeze.dart';
import 'package:weblibre/utils/lru_cache.dart';

part 'container_membership_gate.g.dart';

/// What a change does to a container's membership.
enum ContainerChange {
  /// A regular tab joins it (opened, duplicated or restored into it). Allowed
  /// into a frozen container: the tab runs in the container's context, which
  /// holds it until Resume.
  addition,

  /// A tab moves in or out, an isolated tab is created in it (its own
  /// context would be outside the freeze), or its storage identity changes.
  /// Refused while the container is restricted.
  membership,
}

/// One deletion in flight.
class _Deletion {
  final finished = Completer<void>();

  /// Tabs the engine opened from the container's pages meanwhile, refused
  /// by [ContainerMembershipGate.whileChanging].
  final openedTabIds = <String>{};
}

/// Coordinates operations that change which tabs belong to a container with
/// the operations that need that membership to hold still: deleting a
/// container, and freezing or resuming one (5.7 of the tab lock and freeze
/// plan).
///
/// **Deletion.** Every operation that adds a tab to a
/// container, restores one into it or moves one in or out holds a **change**
/// reservation on it from its decision until its row is written
/// ([whileChanging]). A deletion takes a **deleting** reservation
/// ([whileDeleting]) only while no change is in flight, and while it holds
/// one no change can start. So no tab can join a container after its deletion
/// read the members, and lose its row to the cascade: a check before the
/// addition would not do, since the addition goes on after it.
///
/// **Freeze** (D19, D21, D27). The gate knows which containers native
/// restricts from a revisioned snapshot of native's registry
/// ([GeckoTabLifecycleService.lifecycleSnapshot]), read before it decides
/// anything ([seed]), and a freeze or Resume holds an **operation**
/// reservation on its container while it runs ([whileOperating]). A container
/// is restricted while the snapshot says so, while an operation holds it, or
/// while native is in recovery mode (every container then). Changes of kind
/// [ContainerChange.membership] are refused for a restricted container
/// ([ContainerFrozenException]); regular additions are not. When an operation
/// ends, the gate reads a fresh snapshot, while the reservation still holds
/// the container; if that read fails, every container counts as restricted
/// until a read succeeds. Native's own changes (a background relift, a
/// release, the start-time reconciliation) arrive as snapshots on
/// [GeckoEventService.contextFreezeEvents]. Every snapshot, read or reported,
/// is taken only when its revision is not older than the one held, so a
/// delayed one cannot undo a newer Resume or freeze. Operation replies never
/// set the gate's state.
///
/// A deletion refuses rather than waits, and a change nested in another's
/// reservation (a move that reopens the tab with `addTab`) passes: the outer
/// reservation already keeps the deletion from starting.
///
/// Two kinds of change cannot simply be refused:
///
/// - A tab the engine opened by itself from one of the container's pages (a
///   popup) exists already. Its refusal is recorded ([whileChanging]'s
///   `openedTabId`), the deletion closes it with the container's own tabs
///   ([tabsOpenedDuringDeletion]), and its owner settles what is left once
///   the deletion is over ([deletionFinished]).
///   Its own windows, and any window whose opener's row is gone by the time
///   the engine reports it, belong to the container as well: the gate keeps
///   the tabs a deletion took or refused ([deletionLineageOf]), so that the
///   tab repository can file them with it.
/// - An undo close restores tabs whose containers are known only once they
///   are back. It holds off every deletion ([whileChangingAnywhere]) until
///   their rows are written, and a Resume's release of isolation groups
///   ([whileReleasing]) with it: neither starts while the other runs.
///
/// Lock order, everywhere: this gate first, then the tab repository's close
/// lock. The gate's decisions are synchronous and never wait on the engine,
/// so a slow or hung engine call cannot hold up another decision.
@Riverpod(keepAlive: true)
class ContainerMembershipGate extends _$ContainerMembershipGate {
  final _deletions = <String, _Deletion>{};

  /// In-flight changes per container.
  final _changes = <String, int>{};

  /// In-flight changes that may touch any container.
  int _changesAnywhere = 0;

  /// Isolation group releases of Resumes in flight ([whileReleasing]).
  int _releases = 0;

  /// Tabs a deletion took (its members) or refused (windows its pages opened),
  /// with the container; the 1000 recorded last. Their rows no longer say so:
  /// refused into no container, or gone with the container.
  final _deletionLineage = LRUCache<String, String>(1000);

  /// Freezes and Resumes running, per container.
  final _operations = <String, int>{};

  /// Clears of a container's storage running, or that Gecko has not
  /// confirmed ended ([holdClearing]), with the contexts they delete the data
  /// of. A clear of storage no container is known to own (one an earlier
  /// Dart run started, [recoverClears]) has none.
  final _clears = <({String? containerId, List<String> contextIds})>[];

  /// Changes a clear may not run alongside ([whileChanging]'s
  /// `refusedWhileClearing`) in flight, per container and per context they
  /// bring a tab into, and what a clear starting waits on ([holdClearing]):
  /// completed whenever one of them, or a change of containers known only
  /// once it is done ([whileChangingAnywhere]), ends.
  final _clearSensitive = <String, int>{};
  final _clearSensitiveContexts = <String, int>{};
  Completer<void>? _clearSensitiveEnded;

  /// Containers a "Clear data" runs on, from the close of its tabs to their
  /// reopen ([whileClearingContainer]).
  final _clearOperations = <String>{};

  /// What [recoverClears] found running: until it has, a change a clear may
  /// not run alongside waits for it.
  Future<void>? _clearsRecovered;

  /// Completed once the last of them ends ([operationsFinished]).
  final _operationsDone = <String, Completer<void>>{};

  /// Native's registry as last read; null until [seed] succeeded.
  LifecycleSnapshot? _snapshot;

  /// Whether [_snapshot] may be behind native: the read after an operation
  /// failed, so a freeze it ran may be missing. Every container counts as
  /// restricted then, and the next [seed] reads again.
  bool _stale = false;

  /// The read [seed] is waiting for, shared by every decision meanwhile.
  Future<void>? _seeding;

  /// The containers [_snapshot]'s records hold, by native's account
  /// ([OwnerFreezeState]): not one that only has an isolation group whose
  /// release did not finish.
  Map<String, OwnerFreezeState> _restrictedOwners = const {};

  GeckoTabLifecycleService get _lifecycle =>
      ref.read(geckoTabLifecycleServiceProvider);

  /// Reads native's registry before the gate decides anything, once it
  /// succeeded and since the last one failed. A failure is not remembered:
  /// the next decision tries again, and treats every container as restricted
  /// meanwhile (fail closed).
  Future<void> seed() {
    if (_snapshot != null && !_stale) return Future.value();
    return _seeding ??= refresh().whenComplete(() => _seeding = null);
  }

  /// Reads native's registry now, and takes it unless it is older than the
  /// one held. A read that fails leaves the gate [_stale].
  Future<void> refresh() async {
    try {
      _adopt(await _lifecycle.lifecycleSnapshot());
      _stale = false;
    } catch (error, stackTrace) {
      _stale = true;
      logger.e(
        'Could not read the container freeze registry; treating every '
        'container as frozen',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Takes [snapshot] unless it is older than the one held.
  void _adopt(LifecycleSnapshot snapshot) {
    final current = _snapshot;
    if (current != null && snapshot.revision < current.revision) return;
    _snapshot = snapshot;
    _restrictedOwners = {
      for (final owner in snapshot.owners) owner.ownerId: owner,
    };
  }

  /// Takes the snapshot native returned from the startup reconciliation or
  /// reconstruction (5.5, 5.6). Until it arrives, decisions go by the
  /// snapshot held.
  void adoptStartupSnapshot(LifecycleSnapshot snapshot) {
    _adopt(snapshot);
    _stale = false;
  }

  /// Whether [containerId] is restricted as far as membership is concerned:
  /// frozen in some phase, being frozen or resumed, or in recovery. Also true
  /// while the registry could not be read. Null, the unassigned tabs, never
  /// is.
  bool isRestricted(String? containerId) {
    if (containerId == null) return false;
    final snapshot = _snapshot;
    if (snapshot == null || _stale) return true;
    return snapshot.mode == LifecycleRegistryMode.recovery ||
        _restrictedOwners.containsKey(containerId) ||
        _operations.containsKey(containerId);
  }

  /// Whether the last snapshot says [containerId] is restricted (frozen in
  /// some phase, or every container in recovery). False while no snapshot
  /// was read, or the last read failed: unlike [isRestricted], for decisions
  /// that must not loosen anything on a guess, such as skipping a routing
  /// check.
  bool isFrozen(String? containerId) {
    final snapshot = _snapshot;
    if (containerId == null || snapshot == null || _stale) return false;
    return snapshot.mode == LifecycleRegistryMode.recovery ||
        _restrictedOwners.containsKey(containerId);
  }

  /// Whether the last snapshot says [contextId] is restricted: a record of
  /// its own, or recovery. False while no snapshot was read, or the last
  /// read failed ([hasRegistrySnapshot]).
  bool isContextRestricted(String contextId) {
    final snapshot = _snapshot;
    if (snapshot == null || _stale) return false;
    return snapshot.mode == LifecycleRegistryMode.recovery ||
        contextRecord(contextId) != null;
  }

  /// [contextId]'s record in the last snapshot; null without one, or while
  /// no snapshot was read.
  ContextFreezeState? contextRecord(String contextId) => _snapshot?.contexts
      .firstWhereOrNull((context) => context.contextId == contextId);

  /// The contexts whose records in the last snapshot hold [containerId]
  /// ([isFrozen]); unlike [contextsOwnedBy], not one only waiting for its
  /// data to be deleted.
  List<String> contextsHolding(String containerId) =>
      _restrictedOwners[containerId]?.contextIds ?? const [];

  /// The contexts the last snapshot records for [containerId], in any phase.
  List<String> contextsOwnedBy(String containerId) => [
    for (final context in _snapshot?.contexts ?? const <ContextFreezeState>[])
      if (context.ownerId == containerId) context.contextId,
  ];

  /// Whether a snapshot of native's registry was read, and the last read did
  /// not fail since.
  bool hasRegistrySnapshot() => _snapshot != null && !_stale;

  /// The containers with a context in [phase], as of the last snapshot.
  Set<String> ownersInPhase(ContextFreezePhase phase) => {
    for (final context in _snapshot?.contexts ?? const <ContextFreezeState>[])
      if (context.phase == phase) ?context.ownerId,
  };

  /// Whether native is in recovery mode (D23), as of the last snapshot.
  bool isInRecovery() => _snapshot?.mode == LifecycleRegistryMode.recovery;

  /// Runs [operation], a freeze or Resume of [containerId], holding an
  /// operation reservation on it, then reads a fresh snapshot. Returns null
  /// without running it while the container is being deleted, while a
  /// membership change of it is in flight, or, unless [concurrentWithOthers],
  /// while another operation on it runs (a second freeze is ignored, 5.4). A
  /// Resume passes [concurrentWithOthers]: it is how "Stop freezing and
  /// resume" reaches a running freeze.
  Future<T?> whileOperating<T>(
    String containerId,
    Future<T> Function() operation, {
    bool concurrentWithOthers = false,
  }) async {
    await seed();
    if (_deletions.containsKey(containerId) ||
        _changes.containsKey(containerId) ||
        _changesAnywhere > 0 ||
        (!concurrentWithOthers && _operations.containsKey(containerId))) {
      return null;
    }
    _acquire(_operations, containerId);

    try {
      return await operation();
    } finally {
      // Read while the reservation still holds the container, so no change
      // gets in between the reservation's end and the fresh snapshot.
      await refresh();
      _release(_operations, containerId);
      if (!_operations.containsKey(containerId)) {
        _operationsDone.remove(containerId)?.complete();
      }
    }
  }

  /// Completes once no freeze or Resume of [containerId] runs
  /// ([whileOperating]).
  Future<void> operationsFinished(String containerId) =>
      _operations.containsKey(containerId)
      ? (_operationsDone[containerId] ??= Completer()).future
      : Future.value();

  /// How many freezes and Resumes of [containerId] hold an operation
  /// reservation ([whileOperating]) right now, the caller's own included.
  int operationsOn(String containerId) => _operations[containerId] ?? 0;

  /// Counts one more reservation of [id] in [reservations].
  static void _acquire(Map<String, int> reservations, String id) =>
      reservations.update(id, (count) => count + 1, ifAbsent: () => 1);

  /// Counts one reservation of [id] in [reservations] less; none left drops
  /// it.
  static void _release(Map<String, int> reservations, String id) {
    final count = reservations[id]! - 1;
    if (count == 0) {
      reservations.remove(id);
    } else {
      reservations[id] = count;
    }
  }

  void _rememberLineage(String tabId, String containerId) =>
      _deletionLineage.set(tabId, containerId);

  /// Runs [change], which adds, restores or moves tabs into or out of
  /// [containerIds], holding a change reservation on each of them. Null ids,
  /// the unassigned tabs, need none.
  ///
  /// Throws [ContainerBeingDeletedException], running nothing, when one of
  /// them is being deleted. An automatic change is dropped with it rather than
  /// redirected: another container would route the page differently.
  ///
  /// A change of kind [ContainerChange.membership] also throws
  /// [ContainerFrozenException] for a restricted container (D19).
  ///
  /// [openedTabId] names a tab the engine already opened from one of the
  /// container's pages. On a refusal it is recorded for the deletion to close
  /// (see the class documentation).
  ///
  /// [refusedWhileClearing] for a change the user or the app asks for (an
  /// open, a restore, a move, a notification tap) rather than one that files
  /// a tab the engine runs already: throws [ContainerStorageClearingException]
  /// while the data of one of the containers, or of one of [contextIds], is
  /// being deleted ([holdClearing]). [contextIds] are the storages the change
  /// brings a tab into or takes one out of: an isolated tab can carry a
  /// context into another container or into none, and a clear an earlier
  /// Dart run started may have no container known ([recoverClears]). A clear
  /// starting waits for such a change under way on its container or its
  /// contexts.
  ///
  /// A change made inside another `refusedWhileClearing` one, which it is
  /// part of, goes on under that one's reservation as far as clears go: the
  /// tab a move closed is reopened in its new container by an open of its
  /// own, and a clear the move's reservation holds off waits for that open
  /// too ([holdClearing]), rather than refusing it with the tab gone. A
  /// clear that does not wait for the enclosing change refuses it as any.
  ///
  /// Every wait comes first, then the checks and the reservations in one
  /// step: no deletion, freeze or clear starts between the two.
  Future<T> whileChanging<T>(
    Iterable<String?> containerIds,
    Future<T> Function() change, {
    String? openedTabId,
    ContainerChange kind = ContainerChange.addition,
    bool refusedWhileClearing = false,
    Iterable<String?> contextIds = const [],
  }) async {
    final ids = containerIds.nonNulls.toSet();
    final contexts = refusedWhileClearing
        ? contextIds.nonNulls.toSet()
        : const <String>{};
    if (ids.isEmpty && contexts.isEmpty) return await change();

    if (kind == ContainerChange.membership && ids.isNotEmpty) await seed();
    if (refusedWhileClearing) await _clearsRecovered;

    for (final id in ids) {
      final deletion = _deletions[id];
      if (deletion != null) {
        if (openedTabId != null) {
          deletion.openedTabIds.add(openedTabId);
          _rememberLineage(openedTabId, id);
        }
        throw ContainerBeingDeletedException(id);
      }
    }
    if (refusedWhileClearing) {
      final within = _admittedAround();
      for (final clear in _clears) {
        if (_waitsForAny(clear, within)) continue;
        final containerId = clear.containerId;
        if ((containerId != null && ids.contains(containerId)) ||
            clear.contextIds.any(contexts.contains)) {
          throw ContainerStorageClearingException(containerId);
        }
      }
    }
    if (kind == ContainerChange.membership) {
      for (final id in ids) {
        if (isRestricted(id)) throw ContainerFrozenException(id);
      }
    }
    for (final id in ids) {
      _acquire(_changes, id);
      if (refusedWhileClearing) _acquire(_clearSensitive, id);
    }
    for (final contextId in contexts) {
      _acquire(_clearSensitiveContexts, contextId);
    }
    final admitted = refusedWhileClearing ? _Admitted(ids, contexts) : null;

    try {
      if (admitted == null) return await change();
      return await runZoned(change, zoneValues: {_admittedKey: admitted});
    } finally {
      admitted?.active = false;
      for (final id in ids) {
        _release(_changes, id);
        if (refusedWhileClearing) _release(_clearSensitive, id);
      }
      for (final contextId in contexts) {
        _release(_clearSensitiveContexts, contextId);
      }
      if (refusedWhileClearing) _clearSensitiveEnd();
    }
  }

  /// The `refusedWhileClearing` changes still running that the code running
  /// now is part of ([whileChanging]), innermost first.
  static List<_Admitted> _admittedAround() {
    final around = <_Admitted>[];
    for (Zone? zone = Zone.current; zone != null; zone = zone.parent) {
      if (zone[_admittedKey] case final _Admitted admitted
          when admitted.active && !around.contains(admitted)) {
        around.add(admitted);
      }
    }
    return around;
  }

  /// Whether [clear] waits for one of [changes] before it starts
  /// ([holdClearing]): it deletes the storage of a container one of them
  /// holds, or a context one of them brings a tab into. Present while one of
  /// them runs, it started after that one was let in, which a clear running
  /// already refuses.
  static bool _waitsForAny(
    ({String? containerId, List<String> contextIds}) clear,
    List<_Admitted> changes,
  ) => changes.any(
    (change) =>
        (clear.containerId != null && change.ids.contains(clear.containerId)) ||
        clear.contextIds.any(change.contexts.contains),
  );

  /// Tells a clear waiting to start ([holdClearing]) that a change it waits
  /// for may have ended.
  void _clearSensitiveEnd() {
    _clearSensitiveEnded?.complete();
    _clearSensitiveEnded = null;
  }

  /// Keeps the storage of container [containerId] from the changes asked for
  /// ([whileChanging]'s `refusedWhileClearing`) until the function it
  /// completes with is called: from before the clear the user asked for
  /// starts until Gecko confirms it ended, which may be long past the clear's
  /// own bound. A tab opened into it meanwhile, restored there, or moved into
  /// or out of it with its storage, would lose what it stores to the clear,
  /// and a notification tap would wake its worker there. Moves elsewhere are
  /// not held up. [contextIds] are the contexts whose data the clear deletes,
  /// for a check by storage ([clearingContainerOf]).
  ///
  /// Refuses such changes at once, and completes once those already under
  /// way are done, the changes of containers known only afterwards (an undo)
  /// included: the clear starts after them, never alongside. A caller that
  /// holds such a change of [containerId] itself would wait for good. Calling
  /// the function again does nothing.
  ///
  /// Holds nest: a caller can hold every storage a clear might delete while
  /// it reads which of them it does, and the clear then holds its own before
  /// that hold ends (`TabRepository.closeAndReopenContainerTabs`).
  Future<void Function()> holdClearing(
    String containerId,
    List<String> contextIds,
  ) async {
    final release = _holdClearing(containerId, contextIds);
    bool busy() =>
        _clearSensitive.containsKey(containerId) ||
        contextIds.any(_clearSensitiveContexts.containsKey) ||
        _changesAnywhere > 0;
    try {
      while (busy()) {
        await (_clearSensitiveEnded ??= Completer<void>()).future;
      }
    } catch (_) {
      release();
      rethrow;
    }
    return release;
  }

  /// Runs [clear], a "Clear data" of container [containerId] from the close
  /// of its tabs to their reopen, as the only one on it: another would close
  /// and clear while this one reopens its tabs into storage it is deleting.
  /// Throws [ContainerStorageClearingException], running nothing, while one
  /// runs, or Gecko still deletes the container's data ([isClearing]).
  Future<T> whileClearingContainer<T>(
    String containerId,
    Future<T> Function() clear,
  ) async {
    await _clearsRecovered;
    if (_clearOperations.contains(containerId) || isClearing(containerId)) {
      throw ContainerStorageClearingException(containerId);
    }
    _clearOperations.add(containerId);
    try {
      return await clear();
    } finally {
      _clearOperations.remove(containerId);
    }
  }

  /// [holdClearing] without waiting: for clears running already.
  void Function() _holdClearing(String? containerId, List<String> contextIds) {
    final clear = (containerId: containerId, contextIds: [...contextIds]);
    _clears.add(clear);
    var released = false;
    return () {
      if (released) return;
      released = true;
      _clears.remove(clear);
    };
  }

  /// Takes over the clears Gecko was still running when this Dart run
  /// started, which [read] lists ([GeckoDeleteBrowserDataService]): each
  /// context, with the container found to own it, if any, is held as
  /// [holdClearing] holds it until [settled] completes for it. Changes a
  /// clear may not run alongside wait until this is done: one taken before
  /// it would not see the clear. A [read] that fails is tried again after
  /// [retryDelay], however long that takes: taken for none running, it
  /// would let them through. The first [read] waits for [readable], when
  /// given: asked before native can answer, it would only fail, and the
  /// changes waiting would wait out a [retryDelay] at every start (S4).
  void recoverClears(
    Future<List<({String contextId, String? containerId})>> Function() read, {
    required Future<void> Function(String contextId) settled,
    Future<void>? readable,
    Duration retryDelay = const Duration(seconds: 1),
  }) {
    _clearsRecovered = () async {
      await readable;
      while (ref.mounted) {
        try {
          for (final (:contextId, :containerId) in await read()) {
            final release = _holdClearing(containerId, [contextId]);
            unawaited(
              settled(contextId).then((_) => release(), onError: (Object _) {}),
            );
          }
          return;
        } catch (error, stackTrace) {
          logger.e(
            'Could not read the clears Gecko still runs; asking again',
            error: error,
            stackTrace: stackTrace,
          );
        }
        await Future<void>.delayed(retryDelay);
      }
    }();
  }

  /// Whether the data of [containerId]'s storage is being deleted
  /// ([holdClearing]).
  bool isClearing(String containerId) =>
      _clears.any((clear) => clear.containerId == containerId);

  /// Whether a clear deletes the data of context [contextId]
  /// ([holdClearing]), with the container it was asked for; null while none
  /// does. A clear an earlier Dart run started may name none.
  ({String? containerId})? clearOf(String contextId) => switch (_clears
      .firstWhereOrNull((clear) => clear.contextIds.contains(contextId))) {
    final clear? => (containerId: clear.containerId),
    null => null,
  };

  /// Waits for the clears an earlier Dart run left running to be taken over
  /// ([recoverClears]), for a check by storage ([clearOf]).
  Future<void> clearsRecovered() async => await _clearsRecovered;

  /// Runs [change] holding off every deletion, for a change whose containers
  /// are known only once it is done. Returns null without running it while a
  /// deletion is in flight, or while a Resume releases isolation groups
  /// ([whileReleasing]).
  Future<T?> whileChangingAnywhere<T>(Future<T> Function() change) async {
    if (_deletions.isNotEmpty || _releases > 0) return null;
    _changesAnywhere++;

    try {
      return await change();
    } finally {
      _changesAnywhere--;
      _clearSensitiveEnd();
    }
  }

  /// Runs [release], a Resume deleting the data of isolation groups whose
  /// last tab closed while their container was frozen (D32), while no change
  /// of unknown containers runs ([whileChangingAnywhere]); returns null
  /// without running it while one does. An undo close restores tabs into
  /// the storage they were closed in, and its check that the freeze still
  /// holds that storage would pass for a group whose release has not been
  /// recorded yet: back meanwhile, its tab would lose its site data. The
  /// Resume already holds its container ([whileOperating]).
  Future<T?> whileReleasing<T>(Future<T> Function() release) async {
    if (_changesAnywhere > 0) return null;
    _releases++;

    try {
      return await release();
    } finally {
      _releases--;
    }
  }

  /// Runs [delete] holding a deleting reservation on [containerId], or
  /// returns null without running it while another deletion of it, a change
  /// to it, or a freeze or Resume of it is in flight (D35).
  Future<T?> whileDeleting<T>(
    String containerId,
    Future<T> Function() delete,
  ) async {
    if (_changes.containsKey(containerId) ||
        _changesAnywhere > 0 ||
        _operations.containsKey(containerId) ||
        _deletions.containsKey(containerId)) {
      return null;
    }
    final deletion = _deletions[containerId] = _Deletion();

    try {
      return await delete();
    } finally {
      _deletions.remove(containerId);
      deletion.finished.complete();
    }
  }

  /// The tabs the engine opened from [containerId]'s pages since its deletion
  /// started, which that deletion closes with the container's own tabs.
  Set<String> tabsOpenedDuringDeletion(String containerId) => {
    ...?_deletions[containerId]?.openedTabIds,
  };

  /// Records [tabIds] as taken by the deletion of [containerId], before it
  /// closes them: a window one of them opens, reported after its row went
  /// with the container, belongs to the container too.
  void recordDeletionMembers(String containerId, Iterable<String> tabIds) {
    for (final tabId in tabIds) {
      _rememberLineage(tabId, containerId);
    }
  }

  /// Records [tabId], a window opened from a tab of [containerId] whose own
  /// row no longer says so, for the deletion of [containerId] if one is in
  /// flight (it closes it with the container's tabs) and for the windows it
  /// opens in turn.
  void recordOpenedFrom(String containerId, String tabId) {
    _rememberLineage(tabId, containerId);
    _deletions[containerId]?.openedTabIds.add(tabId);
  }

  /// The container whose deletion took or refused [tabId], or that [tabId]
  /// was opened from by such a tab; null for any other tab. It may no longer
  /// exist, and a deletion that was refused leaves it in place.
  String? deletionLineageOf(String tabId) => _deletionLineage.peek(tabId);

  /// Completes once [containerId] is not being deleted.
  Future<void> deletionFinished(String containerId) =>
      _deletions[containerId]?.finished.future ?? Future.value();

  /// Whether [containerId] is being deleted. Null, the unassigned tabs, never
  /// is.
  bool isBeingDeleted(String? containerId) =>
      containerId != null && _deletions.containsKey(containerId);

  @override
  void build() {
    final snapshots = ref
        .watch(eventServiceProvider)
        .contextFreezeEvents
        .listen(_adopt);
    ref.onDispose(snapshots.cancel);
  }
}

/// The zone key under which [ContainerMembershipGate.whileChanging] runs a
/// `refusedWhileClearing` change, with its [_Admitted] reservation.
final _admittedKey = Object();

/// A `refusedWhileClearing` change [ContainerMembershipGate.whileChanging]
/// let in: the containers and contexts it holds, while it runs.
class _Admitted {
  final Set<String> ids;
  final Set<String> contexts;
  bool active = true;

  _Admitted(this.ids, this.contexts);
}

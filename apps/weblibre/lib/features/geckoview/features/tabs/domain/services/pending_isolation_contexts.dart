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
import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:riverpod/riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:weblibre/core/async/coalescing_runner.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_list.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/daos/tab.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/opened_container_filing.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_membership_gate.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/isolation_holds.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/isolation_membership.dart';

part 'pending_isolation_contexts.g.dart';

/// The ids of the tabs in the engine's store right now, asked of native, not
/// the debounced list [tabListProvider] mirrors, which can be behind (or
/// ahead) of a tab just opened.
@Riverpod(keepAlive: true)
Future<List<String>> Function() engineTabIds(Ref ref) =>
    GeckoTabService().getTabIds;

/// The tab selected in the engine's store right now, asked of native, not
/// the Dart selection (`selectedTabProvider`), which can be behind it, as
/// [tabListProvider] can be for [engineTabIds].
@Riverpod(keepAlive: true)
Future<String?> Function() engineSelectedTabId(Ref ref) =>
    GeckoTabService().getSelectedTabId;

/// The ids of the tabs in the engine's store that run in a context, asked of
/// native, which knows every tab's context: that of a window whose row has
/// not arrived, or whose tab mode has not, included.
@Riverpod(keepAlive: true)
Future<List<String>> Function(String contextId) engineTabIdsInContext(
  Ref ref,
) => GeckoTabService().getTabIdsInContext;

/// One tab being opened, holding its isolation context in its container
/// ([PendingIsolationContexts.reserve]). Compared by identity on purpose: two
/// tabs opened into the same pair each hold their own.
final class IsolationContextReservation {
  final String contextId;

  /// Null for a tab opened in no container: its reservation is no pair, and
  /// only keeps its context decided for both routing snapshots, by native's
  /// hold ([IsolationHolds]), until its row does.
  final String? containerId;

  /// The hold native keeps for it ([IsolationHolds]), which outlives this Dart
  /// run: the engine may have created the tab when Flutter is recreated, and
  /// the reservation goes with the run.
  final String holdId;

  /// How long that hold may have to last: an ordinary tab's open ends with
  /// its row, a Custom Tab's window may use the context for good.
  final IsolationHoldLifetime lifetime;

  IsolationContextReservation._(this.contextId, this.containerId, this.lifetime)
    : holdId = newOpenHoldId();

  /// One for a test's own [PendingIsolationContexts], which hands it out
  /// without native.
  @visibleForTesting
  IsolationContextReservation.forTest(String contextId, String containerId)
    : this._(contextId, containerId, IsolationHoldLifetime.open);

  IsolationHold _toHold(IsolationHoldLifetime lifetime) => IsolationHold(
    holdId: holdId,
    contextId: contextId,
    containerId: containerId,
    lifetime: lifetime,
  );
}

/// What [PendingIsolationContexts]' look at the opens builds the tabs whose
/// container choices it keeps from, besides the rows.
typedef _WatchInputs = ({
  IsolationHoldsState? holds,
  Map<String, String> tabs,
  Set<IsolationContextReservation> waits,
});

/// Isolation contexts of isolated tabs being opened into a container, each to
/// the containers it is being opened into, while the tabs have no rows that
/// carry them.
///
/// [isolatedContextContainerMapProvider] reads the rows, and a tab's row is
/// written only after the engine has created the tab and started its load.
/// Until then the routing snapshot would route the context as if the tab were
/// not there: a new context as if it were in no container, past the
/// container's proxy, and one reused from a tab in another container (a child
/// of an isolated tab) by that container alone. Held here first, the context
/// gets the route its new container brings before the tab exists
/// (`TabRepository.addTab`).
///
/// An open in no container can reserve too: a duplicate whose group route
/// it waits for (`TabRepository.duplicateTab`). Its reservation is no pair,
/// as no container routes the context; native's hold keeps the context
/// decided for both snapshots (`decidedIsolationContextsProvider`), which
/// an isolated context its rows do not carry yet is not, and ends as an
/// open's does.
///
/// Each open holds its own reservation, whatever another holds or a row
/// carries: another open can fail, and another tab can close. One ends when
/// its open fails before the engine created its tab ([release]) or, once its
/// own row is [written], when the rows carry its pair or the engine confirms
/// its tab is closed. One whose context may be making requests without a row
/// ever carrying its pair is [hold]: it stays for as long as Gecko's process
/// runs, a later Dart run included, as native's hold ([IsolationHolds]).
/// That is the tab of an open whose row failed (`TabRepository._endFailedOpen`),
/// an isolated Custom Tab, which never gets a row
/// (`TabRepository.openIsolatedCustomTab`), and an isolation group a Resume
/// lets run with no tab of its own, kept by a web app window
/// (`ContainerFreezeService.resume`). Gecko tears a closed session down on its
/// own thread and reports nothing when it is done, and a service worker of
/// the context can outlive its windows, so nothing says when the context
/// stops making requests.
///
/// Every reservation is held in native ([IsolationHolds]) before [reserve]
/// returns, so before the engine can create a tab under it, and ends there with
/// it. Native's holds are part of the pairs, those of an earlier Dart run
/// included. That run's holds for opens it did not see through are ended here
/// by what became of each open's own tab, which is filed in the container its
/// open named first ([_endStaleOpenHolds]).
@Riverpod(keepAlive: true)
class PendingIsolationContexts extends _$PendingIsolationContexts {
  final _reservations = <IsolationContextReservation>{};

  /// For each [written] reservation, its tab and the watch on its row.
  final _writtenTabIds = <IsolationContextReservation, String>{};
  final _rowWatches = <IsolationContextReservation, StreamSubscription<bool>>{};

  /// [written] reservations whose tab's row was last read missing.
  final _rowMissing = <IsolationContextReservation>{};

  /// Reservations no open is under way for any more ([hold]).
  final _held = <IsolationContextReservation>{};

  /// The runs of [_endStaleOpenHolds]: one of its inputs changing during a
  /// pass runs it again before it completes. A pass that fails is logged and
  /// the run goes on.
  late final _staleOpenHolds = CoalescingRunner(() async {
    try {
      await _endStaleOpenHoldsOnce();
    } catch (e, st) {
      logger.w(
        'Could not end the holds of opens an earlier Dart run left',
        error: e,
        stackTrace: st,
      );
    }
  }, keepGoing: () => ref.mounted);

  /// The tab each of this run's opens got, by the id of its hold
  /// ([written]), for as long as native's holds list it: native records the
  /// tab on the hold after this run last read it, and a move of the tab is
  /// recorded until native confirms the hold's release
  /// ([watchedAmong]).
  final _tabOfHold = <String, String>{};

  /// The tabs moves were last recorded for, whose choices are kept
  /// (`TabDao.forgetContainerChoices`).
  Set<String>? _choicesKeptFor;

  /// Containers whose deletion, or whose freeze or Resume, kept a tab out of
  /// the container its open named: looked at again once it ends.
  final _awaitedDeletions = <String>{};
  final _awaitedOperations = <String>{};

  /// Looks at the stale open holds again when a freeze changes, while one
  /// kept a tab out of the container its open named.
  ProviderSubscription<Object?>? _freezeWatch;

  /// For each hold whose tab closed, what native answered when last asked
  /// which tabs run in its context ([_windowsCarried]), once the hand-over
  /// that answer led to committed ([_handOverClosed]): after which check of
  /// the tab's decision (`TabDao.checkClosedDecision`), those tabs, and the
  /// engine's tabs Dart knew of when it asked ([_engineTabIds]). From then
  /// on, while each of those tabs carries the context itself
  /// ([_carriesItself]), the hold stands for nothing any more
  /// ([_heldContainers]), whether native has confirmed its release or not:
  /// after that close, and while Dart knows of no tab the engine started
  /// since, only. Not before the hand-over commits: until its check under the
  /// tab database, a window the engine started since its first answer may be
  /// running on the hold's route without Dart having heard of it yet.
  /// Forgotten once native's holds no longer list it.
  final _windowsOf =
      <
        String,
        ({ClosedDecisionCheck check, Set<String> tabs, Set<String> known})
      >{};

  /// For each such hold, the last check that asked native
  /// ([_windowsCarried]): an earlier check's answer counts no more.
  final _lastCheckOf = <String, int>{};

  /// The reservations of notification clicks' windows ([reserveClick]), for
  /// as long as they last.
  final _clicks = <IsolationContextReservation>{};

  /// Those of [_clicks] whose window native has not recorded yet, as far as
  /// this run knows: from before the click is delivered, so that the
  /// window's tab-added event finds its reservation also when it comes
  /// before the delivery's answer. Each with the timer that ends the wait
  /// once the click is delivered ([awaitClickWindow]).
  final _clickWaits = <IsolationContextReservation, Timer?>{};

  @override
  Map<String, Set<String>> build() {
    // What this native process holds, an earlier Dart run's holds included.
    ref.listen(isolationHoldsProvider, (_, next) {
      if (next.value?.holds case final holds?) {
        final listed = {for (final hold in holds) hold.holdId};
        _tabOfHold.removeWhere((holdId, _) => !listed.contains(holdId));
        _windowsOf.removeWhere((holdId, _) => !listed.contains(holdId));
        _lastCheckOf.removeWhere((holdId, _) => !listed.contains(holdId));
      }
      _releaseHandedOver();
      _publish();
      unawaited(_endStaleOpenHolds());
    });
    // The rows the routing snapshots read: an open's tab whose row decides
    // its container hands its pair over to the row.
    ref.listen(watchIsolatedTabMembershipsProvider, (_, _) {
      _releaseHandedOver();
      _releaseClosed();
      _publish();
      unawaited(_endStaleOpenHolds());
    });
    // Whether an open's container is still there decides where its tab goes.
    // Listened to and read here from the stream provider itself, never
    // through a provider derived from it: reading one whose rebuild is
    // pending rebuilds it on the spot and runs its listeners inside that
    // read, this one included, in the middle of [_releaseHandedOver]'s loop.
    ref.listen(
      watchContainersWithCountProvider.select(
        (value) => value.hasValue
            ? EquatableValue({
                for (final container in value.requireValue) container.id,
              })
            : null,
      ),
      (_, _) {
        _releaseHandedOver();
        _publish();
        unawaited(_endStaleOpenHolds());
      },
    );
    // A tab closed after its row went missing changes no row, nor does a
    // window that closes before its row arrives: the engine's tabs are asked
    // again whenever its tab list changes.
    // A tab the engine started may be a window of a closed tab's context
    // that native's last answer did not list ([_heldContainers]).
    ref.listen(tabListProvider, (_, _) {
      _releaseHandedOver();
      _releaseClosed();
      _publish();
    });
    ref.onDispose(() {
      _freezeWatch?.close();
      for (final wait in _clickWaits.values) {
        wait?.cancel();
      }
      _clickWaits.clear();
      for (final watch in _rowWatches.values) {
        unawaited(watch.cancel());
      }
      _rowWatches.clear();
    });
    return _pairs();
  }

  /// Holds each of [contextIds] in [containerId] for one tab being opened,
  /// one reservation each, held in native for [lifetime]. Completes once
  /// native holds them too, before the engine can create a tab under them;
  /// throws when it does not ([IsolationHolds.hold]), and the reservations
  /// end. In no container when [containerId] is null
  /// ([IsolationContextReservation.containerId]).
  Future<List<IsolationContextReservation>> reserve(
    Iterable<String> contextIds,
    String? containerId, {
    IsolationHoldLifetime lifetime = IsolationHoldLifetime.open,
  }) async {
    final reservations = [
      for (final contextId in contextIds)
        IsolationContextReservation._(contextId, containerId, lifetime),
    ];
    if (reservations.isEmpty) return reservations;
    _reservations.addAll(reservations);
    _publish();
    try {
      await ref.read(isolationHoldsProvider.notifier).hold([
        for (final reservation in reservations) reservation._toHold(lifetime),
      ]);
    } catch (_) {
      // A hold that landed anyway (its reply lost, the read after it too)
      // goes with them; one that cannot be released stays, routing a
      // context nothing uses.
      reservations.forEach(release);
      rethrow;
    }
    return reservations;
  }

  /// Keeps [reservation] for as long as Gecko's process runs, with no open
  /// under way any more: its context may make requests that no row will
  /// ever route. Native's hold already outlives this Dart run, and is kept
  /// for the process from now on. If native cannot be told, the hold stays
  /// an open's, which a later Dart run ends once the engine runs nothing in
  /// the context.
  Future<void> hold(IsolationContextReservation reservation) async {
    if (!_reservations.contains(reservation)) return;
    _held.add(reservation);
    if (reservation.lifetime == IsolationHoldLifetime.process) return;
    try {
      await ref.read(isolationHoldsProvider.notifier).hold([
        reservation._toHold(IsolationHoldLifetime.process),
      ]);
    } catch (e, st) {
      logger.w(
        'Could not keep the hold of ${reservation.contextId} for the process',
        error: e,
        stackTrace: st,
      );
    }
  }

  /// Holds [contextId] in [containerId] for the window a notification
  /// click's service worker may open there, before the click is delivered
  /// (`WebNotificationClickService`): [reserve] for one tab that native
  /// records on the hold as it adds it, if the worker opens one. The caller
  /// holds [containerId] against a freeze or deletion meanwhile
  /// ([ContainerMembershipGate.whileChanging]), which ends the hold unless
  /// the window opened ([endClickWindowsOf]). Throws as [reserve] does.
  Future<IsolationContextReservation> reserveClick(
    String contextId,
    String containerId,
  ) async {
    final [reservation] = await reserve([contextId], containerId);
    _clicks.add(reservation);
    _clickWaits[reservation] = null;
    return reservation;
  }

  /// Keeps [reservation], whose click was delivered ([reserveClick]), or
  /// may have been (its answer lost), for the window the click's service
  /// worker may open within [window]. Native opens one only while the hold
  /// lasts. Once Dart learns of the window's tab ([clickWindowOpened]), the
  /// reservation is [written] for it and ends as an open's does; once
  /// [window] has passed without one, it ends. Nothing when that tab is
  /// known already.
  ///
  /// The hold keeps the storage in its container, its route and every other
  /// rule of it with it, until the window's row does: the hold of a tab that
  /// closed in the storage can end meanwhile, and routing would otherwise
  /// send the window's first requests the general way.
  void awaitClickWindow(
    IsolationContextReservation reservation,
    Duration window,
  ) {
    if (!_clickWaits.containsKey(reservation)) return;
    _clickWaits[reservation]?.cancel();
    // A second more: native times the window from just before the click is
    // handed to Gecko, by a clock rounded to milliseconds, and a window it
    // opens at the last moment has to be in the read that ends the wait.
    _clickWaits[reservation] = Timer(
      window + const Duration(seconds: 1),
      () => unawaited(_endClickWait(reservation)),
    );
  }

  /// The window of the notification click held under [holdId] has tab
  /// [tabId], as its tab-added event says (`TabRepository.handleTabAdded`):
  /// native recorded the tab on the hold before it added it. The click's
  /// reservation, while this run still waits for its window, is [written]
  /// for it from now on, and ends once the tab's row carries the decision.
  /// Nothing for a hold this run took no reservation for, or one it ended
  /// the wait of already: an earlier run's hold is handed over by its tab
  /// ([_endStaleOpenHolds]).
  void clickWindowOpened(String holdId, String tabId) {
    final reservation = _clickWaits.keys.firstWhereOrNull(
      (reservation) => reservation.holdId == holdId,
    );
    if (reservation != null) _clickWindowOpened(reservation, tabId);
  }

  /// [reservation]'s click opened tab [tabId]: the reservation waits for
  /// its row from now on ([written]), and the row goes in the reservation's
  /// container however late it comes ([_endStaleOpenHolds]).
  void _clickWindowOpened(
    IsolationContextReservation reservation,
    String tabId,
  ) {
    _clickWaits.remove(reservation)?.cancel();
    written(reservation, tabId: tabId);
    unawaited(_endStaleOpenHolds());
  }

  /// Ends [reservation]'s wait for its click's window, which native opens no
  /// more: read again first, so that a window native added at the last
  /// moment, whose tab-added event Dart has not had yet, is [written] for
  /// rather than left without its hold. Unread, the reservation stays,
  /// keeping its context in its container: the side that leaks nothing.
  Future<void> _endClickWait(IsolationContextReservation reservation) async {
    if (!_clickWaits.containsKey(reservation)) return;
    try {
      await ref.read(isolationHoldsProvider.notifier).refresh();
    } catch (e, st) {
      logger.w(
        'Could not read whether a notification click opened a window in '
        '${reservation.contextId}; its hold stays',
        error: e,
        stackTrace: st,
      );
      return;
    }
    if (!ref.mounted || !_clickWaits.containsKey(reservation)) return;
    final tabId = ref
        .read(isolationHoldsProvider)
        .value
        ?.holds
        .firstWhereOrNull((hold) => hold.holdId == reservation.holdId)
        ?.tabId;
    if (tabId == null) {
      release(reservation);
      return;
    }
    _clickWindowOpened(reservation, tabId);
  }

  /// Ends the windows the notification clicks held in [containerId] may
  /// still open ([reserveClick]), for a freeze or deletion of it, which
  /// reads what runs there next. Native ends each such hold no window is
  /// recorded on yet, in one step with reading the others' windows
  /// ([IsolationHolds.releaseWithoutTab]): from then on no window opens on
  /// an ended one. Returns the windows those clicks opened, by tab, with the
  /// context each runs in: the container's tabs, whether their rows have
  /// arrived, or carry their context, or not; but for one the user moved to
  /// another container since. The caller holds the
  /// container ([ContainerMembershipGate]), so no click is held into it
  /// meanwhile. Throws while native's holds cannot be read.
  Future<Map<String, String>> endClickWindowsOf(String containerId) async {
    final clicks = [
      for (final reservation in _clicks)
        if (reservation.containerId == containerId) reservation,
    ];
    final waiting = [
      for (final reservation in clicks)
        if (_clickWaits.containsKey(reservation)) reservation,
    ];
    if (waiting.isNotEmpty) {
      final snapshot = await ref
          .read(isolationHoldsProvider.notifier)
          .releaseWithoutTab([
            for (final reservation in waiting) reservation.holdId,
          ]);
      final tabs = {
        for (final hold in snapshot.holds) hold.holdId: ?hold.tabId,
      };
      for (final reservation in waiting) {
        if (tabs[reservation.holdId] case final tabId?) {
          _clickWindowOpened(reservation, tabId);
        } else {
          // Native ended its hold: its release asks for nothing more.
          release(reservation);
        }
      }
    }
    // Not one the user moved since: its row decides then, though the hold
    // still names the container until the row carries the window's context
    // (`TabDao.recordingContainerChoices`).
    final windows = {
      for (final reservation in clicks)
        ?_writtenTabIds[reservation]: reservation.contextId,
    };
    final moved = await ref
        .read(tabDatabaseProvider)
        .tabDao
        .tabIdsChosenOutside(containerId, windows.keys);
    return {
      for (final MapEntry(key: tabId, value: contextId) in windows.entries)
        if (!moved.contains(tabId)) tabId: contextId,
    };
  }

  /// Holds each of [contextIds] in [containerId] for as long as Gecko's
  /// process runs, for contexts about to run with no row, in one call:
  /// completes once native holds them, and throws when it does not. One hold
  /// per pair, however often it is asked for, by this Dart run or another.
  Future<void> holdPairs(
    Iterable<String> contextIds,
    String containerId,
  ) async {
    await ref.read(isolationHoldsProvider.notifier).hold([
      for (final contextId in contextIds) rowlessHold(contextId, containerId),
    ]);
  }

  /// The pairs, once native's holds are read: for a check that must not miss
  /// a window without a row, a container's deletion or freeze, which would
  /// otherwise take an earlier Dart run's holds for none. Throws while
  /// native's holds cannot be read ([IsolationHolds.authoritative]).
  Future<Map<String, Set<String>>> authoritativePairs() async {
    await ref.read(isolationHoldsProvider.notifier).authoritative();
    return _pairs();
  }

  /// What a freeze or deletion of [containerId] reads under its reservation
  /// before it looks at what runs there, in this order: the
  /// [authoritativePairs], and the caller's [read] of them; then null, for it
  /// to wait, while a tab an open created runs with its container unresolved
  /// ([opensUnresolvedIn]); then, last, so that a read that fails ends none,
  /// the windows the notification clicks held there opened, their holds
  /// without one ended ([endClickWindowsOf]). Throws while native's holds, or
  /// the engine's tabs, cannot be read.
  Future<({T read, Map<String, String> clickWindows})?> prepareOperationOn<T>(
    String containerId,
    Future<T> Function(Map<String, Set<String>> pairs) read,
  ) async {
    final value = await read(await authoritativePairs());
    if (await opensUnresolvedIn(containerId)) return null;
    return (read: value, clickWindows: await endClickWindowsOf(containerId));
  }

  /// Hands over the holds no open of this Dart run is under way for: an
  /// earlier run's, ended by Flutter being recreated between asking native
  /// for the hold and releasing it after the tab's row, and this run's own
  /// while native has not confirmed their release. Each is judged by its own
  /// open's tab, never by another tab of its context: native records on the
  /// hold the tab the engine creates for it ([IsolationHold.tabId]), and the
  /// engine has answered every call of that run before this one bound the
  /// registry, as it answers them in order.
  ///
  /// - An open's hold with no tab: the engine created none for it, and
  ///   nothing uses the hold. It ends.
  /// - A tab the engine created for it counts in the container the open
  ///   named until it is filed there, with what it opened
  ///   ([isolatedContextContainerMapProvider]): the tab list's reconciliation
  ///   files it with its opener, in another container or in none. It is
  ///   filed there (`TabDataRepository.fileInOpenedContainer`), its tab mode
  ///   arrived or not.
  /// - Unless the user chose the tab's container since, which the move
  ///   recorded with the row (`TabDao.recordingContainerChoices`), or the
  ///   open's container is gone: the row decides then.
  /// - An open's hold ends once the row the routing snapshots read
  ///   ([watchIsolatedTabMembershipsProvider]) carries the tab's context
  ///   where it is to be ([_rowCarries]), so that ending the hold changes
  ///   neither snapshot, and shows its container decided: by the user, or
  ///   by its own open, recorded here first. Native's hold keeps the tab out
  ///   of an open it was opened from until that record does
  ///   ([OpenedTabs.of]). A tab whose tab mode has not arrived routes
  ///   nothing, and the hold stands for it meanwhile ([_heldContainers]).
  ///   One whose tab closed after its container was decided ends once no
  ///   window it opened runs on without a row that carries the context, its
  ///   container settled ([_carriesItself], [_releaseUnlessWindowsSurvive]),
  ///   standing meanwhile for the container the tab closed in and for those
  ///   windows.
  /// - Any other tab: it may run without a row, as long as Gecko's process
  ///   does (a closed session's teardown and its service workers report
  ///   nothing), or with a placeholder the tab list sync wrote. Kept.
  ///
  /// A hold for the whole process is filed the same way but never ended
  /// here. Looked at again whenever the holds, the tabs' rows or recorded
  /// choices, or the rows the snapshots read change, and once whatever kept a
  /// tab from being filed ends: a deletion, a freeze or Resume, a freeze.
  /// Completes once no input changed meanwhile.
  Future<void> _endStaleOpenHolds() => _staleOpenHolds.run();

  Future<void> _endStaleOpenHoldsOnce() async {
    final read = _watchInputs();
    final stale = _staleHolds();
    final tabDao = ref.read(tabDatabaseProvider).tabDao;
    // Read before the branches are: a window can join one already read, and
    // the user's move of it record its choice, before the pruning below.
    // [watched] leaves such a window out; the pruning leaves its choice, as
    // every one recorded since this read, a tab's later move included.
    final recorded = await tabDao.containerChoiceRevisions();
    final watched = await _watchedTabs();
    if (stale == null || watched == null) return;
    // Built over reads of the rows, during which what else it is built from
    // can change: a click's wait ends as native names its window to this
    // run, after [watched] passed the click's hold. Pruned by it, the
    // choices would lose the user's move of that window, which would then
    // be filed in its click's container. Looked at again from the start
    // instead. Not awaited: within this pass, the run asked for one more is
    // this one, which completes only after it.
    if (!_stillWatchInputs(read)) {
      unawaited(_endStaleOpenHolds());
      return;
    }
    // Not while a click's hold waits for its window: a move meanwhile
    // recorded every tab it took ([watchedAmong]), the window among them
    // though the holds as read may not name it yet.
    if (_clickWaits.isEmpty &&
        !const SetEquality<String>().equals(watched, _choicesKeptFor)) {
      await tabDao.forgetContainerChoices(except: watched, among: recorded);
      _choicesKeptFor = watched;
    }

    // The tabs as the routing snapshots read them, and the containers as
    // their membership goes by ([isolatedContextContainerMapProvider]). Until
    // both are read, only an open the engine created no tab for is judged.
    final tabs = ref.read(watchIsolatedTabMembershipsProvider).value;
    final containers = ref.read(watchContainersWithCountProvider).value;
    final handover = tabs == null || containers == null
        ? null
        : _OpenHandover(_projection(), {
            for (final container in containers) container.id,
          }, boundaries: _openTabIds());

    final ended = <String>[];
    final undecided = <String>[];
    final misfiled = <(IsolationHold, String, Set<String?>)>[];
    for (final hold in stale) {
      final open = hold.lifetime == IsolationHoldLifetime.open;
      final tabId = _tabOf(hold);
      if (tabId == null) {
        if (open) ended.add(hold.holdId);
        continue;
      }
      if (handover == null) continue;
      final unfiledIn = handover.unfiledIn(hold, tabId);
      if (unfiledIn.isNotEmpty) {
        misfiled.add((hold, tabId, unfiledIn));
      } else if (open &&
          !_decided(tabId) &&
          _rowCarries(tabId, hold.contextId, hold.containerId)) {
        undecided.add(tabId);
      }
    }

    // The windows of this run's notification clicks go in their click's
    // container as an earlier run's opens do, unless the user chose
    // another, however late their rows come: the window's tab-added event
    // files it by the decision native's approval of the click carried
    // ([clickWindowOpened]). Their reservations end as this run's opens do
    // ([written]).
    // Read from the row itself: one with no tab mode and no opener, as the
    // window's is until the tab list's sync, is in no projection
    // ([watchIsolatedTabMembershipsProvider]). Looked at again when it
    // appears ([written]).
    for (final reservation in _clicks.toList()) {
      final tabId = _writtenTabIds[reservation];
      if (tabId == null ||
          (await tabDao.getExistingTabIds([tabId]).get()).isEmpty ||
          await tabDao.isContainerChosen(tabId)) {
        continue;
      }
      final filedIn = await tabDao.getTabContainerId(tabId).getSingleOrNull();
      if (filedIn != reservation.containerId) {
        misfiled.add((
          reservation._toHold(IsolationHoldLifetime.open),
          tabId,
          {filedIn},
        ));
      }
    }

    // The tabs' own opens decided their containers, which ends their
    // branches for an open they were opened from. Their holds end once the
    // rows the snapshots read show that ([_releaseHandedOver]): until then
    // native's hold is what keeps such a tab out of that open.
    await ref.read(tabDatabaseProvider).tabDao.recordOpensDecided(undecided);
    await ref.read(isolationHoldsProvider.notifier).release(ended);
    var frozen = false;
    for (final (hold, tabId, from) in misfiled) {
      if (await _fileInOpenedContainer(
        hold,
        tabId,
        from: from,
        boundaries: handover?.boundaries ?? _openTabIds(),
      )) {
        frozen = true;
      }
    }
    _watchFreezes(frozen);
  }

  /// What [_watchedTabs] goes by besides the rows: native's holds as last
  /// read, this run's tabs of them ([written]), and the clicks whose holds
  /// wait for their windows ([awaitClickWindow]).
  _WatchInputs _watchInputs() => (
    holds: ref.read(isolationHoldsProvider).value,
    tabs: {..._tabOfHold},
    waits: {..._clickWaits.keys},
  );

  /// Whether [_watchInputs] would still answer [read].
  bool _stillWatchInputs(_WatchInputs read) =>
      read.holds == ref.read(isolationHoldsProvider).value &&
      const MapEquality<String, String>().equals(read.tabs, _tabOfHold) &&
      const SetEquality<IsolationContextReservation>().equals(
        read.waits,
        _clickWaits.keys.toSet(),
      );

  /// Native's holds no open of this Dart run is under way for, null until
  /// they are read.
  List<IsolationHold>? _staleHolds() {
    final holds = ref.read(isolationHoldsProvider).value?.holds;
    if (holds == null) return null;
    return [
      for (final hold in holds)
        if (!_reservations.any(
          (reservation) => reservation.holdId == hold.holdId,
        ))
          hold,
    ];
  }

  /// The tab [hold]'s open got: native's record, or this run's ([written]).
  String? _tabOf(IsolationHold hold) => hold.tabId ?? _tabOfHold[hold.holdId];

  /// The tabs of native's holds, this run's opens' included, with what the
  /// engine opened from each tab
  /// (`TabDao.openedTabs`), whose container the open decides as well; null
  /// until native's holds are read.
  Future<Set<String>?> _watchedTabs() async {
    final holds = ref.read(isolationHoldsProvider).value?.holds;
    if (holds == null) return null;
    final tabDao = ref.read(tabDatabaseProvider).tabDao;
    final boundaries = _openTabIds();
    final watched = <String>{};
    for (final hold in holds) {
      final tabId = _tabOf(hold);
      if (tabId == null) continue;
      watched.add(tabId);
      for (final tab
          in await tabDao
              .openedTabs(tabId, hold.contextId, boundaries: boundaries)
              .get()) {
        watched.add(tab.id);
      }
      // A tab closed after its container was decided ends its branch, but
      // its hold waits for the windows it opened ([_carriesItself]).
      final rows = _projection();
      if (rows[tabId]?.closed ?? false) {
        for (final window in rows.windowsOf(
          tabId,
          hold.contextId,
          boundaries: boundaries,
        )) {
          watched.add(window.tabId);
        }
      }
    }
    return watched;
  }

  /// The tabs of the opens native holds, each a boundary of what another
  /// open's tab opened ([OpenedTabs.of]): it goes by its own open.
  Set<String> _openTabIds() => {
    for (final hold
        in ref.read(isolationHoldsProvider).value?.holds ??
            const <IsolationHold>[])
      ?_tabOf(hold),
  };

  /// Files [hold]'s tab [tabId] and what the engine opened from it, some of
  /// them now in the containers [from], in the container its open named.
  /// True when a freeze keeps them out for now; what else keeps them out
  /// ends in a way that looks again.
  Future<bool> _fileInOpenedContainer(
    IsolationHold hold,
    String tabId, {
    required Set<String?> from,
    required Set<String> boundaries,
  }) async {
    final to = hold.containerId!;
    final gate = ref.read(containerMembershipGateProvider.notifier);
    switch (await ref
        .read(tabDataRepositoryProvider.notifier)
        .fileInOpenedContainer(
          tabId,
          hold.contextId,
          to,
          boundaries: boundaries,
        )) {
      case OpenedContainerFiling.filed || OpenedContainerFiling.superseded:
        // The row's change, or the choice recorded with it, looks again.
        return false;
      case OpenedContainerFiling.containerGone:
        // One more pass of the run under way, as above.
        unawaited(_endStaleOpenHolds());
        return false;
      case OpenedContainerFiling.containerBeingDeleted:
        // Deleted or not: a refused deletion leaves the container as it was.
        for (final containerId in [...from.nonNulls, to]) {
          if (gate.isBeingDeleted(containerId)) {
            _lookAgainAfter(
              _awaitedDeletions,
              containerId,
              gate.deletionFinished,
            );
          }
        }
        return false;
      case OpenedContainerFiling.containerFrozen:
        var operating = false;
        for (final containerId in [...from.nonNulls, to]) {
          if (gate.operationsOn(containerId) == 0) continue;
          operating = true;
          _lookAgainAfter(
            _awaitedOperations,
            containerId,
            gate.operationsFinished,
          );
        }
        return !operating;
    }
  }

  /// Looks at the stale open holds again once [finished] completes for
  /// [containerId], waiting for it once while [awaiting] lists it.
  void _lookAgainAfter(
    Set<String> awaiting,
    String containerId,
    Future<void> Function(String containerId) finished,
  ) {
    if (!awaiting.add(containerId)) return;
    unawaited(
      finished(containerId).then((_) {
        awaiting.remove(containerId);
        if (ref.mounted) unawaited(_endStaleOpenHolds());
      }),
    );
  }

  /// Looks at the stale open holds again when a freeze changes, while
  /// [frozen] says one kept a tab out of the container its open named.
  void _watchFreezes(bool frozen) {
    if (!frozen) {
      _freezeWatch?.close();
      _freezeWatch = null;
    } else if (ref.mounted) {
      _freezeWatch ??= ref.listen(
        contextFreezeSnapshotProvider,
        (_, _) => unawaited(_endStaleOpenHolds()),
      );
    }
  }

  /// Hands over what can be of the holds no open of this Dart run is under
  /// way for ([_endStaleOpenHolds]), once native's holds are read: for a
  /// freeze or deletion of a container, which then asks
  /// [opensUnresolvedIn] under its reservation. Completes when that is
  /// done, when the holds could not be read, or after the holds' load
  /// timeout ([isolationHoldsTimeouts]) at the latest.
  Future<void> settleOpens() async {
    // What the handover goes by, listened to here: a stream nothing listens
    // to never yields, and this provider may have no listener of its own.
    final inputs = [
      ref.container.listen(watchIsolatedTabMembershipsProvider, (_, _) {}),
      ref.container.listen(watchContainersWithCountProvider, (_, _) {}),
    ];
    try {
      // Bounded as a whole: a filing waits for any move the user asked for to
      // end, and the freeze or deletion must not wait on it for long. The
      // handover goes on meanwhile.
      await () async {
        await ref.read(isolationHoldsProvider.notifier).authoritative();
        await (
          ref.read(watchIsolatedTabMembershipsProvider.future),
          ref.read(watchContainersWithCountProvider.future),
        ).wait;
        await _endStaleOpenHolds();
      }().timeout(ref.read(isolationHoldsTimeoutsProvider).load);
    } catch (_) {
      // The freeze or deletion reads them again under its reservation, and
      // waits, or refuses without them.
    } finally {
      for (final input in inputs) {
        input.close();
      }
    }
  }

  /// Whether a tab an open of an earlier Dart run, or one this run saw
  /// through before native confirmed its hold's release, created, or one the
  /// engine opened from it ([OpenedTabs.of]), runs in the engine with its
  /// container unresolved between [containerId] and another: the open named
  /// [containerId] and the tab is not filed there yet, or its row puts it in
  /// [containerId] while it belongs in another ([_endStaleOpenHolds]). Read
  /// from the raw rows, a tab whose tab mode has not arrived included: it is
  /// a member of the container its row names already. Or a window such a tab
  /// opened before it closed runs on with no row in a container, while the
  /// open still routes it by [containerId] ([_closedOpensRunIn]). Either way
  /// a freeze or deletion of the container would act on the wrong tabs, as
  /// it reads them from the rows: leave running or on another container's
  /// route a tab of it, or freeze or close one of another container, with
  /// what the engine opened from it there. Read from the database rather
  /// than from what the snapshots have, which can be behind a filing just
  /// made. Throws while native's holds, or the engine's tabs, cannot be
  /// read.
  Future<bool> opensUnresolvedIn(String containerId) async {
    await ref.read(isolationHoldsProvider.notifier).authoritative();
    if (await _closedOpensRunIn(containerId)) return true;
    final stale = [
      for (final hold in _staleHolds() ?? const <IsolationHold>[])
        if (_tabOf(hold) case final tabId?) (hold, tabId),
    ];
    if (stale.isEmpty) return false;
    final db = ref.read(tabDatabaseProvider);
    final containers = (await db.containerDao.containerIds().get()).toSet();
    final boundaries = _openTabIds();
    final unresolved = <String>{};
    for (final (hold, tabId) in stale) {
      final destination = hold.containerId;
      // Gone: the rows decide, nothing is filed.
      if (destination == null || !containers.contains(destination)) continue;
      // Decided otherwise, the tab's row there or not: its branch is not
      // the open's.
      if (await db.tabDao.isContainerChosen(tabId)) continue;
      // The tabs' raw rows: one whose tab mode has not arrived yet is a
      // member of the container its row names all the same.
      final opened = await db.tabDao
          .openedTabs(tabId, hold.contextId, boundaries: boundaries)
          .get();
      final seed = opened.firstWhereOrNull((tab) => tab.id == tabId);
      for (final tab in opened) {
        if (!tab.chosen &&
            tab.containerId != destination &&
            (destination == containerId || tab.containerId == containerId)) {
          unresolved.add(tab.id);
        }
      }
      // A tab running without a row yet belongs in its open's container.
      if (seed == null && destination == containerId) unresolved.add(tabId);
    }
    if (unresolved.isEmpty) return false;
    final open = await ref.read(engineTabIdsProvider)();
    return unresolved.any(open.contains);
  }

  /// Whether a window a closed tab opened runs in the engine with no row that
  /// puts it in a container, while that tab's open still routes its context
  /// by [containerId]: the container the tab closed in, kept with its
  /// decision until the windows carry the context
  /// (`TabDao.closedDecisionOf`, [_heldContainers]). A freeze or deletion
  /// reads a container's tabs from its rows and their contexts, which miss
  /// such a window: it would go on unfrozen, or outlive the container, on its
  /// route. Every hold native lists, this run's opens' included.
  Future<bool> _closedOpensRunIn(String containerId) async {
    final db = ref.read(tabDatabaseProvider);
    for (final hold
        in ref.read(isolationHoldsProvider).value?.holds ??
            const <IsolationHold>[]) {
      final tabId = _tabOf(hold);
      if (tabId == null) continue;
      final closed = await db.tabDao.closedDecisionOf(tabId);
      if (closed == null || closed.containerId != containerId) continue;
      final running = await ref.read(engineTabIdsInContextProvider)(
        hold.contextId,
      );
      if (running.isEmpty) continue;
      final placed = Map.fromEntries(
        await db.tabDao.getTabsContainerId(running).get(),
      );
      if (running.any(
        (id) => placed[id] == null && !_carriesItself(id, hold.contextId),
      )) {
        return true;
      }
    }
    return false;
  }

  /// Whether a move the user asks for must record what it moves
  /// (`TabDao.recordingContainerChoices`): while native's holds are unread,
  /// while one of them names a tab, and while a notification click's hold
  /// waits for its window ([watchedAmong]).
  bool watchesMoves() =>
      _clickWaits.isNotEmpty ||
      ref.read(isolationHoldsProvider).value == null ||
      _openTabIds().isNotEmpty;

  /// Those of [tabIds] a move must record if it moves them: the tabs of
  /// native's holds, those of this run's opens included until native
  /// confirms their release, and what the engine opened from them, or every
  /// one of them while native's holds are unread. A later Dart run files such a tab in its open's container
  /// unless the move is recorded.
  ///
  /// Every one of them too while a click's hold waits for its window
  /// ([awaitClickWindow]): native may have recorded the window's tab on it
  /// before this run had its tab-added event ([clickWindowOpened]), and
  /// the read that ends the wait would file the window in the click's
  /// container, wherever the user put it. What that records for other tabs
  /// is forgotten at the first look once no click waits
  /// ([_endStaleOpenHoldsOnce]).
  Future<Set<String>> watchedAmong(Iterable<String> tabIds) async {
    if (_clickWaits.isNotEmpty) {
      _choicesKeptFor = null;
      return tabIds.toSet();
    }
    final watched = await _watchedTabs();
    if (watched == null) return tabIds.toSet();
    return tabIds.where(watched.contains).toSet();
  }

  /// Whether a tab is being opened into [contextId]: a reservation of it is
  /// neither [hold] nor ended. Isolation cleanup leaves the context alone
  /// meanwhile (`IsolationContextCleanup`).
  bool isOpening(String contextId) => _reservations.any(
    (reservation) =>
        reservation.contextId == contextId && !_held.contains(reservation),
  );

  /// Ends [reservation]: its open got no tab, or its tab is closed.
  void release(IsolationContextReservation reservation) {
    _clicks.remove(reservation);
    _clickWaits.remove(reservation)?.cancel();
    _held.remove(reservation);
    _forgetWritten(reservation);
    if (_reservations.remove(reservation)) {
      _publish();
      _releaseHolds([reservation.holdId]);
    }
  }

  /// Releases the holds [holdIds] names in native, but those a release is
  /// under way for already: one ended here stays listed until native
  /// confirms, and would be asked for again on every change meanwhile.
  void _releaseHolds(Iterable<String> holdIds) {
    final releasing = [
      for (final holdId in holdIds)
        if (_releasing.add(holdId)) holdId,
    ];
    if (releasing.isEmpty) return;
    unawaited(
      ref
          .read(isolationHoldsProvider.notifier)
          .release(releasing)
          .whenComplete(() => _releasing.removeAll(releasing)),
    );
  }

  final _releasing = <String>{};

  void _forgetWritten(IsolationContextReservation reservation) {
    _writtenTabIds.remove(reservation);
    _rowMissing.remove(reservation);
    _rowWatches.remove(reservation)?.cancel().ignore();
  }

  /// [reservation]'s tab [tabId] has its row now. The reservation ends once
  /// the row the routing snapshots read ([watchIsolatedTabMembershipsProvider])
  /// carries the tab's context where it is to be ([_rowCarries]): in the
  /// reservation's container, or wherever the user moved it since, which may
  /// be before that row first shows the tab at all; and shows its container
  /// decided, as its own open's decision is recorded then
  /// ([_releaseHandedOver]). The row carries the tab's pair from then on, so the
  /// end changes neither snapshot, and keeps the tab out of an open it was
  /// opened from ([OpenedTabs.of]).
  ///
  /// Or when the tab closes first. A read of the rows can be dropped when a
  /// later write supersedes it, and the [_publish]ed pair would then stay for
  /// a tab that is gone, routing what is left of a shared context by its
  /// container. Its row going missing is only the cue: the engine is asked,
  /// and the reservation ends only once it has no such tab, nor a window in
  /// the context whose row cannot carry it ([_windowsCarried]).
  void written(
    IsolationContextReservation reservation, {
    required String tabId,
  }) {
    if (!_reservations.contains(reservation)) return;
    _writtenTabIds[reservation] = tabId;
    _tabOfHold[reservation.holdId] = tabId;
    _rowWatches[reservation] = ref
        .read(tabDatabaseProvider)
        .tabDao
        .getExistingTabIds([tabId])
        .watch()
        // Re-emitted on every write to the tab table. A row still missing is
        // asked about again on each tab-list change (see [build]).
        .map((existing) => existing.contains(tabId))
        .distinct()
        .listen((exists) {
          if (exists) {
            _rowMissing.remove(reservation);
            // A click's window goes in the click's container, wherever its
            // event filed it ([_endStaleOpenHolds]).
            if (_clicks.contains(reservation)) {
              unawaited(_endStaleOpenHolds());
            }
          } else {
            _rowMissing.add(reservation);
            unawaited(_releaseIfClosed(reservation));
          }
        });
    _releaseHandedOver();
  }

  /// [_releaseIfClosed] for each [written] reservation whose row is missing.
  void _releaseClosed() {
    for (final reservation in _rowMissing.toList()) {
      unawaited(_releaseIfClosed(reservation));
    }
  }

  /// Ends [reservation] when its row is still missing, the engine has no tab
  /// of that id, and no window survives it ([_windowsCarried]), once that
  /// check of its close hands it over ([_handOverClosed]). The close is read
  /// first, its open's decision recorded with it if none was
  /// (`TabDao.checkClosedDecision`): an undo and another close meanwhile make
  /// native's answer about this one none about that.
  Future<void> _releaseIfClosed(IsolationContextReservation reservation) async {
    final tabId = _writtenTabIds[reservation];
    if (tabId == null) return;
    final handedOver = await _closeHandedOver(
      reservation.holdId,
      tabId,
      reservation.contextId,
      openedIn: (containerId: reservation.containerId),
      stillClosed: () async {
        final open = await ref.read(engineTabIdsProvider)();
        return _rowMissing.contains(reservation) && !open.contains(tabId);
      },
    );
    if (handedOver && _rowMissing.contains(reservation)) release(reservation);
  }

  /// Releases [hold], whose tab closed after its container was decided,
  /// unless a window survives that close ([_windowsCarried]), once this
  /// check of it hands it over ([_handOverClosed]).
  Future<void> _releaseUnlessWindowsSurvive(IsolationHold hold) async {
    final tabId = _tabOf(hold);
    if (tabId == null) return;
    if (await _closeHandedOver(hold.holdId, tabId, hold.contextId)) {
      _releaseHolds([hold.holdId]);
    }
  }

  /// Whether the close of [holdId]'s tab [tabId] hands the hold over, once
  /// [stillClosed] (when given) says it is closed: the close is read first,
  /// its open's decision recorded in [openedIn], which may be no container,
  /// if none was and an open of this run is given
  /// (`TabDao.checkClosedDecision`), as an undo and another close meanwhile
  /// make native's answer about this one none about that; then no window
  /// survives it ([_windowsCarried]), and [_handOverClosed] commits. False,
  /// and logged, when the engine cannot be asked: the hold stays.
  Future<bool> _closeHandedOver(
    String holdId,
    String tabId,
    String contextId, {
    ({String? containerId})? openedIn,
    Future<bool> Function()? stillClosed,
  }) async {
    try {
      if (stillClosed != null && !await stillClosed()) return false;
      final tabDao = ref.read(tabDatabaseProvider).tabDao;
      final check = await tabDao.checkClosedDecision(tabId, openedIn: openedIn);
      if (check == null) return false;
      final answer = await _windowsCarried(holdId, contextId, check);
      if (answer == null) return false;
      return await _handOverClosed(holdId, tabId, contextId, check, answer);
    } catch (e, st) {
      logger.w(
        'Could not ask the engine what runs in $contextId; its hold stays',
        error: e,
        stackTrace: st,
      );
      return false;
    }
  }

  /// Hands over the hold [holdId] of closed tab [tabId] after [check], whose
  /// [answer] showed its tabs running in [contextId], each carrying it
  /// (`TabDao.handOverClosedDecision`). Recorded for a later Dart run: this
  /// one's knows it from [_windowsOf], set once the write commits, while
  /// native may still list the hold; until then the hold's route stands.
  /// Committed only while the engine runs nothing in [contextId] but
  /// [answer]'s tabs, asked again once the write is made: a window it started
  /// since, whose tab-list event Dart has not had yet, keeps the hold. That
  /// answer is awaited with the tab database held, so for no longer than a
  /// reply of native's ([isolationHoldsTimeoutsProvider]). False
  /// when not handed over, also when the tab was reopened or closed again
  /// since, or a later check started: [check]'s answer counts no more then,
  /// and the hold stands until the next one.
  Future<bool> _handOverClosed(
    String holdId,
    String tabId,
    String contextId,
    ClosedDecisionCheck check,
    _WindowsAnswer answer,
  ) async {
    final checked = answer.tabs;
    final handedOver = await ref
        .read(tabDatabaseProvider)
        .tabDao
        .handOverClosedDecision(
          tabId,
          check,
          stillAsChecked: () async {
            if (!ref.mounted) return false;
            final ask = ref.read(engineTabIdsInContextProvider);
            final reply = ref.read(isolationHoldsTimeoutsProvider).reply;
            try {
              final running = await ask(contextId).timeout(reply);
              return running.every(checked.contains);
            } on TimeoutException {
              // A lost reply says nothing of what runs, and the tab
              // database waits for it: the hand-over is rolled back.
              return false;
            }
          },
        );
    if (handedOver && ref.mounted) {
      _windowsOf[holdId] = (check: check, tabs: checked, known: answer.known);
      _publish();
    }
    return handedOver;
  }

  /// The tabs the engine runs in [contextId], for the hold [holdId] whose
  /// tab closed, asked after [check] of its decision, when each carries the
  /// context itself ([_carriesItself]), with the engine's tabs Dart knew of
  /// when it asked; null while one cannot yet. Such a window an open's tab
  /// opened before it closed may be making requests in the context already,
  /// and the open's hold keeps the route it installed until the window's row
  /// carries it ([_heldContainers]), or the engine runs no such window any
  /// more. Asked of native, which knows every tab's context, that of a window
  /// whose row has not arrived included; what it answered is kept for the
  /// hold once the hand-over it leads to commits ([_handOverClosed]). Null
  /// too unless [check] is the last that asked ([_lastCheckOf]): a later one
  /// may see a window this one missed, and decides, whichever answer arrives
  /// first.
  Future<_WindowsAnswer?> _windowsCarried(
    String holdId,
    String contextId,
    ClosedDecisionCheck check,
  ) async {
    // Checks are numbered as the database runs them, and ask in that order.
    if (check.check <= (_lastCheckOf[holdId] ?? 0)) return null;
    _lastCheckOf[holdId] = check.check;
    final known = _engineTabIds();
    final running = (await ref.read(engineTabIdsInContextProvider)(
      contextId,
    )).toSet();
    if (!ref.mounted || _lastCheckOf[holdId] != check.check) return null;
    return running.every((tabId) => _carriesItself(tabId, contextId))
        ? (tabs: running, known: known)
        : null;
  }

  /// The engine's tabs, as Dart last heard of them ([tabListProvider]).
  Set<String> _engineTabIds() => ref.read(tabListProvider).value.toSet();

  /// Whether the row of tab [tabId], running in [contextId], carries the
  /// context on its own: it is in the context, and its container is
  /// settled. Not while it has none because the tab it was opened from had
  /// no row when it arrived: that is no inheritance, and it is filed in the
  /// container that tab closed in
  /// (`TabRepository._containerOfRowlessOpener`). In no container it is
  /// settled when the user chose that, when it was opened from no tab, or
  /// when the tab it was opened from is, or closed, in none. Never while it
  /// is a placeholder the tab list sync wrote
  /// ([IsolatedTabMembership.settled]): neither snapshot counts the context
  /// decided by such a row, and the hold is what keeps it decided until the
  /// row settles.
  bool _carriesItself(String tabId, String contextId) {
    final rows = _projection();
    final row = rows[tabId];
    if (row == null ||
        row.closed ||
        !row.settled ||
        row.contextId != contextId) {
      return false;
    }
    if (row.containerId != null || row.chosen) return true;
    final openerId = row.engineOpenerId;
    if (openerId == null) return true;
    final opener = rows[openerId];
    return opener != null && opener.containerId == null;
  }

  /// Ends the opens whose tab's row carries its context ([_rowCarries]) and
  /// shows its container decided: the [written] reservations, and the open
  /// holds no open of this Dart run is under way for
  /// ([_endStaleOpenHolds], which records such a tab's decision once it is
  /// filed). For a reservation whose row does not show that yet, records that
  /// its own open decided it, which the rows' change then shows. Such a hold
  /// whose tab closed after its container was decided ends once no window
  /// survives it ([_releaseUnlessWindowsSurvive]); a reservation whose tab
  /// closed ends that way too, by its missing row ([_releaseIfClosed]). Run
  /// on every change of what it goes by, not in [_endStaleOpenHolds], whose
  /// filing may wait for a move the user asked for.
  void _releaseHandedOver() {
    final handedOver = <IsolationContextReservation>[];
    final undecided = <String>[];
    for (final MapEntry(key: reservation, value: tabId)
        in _writtenTabIds.entries) {
      if (!_rowCarries(tabId, reservation.contextId, reservation.containerId)) {
        continue;
      }
      if (_decided(tabId)) {
        handedOver.add(reservation);
      } else {
        undecided.add(tabId);
      }
    }
    if (undecided.isNotEmpty) unawaited(_recordOpensDecided(undecided));
    final ended = <String>[];
    for (final hold in _staleHolds() ?? const <IsolationHold>[]) {
      final tabId = _tabOf(hold);
      if (hold.lifetime != IsolationHoldLifetime.open || tabId == null) {
        continue;
      }
      if (_projection()[tabId]?.closed ?? false) {
        if (!_releasing.contains(hold.holdId)) {
          unawaited(_releaseUnlessWindowsSurvive(hold));
        }
      } else if (_decided(tabId) &&
          _rowCarries(tabId, hold.contextId, hold.containerId)) {
        ended.add(hold.holdId);
      }
    }
    if (handedOver.isNotEmpty) {
      handedOver.forEach(_forgetWritten);
      _reservations.removeAll(handedOver);
      _clicks.removeAll(handedOver);
      _publish();
    }
    _releaseHolds([
      for (final reservation in handedOver) reservation.holdId,
      ...ended,
    ]);
  }

  Future<void> _recordOpensDecided(List<String> tabIds) async {
    try {
      await ref.read(tabDatabaseProvider).tabDao.recordOpensDecided(tabIds);
    } catch (e, st) {
      // The reservation stays, standing for nothing its row does not carry,
      // until a change of the rows records it again or the tab closes.
      logger.w(
        'Could not record that their opens decided the containers of $tabIds',
        error: e,
        stackTrace: st,
      );
    }
  }

  /// Whether the row of tab [tabId], opened into [contextId] in
  /// [containerId], routes the tab on its own as the routing snapshots read
  /// it ([isolatedContextContainerMapProvider]), so that the open's pair need
  /// not stand for it: the row is in the context, and in that container, or
  /// one decided since (by the user, or by its open), or that container is
  /// gone. Not while the tab's mode has not arrived: its row routes nothing
  /// then ([_heldContainers]), decided or not; nor once the tab closed, which
  /// carries nothing.
  bool _rowCarries(String tabId, String contextId, String? containerId) {
    final row = _projection()[tabId];
    if (row == null || row.closed || row.contextId == null) return false;
    if (row.chosen) return true;
    if (row.contextId != contextId) return false;
    if (row.containerId == containerId) return true;
    final containers = ref.read(watchContainersWithCountProvider).value;
    return containers != null &&
        !containers.any((container) => container.id == containerId);
  }

  /// Whether the rows the routing snapshots read show the container of tab
  /// [tabId] decided after its open, by the user or by the open itself.
  bool _decided(String tabId) => _projection()[tabId]?.chosen ?? false;

  /// The containers the pair of an open's hold or reservation, of tab
  /// [tabId] opened into [contextId] in [containerId], routes [contextId]
  /// by: that one, until the tab's row routes it ([_rowCarries]), then none.
  /// While the tab's mode has not arrived, its row routes nothing, and the
  /// pair stands for it where its row is once its container is decided, as
  /// the row will be routed when its context arrives. Once the tab closed
  /// after its container was decided, or this Dart run's open recorded its
  /// decision as it closed (`TabDao.checkClosedDecision`), the pair stands for
  /// the container its row had when it went, a move the user asked for
  /// included, and for those of the windows it opened that cannot carry the
  /// context yet ([_carriesItself]), where their rows are: until they carry
  /// it or close, the hold is not released ([_releaseUnlessWindowsSurvive]),
  /// and a window with no row yet is routed as the tab was. Once the hold's
  /// hand-over committed, and every tab the engine ran in the context when
  /// asked for it carries it ([_windowsOf]), the hold [holdId] stands for
  /// nothing, whether native confirmed its release or not: what it stood for
  /// is the closed tab's, and no longer in force.
  Iterable<String> _heldContainers(
    String holdId,
    String tabId,
    String contextId,
    String containerId,
  ) {
    final rows = _projection();
    final row = rows[tabId];
    // Handed over once the tab closed, the hand-over committed: each tab the
    // engine ran in the context when asked for it, after this close, carries
    // it now, and Dart has heard of no tab the engine started since, which
    // may be another.
    final asked = _windowsOf[holdId];
    if ((row == null || row.closed) &&
        asked != null &&
        asked.check.closes == row?.closes &&
        _engineTabIds().every(
          (id) => asked.known.contains(id) || asked.tabs.contains(id),
        ) &&
        asked.tabs.every((id) => _carriesItself(id, contextId))) {
      return const [];
    }
    if (row != null && row.closed) {
      return {
        ?row.containerId,
        for (final window in rows.windowsOf(
          tabId,
          contextId,
          boundaries: _openTabIds(),
        ))
          if (!_carriesItself(window.tabId, contextId)) ?window.containerId,
      };
    }
    if (_rowCarries(tabId, contextId, containerId)) return const [];
    return [
      if (row != null && row.contextId == null && row.chosen)
        ?row.containerId
      else
        containerId,
    ];
  }

  /// The rows the routing snapshots read, by tab and by the tab the engine
  /// opened them from; empty until read.
  OpenedTabs _projection() {
    final rows = ref.read(watchIsolatedTabMembershipsProvider).value;
    if (!identical(rows, _projectionOf)) {
      _projectionOf = rows;
      _projectionCache = OpenedTabs(rows ?? const <IsolatedTabMembership>[]);
    }
    return _projectionCache;
  }

  List<IsolatedTabMembership>? _projectionOf;
  OpenedTabs _projectionCache = OpenedTabs(const []);

  /// [_pairs], as the new state when they changed: routing and app-link
  /// protection recompute on every new state, and maps compare by identity.
  void _publish() {
    final pairs = _pairs();
    if (!const DeepCollectionEquality().equals(pairs, state)) state = pairs;
  }

  /// The pairs [_reservations] hold, and those this native process holds
  /// ([IsolationHolds]).
  Map<String, Set<String>> _pairs() {
    final pairs = <String, Set<String>>{};
    void add(String contextId, Iterable<String> containerIds) {
      if (containerIds.isEmpty) return;
      pairs.putIfAbsent(contextId, () => <String>{}).addAll(containerIds);
    }

    for (final reservation in _reservations) {
      final containerId = reservation.containerId;
      if (containerId == null) continue;
      add(reservation.contextId, switch (_writtenTabIds[reservation]) {
        final tabId? => _heldContainers(
          reservation.holdId,
          tabId,
          reservation.contextId,
          containerId,
        ),
        null => [containerId],
      });
    }
    for (final hold
        in ref.read(isolationHoldsProvider).value?.holds ??
            const <IsolationHold>[]) {
      final containerId = hold.containerId;
      if (containerId == null) continue;
      // By its tab's row: a release native has not confirmed, or could not
      // make, must not keep routing the context by the open's container once
      // the tab was moved, nor add a container that is gone.
      add(hold.contextId, switch (_tabOf(hold)) {
        final tabId? => _heldContainers(
          hold.holdId,
          tabId,
          hold.contextId,
          containerId,
        ),
        null => [containerId],
      });
    }
    return pairs;
  }
}

/// What native answered runs in a closed tab's context
/// ([PendingIsolationContexts._windowsCarried]): those tabs, and the
/// engine's tabs Dart knew of when it asked.
typedef _WindowsAnswer = ({Set<String> tabs, Set<String> known});

/// The rows of the tabs of native's holds and of what the engine opened from
/// them ([PendingIsolationContexts._projection]), and the containers there
/// are ([PendingIsolationContexts._endStaleOpenHolds]).
final class _OpenHandover {
  final OpenedTabs _opened;
  final Set<String> containers;

  /// The tabs of the opens native holds ([OpenedTabs.of]).
  final Set<String> boundaries;

  _OpenHandover(this._opened, this.containers, {required this.boundaries});

  /// The containers of [hold]'s tab [tabId] and what the engine opened from
  /// it that are not in the container the open named, as
  /// `isolationMembershipOf` counts them there instead: empty once they all
  /// are, or the tab's container was decided otherwise, or that container is
  /// gone.
  Set<String?> unfiledIn(IsolationHold hold, String tabId) {
    if (!containers.contains(hold.containerId)) return const {};
    return {
      for (final tab in _opened.of(
        tabId,
        hold.contextId,
        boundaries: boundaries,
      ))
        if (!tab.chosen && tab.containerId != hold.containerId) tab.containerId,
    };
  }
}

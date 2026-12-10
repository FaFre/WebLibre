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
import 'dart:convert';

import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:riverpod/experimental/persist.dart';
import 'package:riverpod_annotation/experimental/persist.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/core/storage_options.dart';
import 'package:weblibre/core/uuid.dart';
import 'package:weblibre/features/geckoview/domain/providers/app_half_epoch.dart';
import 'package:weblibre/features/user/data/providers.dart';

part 'isolation_holds.g.dart';

/// Names the native process, Gecko's, that this Dart run talks to
/// (`GeckoBrowserService.processToken`): the same for every Dart run it
/// hosts, as Android can recreate Flutter while it lives on. Asked of native
/// until it answers once, since it never changes after.
@Riverpod(keepAlive: true)
Future<String> Function() nativeProcessToken(Ref ref) {
  String? token;
  return () async => token ??= await GeckoBrowserService().processToken();
}

/// [nativeProcessToken], or null when it could not be read, which is logged
/// with [failure].
Future<String?> readNativeProcessToken(Ref ref, String failure) async {
  try {
    return await ref.read(nativeProcessTokenProvider)();
  } catch (e, st) {
    logger.w(failure, error: e, stackTrace: st);
    return null;
  }
}

/// The holds an earlier version kept in Dart, each context to the containers it
/// is held in and to the native process that held it ([nativeProcessToken]),
/// null when that could not be read. Native holds them now
/// ([IsolationHolds]), which adopts those of this process once and clears
/// them here; nothing adds to them any more.
@Riverpod(keepAlive: true)
class HeldIsolationRoutes extends _$HeldIsolationRoutes {
  @override
  Future<Map<String, Map<String, String?>>> build() async {
    await persist(
      ref.watch(riverpodDatabaseStorageProvider),
      key: 'HeldIsolationRoutes',
      options: foreverStorageOptions,
      encode: jsonEncode,
      decode: (encoded) => {
        for (final MapEntry(key: contextId, value: containers)
            in (jsonDecode(encoded) as Map<String, dynamic>).entries)
          contextId: Map<String, String?>.from(containers as Map),
      },
    ).future;
    return state.value ?? const {};
  }

  /// Drops them all, once native holds what was still live.
  Future<void> clear() async {
    await future;
    if (!ref.mounted || (state.value ?? const {}).isEmpty) return;
    state = const AsyncData({});
  }
}

/// The id of a new open's hold: each open holds its own, whatever else holds
/// its pair.
String newOpenHoldId() => 'open:${uuid.v4()}';

/// The hold that keeps [contextId] in [containerId] for as long as Gecko's
/// process runs, for a context running with no row. Its id names the pair, so
/// holding it again, by this Dart run or another, changes nothing.
IsolationHold rowlessHold(String contextId, String containerId) =>
    IsolationHold(
      holdId: 'rowless:$containerId:$contextId',
      contextId: contextId,
      containerId: containerId,
      lifetime: IsolationHoldLifetime.process,
    );

/// Native's isolation holds, as one keepAlive instance so tests can replace it.
@Riverpod(keepAlive: true)
GeckoIsolationHoldsService geckoIsolationHoldsService(Ref ref) =>
    GeckoIsolationHoldsService();

/// How long [IsolationHolds] waits: [load] for this app half's first read of
/// native's holds, [reply] for each call after it. A call past it counts as
/// a lost reply, which says nothing about what native did. [reply] bounds
/// too the engine's answer a hand-over waits for with the tab database held
/// (`PendingIsolationContexts._handOverClosed`).
@Riverpod(keepAlive: true)
({Duration load, Duration reply}) isolationHoldsTimeouts(Ref ref) =>
    (load: const Duration(seconds: 8), reply: const Duration(seconds: 2));

/// Native's isolation holds as this app half last read them.
class IsolationHoldsState with FastEquatable {
  /// This app half's epoch ([AppHalfEpoch]): its mutations carry it.
  final int epoch;

  /// Native's revision of [holds]: a snapshot with a higher one is newer.
  final int revision;

  // Compared by [revision], which native raises with every change of them.
  // ignore: fast_equatable_lint/missing_field_in_equatable_props
  final List<IsolationHold> holds;

  IsolationHoldsState({
    required this.epoch,
    required this.revision,
    required this.holds,
  });

  @override
  List<Object?> get hashParameters => [epoch, revision];
}

/// The isolation contexts Gecko may serve while no tab row carries them, each
/// held in the container whose route it keeps (`GeckoIsolationHoldsApi`).
/// Native's, because they live as long as Gecko's process does, which can
/// outlive this Dart run; `PendingIsolationContexts` adds them to the pairs
/// both routing snapshots take.
///
/// Loading until this app half has bound native's registry under its epoch
/// ([AppHalfEpoch]), which refuses every mutation of the half it replaces
/// from the moment it was named, and has adopted what an
/// earlier version saved in Dart ([HeldIsolationRoutes]). Both routing
/// producers wait for it, so their first push carries every hold. An error
/// while native is unreachable, which they wait out too: a hold left out would
/// route its context by the general route.
@Riverpod(keepAlive: true)
class IsolationHolds extends _$IsolationHolds {
  @override
  Future<IsolationHoldsState> build() async {
    final service = ref.watch(geckoIsolationHoldsServiceProvider);
    // The same in a rebuild: binding again ends nothing of this half's.
    final epoch = await ref.watch(appHalfEpochProvider).epoch;
    final bound = await service.bind(epoch);
    final state = IsolationHoldsState(
      epoch: bound.epoch,
      revision: bound.revision,
      holds: bound.holds,
    );
    return await _adoptSavedHolds(service, state);
  }

  /// Adopts the holds [HeldIsolationRoutes] saved for this native process.
  /// One of a process that is gone routes nothing any more; one whose
  /// process is unknown, or when this process cannot be read, is adopted:
  /// dropping a hold that may be live would route its context by the general
  /// route. Their ids name the pair, so adopting them again changes nothing.
  Future<IsolationHoldsState> _adoptSavedHolds(
    GeckoIsolationHoldsService service,
    IsolationHoldsState bound,
  ) async {
    final saved = await ref.read(heldIsolationRoutesProvider.future);
    if (saved.isEmpty) return bound;
    final processToken = await readNativeProcessToken(
      ref,
      'Could not read the native process; every saved isolation hold is '
      'adopted',
    );
    final holds = [
      for (final MapEntry(key: contextId, value: containers) in saved.entries)
        for (final MapEntry(key: containerId, value: heldIn)
            in containers.entries)
          if (processToken == null || heldIn == null || heldIn == processToken)
            rowlessHold(contextId, containerId),
    ];
    var adopted = bound;
    if (holds.isNotEmpty) {
      final snapshot = await service.hold(bound.epoch, holds);
      adopted = IsolationHoldsState(
        epoch: bound.epoch,
        revision: snapshot.revision,
        holds: snapshot.holds,
      );
    }
    await ref.read(heldIsolationRoutesProvider.notifier).clear();
    return adopted;
  }

  /// This app half's read of native's holds, within the load timeout
  /// ([isolationHoldsTimeouts]): for a check that must not take holds it has
  /// not read for none. Throws while they cannot be read.
  Future<IsolationHoldsState> authoritative() =>
      future.timeout(ref.read(isolationHoldsTimeoutsProvider).load);

  /// Asks native for [call] under this app half's epoch and takes its reply.
  ///
  /// A reply that is lost or does not come in time is not taken for a
  /// refusal, nor for success: native is read under the same epoch, and
  /// asked once more under the same ids unless [landed] finds the change
  /// there, which keeps one that did land as it is. Bounded by
  /// [isolationHoldsTimeouts]. Throws when native refuses (a newer app half
  /// has been named) or does not answer.
  Future<IsolationHoldsSnapshot> _mutate(
    Future<IsolationHoldsSnapshot> Function(
      GeckoIsolationHoldsService service,
      int epoch,
    )
    call, {
    required bool Function(IsolationHoldsSnapshot now) landed,
  }) async {
    final bound = await authoritative();
    final service = ref.read(geckoIsolationHoldsServiceProvider);
    final reply = ref.read(isolationHoldsTimeoutsProvider).reply;
    Future<IsolationHoldsSnapshot> ask() async {
      final snapshot = await call(service, bound.epoch).timeout(reply);
      _apply(snapshot);
      return snapshot;
    }

    try {
      return await ask();
    } on PlatformException catch (e) {
      if (e.code == GeckoIsolationHoldsService.staleEpoch) rethrow;
    } on TimeoutException {
      // Lost, or still on its way: native decides, below.
    }
    final now = await _readUnder(bound.epoch);
    return landed(now) ? now : await ask();
  }

  /// Holds [holds] in native, before Gecko may use their contexts without a
  /// row. Completes once native has them, each for at least the lifetime it
  /// asks for; a lost reply is reconciled by [_mutate]. Throws when native
  /// refuses or does not answer: the caller must not let Gecko use the
  /// contexts then.
  Future<void> hold(List<IsolationHold> holds) async {
    if (holds.isEmpty) return;
    await _mutate(
      (service, epoch) => service.hold(epoch, holds),
      landed: (now) => _holdsAll(now, holds),
    );
  }

  /// Whether [snapshot] has each of [holds] for at least its lifetime.
  static bool _holdsAll(
    IsolationHoldsSnapshot snapshot,
    List<IsolationHold> holds,
  ) {
    final held = {for (final hold in snapshot.holds) hold.holdId: hold};
    return holds.every(
      (hold) => switch (held[hold.holdId]?.lifetime) {
        null => false,
        IsolationHoldLifetime.process => true,
        IsolationHoldLifetime.open =>
          hold.lifetime == IsolationHoldLifetime.open,
      },
    );
  }

  /// Ends the holds [holdIds] names.
  ///
  /// A reply that is lost or does not come in time is reconciled by
  /// [_mutate], so a release that landed takes the old pairs out of the
  /// routing now rather than at the next change. One that still cannot be
  /// released stays, which keeps its context routed in its container until
  /// the process ends: the side that leaks nothing.
  Future<void> release(List<String> holdIds) async {
    if (holdIds.isEmpty) return;
    final ids = holdIds.toSet();
    try {
      await _mutate(
        (service, epoch) => service.release(epoch, holdIds),
        landed: (now) => !now.holds.any((hold) => ids.contains(hold.holdId)),
      );
    } catch (e, st) {
      logger.w(
        'Could not release isolation holds $holdIds; they stay',
        error: e,
        stackTrace: st,
      );
    }
  }

  /// Ends those of [holdIds] that no tab is recorded on yet, keeping the
  /// rest, in one step with native's read of their tabs, and returns
  /// native's holds after it: what a freeze or deletion reads before it
  /// looks at what runs in a container
  /// (`PendingIsolationContexts.endClickWindowsOf`). A reply that is lost or
  /// late is reconciled by [_mutate], and asked for again while one of them
  /// is there without a tab. Throws when native cannot be read, or a newer
  /// app half has been named: the caller must not go on as if they ended.
  Future<IsolationHoldsSnapshot> releaseWithoutTab(List<String> holdIds) {
    final ids = holdIds.toSet();
    return _mutate(
      (service, epoch) => service.releaseWithoutTab(epoch, holdIds),
      landed: (now) => !now.holds.any(
        (hold) => ids.contains(hold.holdId) && hold.tabId == null,
      ),
    );
  }

  /// Reads native's holds again: native records on an open's hold the tab
  /// the engine creates for it ([IsolationHold.tabId]), the window a
  /// notification click's service worker opens included, and tells this
  /// half nothing of it. Throws while they cannot be read, or once a newer
  /// app half has been named.
  Future<void> refresh() async {
    final bound = await authoritative();
    await _readUnder(bound.epoch);
  }

  /// Native's holds as read now ([refresh]): for a step that must know which
  /// containers hold a context at this moment, a click's hold for a window
  /// whose row has not caught up included. Throws while they cannot be read.
  Future<List<IsolationHold>> readNow() async {
    final bound = await authoritative();
    return (await _readUnder(bound.epoch)).holds;
  }

  /// Native's holds, taken ([_apply]) while this app half's [epoch] is still
  /// the newest; throws once a newer half has been named.
  Future<IsolationHoldsSnapshot> _readUnder(int epoch) async {
    final now = await ref
        .read(geckoIsolationHoldsServiceProvider)
        .read()
        .timeout(ref.read(isolationHoldsTimeoutsProvider).reply);
    if (now.epoch != epoch) {
      throw PlatformException(
        code: GeckoIsolationHoldsService.staleEpoch,
        message: 'A newer app half has been named',
      );
    }
    _apply(now);
    return now;
  }

  /// Takes [snapshot] when it is newer than what this half has.
  void _apply(IsolationHoldsSnapshot snapshot) {
    if (!ref.mounted) return;
    final current = state.value;
    if (current == null || snapshot.revision <= current.revision) return;
    state = AsyncData(
      IsolationHoldsState(
        epoch: current.epoch,
        revision: snapshot.revision,
        holds: snapshot.holds,
      ),
    );
  }
}

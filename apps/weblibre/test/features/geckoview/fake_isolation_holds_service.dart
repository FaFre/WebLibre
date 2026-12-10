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

import 'package:flutter/services.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:weblibre/features/geckoview/domain/providers/app_half_epoch.dart';

/// Native's isolation hold registry for Dart tests, shared by every Dart run
/// of one test as native's is by every app half of a process, with native's
/// app-half epochs ([beginEpoch]): naming a new half fences the ones before,
/// a hold asked for again under its id changes nothing but an open's
/// lifetime raised to the process, and every change raises the revision.
class FakeIsolationHoldsService extends GeckoIsolationHoldsService {
  final holds = <String, IsolationHold>{};
  final calls = <String>[];
  int _epoch = 0;
  int _revision = 0;

  /// The next [hold] lands in native, but its reply is lost.
  bool loseNextHoldReply = false;

  /// The next [hold] never reaches native, and its reply is lost.
  bool dropNextHold = false;

  /// The next [hold] lands in native, and its reply never comes.
  bool silenceNextHoldReply = false;

  /// No [hold] reaches native, and none replies: a channel gone silent.
  bool silent = false;

  /// The next [release] lands in native, but its reply is lost.
  bool loseNextReleaseReply = false;

  /// The next [release] never reaches native, and its reply is lost.
  bool dropNextRelease = false;

  /// Every call fails, as while native cannot be reached.
  bool unreachable = false;

  /// Held until completed: [bind] waits for it when set.
  Completer<void>? bindGate;

  /// The epochs whose first bind is behind them.
  final _bound = <int>{};

  /// How many binds were the first of their app half.
  int firstBinds = 0;

  /// The isolation contexts of the installed web apps
  /// ([webAppIsolationContexts]).
  final webApps = <String>[];

  /// Held until completed: [webAppIsolationContexts] waits for it when set.
  Completer<void>? webAppsGate;

  @override
  Future<List<String>> webAppIsolationContexts() async {
    await webAppsGate?.future;
    if (unreachable) throw PlatformException(code: 'channel-error');
    return [...webApps];
  }

  /// Names a new app half, as `GeckoBrowserApi.beginAppHalfEpoch` does.
  Future<int> beginEpoch() async => ++_epoch;

  /// The app half [beginEpoch] named last, as native's other stores fence
  /// their writes by it.
  int get epoch => _epoch;

  /// The [AppHalfEpoch] of a Dart run that asks this native: one per
  /// provider container, as each is an app half.
  AppHalfEpoch appHalfEpoch() => AppHalfEpoch(beginEpoch);

  /// The holds of [contextId], by container.
  Set<String?> containersOf(String contextId) => {
    for (final hold in holds.values)
      if (hold.contextId == contextId) hold.containerId,
  };

  /// The lifetimes of [contextId]'s holds.
  Set<IsolationHoldLifetime> lifetimesOf(String contextId) => {
    for (final hold in holds.values)
      if (hold.contextId == contextId) hold.lifetime,
  };

  /// A hold an earlier Dart run took, as native kept it.
  void seed(IsolationHold hold) {
    holds[hold.holdId] = hold;
    _revision++;
  }

  /// The engine created [tabId] for the open [holdId] holds for.
  void recordTab(String holdId, String tabId) {
    final hold = holds[holdId]!;
    holds[holdId] = IsolationHold(
      holdId: hold.holdId,
      contextId: hold.contextId,
      containerId: hold.containerId,
      lifetime: hold.lifetime,
      tabId: tabId,
    );
    _revision++;
  }

  IsolationHoldsSnapshot _snapshot() => IsolationHoldsSnapshot(
    epoch: _epoch,
    revision: _revision,
    holds: holds.values.toList(),
  );

  void _reach() {
    if (unreachable) {
      throw PlatformException(code: 'channel-error', message: 'unreachable');
    }
  }

  void _checkEpoch(int epoch) {
    if (epoch != _epoch) {
      throw PlatformException(code: GeckoIsolationHoldsService.staleEpoch);
    }
  }

  @override
  Future<IsolationHoldsSnapshot> bind(int epoch) async {
    calls.add('bind');
    await bindGate?.future;
    _reach();
    _checkEpoch(epoch);
    if (_bound.add(epoch)) firstBinds++;
    return _snapshot();
  }

  @override
  Future<IsolationHoldsSnapshot> read() async {
    calls.add('read');
    _reach();
    return _snapshot();
  }

  @override
  Future<IsolationHoldsSnapshot> hold(
    int epoch,
    List<IsolationHold> holds,
  ) async {
    calls.add('hold ${holds.map((hold) => hold.holdId).join(',')}');
    _reach();
    if (silent) return await Completer<IsolationHoldsSnapshot>().future;
    if (dropNextHold) {
      dropNextHold = false;
      throw PlatformException(code: 'channel-error', message: 'lost');
    }
    _checkEpoch(epoch);
    var changed = false;
    for (final hold in holds) {
      final held = this.holds[hold.holdId];
      if (held == null) {
        this.holds[hold.holdId] = hold;
        changed = true;
      } else if (held.lifetime == IsolationHoldLifetime.open &&
          hold.lifetime == IsolationHoldLifetime.process) {
        this.holds[hold.holdId] = IsolationHold(
          holdId: held.holdId,
          contextId: held.contextId,
          containerId: held.containerId,
          lifetime: IsolationHoldLifetime.process,
          tabId: held.tabId,
        );
        changed = true;
      }
    }
    if (changed) _revision++;
    if (silenceNextHoldReply) {
      silenceNextHoldReply = false;
      return await Completer<IsolationHoldsSnapshot>().future;
    }
    if (loseNextHoldReply) {
      loseNextHoldReply = false;
      throw PlatformException(code: 'channel-error', message: 'lost');
    }
    return _snapshot();
  }

  @override
  Future<IsolationHoldsSnapshot> releaseWithoutTab(
    int epoch,
    List<String> holdIds,
  ) async {
    calls.add('release without tab ${holdIds.join(',')}');
    _reach();
    _checkEpoch(epoch);
    var changed = false;
    for (final holdId in holdIds) {
      if (holds[holdId] case final hold? when hold.tabId == null) {
        holds.remove(holdId);
        changed = true;
      }
    }
    if (changed) _revision++;
    return _snapshot();
  }

  @override
  Future<IsolationHoldsSnapshot> release(
    int epoch,
    List<String> holdIds,
  ) async {
    calls.add('release ${holdIds.join(',')}');
    _reach();
    if (dropNextRelease) {
      dropNextRelease = false;
      throw PlatformException(code: 'channel-error', message: 'lost');
    }
    _checkEpoch(epoch);
    var changed = false;
    for (final holdId in holdIds) {
      if (holds.remove(holdId) != null) changed = true;
    }
    if (changed) _revision++;
    if (loseNextReleaseReply) {
      loseNextReleaseReply = false;
      throw PlatformException(code: 'channel-error', message: 'lost');
    }
    return _snapshot();
  }
}

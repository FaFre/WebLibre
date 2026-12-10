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

/// Runs [pass] one at a time. A [run] while a pass is under way makes it run
/// once more after that pass, and returns the run under way; several calls
/// meanwhile add one pass. [keepGoing] governs only follow-up passes.
/// An error ends the run and reaches its callers; a pass that wants to go on
/// after one catches it itself.
///
/// For work that reads its inputs when it starts, so a change during a pass
/// needs one more pass rather than one per change. `package:synchronized`
/// serialises calls without merging them, and `Debouncer` drops calls on a
/// timer rather than running once more.
final class CoalescingRunner {
  final Future<void> Function() _pass;
  final bool Function() _keepGoing;

  Completer<void>? _running;
  var _again = false;

  CoalescingRunner(this._pass, {bool Function()? keepGoing})
    : _keepGoing = keepGoing ?? _always;

  static bool _always() => true;

  /// Starts a run, or asks the one under way for one more pass and returns
  /// it. Completes once a pass ran with no call meanwhile, or [keepGoing]
  /// stopped the follow-up. A pass must not await [run] itself: that run
  /// completes only after the pass does.
  Future<void> run() {
    if (_running case final running?) {
      _again = true;
      return running.future;
    }
    // Published before the first pass starts, so a call the pass makes
    // before its first await asks for one more pass instead of starting a
    // second run alongside it.
    final running = _running = Completer<void>();
    unawaited(_drive(running));
    return running.future;
  }

  Future<void> _drive(Completer<void> running) async {
    try {
      do {
        _again = false;
        await _pass();
      } while (_again && _keepGoing());
    } catch (e, st) {
      _settle();
      running.completeError(e, st);
      return;
    }
    // Ended in the same turn as the last check, before the run completes:
    // a call after it starts a run of its own.
    _settle();
    running.complete();
  }

  void _settle() {
    _again = false;
    _running = null;
  }
}

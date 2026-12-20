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

/// Tells a load a tab starts after one of its loads failed from the failed
/// load itself, reading the states the tab reports from the error on.
///
/// The engine reports the error at once, while the tab's loading state comes
/// through the browser state, later and coalesced. So the failed load's own
/// start often arrives after its error, and sometimes not at all: on Waydroid
/// it came 0.6 to 0.7 s after the error in 2 of 3 runs, after the load had
/// already stopped in the engine, and never in the third. Taken for a retry,
/// it kept the tab from being reloaded once its proxy was up.
///
/// A start counts only once the tab has reported the failed load over: not
/// loading, at 100 %, after it was seen under way. A later load whose start is
/// coalesced away as well goes unnoticed, and the tab is reloaded once more
/// than it needed.
class LoadAfterFailure {
  var _underway = false;
  var _over = false;

  /// Takes the tab's next reported state, the first one being the state it
  /// had when the error arrived. True when it starts a load after the failed
  /// one.
  bool startsNewLoad(TabContentState state) {
    if (_over) return state.isLoading;

    if (state.isLoading || state.progress < 100) {
      _underway = true;
    } else if (_underway) {
      _over = true;
    }
    return false;
  }
}

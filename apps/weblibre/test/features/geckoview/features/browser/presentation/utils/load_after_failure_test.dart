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
import 'package:weblibre/features/geckoview/features/browser/presentation/utils/load_after_failure.dart';

TabContentState _state(int progress, {bool loading = false}) => TabContentState(
  id: 'tab',
  url: 'https://check.torproject.org/',
  title: '',
  progress: progress,
  isPrivate: true,
  isFullScreen: false,
  isLoading: loading,
  showToolbarAsExpanded: false,
);

/// The states fed one after another, and which of them started a new load.
List<int> _newLoadsAt(List<TabContentState> states) {
  final failure = LoadAfterFailure();
  return [
    for (final (index, state) in states.indexed)
      if (failure.startsNewLoad(state)) index,
  ];
}

void main() {
  // What the tab reported after the error on Waydroid (2026-12-20), with Tor
  // off and a private tab routed through it: the failed load's own start came
  // 0.6 to 0.7 s after its error, after the load had stopped in the engine.
  final lateOwnStart = [
    _state(0),
    _state(15),
    _state(25, loading: true),
    _state(100),
    _state(100),
  ];

  test("the failed load's own start, arriving after its error, is not a new "
      'load', () {
    expect(_newLoadsAt(lateOwnStart), isEmpty);
  });

  test("the failed load's own start is not a new load in a tab that showed a "
      'finished page before', () {
    expect(
      _newLoadsAt([
        _state(100),
        _state(15),
        _state(25, loading: true),
        _state(100),
      ]),
      isEmpty,
    );
  });

  test('a retry of the same address after the failed load ended is a new '
      'load', () {
    expect(
      _newLoadsAt([...lateOwnStart, _state(25, loading: true), _state(100)]),
      [5],
    );
  });

  test("a retry is a new load when the failed load's start never arrived", () {
    // The third run: the start was coalesced away.
    expect(
      _newLoadsAt([
        _state(0),
        _state(15),
        _state(100),
        _state(100),
        _state(25, loading: true),
      ]),
      [4],
    );
  });

  test('a retry is a new load when the failed load had already been seen '
      'starting', () {
    expect(
      _newLoadsAt([
        _state(25, loading: true),
        _state(100),
        _state(25, loading: true),
      ]),
      [2],
    );
  });
}

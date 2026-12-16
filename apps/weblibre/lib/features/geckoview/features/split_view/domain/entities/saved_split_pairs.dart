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
import 'package:json_annotation/json_annotation.dart';
import 'package:weblibre/features/geckoview/features/split_view/domain/entities/split_pair.dart';

part 'saved_split_pairs.g.dart';

/// The split pairs kept across restarts (#726). Tabs keep their ids when the
/// session is restored, so a pair is found again by them.
@JsonSerializable()
class SavedSplitPairs with FastEquatable {
  /// The pair there is, or was when the app ended; null without one.
  final SplitPair? current;

  /// Each tab's latest pair, [current] included, oldest first. May name tabs
  /// closed since.
  @JsonKey(defaultValue: <SplitPair>[])
  final List<SplitPair> remembered;

  SavedSplitPairs({this.current, this.remembered = const []});

  factory SavedSplitPairs.fromJson(Map<String, dynamic> json) =>
      _$SavedSplitPairsFromJson(json);

  Map<String, dynamic> toJson() => _$SavedSplitPairsToJson(this);

  /// These with [pair] as the current one. Null ends the split, and leaves
  /// the pair that ended among the remembered ones.
  SavedSplitPairs withCurrent(SplitPair? pair) => SavedSplitPairs(
    current: pair,
    remembered: pair == null
        ? remembered
        : _latestOfEachTab([...remembered, pair]),
  );

  /// These for the tabs in [openTabIds]: no current pair unless both its
  /// tabs are open, and each open tab's latest one.
  ///
  /// That one stays when its partner has closed, as it does while the app
  /// runs: dropping it would bring back an older partner in its place.
  SavedSplitPairs retainOpen(Set<String> openTabIds) {
    final current = this.current;
    final isCurrentOpen =
        current != null &&
        openTabIds.contains(current.firstTabId) &&
        openTabIds.contains(current.secondTabId);
    return SavedSplitPairs(
      current: isCurrentOpen ? current : null,
      remembered: _latestOfEachTab(remembered, among: openTabIds),
    );
  }

  @override
  List<Object?> get hashParameters => [current, remembered];
}

/// The pairs among [pairs], oldest first, that are the latest one of at least
/// one of their tabs, or of one in [among] when given.
List<SplitPair> _latestOfEachTab(List<SplitPair> pairs, {Set<String>? among}) {
  final seen = <String>{};
  bool isLatestOf(String tabId) =>
      (among == null || among.contains(tabId)) && seen.add(tabId);

  final latest = <SplitPair>[];
  for (final pair in pairs.reversed) {
    final isFirstsLatest = isLatestOf(pair.firstTabId);
    final isSecondsLatest = isLatestOf(pair.secondTabId);
    if (isFirstsLatest || isSecondsLatest) latest.add(pair);
  }
  return latest.reversed.toList();
}

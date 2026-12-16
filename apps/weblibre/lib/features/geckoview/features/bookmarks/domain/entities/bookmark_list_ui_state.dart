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
import 'package:copy_with_extension/copy_with_extension.dart';
import 'package:fast_equatable/fast_equatable.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_sort_type.dart';

part 'bookmark_list_ui_state.g.dart';

/// The bookmark list's view preferences, the same on every list screen and
/// kept across visits.
///
/// What belongs to one screen (the selection, the search query) is that
/// screen's own state, so two list screens on the back stack never share a
/// selection.
@JsonSerializable()
@CopyWith()
class BookmarkListUiState with FastEquatable {
  @JsonKey(defaultValue: BookmarkSortType.manual)
  final BookmarkSortType sortType;
  @JsonKey(defaultValue: false)
  final bool foldersOnly;

  /// Whether the top level hides the built-in folders that hold nothing.
  @JsonKey(defaultValue: true)
  final bool hideEmptyRoots;

  /// The folders shown with their contents inline, by guid. One set for every
  /// list: a folder opened in the top level's tree is open in the list of the
  /// folder it is in as well.
  ///
  /// It may name a folder that has since been deleted, which no list shows.
  @JsonKey(defaultValue: <String>{})
  final Set<String> expandedGuids;

  BookmarkListUiState({
    this.sortType = BookmarkSortType.manual,
    this.foldersOnly = false,
    this.hideEmptyRoots = true,
    this.expandedGuids = const {},
  });

  factory BookmarkListUiState.fromJson(Map<String, dynamic> json) =>
      _$BookmarkListUiStateFromJson(json);

  Map<String, dynamic> toJson() => _$BookmarkListUiStateToJson(this);

  @override
  List<Object?> get hashParameters => [
    sortType,
    foldersOnly,
    hideEmptyRoots,
    expandedGuids,
  ];
}

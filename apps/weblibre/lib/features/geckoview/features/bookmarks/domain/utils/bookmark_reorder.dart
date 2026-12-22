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
import 'package:collection/collection.dart';
import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/utils/bookmark_tree_utils.dart';

/// Moves [guids], all children of [parentGuid], as one block in this order to
/// right behind their sibling [afterGuid], or to the start of the folder when
/// that is null.
class BookmarkReorder with FastEquatable {
  final String parentGuid;
  final List<String> guids;
  final String? afterGuid;

  BookmarkReorder({
    required this.parentGuid,
    required this.guids,
    required this.afterGuid,
  });

  @override
  List<Object?> get hashParameters => [parentGuid, guids, afterGuid];
}

/// The folder the items [selected] can be reordered in: the one they are all
/// in, or null when they are in several, or a built-in folder is among them.
///
/// What is selected inside a folder that is selected too doesn't count: it
/// moves with that folder.
String? reorderParentOf(List<BookmarkRow> rows, Set<String> selected) =>
    _movingSelection(rows, selected)?.parentGuid;

/// What dropping the row at [oldIndex] at [newIndex], counted after its
/// removal, does to the order of its folder: the whole selection goes behind
/// the nearest sibling above the drop point that isn't moving itself, or to
/// the start of the folder when there is none.
///
/// Null for a row that can't be dragged (not selected, a built-in folder, a
/// placeholder, or a selection from several folders), and for a drop that
/// changes nothing.
BookmarkReorder? resolveBookmarkDrop(
  List<BookmarkRow> rows, {
  required Set<String> selected,
  required int oldIndex,
  required int newIndex,
}) {
  final row = _movableRowAt(rows, oldIndex);
  if (row == null || !selected.contains(row.item.guid)) return null;
  final moving = _movingSelection(rows, selected);
  if (moving == null) return null;

  final remaining = [...rows]..removeAt(oldIndex);
  final above = remaining
      .take(newIndex.clamp(0, remaining.length))
      .lastWhereOrNull(
        (row) =>
            _isChildOf(row, moving.parentGuid) &&
            !moving.guids.contains(row.item.guid),
      );

  return _reorderUnlessNoop(rows, moving, afterGuid: above?.item.guid);
}

/// What an accessibility action that asks to move the row at [oldIndex] to
/// [newIndex] does to the order of its folder: Flutter names a row of the
/// flat list, and this makes it a move among the row's siblings.
///
/// A [newIndex] of 0 is the start of the folder and the last row's its end;
/// any other goes one sibling up or down. The selection moves when the row is
/// part of it, else the row alone. A block goes past the nearest sibling that
/// stays, counted from its own edge, whichever of its rows the action came
/// from; with none on that side it goes to that end of the folder.
///
/// Null as for [resolveBookmarkDrop], except that the row need not be
/// selected.
BookmarkReorder? resolveBookmarkStep(
  List<BookmarkRow> rows, {
  required Set<String> selected,
  required int oldIndex,
  required int newIndex,
}) {
  final row = _movableRowAt(rows, oldIndex);
  if (row == null) return null;
  final moving = _movingSelection(
    rows,
    selected.contains(row.item.guid) ? selected : {row.item.guid},
  );
  if (moving == null) return null;

  final siblings = _childGuids(rows, moving.parentGuid);
  final staying = siblings.whereNot(moving.guids.contains).toList();

  final first = siblings.indexOf(moving.guids.first);
  final last = siblings.indexOf(moving.guids.last);
  // Nothing above the block's first item is moving, and nothing below its
  // last one. Before the sibling above is behind the one above that.
  final afterGuid = switch (newIndex) {
    _ when newIndex <= 0 => null,
    _ when newIndex >= rows.length - 1 => staying.lastOrNull,
    _ when newIndex < oldIndex => first < 2 ? null : siblings[first - 2],
    _ => siblings.elementAtOrNull(last + 1) ?? staying.lastOrNull,
  };

  return _reorderUnlessNoop(rows, moving, afterGuid: afterGuid);
}

/// [rows] as they are after [reorder], each item moving together with what is
/// shown of its contents. Rows already in that order come back as they are,
/// as do all of them when the sibling to go behind isn't there any more.
List<BookmarkRow> applyBookmarkReorder(
  List<BookmarkRow> rows,
  BookmarkReorder reorder,
) {
  final BookmarkReorder(:parentGuid, :guids, :afterGuid) = reorder;

  // Each moving item with everything shown under it, and the other rows.
  final blocks = {for (final guid in guids) guid: <BookmarkRow>[]};
  final remaining = <BookmarkRow>[];
  var block = remaining;
  var blockDepth = 0;
  for (final row in rows) {
    if (identical(block, remaining) || row.depth <= blockDepth) {
      block = _isChildOf(row, parentGuid)
          ? blocks[row.item.guid] ?? remaining
          : remaining;
      blockDepth = row.depth;
    }
    block.add(row);
  }

  final int insertAt;
  if (afterGuid == null) {
    // Nothing above the folder's first row is moving.
    insertAt = rows.indexWhere((row) => _isChildOf(row, parentGuid));
  } else {
    final anchor = remaining.indexWhere(
      (row) => _isChildOf(row, parentGuid) && row.item.guid == afterGuid,
    );
    if (anchor < 0) return rows;
    final below = remaining.indexWhere(
      (row) => row.depth <= remaining[anchor].depth,
      anchor + 1,
    );
    insertAt = below < 0 ? remaining.length : below;
  }
  if (insertAt < 0) return rows;

  return remaining..insertAll(insertAt, blocks.values.flattened);
}

typedef _Moving = ({String parentGuid, Set<String> guids});

/// The items the selection moves, in display order, and the folder they are
/// all in; null when there is no one folder, or a built-in one is selected.
_Moving? _movingSelection(List<BookmarkRow> rows, Set<String> selected) {
  final normalized = normalizeSelection(rows, selected);
  if (normalized.any(bookmarkRootIds.contains)) return null;

  final moving = [
    for (final row in rows)
      if (!row.isPlaceholder && normalized.contains(row.item.guid)) row.item,
  ];
  final parentGuid = moving.firstOrNull?.parentGuid;
  if (parentGuid == null ||
      moving.any((item) => item.parentGuid != parentGuid)) {
    return null;
  }
  return (
    parentGuid: parentGuid,
    guids: {for (final item in moving) item.guid},
  );
}

/// The row at [index] when it stands for an item that can move at all.
BookmarkRow? _movableRowAt(List<BookmarkRow> rows, int index) {
  if (index < 0 || index >= rows.length) return null;
  final row = rows[index];
  return row.isPlaceholder || bookmarkRootIds.contains(row.item.guid)
      ? null
      : row;
}

bool _isChildOf(BookmarkRow row, String parentGuid) =>
    !row.isPlaceholder && row.item.parentGuid == parentGuid;

/// The children of [parentGuid] shown in [rows], in order.
List<String> _childGuids(List<BookmarkRow> rows, String parentGuid) => [
  for (final row in rows)
    if (_isChildOf(row, parentGuid)) row.item.guid,
];

/// Moving [moving] behind [afterGuid], or null when that leaves the folder in
/// the order it is in.
BookmarkReorder? _reorderUnlessNoop(
  List<BookmarkRow> rows,
  _Moving moving, {
  required String? afterGuid,
}) {
  final reorder = BookmarkReorder(
    parentGuid: moving.parentGuid,
    guids: moving.guids.toList(),
    afterGuid: afterGuid,
  );
  final reordered = _childGuids(
    applyBookmarkReorder(rows, reorder),
    moving.parentGuid,
  );
  return const ListEquality<String>().equals(
        reordered,
        _childGuids(rows, moving.parentGuid),
      )
      ? null
      : reorder;
}

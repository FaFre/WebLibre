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
import 'package:flutter/foundation.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:synchronized/synchronized.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_item.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_write_result.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/import_bookmark_node.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/utils/bookmark_reorder.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/utils/bookmark_html_utils.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/utils/bookmark_import_isolate.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/utils/bookmark_importer.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/utils/bookmark_json_utils.dart';
import 'package:weblibre/features/sync/domain/repositories/sync.dart';

part 'bookmarks.g.dart';

/// The storage behind [BookmarksRepository]; overridden in tests with an
/// in-memory one.
@Riverpod(keepAlive: true)
GeckoBookmarksService geckoBookmarksService(Ref ref) => GeckoBookmarksService();

@Riverpod(keepAlive: true)
class BookmarksRepository extends _$BookmarksRepository {
  late final GeckoBookmarksService _service = ref.read(
    geckoBookmarksServiceProvider,
  );
  late final _jsonUtils = BookmarkJSONUtils(_service);
  late final _htmlUtils = BookmarkHTMLUtils(_service);

  /// The entries deleted for Undo and not restored or forgotten yet, per
  /// folder, in the order they stood in it. Keeps each one's
  /// [DeletedBookmarkEntry.slot] right while others of the same folder are
  /// deleted or restored, in whatever order the snackbars offer them.
  final _undoable = <String, List<DeletedBookmarkEntry>>{};

  /// Deletes for Undo, restores and reorders one at a time: each reads
  /// positions that another running alongside would shift.
  final _undoLock = Lock();

  /// Saves a bookmark and returns its guid.
  ///
  /// Throws [BookmarkDestinationException], writing nothing, when [parentGuid]
  /// cannot take it (see [checkDestination]).
  Future<String> addBookmark({
    required String parentGuid,
    required Uri url,
    required String title,
    int? position,
  }) async {
    await _ensureDestination(parentGuid);
    final guid = await _service.addItem(parentGuid, url, title, position);
    _notifyChanged();
    return guid;
  }

  /// Saves [entries] into [parentGuid] in order, carrying on past a failure.
  ///
  /// The destination is checked once, up front, and throws
  /// [BookmarkDestinationException] before anything is written.
  Future<BookmarkBatchResult> addBookmarks({
    required String parentGuid,
    required List<({Uri url, String title})> entries,
  }) async {
    await _ensureDestination(parentGuid);

    return await _batch(entries, (entry) async {
      await _service.addItem(parentGuid, entry.url, entry.title, null);
      return _BatchStep.done;
    }, failure: (_) => 'Adding bookmark failed');
  }

  /// Creates a folder and returns its guid.
  ///
  /// Throws [BookmarkDestinationException], writing nothing, when [parentGuid]
  /// cannot take it, or lies in one of [movingFolderGuids] (see
  /// [checkDestination]).
  Future<String> addFolder({
    required String parentGuid,
    required String title,
    int? position,
    Set<String> movingFolderGuids = const {},
  }) async {
    await _ensureDestination(parentGuid, movingFolderGuids: movingFolderGuids);
    final guid = await _service.addFolder(parentGuid, title, position);
    _notifyChanged();
    return guid;
  }

  /// Changes a bookmark. A new [parentGuid] is checked first, and throws
  /// [BookmarkDestinationException] without writing when it cannot take it.
  Future<void> editBookmark({
    required String guid,
    String? title,
    Uri? url,
    String? parentGuid,
    int? position,
  }) async {
    if (parentGuid != null) await _ensureDestination(parentGuid);
    await _service.updateNode(
      guid,
      BookmarkInfo(
        title: title,
        url: url?.toString(),
        parentGuid: parentGuid,
        position: position,
      ),
    );
    _notifyChanged();
  }

  /// Changes a folder. A new [parentGuid] is checked first, and throws
  /// [BookmarkDestinationException] without writing when it cannot take it,
  /// including when it is the folder itself or lies inside it.
  Future<void> editFolder({
    required String guid,
    String? title,
    String? parentGuid,
    int? position,
  }) async {
    if (parentGuid != null) {
      await _ensureDestination(parentGuid, movingFolderGuids: {guid});
    }
    await _service.updateNode(
      guid,
      BookmarkInfo(title: title, parentGuid: parentGuid, position: position),
    );
    _notifyChanged();
  }

  Future<void> delete(String guid) async {
    await _service.deleteNode(guid);
    _notifyChanged();
  }

  /// Moves [items] into [targetParentGuid], carrying on past a failure.
  ///
  /// The destination is checked once, up front, against every folder among
  /// [items], and throws [BookmarkDestinationException] before anything moves.
  /// The list refreshes however far the batch got.
  ///
  /// Where an item is now is read from storage, not taken from [items]: sync
  /// may have moved it while the picker was open. One already in the target
  /// is left where it is (storage would move it to the end) and counted as
  /// unchanged; one that is gone is skipped.
  Future<BookmarkBatchResult> moveMany({
    required Iterable<BookmarkItem> items,
    required String targetParentGuid,
  }) async {
    final list = items.toList();
    await _ensureDestination(
      targetParentGuid,
      movingFolderGuids: {
        for (final item in list)
          if (item is BookmarkFolder) item.guid,
      },
    );

    return await _batch(list, (item) async {
      if (bookmarkRootIds.contains(item.guid)) {
        logger.w('Skipping move of root folder: ${item.guid}');
        return _BatchStep.skipped;
      }
      final current = await _service.getBookmark(item.guid);
      if (current == null) return _BatchStep.skipped;
      if (current.parentGuid == targetParentGuid) return _BatchStep.unchanged;
      await _service.updateNode(
        item.guid,
        BookmarkInfo(parentGuid: targetParentGuid),
      );
      return _BatchStep.done;
    }, failure: (item) => 'Moving ${item.guid} failed');
  }

  /// Puts the items of [reorder] where it says in their folder, carrying on
  /// past a failure. The list refreshes once, however far the batch got.
  ///
  /// They are written in order, each right behind the last one that is in
  /// place: each right behind [BookmarkReorder.afterGuid] would leave them in
  /// reverse.
  ///
  /// Positions are read from storage, not taken from the list: it doesn't
  /// show separators, which hold a position too. An item that is gone or in
  /// another folder by now is skipped, as is one whose sibling to go behind
  /// is. One already in place is not written and counted as unchanged.
  Future<BookmarkBatchResult> reorder(BookmarkReorder reorder) =>
      _undoLock.synchronized(() async {
        final BookmarkReorder(:parentGuid, :guids) = reorder;
        var anchor = reorder.afterGuid;

        Future<int?> positionOf(String guid) async {
          final node = await _service.getBookmark(guid);
          return node?.parentGuid == parentGuid ? node?.position : null;
        }

        return await _batch(guids, (guid) async {
          if (bookmarkRootIds.contains(guid)) {
            logger.w('Skipping reorder of root folder: $guid');
            return _BatchStep.skipped;
          }
          final current = await positionOf(guid);
          if (current == null) return _BatchStep.skipped;

          final int target;
          if (anchor case final anchor?) {
            final before = await positionOf(anchor);
            if (before == null) return _BatchStep.skipped;
            // Storage counts the position once the item is out of the folder:
            // the anchor of an item above it has moved up one by then.
            target = current < before ? before : before + 1;
          } else {
            target = 0;
          }

          if (current != target) {
            await _service.updateNode(guid, BookmarkInfo(position: target));
          }
          anchor = guid;
          return current == target ? _BatchStep.unchanged : _BatchStep.done;
        }, failure: (guid) => 'Reordering $guid failed');
      });

  /// Deletes [guids] and everything under them, carrying on past a failure.
  /// The list refreshes however far the batch got.
  Future<BookmarkBatchResult> deleteMany(Iterable<String> guids) =>
      _batch(guids, (guid) async {
        if (bookmarkRootIds.contains(guid)) {
          logger.w('Skipping delete of root folder: $guid');
          return _BatchStep.skipped;
        }
        return await _service.deleteNode(guid)
            ? _BatchStep.done
            : _BatchStep.skipped;
      }, failure: (guid) => 'Deleting $guid failed');

  /// Runs [write] for each of [items], carrying on past a failure, which is
  /// logged with [failure]. The list refreshes however far it got.
  Future<BookmarkBatchResult> _batch<T>(
    Iterable<T> items,
    Future<_BatchStep> Function(T item) write, {
    required String Function(T item) failure,
  }) async {
    var done = 0;
    var skipped = 0;
    var failed = 0;
    var unchanged = 0;
    try {
      for (final item in items) {
        try {
          switch (await write(item)) {
            case _BatchStep.done:
              done++;
            case _BatchStep.unchanged:
              done++;
              unchanged++;
            case _BatchStep.skipped:
              skipped++;
          }
        } catch (e, s) {
          logger.w(failure(item), error: e, stackTrace: s);
          failed++;
        }
      }
    } finally {
      _notifyChanged();
    }

    return BookmarkBatchResult(
      done: done,
      skipped: skipped,
      failed: failed,
      unchanged: unchanged,
    );
  }

  /// Deletes the bookmark entries [guids] so that the delete can be undone
  /// with [restore].
  ///
  /// Each entry is read right before its own delete, and that read is what
  /// Undo brings back: its folder, title and address as they were then, not
  /// when the batch began, since sync can move or rename a later entry while
  /// the earlier ones are being deleted. Its position is the one it had in
  /// the folder then, after the batch's earlier deletes, which is the frame
  /// the folder's undo records are kept in ([_recordDeleted]).
  ///
  /// Only entries: a folder's subtree can change between being read and being
  /// deleted (sync, an extension), and a child added in between would be
  /// deleted without having been captured. An entry has no subtree, so that
  /// cannot happen to it. Throws [ArgumentError], deleting nothing, when a
  /// guid names anything else.
  ///
  /// With [onlyWithUrl], an entry is deleted only while it still points
  /// there: removing a page's bookmark must not take one whose address sync
  /// changed in the meantime. The entry is read from storage's lookup of that
  /// address. Storage has no conditional delete, nor one that hands back what
  /// it deleted, so between the read and the delete one round trip remains
  /// in which sync can change the entry.
  ///
  /// Carries on past a failed delete. The restore point holds only the
  /// entries whose delete succeeded. Call [forget] once it can no longer be
  /// undone.
  Future<BookmarkEntryRestorePoint> deleteEntriesRestorable(
    Iterable<String> guids, {
    Uri? onlyWithUrl,
  }) => _undoLock.synchronized(() async {
    final unique = guids.toSet();
    // What a guid names never changes kind, so this holds for the reads
    // below. A lookup by address finds nothing but entries, and needs no
    // check.
    if (onlyWithUrl == null) {
      for (final guid in unique) {
        final node = await _service.getBookmark(guid);
        if (node != null && node.type != BookmarkNodeType.item) {
          throw ArgumentError.value(guid, 'guids', 'not a bookmark entry');
        }
      }
    }

    final deleted = <DeletedBookmarkEntry>[];
    var failed = 0;
    // Each folder's children as last read, kept up to date with this
    // batch's own deletes ([_cachedSiblingBefore]).
    final siblings = <String, List<String>>{};
    try {
      for (final guid in unique) {
        // Gone already, or pointing elsewhere now: null.
        Future<DeletedBookmarkEntry?> read() async {
          final node = onlyWithUrl == null
              ? await _service.getBookmark(guid)
              : (await _service.getBookmarksWithUrl(
                  onlyWithUrl,
                )).firstWhereOrNull((node) => node.guid == guid);
          return node == null ? null : _deletedEntry(node);
        }

        try {
          var entry = await read();
          if (entry == null) continue;
          var after = _cachedSiblingBefore(entry, siblings);
          // The folder as last read can agree with the entry's position and
          // still be out of date: sync can reorder the siblings before it
          // without moving it. The sibling it names is read, and kept only
          // while it is still right before the entry; otherwise the folder
          // is read again. Each read is a round trip, after which the entry
          // is read again (below).
          if (after case (guid: final before?)) {
            if (await _isRightBefore(before, entry)) {
              final again = await read();
              if (again == null) continue;
              if (again.parentGuid != entry.parentGuid ||
                  again.position != entry.position) {
                after = null;
              }
              entry = again;
            } else {
              siblings.remove(entry.parentGuid);
              after = null;
            }
          }
          // A folder read is a round trip, in which sync can change the
          // entry, whether the read succeeds or not: it is read again after
          // it, so its read stays the last before its delete, the address
          // check included, and Undo brings back what was deleted (by slot
          // when the folder could not be read).
          if (after == null) {
            await _readSiblings(entry.parentGuid, siblings);
            entry = await read();
            if (entry == null) continue;
            after = _cachedSiblingBefore(entry, siblings);
          }
          entry.after = after;
          if (await _service.deleteNode(guid)) {
            deleted.add(entry);
            _recordDeleted(entry);
            siblings[entry.parentGuid]?.remove(guid);
          }
        } catch (e, s) {
          logger.w('Deleting $guid failed', error: e, stackTrace: s);
          failed++;
        }
      }
    } finally {
      _notifyChanged();
    }

    return BookmarkEntryRestorePoint(entries: deleted, failed: failed);
  });

  /// What Undo of deleting the entry [node] brings back; null for a node
  /// that lacks what it takes.
  static DeletedBookmarkEntry? _deletedEntry(BookmarkNode node) {
    final BookmarkNode(:url, :parentGuid, :position) = node;
    if (url == null || parentGuid == null || position == null) return null;
    return DeletedBookmarkEntry(
      originalGuid: node.guid,
      parentGuid: parentGuid,
      position: position,
      url: url,
      title: node.title ?? url,
    );
  }

  /// The sibling right before [entry] in its folder, about to be deleted
  /// ([DeletedBookmarkEntry.after]), from [siblings], the folder's children
  /// as last read ([_readSiblings]). Null when they are not there, or do not
  /// agree with the position just read for [entry].
  static ({String? guid})? _cachedSiblingBefore(
    DeletedBookmarkEntry entry,
    Map<String, List<String>> siblings,
  ) {
    final children = siblings[entry.parentGuid];
    if (children == null ||
        entry.position >= children.length ||
        children[entry.position] != entry.originalGuid) {
      return null;
    }
    return (guid: entry.position == 0 ? null : children[entry.position - 1]);
  }

  /// Whether bookmark [guid] is right before [entry] in its folder now, as
  /// read just now: false too when that read fails, and the folder is read
  /// instead.
  Future<bool> _isRightBefore(String guid, DeletedBookmarkEntry entry) async {
    try {
      final node = await _service.getBookmark(guid);
      return node != null &&
          node.parentGuid == entry.parentGuid &&
          node.position == entry.position - 1;
    } catch (e, s) {
      logger.w('Reading bookmark $guid failed', error: e, stackTrace: s);
      return false;
    }
  }

  /// Reads the children of folder [parentGuid] into [siblings]; drops what
  /// they held of it when that fails.
  Future<void> _readSiblings(
    String parentGuid,
    Map<String, List<String>> siblings,
  ) async {
    try {
      final folder = await _service.getTree(parentGuid);
      siblings[parentGuid] = [
        for (final child in folder?.children ?? const <BookmarkNode>[])
          child.guid,
      ];
    } catch (e, s) {
      logger.w(
        'Reading the children of $parentGuid failed',
        error: e,
        stackTrace: s,
      );
      siblings.remove(parentGuid);
    }
  }

  /// Takes [entry], deleted a moment ago, into its folder's undo records.
  ///
  /// Its position was read right before its delete, in the folder as it was
  /// then, which is the frame the slots waiting there are kept in: an entry
  /// waiting in the gap before that position stands before it, and every
  /// entry waiting after it has one sibling fewer before it now. One that
  /// went back behind [entry] goes behind the sibling [entry] went behind,
  /// after [entry].
  void _recordDeleted(DeletedBookmarkEntry entry) {
    final waiting = _undoable[entry.parentGuid] ?? const [];
    final merged = <DeletedBookmarkEntry>[];
    var placed = false;
    for (final other in waiting) {
      if (other.after case (
        guid: final guid?,
      ) when guid == entry.originalGuid) {
        other.after = entry.after;
      }
      if (!placed && other.slot > entry.position) {
        merged.add(entry..slot = entry.position);
        placed = true;
      }
      if (placed) other.slot--;
      merged.add(other);
    }
    if (!placed) merged.add(entry..slot = entry.position);
    _undoable[entry.parentGuid] = merged;
  }

  /// Marks [restored] as back in [parentGuid] at their slots: every entry
  /// waiting there has one more sibling before it for each of them it
  /// passes. [restored] must have been put back in the records' order.
  void _recordRestored(
    String parentGuid,
    Set<DeletedBookmarkEntry> restored, {
    required bool inPlace,
  }) {
    final waiting = _undoable[parentGuid];
    if (waiting == null || restored.isEmpty) return;

    final kept = <DeletedBookmarkEntry>[];
    var addedBefore = 0;
    for (final entry in waiting) {
      if (restored.contains(entry)) {
        if (inPlace) addedBefore++;
      } else {
        kept.add(entry..slot += addedBefore);
      }
    }

    if (kept.isEmpty) {
      _undoable.remove(parentGuid);
    } else {
      _undoable[parentGuid] = kept;
    }
  }

  /// Drops what [point] has not restored from the undo records, once it can
  /// no longer be undone. The records only place entries, so dropping one
  /// moves none of the others.
  void forget(BookmarkEntryRestorePoint point) => _forgetEntries(point.entries);

  /// How many deleted entries the undo records still hold, for tests.
  @visibleForTesting
  int get undoableEntryCount =>
      _undoable.values.fold(0, (count, waiting) => count + waiting.length);

  void _forgetEntries(List<DeletedBookmarkEntry> entries) {
    for (final MapEntry(key: parentGuid, value: group) in groupBy(
      entries,
      (entry) => entry.parentGuid,
    ).entries) {
      final waiting = _undoable[parentGuid];
      if (waiting == null) continue;
      final dropped = Set<DeletedBookmarkEntry>.identity()..addAll(group);
      waiting.removeWhere(dropped.contains);
      if (waiting.isEmpty) _undoable.remove(parentGuid);
    }
  }

  /// Adds back what [point] has not restored yet. Safe to call again after a
  /// partial restore: it resumes where it stopped.
  ///
  /// Each entry goes back right behind the sibling it was deleted behind
  /// ([DeletedBookmarkEntry.after]), else at [DeletedBookmarkEntry.slot]. The
  /// undo records keep both up to date as other entries of its folder are
  /// deleted or restored here: deleting B and then D from `[A, B, C, D]`
  /// separately and undoing B first still ends in `[A, B, C, D]`, and a
  /// sibling sync adds elsewhere meanwhile (`X` in front) leaves B behind A.
  /// The slot alone holds only while the siblings nobody deleted are where
  /// they were. A folder stops at its first
  /// failure and keeps the rest pending for Retry; other folders carry on.
  /// Entries whose folder is gone are appended to Mobile, in their original
  /// order.
  ///
  /// The entries come back with new guids and a new `dateAdded`. Nothing
  /// stored refers to an entry (the module pin and the last-filed folder are
  /// folders), so nothing needs remapping.
  Future<void> restore(
    BookmarkEntryRestorePoint point,
  ) => _undoLock.synchronized(() async {
    final pending = point.entries.where((entry) => !entry.isRestored);
    final byParent = groupBy(pending, (entry) => entry.parentGuid);

    try {
      for (final MapEntry(key: parentGuid, value: group) in byParent.entries) {
        // The records' order, which [_recordRestored] needs. Positions
        // can't give it: each was read in the folder as it was right
        // before that entry's own delete.
        final recorded = _undoable[parentGuid] ?? const [];
        final rank = Map<DeletedBookmarkEntry, int>.identity();
        for (final (index, entry) in recorded.indexed) {
          rank[entry] = index;
        }
        group.sortBy<num>((entry) => rank[entry] ?? recorded.length);

        // The folder's children now, kept up to date with what goes
        // back: each entry goes right behind the sibling it was deleted
        // behind ([DeletedBookmarkEntry.after]), wherever sync has moved
        // it since. Null for a folder that is gone.
        final List<String>? children;
        try {
          final folder = await _service.getTree(parentGuid);
          children = folder == null || folder.type != BookmarkNodeType.folder
              ? null
              : [
                  for (final child in folder.children ?? const <BookmarkNode>[])
                    child.guid,
                ];
        } catch (e, s) {
          logger.w(
            'Restore: reading $parentGuid failed',
            error: e,
            stackTrace: s,
          );
          continue;
        }
        final parentExists = children != null;

        final restored = Set<DeletedBookmarkEntry>.identity();
        try {
          for (final entry in group) {
            // By slot when its sibling is gone: each one back before it
            // is a sibling more in front of it; the records catch up
            // once, after the folder is done.
            final behind = children == null
                ? null
                : switch (entry.after) {
                    (guid: null) => 0,
                    (:final String guid) when children.contains(guid) =>
                      children.indexOf(guid) + 1,
                    _ => null,
                  };
            final position = parentExists
                ? behind ?? entry.slot + restored.length
                : null;
            final restoredGuid = await _service.addItemWithUrlString(
              parentExists ? parentGuid : BookmarkRoot.mobile.id,
              entry.url,
              entry.title,
              position,
            );
            entry.restoredGuid = restoredGuid;
            entry.relocated = !parentExists;
            restored.add(entry);
            if (children != null && position != null) {
              children.insert(position.clamp(0, children.length), restoredGuid);
              // What waits behind the same sibling after it in the
              // records goes back behind it now.
              if (behind != null) {
                for (final other in recorded.skip(
                  (rank[entry] ?? recorded.length) + 1,
                )) {
                  if (!other.isRestored && other.after == entry.after) {
                    other.after = (guid: restoredGuid);
                  }
                }
              }
            }
          }
        } catch (e, s) {
          logger.w(
            'Restoring into $parentGuid failed',
            error: e,
            stackTrace: s,
          );
        } finally {
          _recordRestored(parentGuid, restored, inPlace: parentExists);
        }
      }
    } finally {
      _notifyChanged();
    }
  });

  /// Moves everything [folder] holds up into its parent and leaves the folder
  /// in place, empty or not.
  ///
  /// The folder is not deleted here: a delete takes its whole subtree, and a
  /// child that sync adds between reading the children and deleting would go
  /// with it, which is the opposite of what this is for. Deleting the folder is
  /// a separate request, with the usual confirmation: storage cannot delete a
  /// folder only while it is empty, so even an empty-looking folder could take
  /// a child sync added a moment earlier.
  ///
  /// Null when the folder no longer exists.
  Future<BookmarkBatchResult?> moveContentsUp({
    required BookmarkFolder folder,
  }) async {
    if (bookmarkRootIds.contains(folder.guid)) {
      logger.w('Cannot move contents out of root folder: ${folder.guid}');
      return BookmarkBatchResult(done: 0, skipped: 0, failed: 0);
    }

    // The children and the parent are both read from storage rather than
    // taken from [folder], which may be the filtered or stale copy the list
    // happens to show: sync may have moved the folder since.
    final node = await _service.getTree(folder.guid);
    if (node == null || node.type != BookmarkNodeType.folder) return null;
    final parentGuid = node.parentGuid;
    if (parentGuid == null) return null;
    final children = node.children ?? const <BookmarkNode>[];

    return await _batch(children, (child) async {
      await _service.updateNode(
        child.guid,
        BookmarkInfo(parentGuid: parentGuid),
      );
      return _BatchStep.done;
    }, failure: (child) => 'Moving ${child.guid} up failed');
  }

  /// The bookmark entries [guids] as they are now, in that order. Guids that
  /// are gone, or that are not entries, are left out.
  Future<List<BookmarkEntry>> getEntries(Iterable<String> guids) async {
    final entries = <BookmarkEntry>[];
    for (final guid in guids) {
      final node = await _service.getBookmark(guid);
      if (node == null) continue;
      final item = BookmarkItem.parseRecursive(node);
      if (item is BookmarkEntry) entries.add(item);
    }
    return entries;
  }

  /// The folders from the invisible root down to [guid], [guid] included, or
  /// null when [guid] is not a folder or it or an ancestor no longer exists,
  /// or when the parents lead round in a cycle, which damaged storage could
  /// hold. However deep the folders go: an import can nest them past any
  /// depth limit, and such a folder is still there to save into.
  ///
  /// One lookup per level, none of which returns children. Places still reads
  /// and sorts each folder's whole subtree to answer it, so a path through a
  /// large imported folder is not cheap. The built-in roots are answered
  /// without a lookup: they always exist, and their parent is fixed.
  Future<List<BookmarkFolder>?> getFolderPath(String guid) async {
    final path = <BookmarkFolder>[];
    final visited = <String>{};
    String? current = guid;

    while (current != null) {
      if (!visited.add(current)) {
        logger.w('Bookmark folder path of $guid runs in a cycle');
        return null;
      }

      final folder = await getFolderWithoutChildren(current);
      if (folder == null) return null;

      path.add(folder);
      current = folder.parentGuid;
    }

    return path.reversed.toList();
  }

  /// The folder [guid] without its children, or null when it is not a folder
  /// or gone. One lookup; the built-in roots need none.
  Future<BookmarkFolder?> getFolderWithoutChildren(String guid) async {
    final root = BookmarkRoot.fromId(guid);
    if (root != null) {
      return BookmarkFolder(
        guid: guid,
        parentGuid: root == BookmarkRoot.root ? null : BookmarkRoot.root.id,
        // Never shown: a root's name is translated where it is displayed.
        title: '',
        position: null,
        dateAdded: 0,
        children: null,
      );
    }

    // A lookup by guid returns no children.
    final node = await _service.getBookmark(guid);
    if (node == null || node.type != BookmarkNodeType.folder) return null;
    return BookmarkItem.parseRecursive(node) as BookmarkFolder?;
  }

  /// Whether [targetGuid] can take what is being written into it.
  ///
  /// [movingFolderGuids] are the folders being moved: the target may be none
  /// of them, and lie inside none of them.
  Future<BookmarkDestinationCheck> checkDestination(
    String targetGuid, {
    Set<String> movingFolderGuids = const {},
  }) async {
    if (targetGuid == BookmarkRoot.root.id) {
      return BookmarkDestinationCheck.structuralRoot;
    }

    final path = await getFolderPath(targetGuid);
    if (path == null) return BookmarkDestinationCheck.missing;

    if (path.any((folder) => movingFolderGuids.contains(folder.guid))) {
      return BookmarkDestinationCheck.insideMovedFolder;
    }

    return BookmarkDestinationCheck.ok;
  }

  Future<void> _ensureDestination(
    String targetGuid, {
    Set<String> movingFolderGuids = const {},
  }) async {
    final check = await checkDestination(
      targetGuid,
      movingFolderGuids: movingFolderGuids,
    );
    if (check != BookmarkDestinationCheck.ok) {
      throw BookmarkDestinationException(check, targetGuid);
    }
  }

  /// Loads a single folder and its direct children.
  ///
  /// This is the load the bookmark UI is built on: the cost is proportional to
  /// the folder being shown, not to the size of the library. Reach for
  /// [getFolderTree] only when an operation genuinely needs descendants.
  Future<BookmarkFolder?> getFolder(String guid) async {
    final node = await _service.getTree(guid);
    if (node == null || node.type != BookmarkNodeType.folder) return null;
    return BookmarkItem.parseRecursive(node) as BookmarkFolder?;
  }

  /// Loads a folder with every descendant.
  ///
  /// Only for operations that need the whole subtree — export, flatten, "open
  /// all in folder". Never for rendering a list.
  Future<BookmarkFolder?> getFolderTree(String guid) async {
    final node = await _service.getTree(guid, recursive: true);
    if (node == null || node.type != BookmarkNodeType.folder) return null;
    return BookmarkItem.parseRecursive(node) as BookmarkFolder?;
  }

  /// Number of bookmark items inside the trees rooted at [guids].
  ///
  /// Counted in storage, so this stays cheap on a large library.
  Future<int> countBookmarksInTrees(Iterable<String> guids) {
    if (guids.isEmpty) return Future.value(0);
    return _service.countBookmarksInTrees(guids.toList());
  }

  /// Every bookmark entry pointing at [url], as the one lookup by address
  /// returns them: re-reading them by guid afterwards could return one whose
  /// address sync changed in between.
  Future<List<BookmarkEntry>> entriesWithUrl(Uri url) async {
    final nodes = await _service.getBookmarksWithUrl(url);
    return nodes
        .map(BookmarkItem.parseRecursive)
        .whereType<BookmarkEntry>()
        .toList();
  }

  /// Guids of every bookmark entry pointing at [url].
  ///
  /// Answers "is this page bookmarked?" through a storage lookup instead of
  /// scanning an in-memory tree.
  Future<List<String>> bookmarkGuidsForUrl(Uri url) async {
    final nodes = await _service.getBookmarksWithUrl(url);
    return nodes.map((node) => node.guid).toList();
  }

  /// Saved pages whose title or address matches [query], at most [limit],
  /// in storage's own ranking.
  ///
  /// Folders never match: storage search only looks at bookmark entries.
  Future<List<BookmarkEntry>> searchEntries(
    String query, {
    int limit = 10,
  }) async {
    final results = await _service.searchBookmarks(query, limit: limit);
    return results
        .map(BookmarkItem.parseRecursive)
        .whereType<BookmarkEntry>()
        .toList();
  }

  // Erasing and importing write many items one by one, so a failure part way
  // has still changed storage: the list refreshes whatever happened.

  Future<void> eraseEverything(BookmarkRoot root) async {
    try {
      await _service.eraseEverything(root);
    } finally {
      _notifyChanged();
    }
  }

  Future<int> importFromJSON(String jsonString, {bool replace = false}) async {
    try {
      return await _jsonUtils.importFromJSON(jsonString, replace: replace);
    } finally {
      _notifyChanged();
    }
  }

  Future<int> importFromHTML(String htmlString, {bool replace = false}) async {
    try {
      return await _htmlUtils.importFromHTML(htmlString, replace: replace);
    } finally {
      _notifyChanged();
    }
  }

  /// Imports the bookmark file at [path], parsing it in a background isolate.
  ///
  /// Preferred over [importFromHTML]/[importFromJSON] for user-initiated
  /// imports: neither the raw file nor the intermediate parse tree ever touches
  /// the UI isolate.
  Future<int> importFromFile({
    required String path,
    required BookmarkImportFormat format,
    bool replace = false,
    void Function(BookmarkImportProgress)? onProgress,
  }) async {
    onProgress?.call(
      const BookmarkImportProgress(phase: BookmarkImportPhase.parsing),
    );

    final tree = await parseBookmarkFile(
      path: path,
      format: format,
      // Replacing the library is the only case where a file's own root folders
      // should take over the corresponding Places roots.
      preserveRootFolders: replace,
    );

    try {
      return await BookmarkTreeImporter(
        _service,
      ).import(tree, replace: replace, onProgress: onProgress);
    } finally {
      _notifyChanged();
    }
  }

  Future<Map<String, dynamic>?> exportToJson({
    required BookmarkRoot root,
  }) async {
    return await _jsonUtils.exportToJson(root: root);
  }

  Future<String> exportToHTML({required BookmarkRoot root}) async {
    return await _htmlUtils.exportToHTML(root: root);
  }

  /// A revision that advances whenever bookmarks change.
  ///
  /// The repository deliberately holds no bookmark data. It used to build the
  /// entire tree recursively from [BookmarkRoot.root], which meant every
  /// consumer paid for the whole library — the reason opening bookmarks after
  /// a large import or sync could bring the app down. Data now comes from the
  /// folder-scoped providers, which watch this value to know when to reload.
  ///
  /// Writes made through this repository advance it themselves. Those made
  /// elsewhere reach it as signals: WebExtension writes (Floccus) from the
  /// service, and completed syncs (FxA) from the sync state service.
  @override
  int build() {
    final subscriptions = [
      _service.externalChanges.listen((_) => _notifyChanged()),
      ref
          .read(geckoSyncStateServiceProvider)
          .syncCompletedEvents
          .listen((_) => _notifyChanged()),
    ];
    ref.onDispose(() {
      for (final subscription in subscriptions) {
        unawaited(subscription.cancel());
      }
    });

    return 0;
  }

  /// Signals that stored bookmarks changed, prompting dependents to reload.
  void _notifyChanged() => state++;
}

/// What one item of a batch write came to ([BookmarksRepository._batch]).
enum _BatchStep {
  /// Written.
  done,

  /// Already where the batch meant it to be: nothing written.
  unchanged,

  /// Refused or gone.
  skipped,
}

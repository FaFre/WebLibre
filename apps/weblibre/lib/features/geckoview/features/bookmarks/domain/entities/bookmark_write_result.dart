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

/// Whether a folder can take the bookmarks or folders being written into it.
///
/// Checked when the folder picker confirms, and again by every repository
/// write that takes a destination: sync or an extension can delete or move a
/// folder between the two.
enum BookmarkDestinationCheck {
  ok,

  /// The folder, or one of its ancestors, no longer exists.
  missing,

  /// The invisible root above the built-in folders, which takes no children
  /// of its own.
  structuralRoot,

  /// The folder is one of the folders being moved, or lies inside one: a
  /// folder cannot be moved into itself.
  insideMovedFolder,
}

/// Thrown by a repository write whose destination failed
/// [BookmarkDestinationCheck]. Nothing was written.
class BookmarkDestinationException implements Exception {
  final BookmarkDestinationCheck check;
  final String targetGuid;

  BookmarkDestinationException(this.check, this.targetGuid);

  @override
  String toString() =>
      'BookmarkDestinationException(${check.name}, $targetGuid)';
}

/// How a write over several bookmarks went.
///
/// A batch carries on past a failure, so the list can refresh and the message
/// can say how much happened rather than nothing or everything.
class BookmarkBatchResult with FastEquatable {
  /// Items now where the batch meant them to be, including those that already
  /// were.
  final int done;

  /// Items the batch refused or found gone: built-in roots, or a move or
  /// delete of something already deleted.
  final int skipped;

  /// Items whose write threw.
  final int failed;

  /// How many of [done] were already where the batch meant them to be, so
  /// nothing was written for them.
  final int unchanged;

  BookmarkBatchResult({
    required this.done,
    required this.skipped,
    required this.failed,
    this.unchanged = 0,
  });

  int get total => done + skipped + failed;

  bool get isComplete => done == total;

  /// How many items the batch actually wrote.
  int get changed => done - unchanged;

  @override
  List<Object?> get hashParameters => [done, skipped, failed, unchanged];
}

/// One bookmark entry [BookmarksRepository.deleteEntriesRestorable] deleted,
/// as it was right before its delete.
class DeletedBookmarkEntry {
  final String originalGuid;
  final String parentGuid;

  /// Its index among its siblings right before its delete.
  final int position;

  /// The index it goes back to among the siblings there are now. The
  /// repository keeps it up to date while other entries of its folder are
  /// deleted or restored for Undo.
  int slot;

  /// The sibling it goes back right behind: the one before it in the
  /// folder right before its delete, `(guid: null)` for the folder's start.
  /// Kept up to date as [slot] is, and preferred to it: a sibling sync adds
  /// or removes elsewhere in the folder shifts [slot], not this. Null when
  /// it is not known (the folder could not be read), or that sibling went
  /// in a way the records did not see; [slot] places it then.
  ({String? guid})? after;

  /// The address exactly as storage had it. Not a [Uri]: parsing re-encodes
  /// some characters, and Undo would then save a different address.
  final String url;
  final String title;

  /// Set once it has been added back: its new guid, since storage never
  /// reuses one.
  String? restoredGuid;

  /// Whether it went back to Mobile because its folder was gone.
  bool relocated = false;

  DeletedBookmarkEntry({
    required this.originalGuid,
    required this.parentGuid,
    required this.position,
    required this.url,
    required this.title,
  }) : slot = position;

  bool get isRestored => restoredGuid != null;
}

/// What an entry delete needs to be undone, and how far undoing it got.
///
/// Mutable on purpose: a restore marks each entry the moment it is back, so a
/// retry after a partial restore resumes where it stopped instead of adding
/// anything twice.
class BookmarkEntryRestorePoint {
  /// The entries whose delete succeeded. One that was already gone, or whose
  /// delete failed, is not here: there is nothing of it to bring back.
  final List<DeletedBookmarkEntry> entries;

  /// How many deletes threw.
  final int failed;

  BookmarkEntryRestorePoint({required this.entries, required this.failed});

  int get count => entries.length;

  int get restoredCount => entries.where((entry) => entry.isRestored).length;

  int get relocatedCount => entries.where((entry) => entry.relocated).length;

  bool get isFullyRestored => restoredCount == count;
}

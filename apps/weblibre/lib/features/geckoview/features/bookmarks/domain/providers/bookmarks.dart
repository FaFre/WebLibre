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
import 'package:flutter/services.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_item.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/repositories/bookmarks.dart';

part 'bookmarks.g.dart';

/// Whether a root folder holds anything worth showing.
///
/// Roots always contain each other, so a root that only contains other roots
/// counts as empty.
bool _hasVisibleContent(BookmarkFolder? folder) {
  final children = folder?.children;
  if (children == null) return false;
  return children.any((child) => !bookmarkRootIds.contains(child.guid));
}

/// Storage interrupts a read when another starts, and the search screen's
/// address completion searches bookmarks on the same keystroke, so a search
/// is worth running again at once when that is all that went wrong. Any other
/// failure is reported rather than retried.
Duration? _retryInterruptedSearch(int retryCount, Object error) =>
    error is PlatformException &&
        error.code == 'OperationInterrupted' &&
        retryCount < 5
    ? const Duration(milliseconds: 50)
    : null;

/// Saved pages matching [query], at most [limit], in storage's ranking.
///
/// One provider per query, so each screen searching bookmarks keeps its own
/// and nothing is shared between them. A search that finishes after the user
/// typed on lands in a provider nobody watches any more, so a slow early
/// query can never overwrite the results of a later one. Reruns whenever
/// bookmarks change, sync and extension writes included.
@Riverpod(retry: _retryInterruptedSearch)
Future<List<BookmarkEntry>> bookmarkSearch(
  Ref ref,
  String query, {
  int limit = 10,
}) {
  ref.watch(bookmarksRepositoryProvider);
  if (query.isEmpty) return Future.value(const []);
  return ref
      .read(bookmarksRepositoryProvider.notifier)
      .searchEntries(query, limit: limit);
}

/// A single folder with its direct children.
///
/// The load is scoped to one folder, so its cost tracks the folder being shown
/// rather than the size of the library. Rebuilds whenever the repository
/// reports a change.
@Riverpod()
Future<BookmarkFolder?> bookmarkFolder(Ref ref, String guid) {
  ref.watch(bookmarksRepositoryProvider);
  return ref.read(bookmarksRepositoryProvider.notifier).getFolder(guid);
}

/// The folders from the invisible root down to [guid], [guid] included, or
/// null once [guid] or an ancestor no longer exists.
///
/// For breadcrumbs and paths: one lookup per level, no children. Reloads with
/// every change, so a folder that sync moves or deletes shows up here.
@Riverpod()
Future<List<BookmarkFolder>?> bookmarkFolderPath(Ref ref, String guid) {
  ref.watch(bookmarksRepositoryProvider);
  return ref.read(bookmarksRepositoryProvider.notifier).getFolderPath(guid);
}

/// The folder shown by the bookmark list, with the roots the user asked to
/// hide already removed.
///
/// Emptiness can only be judged by looking inside each root, but the root level
/// has a fixed handful of children, so the extra loads are bounded and shallow.
@Riverpod()
Future<BookmarkFolder?> bookmarkListFolder(
  Ref ref,
  String entryGuid, {
  bool hideEmptyRoots = false,
}) async {
  final folder = await ref.watch(bookmarkFolderProvider(entryGuid).future);

  if (folder == null ||
      !hideEmptyRoots ||
      entryGuid != BookmarkRoot.root.id ||
      folder.children == null) {
    return folder;
  }

  final visible = <BookmarkItem>[];
  for (final child in folder.children!) {
    if (child is! BookmarkFolder || child.guid == BookmarkRoot.mobile.id) {
      visible.add(child);
      continue;
    }

    final loaded = await ref.watch(bookmarkFolderProvider(child.guid).future);
    if (_hasVisibleContent(loaded)) {
      visible.add(child);
    }
  }

  return folder.copyWith.children(visible);
}

/// Guids of the bookmarks pointing at [url], or an empty list when there are
/// none.
///
/// Backed by a storage lookup, so "is this page bookmarked?" costs the same
/// whether the user has ten bookmarks or fifty thousand.
@Riverpod()
Future<List<String>> bookmarkGuidsForUrl(Ref ref, Uri? url) async {
  if (url == null) return const [];

  ref.watch(bookmarksRepositoryProvider);
  return await ref
      .read(bookmarksRepositoryProvider.notifier)
      .bookmarkGuidsForUrl(url);
}

/// Number of bookmarks inside the trees rooted at [guids].
///
/// Used to tell the user how much a destructive action will affect.
@Riverpod()
Future<int> bookmarkCountInTrees(Ref ref, List<String> guids) {
  ref.watch(bookmarksRepositoryProvider);
  return ref
      .read(bookmarksRepositoryProvider.notifier)
      .countBookmarksInTrees(guids);
}

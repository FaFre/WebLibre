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
import 'package:riverpod/misc.dart' show Override;
import 'package:weblibre/features/geckoview/features/bookmarks/domain/repositories/bookmarks.dart';
import 'package:weblibre/features/sync/domain/repositories/sync.dart';

/// An in-memory Places store behind [GeckoBookmarksService], for repository
/// and widget tests.
///
/// It keeps what the code under test relies on: positions are indexes among
/// siblings and close up after a delete, an insert at a position shifts the
/// siblings after it (and clamps past the end), the top level takes no items,
/// and the built-in roots cannot be deleted. Failures and races are injected
/// through the hooks.
class FakeBookmarksService implements GeckoBookmarksService {
  final _nodes = <String, _Node>{};
  final _externalChanges = StreamController<void>.broadcast();
  var _nextGuid = 0;

  /// Guids whose delete throws.
  final failDeleteOf = <String>{};

  /// Guids whose update throws.
  final failUpdateOf = <String>{};

  /// Throws for an `addItem` it returns true for.
  bool Function(String parentGuid, Uri url)? failAddItem;

  /// Guids whose `getBookmark` throws.
  final failGetBookmarkOf = <String>{};

  /// Guids whose `getTree` throws.
  final failGetTreeOf = <String>{};

  /// Awaited by every `getBookmark` while set, for reads that are still
  /// running when the user acts.
  Future<void>? holdGetBookmark;

  /// How many searches still throw `OperationInterrupted`, as storage does
  /// when another read starts.
  int interruptSearches = 0;

  /// Every search throws while set.
  bool failSearches = false;

  /// Awaited by every search while set, for a query still loading.
  Future<void>? holdSearches;

  /// The stored address of [guid], exactly as kept.
  String? urlOf(String guid) => _nodes[guid]?.url;

  /// Changes an address as sync or an extension would.
  void seedUrl(String guid, String url) => _nodes[guid]!.url = url;

  /// Runs before every `updateNode`, for writes that race with a batch.
  void Function(String guid)? beforeUpdate;

  /// Runs before every `deleteNode`, for writes that race with a batch.
  void Function(String guid)? beforeDelete;

  /// Runs before every `getTree`, for writes that race with a folder read.
  void Function(String guid)? beforeGetTree;

  /// Answers `insertTree`, for import tests.
  Future<BookmarkInsertTreeResult> Function(
    String parentGuid,
    List<BookmarkImportNode> children,
  )?
  onInsertTree;

  FakeBookmarksService() {
    _nodes[BookmarkRoot.root.id] = _Node.folder(BookmarkRoot.root.id, null, '');
    for (final root in [
      BookmarkRoot.menu,
      BookmarkRoot.toolbar,
      BookmarkRoot.unfiled,
      BookmarkRoot.mobile,
    ]) {
      _nodes[root.id] = _Node.folder(root.id, BookmarkRoot.root.id, root.name);
      _nodes[BookmarkRoot.root.id]!.children.add(root.id);
    }
  }

  /// Tells listeners a WebExtension changed bookmarks.
  void emitExternalChange() => _externalChanges.add(null);

  /// The titles of [guid]'s children, in order.
  List<String> childTitles(String guid) => [
    for (final child in _nodes[guid]!.children) _nodes[child]!.title,
  ];

  /// The guids of [guid]'s children, in order.
  List<String> childGuids(String guid) => [..._nodes[guid]!.children];

  bool exists(String guid) => _nodes.containsKey(guid);

  /// Adds without going through the service API, as sync or an extension
  /// would: no checks, nothing notified.
  String seedFolder(String parentGuid, String title) =>
      _insert(_Node.folder(_newGuid(), parentGuid, title), parentGuid, null);

  String seedItem(String parentGuid, String title, {String? url}) => _insert(
    _Node.item(_newGuid(), parentGuid, title, url ?? 'https://$title.test/'),
    parentGuid,
    null,
  );

  /// Moves or deletes as sync or an extension would.
  void seedMove(String guid, String parentGuid) =>
      _move(guid, parentGuid, null);
  void seedDelete(String guid) => _delete(guid);

  String _newGuid() => 'guid${(_nextGuid++).toString().padLeft(8, '0')}';

  String _insert(_Node node, String parentGuid, int? position) {
    final siblings = _nodes[parentGuid]!.children;
    final index = position == null
        ? siblings.length
        : position.clamp(0, siblings.length);
    _nodes[node.guid] = node;
    siblings.insert(index, node.guid);
    return node.guid;
  }

  void _move(String guid, String parentGuid, int? position) {
    final node = _nodes[guid]!;
    _nodes[node.parentGuid!]!.children.remove(guid);
    node.parentGuid = parentGuid;
    final siblings = _nodes[parentGuid]!.children;
    final index = position == null
        ? siblings.length
        : position.clamp(0, siblings.length);
    siblings.insert(index, guid);
  }

  void _delete(String guid) {
    final node = _nodes.remove(guid)!;
    _nodes[node.parentGuid]?.children.remove(guid);
    for (final child in [...node.children]) {
      _delete(child);
    }
  }

  void _requireFolder(String guid) {
    final node = _nodes[guid];
    if (node == null || node.type != BookmarkNodeType.folder) {
      throw StateError('No folder $guid');
    }
    if (guid == BookmarkRoot.root.id) {
      throw StateError('The top level takes no items');
    }
  }

  BookmarkNode _toNode(_Node node, {required int depth}) {
    final parent = node.parentGuid;
    return BookmarkNode(
      type: node.type,
      guid: node.guid,
      parentGuid: parent,
      position: parent == null
          ? null
          : _nodes[parent]!.children.indexOf(node.guid),
      // As Places does: an empty title reads back as none.
      title: node.title.isEmpty ? null : node.title,
      url: node.url,
      dateAdded: 0,
      lastModified: 0,
      children: node.type != BookmarkNodeType.folder || depth == 0
          ? null
          : [
              for (final child in node.children)
                _toNode(_nodes[child]!, depth: depth - 1),
            ],
    );
  }

  @override
  Stream<void> get externalChanges => _externalChanges.stream;

  @override
  Future<BookmarkNode?> getTree(String guid, {bool recursive = false}) async {
    beforeGetTree?.call(guid);
    if (failGetTreeOf.contains(guid)) throw StateError('read failed');
    final node = _nodes[guid];
    return node == null ? null : _toNode(node, depth: recursive ? 1 << 20 : 1);
  }

  @override
  Future<BookmarkNode?> getBookmark(String guid) async {
    if (holdGetBookmark case final hold?) await hold;
    if (failGetBookmarkOf.contains(guid)) throw StateError('read failed');
    final node = _nodes[guid];
    return node == null ? null : _toNode(node, depth: 0);
  }

  @override
  Future<List<BookmarkNode>> getBookmarksWithUrl(Uri url) async => [
    for (final node in _nodes.values)
      if (node.url == url.toString()) _toNode(node, depth: 0),
  ];

  @override
  Future<List<BookmarkNode>> searchBookmarks(
    String query, {
    int limit = 10,
  }) async {
    if (holdSearches case final hold?) await hold;
    if (interruptSearches > 0) {
      interruptSearches--;
      throw PlatformException(code: 'OperationInterrupted');
    }
    if (failSearches) throw StateError('search failed');
    final lower = query.toLowerCase();
    return [
      for (final node in _nodes.values)
        if (node.type == BookmarkNodeType.item &&
            (node.title.toLowerCase().contains(lower) ||
                node.url!.toLowerCase().contains(lower)))
          _toNode(node, depth: 0),
    ].take(limit).toList();
  }

  @override
  Future<String> addItem(
    String parentGuid,
    Uri url,
    String title,
    int? position,
  ) async {
    _requireFolder(parentGuid);
    if (failAddItem?.call(parentGuid, url) ?? false) {
      throw StateError('addItem failed');
    }
    return _insert(
      _Node.item(_newGuid(), parentGuid, title, url.toString()),
      parentGuid,
      position,
    );
  }

  @override
  Future<String> addItemWithUrlString(
    String parentGuid,
    String url,
    String title,
    int? position,
  ) async {
    _requireFolder(parentGuid);
    if (failAddItem?.call(parentGuid, Uri.parse(url)) ?? false) {
      throw StateError('addItem failed');
    }
    return _insert(
      _Node.item(_newGuid(), parentGuid, title, url),
      parentGuid,
      position,
    );
  }

  @override
  Future<String> addFolder(
    String parentGuid,
    String title,
    int? position,
  ) async {
    _requireFolder(parentGuid);
    return _insert(
      _Node.folder(_newGuid(), parentGuid, title),
      parentGuid,
      position,
    );
  }

  @override
  Future<void> updateNode(String guid, BookmarkInfo info) async {
    beforeUpdate?.call(guid);
    if (failUpdateOf.contains(guid)) throw StateError('update failed');
    final node = _nodes[guid];
    if (node == null) throw StateError('No node $guid');
    if (info.title case final title?) node.title = title;
    if (info.url case final url?) node.url = url;
    if (info.parentGuid case final parent?) {
      _requireFolder(parent);
      _move(guid, parent, info.position);
    } else if (info.position case final position?) {
      _move(guid, node.parentGuid!, position);
    }
  }

  @override
  Future<bool> deleteNode(String guid) async {
    beforeDelete?.call(guid);
    if (bookmarkRootIds.contains(guid)) throw StateError('Cannot delete root');
    if (failDeleteOf.contains(guid)) throw StateError('delete failed');
    if (!_nodes.containsKey(guid)) return false;
    _delete(guid);
    return true;
  }

  @override
  Future<BookmarkInsertTreeResult> insertTree(
    String parentGuid,
    List<BookmarkImportNode> children,
  ) => onInsertTree!(parentGuid, children);

  @override
  Future<int> countBookmarksInTrees(List<String> guids) async {
    int count(String guid) {
      final node = _nodes[guid];
      if (node == null) return 0;
      if (node.type == BookmarkNodeType.item) return 1;
      return node.children.fold(0, (sum, child) => sum + count(child));
    }

    return guids.fold<int>(0, (sum, guid) => sum + count(guid));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Node {
  final BookmarkNodeType type;
  final String guid;
  String? parentGuid;
  String title;
  String? url;
  final children = <String>[];

  _Node.folder(this.guid, this.parentGuid, this.title)
    : type = BookmarkNodeType.folder;

  _Node.item(this.guid, this.parentGuid, this.title, this.url)
    : type = BookmarkNodeType.item;
}

/// Sync state with only the completion events the bookmark repository reads.
class FakeSyncStateService implements GeckoSyncStateService {
  final completed = StreamController<void>.broadcast();

  @override
  Stream<void> get syncCompletedEvents => completed.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The overrides a test needs to run the bookmark repository on [service].
List<Override> fakeBookmarkOverrides(
  FakeBookmarksService service, {
  FakeSyncStateService? sync,
}) => [
  geckoBookmarksServiceProvider.overrideWithValue(service),
  geckoSyncStateServiceProvider.overrideWithValue(
    sync ?? FakeSyncStateService(),
  ),
];

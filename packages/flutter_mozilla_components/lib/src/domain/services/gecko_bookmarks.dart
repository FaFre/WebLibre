import 'package:flutter_mozilla_components/src/extensions/subject.dart';
import 'package:flutter_mozilla_components/src/pigeons/gecko.g.dart';
import 'package:rxdart/rxdart.dart';

/// Enumeration of the ids of the roots of the bookmarks tree.
///
/// There are 5 "roots" in the bookmark tree. The actual root
/// (which has no parent), and it's 4 children (which have the
/// actual root as their parent).
///
/// You cannot delete or move any of these items.
///
/// Their names are for the app to translate; storage holds no usable title for
/// them.
enum BookmarkRoot {
  root("root________"),
  menu("menu________"),
  toolbar("toolbar_____"),
  unfiled("unfiled_____"),
  mobile("mobile______");

  final String id;

  const BookmarkRoot(this.id);

  /// The root with [id], or null when [id] is an ordinary folder.
  static BookmarkRoot? fromId(String id) =>
      values.where((root) => root.id == id).firstOrNull;
}

final bookmarkRootIds = BookmarkRoot.values.map((e) => e.id).toSet();

final _api = GeckoBookmarksApi();

/// Receives [GeckoBookmarksChangeEvents]. Set up once, on first use, whatever
/// the number of [GeckoBookmarksService]s: this is the API's only receiver,
/// and nothing else may call its `setUp`.
final class _BookmarkChangeReceiver extends GeckoBookmarksChangeEvents {
  final changes = PublishSubject<void>();

  _BookmarkChangeReceiver() {
    GeckoBookmarksChangeEvents.setUp(this);
  }

  @override
  Future<void> onExternalBookmarksChanged(int sequence) async {
    changes.addWhenMoreRecent(sequence, null, null);
  }
}

final _changeReceiver = _BookmarkChangeReceiver();

class GeckoBookmarksService {
  /// Fires when bookmarks changed without the app writing them: a WebExtension
  /// (Floccus and the like) wrote through `browser.bookmarks`. Throttled
  /// natively, and the last write of a burst is always followed by an event.
  ///
  /// The app's own writes through this service do not fire it; whoever wrote
  /// already knows. Sync completion has its own event in `GeckoSyncStateService`.
  Stream<void> get externalChanges => _changeReceiver.changes.stream;

  /// Produces a bookmarks tree for the given guid string.
  ///
  /// @param guid The bookmark guid to obtain.
  /// @param recursive Whether to recurse and obtain all levels of children.
  /// @return The populated root starting from the guid.
  Future<BookmarkNode?> getTree(String guid, {bool recursive = false}) {
    return _api.getTree(guid, recursive);
  }

  /// Obtains the details of a bookmark without children, if one exists with that guid. Otherwise, null.
  ///
  /// @param guid The bookmark guid to obtain.
  /// @return The bookmark node or null if it does not exist.
  Future<BookmarkNode?> getBookmark(String guid) {
    return _api.getBookmark(guid);
  }

  /// Produces a list of all bookmarks with the given URL.
  ///
  /// @param url The URL string.
  /// @return The list of bookmarks that match the URL
  Future<List<BookmarkNode>> getBookmarksWithUrl(Uri url) {
    return _api.getBookmarksWithUrl(url.toString());
  }

  /// Produces a list of the most recently added bookmarks.
  ///
  /// @param limit The maximum number of entries to return.
  /// @param maxAge Optional parameter used to filter out entries older than this number of milliseconds.
  /// @param currentTime Optional parameter for current time. Defaults toSystem.currentTimeMillis()
  /// @return The list of bookmarks that have been recently added up to the limit number of items.
  Future<List<BookmarkNode>> getRecentBookmarks(
    int limit, {
    Duration maxAge = Duration.zero,
    DateTime? currentTime,
  }) {
    return _api.getRecentBookmarks(
      limit,
      maxAge.inMilliseconds,
      (currentTime ?? DateTime.now()).millisecondsSinceEpoch,
    );
  }

  /// Searches bookmarks with a query string.
  ///
  /// @param query The query string to search.
  /// @param limit The maximum number of entries to return.
  /// @return The list of matching bookmark nodes up to the limit number of items.
  Future<List<BookmarkNode>> searchBookmarks(String query, {int limit = 10}) {
    return _api.searchBookmarks(query, limit);
  }

  /// Adds a new bookmark item to a given node.
  ///
  /// Sync behavior: will add new bookmark item to remote devices.
  ///
  /// @param parentGuid The parent guid of the new node.
  /// @param url The URL of the bookmark item to add.
  /// @param title The title of the bookmark item to add.
  /// @param position The optional position to add the new node or null to append.
  /// @return The guid of the newly inserted bookmark item.
  Future<String> addItem(
    String parentGuid,
    Uri url,
    String title,
    int? position,
  ) {
    return _api.addItem(parentGuid, url.toString(), title, position);
  }

  /// [addItem] for an address kept exactly as storage returned it, such as a
  /// deleted bookmark being put back. Going through [Uri] would re-encode it:
  /// `[` and `|` in a query come back as `%5B` and `%7C`.
  Future<String> addItemWithUrlString(
    String parentGuid,
    String url,
    String title,
    int? position,
  ) {
    return _api.addItem(parentGuid, url, title, position);
  }

  /// Adds a new bookmark folder to a given node.
  ///
  /// Sync behavior: will add new separator to remote devices.
  ///
  /// @param parentGuid The parent guid of the new node.
  /// @param title The title of the bookmark folder to add.
  /// @param position The optional position to add the new node or null to append.
  /// @return The guid of the newly inserted bookmark item.
  Future<String> addFolder(String parentGuid, String title, int? position) {
    return _api.addFolder(parentGuid, title, position);
  }

  /// Edits the properties of an existing bookmark item and/or moves an existing one underneath a new parent guid.
  ///
  /// Sync behavior: will alter bookmark item on remote devices.
  ///
  /// @param guid The guid of the item to update.
  /// @param info The info to change in the bookmark.
  Future<void> updateNode(String guid, BookmarkInfo info) {
    return _api.updateNode(guid, info);
  }

  /// Deletes a bookmark node and all of its children, if any.
  ///
  /// Sync behavior: will remove bookmark from remote devices.
  ///
  /// @return Whether the bookmark existed or not.
  Future<bool> deleteNode(String guid) {
    return _api.deleteNode(guid);
  }

  /// Bulk-inserts [children] underneath [parentGuid], appending them after any
  /// nodes the parent already contains.
  ///
  /// Prefer this over looping [addItem]/[addFolder] when inserting a whole
  /// tree: the entire batch crosses the platform channel once and each
  /// top-level folder is written as a single storage operation. Separators are
  /// preserved, and no per-node `bookmarks.onCreated` extension events are
  /// emitted.
  ///
  /// Timestamps survive in full for everything nested inside a top-level
  /// folder. Loose top-level items and separators keep their `dateAdded` but
  /// get a fresh `lastModified`, because the only storage call that accepts
  /// timestamps creates a folder.
  ///
  /// @param parentGuid The guid of the existing folder to insert underneath.
  /// @param children The nodes to insert, in the order they should appear.
  /// @return The number of inserted bookmark items and failed top-level nodes.
  Future<BookmarkInsertTreeResult> insertTree(
    String parentGuid,
    List<BookmarkImportNode> children,
  ) {
    return _api.insertTree(parentGuid, children);
  }

  /// Counts the bookmark items contained in the trees rooted at [guids].
  ///
  /// Folders and separators are not counted. Prefer this over walking a
  /// [getTree] result: the count is computed in storage, so no subtree has to
  /// be materialised in Dart.
  ///
  /// @param guids The guids of the folders to count within.
  /// @return The total number of bookmark items across all trees.
  Future<int> countBookmarksInTrees(List<String> guids) {
    return _api.countBookmarksInTrees(guids);
  }

  /// Removes ALL bookmarks from the specified root folder.
  /// The root folder itself is preserved, only its children are removed.
  Future<void> eraseEverything(BookmarkRoot root) async {
    // Get all direct children of the root
    final tree = await getTree(root.id);

    // Delete each direct child (deleteNode cascades to all descendants)
    if (tree?.children != null) {
      for (final child in tree!.children!) {
        // try {
        await deleteNode(child.guid);
        // } catch (e) {
        //   // Log but continue with other children
        //   logger.e('Failed to delete bookmark ${child.guid}: $e');
        // }
      }
    }
  }
}

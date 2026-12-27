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
import 'dart:convert';
import 'dart:ui' show lerpDouble;

import 'package:collection/collection.dart';
import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart' show ProviderListenable;
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_item.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_list_ui_state.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_sort_type.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/bookmark_list_rows.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/bookmark_list_ui_state.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/bookmarks.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/utils/bookmark_reorder.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/utils/bookmark_tree_utils.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_item_l10n.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_list_actions.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_sort_type_l10n.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/widgets/bookmark_entry_tile.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/widgets/bookmark_folder_tile.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/utils/bookmark_import_isolate.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/hooks/menu_controller.dart';
import 'package:weblibre/presentation/widgets/app_menu.dart';
import 'package:weblibre/presentation/widgets/failure_widget.dart';

/// How many hits an in-list search asks storage for.
///
/// Generous enough to be useful on a large library while staying a bounded,
/// lazily rendered list.
const _searchResultLimit = 200;

/// Indentation applied per level of folder nesting.
const _indentPerDepth = 20.0;

/// The touch target of a row's drag handle.
const _dragHandleExtent = 48.0;

class BookmarkListScreen extends HookConsumerWidget {
  final String entryGuid;

  const BookmarkListScreen({super.key, required this.entryGuid});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);

    final textFilterEnabled = useState(false);
    final textFilterController = useTextEditingController();
    // Focused by the search button, not by `autofocus`: the field also comes
    // back when a selection ends, and the keyboard is not asked for then.
    final textFilterFocus = useFocusNode();
    final searchQuery = useState('');
    useOnListenableChange(textFilterController, () {
      searchQuery.value = textFilterController.text;
    });
    final isSearching = searchQuery.value.isNotEmpty;

    // This screen's own selection; null while not selecting. Each list on the
    // back stack has its own, so opening a folder never carries one over.
    final selection = useState<Set<String>?>(null);

    final uiState = ref.watch(bookmarkListUiStateProvider);
    // Only the folder being shown is loaded. Descendants stay in storage until
    // the user navigates into them, which is what keeps this screen openable on
    // a large library.
    final folderAsync = ref.watch(
      bookmarkListFolderProvider(
        entryGuid,
        hideEmptyRoots: uiState.hideEmptyRoots,
      ),
    );
    final path = ref
        .watch(
          bookmarkFolderPathProvider(
            entryGuid,
          ).select((value) => EquatableValue(value.value)),
        )
        .value;
    // Searching goes through storage rather than filtering a loaded tree, so
    // it reaches bookmarks this screen never loaded. Reruns on every change.
    final searchResults = ref
        .watch(
          bookmarkSearchProvider(
            searchQuery.value,
            limit: _searchResultLimit,
          ).select((value) => EquatableValue(value.value)),
        )
        .value;
    final searchError = ref.watch(
      bookmarkSearchProvider(
        searchQuery.value,
        limit: _searchResultLimit,
      ).select((value) => value.isLoading ? null : value.error),
    );
    final treeRows = ref.watch(
      bookmarkListRowsProvider(
        entryGuid,
        hideEmptyRoots: uiState.hideEmptyRoots,
        enabled: !isSearching,
        unnamedFolderTitle: l10n.bookmarks_unnamedFolder,
      ),
    );

    // While the next query loads, the last results stay rather than the list
    // flashing empty on every keystroke, but can't be acted on: they are not
    // what was typed, and deleting one takes effect at once.
    final lastSearchResults = useRef(const <BookmarkEntry>[]);
    if (searchResults != null) lastSearchResults.value = searchResults;
    final searchStale = isSearching && searchResults == null;

    // Storage can only match bookmarks, never folders, so "Folders Only" and a
    // search query have no overlap to show.
    final searchSuppressedByFilter = isSearching && uiState.foldersOnly;

    // A query that failed shows the failure, not the last query's results:
    // those do not match what was typed, and selecting them would act on
    // bookmarks the user never searched for.
    final searchFailed = searchError != null && !searchSuppressedByFilter;

    // Only while the list shows the whole order storage keeps.
    final canReorder =
        !isSearching &&
        uiState.sortType == BookmarkSortType.manual &&
        !uiState.foldersOnly;
    // A drop being written: the rows show its order until they have reloaded,
    // rather than jump back to the old one in between.
    final pendingReorder = useState<BookmarkReorder?>(null);

    // Everything currently on screen, flattened. Selection is resolved against
    // exactly these rows — search hits come from anywhere in the library, and
    // expanded folders contribute items from below the entry folder.
    final rows = isSearching
        ? [
            if (!searchSuppressedByFilter && !searchFailed)
              for (final result in searchResults ?? lastSearchResults.value)
                BookmarkRow(result, 0),
          ]
        : switch (pendingReorder.value) {
            final pending? when canReorder => applyBookmarkReorder(
              treeRows,
              pending,
            ),
            _ => treeRows,
          };

    // A refresh (an edit here, sync, an extension) can take selected rows off
    // the screen. They leave the selection with them, and selecting ends once
    // nothing is left. This build already uses what is left; the stored
    // selection follows after the frame, since hooks run effects during build.
    final onScreen = {
      for (final row in rows)
        if (!row.isPlaceholder) row.item.guid,
    };
    final storedSelection = selection.value;
    final kept = storedSelection?.intersection(onScreen);
    final selected = kept == null || kept.isEmpty ? null : kept;
    final pruned =
        storedSelection != null && kept!.length != storedSelection.length;
    useEffect(() {
      if (!pruned) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || selection.value != storedSelection) return;
        selection.value = selected;
      });
      return null;
    }, [pruned, storedSelection]);

    void toggleSelected(String guid) {
      final next = {...?selected};
      if (!next.remove(guid)) next.add(guid);
      selection.value = next.isEmpty ? null : next;
    }

    void toggleExpanded(String guid) =>
        ref.read(bookmarkListUiStateProvider.notifier).toggleExpanded(guid);

    Future<void> reorder(BookmarkReorder reorder) async {
      // One at a time, however it was asked for: this one was worked out on
      // rows that the one being written is about to change.
      if (pendingReorder.value != null) return;
      pendingReorder.value = reorder;
      await reorderBookmarks(context, ref.read, reorder);
      if (!context.mounted) return;
      _onceReloaded(
        ref,
        parentGuid: reorder.parentGuid,
        hideEmptyRoots: uiState.hideEmptyRoots,
        onReloaded: () => pendingReorder.value = null,
      );
    }

    final selectionMode = selected != null;

    final menu = useMenuController();
    final menuCallbacks = useBackClosesMenu(menu);
    // The selection's menu closes here rather than through
    // [useBackClosesMenu]: this scope is told about the same Back, and would
    // end selecting with it.
    final selectionMenu = useMenuController();

    return PopScope(
      canPop: !selectionMode,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !selectionMode) return;
        if (selectionMenu.isOpen) {
          selectionMenu.close();
        } else {
          selection.value = null;
        }
      },
      child: Scaffold(
        appBar: selectionMode
            ? _SelectionAppBar(
                menu: selectionMenu,
                selected: selected,
                onSelectionChanged: (next) => selection.value = next,
                rows: rows,
              )
            : _buildNormalAppBar(
                context,
                ref,
                uiState: uiState,
                folder: folderAsync.value,
                path: path,
                // The top level's tree holds every folder, the ones inside a
                // collapsed one too.
                expandedHere: entryGuid == BookmarkRoot.root.id
                    ? uiState.expandedGuids
                    : {
                        for (final row in treeRows)
                          if (uiState.expandedGuids.contains(row.item.guid))
                            row.item.guid,
                      },
                textFilterEnabled: textFilterEnabled,
                textFilterController: textFilterController,
                textFilterFocus: textFilterFocus,
                menu: menu,
                menuCallbacks: menuCallbacks,
              ),
        floatingActionButton: selectionMode || isSearching
            ? null
            : _AddBookmarkButton(entryGuid: entryGuid),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(left: 12.0),
            child: isSearching && searchFailed
                ? Center(
                    child: FailureWidget(
                      title: l10n.bookmarks_loadFailedTitle,
                      exception: searchError,
                      onRetry: () => ref.invalidate(
                        bookmarkSearchProvider(
                          searchQuery.value,
                          limit: _searchResultLimit,
                        ),
                      ),
                    ),
                  )
                : isSearching
                ? _buildRowList(
                    rows,
                    selection: selected,
                    expandedGuids: uiState.expandedGuids,
                    onToggleSelected: toggleSelected,
                    onToggleExpanded: toggleExpanded,
                    enabled: !searchStale,
                    emptyLabel: searchSuppressedByFilter
                        ? l10n.bookmarks_searchHiddenByFoldersOnly
                        : (searchResults == null
                              ? null
                              : l10n.bookmarks_noSearchMatches(
                                  searchQuery.value,
                                )),
                  )
                : folderAsync.when(
                    skipLoadingOnReload: true,
                    data: (_) => _buildRowList(
                      rows,
                      selection: selected,
                      expandedGuids: uiState.expandedGuids,
                      onToggleSelected: toggleSelected,
                      onToggleExpanded: toggleExpanded,
                      onReorder: canReorder ? reorder : null,
                      canDrag: pendingReorder.value == null,
                      emptyLabel: l10n.bookmarks_emptyFolder,
                    ),
                    error: (error, stackTrace) => Center(
                      child: FailureWidget(
                        title: l10n.bookmarks_loadFailedTitle,
                        exception: error,
                        onRetry: () {
                          ref.invalidate(bookmarkFolderProvider(entryGuid));
                        },
                      ),
                    ),
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                  ),
          ),
        ),
      ),
    );
  }

  /// Calls [onReloaded] once the rows of folder [parentGuid] have caught up
  /// with a write that is done, or failed to.
  ///
  /// The reload may be over already, and nothing would be notified again, so
  /// the current state counts too. It is never the one from before the write:
  /// that marked the folder as changed, and listening refreshes it first.
  void _onceReloaded(
    WidgetRef ref, {
    required String parentGuid,
    required bool hideEmptyRoots,
    required VoidCallback onReloaded,
  }) {
    final subscriptions = <ProviderSubscription<Object?>>[];
    var done = false;

    void listen(
      ProviderListenable<AsyncValue<BookmarkFolder?>> provider,
      bool Function(AsyncValue<BookmarkFolder?> value) isOver,
    ) {
      if (done) return;
      subscriptions.add(
        ref.listenManual<AsyncValue<BookmarkFolder?>>(provider, (_, value) {
          if (done || !isOver(value)) return;
          done = true;
          onReloaded();
          for (final subscription in subscriptions) {
            subscription.close();
          }
        }, fireImmediately: true),
      );
      // Over on the spot, before the subscription was there to close.
      if (done) subscriptions.last.close();
    }

    // The provider the rows come from. A folder that is gone loads as null.
    listen(
      parentGuid == entryGuid
          ? bookmarkListFolderProvider(
              entryGuid,
              hideEmptyRoots: hideEmptyRoots,
            )
          : bookmarkFolderProvider(parentGuid),
      (value) => value.hasValue && !value.isLoading && !value.hasError,
    );
    // The first error, not the last: Riverpod goes on retrying for a while.
    // This list's own folder waits for this one meanwhile and shows none.
    listen(bookmarkFolderProvider(parentGuid), (value) => value.hasError);
  }

  /// Renders the flattened rows lazily.
  ///
  /// The slivers only build the tiles actually on screen, so expanding a
  /// folder with thousands of entries stays as cheap as a small one.
  ///
  /// [emptyLabel] is null while there is no answer yet to say "nothing" about.
  /// Without [enabled], the rows are only shown ([BookmarkEntryTile.enabled]).
  /// With [onReorder], the selection can be dragged, by handles that do
  /// nothing without [canDrag].
  Widget _buildRowList(
    List<BookmarkRow> rows, {
    required Set<String>? selection,
    required Set<String> expandedGuids,
    required void Function(String guid) onToggleSelected,
    required void Function(String guid) onToggleExpanded,
    required String? emptyLabel,
    bool enabled = true,
    void Function(BookmarkReorder reorder)? onReorder,
    bool canDrag = false,
  }) {
    if (rows.isEmpty) {
      return emptyLabel == null
          ? const Center(child: CircularProgressIndicator())
          : Center(child: Text(emptyLabel));
    }

    // Selected items from several folders have no one order to change.
    final showHandles =
        onReorder != null &&
        selection != null &&
        reorderParentOf(rows, selection) != null;

    Widget buildRow(BuildContext context, int index) {
      final row = rows[index];
      final item = row.item;
      final isSelected = selection?.contains(item.guid) ?? false;
      final dragHandle = !showHandles
          ? null
          : isSelected
          ? ReorderableDragStartListener(
              index: index,
              enabled: canDrag,
              // Takes the touch all over: the listener itself only does where
              // its child is hit, which for a bare icon is the glyph.
              child: ColoredBox(
                color: Colors.transparent,
                child: SizedBox.square(
                  dimension: _dragHandleExtent,
                  child: Icon(
                    Icons.drag_indicator,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            )
          : const SizedBox.square(dimension: _dragHandleExtent);

      return Padding(
        key: ValueKey((item.guid, row.isPlaceholder)),
        padding: EdgeInsets.only(left: row.depth * _indentPerDepth),
        child: row.isPlaceholder
            ? const Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 12.0),
                  child: SizedBox(
                    height: 16.0,
                    width: 16.0,
                    child: CircularProgressIndicator(strokeWidth: 2.0),
                  ),
                ),
              )
            : switch (item) {
                final BookmarkEntry bookmark => BookmarkEntryTile(
                  bookmark: bookmark,
                  enabled: enabled,
                  selectionMode: selection != null,
                  isSelected: isSelected,
                  onToggleSelected: () => onToggleSelected(bookmark.guid),
                  dragHandle: dragHandle,
                ),
                final BookmarkFolder folder => BookmarkFolderTile(
                  folder: folder,
                  entryGuid: entryGuid,
                  selectionMode: selection != null,
                  isSelected: isSelected,
                  isExpanded: expandedGuids.contains(folder.guid),
                  onToggleSelected: () => onToggleSelected(folder.guid),
                  onToggleExpanded: () => onToggleExpanded(folder.guid),
                  dragHandle: dragHandle,
                ),
              },
      );
    }

    return CustomScrollView(
      semanticChildCount: rows.length,
      slivers: [
        SliverPadding(
          // Room for the add button over the last row.
          padding: const EdgeInsets.only(bottom: 88),
          // Not chosen by whether anything is selected: that would swap the
          // rows under the finger whose long press selects the first one.
          sliver: onReorder == null
              ? SliverList.builder(
                  itemCount: rows.length,
                  itemBuilder: buildRow,
                )
              : _ReorderableRows(
                  rows: rows,
                  selected: selection ?? const {},
                  itemBuilder: buildRow,
                  onReorder: onReorder,
                ),
        ),
      ],
    );
  }

  AppBar _buildNormalAppBar(
    BuildContext context,
    WidgetRef ref, {
    required BookmarkListUiState uiState,
    required BookmarkFolder? folder,
    required List<BookmarkFolder>? path,
    // What "Collapse All" collapses: the expanded folders of this list, not
    // those of other folders' lists.
    required Set<String> expandedHere,
    required ValueNotifier<bool> textFilterEnabled,
    required TextEditingController textFilterController,
    required FocusNode textFilterFocus,
    required MenuController menu,
    required MenuOpenCallbacks menuCallbacks,
  }) {
    final l10n = AppLocalizations.of(context);
    final uiStateNotifier = ref.read(bookmarkListUiStateProvider.notifier);
    final isRoot = entryGuid == BookmarkRoot.root.id;

    // The folders above this one; none for the top level and the built-in
    // folders right under it.
    final ancestors = path == null || path.length <= 2
        ? null
        : bookmarkFolderPathLabel(l10n, path.sublist(0, path.length - 1));

    return AppBar(
      title: textFilterEnabled.value
          ? TextField(
              controller: textFilterController,
              focusNode: textFilterFocus,
              textAlignVertical: TextAlignVertical.center,
              decoration: InputDecoration(
                // Collapsed so the box is exactly the text: any asymmetric
                // content padding would offset the text from the centre the
                // app bar aligns the action icons to.
                isCollapsed: true,
                border: InputBorder.none,
                hintText: l10n.bookmarks_filterHint,
              ),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isRoot
                      ? l10n.bookmarks_title
                      : (folder ?? path?.lastOrNull)?.displayTitle(context) ??
                            l10n.bookmarks_title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (ancestors != null)
                  Text(
                    ancestors,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
      actions: [
        // One button, one slot: it opens the search, then clears it, then
        // closes it. A clear button attached to the field would sit left of
        // this slot and appear to jump when the field opens.
        IconButton(
          tooltip: textFilterEnabled.value
              ? l10n.bookmarks_tooltipClearSearch
              : l10n.bookmarks_tooltipSearchBookmarks,
          onPressed: () {
            if (!textFilterEnabled.value) {
              textFilterEnabled.value = true;
              textFilterFocus.requestFocus();
            } else if (textFilterController.text.isNotEmpty) {
              textFilterController.clear();
            } else {
              textFilterEnabled.value = false;
            }
          },
          icon: Icon(textFilterEnabled.value ? Icons.clear : Icons.search),
        ),
        MenuAnchor(
          controller: menu,
          onOpen: menuCallbacks.onOpen,
          onClose: menuCallbacks.onClose,
          menuChildren: [
            SubmenuButton(
              leadingIcon: const Icon(MdiIcons.eye),
              menuChildren: [
                MenuItemButton(
                  leadingIcon: const Icon(MdiIcons.collapseAll),
                  onPressed: expandedHere.isEmpty
                      ? null
                      : () => uiStateNotifier.collapse(expandedHere),
                  child: Text(l10n.bookmarks_menuCollapseAll),
                ),
                if (isRoot)
                  MenuItemButton(
                    leadingIcon: Icon(
                      uiState.hideEmptyRoots
                          ? MdiIcons.folderOff
                          : MdiIcons.folder,
                    ),
                    onPressed: uiStateNotifier.toggleHideEmptyRoots,
                    child: Text(
                      uiState.hideEmptyRoots
                          ? l10n.bookmarks_menuShowEmptyFolders
                          : l10n.bookmarks_menuHideEmptyFolders,
                    ),
                  ),
                MenuItemButton(
                  leadingIcon: Icon(
                    uiState.foldersOnly
                        ? MdiIcons.bookmarkMultiple
                        : MdiIcons.folderOutline,
                  ),
                  onPressed: uiStateNotifier.toggleFoldersOnly,
                  child: Text(
                    uiState.foldersOnly
                        ? l10n.bookmarks_menuShowBookmarks
                        : l10n.bookmarks_menuFoldersOnly,
                  ),
                ),
              ],
              child: Text(l10n.bookmarks_menuVisibility),
            ),
            SubmenuButton(
              leadingIcon: const Icon(MdiIcons.sort),
              menuChildren: [
                for (final sortType in BookmarkSortType.values)
                  MenuChoiceItem(
                    selected: sortType == uiState.sortType,
                    leadingIcon: Icon(sortType.icon),
                    child: Text(sortType.label(context)),
                    onPressed: () => uiStateNotifier.setSortType(sortType),
                  ),
              ],
              child: Text(l10n.bookmarks_menuSort),
            ),
            SubmenuButton(
              leadingIcon: const Icon(MdiIcons.import),
              menuChildren: [
                MenuItemButton(
                  leadingIcon: const Icon(MdiIcons.codeJson),
                  child: Text(l10n.bookmarks_formatJson),
                  onPressed: () => importBookmarks(
                    context,
                    ref.read,
                    BookmarkImportFormat.json,
                  ),
                ),
                MenuItemButton(
                  leadingIcon: const Icon(MdiIcons.xml),
                  child: Text(l10n.bookmarks_formatHtml),
                  onPressed: () => importBookmarks(
                    context,
                    ref.read,
                    BookmarkImportFormat.html,
                  ),
                ),
              ],
              child: Text(l10n.bookmarks_menuImport),
            ),
            SubmenuButton(
              leadingIcon: const Icon(MdiIcons.export),
              menuChildren: [
                MenuItemButton(
                  leadingIcon: const Icon(MdiIcons.codeJson),
                  child: Text(l10n.bookmarks_formatJson),
                  onPressed: () => exportBookmarks(
                    context,
                    ref.read,
                    BookmarkImportFormat.json,
                  ),
                ),
                MenuItemButton(
                  leadingIcon: const Icon(MdiIcons.xml),
                  child: Text(l10n.bookmarks_formatHtml),
                  onPressed: () => exportBookmarks(
                    context,
                    ref.read,
                    BookmarkImportFormat.html,
                  ),
                ),
              ],
              child: Text(l10n.bookmarks_menuExport),
            ),
          ],
          builder: (context, controller, child) => IconButton(
            onPressed: () {
              if (controller.isOpen) {
                controller.close();
              } else {
                controller.open();
              }
            },
            icon: const Icon(MdiIcons.dotsVertical),
          ),
        ),
      ],
    );
  }
}

/// The rows while they can be reordered: by dragging the selection, and by
/// the "Move up/down" and "Move to the start/end" actions Flutter gives every
/// row for accessibility services, selected or not.
class _ReorderableRows extends HookWidget {
  final List<BookmarkRow> rows;
  final Set<String> selected;

  /// Builds a row, keyed, with its [ReorderableDragStartListener].
  final IndexedWidgetBuilder itemBuilder;
  final void Function(BookmarkReorder reorder) onReorder;

  const _ReorderableRows({
    required this.rows,
    required this.selected,
    required this.itemBuilder,
    required this.onReorder,
  });

  @override
  Widget build(BuildContext context) {
    // Flutter reports a drop and an accessibility action through the same
    // callback, `onReorderItem`. Only a drag starts and only a real drop ends,
    // the latter before its animation and so before that callback; a canceled
    // drag does neither. So a drop is what a source is known for by then.
    final dragged = useRef<_DragSource?>(null);
    final dropped = useRef<_DragSource?>(null);

    // Flutter gives up a drag or drop when the number of rows changes.
    useEffect(() {
      dragged.value = null;
      dropped.value = null;
      return null;
    }, [rows.length]);

    void onReorderItem(int oldIndex, int newIndex) {
      final source = dropped.value;
      dropped.value = null;

      final BookmarkReorder? reorder;
      if (source == null) {
        reorder = resolveBookmarkStep(
          rows,
          selected: selected,
          oldIndex: oldIndex,
          newIndex: newIndex,
        );
      } else {
        // Flutter knows the row by its index only, and sync can put another
        // bookmark there during the drag, or the same one into the expanded
        // folder right above it.
        final item = rows.elementAtOrNull(oldIndex)?.item;
        if (item?.guid != source.guid ||
            item?.parentGuid != source.parentGuid) {
          return;
        }
        reorder = resolveBookmarkDrop(
          rows,
          selected: selected,
          oldIndex: oldIndex,
          newIndex: newIndex,
        );
      }
      if (reorder != null) onReorder(reorder);
    }

    return SliverReorderableList(
      itemCount: rows.length,
      itemBuilder: itemBuilder,
      onReorderStart: (index) {
        final item = rows[index].item;
        dragged.value = (
          index: index,
          guid: item.guid,
          parentGuid: item.parentGuid,
        );
        dropped.value = null;
      },
      onReorderEnd: (insertIndex) {
        final source = dragged.value;
        dragged.value = null;
        // Back in its place, `onReorderItem` does not follow.
        dropped.value =
            insertIndex == source?.index || insertIndex - 1 == source?.index
            ? null
            : source;
      },
      onReorderItem: onReorderItem,
      proxyDecorator: (child, index, animation) => _LiftedRow(
        animation: animation,
        count: normalizeSelection(rows, selected).length,
        indent: rows[index].depth * _indentPerDepth,
        child: child,
      ),
    );
  }
}

/// The row a drag started from. Its index alone doesn't tell which bookmark it
/// was.
typedef _DragSource = ({int index, String guid, String? parentGuid});

/// The row under the finger during a drag, with how many items move with it.
class _LiftedRow extends StatelessWidget {
  final Animation<double> animation;
  final int count;

  /// Where the row's icon starts, which the count sits on. At the row's end,
  /// it would be under the finger or off the screen.
  final double indent;
  final Widget child;

  const _LiftedRow({
    required this.animation,
    required this.count,
    required this.indent,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) => Material(
        // The shadow alone hardly shows in dark mode.
        color: colorScheme.surfaceContainerHighest,
        elevation: lerpDouble(
          0,
          6,
          Curves.easeInOut.transform(animation.value),
        )!,
        child: child,
      ),
      child: count > 1
          ? Badge.count(
              count: count,
              backgroundColor: colorScheme.primary,
              textColor: colorScheme.onPrimary,
              alignment: Alignment.topLeft,
              offset: Offset(indent + 24, 4),
              child: child,
            )
          : child,
    );
  }
}

/// The app bar while selecting: the count, the bulk actions, and Select all.
class _SelectionAppBar extends ConsumerWidget implements PreferredSizeWidget {
  /// The ⋮ menu's controller: the screen closes it on Back.
  final MenuController menu;
  final Set<String> selected;

  /// Replaces the selection; null ends selecting.
  final void Function(Set<String>? selection) onSelectionChanged;
  final List<BookmarkRow> rows;

  const _SelectionAppBar({
    required this.menu,
    required this.selected,
    required this.onSelectionChanged,
    required this.rows,
  });

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final count = selected.length;

    // Not the rows standing in for a folder that is still loading.
    final items = [
      for (final row in rows)
        if (!row.isPlaceholder) row.item,
    ];

    // Every row a user could tick: not the built-in folders either.
    final selectable = {
      for (final item in items)
        if (!bookmarkRootIds.contains(item.guid)) item.guid,
    };

    // Not normalised: opening and copying are additive, so a bookmark
    // selected inside an also-selected folder should still count.
    final selectedEntries = resolveSelectedItems(
      items,
      selected,
    ).whereType<BookmarkEntry>().toList();

    void exitSelection() => onSelectionChanged(null);

    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.close),
        onPressed: exitSelection,
      ),
      title: Text(l10n.bookmarks_selectionCount(count)),
      actions: [
        IconButton(
          icon: const Icon(MdiIcons.selectAll),
          tooltip: l10n.bookmarks_tooltipSelectAll,
          onPressed: selected.containsAll(selectable)
              ? null
              : () => onSelectionChanged(selectable),
        ),
        IconButton(
          icon: const Icon(MdiIcons.tabPlus),
          tooltip: l10n.bookmarks_tooltipOpenInBackground,
          // Folders are not opened from here: with only folders selected,
          // there is nothing to open.
          onPressed: selectedEntries.isEmpty
              ? null
              : () => openBookmarksInBackground(
                  context,
                  // Outlives this bar, which the selection's end takes away
                  // while the tabs still open.
                  ref.container.read,
                  selectedEntries,
                  onConfirmed: exitSelection,
                ),
        ),
        IconButton(
          icon: const Icon(MdiIcons.folderMove),
          tooltip: l10n.bookmarks_tooltipMoveSelected,
          onPressed: count > 0
              ? () async {
                  final moved = await moveBookmarkItems(
                    context,
                    ref.read,
                    _normalizedItems(rows, items, selected),
                  );
                  if (moved && context.mounted) exitSelection();
                }
              : null,
        ),
        IconButton(
          icon: const Icon(MdiIcons.delete),
          tooltip: l10n.bookmarks_tooltipDeleteSelected,
          onPressed: count > 0
              ? () async {
                  // What was deleted leaves the selection with its rows; a
                  // failure keeps the rest selected to try again.
                  final deleted = await deleteBookmarkItems(
                    context,
                    ref.read,
                    _normalizedItems(rows, items, selected),
                  );
                  if (deleted && context.mounted) exitSelection();
                }
              : null,
        ),
        MenuAnchor(
          controller: menu,
          menuChildren: [
            MenuItemButton(
              leadingIcon: const Icon(Icons.edit),
              onPressed: count == 1
                  ? () async {
                      final item = resolveSelectedItems(
                        items,
                        selected,
                      ).firstOrNull;
                      if (item == null) return;
                      exitSelection();
                      await switch (item) {
                        BookmarkEntry() => BookmarkEntryEditRoute(
                          bookmarkEntry: jsonEncode(item.toJson()),
                        ).push<void>(context),
                        BookmarkFolder() => BookmarkFolderEditRoute(
                          folder: jsonEncode(item.toJson()),
                        ).push<void>(context),
                      };
                    }
                  : null,
              child: Text(l10n.common_edit),
            ),
            MenuItemButton(
              leadingIcon: const Icon(MdiIcons.incognito),
              onPressed: selectedEntries.isEmpty
                  ? null
                  : () => openBookmarksInBackground(
                      context,
                      // As above: outlives the selection.
                      ref.container.read,
                      selectedEntries,
                      private: true,
                      onConfirmed: exitSelection,
                    ),
              child: Text(l10n.bookmarks_actionOpenInPrivateTabs),
            ),
            MenuItemButton(
              leadingIcon: const Icon(MdiIcons.contentCopy),
              onPressed: selectedEntries.isEmpty
                  ? null
                  : () async {
                      exitSelection();
                      await copyBookmarkLinks([
                        for (final entry in selectedEntries) entry.url,
                      ]);
                    },
              child: Text(l10n.bookmarks_actionCopyLinks),
            ),
          ],
          builder: (context, controller, child) => IconButton(
            tooltip: l10n.bookmarks_tooltipEntryActions,
            onPressed: () {
              if (controller.isOpen) {
                controller.close();
              } else {
                controller.open();
              }
            },
            icon: const Icon(MdiIcons.dotsVertical),
          ),
        ),
      ],
    );
  }
}

/// The selected [items] (those of [rows]), with anything nested inside
/// another selected folder dropped.
///
/// Expanding a folder puts its children on screen next to it, so a user can
/// select both — acting on each in turn would move a child out of the folder
/// that just moved, or delete it a second time.
List<BookmarkItem> _normalizedItems(
  List<BookmarkRow> rows,
  List<BookmarkItem> items,
  Set<String> selectedGuids,
) => resolveSelectedItems(items, normalizeSelection(rows, selectedGuids));

/// Adds a bookmark or a folder to the folder shown. The top level takes no
/// items of its own, so there it adds to Mobile and says so.
class _AddBookmarkButton extends HookWidget {
  final String entryGuid;

  const _AddBookmarkButton({required this.entryGuid});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isRoot = entryGuid == BookmarkRoot.root.id;
    final targetGuid = isRoot ? BookmarkRoot.mobile.id : entryGuid;
    final menu = useMenuController();
    final menuCallbacks = useBackClosesMenu(menu);

    return MenuAnchor(
      controller: menu,
      onOpen: menuCallbacks.onOpen,
      onClose: menuCallbacks.onClose,
      menuChildren: [
        if (isRoot)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Text(
              l10n.bookmarks_addTargetsMobile,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        MenuItemButton(
          leadingIcon: const Icon(MdiIcons.bookmarkPlus),
          child: Text(l10n.bookmarks_addBookmark),
          onPressed: () async {
            await BookmarkEntryAddRoute(
              bookmarkInfo: jsonEncode(
                BookmarkInfo(parentGuid: targetGuid).encode(),
              ),
            ).push(context);
          },
        ),
        MenuItemButton(
          leadingIcon: const Icon(MdiIcons.folderPlus),
          child: Text(l10n.bookmarks_addFolder),
          onPressed: () async {
            await BookmarkFolderAddRoute(parentGuid: targetGuid).push(context);
          },
        ),
      ],
      builder: (context, controller, child) => FloatingActionButton(
        tooltip: l10n.common_add,
        onPressed: () {
          if (controller.isOpen) {
            controller.close();
          } else {
            controller.open();
          }
        },
        child: const Icon(Icons.add),
      ),
    );
  }
}

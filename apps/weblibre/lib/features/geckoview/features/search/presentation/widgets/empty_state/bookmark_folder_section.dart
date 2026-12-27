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
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_item.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/bookmark_list_ui_state.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/bookmark_module_folder.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/bookmarks.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/utils/bookmark_tree_utils.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/dialogs/select_bookmark_folder_dialog.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_item_l10n.dart';
import 'package:weblibre/features/geckoview/features/search/domain/providers/search_modules_view.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/module_surface_scope.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/search_modules/search_module_section.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/sliver_land_on_top.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/url_icon.dart';
import 'package:weblibre/presentation/widgets/url_list_tile.dart';

/// One bookmark folder on the home or new-tab page, chosen per surface
/// (#725: a Floccus folder on every new tab).
///
/// The folder reads as it does on the bookmarks screen: in the order chosen
/// there, top to bottom. That holds on a reversed surface too, where the other
/// sections put their best row next to the field: a folder has an order of its
/// own, not a best match.
///
/// Subfolders open in place, one level at a time, with a row back up. It
/// never hides itself: an empty folder says so, and a pinned folder that was
/// deleted offers to choose another.
class BookmarkFolderSection extends HookConsumerWidget {
  final void Function(Uri uri) onUriSelected;

  /// Whether this is the page's first section, which is what it opens on.
  final bool isFirst;

  /// Overrides the surface, as [SearchModuleSection.surface] does; for tests
  /// that render the section without a host.
  final ModuleSurface? surface;

  const BookmarkFolderSection({
    super.key,
    required this.onUriSelected,
    this.isFirst = false,
    this.surface,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final surface = this.surface ?? ModuleSurfaceScope.of(context).surface;
    final pinnedGuid = ref.watch(bookmarkModuleFolderProvider(surface));
    final previousPin = usePrevious(pinnedGuid);

    // Keyed by the pin, so choosing another folder starts afresh there rather
    // than inside a subfolder of the old one.
    return _PinnedFolderSection(
      key: ValueKey(pinnedGuid),
      surface: surface,
      surfaceOverride: this.surface,
      pinnedGuid: pinnedGuid,
      // Another folder was picked from here, so show it wherever this is.
      landOnOpen: isFirst || (previousPin != null && previousPin != pinnedGuid),
      onUriSelected: onUriSelected,
    );
  }
}

class _PinnedFolderSection extends HookConsumerWidget {
  /// The surface whose pin this shows.
  final ModuleSurface surface;

  /// [BookmarkFolderSection.surface], passed on to [SearchModuleSection] as
  /// is. Normally null, so the section takes its layout (reading order, the
  /// pinned header's backdrop) from the host's [ModuleSurfaceScope]; an
  /// explicit surface would make it ignore the host.
  final ModuleSurface? surfaceOverride;

  final String pinnedGuid;

  /// [SliverLandOnTop.landOnOpen] for a page that runs from the bottom up.
  final bool landOnOpen;
  final void Function(Uri uri) onUriSelected;

  const _PinnedFolderSection({
    super.key,
    required this.surface,
    required this.surfaceOverride,
    required this.pinnedGuid,
    required this.landOnOpen,
    required this.onUriSelected,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);

    // The folders opened from the pin, the pin first. The last is shown.
    final stack = useState([pinnedGuid]);
    final activeGuid = stack.value.last;

    // The pin is watched with exactly the arguments `moduleSurfaceSettled`
    // waits on, so both share one load.
    final pinned = ref.watch(bookmarkFolderProvider(pinnedGuid));
    final active = ref.watch(bookmarkFolderProvider(activeGuid));
    final activePath = ref.watch(
      bookmarkFolderPathProvider(
        activeGuid,
      ).select((value) => value.whenData(EquatableValue.new)),
    );
    final sortType = ref.watch(
      bookmarkListUiStateProvider.select((state) => state.sortType),
    );
    final displayState = ref.watch(
      searchModuleDisplayStateControllerProvider(
        surface,
        SearchModuleType.bookmarkFolder,
      ),
    );

    // Without a host (tests) the list runs top to bottom.
    final reversed =
        surfaceOverride == null && ModuleSurfaceScope.of(context).reversed;

    final pinGone = pinned.hasValue && pinned.value == null;
    // Nothing to show of the folder: say so, rather than leave the header
    // alone. Riverpod retries the lookup on its own.
    final loadFailed =
        (pinned.hasError && !pinned.hasValue) ||
        (active.hasError && !active.hasValue);

    // A subfolder that was deleted, or that sync moved out from under the pin,
    // cannot stay on screen: step back up until the folder shown exists and
    // still lies under the pin. The pin itself is never popped.
    final activeGone = active.hasValue && active.value == null;
    final movedOut =
        activePath.hasValue &&
        !(activePath.value?.value?.any((f) => f.guid == pinnedGuid) ?? false);
    final needsRepair = stack.value.length > 1 && (activeGone || movedOut);
    // After the frame: hooks run effects during build, and popping there
    // would leave this build watching the folder being popped.
    useEffect(() {
      if (!needsRepair) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || stack.value.last != activeGuid) return;
        stack.value = stack.value.sublist(0, stack.value.length - 1);
      });
      return null;
    }, [needsRepair, activeGuid]);

    Future<void> chooseFolder() async {
      // Read before the picker opens: this section may be gone when it closes.
      final pin = ref.read(bookmarkModuleFolderProvider(surface).notifier);
      final picked = await showSelectBookmarkFolderDialog(
        context,
        purpose: BookmarkFolderPickerPurpose.showInModule,
        initialFolderGuid: pinGone ? null : pinnedGuid,
      );
      if (picked != null) pin.pin(picked);
    }

    final children = needsRepair || pinGone
        ? const <BookmarkItem>[]
        : sortBookmarkChildren(
            active.value?.children ?? const <BookmarkItem>[],
            sortType,
            isRoot: activeGuid == BookmarkRoot.root.id,
            titleOf: (item) => item is BookmarkFolder
                ? item.displayTitle(context)
                : item.title,
          );

    // The rows around the folder's contents: the way back up and what the
    // section has to say. Always shown and never counted, so "Show all" and
    // the preview are about the folders and bookmarks alone.
    final fixedRows = <Widget Function()>[
      if (pinGone) ...[
        () => _MessageTile(text: l10n.bookmarks_moduleFolderGone),
        () => ListTile(
          leading: const Icon(MdiIcons.folderSearchOutline),
          title: Text(l10n.bookmarks_moduleChooseFolder),
          onTap: chooseFolder,
        ),
      ] else ...[
        if (stack.value.length > 1)
          () => _UpTile(
            folderGuid: stack.value[stack.value.length - 2],
            onTap: () =>
                stack.value = stack.value.sublist(0, stack.value.length - 1),
          ),
        if (loadFailed)
          () => _MessageTile(text: l10n.bookmarks_loadFailedTitle)
        else if (active.value != null && children.isEmpty)
          () => _MessageTile(text: l10n.bookmarks_moduleEmptyFolder),
      ],
    ];

    final itemRows = <Widget Function()>[
      for (final item in children)
        () => switch (item) {
          BookmarkFolder() => ListTile(
            key: ValueKey(item.guid),
            leading: const Icon(MdiIcons.folder),
            title: Text(item.displayTitle(context)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => stack.value = [...stack.value, item.guid],
          ),
          BookmarkEntry() => UrlListTile(
            key: ValueKey(item.guid),
            title: item.title,
            uri: item.url,
            leading: _EntryIcon(item.url),
            onTap: () => onUriSelected(item.url),
          ),
        },
    ];

    final section = SearchModuleSection(
      title:
          pinned.value?.displayTitle(context) ??
          l10n.search_moduleLabelBookmarkFolder,
      moduleType: SearchModuleType.bookmarkFolder,
      surface: surfaceOverride,
      totalCount: itemRows.length,
      headerTrailing: IconButton(
        icon: const Icon(MdiIcons.folderEditOutline),
        visualDensity: VisualDensity.compact,
        iconSize: 18,
        tooltip: l10n.bookmarks_moduleChooseFolder,
        onPressed: chooseFolder,
      ),
      contentSliverBuilder:
          ({required bool isCollapsed, required int visibleCount}) {
            final rows = [...fixedRows, ...itemRows.take(visibleCount)];
            return [
              if (!isCollapsed)
                SliverList.builder(
                  itemCount: rows.length,
                  // A reversed list lays its first item out at the bottom.
                  itemBuilder: (context, index) =>
                      rows[reversed ? rows.length - 1 - index : index](),
                ),
            ];
          },
    );
    if (!reversed) return section;

    return SliverLandOnTop(
      landing: (activeGuid, displayState),
      landOnOpen: landOnOpen,
      sliver: section,
    );
  }
}

/// A bookmark's favicon, looked up only for a row that stays.
///
/// To land on the top of a long folder ([SliverLandOnTop]) the list lays out
/// every row below it and drops them again within the frame. Their icons must
/// not be asked for: that could tell a favicon service every site in the folder
/// each time a new tab opens.
class _EntryIcon extends HookWidget {
  final Uri url;

  const _EntryIcon(this.url);

  @override
  Widget build(BuildContext context) {
    final stays = useState(false);
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) stays.value = true;
      });
      return null;
    }, const []);

    return SizedBox.square(
      dimension: UrlListTile.iconSize,
      child: stays.value
          ? RepaintBoundary(
              child: UrlIcon([url], iconSize: UrlListTile.iconSize),
            )
          : null,
    );
  }
}

/// The row back to the folder above, named after it.
class _UpTile extends ConsumerWidget {
  final String folderGuid;
  final VoidCallback onTap;

  const _UpTile({required this.folderGuid, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final folder = ref.watch(
      bookmarkFolderPathProvider(
        folderGuid,
      ).select((value) => value.value?.lastOrNull),
    );

    return ListTile(
      leading: const Icon(Icons.arrow_upward),
      // Plain "Back" until the folder's name is known.
      title: Text(
        folder == null
            ? l10n.bookmarks_moduleUpBuiltInFolder('other')
            : bookmarkFolderSentence(
                folder.guid,
                folder.title,
                named: l10n.bookmarks_moduleUp,
                builtIn: l10n.bookmarks_moduleUpBuiltInFolder,
              ),
      ),
      onTap: onTap,
    );
  }
}

class _MessageTile extends StatelessWidget {
  final String text;

  const _MessageTile({required this.text});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(
        text,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

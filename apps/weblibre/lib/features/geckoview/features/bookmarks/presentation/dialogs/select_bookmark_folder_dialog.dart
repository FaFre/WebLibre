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
import 'dart:math' as math;

import 'package:fading_scroll/fading_scroll.dart';
import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/design/display_features.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_item.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_write_result.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/bookmarks.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/last_filed_folder.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/repositories/bookmarks.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/dialogs/new_bookmark_folder_dialog.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_item_l10n.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_write_result_l10n.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/hooks/cached_future.dart';
import 'package:weblibre/presentation/widgets/failure_widget.dart';
import 'package:weblibre/presentation/widgets/sheet_level_scope.dart';
import 'package:weblibre/presentation/widgets/sheet_snack_bar_host.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

/// What the folder picker is for. It sets the sheet's title and its confirm
/// button; the picking itself is the same for all of them.
sealed class BookmarkFolderPickerPurpose {
  const BookmarkFolderPickerPurpose();

  /// Moving [count] bookmarks or folders.
  const factory BookmarkFolderPickerPurpose.move(int count) = _MovePurpose;

  /// Choosing the folder of a bookmark or folder in its editor.
  static const BookmarkFolderPickerPurpose select = _SelectPurpose();

  /// Saving every tab of a container into one folder.
  static const BookmarkFolderPickerPurpose bookmarkAll = _BookmarkAllPurpose();

  /// Choosing the folder a home or new-tab module shows.
  static const BookmarkFolderPickerPurpose showInModule =
      _ShowInModulePurpose();
}

final class _MovePurpose extends BookmarkFolderPickerPurpose {
  final int count;
  const _MovePurpose(this.count);
}

final class _SelectPurpose extends BookmarkFolderPickerPurpose {
  const _SelectPurpose();
}

final class _BookmarkAllPurpose extends BookmarkFolderPickerPurpose {
  const _BookmarkAllPurpose();
}

final class _ShowInModulePurpose extends BookmarkFolderPickerPurpose {
  const _ShowInModulePurpose();
}

extension on BookmarkFolderPickerPurpose {
  String title(AppLocalizations l10n) => switch (this) {
    _MovePurpose(:final count) => l10n.bookmarks_pickerTitleMove(count),
    _SelectPurpose() => l10n.bookmarks_pickerTitleSelect,
    _BookmarkAllPurpose() => l10n.bookmarks_pickerTitleBookmarkAll,
    _ShowInModulePurpose() => l10n.bookmarks_pickerTitleShowInModule,
  };

  String confirmLabel(AppLocalizations l10n) => switch (this) {
    _MovePurpose() => l10n.bookmarks_pickerConfirmMove,
    _SelectPurpose() => l10n.bookmarks_pickerConfirmSelect,
    _BookmarkAllPurpose() => l10n.bookmarks_pickerConfirmBookmarkAll,
    _ShowInModulePurpose() => l10n.bookmarks_pickerConfirmShowInModule,
  };
}

/// Shows the folder picker and completes with the chosen folder's guid, or
/// null when cancelled.
///
/// The picker drills down: each level lists the subfolders of one folder, and
/// tapping a row enters it. It opens in [initialFolderGuid], else the folder
/// last filed into, else Mobile, and falls back to the nearest ancestor that
/// still exists and is not being moved.
///
/// [movingFolderGuids] are the folders being moved, if any. They are left out
/// of every level, so nothing inside them can be reached, and the confirm
/// checks the destination against them too.
Future<String?> showSelectBookmarkFolderDialog(
  BuildContext context, {
  required BookmarkFolderPickerPurpose purpose,
  Set<String> movingFolderGuids = const {},
  String? initialFolderGuid,
}) {
  final navigator = Navigator.of(context);
  final localizations = MaterialLocalizations.of(context);

  // What showModalBottomSheet builds, with a scrim that closes the sheet
  // outright (see [_FolderPickerRoute]).
  return navigator.push(
    _FolderPickerRoute(
      builder: (context) => SheetSnackBarHost(
        child: _SelectBookmarkFolderSheet(
          purpose: purpose,
          movingFolderGuids: movingFolderGuids,
          initialFolderGuid: initialFolderGuid,
        ),
      ),
      capturedThemes: InheritedTheme.capture(
        from: context,
        to: navigator.context,
      ),
      isScrollControlled: true,
      barrierLabel: localizations.scrimLabel,
      barrierOnTapHint: localizations.scrimOnTapHint(
        localizations.bottomSheetLabel,
      ),
      modalBarrierColor: Theme.of(context).bottomSheetTheme.modalBarrierColor,
      anchorPoint: preferredAnchorPoint(MediaQuery.of(context)),
    ),
  );
}

/// The picker's bottom sheet route.
///
/// Back steps up a level, through the sheet's [SheetLevelScope]. The stock
/// scrim asks the same way (`Navigator.maybePop`), so a tap outside the sheet would
/// step up too, and closing from three folders deep took four taps. Here a
/// tap outside, or the scrim's dismiss action for accessibility, closes the
/// sheet whatever level it shows, as it does for every other sheet. Dragging
/// the sheet down closes it too.
class _FolderPickerRoute extends ModalBottomSheetRoute<String> {
  _FolderPickerRoute({
    required super.builder,
    required super.isScrollControlled,
    super.capturedThemes,
    super.barrierLabel,
    super.barrierOnTapHint,
    super.modalBarrierColor,
    super.anchorPoint,
  });

  void _close() {
    if (isCurrent) navigator?.pop();
  }

  @override
  Widget buildModalBarrier() {
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(child: super.buildModalBarrier()),
        Semantics(
          label: barrierLabel,
          onTapHint: barrierOnTapHint,
          onTap: _close,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _close,
          ),
        ),
      ],
    );
  }
}

/// Asks for a folder with [showSelectBookmarkFolderDialog] and runs [write]
/// with it. Completes with the folder and what [write] returned, or null when
/// the user cancelled or the write was refused.
///
/// The repository checks the destination again when it writes. When that
/// finds the folder gone (sync or an extension deleted it after the pick),
/// this says so and asks again from Mobile; any other refusal is only said.
Future<({String folderGuid, T result})?>
pickBookmarkFolderAndWrite<T extends Object>(
  BuildContext context, {
  required BookmarkFolderPickerPurpose purpose,
  required Future<T> Function(String folderGuid) write,
  Set<String> movingFolderGuids = const {},
  String? initialFolderGuid,
}) async {
  var initial = initialFolderGuid;

  while (context.mounted) {
    final folderGuid = await showSelectBookmarkFolderDialog(
      context,
      purpose: purpose,
      movingFolderGuids: movingFolderGuids,
      initialFolderGuid: initial,
    );
    if (folderGuid == null) return null;

    try {
      return (folderGuid: folderGuid, result: await write(folderGuid));
    } on BookmarkDestinationException catch (e) {
      if (!context.mounted || !_sayRefusal(context, e.check)) return null;
      initial = BookmarkRoot.mobile.id;
    }
  }

  return null;
}

/// Says why a folder was refused as a destination. Returns whether to ask
/// for another one: only when it is gone.
bool _sayRefusal(BuildContext context, BookmarkDestinationCheck check) {
  final outcome = check.describe(AppLocalizations.of(context));
  if (outcome != null) {
    ui_helper.showOutcomeMessage(context, outcome.text, failed: outcome.failed);
  }
  return check == BookmarkDestinationCheck.missing;
}

/// The folder the picker opens in: [preferred] when it exists and lies in no
/// moving folder, else its nearest ancestor that does, else Mobile. With it
/// the [path] down to it, as read to decide, or empty for the fallback to
/// Mobile.
Future<({String guid, List<BookmarkFolder> path})> _resolveStartFolder(
  BookmarksRepository repository,
  String preferred,
  Set<String> movingFolderGuids,
) async {
  final mobile = (guid: BookmarkRoot.mobile.id, path: const <BookmarkFolder>[]);
  try {
    final path = await repository.getFolderPath(preferred);
    if (path == null) return mobile;

    final blocked = path.indexWhere(
      (folder) => movingFolderGuids.contains(folder.guid),
    );
    if (blocked == -1) return (guid: preferred, path: path);
    return blocked > 0
        ? (guid: path[blocked - 1].guid, path: path.sublist(0, blocked))
        : mobile;
  } catch (e, s) {
    logger.w(
      'Resolving the folder picker start failed',
      error: e,
      stackTrace: s,
    );
    return mobile;
  }
}

/// Display order of the built-in folders on the top level: the one this
/// browser files into first.
final _rootOrder = [
  BookmarkRoot.mobile.id,
  BookmarkRoot.toolbar.id,
  BookmarkRoot.menu.id,
  BookmarkRoot.unfiled.id,
];

class _SelectBookmarkFolderSheet extends HookConsumerWidget {
  final BookmarkFolderPickerPurpose purpose;
  final Set<String> movingFolderGuids;
  final String? initialFolderGuid;

  const _SelectBookmarkFolderSheet({
    required this.purpose,
    required this.movingFolderGuids,
    required this.initialFolderGuid,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final mediaQuery = MediaQuery.of(context);

    final startFolder = useCachedFuture(
      () => _resolveStartFolder(
        ref.read(bookmarksRepositoryProvider.notifier),
        initialFolderGuid ??
            ref.read(lastFiledBookmarkFolderProvider) ??
            BookmarkRoot.mobile.id,
        movingFolderGuids,
      ),
    ).data;

    // Half the window on a phone. That leaves too little to pick from in a
    // short freeform or split-screen window, so the list gets a floor there.
    final listHeight = math.max(
      240.0,
      (mediaQuery.size.height - mediaQuery.viewInsets.bottom) * 0.5,
    );

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              purpose.title(l10n),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            // Flexible, so a window too short for the whole sheet shrinks the
            // list instead of overflowing: the height above is a preference.
            Flexible(
              child: startFolder == null
                  ? ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: listHeight),
                      child: const Center(child: CircularProgressIndicator()),
                    )
                  : _FolderBrowser(
                      startGuid: startFolder.guid,
                      startPath: startFolder.path,
                      purpose: purpose,
                      movingFolderGuids: movingFolderGuids,
                      listHeight: listHeight,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FolderBrowser extends HookConsumerWidget {
  final String startGuid;

  /// The path down to [startGuid] that the start was resolved with, known
  /// before the folder's own lookup answers.
  final List<BookmarkFolder> startPath;
  final BookmarkFolderPickerPurpose purpose;
  final Set<String> movingFolderGuids;
  final double listHeight;

  const _FolderBrowser({
    required this.startGuid,
    required this.startPath,
    required this.purpose,
    required this.movingFolderGuids,
    required this.listHeight,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final current = useState(startGuid);

    final folderAsync = ref.watch(bookmarkFolderProvider(current.value));
    final path = ref
        .watch(
          bookmarkFolderPathProvider(
            current.value,
          ).select((value) => EquatableValue(value.value)),
        )
        .value;

    // The last path that resolved. When the folder shown disappears, its own
    // path no longer resolves, and this is what says where it was. Until the
    // first lookup answers, it is the start's: Up and Back then already
    // step to the parent, not to Mobile.
    final knownPath = useRef(startPath);
    if (path != null) knownPath.value = path;

    // What the header shows: the path while it loads is the known one, cut
    // at the folder shown, so stepping up never leaves the old folder on it.
    final shownPath = path ?? _pathUpTo(knownPath.value, current.value);

    // What the sheet has to say: a refused confirm, or why it moved.
    final notice = useState<String?>(null);
    final busy = useState(false);

    void enter(String guid) {
      notice.value = null;
      current.value = guid;
    }

    // A subfolder of the one shown: its path is known at once, so the header
    // names the folder Confirm would choose before the folder's own lookup
    // answers.
    void enterChild(BookmarkFolder child) {
      final above = _pathUpTo(knownPath.value, current.value);
      if (above.lastOrNull?.guid == current.value) {
        knownPath.value = [...above, child];
      }
      enter(child.guid);
    }

    /// The nearest folder above [guid] on the last known path, or Mobile.
    String ancestorOf(String guid) {
      final known = knownPath.value;
      final index = known.indexWhere((folder) => folder.guid == guid);
      final above = index == -1 ? known : known.sublist(0, index);
      return above.lastOrNull?.guid ?? BookmarkRoot.mobile.id;
    }

    // The folder shown was deleted or moved out of reach while the sheet was
    // open: step up to the nearest ancestor that is still there. After the
    // frame: hooks run effects during build, and changing the folder there
    // would leave this build watching the one that is gone.
    final gone = folderAsync.hasValue && folderAsync.value == null;
    useEffect(() {
      if (!gone) return null;
      final goneGuid = current.value;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted || current.value != goneGuid) return;
        current.value = ancestorOf(goneGuid);
        notice.value = l10n.bookmarks_pickerFolderGone;
      });
      return null;
    }, [gone, current.value]);

    final atRoot = current.value == BookmarkRoot.root.id;

    // Confirm chooses the folder shown, so it waits while the header still
    // ends elsewhere: a folder just created, entered before its path is read.
    final pathShown = shownPath.lastOrNull?.guid == current.value;

    final subfolders = (folderAsync.value?.children ?? const <BookmarkItem>[])
        .whereType<BookmarkFolder>()
        .where((folder) => !movingFolderGuids.contains(folder.guid))
        .toList();
    if (atRoot) {
      int rank(BookmarkFolder folder) {
        final index = _rootOrder.indexOf(folder.guid);
        return index == -1 ? _rootOrder.length : index;
      }

      subfolders.sort((a, b) => rank(a).compareTo(rank(b)));
    }

    Future<void> createFolder() async {
      // The folder shown when New Folder was tapped. Sync can delete it while
      // the name is typed, and the sheet then steps elsewhere; the folder is
      // created where the user asked or not at all.
      final parent = current.value;
      final name = await showNewBookmarkFolderDialog(context);
      if (name == null || !context.mounted) return;

      final repository = ref.read(bookmarksRepositoryProvider.notifier);
      busy.value = true;
      try {
        final guid = await repository.addFolder(
          parentGuid: parent,
          title: name,
          // The same check the confirm makes, moving folders included: a
          // folder created inside one of them could never be chosen.
          movingFolderGuids: movingFolderGuids,
        );
        if (context.mounted) enter(guid);
      } on BookmarkDestinationException catch (e) {
        if (context.mounted) {
          notice.value = e.check.describe(l10n)?.text;
          if (e.check == BookmarkDestinationCheck.missing &&
              current.value == parent) {
            current.value = ancestorOf(parent);
          }
        }
      } catch (e, s) {
        logger.e('Creating a bookmark folder failed', error: e, stackTrace: s);
        if (context.mounted) notice.value = l10n.bookmarks_newFolderFailed;
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    Future<void> confirm() async {
      final target = current.value;
      final route = ModalRoute.of(context);
      final repository = ref.read(bookmarksRepositoryProvider.notifier);
      busy.value = true;
      final BookmarkDestinationCheck check;
      try {
        check = await repository.checkDestination(
          target,
          movingFolderGuids: movingFolderGuids,
        );
      } catch (e, s) {
        logger.e('Checking a bookmark folder failed', error: e, stackTrace: s);
        if (context.mounted) {
          notice.value = l10n.bookmarks_loadFoldersFailedTitle;
        }
        return;
      } finally {
        if (context.mounted) busy.value = false;
      }
      // The answer is for the folder shown when Confirm was tapped, on a sheet
      // still open. A sheet cancelled meanwhile stays mounted while it animates
      // out, and popping then would close the screen underneath; a sheet
      // that moved to another folder waits for its own confirm.
      if (!context.mounted ||
          route == null ||
          !route.isCurrent ||
          current.value != target) {
        return;
      }

      if (check == BookmarkDestinationCheck.ok) {
        route.navigator?.pop(target);
        return;
      }

      notice.value = check.describe(l10n)?.text;
      if (check == BookmarkDestinationCheck.missing) {
        current.value = BookmarkRoot.mobile.id;
      }
    }

    return SheetLevelScope(
      // Back steps up a level; only on the top level does it close the sheet.
      atRoot: atRoot,
      onStepUp: () => enter(ancestorOf(current.value)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PathHeader(
            path: shownPath,
            currentGuid: current.value,
            onUp: atRoot ? null : () => enter(ancestorOf(current.value)),
            onSelect: enter,
          ),
          const Divider(height: 1),
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: listHeight),
              child: folderAsync.when(
                skipLoadingOnReload: true,
                data: (folder) {
                  if (folder == null) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (subfolders.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          l10n.bookmarks_pickerNoSubfolders,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    );
                  }
                  return FadingScroll(
                    fadingSize: 25,
                    builder: (context, controller) => ListView.builder(
                      controller: controller,
                      itemCount: subfolders.length,
                      itemBuilder: (context, index) {
                        final subfolder = subfolders[index];
                        return ListTile(
                          key: ValueKey(subfolder.guid),
                          leading: const Icon(MdiIcons.folder),
                          title: Text(subfolder.displayTitle(context)),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => enterChild(subfolder),
                        );
                      },
                    ),
                  );
                },
                error: (error, stackTrace) => Center(
                  child: FailureWidget(
                    title: l10n.bookmarks_loadFoldersFailedTitle,
                    exception: error,
                    onRetry: () =>
                        ref.invalidate(bookmarkFolderProvider(current.value)),
                  ),
                ),
                loading: () => const Center(child: CircularProgressIndicator()),
              ),
            ),
          ),
          const Divider(height: 1),
          if (notice.value != null || atRoot)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                notice.value ?? l10n.bookmarks_pickerRootHint,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          const SizedBox(height: 12),
          // One line where it fits; on a narrow phone, or with a long
          // translation, the buttons stack instead of running off the edge.
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.end,
            overflowSpacing: 4,
            children: [
              TextButton.icon(
                onPressed: atRoot || busy.value ? null : createFolder,
                icon: const Icon(MdiIcons.folderPlus),
                label: Text(l10n.bookmarks_newFolderTitle),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(l10n.common_cancel),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: atRoot || busy.value || gone || !pathShown
                        ? null
                        : confirm,
                    child: Text(purpose.confirmLabel(l10n)),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// [path] up to and including [guid], or all of it when [guid] is not on it.
List<BookmarkFolder> _pathUpTo(List<BookmarkFolder> path, String guid) {
  final index = path.indexWhere((folder) => folder.guid == guid);
  return index == -1 ? path : path.sublist(0, index + 1);
}

/// The way back up: an Up button and the path, each folder on it tappable.
class _PathHeader extends StatelessWidget {
  final List<BookmarkFolder> path;
  final String currentGuid;
  final VoidCallback? onUp;
  final void Function(String guid) onSelect;

  const _PathHeader({
    required this.path,
    required this.currentGuid,
    required this.onUp,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Row(
      children: [
        IconButton(
          tooltip: l10n.bookmarks_pickerUp,
          onPressed: onUp,
          icon: const Icon(Icons.arrow_upward),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              // The end of the path is where the user is.
              reverse: true,
              // At least as wide as the header, so a path that fits starts
              // next to the Up button: reversed, it would sit at the far end.
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: constraints.maxWidth),
                child: Row(
                  children: [
                    for (final (index, folder) in path.indexed) ...[
                      if (index > 0) const Icon(Icons.chevron_right, size: 18),
                      if (folder.guid == currentGuid)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Text(
                            folder.displayTitle(context),
                            style: textTheme.titleSmall,
                          ),
                        )
                      else
                        TextButton(
                          onPressed: () => onSelect(folder.guid),
                          child: Text(folder.displayTitle(context)),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// What an editor does when its save was refused for its folder: says why,
/// and when the folder is gone, asks for another one from Mobile and puts it
/// in [folderGuid]. The user then saves again.
Future<void> repickAfterRefusedDestination(
  BuildContext context,
  BookmarkDestinationException refusal,
  ValueNotifier<String> folderGuid, {
  Set<String> movingFolderGuids = const {},
}) async {
  if (!_sayRefusal(context, refusal.check)) return;

  final picked = await showSelectBookmarkFolderDialog(
    context,
    purpose: BookmarkFolderPickerPurpose.select,
    movingFolderGuids: movingFolderGuids,
    initialFolderGuid: BookmarkRoot.mobile.id,
  );
  // The editor owning [folderGuid] may have closed meanwhile.
  if (picked != null && context.mounted) folderGuid.value = picked;
}

/// The folder a new bookmark or folder starts in: [preferred] when given, else
/// [lastFiled], falling back to Mobile once [check] finds that one gone.
ValueNotifier<String> useFilingFolder({
  required String? preferred,
  required String? lastFiled,
  required Future<BookmarkDestinationCheck> Function(String guid) check,
}) {
  final fromLastFiled = preferred == null ? lastFiled : null;
  final folder = useState(preferred ?? fromLastFiled ?? BookmarkRoot.mobile.id);

  useEffect(() {
    if (fromLastFiled == null) return null;
    var active = true;
    unawaited(
      check(fromLastFiled).then((result) {
        if (active &&
            result != BookmarkDestinationCheck.ok &&
            folder.value == fromLastFiled) {
          folder.value = BookmarkRoot.mobile.id;
        }
      }, onError: (Object _) {}),
    );
    return () => active = false;
  }, const []);

  return folder;
}

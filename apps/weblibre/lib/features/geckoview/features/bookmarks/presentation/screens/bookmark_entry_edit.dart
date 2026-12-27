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
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_item.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_write_result.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/last_filed_folder.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/repositories/bookmarks.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/dialogs/select_bookmark_folder_dialog.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_undo.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/widgets/bookmark_folder_field.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/utils/form_validators.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;
import 'package:weblibre/utils/uri_input_parser.dart';

class BookmarkEntryEditScreen extends HookConsumerWidget {
  final BookmarkInfo? initialInfo;
  final BookmarkEntry? existingEntry;

  const BookmarkEntryEditScreen({
    super.key,
    required this.existingEntry,
    required this.initialInfo,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final formKey = useMemoized(() => GlobalKey<FormState>());
    final repository = ref.read(bookmarksRepositoryProvider.notifier);

    final nameTextController = useTextEditingController(
      text: initialInfo?.title ?? existingEntry?.title,
    );
    final urlTextController = useTextEditingController(
      text: initialInfo?.url ?? existingEntry?.url.toString(),
    );

    final parentGuid = useFilingFolder(
      preferred: initialInfo?.parentGuid ?? existingEntry?.parentGuid,
      lastFiled: useMemoized(() => ref.read(lastFiledBookmarkFolderProvider)),
      check: repository.checkDestination,
    );

    // An address left as it was is not checked, nor written again. A synced or
    // imported bookmark can hold one that could not be typed here (a
    // bookmarklet, an `about:` page), and still be renamed or moved.
    bool urlUnchanged() =>
        existingEntry != null &&
        urlTextController.text == existingEntry!.url.toString();

    final addToTop = useState(false);

    // While a save or delete runs, nothing else may start: the folder picker
    // opened meanwhile would be what the finished save closes, and a second
    // save would add a second copy.
    final busy = useState(false);

    // This editor's own route, and only while it is on top: popping whatever
    // is on top could close a sheet instead and leave the editor open over a
    // write that went through.
    void close(ModalRoute<Object?>? route) {
      if (route != null && route.isCurrent) route.navigator?.pop();
    }

    Future<void> save() async {
      if (!(formKey.currentState?.validate() ?? false)) return;

      final entry = existingEntry;
      final Uri newUrl;
      if (entry != null && urlUnchanged()) {
        newUrl = entry.url;
      } else {
        final parsedUrl = parseValidatedUrl(
          urlTextController.text,
          eagerParsing: true,
          onlyHttpProtocol: true,
        );
        if (parsedUrl == null) return;
        newUrl = redactUriCredentials(parsedUrl);
      }

      final folder = parentGuid.value;
      final route = ModalRoute.of(context);
      // Read before the writes: the screen may be gone once they finish.
      final lastFiled = ref.read(lastFiledBookmarkFolderProvider.notifier);
      busy.value = true;
      try {
        if (entry != null) {
          final moved = folder != entry.parentGuid;
          await repository.editBookmark(
            guid: entry.guid,
            title: (nameTextController.text != entry.title)
                ? nameTextController.text
                : null,
            parentGuid: moved ? folder : null,
            url: (newUrl != entry.url) ? newUrl : null,
          );
          if (moved) {
            lastFiled.remember(folder);
          }
        } else {
          await repository.addBookmark(
            parentGuid: folder,
            title: nameTextController.text,
            url: newUrl,
            position: addToTop.value ? 0 : null,
          );
          lastFiled.remember(folder);
        }
      } on BookmarkDestinationException catch (refusal) {
        if (context.mounted) {
          await repickAfterRefusedDestination(context, refusal, parentGuid);
        }
        return;
      } catch (e, s) {
        // The editor stays open with what was typed, to try again.
        logger.e('Saving a bookmark failed', error: e, stackTrace: s);
        if (context.mounted) {
          ui_helper.showErrorMessage(context, l10n.bookmarks_saveFailed);
        }
        return;
      } finally {
        if (context.mounted) busy.value = false;
      }

      close(route);
    }

    return Scaffold(
      appBar: AppBar(
        title: (existingEntry != null)
            ? Text(l10n.bookmarks_editBookmarkTitle)
            : Text(l10n.bookmarks_createBookmarkTitle),
        actions: [
          IconButton(
            tooltip: l10n.common_save,
            onPressed: busy.value ? null : save,
            icon: const Icon(Icons.check),
          ),
        ],
      ),
      body: SafeArea(
        child: Form(
          key: formKey,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12.0),
            child: ListView(
              // Room for the first field's label, which sits on its outline.
              padding: const EdgeInsets.only(top: 8),
              children: [
                TextFormField(
                  controller: nameTextController,
                  decoration: InputDecoration(
                    label: Text(l10n.bookmarks_fieldNameLabel),
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                  ),
                  minLines: 1,
                  maxLines: 3,
                  validator: (value) => validateRequired(value, l10n: l10n),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: urlTextController,
                  keyboardType: TextInputType.url,
                  minLines: 1,
                  maxLines: 10,
                  decoration: InputDecoration(
                    label: Text(l10n.bookmarks_fieldUrlLabel),
                    hintText: 'https://example.com/',
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                  ),
                  validator: (value) {
                    if (urlUnchanged()) return null;
                    return validateUrl(
                      value,
                      onlyHttpProtocol: true,
                      eagerParsing: true,
                      l10n: l10n,
                    );
                  },
                ),
                const SizedBox(height: 16),
                BookmarkFolderField(
                  folderGuid: parentGuid,
                  enabled: !busy.value,
                ),
                if (existingEntry == null) ...[
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(l10n.bookmarks_addToTop),
                    value: addToTop.value,
                    onChanged: (value) => addToTop.value = value,
                  ),
                ],
                const SizedBox(height: 16),
                if (existingEntry case final entry?)
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(
                          color: Theme.of(context).colorScheme.error,
                        ),
                        foregroundColor: Theme.of(context).colorScheme.error,
                        iconColor: Theme.of(context).colorScheme.error,
                      ),
                      label: Text(l10n.common_delete),
                      icon: const Icon(MdiIcons.bookmarkRemove),
                      // No confirmation: the delete can be undone from the
                      // snackbar, which outlives this screen.
                      onPressed: busy.value
                          ? null
                          : () async {
                              final route = ModalRoute.of(context);
                              busy.value = true;
                              final BookmarkEntryRestorePoint? point;
                              try {
                                point = await deleteBookmarkEntriesWithUndo(
                                  repository,
                                  rootNavigatorHost(context),
                                  [entry.guid],
                                  message: (l10n, count) => l10n
                                      .bookmarks_deletedBookmarksCount(count),
                                );
                              } finally {
                                if (context.mounted) busy.value = false;
                              }
                              // A failed delete keeps the editor open, so
                              // nothing typed into it is lost. A bookmark that
                              // was already gone closes it: there is nothing
                              // left to edit.
                              if (point != null && point.failed == 0) {
                                close(route);
                              }
                            },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

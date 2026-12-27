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
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_item.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_write_result.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/last_filed_folder.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/repositories/bookmarks.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/dialogs/select_bookmark_folder_dialog.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_list_actions.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/widgets/bookmark_folder_field.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/utils/form_validators.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

class BookmarkFolderEditScreen extends HookConsumerWidget {
  final String? parentGuid;
  final BookmarkFolder? folder;

  const BookmarkFolderEditScreen({
    super.key,
    required this.folder,
    this.parentGuid,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final formKey = useMemoized(() => GlobalKey<FormState>());
    final nameTextController = useTextEditingController(text: folder?.title);
    final repository = ref.read(bookmarksRepositoryProvider.notifier);

    final currentParentGuid = useFilingFolder(
      preferred: parentGuid ?? folder?.parentGuid,
      lastFiled: useMemoized(() => ref.read(lastFiledBookmarkFolderProvider)),
      check: repository.checkDestination,
    );

    final addToTop = useState(false);

    // Check if this is a bookmark root folder (these cannot be moved)
    final isBookmarkRoot =
        folder != null && bookmarkRootIds.contains(folder!.guid);

    // The folder being edited cannot go inside itself.
    final movingFolderGuids = {?folder?.guid};

    // While a save or delete runs, nothing else may start: the folder picker
    // opened meanwhile would be what the finished save closes, and a second
    // save would create a second folder.
    final busy = useState(false);

    // This editor's own route, and only while it is on top: popping whatever
    // is on top could close a sheet instead and leave the editor open over a
    // write that went through.
    void close(ModalRoute<Object?>? route) {
      if (route != null && route.isCurrent) route.navigator?.pop();
    }

    Future<void> save() async {
      if (!(formKey.currentState?.validate() ?? false)) return;

      final existing = folder;
      final target = currentParentGuid.value;
      final route = ModalRoute.of(context);
      // Read before the writes: the screen may be gone once they finish.
      final lastFiled = ref.read(lastFiledBookmarkFolderProvider.notifier);
      busy.value = true;
      try {
        if (existing != null) {
          final moved = !isBookmarkRoot && target != existing.parentGuid;
          await repository.editFolder(
            guid: existing.guid,
            title: (nameTextController.text != existing.title)
                ? nameTextController.text
                : null,
            parentGuid: moved ? target : null,
          );
          if (moved) {
            lastFiled.remember(target);
          }
        } else {
          await repository.addFolder(
            parentGuid: target,
            title: nameTextController.text,
            position: addToTop.value ? 0 : null,
          );
          lastFiled.remember(target);
        }
      } on BookmarkDestinationException catch (refusal) {
        if (context.mounted) {
          await repickAfterRefusedDestination(
            context,
            refusal,
            currentParentGuid,
            movingFolderGuids: movingFolderGuids,
          );
        }
        return;
      } catch (e, s) {
        // The editor stays open with what was typed, to try again.
        logger.e('Saving a bookmark folder failed', error: e, stackTrace: s);
        if (context.mounted) {
          ui_helper.showErrorMessage(context, l10n.bookmarks_saveFolderFailed);
        }
        return;
      } finally {
        if (context.mounted) busy.value = false;
      }

      close(route);
    }

    Future<void> delete(BookmarkFolder existing) async {
      final route = ModalRoute.of(context);
      busy.value = true;
      final bool deleted;
      try {
        deleted = await deleteBookmarkFolder(context, ref.read, existing);
      } finally {
        if (context.mounted) busy.value = false;
      }
      if (deleted) close(route);
    }

    return Scaffold(
      appBar: AppBar(
        title: (folder != null)
            ? Text(l10n.bookmarks_editFolderTitle)
            : Text(l10n.bookmarks_createFolderTitle),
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
                  validator: (value) => validateRequired(value, l10n: l10n),
                ),
                const SizedBox(height: 16),
                if (!isBookmarkRoot) ...[
                  BookmarkFolderField(
                    folderGuid: currentParentGuid,
                    movingFolderGuids: movingFolderGuids,
                    enabled: !busy.value,
                  ),
                  if (folder == null) ...[
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(l10n.bookmarks_addToTop),
                      value: addToTop.value,
                      onChanged: (value) => addToTop.value = value,
                    ),
                  ],
                  const SizedBox(height: 16),
                ],
                if (folder case final existing? when !isBookmarkRoot)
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
                      icon: const Icon(Icons.delete),
                      onPressed: busy.value ? null : () => delete(existing),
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

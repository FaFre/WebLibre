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
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/design/display_features.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

/// Asks for the name of a folder the picker creates. Completes with the
/// trimmed name, or null when cancelled.
///
/// A dialog of its own rather than a field in the picker, so the keyboard
/// covers this and never squeezes the folder list.
Future<String?> showNewBookmarkFolderDialog(BuildContext context) {
  return showDialog<String>(
    context: context,
    anchorPoint: preferredAnchorPoint(MediaQuery.of(context)),
    builder: (context) => const _NewBookmarkFolderDialog(),
  );
}

class _NewBookmarkFolderDialog extends HookWidget {
  const _NewBookmarkFolderDialog();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final controller = useTextEditingController();
    final name = useValueListenable(controller).text.trim();

    void submit() {
      if (name.isNotEmpty) Navigator.pop(context, name);
    }

    return AlertDialog(
      title: Text(l10n.bookmarks_newFolderTitle),
      content: TextField(
        controller: controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          labelText: l10n.bookmarks_fieldNameLabel,
          helperText: l10n.bookmarks_newFolderCreatedImmediately,
          helperMaxLines: 3,
        ),
        onSubmitted: (_) => submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.common_cancel),
        ),
        TextButton(
          onPressed: name.isEmpty ? null : submit,
          child: Text(l10n.bookmarks_newFolderCreate),
        ),
      ],
    );
  }
}

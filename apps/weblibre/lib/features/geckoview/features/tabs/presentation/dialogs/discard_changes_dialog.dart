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

import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/design/display_features.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

enum DiscardChangesChoice { discard, save }

Future<DiscardChangesChoice?> showDiscardChangesDialog(BuildContext context) {
  return showDialog<DiscardChangesChoice?>(
    context: context,
    anchorPoint: preferredAnchorPoint(MediaQuery.of(context)),
    builder: (BuildContext context) {
      final l10n = AppLocalizations.of(context);

      return AlertDialog(
        icon: const Icon(Icons.warning),
        title: Text(l10n.tabs_unsavedChangesTitle),
        content: Text(l10n.tabs_unsavedChangesConfirm),
        actions: <Widget>[
          TextButton(
            onPressed: () {
              Navigator.pop(context);
            },
            child: Text(l10n.common_cancel),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context, DiscardChangesChoice.discard);
            },
            child: Text(l10n.common_discard),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context, DiscardChangesChoice.save);
            },
            child: Text(l10n.common_save),
          ),
        ],
      );
    },
  );
}

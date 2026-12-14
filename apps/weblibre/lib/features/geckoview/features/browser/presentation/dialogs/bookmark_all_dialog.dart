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

import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/design/display_features.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

enum BookmarkAllChoice { fast, detailed }

/// Dialog to select between fast (automatic) or detailed (one-by-one) bookmark import.
Future<BookmarkAllChoice?> showBookmarkAllDialog(BuildContext context) {
  return showDialog<BookmarkAllChoice>(
    context: context,
    anchorPoint: preferredAnchorPoint(MediaQuery.of(context)),
    builder: (context) {
      final l10n = AppLocalizations.of(context);

      return SimpleDialog(
        title: Text(l10n.browser_bookmarkAllTitle),
        children: [
          ListTile(
            leading: const Icon(MdiIcons.fastForward),
            title: Text(l10n.browser_bookmarkAllFastTitle),
            subtitle: Text(l10n.browser_bookmarkAllFastSubtitle),
            onTap: () {
              Navigator.of(context).pop(BookmarkAllChoice.fast);
            },
          ),
          ListTile(
            leading: const Icon(MdiIcons.stepForward),
            title: Text(l10n.browser_bookmarkAllDetailedTitle),
            subtitle: Text(l10n.browser_bookmarkAllDetailedSubtitle),
            onTap: () {
              Navigator.of(context).pop(BookmarkAllChoice.detailed);
            },
          ),
        ],
      );
    },
  );
}

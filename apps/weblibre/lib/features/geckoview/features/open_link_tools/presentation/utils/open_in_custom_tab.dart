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
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart'
    show GeckoBrowserService;
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/utils/ui_helper.dart';
import 'package:weblibre/utils/uri_input_parser.dart';
import 'package:weblibre/utils/uri_policy.dart';

Future<void> openInPrivateCustomTab(BuildContext context, String url) async {
  try {
    final parsedUrl = parseUserInputUrl(
      url,
      policy: SchemePolicy.internalIntent,
      allowSchemelessHosts: true,
      enforceMaxInputLength: true,
    );
    if (parsedUrl == null) {
      if (context.mounted) {
        showErrorMessage(
          context,
          AppLocalizations.of(context).openLinkTools_couldNotOpenLink(url),
        );
      }
      return;
    }

    // Private: never recorded, and opened for no container.
    await GeckoBrowserService().openInCustomTab(
      url: parsedUrl,
      private: true,
      containerIds: const [],
      excludeFromHistory: false,
      exclusionOrder: null,
    );
  } catch (e) {
    if (context.mounted) {
      showErrorMessage(
        context,
        AppLocalizations.of(context).openLinkTools_couldNotOpenLink(url),
      );
    }
  }
}

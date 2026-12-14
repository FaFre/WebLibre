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
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/features/contextmenu/extensions/hit_result.dart';
import 'package:weblibre/features/geckoview/features/contextmenu/presentation/utils/context_menu_source.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

class SaveFile extends HookConsumerWidget {
  final HitResult hitResult;

  /// The tab the long press happened in.
  final String sourceTabId;

  const SaveFile({
    super.key,
    required this.hitResult,
    required this.sourceTabId,
  });

  static bool isSupported(HitResult hitResult) {
    return hitResult.isVideoAudio() || hitResult.isFile();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);

    return ListTile(
      leading: const Icon(MdiIcons.fileDownload),
      title: Text(l10n.contextmenu_saveFile),
      onTap: () async {
        final currentTab = readContextMenuSourceTab(ref, sourceTabId);
        final url = hitResult.tryGetLink();

        if (currentTab != null && url != null) {
          await GeckoDownloadsService().requestDownload(
            currentTab.id,
            url: url,
            skipConfirmation: true,
            isPrivate: currentTab.tabMode is PrivateTabMode,
            referrerUrl: currentTab.url,
          );

          if (context.mounted) {
            context.pop();
          }
        }
      },
    );
  }
}

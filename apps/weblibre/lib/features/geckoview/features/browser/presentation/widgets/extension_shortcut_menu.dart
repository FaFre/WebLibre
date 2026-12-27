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
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/addons/domain/providers.dart';
import 'package:weblibre/features/geckoview/domain/providers.dart';
import 'package:weblibre/features/geckoview/domain/providers/web_extensions_state.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/extension_badge_icon.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/app_menu.dart';

class ExtensionShortcutMenu extends HookConsumerWidget {
  final Widget child;
  final MenuController controller;

  const ExtensionShortcutMenu({
    super.key,
    required this.child,
    required this.controller,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final pinnedIds = ref.watch(pinnedAddonIdsProvider);
    final browserExtensions = ref
        .watch(
          webExtensionsStateProvider(
            WebExtensionActionType.browser,
          ).select((value) => EquatableValue(value.values.toList())),
        )
        .value;
    final unpinnedBrowserExtensions = browserExtensions
        .where(
          (extension) =>
              extension.enabled && !pinnedIds.contains(extension.extensionId),
        )
        .toList();

    return AppMenuAnchor(
      controller: controller,
      builder: (context, controller, child) {
        return child!;
      },
      menuChildren: [
        ...unpinnedBrowserExtensions.map(
          (extension) => MenuItemButton(
            onPressed: () async {
              //Use parents .ref because after onPressed this consumer gets disposed already
              await ref
                  .read(addonServiceProvider)
                  .invokeAddonAction(
                    extension.extensionId,
                    WebExtensionActionType.browser,
                  );
            },
            leadingIcon: Padding(
              padding: const EdgeInsets.only(top: 4.0),
              child: ExtensionBadgeIcon(extension),
            ),
            child: Text(extension.title ?? ''),
          ),
        ),
        if (unpinnedBrowserExtensions.isNotEmpty) const Divider(),
        MenuItemButton(
          onPressed: () async {
            await const AddonManagerRoute().push<void>(context);
          },
          leadingIcon: const Icon(MdiIcons.puzzleEdit),
          child: Text(l10n.browser_menuManageExtensions),
        ),
      ],
      child: Visibility(
        visible: browserExtensions.any((extension) => extension.enabled),
        child: child,
      ),
    );
  }
}

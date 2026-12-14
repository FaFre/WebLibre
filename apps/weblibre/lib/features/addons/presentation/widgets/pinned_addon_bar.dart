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
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/addons/domain/providers.dart';
import 'package:weblibre/features/geckoview/domain/providers.dart';
import 'package:weblibre/features/geckoview/domain/providers/web_extensions_state.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/extension_badge_icon.dart';

class PinnedAddonBar extends ConsumerWidget {
  const PinnedAddonBar({super.key, this.axis = Axis.horizontal});

  /// Layout direction. Vertical stacks the pinned add-on icons for the side
  /// rail; horizontal is the standard top/bottom bar layout.
  final Axis axis;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pinnedIds = ref.watch(pinnedAddonIdsProvider);
    final extensions = ref
        .watch(
          webExtensionsStateProvider(
            WebExtensionActionType.browser,
          ).select((value) => EquatableValue(value.values.toList())),
        )
        .value;
    if (pinnedIds.isEmpty) return const SizedBox.shrink();

    final pinned = extensions
        .where((e) => e.enabled && pinnedIds.contains(e.extensionId))
        .toList();
    if (pinned.isEmpty) return const SizedBox.shrink();

    final isVertical = axis == Axis.vertical;

    final items = [
      for (final extension in pinned)
        InkResponse(
          radius: 22,
          onTap: () async {
            await ref
                .read(addonServiceProvider)
                .invokeAddonAction(
                  extension.extensionId,
                  WebExtensionActionType.browser,
                );
          },
          onLongPress: () async {
            await AddonDetailsRoute(
              addonId: extension.extensionId,
            ).push<void>(context);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 8.0),
            child: ExtensionBadgeIcon(extension),
          ),
        ),
    ];

    if (isVertical) {
      // On the narrow rail, stack the pinned icons and let them scroll if they
      // exceed the available height.
      return SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: items),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(right: 6.0),
      child: Row(mainAxisSize: MainAxisSize.min, children: items),
    );
  }
}

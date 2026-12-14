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
import 'dart:convert';

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_selection_result.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/selected_container.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/widgets/container_chip_content.dart';
import 'package:weblibre/features/geckoview/features/tabs/utils/container_colors.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

/// A compact container selector that displays only the currently selected
/// container (or "unassigned" if none selected) without counts.
/// Tapping opens the container selection screen.
/// Long pressing opens the edit screen for the selected container.
class CompactContainerSelector extends ConsumerWidget {
  final ContainerData? selectedContainer;
  final Future<void> Function(ContainerSelectionResult selection)?
  onSelectionChanged;
  final bool emphasizeSelection;

  const CompactContainerSelector({
    super.key,
    this.selectedContainer,
    this.onSelectionChanged,
    this.emphasizeSelection = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final containerUiEnabled = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (settings) => settings.containerEntryPointsShown,
      ),
    );
    // A selected container keeps its way out while the container UI is
    // hidden (P5): the selector is how the user leaves it.
    if (!containerUiEnabled && selectedContainer == null) {
      return const SizedBox.shrink();
    }

    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final isSelected = selectedContainer != null;
    final accentColor = selectedContainer?.color ?? colorScheme.primary;
    final showSelectedHighlight = isSelected && emphasizeSelection;
    final palette = ContainerColors.palette(
      context,
      accentColor,
      useCustomColor: selectedContainer?.metadata.useCustomColor ?? false,
    );

    // While containers are hidden only the way out is offered: tapping leaves
    // the container, without the selection screen, which is hidden with them.
    final exitOnly = !containerUiEnabled;

    return GestureDetector(
      onLongPress: isSelected && !exitOnly
          ? () async {
              await ContainerEditRoute(
                containerData: jsonEncode(selectedContainer!.toJson()),
              ).push(context);
            }
          : null,
      child: FilterChip(
        avatar: isSelected
            ? buildContainerChipAvatar(
                context,
                selectedContainer!,
                showSelectedHighlight,
              )
            : null,
        label: isSelected
            ? buildContainerChipLabel(
                context,
                selectedContainer!,
                showSelectedHighlight,
              )
            : Text(l10n.tabs_unassignedTitle),
        color: WidgetStatePropertyAll(
          isSelected
              ? (showSelectedHighlight
                    ? palette.selectedBackgroundColor
                    : palette.backgroundColor)
              : colorScheme.surfaceContainer,
        ),
        side: isSelected
            ? (showSelectedHighlight
                  ? palette.selectedBorderSide
                  : palette.borderSide)
            : BorderSide(
                color: colorScheme.outlineVariant.withValues(alpha: 0.4),
              ),
        selected: false,
        showCheckmark: false,
        onSelected: (_) async {
          final selection = exitOnly
              ? const ContainerSelectionUnassigned()
              : await const ContainerSelectionRoute()
                    .push<ContainerSelectionResult?>(context);
          if (selection == null) {
            return;
          }

          if (onSelectionChanged != null) {
            await onSelectionChanged!(selection);
            return;
          }

          switch (selection) {
            case ContainerSelectionSelected(:final containerId):
              await ref
                  .read(selectedContainerProvider.notifier)
                  .setContainerId(containerId);
            case ContainerSelectionUnassigned():
              ref.read(selectedContainerProvider.notifier).clearContainer();
          }
        },
      ),
    );
  }
}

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
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/features/search/domain/providers/search_module_order.dart';
import 'package:weblibre/features/geckoview/features/search/domain/providers/search_modules_view.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/utils/search_module_type_l10n.dart';
import 'package:weblibre/features/settings/presentation/controllers/save_settings.dart';
import 'package:weblibre/features/settings/presentation/utils/home_search_bar_placement_l10n.dart';
import 'package:weblibre/features/settings/presentation/utils/search_field_placement_l10n.dart';
import 'package:weblibre/features/settings/presentation/widgets/settings_detail.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

/// Reorders and toggles the sections of one [ModuleSurface].
///
/// One screen serves every surface — the surface only decides which saved list
/// is edited — mirroring how `ContextualToolbarSettingsScreen` serves both
/// toolbars.
class ModuleSurfaceSettingsScreen extends HookConsumerWidget {
  final ModuleSurface surface;
  final String title;

  const ModuleSurfaceSettingsScreen({
    super.key,
    this.surface = ModuleSurface.home,
    required this.title,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    // Modules that follow a hidden feature are left out, not switched off:
    // the drawn surface skips them anyway, so a switch here would do nothing.
    final shownFeatures = ref.watch(displayedShownFeaturesProvider);
    final order = ref.watch(editedModuleOrderProvider(surface));
    final entries = [
      for (final entry in order)
        if (isSearchModuleFeatureShown(entry.type, shownFeatures)) entry,
    ];
    final notifier = ref.read(editedModuleOrderProvider(surface).notifier);
    final colorScheme = Theme.of(context).colorScheme;

    return SettingsCustomScrollScaffold(
      title: title,
      actions: [
        MenuAnchor(
          menuChildren: [
            MenuItemButton(
              onPressed: notifier.resetToDefaults,
              child: Text(l10n.settings_actionResetToDefaults),
            ),
          ],
          builder: (context, controller, child) => IconButton(
            icon: const Icon(Icons.more_vert),
            onPressed: () =>
                controller.isOpen ? controller.close() : controller.open(),
          ),
        ),
      ],
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Text(
              l10n.settings_moduleSurfaceHint,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        // Fixed, above the draggable list: the search bar is chrome, not a
        // section — it is pinned, it cannot be reordered against the sections
        // below it, and it can never be switched off, only moved. It sits here
        // anyway because this screen is where users come looking after
        // discovering the home page is configurable.
        if (surface == ModuleSurface.home)
          const SliverToBoxAdapter(child: _HomeSearchBarRow()),
        // The new tab page's field moves too, and where it sits decides which
        // end of this list is nearest to it.
        if (surface == ModuleSurface.newTab)
          const SliverToBoxAdapter(child: _SearchFieldRow()),
        SliverReorderableList(
          itemCount: entries.length,
          onReorderItem: (oldIndex, newIndex) => notifier.reorderShown(
            [for (final entry in entries) entry.type],
            oldIndex,
            newIndex,
          ),
          itemBuilder: (context, index) {
            final entry = entries[index];

            return Material(
              key: ValueKey(entry.type),
              color: Colors.transparent,
              child: ListTile(
                title: Text(
                  entry.type.label(context),
                  style: TextStyle(
                    color: entry.visible ? null : colorScheme.onSurfaceVariant,
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Switch.adaptive(
                      value: entry.visible,
                      onChanged: (_) => notifier.toggleVisibility(entry.type),
                    ),
                    const SizedBox(width: 8),
                    ReorderableDragStartListener(
                      index: index,
                      child: Icon(
                        Icons.drag_handle,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

/// Where the home surface's search entry sits, as a one-tap menu.
///
/// Shows the resolved placement rather than the stored one, so "Follow the tab
/// bar" reads as the position it actually produces.
class _HomeSearchBarRow extends ConsumerWidget {
  const _HomeSearchBarRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(storedGeneralSettingsProvider);
    final stored = settings.homeSearchBarPlacement;
    final resolved = ref.watch(displayedHomeSearchBarPlacementProvider);

    return MenuAnchor(
      menuChildren: [
        for (final placement in HomeSearchBarPlacement.values)
          MenuItemButton(
            leadingIcon: Icon(
              placement == stored
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
            ),
            onPressed: () async {
              await ref
                  .read(saveGeneralSettingsControllerProvider.notifier)
                  .save((s) => s.copyWith.homeSearchBarPlacement(placement));
            },
            child: Text(placement.label(context)),
          ),
      ],
      builder: (context, controller, child) => ListTile(
        leading: const Icon(Icons.search),
        title: Text(l10n.settings_homeSearchBarRowTitle),
        subtitle: Text(
          stored == HomeSearchBarPlacement.auto
              ? l10n.settings_currentlyResolvesTo(
                  stored.label(context),
                  resolved.label(context),
                )
              : stored.label(context),
        ),
        trailing: const Icon(Icons.arrow_drop_down),
        onTap: () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}

/// Where the new tab page's input field sits, as a one-tap menu. Shows what
/// "Follow the tab bar" currently resolves to, like [_HomeSearchBarRow].
class _SearchFieldRow extends ConsumerWidget {
  const _SearchFieldRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final stored = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.searchFieldPlacement),
    );
    final resolved = ref.watch(displayedSearchFieldPlacementProvider);

    return MenuAnchor(
      menuChildren: [
        for (final placement in SearchFieldPlacement.values)
          MenuItemButton(
            leadingIcon: Icon(
              placement == stored
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
            ),
            onPressed: () async {
              await ref
                  .read(saveGeneralSettingsControllerProvider.notifier)
                  .save((s) => s.copyWith.searchFieldPlacement(placement));
            },
            child: Text(placement.label(context)),
          ),
      ],
      builder: (context, controller, child) => ListTile(
        leading: const Icon(Icons.search),
        title: Text(l10n.settings_searchFieldRowTitle),
        subtitle: Text(
          stored == SearchFieldPlacement.auto
              ? l10n.settings_currentlyResolvesTo(
                  stored.label(context),
                  resolved.label(context),
                )
              : stored.label(context),
        ),
        trailing: const Icon(Icons.arrow_drop_down),
        onTap: () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}

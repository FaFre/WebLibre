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
import 'package:weblibre/features/browser_actions/presentation/utils/browser_action_l10n.dart';
import 'package:weblibre/features/settings/presentation/controllers/edited_search_bar_buttons.dart';
import 'package:weblibre/features/settings/presentation/widgets/reset_to_defaults_menu.dart';
import 'package:weblibre/features/settings/presentation/widgets/settings_detail.dart';
import 'package:weblibre/features/settings/presentation/widgets/visibility_reorder_tile.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

/// Reorders and toggles the buttons at the end of the search bars.
class SearchBarButtonsSettingsScreen extends ConsumerWidget {
  const SearchBarButtonsSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);

    return SettingsCustomScrollScaffold(
      title: l10n.settings_customizeSearchBarButtons,
      actions: [
        ResetToDefaultsMenu(
          onReset: ref
              .read(editedSearchBarButtonsProvider.notifier)
              .resetToDefaults,
        ),
      ],
      slivers: const [SearchBarButtonsEditor()],
    );
  }
}

/// The search bar buttons, each reorderable and switchable.
///
/// A sliver, so it can sit in [SearchBarButtonsSettingsScreen] and in the
/// Toolbar & Layout editor alike.
class SearchBarButtonsEditor extends ConsumerWidget {
  const SearchBarButtonsEditor({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final entries = ref.watch(editedSearchBarButtonsProvider);
    final notifier = ref.read(editedSearchBarButtonsProvider.notifier);

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Text(
              l10n.settings_searchBarButtonsHint,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        SliverReorderableList(
          itemCount: entries.length,
          onReorderItem: notifier.move,
          itemBuilder: (context, index) {
            final entry = entries[index];

            return VisibilityReorderTile(
              key: ValueKey(entry.button),
              index: index,
              icon: entry.button.action.icon,
              label: entry.button.action.label(context),
              visible: entry.visible,
              onToggleVisibility: () => notifier.toggleVisibility(entry.button),
            );
          },
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

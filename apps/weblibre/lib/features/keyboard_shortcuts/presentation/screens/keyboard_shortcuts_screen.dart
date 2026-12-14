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
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/design/display_features.dart';
import 'package:weblibre/domain/feature_policy/feature_policy.dart';
import 'package:weblibre/features/browser_actions/data/models/browser_action.dart';
import 'package:weblibre/features/browser_actions/domain/entities/browser_action_policy.dart';
import 'package:weblibre/features/browser_actions/presentation/utils/browser_action_l10n.dart';
import 'package:weblibre/features/keyboard_shortcuts/data/models/key_chord.dart';
import 'package:weblibre/features/keyboard_shortcuts/domain/repositories/keyboard_shortcut_settings.dart';
import 'package:weblibre/features/keyboard_shortcuts/presentation/dialogs/key_chord_recorder_dialog.dart';
import 'package:weblibre/features/settings/domain/hidden_settings.dart';
import 'package:weblibre/features/settings/presentation/widgets/settings_detail.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/hidden_feature_gate.dart';

/// Lists every browser action with the key combinations that run it, grouped
/// by category, and lets the user add, change, remove and reset them.
class KeyboardShortcutsScreen extends HookConsumerWidget {
  const KeyboardShortcutsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(keyboardShortcutSettingsRepositoryProvider);
    final repository = ref.read(
      keyboardShortcutSettingsRepositoryProvider.notifier,
    );
    final search = useSettingsSearch();
    final colorScheme = Theme.of(context).colorScheme;
    final general = ref.watch(generalSettingsWithDefaultsProvider);
    // The built-in shortcuts are always listed (`input.keyboard_shortcuts`);
    // changing them is `input.keyboard_shortcut_customization`, grayed out
    // while its switch hides it. Actions of hidden features are left out.

    Future<void> record(BrowserAction action, {KeyChord? replacing}) async {
      final chord = await showKeyChordRecorderDialog(
        context,
        action: action,
        settings: settings,
        replacing: replacing,
      );
      if (chord == null) return;

      if (replacing == null) {
        repository.addChord(action, chord);
      } else {
        repository.replaceChord(action, replacing, chord);
      }
    }

    Future<void> restoreDefaults() async {
      final confirmed = await showDialog<bool>(
        context: context,
        anchorPoint: preferredAnchorPoint(MediaQuery.of(context)),
        builder: (context) => AlertDialog(
          title: Text(l10n.keyboardShortcuts_restoreDefaultsTitle),
          content: Text(l10n.keyboardShortcuts_restoreDefaultsContent),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.common_cancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l10n.keyboardShortcuts_actionRestore),
            ),
          ],
        ),
      );
      if (confirmed == true) repository.resetAll();
    }

    final query = search.normalizedQuery;
    bool matches(BrowserAction action) =>
        query.isEmpty ||
        action.label(context).toLowerCase().contains(query) ||
        action.description(context).toLowerCase().contains(query) ||
        action.category.label(context).toLowerCase().contains(query) ||
        settings
            .chordsFor(action)
            .any((chord) => chord.label.toLowerCase().contains(query));

    final byCategory = <BrowserActionCategory, List<BrowserAction>>{};
    for (final action in shownBrowserActions(
      BrowserAction.values,
      general,
    ).where(matches)) {
      byCategory.putIfAbsent(action.category, () => []).add(action);
    }

    return SettingsCustomScrollScaffold(
      title: l10n.keyboardShortcuts_title,
      searchController: settings.enabled ? search.controller : null,
      searchHintText: l10n.keyboardShortcuts_searchHint,
      actions: [
        if (settings.enabled && settings.hasCustomizations)
          HiddenFeatureGate.feature(
            FeatureId.inputKeyboardShortcutCustomization,
            child: IconButton(
              icon: const Icon(Icons.restart_alt),
              tooltip: l10n.keyboardShortcuts_restoreDefaultsTooltip,
              onPressed: restoreDefaults,
            ),
          ),
      ],
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          sliver: SliverToBoxAdapter(
            child: Card.filled(
              margin: EdgeInsets.zero,
              color: colorScheme.primaryContainer,
              clipBehavior: Clip.antiAlias,
              child: SwitchListTile.adaptive(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 8,
                ),
                secondary: Icon(
                  MdiIcons.keyboardOutline,
                  color: colorScheme.onPrimaryContainer,
                ),
                title: Text(
                  l10n.keyboardShortcuts_enableTitle,
                  style: TextStyle(
                    color: colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  l10n.keyboardShortcuts_enableSubtitle,
                  style: TextStyle(
                    color: colorScheme.onPrimaryContainer.withValues(
                      alpha: 0.8,
                    ),
                  ),
                ),
                value: settings.enabled,
                onChanged: repository.setEnabled,
              ),
            ),
          ),
        ),
        if (settings.enabled)
          if (byCategory.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Text(l10n.keyboardShortcuts_noMatchingActions),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
              sliver: SliverList.list(
                children: [
                  for (final category in BrowserActionCategory.values)
                    if (byCategory[category] case final actions?)
                      _ShortcutGroup(
                        title: category.label(context),
                        children: [
                          for (final action in actions)
                            HiddenFeatureGate.feature(
                              FeatureId.inputKeyboardShortcutCustomization,
                              hiddenSettings: settings.isCustomized(action)
                                  ? const [HiddenSetting.keyboardShortcuts]
                                  : const [],
                              indicator: true,
                              child: _ShortcutTile(
                                action: action,
                                chords: settings.chordsFor(action),
                                customized: settings.isCustomized(action),
                                onAdd: () => record(action),
                                onChange: (chord) =>
                                    record(action, replacing: chord),
                                onRemove: (chord) =>
                                    repository.removeChord(action, chord),
                                onReset: () => repository.resetAction(action),
                              ),
                            ),
                        ],
                      ),
                ],
              ),
            ),
      ],
    );
  }
}

/// A category heading followed by a filled card of its action tiles, like the
/// gesture bindings list.
class _ShortcutGroup extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _ShortcutGroup({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          Card.filled(
            margin: EdgeInsets.zero,
            color: theme.colorScheme.surfaceContainer,
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  children[i],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ShortcutTile extends StatelessWidget {
  final BrowserAction action;
  final List<KeyChord> chords;
  final bool customized;
  final VoidCallback onAdd;
  final ValueChanged<KeyChord> onChange;
  final ValueChanged<KeyChord> onRemove;
  final VoidCallback onReset;

  const _ShortcutTile({
    required this.action,
    required this.chords,
    required this.customized,
    required this.onAdd,
    required this.onChange,
    required this.onRemove,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);

    return ListTile(
      leading: Icon(action.icon),
      title: Text(action.label(context)),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: chords.isEmpty
            ? Text(
                l10n.keyboardShortcuts_noShortcut,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              )
            : Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final chord in chords)
                    InputChip(
                      label: Text(chord.label),
                      tooltip: l10n.keyboardShortcuts_tooltipChange,
                      onPressed: () => onChange(chord),
                      onDeleted: () => onRemove(chord),
                      deleteButtonTooltipMessage: l10n
                          .keyboardShortcuts_tooltipRemoveChord(chord.label),
                    ),
                ],
              ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (customized)
            IconButton(
              icon: const Icon(Icons.restart_alt),
              tooltip: l10n.keyboardShortcuts_tooltipResetToDefault,
              onPressed: onReset,
            ),
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: l10n.keyboardShortcuts_addShortcut,
            onPressed: onAdd,
          ),
        ],
      ),
      onTap: onAdd,
    );
  }
}

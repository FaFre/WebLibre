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
import 'package:weblibre/domain/feature_policy/feature_policy.dart';
import 'package:weblibre/features/settings/domain/hidden_settings.dart';
import 'package:weblibre/features/settings/presentation/controllers/save_settings.dart';
import 'package:weblibre/features/settings/presentation/widgets/settings_detail.dart';
import 'package:weblibre/features/user/data/models/engine_settings.dart';
import 'package:weblibre/features/user/domain/presentation/dialogs/quit_browser_dialog.dart';
import 'package:weblibre/features/user/domain/repositories/engine_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/hidden_feature_gate.dart';
import 'package:weblibre/utils/exit_app.dart';

List<SettingsSectionDefinition> experimentalSettingsSections(
  BuildContext context,
) {
  final l10n = AppLocalizations.of(context);

  return [
    SettingsSectionDefinition(
      title: l10n.settings_runtimeStartupSectionTitle,
      entries: [
        SettingsEntryDefinition(
          title: l10n.settings_isolatedContentProcessTitle,
          subtitle: l10n.settings_indexIsolatedContentProcessSubtitle,
          keywords: settingsKeywords(
            l10n.settings_isolatedContentProcessKeywords,
          ),
          hiddenSettings: const [HiddenSetting.isolatedProcess],
          child: const _IsolatedProcessEnabledTile(),
        ),
        SettingsEntryDefinition(
          title: l10n.settings_appZygoteProcessTitle,
          subtitle: l10n.settings_indexAppZygoteProcessSubtitle,
          keywords: settingsKeywords(l10n.settings_appZygoteProcessKeywords),
          hiddenSettings: const [HiddenSetting.appZygoteProcess],
          child: const _AppZygoteProcessEnabledTile(),
        ),
      ],
    ),
  ];
}

class ExperimentalSettingsScreen extends StatelessWidget {
  const ExperimentalSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return HiddenFeatureScope(
      feature: FeatureId.advancedExperimentalProcess,
      child: SettingsDetailScaffold(
        title: l10n.settings_experimentalFeaturesTitle,
        subtitle: l10n.settings_experimentalSubtitle,
        icon: MdiIcons.flaskOutline,
        sections: experimentalSettingsSections(context),
      ),
    );
  }
}

class _IsolatedProcessEnabledTile extends HookConsumerWidget {
  const _IsolatedProcessEnabledTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isolatedProcessEnabled = ref.watch(
      storedEngineSettingsProvider.select((s) => s.isolatedProcessEnabled),
    );
    final l10n = AppLocalizations.of(context);

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_isolatedContentProcessTitle),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.settings_isolatedContentProcessSubtitle),
          if (isolatedProcessEnabled)
            Padding(
              padding: const EdgeInsets.only(top: 8.0),
              child: Text(
                '\u26a0\ufe0f May cause Cloudflare verification or video playback issues on some devices.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 12,
                ),
              ),
            ),
        ],
      ),
      secondary: const Icon(MdiIcons.shieldCheck),
      value: isolatedProcessEnabled,
      onChanged: (value) async {
        await ref
            .read(saveEngineSettingsControllerProvider.notifier)
            .save(
              (currentSettings) =>
                  currentSettings.copyWith.isolatedProcessEnabled(value),
            );
        if (context.mounted) {
          await _showRestartDialog(context, ref);
        }
      },
    );
  }
}

class _AppZygoteProcessEnabledTile extends HookConsumerWidget {
  const _AppZygoteProcessEnabledTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appZygoteProcessEnabled = ref.watch(
      storedEngineSettingsProvider.select((s) => s.appZygoteProcessEnabled),
    );
    final l10n = AppLocalizations.of(context);

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_appZygoteProcessTitle),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.settings_appZygoteProcessSubtitle),
          if (appZygoteProcessEnabled)
            Padding(
              padding: const EdgeInsets.only(top: 8.0),
              child: Text(
                '\u26a0\ufe0f May cause Cloudflare verification or video playback issues on some devices.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 12,
                ),
              ),
            ),
        ],
      ),
      secondary: const Icon(MdiIcons.rocketLaunch),
      value: appZygoteProcessEnabled,
      onChanged: (value) async {
        await ref
            .read(saveEngineSettingsControllerProvider.notifier)
            .save(
              (currentSettings) =>
                  currentSettings.copyWith.appZygoteProcessEnabled(value),
            );
        if (context.mounted) {
          await _showRestartDialog(context, ref);
        }
      },
    );
  }
}

Future<void> _showRestartDialog(BuildContext context, WidgetRef ref) async {
  final result = await showQuitBrowserDialog(context);
  if (result == true && context.mounted) {
    await exitApp(ref.container);
  }
}

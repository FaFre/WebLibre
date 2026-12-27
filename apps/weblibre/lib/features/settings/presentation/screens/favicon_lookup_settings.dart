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
import 'package:weblibre/domain/services/generic_website.dart';
import 'package:weblibre/features/settings/presentation/controllers/save_settings.dart';
import 'package:weblibre/features/settings/presentation/utils/favicon_lookup_l10n.dart';
import 'package:weblibre/features/settings/presentation/widgets/settings_detail.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

List<SettingsSectionDefinition> faviconLookupSettingsSections(
  BuildContext context,
) {
  final l10n = AppLocalizations.of(context);

  return [
    SettingsSectionDefinition(
      title: l10n.settings_faviconLookupSectionTitle,
      entries: [
        SettingsEntryDefinition(
          title: l10n.settings_faviconLookupTitle,
          subtitle: l10n.settings_indexFaviconLookupSubtitle,
          keywords: settingsKeywords(l10n.settings_faviconLookupKeywords),
          child: const FaviconLookupSettingsContent(),
        ),
      ],
    ),
  ];
}

/// Where icons for lists come from when no page supplied one (#739).
class FaviconLookupSettingsScreen extends StatelessWidget {
  const FaviconLookupSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    // Always available (FeatureId.privacyFaviconLookup): no hidden scope.
    return SettingsDetailScaffold(
      title: l10n.settings_faviconLookupTitle,
      subtitle: l10n.settings_faviconLookupSubtitle,
      icon: MdiIcons.imageSearchOutline,
      sections: faviconLookupSettingsSections(context),
    );
  }
}

class FaviconLookupSettingsContent extends HookConsumerWidget {
  const FaviconLookupSettingsContent({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);

    final lookup = ref.watch(
      storedGeneralSettingsProvider.select((value) => value.faviconLookup),
    );

    return Column(
      children: [
        ListTile(
          leading: const Icon(MdiIcons.imageSearchOutline),
          title: Text(l10n.settings_faviconLookupSourceTitle),
          subtitle: Text(l10n.settings_faviconLookupDescription),
        ),
        RadioGroup<FaviconLookup>(
          groupValue: lookup,
          onChanged: (value) async {
            if (value == null || value == lookup) return;

            await ref
                .read(saveGeneralSettingsControllerProvider.notifier)
                .save(
                  (currentSettings) =>
                      currentSettings.copyWith.faviconLookup(value),
                );
            // The old provider's "no icon" answers say nothing about the
            // new one. Not in the onboarding: nothing is written before
            // Done, and a new profile, whose lookups are off, has none.
            if (ref.read(settingsEditsAreLiveProvider)) {
              await ref
                  .read(genericWebsiteServiceProvider.notifier)
                  .forgetLookupAnswers();
            }
          },
          child: Column(
            children: [
              for (final value in FaviconLookup.values)
                RadioListTile<FaviconLookup>.adaptive(
                  value: value,
                  title: Text(value.label(context)),
                  subtitle: Text(value.description(context)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

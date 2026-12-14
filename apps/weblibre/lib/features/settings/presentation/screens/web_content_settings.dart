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
import 'package:weblibre/features/settings/presentation/controllers/save_settings.dart';
import 'package:weblibre/features/settings/presentation/widgets/settings_detail.dart';
import 'package:weblibre/features/settings/presentation/widgets/stops_slider_tile.dart';
import 'package:weblibre/features/user/data/models/engine_settings.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/engine_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/utils/units_l10n.dart';

List<SettingsSectionDefinition> webContentSettingsSections(
  BuildContext context,
) {
  final l10n = AppLocalizations.of(context);

  return [
    SettingsSectionDefinition(
      title: l10n.settings_webContentSectionDisplayTitle,
      entries: [
        SettingsEntryDefinition(
          title: l10n.settings_webFontsTitle,
          subtitle: l10n.settings_webFontsSubtitle,
          keywords: settingsKeywords(l10n.settings_webFontsKeywords),
          child: const _WebFontsEnabledTile(),
        ),
        SettingsEntryDefinition(
          title: l10n.settings_automaticFontSizeTitle,
          subtitle: l10n.settings_indexAutomaticFontSizeSubtitle,
          keywords: settingsKeywords(l10n.settings_automaticFontSizeKeywords),
          child: const _AutomaticFontSizeAdjustmentTile(),
        ),
        SettingsEntryDefinition(
          title: l10n.settings_fontSizeFactorTitle,
          subtitle: l10n.settings_fontSizeFactorSubtitle,
          keywords: settingsKeywords(l10n.settings_fontSizeFactorKeywords),
          child: const _FontSizeFactorSlider(),
        ),
        SettingsEntryDefinition(
          title: l10n.settings_fontInflationTitle,
          subtitle: l10n.settings_indexFontInflationSubtitle,
          keywords: settingsKeywords(l10n.settings_fontInflationKeywords),
          child: const _FontInflationTile(),
        ),
        SettingsEntryDefinition(
          title: l10n.settings_inputAutoZoomTitle,
          subtitle: l10n.settings_indexInputAutoZoomSubtitle,
          keywords: settingsKeywords(l10n.settings_inputAutoZoomKeywords),
          child: const _InputAutoZoomEnabledTile(),
        ),
        SettingsEntryDefinition(
          title: l10n.settings_forceUserScalableTitle,
          subtitle: l10n.settings_forceUserScalableSubtitle,
          keywords: settingsKeywords(l10n.settings_forceUserScalableKeywords),
          child: const _ForceUserScalableContentTile(),
        ),
      ],
    ),
    SettingsSectionDefinition(
      title: l10n.settings_webContentSectionContentFeaturesTitle,
      entries: [
        SettingsEntryDefinition(
          title: l10n.settings_pdfViewerTitle,
          subtitle: l10n.settings_indexPdfViewerSubtitle,
          keywords: settingsKeywords(l10n.settings_pdfViewerKeywords),
          child: const _PdfViewerTile(),
        ),
        SettingsEntryDefinition(
          title: l10n.settings_enableReaderModeTitle,
          subtitle: l10n.settings_indexEnableReaderModeSubtitle,
          keywords: settingsKeywords(l10n.settings_enableReaderModeKeywords),
          child: const _EnableReaderModeTile(),
        ),
        SettingsEntryDefinition(
          title: l10n.settings_enforceReaderModeTitle,
          subtitle: l10n.settings_indexEnforceReaderModeSubtitle,
          keywords: settingsKeywords(l10n.settings_enforceReaderModeKeywords),
          child: const _EnforceReaderModeTile(),
        ),
      ],
    ),
  ];
}

class WebContentSettingsScreen extends StatelessWidget {
  const WebContentSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return SettingsDetailScaffold(
      title: l10n.settings_webContentTitle,
      subtitle: l10n.settings_webContentSubtitle,
      icon: MdiIcons.fileDocumentOutline,
      sections: webContentSettingsSections(context),
    );
  }
}

class _WebFontsEnabledTile extends HookConsumerWidget {
  const _WebFontsEnabledTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final webFontsEnabled = ref.watch(
      storedEngineSettingsProvider.select((s) => s.webFontsEnabled),
    );

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_webFontsTitle),
      subtitle: Text(l10n.settings_webFontsSubtitle),
      secondary: const Icon(MdiIcons.formatFont),
      value: webFontsEnabled,
      onChanged: (value) async {
        await ref
            .read(saveEngineSettingsControllerProvider.notifier)
            .save(
              (currentSettings) =>
                  currentSettings.copyWith.webFontsEnabled(value),
            );
      },
    );
  }
}

class _AutomaticFontSizeAdjustmentTile extends HookConsumerWidget {
  const _AutomaticFontSizeAdjustmentTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final automaticFontSizeAdjustment = ref.watch(
      storedEngineSettingsProvider.select((s) => s.automaticFontSizeAdjustment),
    );

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_automaticFontSizeTitle),
      subtitle: Text(l10n.settings_automaticFontSizeSubtitle),
      secondary: const Icon(MdiIcons.formatFontSizeIncrease),
      value: automaticFontSizeAdjustment,
      onChanged: (value) async {
        await ref
            .read(saveEngineSettingsControllerProvider.notifier)
            .save(
              (currentSettings) =>
                  currentSettings.copyWith.automaticFontSizeAdjustment(value),
            );
      },
    );
  }
}

/// The font size stops, 50% to 300% in tenths, divided from whole tenths so
/// each is the exact percentage it reads as.
final _fontSizeFactorStops = [
  for (var tenth = 5; tenth <= 30; tenth++) tenth / 10,
];

class _FontSizeFactorSlider extends HookConsumerWidget {
  const _FontSizeFactorSlider();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final automaticFontSizeAdjustment = ref.watch(
      storedEngineSettingsProvider.select((s) => s.automaticFontSizeAdjustment),
    );
    final fontSizeFactor = ref.watch(
      storedEngineSettingsProvider.select((s) => s.fontSizeFactor),
    );

    final (:stops, :value) = stopsWithValue(
      _fontSizeFactorStops,
      fontSizeFactor,
    );

    return StopsSliderTile<double>(
      title: l10n.settings_fontSizeFactorTitle,
      subtitle: automaticFontSizeAdjustment
          ? l10n.settings_disabledWhileAutomaticFontSize
          : l10n.settings_fontSizeFactorSubtitle,
      icon: MdiIcons.formatSize,
      enabled: !automaticFontSizeAdjustment,
      stops: stops,
      value: value,
      labelFor: formatPercent,
      onChanged: (factor) async {
        await ref
            .read(saveEngineSettingsControllerProvider.notifier)
            .save(
              (currentSettings) =>
                  currentSettings.copyWith.fontSizeFactor(factor),
            );
      },
    );
  }
}

class _FontInflationTile extends HookConsumerWidget {
  const _FontInflationTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final automaticFontSizeAdjustment = ref.watch(
      storedEngineSettingsProvider.select((s) => s.automaticFontSizeAdjustment),
    );
    final fontInflationEnabled = ref.watch(
      storedEngineSettingsProvider.select((s) => s.fontInflationEnabled),
    );

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_fontInflationTitle),
      subtitle: Text(
        automaticFontSizeAdjustment
            ? l10n.settings_disabledWhileAutomaticFontSize
            : l10n.settings_fontInflationSubtitle,
      ),
      secondary: const Icon(MdiIcons.formatTextVariantOutline),
      value: fontInflationEnabled,
      onChanged: automaticFontSizeAdjustment
          ? null
          : (value) async {
              await ref
                  .read(saveEngineSettingsControllerProvider.notifier)
                  .save(
                    (currentSettings) =>
                        currentSettings.copyWith.fontInflationEnabled(value),
                  );
            },
    );
  }
}

class _InputAutoZoomEnabledTile extends HookConsumerWidget {
  const _InputAutoZoomEnabledTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final inputAutoZoomEnabled = ref.watch(
      storedEngineSettingsProvider.select((s) => s.inputAutoZoomEnabled),
    );

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_inputAutoZoomTitle),
      subtitle: Text(l10n.settings_inputAutoZoomSubtitle),
      secondary: const Icon(MdiIcons.formTextbox),
      value: inputAutoZoomEnabled,
      onChanged: (value) async {
        await ref
            .read(saveEngineSettingsControllerProvider.notifier)
            .save(
              (currentSettings) =>
                  currentSettings.copyWith.inputAutoZoomEnabled(value),
            );
      },
    );
  }
}

class _ForceUserScalableContentTile extends HookConsumerWidget {
  const _ForceUserScalableContentTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final forceUserScalableContent = ref.watch(
      storedEngineSettingsProvider.select((s) => s.forceUserScalableContent),
    );

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_forceUserScalableTitle),
      subtitle: Text(l10n.settings_forceUserScalableSubtitle),
      secondary: const Icon(MdiIcons.gesturePinch),
      value: forceUserScalableContent,
      onChanged: (value) async {
        await ref
            .read(saveEngineSettingsControllerProvider.notifier)
            .save(
              (currentSettings) =>
                  currentSettings.copyWith.forceUserScalableContent(value),
            );
      },
    );
  }
}

class _PdfViewerTile extends HookConsumerWidget {
  const _PdfViewerTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final enablePdfJs = ref.watch(
      storedEngineSettingsProvider.select((s) => s.enablePdfJs),
    );

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_pdfViewerTitle),
      subtitle: Text(l10n.settings_pdfViewerSubtitle),
      secondary: const Icon(MdiIcons.filePdfBox),
      value: enablePdfJs,
      onChanged: (value) async {
        await ref
            .read(saveEngineSettingsControllerProvider.notifier)
            .save(
              (currentSettings) => currentSettings.copyWith.enablePdfJs(value),
            );
      },
    );
  }
}

class _EnableReaderModeTile extends HookConsumerWidget {
  const _EnableReaderModeTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final enableReadability = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.enableReadability),
    );

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_enableReaderModeTitle),
      subtitle: Text(l10n.settings_enableReaderModeSubtitle),
      secondary: const Icon(MdiIcons.bookOpen),
      value: enableReadability,
      onChanged: (value) async {
        await ref
            .read(saveGeneralSettingsControllerProvider.notifier)
            .save(
              (currentSettings) =>
                  currentSettings.copyWith.enableReadability(value),
            );
      },
    );
  }
}

class _EnforceReaderModeTile extends HookConsumerWidget {
  const _EnforceReaderModeTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final enableReadability = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.enableReadability),
    );
    final enforceReadability = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.enforceReadability),
    );

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_enforceReaderModeTitle),
      subtitle: Text(l10n.settings_enforceReaderModeSubtitle),
      secondary: const Icon(MdiIcons.bookCheck),
      value: enableReadability && enforceReadability,
      onChanged: enableReadability
          ? (value) async {
              await ref
                  .read(saveGeneralSettingsControllerProvider.notifier)
                  .save(
                    (currentSettings) =>
                        currentSettings.copyWith.enforceReadability(value),
                  );
            }
          : null,
    );
  }
}

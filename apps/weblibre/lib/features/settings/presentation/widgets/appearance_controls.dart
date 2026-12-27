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
import 'package:country_flags/country_flags.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart' show toBeginningOfSentenceCase;
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/providers/app_localizations.dart';
import 'package:weblibre/domain/repositories/locale_resolver.dart';
import 'package:weblibre/extensions/locale.dart';
import 'package:weblibre/features/settings/presentation/controllers/save_settings.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

/// OLED black surfaces for the dark theme. One control for Settings and the
/// onboarding's Welcome page, writing through the settings save controller.
class PureBlackTile extends ConsumerWidget {
  const PureBlackTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pureBlack = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.pureBlack),
    );
    final themeMode = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.themeMode),
    );

    // OLED surfaces only apply to dark mode; disable the toggle when the app
    // is locked to light mode so the setting can't appear to have no effect.
    final enabled = themeMode != ThemeMode.light;
    final l10n = AppLocalizations.of(context);

    return SwitchListTile.adaptive(
      title: Text(l10n.settings_pureBlackTitle),
      subtitle: Text(l10n.settings_pureBlackSubtitle),
      secondary: const Icon(Icons.contrast),
      value: pureBlack,
      onChanged: enabled
          ? (value) async {
              await ref
                  .read(saveGeneralSettingsControllerProvider.notifier)
                  .save(
                    (currentSettings) =>
                        currentSettings.copyWith.pureBlack(value),
                  );
            }
          : null,
    );
  }
}

/// Picks the language WebLibre's own UI renders in, distinct from the
/// "Browser Languages" setting under Privacy & Security (which is the
/// Accept-Language list exposed to websites, not the app's own interface).
///
/// The "System default" option stores [appLocaleSystem]; an unset setting
/// shows [defaultAppLocale] as selected. The other choices are
/// [AppLocalizations.supportedLocales], i.e. every locale with an
/// `app_<locale>.arb`.
///
/// One control for Settings and the onboarding's App language screen, writing
/// through the settings save controller.
class AppLanguageRadioGroup extends ConsumerWidget {
  const AppLanguageRadioGroup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The resolved override rather than the raw tag: a stored tag that is no
    // longer supported falls back to the system locale, and the list has to
    // show that instead of leaving every option unselected. The displayed
    // layer's: in the onboarding the choice is in the draft.
    final appLocale = ref.watch(displayedAppLocaleProvider);
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Icon(
                Icons.info_outline,
                color: theme.colorScheme.onSecondaryContainer,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  l10n.settings_appLanguageTranslationsNote,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
        RadioGroup<String?>(
          groupValue: appLocale?.toLanguageTag(),
          onChanged: (value) async {
            await ref
                .read(saveGeneralSettingsControllerProvider.notifier)
                .save(
                  (currentSettings) => currentSettings.copyWith.appLocale(
                    value ?? appLocaleSystem,
                  ),
                );
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RadioListTile<String?>(
                value: null,
                title: Text(l10n.settings_appLanguageSystemDefault),
                // Says which language "system" lands on, since a device
                // language WebLibre does not ship falls back to another.
                subtitle: LanguageName(
                  systemAppLocale,
                  inSentence: true,
                  builder: (name) =>
                      Text(l10n.settings_appLanguageCurrentlyLabel(name)),
                ),
              ),
              for (final locale in AppLocalizations.supportedLocales)
                RadioListTile<String?>(
                  value: locale.toLanguageTag(),
                  title: LanguageName(locale, builder: Text.new),
                  // Icon-sized, so it stays a hint beside the name rather
                  // than competing with it.
                  secondary: CountryFlag.fromLanguageCode(
                    locale.languageCode,
                    theme: const ImageTheme(
                      width: 24,
                      height: 24,
                      shape: Circle(),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// [locale]'s language, named in that language itself, so someone who cannot
/// read the current UI language can still find theirs.
///
/// Many languages write their name in lower case ("español", "русский"). On
/// its own, as a label, it is capitalized like any other; [inSentence] keeps
/// it as it is.
class LanguageName extends ConsumerWidget {
  const LanguageName(
    this.locale, {
    super.key,
    this.inSentence = false,
    required this.builder,
  });

  final Locale locale;
  final bool inSentence;
  final Widget Function(String name) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final intlLocale = locale.toIntlLocale();
    final resolvedAsync = ref.watch(
      resolveLocaleProvider(intlLocale, intlLocale),
    );

    return builder(
      resolvedAsync.maybeWhen(
        data: (data) => inSentence
            ? data.languageName
            : toBeginningOfSentenceCase(data.languageName, locale.languageCode),
        orElse: () => locale.toLanguageTag(),
      ),
    );
  }
}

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
import 'package:weblibre/domain/setup_draft/setup_draft.dart';
import 'package:weblibre/features/bangs/domain/providers/bangs.dart';
import 'package:weblibre/features/onboarding/domain/entities/setup_goal.dart';
import 'package:weblibre/features/onboarding/presentation/onboarding_step.dart';
import 'package:weblibre/features/onboarding/presentation/pages/privacy_security.dart';
import 'package:weblibre/features/onboarding/presentation/widgets/customize_setup.dart';
import 'package:weblibre/features/onboarding/presentation/widgets/local_ai_tiles.dart';
import 'package:weblibre/features/onboarding/presentation/widgets/protection_tiles.dart';
import 'package:weblibre/features/onboarding/presentation/widgets/setup_section.dart';
import 'package:weblibre/features/settings/domain/providers/feature_control_inputs.dart';
import 'package:weblibre/features/settings/presentation/screens/feature_control_settings.dart';
import 'package:weblibre/features/settings/presentation/utils/auto_clean_interval_l10n.dart';
import 'package:weblibre/features/settings/presentation/utils/favicon_lookup_l10n.dart';
import 'package:weblibre/features/settings/presentation/utils/tab_bar_position_setting_l10n.dart';
import 'package:weblibre/features/settings/presentation/utils/theme_mode_l10n.dart';
import 'package:weblibre/features/settings/presentation/widgets/appearance_controls.dart';
import 'package:weblibre/features/settings/presentation/widgets/settings_detail.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/engine_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/features/user/presentation/utils/delete_browsing_data_type_l10n.dart';
import 'package:weblibre/features/user/presentation/utils/search_suggestion_providers_l10n.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/utils/list_format_l10n.dart';
import 'package:weblibre/presentation/utils/visibility_switch_l10n.dart';
import 'package:weblibre/presentation/widgets/browser_page.dart';

/// "Your setup": a review before Done. What was chosen on the earlier steps,
/// each row leading back there; the protections, which every preset can
/// change here; the optional extras (goals); what is hidden for now; and the
/// way into "Show or hide features". Nothing applies before Done, which the
/// headings say.
///
/// Reads the draft as the commit will write it (the displayed layer).
class YourSetupPage extends ConsumerWidget {
  const YourSetupPage({
    super.key,
    this.onOpenStep,
    this.privacyStepShown = false,
  });

  /// Opens an earlier step; without it the choices are not links.
  final OpenOnboardingStep? onOpenStep;

  /// Whether Privacy & security is a step of the flow (the preset shows
  /// Advanced privacy). When it is not, a row opens the page as a screen of
  /// its own while Advanced privacy is shown anyway, or while a choice made
  /// there under another preset still applies.
  final bool privacyStepShown;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);

    final draft = ref.watch(setupDraftControllerProvider);
    final general = ref.watch(displayedGeneralSettingsProvider);
    final engine = ref.watch(displayedEngineSettingsProvider);
    final searchEngine = ref.watch(
      displayedDefaultSearchBangDataProvider.select(
        (value) => value.value?.websiteName,
      ),
    );

    // A switch a goal stands for is already offered there, under the
    // goal's name, so it is not listed again. Connections and on-device AI
    // are: their goals ask for a setup or for AI itself, not to be shown.
    final coveredByGoal = {
      for (final goal in SetupGoal.values)
        if (goal.onlyShowsSwitches) ...goal.switches,
    };
    final hidden = [
      for (final visibilitySwitch in VisibilitySwitch.values)
        if (!general.isVisibilitySwitchShown(visibilitySwitch) &&
            !coveredByGoal.contains(visibilitySwitch))
          visibilitySwitch,
    ];
    final localAiOn =
        general.enableLocalAiFeatures &&
        general.isFeatureShown(FeatureId.aiLocalAi);
    // Deletion turned on with no type selected deletes nothing.
    final deletedTypes = [
      for (final type in DeleteBrowsingDataType.values)
        if (general.autoDeleteBrowsingData?.contains(type) ?? false) type,
    ];
    final historyInterval = general.historyAutoCleanInterval;
    final historyLimited = historyInterval > Duration.zero;
    // What Advanced privacy does not guard on the Privacy & security page
    // applies without it too, so it needs a way back there.
    final defaults = GeneralSettings.withDefaults();
    final privacyChoicesApply =
        deletedTypes.isNotEmpty ||
        general.historyAutoCleanInterval != defaults.historyAutoCleanInterval ||
        general.faviconLookup != defaults.faviconLookup;

    Widget choice({
      required String title,
      required String? value,
      required OnboardingStep step,
    }) => ListTile(
      title: Text(title),
      subtitle: value != null ? Text(value) : null,
      trailing: onOpenStep != null ? const Icon(Icons.chevron_right) : null,
      onTap: onOpenStep != null ? () => onOpenStep!(step) : null,
    );

    return BrowserPage(
      child: BrowserPageContent(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 24),
            Center(
              child: Text(
                l10n.onboarding_yourSetupTitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineMedium,
              ),
            ),
            const SizedBox(height: 24),
            SetupSection(
              title: l10n.onboarding_yourChoicesTitle,
              children: [
                LanguageName(
                  Localizations.localeOf(context),
                  builder: (name) => choice(
                    title: l10n.onboarding_appLanguageTitle,
                    value: name,
                    step: OnboardingStep.welcome,
                  ),
                ),
                choice(
                  title: l10n.settings_themeTitle,
                  value: general.themeMode.label(context),
                  step: OnboardingStep.welcome,
                ),
                choice(
                  title: l10n.onboarding_searchDefaultProviderLabel,
                  value: searchEngine,
                  step: OnboardingStep.search,
                ),
                choice(
                  title: l10n.onboarding_searchDefaultAutocompleteLabel,
                  value: general.defaultSearchSuggestionsProvider.label(
                    context,
                  ),
                  step: OnboardingStep.search,
                ),
                choice(
                  title: l10n.onboarding_tabBarPositionTitle,
                  value: general.tabBarPosition.label(context),
                  step: OnboardingStep.layout,
                ),
              ],
            ),
            SetupSection(
              title: l10n.onboarding_yourSetupOnDoneTitle,
              children: [
                ListTile(
                  leading: const Icon(MdiIcons.shieldCheckOutline),
                  title: Text(l10n.onboarding_yourSetupProtections),
                ),
                // The choices every preset has, also without the Privacy &
                // security step.
                const HardeningBaselineTile(),
                UBlockInstallTile(
                  subtitle: l10n.onboarding_ublockInstallOnDoneSubtitle,
                ),
                const UBlockFiltersTile(),
                if (engine.lnaBlocking ?? false)
                  ListTile(
                    leading: const Icon(MdiIcons.lanPending),
                    title: Text(l10n.onboarding_yourSetupLocalNetwork),
                  ),
                if (general.faviconLookup != FaviconLookup.off)
                  ListTile(
                    leading: const Icon(MdiIcons.imageSearchOutline),
                    title: Text(l10n.onboarding_websiteIconsTitle),
                    subtitle: Text(general.faviconLookup.label(context)),
                  ),
                if (deletedTypes.isNotEmpty)
                  ListTile(
                    leading: const Icon(MdiIcons.deleteClockOutline),
                    title: Text(
                      general.autoDeleteBrowsingDataOnStart
                          ? l10n.onboarding_yourSetupDeleteOnQuitAndStart
                          : l10n.onboarding_yourSetupDeleteOnQuit,
                    ),
                    subtitle: Text(
                      formatList(
                        l10n,
                        deletedTypes.map((type) => type.label(context)),
                      ),
                    ),
                  ),
                // Kept without a limit but deleted as a whole: the line
                // above already names history.
                if (historyLimited ||
                    !deletedTypes.contains(DeleteBrowsingDataType.history))
                  ListTile(
                    leading: const Icon(Icons.history),
                    title: Text(
                      historyLimited
                          ? l10n.settings_autoClearHistoryTitle
                          : l10n.onboarding_yourSetupHistoryNoLimit,
                    ),
                    subtitle: historyLimited
                        ? Text(formatAutoCleanInterval(l10n, historyInterval))
                        : null,
                  ),
                if (!privacyStepShown &&
                    (privacyChoicesApply ||
                        general.isVisibilitySwitchShown(
                          VisibilitySwitch.privacyAdvanced,
                        )))
                  ListTile(
                    leading: const Icon(MdiIcons.shieldSearch),
                    title: Text(l10n.onboarding_customizeGroupPrivacy),
                    subtitle: Text(l10n.onboarding_privacySecurityRowSubtitle),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () =>
                        pushSetupScreen(context, const PrivacySecurityScreen()),
                  ),
              ],
            ),
            SetupSection(
              title: l10n.onboarding_addToSetupTitle,
              children: [
                // A goal and its notice are one entry of the card, with no
                // divider between them.
                for (final goal in SetupGoal.values)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SwitchListTile.adaptive(
                        secondary: Icon(switch (goal) {
                          SetupGoal.keepAccountsApart =>
                            VisibilitySwitch.containers.icon,
                          SetupGoal.lockBrowser => Icons.lock_outline,
                          SetupGoal.setUpConnections =>
                            VisibilitySwitch.connections.icon,
                          SetupGoal.useOnDeviceAi => VisibilitySwitch.ai.icon,
                          SetupGoal.syncDevices => Icons.sync,
                        }),
                        title: Text(switch (goal) {
                          SetupGoal.keepAccountsApart =>
                            l10n.onboarding_goalKeepAccountsApart,
                          SetupGoal.lockBrowser =>
                            l10n.onboarding_goalLockBrowser,
                          SetupGoal.setUpConnections =>
                            l10n.onboarding_goalSetUpConnections,
                          SetupGoal.useOnDeviceAi =>
                            l10n.onboarding_aiUseOnDeviceTitle,
                          SetupGoal.syncDevices =>
                            l10n.onboarding_goalSyncDevices,
                        }),
                        subtitle: Text(switch (goal) {
                          SetupGoal.keepAccountsApart =>
                            l10n.onboarding_goalKeepAccountsApartSubtitle,
                          SetupGoal.lockBrowser =>
                            l10n.onboarding_goalLockBrowserSubtitle,
                          SetupGoal.setUpConnections =>
                            l10n.onboarding_goalSetUpConnectionsSubtitle,
                          SetupGoal.useOnDeviceAi =>
                            l10n.onboarding_aiOnDeviceSubtitle,
                          SetupGoal.syncDevices =>
                            l10n.onboarding_goalSyncDevicesSubtitle,
                        }),
                        value: draft?.goalSelected(goal, general) ?? false,
                        onChanged: (selected) => ref
                            .read(setupDraftControllerProvider.notifier)
                            .setGoal(goal, selected: selected),
                      ),
                      // On-device AI downloads a model and reads tab titles: what
                      // to know opens under its switch, below the finger, not as
                      // a row above it.
                      if (goal == SetupGoal.useOnDeviceAi && localAiOn)
                        const LocalAiNotice(),
                    ],
                  ),
              ],
            ),
            if (hidden.isNotEmpty)
              SetupSection(
                title: l10n.onboarding_yourSetupHiddenForNowTitle,
                children: [
                  // A link, not a switch: "Show or hide features" explains
                  // what each one shows, and is the one place they change
                  // besides the goals above.
                  for (final visibilitySwitch in hidden)
                    ListTile(
                      leading: Icon(visibilitySwitch.icon),
                      title: Text(visibilitySwitch.label(context)),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => pushSetupScreen(
                        context,
                        CustomizeSetupScreen(focus: visibilitySwitch),
                      ),
                    ),
                ],
              ),
            // Covers every switch, not only the hidden ones, so it is an
            // action of the whole page.
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                icon: const Icon(Icons.tune),
                label: Text(l10n.onboarding_showHideFeaturesAction),
                onPressed: () =>
                    pushSetupScreen(context, const CustomizeSetupScreen()),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: Text(
                l10n.onboarding_showHideFeaturesCaption,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

/// The onboarding's "Show or hide features", pushed from [YourSetupPage]:
/// the visibility switches alone, with Feature Control's warning before a
/// hide stops changed settings from applying ([prepareSwitchChange]). Back
/// returns to the summary with every change kept in the draft.
class CustomizeSetupScreen extends ConsumerWidget {
  const CustomizeSetupScreen({super.key, this.focus});

  /// See [CustomizeSetupView.focus].
  final VisibilitySwitch? focus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);

    // Loaded before anything is tapped ([featureControlInputsProvider]).
    final inputs = ref.watch(featureControlInputsProvider);

    return SettingsCustomScrollScaffold(
      title: l10n.onboarding_showHideFeaturesAction,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          sliver: SliverToBoxAdapter(
            child: CustomizeSetupView(
              focus: focus,
              onChange: (context, ref, visibilitySwitch, {required enabled}) =>
                  prepareSwitchChange(
                    context,
                    ref,
                    inputs,
                    visibilitySwitch,
                    enabled: enabled,
                  ),
            ),
          ),
        ),
      ],
    );
  }
}

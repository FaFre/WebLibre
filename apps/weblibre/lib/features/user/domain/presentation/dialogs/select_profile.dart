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

import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/filesystem.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/domain/entities/profile.dart';
import 'package:weblibre/domain/feature_policy/feature_policy.dart';
import 'package:weblibre/features/user/domain/presentation/utils/profile_labels.dart';
import 'package:weblibre/features/user/domain/presentation/utils/profile_switch_handler.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/profile.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/failure_widget.dart';

/// Bottom sheet widget to select a user profile.
class SelectProfileDialog extends HookConsumerWidget {
  const SelectProfileDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Adding profiles is `profiles.multi`; switching between the ones that
    // exist always stays (P5).
    final canAddProfiles = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (s) => s.isFeatureShown(FeatureId.profilesMulti),
      ),
    );
    final usersAsync = ref.watch(profileRepositoryProvider);
    final l10n = AppLocalizations.of(context);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.user_selectProfileTitle,
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            usersAsync.when(
              skipLoadingOnReload: true,
              data: (profiles) {
                // Names are not identities — two profiles may share one, and
                // switching to the wrong one closes the browser and reopens it
                // somewhere the user did not mean to be. The same disambiguation
                // the startup picker and the destructive dialogs use.
                final labels = profileLabels(profiles);

                return Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 24,
                  runSpacing: 16,
                  children: [
                    ...profiles.map(
                      (profile) => _ProfileAvatar(
                        profile: profile,
                        label: labelOfProfile(profile, labels),
                        isActive:
                            filesystem.selectedProfile == profile.uuidValue,
                        onTap: () async {
                          await handleSwitchProfile(context, ref, profile);
                        },
                        onLongPress: () async {
                          await EditProfileRoute(
                            profile: jsonEncode(profile.toJson()),
                          ).push(context);
                        },
                      ),
                    ),
                    if (canAddProfiles)
                      _AddProfileAvatar(
                        onTap: () async {
                          await CreateProfileRoute().push(context);
                        },
                      ),
                  ],
                );
              },
              error: (error, stackTrace) => Center(
                child: FailureWidget(
                  title: l10n.user_loadProfilesFailedTitle,
                  exception: error,
                ),
              ),
              loading: () => const Center(child: CircularProgressIndicator()),
            ),
            const SizedBox(height: 24),
            TextButton.icon(
              onPressed: () async {
                await ProfileListRoute().push(context);
              },
              icon: const Icon(MdiIcons.accountGroup),
              label: Text(l10n.user_manageProfilesLabel),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileAvatar extends StatelessWidget {
  final Profile profile;

  /// The name, plus whatever it takes to tell it from an identically named
  /// profile. See `profileLabels`.
  final String label;
  final bool isActive;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _ProfileAvatar({
    required this.profile,
    required this.label,
    required this.isActive,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);

    // `InkWell` rather than `GestureDetector`: this is a button, and a bare
    // detector gives it no ripple, no focus ring, no keyboard activation, and
    // nothing for a screen reader to announce. The long press stays what it was
    // — an unlabelled shortcut to editing — so it is spelled out in the tooltip
    // and the semantic hint rather than left to be discovered.
    return Semantics(
      button: true,
      selected: isActive,
      label: label,
      hint: l10n.user_profileAvatarHint,
      child: Tooltip(
        message: l10n.user_profileAvatarTooltip(label),
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: isActive
                      ? colorScheme.primary
                      : colorScheme.surfaceContainerHighest,
                  child: Icon(
                    Icons.person,
                    size: 24,
                    color: isActive
                        ? colorScheme.onPrimary
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: 72,
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AddProfileAvatar extends StatelessWidget {
  final VoidCallback onTap;

  const _AddProfileAvatar({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);

    return Semantics(
      button: true,
      label: l10n.user_addProfileLabel,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: Colors.transparent,
                foregroundColor: colorScheme.onSurfaceVariant,
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: colorScheme.outline),
                  ),
                  child: Center(
                    child: Icon(
                      Icons.add,
                      size: 24,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: 72,
                child: Text(
                  l10n.user_addProfileButtonLabel,
                  style: Theme.of(context).textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

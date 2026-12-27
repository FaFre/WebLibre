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
import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nullability/nullability.dart';
import 'package:weblibre/features/settings/presentation/controllers/save_settings.dart';
import 'package:weblibre/features/settings/presentation/utils/auto_clean_interval_l10n.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/features/user/presentation/utils/delete_browsing_data_type_l10n.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/app_menu.dart';

/// Deleting browsing data on Quit, and on every start if wanted, with the
/// types to delete. One control for Settings and the onboarding's Privacy &
/// security page, writing through the settings save controller.
class AutoDeleteBrowsingDataSection extends ConsumerWidget {
  const AutoDeleteBrowsingDataSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final autoDeleteBrowsingData = ref
        .watch(
          storedGeneralSettingsProvider.select(
            (s) => EquatableValue(s.autoDeleteBrowsingData),
          ),
        )
        .value;
    final deleteOnStart = ref.watch(
      storedGeneralSettingsProvider.select(
        (s) => s.autoDeleteBrowsingDataOnStart,
      ),
    );
    final l10n = AppLocalizations.of(context);

    return Column(
      children: [
        SwitchListTile.adaptive(
          title: Text(l10n.settings_autoDeleteBrowsingDataTitle),
          subtitle: Text(
            deleteOnStart
                ? l10n.settings_autoDeleteBrowsingDataSubtitle
                : l10n.settings_autoDeleteBrowsingDataQuitOnlySubtitle,
          ),
          secondary: const Icon(MdiIcons.deleteClockOutline),
          value: autoDeleteBrowsingData != null,
          onChanged: (value) async {
            await ref
                .read(saveGeneralSettingsControllerProvider.notifier)
                .save(
                  (currentSettings) => currentSettings.copyWith
                      .autoDeleteBrowsingData(value ? {} : null),
                );
          },
        ),
        if (autoDeleteBrowsingData != null) ...[
          _DeleteBrowsingDataTypes(selectedTypes: autoDeleteBrowsingData),
          SwitchListTile.adaptive(
            title: Text(l10n.settings_autoDeleteOnStartTitle),
            subtitle: Text(l10n.settings_autoDeleteOnStartSubtitle),
            secondary: const Icon(MdiIcons.restart),
            value: deleteOnStart,
            onChanged: (value) async {
              await ref
                  .read(saveGeneralSettingsControllerProvider.notifier)
                  .save(
                    (currentSettings) => currentSettings.copyWith
                        .autoDeleteBrowsingDataOnStart(value),
                  );
            },
          ),
        ],
      ],
    );
  }
}

class _DeleteBrowsingDataTypes extends ConsumerWidget {
  final Set<DeleteBrowsingDataType> selectedTypes;

  const _DeleteBrowsingDataTypes({required this.selectedTypes});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8),
      child: Column(
        children: [
          for (final type in DeleteBrowsingDataType.values)
            CheckboxListTile.adaptive(
              value: selectedTypes.contains(type),
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(type.label(context)),
              subtitle: type
                  .description(context)
                  .mapNotNull((description) => Text(description)),
              onChanged: (value) async {
                final notifier = ref.read(
                  saveGeneralSettingsControllerProvider.notifier,
                );

                if (value == true) {
                  await notifier.save(
                    (currentSettings) =>
                        currentSettings.copyWith.autoDeleteBrowsingData({
                          ...currentSettings.autoDeleteBrowsingData!,
                          type,
                        }),
                  );
                } else {
                  await notifier.save(
                    (currentSettings) =>
                        currentSettings.copyWith.autoDeleteBrowsingData(
                          {...currentSettings.autoDeleteBrowsingData!}
                            ..remove(type),
                        ),
                  );
                }
              },
            ),
        ],
      ),
    );
  }
}

/// How long history is kept, shared with the onboarding like
/// [AutoDeleteBrowsingDataSection].
class AutoClearHistorySection extends ConsumerWidget {
  const AutoClearHistorySection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAutoCleanInterval = ref.watch(
      storedGeneralSettingsProvider.select((s) => s.historyAutoCleanInterval),
    );
    final l10n = AppLocalizations.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            title: Text(l10n.settings_autoClearHistoryTitle),
            subtitle: Text(l10n.settings_autoClearHistorySubtitle),
            leading: const Icon(Icons.history),
            contentPadding: EdgeInsets.zero,
          ),
          Padding(
            padding: const EdgeInsets.only(left: 40.0),
            child: AppDropdownMenu<Duration>(
              initialSelection: historyAutoCleanInterval,
              dropdownMenuEntries: [
                for (final interval in autoCleanIntervals)
                  DropdownMenuEntry(
                    value: interval,
                    label: formatAutoCleanInterval(l10n, interval),
                  ),
              ],
              onSelected: (value) async {
                await ref
                    .read(saveGeneralSettingsControllerProvider.notifier)
                    .save(
                      (currentSettings) => currentSettings.copyWith
                          .historyAutoCleanInterval(value ?? Duration.zero),
                    );
              },
            ),
          ),
        ],
      ),
    );
  }
}

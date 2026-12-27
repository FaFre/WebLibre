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
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/utils/units_l10n.dart';

/// How long history or unassigned tabs can be kept before they are cleared.
/// [Duration.zero] keeps them.
const autoCleanIntervals = [
  Duration.zero,
  Duration(days: 1),
  Duration(days: 3),
  Duration(days: 7),
  Duration(days: 14),
  Duration(days: 30),
  Duration(days: 90),
];

/// [interval] as the menus of [autoCleanIntervals] name it.
String formatAutoCleanInterval(AppLocalizations l10n, Duration interval) =>
    switch (interval.inDays) {
      0 => l10n.settings_durationNever,
      1 => l10n.settings_duration1Day,
      3 => l10n.settings_duration3Days,
      7 => l10n.settings_duration1Week,
      14 => l10n.settings_duration2Weeks,
      30 => l10n.settings_duration1Month,
      90 => l10n.settings_duration3Months,
      // Not offered, so only an imported settings file can bring one.
      _ => formatMinutes(l10n, interval.inMinutes),
    };

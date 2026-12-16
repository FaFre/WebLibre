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
import 'package:flutter_test/flutter_test.dart';
import 'package:weblibre/domain/feature_policy/feature_policy.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';

void main() {
  group('GeneralSettings.faviconLookup (#739)', () {
    test('defaults to Off, for existing installs too', () {
      expect(GeneralSettings.withDefaults().faviconLookup, FaviconLookup.off);
      // Settings stored before the setting existed have no value for it.
      final json = GeneralSettings.withDefaults().toJson()
        ..remove('faviconLookup');
      expect(GeneralSettings.fromJson(json).faviconLookup, FaviconLookup.off);
    });

    test('survives a toJson -> fromJson round-trip', () {
      for (final lookup in FaviconLookup.values) {
        final settings = GeneralSettings.withDefaults(faviconLookup: lookup);
        expect(
          GeneralSettings.fromJson(settings.toJson()).faviconLookup,
          lookup,
        );
      }
    });

    test('a value from a newer build reads as Off instead of throwing', () {
      final json = GeneralSettings.withDefaults(
        faviconLookup: FaviconLookup.duckDuckGo,
      ).toJson()..['faviconLookup'] = 'somethingNewer';

      expect(GeneralSettings.fromJson(json).faviconLookup, FaviconLookup.off);
    });

    test('is never hidden, so effective() keeps the choice', () {
      expect(
        FeatureId.privacyFaviconLookup.policy.availability,
        FeatureAvailability.alwaysAvailable,
      );
      final stored = GeneralSettings.withDefaults(
        faviconLookup: FaviconLookup.duckDuckGo,
      );
      for (final enabled in [true, false]) {
        final settings = stored.withVisibilitySwitch(
          VisibilitySwitch.privacyAdvanced,
          enabled: enabled,
        );
        expect(settings.effective().faviconLookup, FaviconLookup.duckDuckGo);
      }
    });
  });
}

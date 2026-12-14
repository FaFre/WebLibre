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
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:weblibre/domain/feature_policy/feature_policy.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';

void main() {
  group('GeneralSettings.uploadMetadataReview', () {
    test('defaults to Ask', () {
      expect(
        GeneralSettings.withDefaults().uploadMetadataReview,
        UploadMetadataReviewMode.ask,
      );
    });

    test('survives a toJson -> fromJson round-trip', () {
      for (final mode in UploadMetadataReviewMode.values) {
        final settings = GeneralSettings.withDefaults(
          uploadMetadataReview: mode,
        );
        expect(
          GeneralSettings.fromJson(settings.toJson()).uploadMetadataReview,
          mode,
        );
      }
    });

    test('a value from a newer build reads as Ask instead of throwing', () {
      final json = GeneralSettings.withDefaults(
        uploadMetadataReview: UploadMetadataReviewMode.off,
      ).toJson()..['uploadMetadataReview'] = 'somethingNewer';

      expect(
        GeneralSettings.fromJson(json).uploadMetadataReview,
        UploadMetadataReviewMode.ask,
      );
    });

    test('applies at Ask while the privacy switches are hidden, and the '
        'stored choice comes back when they are shown', () {
      final stored = GeneralSettings.withDefaults(
        uploadMetadataReview: UploadMetadataReviewMode.off,
      );
      final shown = stored.withVisibilitySwitch(
        VisibilitySwitch.privacyAdvanced,
        enabled: true,
      );
      final hidden = stored.withVisibilitySwitch(
        VisibilitySwitch.privacyAdvanced,
        enabled: false,
      );

      expect(
        shown.effective().uploadMetadataReview,
        UploadMetadataReviewMode.off,
      );
      expect(
        hidden.effective().uploadMetadataReview,
        UploadMetadataReviewMode.ask,
      );
      // Hiding never rewrites what is stored.
      expect(hidden.uploadMetadataReview, UploadMetadataReviewMode.off);
    });
  });
}

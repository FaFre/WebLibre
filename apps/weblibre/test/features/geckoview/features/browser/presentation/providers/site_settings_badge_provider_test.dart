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
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:weblibre/features/geckoview/domain/entities/states/tab.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/repositories/site_permissions.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/providers/site_settings_badge_provider.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/sheets/tracking_protection_provider.dart';
import 'package:weblibre/features/web_search/domain/controllers/sandbox_capture_controller.dart';

class _Permissions extends SitePermissionsRepository {
  _Permissions(this.permissions);

  final SitePermissions permissions;

  @override
  Future<SitePermissions?> build({
    required String origin,
    required bool isPrivate,
    required String? contextId,
  }) async => permissions;
}

const _origin = 'https://video.example';

Future<SiteSettingsBadgeState> _badge(
  SitePermissions permissions, {
  String? contextId,
}) {
  final container = ProviderContainer.test(
    overrides: [
      selectedTabStateProvider.overrideWithValue(
        TabState.$default(
          'tab',
        ).copyWith(url: Uri.parse('$_origin/watch'), contextId: contextId),
      ),
      sandboxSourceUriForTabProvider.overrideWith((ref, tabId) => null),
      hasTrackingProtectionExceptionProvider.overrideWith(
        (ref, tabId) => Future.value(false),
      ),
      sitePermissionsRepositoryProvider(
        origin: _origin,
        isPrivate: false,
        contextId: contextId,
      ).overrideWith(() => _Permissions(permissions)),
    ],
  );
  return container.read(showSiteSettingsBadgeProvider.future);
}

/// As the native side returns a container's: the decisions with the rules that
/// answer autoplay there, which block both kinds.
SitePermissions _inContainer({
  required AutoplayStatus audible,
  required AutoplayStatus inaudible,
  SitePermissionStatus? location,
}) => SitePermissions(
  origin: _origin,
  location: location,
  autoplayAudible: audible,
  autoplayInaudible: inaudible,
  autoplayAudibleDefault: AutoplayStatus.blocked,
  autoplayInaudibleDefault: AutoplayStatus.blocked,
  savedAt: 0,
);

void main() {
  // The engine keeps WebLibre's own answer to autoplay in a container, so any
  // site that tried to autoplay showed a badge for a setting nobody changed.
  group('in a container', () {
    test('autoplay as the rules answer it shows no badge', () async {
      expect(
        await _badge(
          _inContainer(
            audible: AutoplayStatus.blocked,
            inaudible: AutoplayStatus.blocked,
          ),
          contextId: 'container-work',
        ),
        SiteSettingsBadgeState.hidden,
      );
    });

    for (final (name, audible, inaudible) in [
      ('audible', AutoplayStatus.allowed, AutoplayStatus.blocked),
      ('inaudible', AutoplayStatus.blocked, AutoplayStatus.allowed),
    ]) {
      test('allowed $name autoplay shows as weakened', () async {
        expect(
          await _badge(
            _inContainer(audible: audible, inaudible: inaudible),
            contextId: 'container-work',
          ),
          SiteSettingsBadgeState.weakened,
        );
      });
    }

    test('another decision still shows', () async {
      expect(
        await _badge(
          _inContainer(
            audible: AutoplayStatus.blocked,
            inaudible: AutoplayStatus.blocked,
            location: SitePermissionStatus.blocked,
          ),
          contextId: 'container-work',
        ),
        SiteSettingsBadgeState.improved,
      );
    });
  });

  // A normal tab's row starts with audible blocked and inaudible allowed.
  group('in a normal tab', () {
    for (final (audible, inaudible, expected) in [
      (
        AutoplayStatus.blocked,
        AutoplayStatus.allowed,
        SiteSettingsBadgeState.hidden,
      ),
      (
        AutoplayStatus.blocked,
        AutoplayStatus.blocked,
        SiteSettingsBadgeState.improved,
      ),
      (
        AutoplayStatus.allowed,
        AutoplayStatus.allowed,
        SiteSettingsBadgeState.weakened,
      ),
    ]) {
      test('${audible.name}/${inaudible.name} is ${expected.name}', () async {
        expect(
          await _badge(
            SitePermissions(
              origin: _origin,
              autoplayAudible: audible,
              autoplayInaudible: inaudible,
              savedAt: 0,
            ),
          ),
          expected,
        );
      });
    }
  });
}

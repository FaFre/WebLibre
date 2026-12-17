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
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:weblibre/features/geckoview/features/preferences/data/repositories/preference_settings.dart';
import 'package:weblibre/features/user/data/database/database.dart';
import 'package:weblibre/features/user/data/providers.dart';

const _channelPrefix =
    'dev.flutter.pigeon.flutter_mozilla_components.GeckoPrefApi';

/// What Gecko 161 and 162 stopped reading.
const _retiredIn162 = {
  'app.normandy.enabled',
  'media.peerconnection.mtransport_process',
  'nimbus.profilesdatastoreservice.enabled',
  'nimbus.profilesdatastoreservice.read.enabled',
  'nimbus.profilesdatastoreservice.sync.enabled',
  'toolkit.telemetry.debugSlowSql',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a profile from before 162 gives up the preferences it retired, '
      'once', () async {
    final resets = <Set<String>>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const codec = StandardMessageCodec();

    void answer(String method, Object? Function(Object? argument) reply) {
      final channel = '$_channelPrefix.$method';
      messenger.setMockMessageHandler(channel, (message) async {
        final arguments = codec.decodeMessage(message)! as List<Object?>;
        return codec.encodeMessage([reply(arguments.single)]);
      });
      addTearDown(() => messenger.setMockMessageHandler(channel, null));
    }

    answer('getPrefs', (_) => <String, Object?>{});
    answer('applyPrefs', (_) => <String, Object?>{});
    answer('applyDefaultPrefs', (_) => <String, Object?>{});
    answer('resetPrefs', (names) {
      resets.add((names! as List<Object?>).cast<String>().toSet());
      return null;
    });

    final db = UserDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    // The version every profile has that ran the last release.
    await db.settingDao.updateSetting(
      'preferenceMigrationVersion',
      'preferenceMigration',
      4,
    );

    final container = ProviderContainer(
      overrides: [userDatabaseProvider.overrideWith((ref) => db)],
    );
    addTearDown(container.dispose);
    final service = container.read(
      startupPreferenceEnforcementServiceProvider.notifier,
    );

    await service.apply();
    expect(resets, [_retiredIn162]);

    await service.apply();
    expect(resets, hasLength(1));
  });
}

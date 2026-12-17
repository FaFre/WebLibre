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
import 'dart:async';

import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/engine_settings_replication.dart';
import 'package:weblibre/features/user/data/models/engine_settings.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/engine_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';

class _General extends GeneralSettingsRepository {
  @override
  Stream<GeneralSettings> build() =>
      Stream.value(GeneralSettings.withDefaults());
}

class _Engine extends EngineSettingsRepository {
  _Engine(this.initial);

  final EngineSettings initial;

  @override
  Stream<EngineSettings> build() => Stream.value(initial);

  void set(EngineSettings settings) => state = AsyncData(settings);
}

const _storeChannel =
    'dev.flutter.pigeon.flutter_mozilla_components.GeckoEngineSettingsApi'
    '.storeSettingsForStart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  test('native gets all settings to store, on start and after a '
      'change', () async {
    final stored = <GeckoEngineSettings>[];
    const codec = GeckoTrackingProtectionApi.pigeonChannelCodec;
    binding.defaultBinaryMessenger.allMessagesHandler =
        (channel, handler, message) async {
          if (channel == _storeChannel) {
            final arguments = codec.decodeMessage(message)! as List<Object?>;
            stored.add(arguments.single! as GeckoEngineSettings);
          }
          return codec.encodeMessage(<Object?>[null]);
        };
    addTearDown(() => binding.defaultBinaryMessenger.allMessagesHandler = null);

    final settings = EngineSettings.withDefaults(
      dohSettingsMode: DohSettingsMode.max,
      locales: ['de-DE'],
    );
    final engine = _Engine(settings);
    final container = ProviderContainer(
      overrides: [
        generalSettingsRepositoryProvider.overrideWith(_General.new),
        engineSettingsRepositoryProvider.overrideWith(() => engine),
      ],
    );
    addTearDown(container.dispose);

    // The service talks to a lot of native besides; its other calls get no
    // useful answer here, and what that fails is not what this checks. The
    // checks stay outside: a guarded zone would swallow theirs too.
    void ignoringOtherCalls(void Function() body) =>
        runZonedGuarded(body, (_, _) {});

    ignoringOtherCalls(() {
      container.listen(engineSettingsReplicationServiceProvider, (_, _) {});
    });
    await pumpEventQueue();

    expect(stored, hasLength(1));
    expect(stored.last.dohSettings?.dohSettingsMode, DohSettingsMode.max);
    expect(stored.last.locales, ['de-DE']);

    ignoringOtherCalls(
      () => engine.set(settings.copyWith(javascriptEnabled: false)),
    );
    await pumpEventQueue();

    // Everything again, not only what changed: native keeps no other copy to
    // merge a change into.
    expect(stored, hasLength(2));
    expect(stored.last.javascriptEnabled, isFalse);
    expect(stored.last.dohSettings?.dohSettingsMode, DohSettingsMode.max);
  });
}

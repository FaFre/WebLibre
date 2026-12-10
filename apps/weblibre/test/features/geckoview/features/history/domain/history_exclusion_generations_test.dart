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
import 'package:flutter/services.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:weblibre/features/geckoview/features/history/domain/services/history_exclusion_replication.dart';

// Every API of gecko.g.dart shares one codec; this one is exported.
const _codec = GeckoTrackingProtectionApi.pigeonChannelCodec;
const _beginEpochChannel =
    'dev.flutter.pigeon.flutter_mozilla_components.GeckoBrowserApi.beginAppHalfEpoch';

/// Native's epoch counter: every ask names a newer app half.
class _FakeNativeEpochs {
  int asks = 0;

  /// The next ask fails, as a channel that is not set up yet would.
  bool failNext = false;

  void install() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockDecodedMessageHandler<Object?>(
          const BasicMessageChannel<Object?>(_beginEpochChannel, _codec),
          (message) async {
            if (failNext) {
              failNext = false;
              return <Object?>['unavailable', 'not attached', null];
            }
            return <Object?>[++asks];
          },
        );
  }

  void uninstall() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockDecodedMessageHandler<Object?>(
          const BasicMessageChannel<Object?>(_beginEpochChannel, _codec),
          null,
        );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeNativeEpochs native;

  setUp(() {
    native = _FakeNativeEpochs()..install();
    addTearDown(native.uninstall);
  });

  HistoryExclusionGenerations appHalf() {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    return container.read(historyExclusionGenerationsProvider.notifier);
  }

  test('an app half asks native for its epoch once, before its first '
      'read', () async {
    final generations = appHalf();
    expect(native.asks, 0);

    final orders = await Future.wait([
      generations.next(),
      generations.next(),
      generations.next(),
    ]);

    expect(native.asks, 1);
    expect(orders.map((order) => order.epoch).toSet(), {1});
    expect(orders.map((order) => order.generation), [1, 2, 3]);
  });

  test('a new app half reads under a newer epoch, counting from one '
      'again', () async {
    final first = appHalf();
    await first.next();
    await first.next();

    final replacement = appHalf();
    final order = await replacement.next();

    expect(order.epoch, 2);
    expect(order.generation, 1);
  });

  test('a failed ask is asked again by the next read', () async {
    final generations = appHalf();
    native.failNext = true;

    await expectLater(generations.next(), throwsA(isA<PlatformException>()));

    final order = await generations.next();
    expect(order.epoch, 1);
    expect(native.asks, 1);
  });
}

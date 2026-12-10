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
 */
import 'package:flutter/services.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:weblibre/features/geckoview/domain/providers/app_half_epoch.dart';
import 'package:weblibre/features/geckoview/features/history/domain/services/history_exclusion_replication.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/isolation_holds.dart';

import '../../fake_isolation_holds_service.dart';

class _NothingHeld extends HeldIsolationRoutes {
  @override
  Future<Map<String, Map<String, String?>>> build() async => const {};
}

IsolationHold _hold(String holdId) => IsolationHold(
  holdId: holdId,
  contextId: 'iso1_a',
  containerId: 'work',
  lifetime: IsolationHoldLifetime.process,
);

void main() {
  late FakeIsolationHoldsService native;
  setUp(() => native = FakeIsolationHoldsService());

  /// A Dart run against [native]: one app half.
  ProviderContainer appHalf() {
    final container = ProviderContainer(
      overrides: [
        appHalfEpochProvider.overrideWith((ref) => native.appHalfEpoch()),
        geckoIsolationHoldsServiceProvider.overrideWithValue(native),
        heldIsolationRoutesProvider.overrideWith(_NothingHeld.new),
        isolationHoldsTimeoutsProvider.overrideWithValue((
          load: const Duration(milliseconds: 200),
          reply: const Duration(milliseconds: 100),
        )),
      ],
    );
    addTearDown(container.dispose);
    container.listen(isolationHoldsProvider, (_, _) {});
    return container;
  }

  test('the history reads and the isolation holds of one app half share '
      "one epoch, asked for once, whichever asks first", () async {
    var asks = 0;
    final container = ProviderContainer(
      overrides: [
        appHalfEpochProvider.overrideWith(
          (ref) => AppHalfEpoch(() {
            asks++;
            return native.beginEpoch();
          }),
        ),
        geckoIsolationHoldsServiceProvider.overrideWithValue(native),
        heldIsolationRoutesProvider.overrideWith(_NothingHeld.new),
      ],
    );
    addTearDown(container.dispose);

    final (order, holds) = await (
      container.read(historyExclusionGenerationsProvider.notifier).next(),
      container.read(isolationHoldsProvider.future),
    ).wait;

    expect(asks, 1);
    expect(order.epoch, holds.epoch);
    expect(native.firstBinds, 1);
  });

  test('a rebuild of the holds binds again under the same epoch, and the '
      'history reads go on counting under it', () async {
    final container = appHalf();
    final generations = container.read(
      historyExclusionGenerationsProvider.notifier,
    );
    final first = await generations.next();
    final bound = await container.read(isolationHoldsProvider.future);

    container.invalidate(isolationHoldsProvider);
    final rebound = await container.read(isolationHoldsProvider.future);
    final next = await generations.next();

    expect(rebound.epoch, bound.epoch);
    expect(native.calls.where((call) => call == 'bind'), hasLength(2));
    expect(native.firstBinds, 1);
    expect(next.epoch, first.epoch);
    expect(next.generation, first.generation + 1);
    // Its mutations still land.
    await container.read(isolationHoldsProvider.notifier).hold([_hold('a')]);
    expect(native.holds.keys, ['a']);
  });

  test("a replacement's first history read refuses the replaced half's hold "
      'mutations before its own holds bind', () async {
    final replaced = appHalf();
    await replaced.read(isolationHoldsProvider.future);

    final replacement = ProviderContainer(
      overrides: [
        appHalfEpochProvider.overrideWith((ref) => native.appHalfEpoch()),
      ],
    );
    addTearDown(replacement.dispose);
    // The startup history push, before Gecko or the holds.
    final order = await replacement
        .read(historyExclusionGenerationsProvider.notifier)
        .next();

    await expectLater(
      replaced.read(isolationHoldsProvider.notifier).hold([_hold('late')]),
      throwsA(
        isA<PlatformException>().having(
          (e) => e.code,
          'code',
          GeckoIsolationHoldsService.staleEpoch,
        ),
      ),
    );
    expect(native.holds, isEmpty);
    expect(order.epoch, 2);
  });

  test("the replaced half's recovery of a reply it lost reads the "
      "replacement's epoch, and stops", () async {
    final replaced = appHalf();
    await replaced.read(isolationHoldsProvider.future);

    // Lands, and its reply never comes.
    native.silenceNextHoldReply = true;
    final late = replaced.read(isolationHoldsProvider.notifier).hold([
      _hold('landed'),
    ]);
    await pumpEventQueue();

    // A replacement is named while the replaced half waits for the reply.
    await native.beginEpoch();

    await expectLater(
      late,
      throwsA(
        isA<PlatformException>().having(
          (e) => e.code,
          'code',
          GeckoIsolationHoldsService.staleEpoch,
        ),
      ),
    );
    // Not asked again: the hold that landed stays as it is.
    expect(native.calls.where((call) => call.startsWith('hold')), hasLength(1));
    expect(native.holds.keys, ['landed']);
  });

  test(
    'a failed ask is asked again by whichever needs the epoch next',
    () async {
      var asks = 0;
      final epoch = AppHalfEpoch(() async {
        if (asks++ == 0) throw PlatformException(code: 'channel-error');
        return 7;
      });

      await expectLater(epoch.epoch, throwsA(isA<PlatformException>()));
      expect(await epoch.epoch, 7);
      expect(await epoch.epoch, 7);
      expect(asks, 2);
    },
  );
}

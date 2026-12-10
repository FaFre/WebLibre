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
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:weblibre/core/async/coalescing_runner.dart';

/// A pass each test lets finish by hand, counting how many started and
/// whether two ever ran at once.
class _Passes {
  final gates = <Completer<void>>[];
  int running = 0;
  bool overlapped = false;

  int get started => gates.length;

  Future<void> pass() async {
    final gate = Completer<void>();
    gates.add(gate);
    if (++running > 1) overlapped = true;
    try {
      await gate.future;
    } finally {
      running--;
    }
  }

  void finish(int index) => gates[index].complete();

  void fail(int index, Object error) => gates[index].completeError(error);
}

void main() {
  test('calls during a pass add one follow-up and share its run', () async {
    final passes = _Passes();
    final runner = CoalescingRunner(passes.pass);

    final first = runner.run();
    final second = runner.run();
    final third = runner.run();
    var settled = false;
    unawaited(first.whenComplete(() => settled = true));

    expect(identical(first, second), isTrue);
    expect(identical(first, third), isTrue);
    expect(passes.started, 1);

    passes.finish(0);
    await pumpEventQueue();
    expect(passes.started, 2);
    expect(settled, isFalse);

    passes.finish(1);
    await first;
    expect(passes.started, 2);
    expect(passes.overlapped, isFalse);
  });

  test('a call before the first await asks for a follow-up', () async {
    var started = 0;
    var running = 0;
    var overlapped = false;
    late final CoalescingRunner runner;
    Future<void>? reentered;
    runner = CoalescingRunner(() async {
      started++;
      if (++running > 1) overlapped = true;
      // Before the pass's first await.
      if (started == 1) reentered = runner.run();
      await Future<void>.delayed(Duration.zero);
      running--;
    });

    final run = runner.run();
    expect(identical(run, reentered), isTrue);
    await run;
    expect(started, 2);
    expect(overlapped, isFalse);
  });

  test(
    'an error ends the run for every caller; the next run starts fresh',
    () async {
      final passes = _Passes();
      final runner = CoalescingRunner(passes.pass);

      final first = runner.run();
      final second = runner.run();
      passes.fail(0, StateError('pass failed'));

      await expectLater(first, throwsStateError);
      await expectLater(second, throwsStateError);
      // The follow-up the second call asked for is dropped with the run.
      expect(passes.started, 1);

      final next = runner.run();
      expect(identical(next, first), isFalse);
      expect(passes.started, 2);
      passes.finish(1);
      await next;
      expect(passes.started, 2);
    },
  );

  test('keepGoing false skips a requested follow-up', () async {
    final passes = _Passes();
    var keepGoing = true;
    final runner = CoalescingRunner(passes.pass, keepGoing: () => keepGoing);

    final first = runner.run();
    unawaited(runner.run());
    keepGoing = false;
    passes.finish(0);
    await first;
    expect(passes.started, 1);

    // It governs only follow-ups: a new run still makes its first pass.
    final next = runner.run();
    expect(passes.started, 2);
    passes.finish(1);
    await next;
  });

  test('a call from a completion listener starts a fresh run', () async {
    final passes = _Passes();
    final runner = CoalescingRunner(passes.pass);
    Future<void>? fromListener;

    final first = runner.run();
    unawaited(first.then((_) => fromListener = runner.run()));
    passes.finish(0);
    await first;
    await pumpEventQueue();

    expect(fromListener, isNotNull);
    expect(identical(fromListener, first), isFalse);
    expect(passes.started, 2);
    passes.finish(1);
    await fromListener;
    expect(passes.started, 2);
  });
}

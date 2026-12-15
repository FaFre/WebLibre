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

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_lock.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/utils/tab_lock_actions.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_freeze.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

import '../../../../../../presentation/widgets/app_messenger_builder.dart';

const _frozenMessage = 'Resume the container first';

/// Answers "Resume {container} and open?" for a refused move with [answer].
class _Freeze extends ContainerFreezeService {
  _Freeze(this.answer);

  final Future<bool?> Function() answer;
  final asked = <(String, String?)>[];

  @override
  void build() {}

  @override
  Future<bool?> resumeToMove(String tabId, String? targetId) {
    asked.add((tabId, targetId));
    return answer();
  }
}

/// A move that gives [results] in turn.
class _Move {
  _Move(this.results);

  final List<ContainerMoveResult> results;
  int calls = 0;

  Future<ContainerMoveResult> call() async => results[calls++];
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A screen whose "move" button moves tab `t1` into `work` with [move], and
/// records the result in [results]. [shown] false takes the button away.
Future<void> _pump(
  WidgetTester tester,
  _Freeze freeze,
  Future<ContainerMoveResult> Function() move,
  List<ContainerMoveResult> results, {
  ValueNotifier<bool>? shown,
}) async {
  final show = shown ?? ValueNotifier(true);
  if (shown == null) addTearDown(show.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [containerFreezeServiceProvider.overrideWith(() => freeze)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: appMessengerBuilder,
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: show,
            builder: (context, visible, _) => visible
                ? Consumer(
                    builder: (context, ref, _) => TextButton(
                      onPressed: () async => results.add(
                        await moveTabResumingFrozen(
                          context,
                          ref.read,
                          tabId: 't1',
                          targetId: 'work',
                          move: move,
                        ),
                      ),
                      child: const Text('move'),
                    ),
                  )
                : const Text('closed'),
          ),
        ),
      ),
    ),
  );
}

void main() {
  const frozen = ContainerMoveResult.containerFrozen;
  const moved = ContainerMoveResult.moved;

  testWidgets('a move a frozen container refuses asks to resume it, and the '
      'tab moves once it is resumed', (tester) async {
    final freeze = _Freeze(() async => true);
    final move = _Move([frozen, moved]);
    final results = <ContainerMoveResult>[];
    await _pump(tester, freeze, move.call, results);

    await tester.tap(find.text('move'));
    await _settle(tester);

    expect(freeze.asked, [('t1', 'work')]);
    expect(move.calls, 2);
    expect(results, [moved]);
    expect(find.text(_frozenMessage), findsNothing);
  });

  testWidgets('Cancel leaves the tab, and the refusal is not said again', (
    tester,
  ) async {
    final freeze = _Freeze(() async => false);
    final move = _Move([frozen]);
    final results = <ContainerMoveResult>[];
    await _pump(tester, freeze, move.call, results);

    await tester.tap(find.text('move'));
    await _settle(tester);

    expect(freeze.asked, hasLength(1));
    expect(move.calls, 1);
    expect(results, [frozen]);
    expect(find.text(_frozenMessage), findsNothing);
  });

  testWidgets('a second refusal after the Resume is said', (tester) async {
    final freeze = _Freeze(() async => true);
    final move = _Move([frozen, frozen]);
    final results = <ContainerMoveResult>[];
    await _pump(tester, freeze, move.call, results);

    await tester.tap(find.text('move'));
    await _settle(tester);

    expect(freeze.asked, hasLength(1));
    expect(move.calls, 2);
    expect(find.text(_frozenMessage), findsOneWidget);
  });

  testWidgets('with nothing left to resume, the refusal is said as before', (
    tester,
  ) async {
    final freeze = _Freeze(() async => null);
    final move = _Move([frozen]);
    final results = <ContainerMoveResult>[];
    await _pump(tester, freeze, move.call, results);

    await tester.tap(find.text('move'));
    await _settle(tester);

    expect(move.calls, 1);
    expect(find.text(_frozenMessage), findsOneWidget);
  });

  testWidgets('any other refusal is said, and nothing is asked', (
    tester,
  ) async {
    final freeze = _Freeze(() async => true);
    final move = _Move([ContainerMoveResult.containerBeingDeleted]);
    final results = <ContainerMoveResult>[];
    await _pump(tester, freeze, move.call, results);

    await tester.tap(find.text('move'));
    await _settle(tester);

    expect(freeze.asked, isEmpty);
    expect(move.calls, 1);
    expect(find.text('This container is being deleted'), findsOneWidget);
  });

  testWidgets('asks when what moved the tab has closed by the time it is '
      'refused, as a menu does', (tester) async {
    final freeze = _Freeze(() async => true);
    final results = <ContainerMoveResult>[];
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    final gone = Completer<void>();
    var calls = 0;
    Future<ContainerMoveResult> moveClosingMenu() async {
      calls++;
      if (calls > 1) return moved;
      // The menu closes as the move starts, and is gone when it is refused.
      shown.value = false;
      await gone.future;
      return frozen;
    }

    await _pump(tester, freeze, moveClosingMenu, results, shown: shown);

    await tester.tap(find.text('move'));
    await _settle(tester);
    expect(find.text('move'), findsNothing);
    gone.complete();
    await _settle(tester);

    expect(freeze.asked, [('t1', 'work')]);
    expect(calls, 2);
    expect(results, [moved]);
  });
}

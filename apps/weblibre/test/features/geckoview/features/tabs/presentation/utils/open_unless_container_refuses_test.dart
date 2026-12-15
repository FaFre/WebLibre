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

import 'package:flutter_hooks/flutter_hooks.dart' show ObjectRef;
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/utils/container_actions.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

import '../../../../../../presentation/widgets/app_messenger_builder.dart';

const _frozenMessage = 'Resume the container first';

/// Answers "Resume {container} and open?" with [answer].
class _Freeze extends ContainerFreezeService {
  _Freeze(this.answer);

  final Future<bool> Function(String containerId) answer;
  final asked = <String>[];

  @override
  void build() {}

  @override
  Future<bool> resumeToOpen(String containerId) {
    asked.add(containerId);
    return answer(containerId);
  }
}

/// An open that throws [refusals] in turn, then opens `tab-<n>`.
class _Open {
  _Open(this.refusals);

  final List<ContainerRefusedTabException> refusals;
  int calls = 0;

  Future<String> call() async {
    calls++;
    if (refusals.isNotEmpty) throw refusals.removeAt(0);
    return 'tab-$calls';
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A screen whose "open" button opens through the helper with [open], and
/// records what it returned in [results].
Future<void> _pump(
  WidgetTester tester,
  _Freeze freeze,
  Future<String> Function() open,
  List<String?> results, {
  bool Function()? stillWanted,
  ObjectRef<bool>? resuming,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [containerFreezeServiceProvider.overrideWith(() => freeze)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: appMessengerBuilder,
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () async => results.add(
                await openUnlessContainerRefuses(
                  context,
                  ref.read,
                  open,
                  stillWanted: stillWanted,
                  resuming: resuming,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  const frozen = ContainerFrozenException('work');

  testWidgets('a frozen container that refuses is asked to resume, and on '
      'Resume the same open runs once more', (tester) async {
    final freeze = _Freeze((_) async => true);
    final open = _Open([frozen]);
    final results = <String?>[];
    await _pump(tester, freeze, open.call, results);

    await tester.tap(find.text('open'));
    await _settle(tester);

    expect(freeze.asked, ['work']);
    expect(open.calls, 2);
    expect(results, ['tab-2']);
    expect(find.text(_frozenMessage), findsNothing);
  });

  testWidgets('Cancel opens nothing, and the refusal is not said again', (
    tester,
  ) async {
    final freeze = _Freeze((_) async => false);
    final open = _Open([frozen]);
    final results = <String?>[];
    await _pump(tester, freeze, open.call, results);

    await tester.tap(find.text('open'));
    await _settle(tester);

    expect(freeze.asked, ['work']);
    expect(open.calls, 1);
    expect(results, [null]);
    expect(find.text(_frozenMessage), findsNothing);
  });

  testWidgets('a second refusal after the Resume is said, and not asked '
      'again', (tester) async {
    final freeze = _Freeze((_) async => true);
    final open = _Open([frozen, frozen]);
    final results = <String?>[];
    await _pump(tester, freeze, open.call, results);

    await tester.tap(find.text('open'));
    await _settle(tester);

    expect(freeze.asked, ['work']);
    expect(open.calls, 2);
    expect(results, [null]);
    expect(find.text(_frozenMessage), findsOneWidget);
  });

  testWidgets('a container being deleted is said, and nothing is asked', (
    tester,
  ) async {
    final freeze = _Freeze((_) async => true);
    final open = _Open([const ContainerBeingDeletedException('work')]);
    final results = <String?>[];
    await _pump(tester, freeze, open.call, results);

    await tester.tap(find.text('open'));
    await _settle(tester);

    expect(freeze.asked, isEmpty);
    expect(open.calls, 1);
    expect(results, [null]);
    expect(find.text('This container is being deleted'), findsOneWidget);
  });

  testWidgets('nothing opens after the Resume once it is no longer wanted', (
    tester,
  ) async {
    var wanted = true;
    final freeze = _Freeze((_) async {
      wanted = false;
      return true;
    });
    final open = _Open([frozen]);
    final results = <String?>[];
    await _pump(tester, freeze, open.call, results, stillWanted: () => wanted);

    await tester.tap(find.text('open'));
    await _settle(tester);

    expect(freeze.asked, ['work']);
    expect(open.calls, 1);
    expect(results, [null]);
  });

  testWidgets('opens that share resuming ask one question at a time', (
    tester,
  ) async {
    final answer = Completer<bool>();
    final freeze = _Freeze((_) => answer.future);
    final open = _Open([frozen, frozen]);
    final results = <String?>[];
    final resuming = ObjectRef(false);
    await _pump(tester, freeze, open.call, results, resuming: resuming);

    await tester.tap(find.text('open'));
    await _settle(tester);
    expect(resuming.value, isTrue);
    // Refused while the first is asked: nothing opens, nothing is asked.
    await tester.tap(find.text('open'));
    await _settle(tester);

    expect(freeze.asked, ['work']);
    expect(open.calls, 2);
    expect(results, [null]);
    expect(find.text(_frozenMessage), findsNothing);

    answer.complete(true);
    await _settle(tester);

    expect(freeze.asked, ['work']);
    expect(open.calls, 3);
    expect(results, [null, 'tab-3']);
    expect(resuming.value, isFalse);
  });

  testWidgets('asks when what asked has closed by the time it is refused, as '
      'a menu does', (tester) async {
    final freeze = _Freeze((_) async => true);
    final results = <String?>[];
    final show = ValueNotifier(true);
    addTearDown(show.dispose);
    var calls = 0;
    // Completed once the menu is gone.
    final gone = Completer<void>();
    Future<String> open() async {
      calls++;
      // The menu closes as the open starts, once, and is gone when the
      // refusal comes.
      if (calls == 1) {
        show.value = false;
        await gone.future;
        throw frozen;
      }
      return 'tab-$calls';
    }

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
              builder: (context, shown, _) => shown
                  ? Consumer(
                      builder: (context, ref, _) => TextButton(
                        onPressed: () async => results.add(
                          await openUnlessContainerRefuses(
                            context,
                            ref.read,
                            open,
                          ),
                        ),
                        child: const Text('open'),
                      ),
                    )
                  : const Text('closed'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await _settle(tester);
    expect(find.text('closed'), findsOneWidget);
    expect(find.text('open'), findsNothing);
    gone.complete();
    await _settle(tester);

    expect(freeze.asked, ['work']);
    expect(calls, 2);
    expect(results, ['tab-2']);
  });
}

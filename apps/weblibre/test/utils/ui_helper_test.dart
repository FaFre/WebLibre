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
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

import '../presentation/widgets/app_messenger_builder.dart';

/// Records each answer an Undo or Retry gives, in order.
class _Answers {
  final values = <(String, bool)>[];

  void track(String label, Future<bool> answer) {
    unawaited(answer.then((tapped) => values.add((label, tapped))));
  }
}

/// A screen with a button per [actions], each run with the screen's context.
class _Buttons extends StatelessWidget {
  final Map<String, void Function(BuildContext context)> actions;

  const _Buttons(this.actions);

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        for (final MapEntry(key: label, value: action) in actions.entries)
          FilledButton(onPressed: () => action(context), child: Text(label)),
      ],
    ),
  );
}

Widget _app({required Widget home, bool appMessenger = true}) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: appMessenger ? appMessengerBuilder : null,
  home: home,
);

void main() {
  late _Answers answers;

  setUp(() => answers = _Answers());

  void undo(BuildContext context, String message) =>
      answers.track(message, ui_helper.showUndoMessage(context, message));

  void clear(BuildContext context) =>
      ScaffoldMessenger.of(context).clearSnackBars();

  /// Lets the message on screen time out and the next one come in.
  Future<void> next(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  testWidgets('a persistent Retry stays, and comes back after a message that '
      'replaces it', (tester) async {
    Future<bool>? answer;
    await tester.pumpWidget(
      _app(
        home: _Buttons({
          'fail': (context) => answer = ui_helper.retryErrorMessengerFor(
            context,
            persist: true,
          )('failed'),
          'switch': (context) => ui_helper.showTabSwitchMessage(context),
        }),
      ),
    );

    await tester.tap(find.text('fail'));
    await tester.pumpAndSettle();
    // Never times out by itself.
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('failed'), findsOneWidget);

    await tester.tap(find.text('switch'));
    await tester.pumpAndSettle();
    expect(find.text('New tab opened'), findsOneWidget);
    expect(find.text('failed'), findsNothing);

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('failed'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(await answer, isTrue);
    expect(find.text('failed'), findsNothing);
  });

  testWidgets('the plain clear keeps a queued Undo, which answers once '
      'when it times out', (tester) async {
    await tester.pumpWidget(
      _app(
        home: _Buttons({
          'delete': (context) {
            undo(context, 'A deleted');
            undo(context, 'B deleted');
          },
          'clear': clear,
        }),
      ),
    );

    await tester.tap(find.text('delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('clear'));
    await tester.pumpAndSettle();
    expect(answers.values, isEmpty);

    expect(find.text('A deleted'), findsOneWidget);
    await next(tester);
    expect(find.text('B deleted'), findsOneWidget);
    await next(tester);

    expect(find.text('A deleted'), findsNothing);
    expect(find.text('B deleted'), findsNothing);
    expect(answers.values, [('A deleted', false), ('B deleted', false)]);
  });

  testWidgets('repeated clears before the Undos come back put each back '
      'once, in order, behind the message that replaced them', (tester) async {
    await tester.pumpWidget(
      _app(
        home: _Buttons({
          'delete A': (context) => undo(context, 'A deleted'),
          'replace': (context) {
            clear(context);
            undo(context, 'B deleted');
            clear(context);
            clear(context);
            ui_helper.showInfoMessage(context, 'replaced');
          },
        }),
      ),
    );

    await tester.tap(find.text('delete A'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('replace'));
    await tester.pumpAndSettle();

    expect(find.text('replaced'), findsOneWidget);
    await next(tester);
    expect(find.text('A deleted'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('B deleted'), findsOneWidget);
    await next(tester);

    // Nothing comes back a second time.
    await next(tester);
    expect(find.byType(SnackBar), findsNothing);
    expect(answers.values, [('A deleted', true), ('B deleted', false)]);
  });

  testWidgets('an answered Undo does not come back after a clear', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        home: _Buttons({
          'delete': (context) {
            undo(context, 'A deleted');
            undo(context, 'B deleted');
          },
          'clear': clear,
        }),
      ),
    );

    await tester.tap(find.text('delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pump();
    // While A animates out, B still queued.
    await tester.tap(find.text('clear'));
    await tester.pumpAndSettle();

    expect(find.text('A deleted'), findsNothing);
    expect(find.text('B deleted'), findsOneWidget);
    await next(tester);
    expect(answers.values, [('A deleted', true), ('B deleted', false)]);
  });

  testWidgets('removing the Undo on screen answers it at once, and keeps the '
      'queued ones', (tester) async {
    await tester.pumpWidget(
      _app(
        home: _Buttons({
          'delete': (context) {
            undo(context, 'A deleted');
            undo(context, 'B deleted');
          },
          'remove': (context) =>
              ScaffoldMessenger.of(context).removeCurrentSnackBar(),
        }),
      ),
    );

    await tester.tap(find.text('delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('remove'));
    await tester.pumpAndSettle();

    expect(answers.values, [('A deleted', false)]);
    expect(find.text('B deleted'), findsOneWidget);
  });

  testWidgets('the messenger going answers every Undo still pending', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        home: _Buttons({
          'delete': (context) {
            undo(context, 'A deleted');
            undo(context, 'B deleted');
          },
        }),
      ),
    );

    await tester.tap(find.text('delete'));
    await tester.pumpAndSettle();
    // A on screen, B queued behind it.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();

    expect(answers.values, [('A deleted', false), ('B deleted', false)]);
  });

  testWidgets('a Retry asked for by a widget that is gone still shows, and '
      'answers its tap', (tester) async {
    late Future<bool> Function(String message) offer;
    final showSheet = ValueNotifier(true);
    addTearDown(showSheet.dispose);

    await tester.pumpWidget(
      _app(
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: showSheet,
            builder: (context, shown, _) => shown
                ? Builder(
                    builder: (context) => FilledButton(
                      // As the container menu does before its await.
                      onPressed: () =>
                          offer = ui_helper.retryErrorMessengerFor(context),
                      child: const Text('capture'),
                    ),
                  )
                : const Text('closed'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('capture'));
    showSheet.value = false;
    await tester.pumpAndSettle();
    expect(find.text('closed'), findsOneWidget);

    answers.track('failed', offer('failed'));
    await tester.pumpAndSettle();
    expect(find.text('failed'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(answers.values, [('failed', true)]);
  });

  testWidgets('outside the app messenger an Undo is not shown, and answers '
      'at once', (tester) async {
    await tester.pumpWidget(
      _app(
        appMessenger: false,
        home: _Buttons({'delete': (context) => undo(context, 'A deleted')}),
      ),
    );

    await tester.tap(find.text('delete'));
    await tester.pumpAndSettle();

    expect(find.text('A deleted'), findsNothing);
    expect(answers.values, [('A deleted', false)]);
  });

  testWidgets('an Undo shown from one route survives a clear from another, '
      'both through the app messenger', (tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => _Buttons({
            'delete': (context) {
              undo(context, 'A deleted');
              unawaited(context.push('/other'));
            },
          }),
          routes: [
            GoRoute(
              path: 'other',
              builder: (_, _) => _Buttons({
                'switch': (context) => ui_helper.showTabSwitchMessage(context),
              }),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: appMessengerBuilder,
        routerConfig: router,
      ),
    );

    await tester.tap(find.text('delete'));
    await tester.pumpAndSettle();
    expect(find.text('A deleted'), findsOneWidget);

    await tester.tap(find.text('switch'));
    await tester.pumpAndSettle();
    expect(find.text('New tab opened'), findsOneWidget);
    expect(find.text('A deleted'), findsNothing);

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('A deleted'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(answers.values, [('A deleted', true)]);
  });
}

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
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/routing/widgets/bottom_sheet_page.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/sheet_snack_bar_host.dart';
import 'package:weblibre/utils/ui_helper.dart';

import 'app_messenger_builder.dart';

/// A phone.
const _window = Size(400, 800);

const _sheetHeight = 300.0;

void main() {
  late int sheetTaps;
  late int shows;

  /// A screen of which [sheet] covers the bottom, as wide as the window.
  Future<NavigatorState> pumpScreen(WidgetTester tester) async {
    sheetTaps = 0;
    shows = 0;
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = _window;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: appMessengerBuilder,
        home: Scaffold(body: Text('screen')),
      ),
    );
    return tester.state(find.byType(Navigator));
  }

  Widget sheet(BuildContext context) => SizedBox(
    height: _sheetHeight,
    width: double.infinity,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => sheetTaps++,
      child: const Text('sheet'),
    ),
  );

  Future<NavigatorState> pumpSheet(WidgetTester tester) async {
    final navigator = await pumpScreen(tester);
    showAppBottomSheet<void>(context: navigator.context, builder: sheet);
    await tester.pumpAndSettle();
    return navigator;
  }

  /// A message with a Show, from the screen the sheet covers.
  Future<void> say(WidgetTester tester) async {
    showTabOpenedMessage(
      tester.element(find.text('screen')),
      onShow: () => shows++,
      duration: const Duration(minutes: 1),
    );
    await tester.pumpAndSettle();
  }

  /// The message where it can be seen and tapped.
  final message = find.text('New tab opened in background').hitTestable();

  testWidgets('a message is in front of the sheet', (tester) async {
    await pumpSheet(tester);
    expect(message, findsNothing);
    await say(tester);

    expect(message, findsOneWidget);
    expect(
      tester.getRect(message).top,
      greaterThan(_window.height - _sheetHeight),
      reason: 'where the sheet covers the screen',
    );
  });

  testWidgets('also one that was there before the sheet', (tester) async {
    final navigator = await pumpScreen(tester);
    await say(tester);
    showAppBottomSheet<void>(context: navigator.context, builder: sheet);
    await tester.pumpAndSettle();

    expect(message, findsOneWidget);
  });

  testWidgets('its action answers once, and it goes everywhere', (
    tester,
  ) async {
    final navigator = await pumpSheet(tester);
    await say(tester);

    await tester.tap(find.text('Show').hitTestable());
    await tester.pumpAndSettle();

    expect(shows, 1);
    expect(sheetTaps, 0);
    expect(find.text('New tab opened in background'), findsNothing);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(message, findsNothing);
  });

  testWidgets('touches beside the message are still for the sheet and what is '
      'around it', (tester) async {
    await pumpSheet(tester);
    await say(tester);

    final sheetTop = _window.height - _sheetHeight;
    await tester.tapAt(Offset(200, sheetTop + 100));
    expect(sheetTaps, 1);
    // Right of and below the message, in its margin.
    await tester.tapAt(Offset(_window.width - 4, _window.height - 30));
    await tester.tapAt(Offset(200, _window.height - 3));
    expect(sheetTaps, 3);

    // A tap outside closes the sheet, and the message stays on the screen.
    await tester.tapAt(const Offset(200, 100));
    await tester.pumpAndSettle();
    expect(find.text('sheet'), findsNothing);
    expect(message, findsOneWidget);
  });

  testWidgets('Escape still closes the sheet', (tester) async {
    await pumpSheet(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.text('sheet'), findsNothing);
  });

  testWidgets('the message keeps clear of the keyboard', (tester) async {
    await pumpSheet(tester);
    await say(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();

    expect(tester.getRect(message).bottom, lessThan(_window.height - 300));
  });

  testWidgets("it leaves the toolbar of the screen's own theme out", (
    tester,
  ) async {
    await pumpScreen(tester);
    // What the browser sets around its Scaffold; a sheet takes along the
    // themes of the context it is shown from.
    late BuildContext screen;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: appMessengerBuilder,
        home: SnackBarTheme(
          data: const SnackBarThemeData(
            insetPadding: EdgeInsets.only(bottom: 200),
          ),
          child: Builder(
            builder: (context) {
              screen = context;
              return const Scaffold(body: Text('screen'));
            },
          ),
        ),
      ),
    );
    showAppBottomSheet<void>(context: screen, builder: sheet);
    await tester.pumpAndSettle();
    await say(tester);

    expect(tester.getRect(message).bottom, greaterThan(_window.height - 60));
  });

  testWidgets('while the sheet leaves, only the screen shows the message', (
    tester,
  ) async {
    final navigator = await pumpSheet(tester);
    await say(tester);
    expect(find.text('New tab opened in background'), findsNWidgets(2));

    navigator.pop();
    await tester.pump();

    expect(find.text('sheet'), findsOneWidget, reason: 'on its way out');
    expect(find.text('New tab opened in background'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(message, findsOneWidget);
  });

  testWidgets('a dialog over the sheet leaves the message in front of the '
      'sheet', (tester) async {
    final navigator = await pumpSheet(tester);
    showDialog<void>(
      context: navigator.context,
      builder: (_) => const AlertDialog(title: Text('dialog')),
    );
    await tester.pumpAndSettle();
    await say(tester);

    expect(find.text('New tab opened in background'), findsNWidgets(2));
  });

  testWidgets('a sheet with a page of its own shows it too', (tester) async {
    final navigator = await pumpScreen(tester);
    navigator.push(
      BottomSheetPage<void>(builder: sheet).createRoute(navigator.context),
    );
    await tester.pumpAndSettle();
    await say(tester);

    expect(message, findsOneWidget);
  });
}

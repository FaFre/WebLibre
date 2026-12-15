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
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/browser_modules/browser_snack_bar_theme.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/utils/ui_helper.dart';

import '../../../../../../../presentation/widgets/app_messenger_builder.dart';

const _window = Size(400, 800);
const _systemBar = 24.0;
const _toolbar = 56.0;
const _findBar = 48.0;
const _gap = 8.0;

/// Counts its builds. Reads the theme, as most of the browser does.
class _Page extends StatelessWidget {
  final VoidCallback onBuild;

  const _Page({required this.onBuild});

  @override
  Widget build(BuildContext context) {
    onBuild();
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: const SizedBox.expand(child: Text('page')),
    );
  }
}

void main() {
  var builds = 0;

  void keyboard(WidgetTester tester, double height) =>
      tester.view.viewInsets = FakeViewPadding(bottom: height);

  /// The browser's Scaffold, with a snackbar up. Returns where it ends.
  Future<void> pump(
    WidgetTester tester, {
    double toolbar = _toolbar,
    double findBar = 0,
  }) async {
    builds = 0;
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = _window
      ..viewPadding = const FakeViewPadding(bottom: _systemBar)
      ..padding = const FakeViewPadding(bottom: _systemBar);
    addTearDown(tester.view.reset);

    final scaffold = Scaffold(
      resizeToAvoidBottomInset: false,
      body: _Page(onBuild: () => builds++),
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: appMessengerBuilder,
        home: BrowserSnackBarTheme(
          toolbarHeight: toolbar,
          findInPageHeight: findBar,
          child: scaffold,
        ),
      ),
    );
    showTabOpenedMessage(tester.element(find.text('page')));
    await tester.pumpAndSettle();
  }

  /// How far above the bottom of the window the snackbar ends.
  double clearance(WidgetTester tester) =>
      _window.height -
      tester
          .getBottomLeft(
            find
                .descendant(
                  of: find.byType(SnackBar),
                  matching: find.byType(Material),
                )
                .first,
          )
          .dy;

  testWidgets('a snackbar sits above the toolbar, and above the keyboard '
      'once that is up', (tester) async {
    await pump(tester);
    expect(clearance(tester), _systemBar + _toolbar + _gap);

    keyboard(tester, 300);
    await tester.pumpAndSettle();
    expect(clearance(tester), 300 + _gap, reason: 'it covers the toolbar');

    keyboard(tester, 0);
    await tester.pumpAndSettle();
    expect(clearance(tester), _systemBar + _toolbar + _gap);
  });

  testWidgets('it sits above the find bar, which the keyboard lifts', (
    tester,
  ) async {
    await pump(tester, findBar: _findBar);
    expect(clearance(tester), _systemBar + _toolbar + _findBar + _gap);

    keyboard(tester, 300);
    await tester.pumpAndSettle();
    expect(clearance(tester), 300 + _findBar + _gap);
  });

  testWidgets('without a toolbar it keeps clear of the system bar, also while '
      'the keyboard is lower than that', (tester) async {
    await pump(tester, toolbar: 0);
    expect(clearance(tester), _systemBar + _gap);

    // The first frames of its slide.
    keyboard(tester, 10);
    await tester.pumpAndSettle();
    expect(clearance(tester), _systemBar + _gap);
  });

  testWidgets('the keyboard sliding in does not rebuild the browser', (
    tester,
  ) async {
    await pump(tester);
    final before = builds;
    for (final height in [100.0, 200.0, 300.0]) {
      keyboard(tester, height);
      await tester.pump();
    }
    expect(clearance(tester), 300 + _gap);
    expect(builds, before);
  });
}

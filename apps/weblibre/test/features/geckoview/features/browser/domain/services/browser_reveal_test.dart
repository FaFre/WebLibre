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
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/geckoview/domain/controllers/bottom_sheet.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/entities/sheet.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/browser_reveal.dart';
import 'package:weblibre/presentation/widgets/browser_sheet_surface.dart';

import 'browser_reveal_harness.dart';

void main() {
  group('decideBrowserReveal', () {
    BrowserRevealDecision decide(
      List<String?> pageNames, {
      bool overlayOnTop = false,
    }) => decideBrowserReveal(pageNames: pageNames, overlayOnTop: overlayOnTop);

    test('the browser, alone or under settings, reveals', () {
      expect(decide([BrowserRoute.name]), BrowserRevealDecision.reveal);
      expect(
        decide([BrowserRoute.name, 'SettingsRoute', 'GeneralSettingsRoute']),
        BrowserRevealDecision.reveal,
      );
    });

    test('a stack without the browser reveals: the jump puts it there', () {
      expect(decide(['ProfileListRoute']), BrowserRevealDecision.reveal);
    });

    test('a protected page anywhere blocks, also under the search screen', () {
      for (final protected in [
        ContainerDraftRoute.name,
        ContainerEditRoute.name,
        OpenSharedContentRoute.name,
        GestureSettingsRoute.name,
        FeedAddRoute.name,
        AddonCollectionRoute.name,
      ]) {
        expect(
          decide([BrowserRoute.name, protected]),
          BrowserRevealDecision.blocked,
          reason: protected,
        );
        expect(
          decide([BrowserRoute.name, protected, 'SearchRoute']),
          BrowserRevealDecision.blocked,
          reason: '$protected under the search screen',
        );
      }
    });

    test('a dialog on top blocks', () {
      expect(
        decide([BrowserRoute.name], overlayOnTop: true),
        BrowserRevealDecision.blocked,
      );
    });

    test('the lock screen and onboarding refuse, before anything blocks', () {
      expect(decide([LockRoute.name]), BrowserRevealDecision.refused);
      expect(
        decide([OnboardingRoute.name], overlayOnTop: true),
        BrowserRevealDecision.refused,
      );
    });

    test('every protected name is a route of the app', () {
      final names = <String>{};
      void collect(List<RouteBase> routes) {
        for (final route in routes) {
          if (route is GoRoute && route.name != null) names.add(route.name!);
          collect(route.routes);
        }
      }

      collect($appRoutes);
      expect(names, containsAll(protectedRouteNames));
    });
  });

  group('the top route', () {
    testWidgets('a dialog with a page or without blocks; the tray, a browser '
        'sheet, a page and a screen without a page do not', (tester) async {
      final harness = await RevealHarness.pump(tester);

      bool overlayOnTop() =>
          isBlockingOverlay(peekTopRoute(harness.navigator), harness.pageNames);

      expect(overlayOnTop(), isFalse, reason: 'the browser page');

      unawaited(harness.push('/settings'));
      await tester.pumpAndSettle();
      expect(overlayOnTop(), isFalse, reason: 'a page');

      final pageless = harness.navigator.push(
        MaterialPageRoute<void>(builder: (_) => const Text('pageless')),
      );
      await tester.pumpAndSettle();
      expect(overlayOnTop(), isFalse, reason: 'a screen without a page');
      harness.navigator.pop();
      await pageless;
      await tester.pumpAndSettle();

      final dialog = showDialog<void>(
        context: harness.contextOf('settings'),
        builder: (_) => const Text('confirm'),
      );
      await tester.pumpAndSettle();
      expect(overlayOnTop(), isTrue, reason: 'a dialog without a page');
      harness.navigator.pop();
      await dialog;
      await tester.pumpAndSettle();

      unawaited(harness.push('/browser/about'));
      await tester.pumpAndSettle();
      expect(overlayOnTop(), isTrue, reason: 'a dialog with a page');

      harness.router.go('/browser/tab_view');
      await tester.pumpAndSettle();
      expect(overlayOnTop(), isFalse, reason: 'the full-screen tray');

      harness.router.go('/browser');
      await tester.pumpAndSettle();
      unawaited(
        showBrowserSheet<void>(
          context: harness.contextOf('browser'),
          builder: (_) => const Text('menu'),
        ),
      );
      await tester.pumpAndSettle();
      expect(overlayOnTop(), isFalse, reason: 'a browser sheet');
    });

    testWidgets('peeking pops nothing', (tester) async {
      final harness = await RevealHarness.pump(tester);
      showDialog<void>(
        context: harness.contextOf('browser'),
        builder: (_) => const Text('confirm'),
      );
      await tester.pumpAndSettle();

      final top = peekTopRoute(harness.navigator);
      await tester.pumpAndSettle();

      expect(top, isA<DialogRoute<void>>());
      expect(top!.isCurrent, isTrue);
      expect(find.text('confirm'), findsOneWidget);
    });
  });

  group('BrowserReveal', () {
    testWidgets('over settings, it goes to the browser', (tester) async {
      final harness = await RevealHarness.pump(tester);
      unawaited(harness.push('/settings'));
      await tester.pumpAndSettle();

      expect(await harness.reveal(tester), BrowserRevealDecision.reveal);

      expect(harness.pageNames, [BrowserRoute.name]);
      expect(find.text('settings'), findsNothing);
      expect(find.text('browser'), findsOneWidget);
    });

    testWidgets('a container editor in the stack stays, under the search '
        'screen too', (tester) async {
      final harness = await RevealHarness.pump(tester);
      unawaited(harness.push('/browser/containers/edit'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'draft');
      unawaited(harness.push('/browser/search'));
      await tester.pumpAndSettle();

      expect(await harness.reveal(tester), BrowserRevealDecision.blocked);

      expect(harness.pageNames, [
        BrowserRoute.name,
        ContainerEditRoute.name,
        'SearchRoute',
      ]);
      expect(find.text('search'), findsOneWidget);
      expect(
        find.text('draft', skipOffstage: false),
        findsOneWidget,
        reason: 'the draft is still there',
      );
    });

    testWidgets('the tray and site settings are dismissed', (tester) async {
      final harness = await RevealHarness.pump(tester);
      harness.container
          .read(bottomSheetControllerProvider.notifier)
          .show(ViewTabsSheet());
      unawaited(harness.push('/settings'));
      await tester.pumpAndSettle();

      await harness.reveal(tester);

      expect(harness.container.read(bottomSheetControllerProvider), isNull);
    });

    testWidgets('a browser sheet on top closes', (tester) async {
      final harness = await RevealHarness.pump(tester);
      unawaited(
        showBrowserSheet<void>(
          context: harness.contextOf('browser'),
          builder: (_) => const Text('menu'),
        ),
      );
      await tester.pumpAndSettle();

      expect(await harness.reveal(tester), BrowserRevealDecision.reveal);

      expect(find.text('menu'), findsNothing);
      expect(find.text('browser'), findsOneWidget);
    });

    testWidgets('the ⋮ menu under the search screen does not come back over '
        'the browser', (tester) async {
      final harness = await RevealHarness.pump(tester);
      unawaited(
        showBrowserSheet<void>(
          context: harness.contextOf('browser'),
          builder: (_) => const Text('menu'),
        ),
      );
      await tester.pumpAndSettle();
      // Shared text from another app, while the menu is open.
      unawaited(harness.push('/browser/search'));
      await tester.pumpAndSettle();

      expect(await harness.reveal(tester), BrowserRevealDecision.reveal);

      expect(harness.pageNames, [BrowserRoute.name]);
      expect(find.text('search'), findsNothing);
      expect(find.text('menu'), findsNothing);
      expect(peekTopRoute(harness.navigator)?.settings, isA<Page<Object?>>());
    });

    testWidgets('a confirmation dialog above settings stays', (tester) async {
      final harness = await RevealHarness.pump(tester);
      unawaited(harness.push('/settings'));
      await tester.pumpAndSettle();
      showDialog<void>(
        context: harness.contextOf('settings'),
        builder: (_) => const Text('confirm'),
      );
      await tester.pumpAndSettle();

      expect(await harness.reveal(tester), BrowserRevealDecision.blocked);

      expect(find.text('confirm'), findsOneWidget);
      expect(harness.pageNames, [BrowserRoute.name, 'SettingsRoute']);
    });

    testWidgets('a confirmation dialog right above the browser stays', (
      tester,
    ) async {
      final harness = await RevealHarness.pump(tester);
      showDialog<void>(
        context: harness.contextOf('browser'),
        builder: (_) => const Text('confirm'),
      );
      await tester.pumpAndSettle();

      expect(await harness.reveal(tester), BrowserRevealDecision.blocked);

      expect(find.text('confirm'), findsOneWidget);
    });

    testWidgets('on the lock screen nothing moves', (tester) async {
      final harness = await RevealHarness.pump(tester);
      harness.router.go('/lock');
      await tester.pumpAndSettle();

      expect(
        harness.container.read(browserRevealProvider.notifier).decide(),
        BrowserRevealDecision.refused,
      );
      expect(await harness.reveal(tester), BrowserRevealDecision.refused);

      expect(harness.pageNames, [LockRoute.name]);
    });
  });
}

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
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/browser_reveal_requests.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/hooks/use_browser_reveal_requests.dart';

import '../../domain/services/browser_reveal_harness.dart';

const _mediaTabSelected =
    'Media tab selected. Return to the browser to view it.';
const _openedInBackground = 'New tab opened in background';

/// The browser screen's stand-in, with the hook it calls.
class _Browser extends HookConsumerWidget {
  const _Browser();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    useBrowserRevealRequests(context, ref);
    return const Scaffold(body: Text('browser'));
  }
}

void main() {
  Future<RevealHarness> pump(
    WidgetTester tester, {
    String initialLocation = '/browser',
  }) => RevealHarness.pump(
    tester,
    browserPage: const _Browser(),
    initialLocation: initialLocation,
  );

  void request(RevealHarness harness, BrowserRevealKind kind) => harness
      .container
      .read(browserRevealRequestsProvider.notifier)
      .request(kind);

  testWidgets('a request is carried out while settings covers the browser', (
    tester,
  ) async {
    final harness = await pump(tester);
    unawaited(harness.push('/settings'));
    await tester.pumpAndSettle();

    request(harness, BrowserRevealKind.opened);
    await tester.pumpAndSettle();

    expect(harness.pageNames, [BrowserRoute.name]);
    expect(harness.container.read(browserRevealRequestsProvider), isNull);
  });

  testWidgets('a request made before the browser screen mounts is carried '
      'out once it does, and not again after a remount', (tester) async {
    final harness = await pump(tester, initialLocation: '/lock');
    // The latest wins.
    request(harness, BrowserRevealKind.opened);
    request(harness, BrowserRevealKind.switched);

    // The browser mounts under an editor, which keeps it hidden.
    harness.router.go('/browser/containers/edit');
    await tester.pumpAndSettle();

    expect(find.text(_mediaTabSelected), findsOneWidget);
    expect(find.text(_openedInBackground), findsNothing);
    expect(harness.container.read(browserRevealRequestsProvider), isNull);

    ScaffoldMessenger.of(harness.contextOf('editor')).clearSnackBars();
    await tester.pumpAndSettle();
    harness.router.go('/lock');
    await tester.pumpAndSettle();
    harness.router.go('/browser/containers/edit');
    await tester.pumpAndSettle();

    expect(find.text(_mediaTabSelected), findsNothing);
  });

  testWidgets('blocked, a switched tab says so, without an action', (
    tester,
  ) async {
    final harness = await pump(tester);
    unawaited(harness.push('/browser/containers/edit'));
    await tester.pumpAndSettle();

    request(harness, BrowserRevealKind.switched);
    await tester.pumpAndSettle();

    expect(harness.pageNames.last, ContainerEditRoute.name);
    expect(find.text(_mediaTabSelected), findsOneWidget);
    expect(find.byType(SnackBarAction), findsNothing);
  });

  testWidgets('blocked, an opened tab says it opened in the background, '
      'without Show', (tester) async {
    final harness = await pump(tester);
    unawaited(harness.push('/browser/containers/edit'));
    await tester.pumpAndSettle();

    request(harness, BrowserRevealKind.opened);
    await tester.pumpAndSettle();

    expect(find.text(_openedInBackground), findsOneWidget);
    expect(find.text('Show'), findsNothing);
  });

  testWidgets('refused by the lock screen, nothing is said', (tester) async {
    final harness = await pump(tester);
    unawaited(harness.push('/lock'));
    await tester.pumpAndSettle();

    request(harness, BrowserRevealKind.switched);
    await tester.pumpAndSettle();

    expect(harness.pageNames.last, LockRoute.name);
    expect(find.text(_mediaTabSelected), findsNothing);
  });
}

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
import 'package:weblibre/features/user/domain/presentation/screens/profile_restore.dart';

/// Where a restore as a new profile ends when the switch to it is declined.
void main() {
  late GoRouter router;

  List<String?> pageNames() => [
    for (final match in router.routerDelegate.currentConfiguration.matches)
      (match.route as GoRoute).name,
  ];

  Future<void> pump(WidgetTester tester, List<String> pushed) async {
    GoRoute page(
      String path,
      String name, {
      List<RouteBase> routes = const [],
    }) => GoRoute(
      path: path,
      name: name,
      routes: routes,
      builder: (_, _) => Scaffold(body: Text(name)),
    );
    router = GoRouter(
      initialLocation: '/browser',
      routes: [
        page('/browser', BrowserRoute.name),
        page(
          '/profiles',
          ProfileListRoute.name,
          routes: [
            page('backup_list', 'ProfileBackupListRoute'),
            page('restore', RestoreProfileRoute.name),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    for (final location in pushed) {
      unawaited(router.push(location));
      await tester.pumpAndSettle();
    }
  }

  testWidgets('it is back on the profile list, with the browser still under '
      'it', (tester) async {
    await pump(tester, [
      '/profiles',
      '/profiles/backup_list',
      '/profiles/restore',
    ]);

    returnToProfileList(tester.element(find.text(RestoreProfileRoute.name)));
    await tester.pumpAndSettle();

    expect(pageNames(), [BrowserRoute.name, ProfileListRoute.name]);
    expect(find.text(ProfileListRoute.name), findsOneWidget);

    // Back from the list is back to the browser, not out of the app.
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text(BrowserRoute.name), findsOneWidget);
  });

  testWidgets('with no profile list under it, it stops at the first page', (
    tester,
  ) async {
    await pump(tester, ['/profiles/restore']);

    returnToProfileList(tester.element(find.text(RestoreProfileRoute.name)));
    await tester.pumpAndSettle();

    expect(pageNames(), [BrowserRoute.name]);
  });
}

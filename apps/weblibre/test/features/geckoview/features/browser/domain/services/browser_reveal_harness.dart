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
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/providers/router.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/core/routing/widgets/bottom_sheet_page.dart';
import 'package:weblibre/core/routing/widgets/dialog_page.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/browser_reveal.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

import '../../../../../../presentation/widgets/app_messenger_builder.dart';

/// A page showing [label], and a text field with [field].
class RevealTestPage extends StatelessWidget {
  final String label;
  final bool field;

  const RevealTestPage(this.label, {this.field = false, super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(children: [Text(label), if (field) const TextField()]),
  );
}

/// A real [GoRouter] over pages named as the app's are, starting at the
/// browser, and the container [BrowserReveal] runs in.
class RevealHarness {
  final WidgetTester tester;
  final GoRouter router;
  final ProviderContainer container;

  RevealHarness._(this.tester, this.router, this.container);

  /// [browserPage], [searchPage] and [trayPage] stand in for the browser and
  /// search screens and the full-screen tab tray. The router starts at
  /// [initialLocation].
  static Future<RevealHarness> pump(
    WidgetTester tester, {
    Widget browserPage = const RevealTestPage('browser'),
    Widget searchPage = const RevealTestPage('search'),
    Widget trayPage = const Text('tray'),
    String initialLocation = '/browser',
    List<Override> overrides = const [],
  }) async {
    final router = GoRouter(
      initialLocation: initialLocation,
      routes: _routes(
        browserPage: browserPage,
        searchPage: searchPage,
        trayPage: trayPage,
      ),
    );
    addTearDown(router.dispose);
    final container = ProviderContainer(
      overrides: [
        routerProvider.overrideWithValue(AsyncValue.data(router)),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: appMessengerBuilder,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return RevealHarness._(tester, router, container);
  }

  NavigatorState get navigator =>
      router.routerDelegate.navigatorKey.currentState!;

  /// GoRouter's displayed pages, bottom to top.
  List<String?> get pageNames => [
    for (final match in router.routerDelegate.currentConfiguration.matches)
      (match.route as GoRoute).name,
  ];

  /// The context of the text [label] on screen.
  BuildContext contextOf(String label) => tester.element(find.text(label));

  /// Pushes [location], as `router.push` does, without waiting for it to pop.
  Future<Object?> push(String location) => router.push<Object?>(location);

  /// [BrowserReveal.reveal], settled.
  Future<BrowserRevealDecision> reveal(WidgetTester tester) async {
    final decision = container.read(browserRevealProvider.notifier).reveal();
    await tester.pumpAndSettle();
    return await decision;
  }
}

List<RouteBase> _routes({
  required Widget browserPage,
  required Widget searchPage,
  required Widget trayPage,
}) => [
  GoRoute(
    path: '/lock',
    name: LockRoute.name,
    builder: (_, _) => const RevealTestPage('lock'),
  ),
  GoRoute(
    path: '/browser',
    name: BrowserRoute.name,
    builder: (_, _) => browserPage,
    routes: [
      GoRoute(
        path: 'search',
        name: 'SearchRoute',
        builder: (_, _) => searchPage,
      ),
      GoRoute(
        path: 'tab_view',
        name: TabViewRoute.name,
        pageBuilder: (_, _) => DialogPage<void>(builder: (_) => trayPage),
      ),
      GoRoute(
        path: 'about',
        name: 'AboutRoute',
        pageBuilder: (_, _) =>
            DialogPage<void>(builder: (_) => const Text('about')),
      ),
      GoRoute(
        path: 'open_content',
        name: OpenSharedContentRoute.name,
        pageBuilder: (_, _) => BottomSheetPage<void>(
          builder: (_) => const Material(child: TextField()),
        ),
      ),
      GoRoute(
        path: 'containers/edit',
        name: ContainerEditRoute.name,
        builder: (_, _) => const RevealTestPage('editor', field: true),
      ),
    ],
  ),
  GoRoute(
    path: '/settings',
    name: 'SettingsRoute',
    builder: (_, _) => const RevealTestPage('settings'),
  ),
];

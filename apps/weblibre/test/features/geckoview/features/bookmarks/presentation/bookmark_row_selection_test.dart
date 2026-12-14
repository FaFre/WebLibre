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
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/screens/bookmark_list.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

import '../../../../../presentation/widgets/app_messenger_builder.dart';
import '../bookmark_test_harness.dart';
import '../fake_bookmarks_service.dart';

final _mobile = BookmarkRoot.mobile.id;

void main() {
  late FakeBookmarksService places;

  setUp(() {
    places = FakeBookmarksService()
      ..seedItem(_mobile, 'Alpha', url: 'https://alpha.test/page');
  });

  /// The bookmark list, with the "open in..." sheet a tap asks with (the
  /// default `ask` setting) standing in as a page that names itself.
  Future<void> pumpList(WidgetTester tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => BookmarkListScreen(entryGuid: _mobile),
        ),
        GoRoute(
          path: '/browser',
          builder: (_, _) => const Scaffold(body: Text('browser')),
          routes: [
            GoRoute(
              path: 'open_content',
              builder: (_, _) => const Scaffold(body: Text('open sheet')),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...bookmarkWidgetOverrides(places),
          generalSettingsWithDefaultsProvider.overrideWithValue(
            GeneralSettings.withDefaults(),
          ),
        ],
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: appMessengerBuilder,
          routerConfig: router,
        ),
      ),
    );
    await settle(tester);
  }

  Finder row() => find.widgetWithText(ListTile, 'Alpha');

  /// The row's address line: its host crumb.
  Finder address() =>
      find.descendant(of: row(), matching: find.text('alpha.test'));

  // The address line carries a tooltip with the full address, whose own long
  // press used to win over the row's: a long press there showed the tooltip
  // and never started selecting.
  testWidgets('a long press on the address line starts selecting', (
    tester,
  ) async {
    await pumpList(tester);
    expect(address(), findsOneWidget);

    await tester.longPress(address());
    await settle(tester);

    expect(find.text('1 selected'), findsOneWidget);
    // The full address the tooltip shows.
    expect(find.text('https://alpha.test/page'), findsNothing);
  });

  testWidgets('a long press on the title starts selecting', (tester) async {
    await pumpList(tester);

    await tester.longPress(
      find.descendant(of: row(), matching: find.text('Alpha')),
    );
    await settle(tester);

    expect(find.text('1 selected'), findsOneWidget);
  });

  testWidgets('a tap on the address line still opens the bookmark', (
    tester,
  ) async {
    await pumpList(tester);

    await tester.tap(address());
    await settle(tester);

    expect(find.text('open sheet'), findsOneWidget);
    expect(find.text('1 selected'), findsNothing);
  });
}

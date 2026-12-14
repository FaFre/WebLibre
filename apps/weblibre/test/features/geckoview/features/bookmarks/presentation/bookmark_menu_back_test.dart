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
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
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

/// A menu of the library, how to open it, and an item only it shows.
typedef _Menu = ({
  String name,
  Future<void> Function(WidgetTester tester) open,
  String item,
});

/// Android's Back key (or button) as the platform sends it.
Future<void> _backKey(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await settle(tester);
}

/// Android's predictive back gesture, swiped from the left edge and let go.
Future<void> _backGesture(WidgetTester tester) async {
  const codec = StandardMethodCodec();
  Future<void> send(MethodCall call) =>
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.backGesture.name,
        codec.encodeMethodCall(call),
        (_) {},
      );
  await send(
    const MethodCall('startBackGesture', {
      'touchOffset': [5.0, 300.0],
      'progress': 0.0,
      'swipeEdge': 0,
    }),
  );
  await tester.pump();
  await send(
    const MethodCall('updateBackGestureProgress', {
      'touchOffset': [100.0, 300.0],
      'progress': 0.5,
      'swipeEdge': 0,
    }),
  );
  await tester.pump();
  await send(const MethodCall('commitBackGesture'));
  await settle(tester);
}

void main() {
  late FakeBookmarksService places;

  setUp(() {
    places = FakeBookmarksService()
      ..seedItem(_mobile, 'Alpha', url: 'https://alpha.test/page')
      ..seedFolder(_mobile, 'Nested');
  });

  /// The library's Mobile folder, opened from a page underneath, as a folder
  /// is opened from its parent in the app.
  Future<void> pumpFolder(WidgetTester tester) async {
    final router = GoRouter(
      initialLocation: '/folder',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('parent folder')),
          routes: [
            GoRoute(
              path: 'folder',
              builder: (_, _) => BookmarkListScreen(entryGuid: _mobile),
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

  Finder row(String title) => find.widgetWithText(ListTile, title);

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await settle(tester);
  }

  Finder rowMenuButton(String title) =>
      find.descendant(of: row(title), matching: find.byTooltip('More actions'));

  final menus = <_Menu>[
    (
      name: "a bookmark row's",
      open: (tester) => tapAndSettle(tester, rowMenuButton('Alpha')),
      item: 'Open in New Tab',
    ),
    (
      name: "a folder row's",
      open: (tester) => tapAndSettle(tester, rowMenuButton('Nested')),
      item: 'Open All',
    ),
    (
      name: "the app bar's",
      open: (tester) => tapAndSettle(
        tester,
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byIcon(MdiIcons.dotsVertical),
        ),
      ),
      item: 'Visibility',
    ),
    (
      name: 'the Add button',
      open: (tester) => tapAndSettle(tester, find.byTooltip('Add')),
      item: 'Bookmark',
    ),
  ];

  for (final (name: backName, :back) in [
    (name: 'Back', back: _backKey),
    (name: 'the back gesture', back: _backGesture),
  ]) {
    for (final menu in menus) {
      // D6: a menu is no route, so Back used to pop the folder under it and
      // the menu only closed because its anchor went with the folder.
      testWidgets(
        '$backName with ${menu.name} menu open closes only the menu',
        (tester) async {
          await pumpFolder(tester);
          await menu.open(tester);
          expect(find.text(menu.item), findsOneWidget);

          await back(tester);

          expect(find.text(menu.item), findsNothing);
          expect(find.byType(BookmarkListScreen), findsOneWidget);
          expect(find.text('parent folder'), findsNothing);

          // The menu took only one Back: the next one leaves the folder.
          await back(tester);

          expect(find.byType(BookmarkListScreen), findsNothing);
          expect(find.text('parent folder'), findsOneWidget);
        },
      );
    }

    testWidgets('$backName with the selection menu open closes only the menu, '
        'and the selection stays', (tester) async {
      await pumpFolder(tester);
      await tester.longPress(row('Alpha'));
      await settle(tester);
      expect(find.byTooltip('Select all'), findsOneWidget);
      await tapAndSettle(
        tester,
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byTooltip('More actions'),
        ),
      );
      expect(find.text('Copy Links'), findsOneWidget);

      await back(tester);

      expect(find.text('Copy Links'), findsNothing);
      expect(find.byTooltip('Select all'), findsOneWidget);

      // Then Back ends selecting, and only after that leaves the folder.
      await back(tester);

      expect(find.byTooltip('Select all'), findsNothing);
      expect(find.byType(BookmarkListScreen), findsOneWidget);

      await back(tester);

      expect(find.text('parent folder'), findsOneWidget);
    });
  }
}

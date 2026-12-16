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

import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod/experimental/persist.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/last_filed_folder.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/screens/bookmark_list.dart';

import '../bookmark_test_harness.dart';
import '../fake_bookmarks_service.dart';

final _mobile = BookmarkRoot.mobile.id;

void main() {
  late FakeBookmarksService places;

  setUp(() => places = FakeBookmarksService());

  Future<ProviderContainer> pumpList(
    WidgetTester tester, {
    String? entryGuid,
    Storage<String, String>? storage,
  }) async {
    await tester.pumpWidget(
      bookmarkTestApp(
        overrides: bookmarkWidgetOverrides(places, storage: storage),
        home: BookmarkListScreen(entryGuid: entryGuid ?? _mobile),
      ),
    );
    await settle(tester);
    return ProviderScope.containerOf(
      tester.element(find.byType(BookmarkListScreen)),
    );
  }

  /// Opens the ⋮ menu of the row titled [title] and picks [item].
  Future<void> rowAction(WidgetTester tester, String title, String item) async {
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(ListTile, title),
        matching: find.byTooltip('More actions'),
      ),
    );
    await settle(tester);
    await tester.tap(find.text(item));
    await settle(tester);
  }

  testWidgets('Move Contents Up keeps the folder, and Delete Folder still '
      'asks, empty or not', (tester) async {
    final folder = places.seedFolder(_mobile, 'Folder');
    places.seedItem(folder, 'inside');
    await pumpList(tester);

    await rowAction(tester, 'Folder', 'Move Contents Up');

    expect(places.childTitles(_mobile), ['Folder', 'inside']);
    expect(find.text('Moved 1 item up'), findsOneWidget);

    await tester.tap(find.text('Delete Folder'));
    await settle(tester);

    // No delete without the confirmation that says it cannot be undone.
    expect(places.exists(folder), isTrue);
    expect(
      find.text(
        "The folder and everything in it are deleted. This can't be undone.",
      ),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await settle(tester);
    expect(places.exists(folder), isFalse);
    expect(find.text('Folder deleted'), findsOneWidget);
  });

  Future<void> toggleFolder(WidgetTester tester, String title) async {
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(ListTile, title),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is IconButton &&
              (widget.tooltip == 'Expand' || widget.tooltip == 'Collapse'),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> collapseAll(WidgetTester tester) async {
    await tester.tap(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byIcon(MdiIcons.dotsVertical),
      ),
    );
    await settle(tester);
    await tester.tap(find.text('Visibility'));
    await settle(tester);
    await tester.tap(find.text('Collapse All'));
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
  }

  testWidgets('the folders left open are open again the next time, after a '
      'restart too', (tester) async {
    final storage = Storage<String, String>.inMemory();
    final outer = places.seedFolder(_mobile, 'Outer');
    final inner = places.seedFolder(outer, 'Inner');
    places.seedItem(inner, 'deep');

    await pumpList(tester, storage: storage);
    await toggleFolder(tester, 'Outer');
    await toggleFolder(tester, 'Inner');
    expect(find.text('deep'), findsOneWidget);

    await close(tester);
    await pumpList(tester, storage: storage);
    expect(find.text('deep'), findsOneWidget);

    await toggleFolder(tester, 'Outer');
    await close(tester);
    await pumpList(tester, storage: storage);
    expect(find.text('Inner'), findsNothing);
  });

  testWidgets("Collapse All closes the folders shown, not the ones in another "
      "folder's list", (tester) async {
    final storage = Storage<String, String>.inMemory();
    final shown = places.seedFolder(_mobile, 'Shown');
    final nested = places.seedFolder(shown, 'Nested');
    places.seedItem(nested, 'in nested');
    final other = places.seedFolder(_mobile, 'Other');
    places.seedItem(other, 'in other');

    await pumpList(tester, storage: storage);
    await toggleFolder(tester, 'Other');
    await close(tester);

    await pumpList(tester, storage: storage, entryGuid: shown);
    await toggleFolder(tester, 'Nested');
    expect(find.text('in nested'), findsOneWidget);
    await collapseAll(tester);
    expect(find.text('in nested'), findsNothing);
    await close(tester);

    await pumpList(tester, storage: storage);
    expect(find.text('in other'), findsOneWidget);
  });

  testWidgets('Collapse All on the top level also closes a folder hidden in a '
      'collapsed one', (tester) async {
    final outer = places.seedFolder(_mobile, 'Outer');
    final inner = places.seedFolder(outer, 'Inner');
    places.seedItem(inner, 'deep');

    await pumpList(tester, entryGuid: BookmarkRoot.root.id);
    await toggleFolder(tester, 'Mobile Bookmarks');
    await toggleFolder(tester, 'Outer');
    await toggleFolder(tester, 'Inner');
    await toggleFolder(tester, 'Mobile Bookmarks');
    expect(find.text('Outer'), findsNothing);

    await collapseAll(tester);

    await toggleFolder(tester, 'Mobile Bookmarks');
    expect(find.text('Inner'), findsNothing);
    await toggleFolder(tester, 'Outer');
    expect(find.text('deep'), findsNothing);
  });

  testWidgets('a bookmark without a title shows its address', (tester) async {
    places.seedItem(_mobile, '', url: 'https://untitled.test/');
    await pumpList(tester);

    final row = tester.widget<ListTile>(find.byType(ListTile));
    expect((row.title! as Text).data, 'https://untitled.test/');
  });

  testWidgets('the search button puts the cursor in the field, and the end of '
      'a selection does not', (tester) async {
    places.seedItem(_mobile, 'alpha');
    await pumpList(tester);

    await tester.tap(find.byTooltip('Search bookmarks'));
    await settle(tester);
    expect(tester.testTextInput.isVisible, isTrue);
    tester.testTextInput.enterText('alp');
    await settle(tester);

    await tester.longPress(find.widgetWithText(ListTile, 'alpha'));
    await settle(tester);
    expect(find.byType(TextField), findsNothing);
    expect(tester.testTextInput.isVisible, isFalse);

    await tester.tap(find.byIcon(Icons.close));
    await settle(tester);
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('a failed search shows the failure, not the last results', (
    tester,
  ) async {
    places.seedItem(_mobile, 'alpha');
    await pumpList(tester);

    await tester.tap(find.byTooltip('Search bookmarks'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'alp');
    await settle(tester);
    expect(find.widgetWithText(ListTile, 'alpha'), findsOneWidget);

    places.failSearches = true;
    await tester.enterText(find.byType(TextField), 'alph');
    await settle(tester);
    // Nothing from the last query is left to select.
    expect(find.widgetWithText(ListTile, 'alpha'), findsNothing);
    expect(find.text('Failed to load bookmarks'), findsOneWidget);

    places.failSearches = false;
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(find.widgetWithText(ListTile, 'alpha'), findsOneWidget);
  });

  testWidgets('the last results stay while the next query loads, but cannot '
      'be acted on', (tester) async {
    places.seedItem(_mobile, 'alpha');
    await pumpList(tester);

    await tester.tap(find.byTooltip('Search bookmarks'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'alp');
    await settle(tester);
    ListTile alpha() =>
        tester.widget<ListTile>(find.widgetWithText(ListTile, 'alpha'));
    expect(alpha().enabled, isTrue);

    final search = Completer<void>();
    places.holdSearches = search.future;
    await tester.enterText(find.byType(TextField), 'alph');
    await settle(tester);
    expect(alpha().enabled, isFalse);
    expect(
      tester
          .widget<IconButton>(
            find.descendant(
              of: find.widgetWithText(ListTile, 'alpha'),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed,
      isNull,
    );

    places.holdSearches = null;
    search.complete();
    await settle(tester);
    expect(alpha().enabled, isTrue);
  });

  testWidgets('Move Contents Up on a folder gone meanwhile offers nothing', (
    tester,
  ) async {
    final folder = places.seedFolder(_mobile, 'Folder');
    await pumpList(tester);

    // Deleted behind the list's back: the row is still shown.
    places.seedDelete(folder);
    await rowAction(tester, 'Folder', 'Move Contents Up');

    expect(find.text('That folder no longer exists'), findsOneWidget);
    expect(find.text('Delete Folder'), findsNothing);
  });

  testWidgets('a move into the folder it is in says so and files nothing', (
    tester,
  ) async {
    places.seedItem(_mobile, 'page');
    final container = await pumpList(tester);

    await rowAction(tester, 'page', 'Move');
    await tester.tap(find.text('Move Here'));
    await settle(tester);

    expect(find.text('Already in that folder'), findsOneWidget);
    expect(container.read(lastFiledBookmarkFolderProvider), isNull);
  });
}

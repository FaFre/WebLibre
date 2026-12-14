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
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/bookmark_module_folder.dart';
import 'package:weblibre/features/geckoview/features/search/domain/providers/empty_state_content.dart';
import 'package:weblibre/features/geckoview/features/search/domain/providers/search_module_order.dart';
import 'package:weblibre/features/geckoview/features/search/domain/providers/search_modules_view.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/empty_state/bookmark_folder_section.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/module_surface_scope.dart';

import '../../../bookmarks/bookmark_test_harness.dart';
import '../../../bookmarks/fake_bookmarks_service.dart';

const _surface = ModuleSurface.newTab;
final _mobile = BookmarkRoot.mobile.id;

class _OnlyBookmarks extends SearchModuleOrder {
  @override
  List<ModuleOrderEntry> build(ModuleSurface surface) => [
    ModuleOrderEntry(type: SearchModuleType.bookmarkFolder, visible: true),
  ];
}

void main() {
  late FakeBookmarksService places;
  late List<Uri> opened;

  setUp(() {
    places = FakeBookmarksService();
    opened = [];
  });

  List<Override> overrides() => [
    ...bookmarkWidgetOverrides(places),
    searchModuleOrderProvider(_surface).overrideWith(_OnlyBookmarks.new),
  ];

  Future<ProviderContainer> pumpSection(WidgetTester tester) async {
    await tester.pumpWidget(
      bookmarkTestApp(
        overrides: overrides(),
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              BookmarkFolderSection(
                surface: _surface,
                onUriSelected: opened.add,
              ),
            ],
          ),
        ),
      ),
    );
    await settle(tester);
    return ProviderScope.containerOf(
      tester.element(find.byType(CustomScrollView)),
    );
  }

  Future<void> pin(
    WidgetTester tester,
    ProviderContainer container,
    String guid,
  ) async {
    container.read(bookmarkModuleFolderProvider(_surface).notifier).pin(guid);
    await settle(tester);
  }

  testWidgets('lists the pinned folder, folders first, and opens entries', (
    tester,
  ) async {
    places.seedItem(_mobile, 'page');
    places.seedFolder(_mobile, 'Work');

    await pumpSection(tester);

    expect(find.text('MOBILE BOOKMARKS'), findsOneWidget);
    final work = tester.getTopLeft(find.text('Work'));
    final page = tester.getTopLeft(find.text('page'));
    expect(work.dy, lessThan(page.dy));

    await tester.tap(find.text('page'));
    expect(opened, [Uri.parse('https://page.test/')]);
  });

  testWidgets('subfolders open in place; a new pin starts afresh', (
    tester,
  ) async {
    final work = places.seedFolder(_mobile, 'Work');
    places.seedItem(work, 'in work');
    final other = places.seedFolder(_mobile, 'Other');
    places.seedItem(other, 'in other');

    final container = await pumpSection(tester);

    await tester.tap(find.text('Work'));
    await settle(tester);
    expect(find.text('in work'), findsOneWidget);
    expect(find.text('Back to Mobile Bookmarks'), findsOneWidget);

    await pin(tester, container, other);

    expect(find.text('in other'), findsOneWidget);
    expect(find.textContaining('Back to'), findsNothing);
  });

  testWidgets('a subfolder that fails to load says so, and keeps the way '
      'back up', (tester) async {
    final work = places.seedFolder(_mobile, 'Work');
    places.failGetTreeOf.add(work);

    await pumpSection(tester);
    await tester.tap(find.text('Work'));
    await settle(tester);

    expect(find.text('Failed to load bookmarks'), findsOneWidget);
    await tester.tap(find.text('Back to Mobile Bookmarks'));
    await settle(tester);
    expect(find.text('Work'), findsOneWidget);
  });

  testWidgets('a subfolder moved out from under the pin steps back to it', (
    tester,
  ) async {
    final work = places.seedFolder(_mobile, 'Work');
    final sub = places.seedFolder(work, 'Sub');
    places
      ..seedItem(work, 'in work')
      ..seedItem(sub, 'in sub');

    final container = await pumpSection(tester);
    await pin(tester, container, work);
    await tester.tap(find.text('Sub'));
    await settle(tester);
    expect(find.text('in sub'), findsOneWidget);

    // Sync moves Sub elsewhere: still there, but no longer under the pin.
    places
      ..seedMove(sub, BookmarkRoot.toolbar.id)
      ..emitExternalChange();
    await settle(tester);

    expect(find.text('in sub'), findsNothing);
    expect(find.text('in work'), findsOneWidget);
    expect(find.textContaining('Back to'), findsNothing);
  });

  testWidgets('a pinned folder that was deleted offers to choose another', (
    tester,
  ) async {
    final work = places.seedFolder(_mobile, 'Work');
    final container = await pumpSection(tester);
    await pin(tester, container, work);

    places
      ..seedDelete(work)
      ..emitExternalChange();
    await settle(tester);

    expect(find.text('The folder shown here no longer exists'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Choose Folder'), findsOneWidget);
  });

  testWidgets('an empty folder says so rather than hiding', (tester) async {
    await pumpSection(tester);

    expect(find.text('MOBILE BOOKMARKS'), findsOneWidget);
    expect(find.text('This folder is empty'), findsOneWidget);
  });

  testWidgets('shows a preview, and everything once expanded', (tester) async {
    for (var i = 0; i < 5; i++) {
      places.seedItem(_mobile, 'page $i');
    }
    final container = await pumpSection(tester);

    expect(find.textContaining('page '), findsNWidgets(3));

    container
        .read(
          searchModuleDisplayStateControllerProvider(
            _surface,
            SearchModuleType.bookmarkFolder,
          ).notifier,
        )
        .toggleExpansion();
    await settle(tester);

    expect(find.textContaining('page '), findsNWidgets(5));
  });

  testWidgets('a subfolder counts its bookmarks, not the row back up', (
    tester,
  ) async {
    final work = places.seedFolder(_mobile, 'Work');
    for (var i = 0; i < 3; i++) {
      places.seedItem(work, 'page $i');
    }
    await pumpSection(tester);

    await tester.tap(find.text('Work'));
    await settle(tester);

    expect(find.text('Back to Mobile Bookmarks'), findsOneWidget);
    expect(find.textContaining('page '), findsNWidgets(3));
    expect(find.textContaining('Show all'), findsNothing);
  });

  test('the surface waits for the pinned folder before it settles', () async {
    final container = ProviderContainer.test(
      overrides: [
        ...fakeBookmarkOverrides(places),
        searchModuleOrderProvider(_surface).overrideWith(_OnlyBookmarks.new),
        riverpodDatabaseStorageProviderOverride(),
      ],
    );
    final settled = <bool>[];
    container.listen(
      moduleSurfaceSettledProvider(_surface),
      (_, next) => settled.add(next),
      fireImmediately: true,
    );
    await pumpEventQueue();

    expect(settled, [false, true]);
  });

  testWidgets('follows its host: under a reversed surface the header still '
      'reads above the rows', (tester) async {
    places.seedItem(_mobile, 'page');

    await tester.pumpWidget(
      bookmarkTestApp(
        overrides: overrides(),
        home: Scaffold(
          body: ModuleSurfaceScope(
            surface: _surface,
            pinnedHeaderBackgroundColor: null,
            reversed: true,
            child: CustomScrollView(
              reverse: true,
              slivers: [BookmarkFolderSection(onUriSelected: opened.add)],
            ),
          ),
        ),
      ),
    );
    await settle(tester);

    final header = tester.getTopLeft(find.text('MOBILE BOOKMARKS'));
    final row = tester.getTopLeft(find.text('page'));
    expect(header.dy, lessThan(row.dy));
  });
}

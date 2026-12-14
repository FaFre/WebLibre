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

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/repositories/bookmarks.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/dialogs/select_bookmark_folder_dialog.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/screens/bookmark_list.dart';

import '../bookmark_test_harness.dart';
import '../fake_bookmarks_service.dart';

final _mobile = BookmarkRoot.mobile.id;

/// Opens the picker from a button and keeps what it returned.
class _PickerHost extends HookWidget {
  final String? initialFolderGuid;
  final Set<String> movingFolderGuids;
  final ValueNotifier<String?> result;

  const _PickerHost({
    required this.result,
    this.initialFolderGuid,
    this.movingFolderGuids = const {},
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: FilledButton(
          onPressed: () async {
            result.value = await showSelectBookmarkFolderDialog(
              context,
              purpose: BookmarkFolderPickerPurpose.select,
              initialFolderGuid: initialFolderGuid,
              movingFolderGuids: movingFolderGuids,
            );
          },
          child: const Text('open'),
        ),
      ),
    );
  }
}

void main() {
  late FakeBookmarksService places;
  late String work;
  late String sub;

  setUp(() {
    places = FakeBookmarksService();
    work = places.seedFolder(_mobile, 'Work');
    sub = places.seedFolder(work, 'Sub');
  });

  Future<ValueNotifier<String?>> openPicker(
    WidgetTester tester, {
    String? initialFolderGuid,
    Set<String> movingFolderGuids = const {},
  }) async {
    final result = ValueNotifier<String?>(null);
    await tester.pumpWidget(
      bookmarkTestApp(
        overrides: bookmarkWidgetOverrides(places),
        home: _PickerHost(
          result: result,
          initialFolderGuid: initialFolderGuid,
          movingFolderGuids: movingFolderGuids,
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    return result;
  }

  FilledButton confirmButton(WidgetTester tester) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Select'));

  testWidgets('the regression (#716, #691): a bookmark and a folder move into '
      'a new folder made inside a subfolder', (tester) async {
    final folder = places.seedFolder(_mobile, 'Folder');
    final page = places.seedItem(_mobile, 'page');

    await tester.pumpWidget(
      bookmarkTestApp(
        overrides: bookmarkWidgetOverrides(places),
        home: BookmarkListScreen(entryGuid: _mobile),
      ),
    );
    await settle(tester);

    // Select the bookmark, then the folder.
    await tester.longPress(find.text('page'));
    await tester.pump();
    await tester.tap(find.text('Folder'));
    await tester.pump();
    expect(find.text('2 selected'), findsOneWidget);

    await tester.tap(find.byTooltip('Move selected'));
    await settle(tester);
    expect(inSheet('Move 2 Items'), findsOneWidget);
    // The folder being moved is not offered as its own destination.
    expect(inSheet('Folder'), findsNothing);

    // Drill into Work, then Sub: tapping a row enters it.
    await tester.tap(inSheet('Work'));
    await settle(tester);
    await tester.tap(inSheet('Sub'));
    await settle(tester);

    // A new folder, which the picker then enters.
    await tester.tap(find.text('New Folder'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'Fresh');
    await tester.pump();
    await tester.tap(find.text('Create'));
    await settle(tester);
    expect(inSheet('Fresh'), findsOneWidget);

    await tester.tap(find.text('Move Here'));
    await settle(tester);

    final fresh = places.childGuids(sub).single;
    expect(places.childTitles(fresh), ['Folder', 'page']);
    expect(places.childGuids(fresh), [folder, page]);
    expect(find.text('Moved 2 items'), findsOneWidget);
  });

  testWidgets('opens in the folder asked for, and Back goes up a level before '
      'it closes', (tester) async {
    final result = await openPicker(tester, initialFolderGuid: sub);
    expect(inSheet('Sub'), findsOneWidget);
    expect(inSheet('No folders in here'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await settle(tester);
    // In Work now: Sub is a row again.
    expect(find.widgetWithText(ListTile, 'Sub'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await settle(tester);
    // In Mobile: Work is a row.
    expect(find.widgetWithText(ListTile, 'Work'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(inSheet('Mobile Bookmarks'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    // The top level, then closed.
    expect(find.byType(BottomSheet), findsNothing);
    expect(result.value, isNull);
  });

  testWidgets('Back steps to the parent while the path is still loading', (
    tester,
  ) async {
    final result = ValueNotifier<String?>(null);
    await tester.pumpWidget(
      bookmarkTestApp(
        overrides: bookmarkWidgetOverrides(places),
        home: _PickerHost(result: result, initialFolderGuid: sub),
      ),
    );
    await tester.tap(find.text('open'));
    // The start is resolved, with its path; the folder's own path lookup,
    // which starts with the next frame, is held.
    await tester.pump();
    final lookup = Completer<void>();
    places.holdGetBookmark = lookup.future;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.binding.handlePopRoute();
    lookup.complete();
    places.holdGetBookmark = null;
    await settle(tester);

    // In Work: Sub is a row again, not Mobile with Work as one.
    expect(find.widgetWithText(ListTile, 'Sub'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Work'), findsNothing);
  });

  testWidgets('a subfolder tapped is on the path before its own lookup '
      'answers, and is what Confirm chooses', (tester) async {
    final result = await openPicker(tester, initialFolderGuid: work);
    final lookup = Completer<void>();
    places.holdGetBookmark = lookup.future;

    await tester.tap(inSheet('Sub'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // On the path, not as a row: the sheet shows Sub, not Work.
    expect(inSheet('Sub'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Sub'), findsNothing);
    expect(confirmButton(tester).onPressed, isNotNull);

    lookup.complete();
    places.holdGetBookmark = null;
    await settle(tester);
    await tester.tap(find.text('Select'));
    await settle(tester);

    expect(result.value, sub);
  });

  testWidgets('the top level can be browsed but not chosen', (tester) async {
    await openPicker(tester, initialFolderGuid: _mobile);

    await tester.tap(find.byTooltip('Up one level'));
    await settle(tester);

    expect(confirmButton(tester).onPressed, isNull);
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'New Folder'))
          .onPressed,
      isNull,
    );
    expect(
      find.textContaining('Nothing can be saved at the top level'),
      findsOneWidget,
    );
    // The built-in folders, Mobile first.
    expect(inSheet('Mobile Bookmarks'), findsOneWidget);
    expect(inSheet('Bookmarks Toolbar'), findsOneWidget);
  });

  testWidgets('confirming returns the folder shown', (tester) async {
    final result = await openPicker(tester, initialFolderGuid: work);

    await tester.tap(find.text('Select'));
    await settle(tester);

    expect(result.value, work);
  });

  testWidgets('a folder inside a moving folder is never the start', (
    tester,
  ) async {
    await openPicker(tester, initialFolderGuid: sub, movingFolderGuids: {work});

    // Started at Mobile, the nearest folder above the moving one, and the
    // moving folder is not listed there.
    expect(inSheet('Mobile Bookmarks'), findsOneWidget);
    expect(inSheet('Work'), findsNothing);
  });

  testWidgets('a destination gone without a refresh is caught on confirm', (
    tester,
  ) async {
    final result = await openPicker(tester, initialFolderGuid: sub);

    // Gone behind the sheet's back: nothing told the app.
    places.seedDelete(sub);
    await tester.tap(find.text('Select'));
    await settle(tester);

    expect(result.value, isNull);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('That folder no longer exists'), findsOneWidget);
    // And it moved on to Mobile.
    expect(find.widgetWithText(ListTile, 'Work'), findsOneWidget);
  });

  testWidgets('a folder the app deletes while the sheet shows it falls back '
      'to its parent', (tester) async {
    await openPicker(tester, initialFolderGuid: sub);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(BottomSheet)),
    );

    await container.read(bookmarksRepositoryProvider.notifier).delete(sub);
    await settle(tester);
    expect(
      find.textContaining('The folder you were in no longer exists'),
      findsOneWidget,
    );
    // In Work, which now has no subfolders.
    expect(inSheet('No folders in here'), findsOneWidget);
    expect(inSheet('Work'), findsOneWidget);
  });

  testWidgets('a folder an extension deletes falls back live (P3)', (
    tester,
  ) async {
    await openPicker(tester, initialFolderGuid: sub);

    places
      ..seedDelete(work)
      ..emitExternalChange();
    await settle(tester);

    expect(
      find.textContaining('The folder you were in no longer exists'),
      findsOneWidget,
    );
    // Work went with Sub, so it stepped up to Mobile.
    expect(inSheet('Mobile Bookmarks'), findsOneWidget);
  });

  testWidgets('the sheet stays within a short window', (tester) async {
    tester.view.physicalSize = const Size(400, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (var i = 0; i < 20; i++) {
      places.seedFolder(_mobile, 'Folder $i');
    }

    await openPicker(tester, initialFolderGuid: _mobile);

    expect(tester.takeException(), isNull);
    expect(find.text('Select'), findsOneWidget);
  });

  testWidgets('a tap outside closes the sheet from any level', (tester) async {
    final result = await openPicker(tester, initialFolderGuid: sub);

    await tester.tapAt(const Offset(5, 5));
    await settle(tester);

    expect(find.byType(BottomSheet), findsNothing);
    expect(result.value, isNull);
  });

  testWidgets('dragging the sheet down closes it from any level', (
    tester,
  ) async {
    final result = await openPicker(tester, initialFolderGuid: sub);

    final sheet = tester.getRect(find.byType(BottomSheet));
    await tester.flingFrom(
      sheet.topCenter + const Offset(0, 12),
      const Offset(0, 400),
      1500,
    );
    await settle(tester);

    expect(find.byType(BottomSheet), findsNothing);
    expect(result.value, isNull);
  });

  testWidgets('New Folder creates where it was asked, or not at all', (
    tester,
  ) async {
    await openPicker(tester, initialFolderGuid: sub);

    await tester.tap(find.text('New Folder'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'Fresh');
    await tester.pump();

    // Sync deletes the folder while the name is typed; the sheet steps up.
    places
      ..seedDelete(sub)
      ..emitExternalChange();
    await settle(tester);

    await tester.tap(find.text('Create'));
    await settle(tester);

    // Not created in Work, where the sheet now is.
    expect(places.childTitles(work), isEmpty);
    expect(find.text('That folder no longer exists'), findsOneWidget);
  });

  group('a confirm still checking when the sheet changes', () {
    // The picker opens from a pushed screen, so a stray pop would close it.
    Future<ValueNotifier<String?>> openPickerOverScreen(
      WidgetTester tester,
    ) async {
      final result = ValueNotifier<String?>(null);
      await tester.pumpWidget(
        bookmarkTestApp(
          overrides: bookmarkWidgetOverrides(places),
          home: Builder(
            builder: (context) => FilledButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      _PickerHost(result: result, initialFolderGuid: sub),
                ),
              ),
              child: const Text('screen'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('screen'));
      await settle(tester);
      await tester.tap(find.text('open'));
      await settle(tester);
      return result;
    }

    testWidgets('cancelled: the screen underneath stays', (tester) async {
      final result = await openPickerOverScreen(tester);

      final hold = Completer<void>();
      places.holdGetBookmark = hold.future;
      await tester.tap(find.text('Select'));
      await tester.pump();
      await tester.tap(find.text('Cancel'));
      await tester.pump();

      places.holdGetBookmark = null;
      hold.complete();
      await settle(tester);

      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('open'), findsOneWidget);
      expect(result.value, isNull);
    });

    testWidgets('moved to another folder: it waits for its own confirm', (
      tester,
    ) async {
      final result = await openPickerOverScreen(tester);

      final hold = Completer<void>();
      places.holdGetBookmark = hold.future;
      await tester.tap(find.text('Select'));
      await tester.pump();
      // Up to Work while Sub is still being checked.
      await tester.tap(find.byTooltip('Up one level'));
      await tester.pump();

      places.holdGetBookmark = null;
      hold.complete();
      await settle(tester);

      expect(inSheet('Work'), findsWidgets);
      expect(result.value, isNull);

      await tester.tap(find.text('Select'));
      await settle(tester);
      expect(result.value, work);
    });
  });

  testWidgets('a confirm whose check fails leaves the buttons usable', (
    tester,
  ) async {
    await openPicker(tester, initialFolderGuid: sub);

    places.failGetBookmarkOf.add(sub);
    await tester.tap(find.text('Select'));
    await settle(tester);

    expect(find.text('Failed to load bookmark folders'), findsOneWidget);
    expect(confirmButton(tester).onPressed, isNotNull);
  });
}

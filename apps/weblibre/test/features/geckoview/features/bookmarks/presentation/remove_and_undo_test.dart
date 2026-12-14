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

import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_item.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/repositories/bookmarks.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/dialogs/delete_folder_dialog.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/screens/bookmark_entry_edit.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_undo.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/page_bookmark_actions.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/remove_page_bookmark.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

import '../../../../../presentation/widgets/app_messenger_builder.dart';
import '../bookmark_test_harness.dart';
import '../fake_bookmarks_service.dart';

final _mobile = BookmarkRoot.mobile.id;
final _url = Uri.parse('https://page.test/');

/// A button that removes the page's bookmark as the toolbar toggle does, one
/// that saves it in one tap, and one that deletes [deleteGuids] with Undo as
/// the list does.
class _Host extends ConsumerWidget {
  final bool withHost;
  final List<String> deleteGuids;

  const _Host({this.withHost = true, this.deleteGuids = const []});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: Column(
        children: [
          FilledButton(
            onPressed: () => removePageBookmark(
              ref.read,
              withHost ? rootNavigatorHost(context) : () async => null,
              _url,
            ),
            child: const Text('remove'),
          ),
          FilledButton(
            onPressed: () => quickAddPageBookmark(
              ref.read,
              rootNavigatorHost(context),
              url: _url,
              title: 'page',
            ),
            child: const Text('add'),
          ),
          FilledButton(
            onPressed: () => deleteBookmarkEntriesWithUndo(
              ref.read(bookmarksRepositoryProvider.notifier),
              rootNavigatorHost(context),
              deleteGuids,
              message: (l10n, count) =>
                  l10n.bookmarks_deletedBookmarksCount(count),
            ),
            child: const Text('delete'),
          ),
        ],
      ),
    );
  }
}

/// Deletes each bookmark with Undo from its own button, and clears the
/// snackbars as the tab screens do.
class _QueueHost extends ConsumerWidget {
  final Map<String, String> guidsByLabel;

  const _QueueHost({required this.guidsByLabel});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: Column(
        children: [
          for (final MapEntry(key: label, value: guid) in guidsByLabel.entries)
            FilledButton(
              onPressed: () => deleteBookmarkEntriesWithUndo(
                ref.read(bookmarksRepositoryProvider.notifier),
                rootNavigatorHost(context),
                [guid],
                message: (l10n, count) =>
                    l10n.bookmarks_deletedBookmarksCount(count),
              ),
              child: Text(label),
            ),
          FilledButton(
            onPressed: () => ScaffoldMessenger.of(context).clearSnackBars(),
            child: const Text('clear'),
          ),
          // A message that replaces whatever is up, as opening a tab in the
          // background does.
          FilledButton(
            onPressed: () => ui_helper.showTabSwitchMessage(context),
            child: const Text('switch'),
          ),
        ],
      ),
    );
  }
}

void main() {
  late FakeBookmarksService places;

  setUp(() => places = FakeBookmarksService());

  Future<void> pumpHost(WidgetTester tester, {Widget host = const _Host()}) =>
      tester.pumpWidget(
        bookmarkTestApp(overrides: bookmarkWidgetOverrides(places), home: host),
      );

  List<String> copies() => [
    for (final guid in places.childGuids(_mobile))
      if (places.exists(guid)) guid,
  ];

  group('removePageBookmark', () {
    testWidgets('one copy goes at once, with Undo', (tester) async {
      places.seedItem(_mobile, 'page', url: _url.toString());
      await pumpHost(tester);

      await tester.tap(find.text('remove'));
      await settle(tester);

      expect(places.childGuids(_mobile), isEmpty);
      expect(find.text('Removed 1 bookmark'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(places.childTitles(_mobile), ['page']);
      expect(find.text('1 bookmark restored'), findsOneWidget);
    });

    testWidgets('several copies ask which, listing each folder', (
      tester,
    ) async {
      final work = places.seedFolder(_mobile, 'Work');
      final inWork = places.seedItem(
        work,
        'page in work',
        url: _url.toString(),
      );
      final inMobile = places.seedItem(_mobile, 'page', url: _url.toString());
      await pumpHost(tester);

      await tester.tap(find.text('remove'));
      await settle(tester);

      expect(find.text('Remove Which Bookmark?'), findsOneWidget);
      expect(find.text('This page is saved 2 times.'), findsOneWidget);
      expect(find.text('Mobile Bookmarks › Work'), findsOneWidget);
      expect(find.text('Mobile Bookmarks'), findsOneWidget);

      await tester.tap(find.text('page in work'));
      await settle(tester);

      // Only the one picked.
      expect(places.exists(inWork), isFalse);
      expect(places.exists(inMobile), isTrue);
    });

    testWidgets('"Remove all" removes the copies shown and no others', (
      tester,
    ) async {
      final a = places.seedItem(_mobile, 'a', url: _url.toString());
      final b = places.seedItem(_mobile, 'b', url: _url.toString());
      final c = places.seedItem(_mobile, 'c', url: _url.toString());
      await pumpHost(tester);

      await tester.tap(find.text('remove'));
      await settle(tester);
      await tester.tap(find.text('Remove All 3'));
      await settle(tester);
      expect(find.text('Remove all 3 bookmarks?'), findsOneWidget);

      // While the confirmation is up, sync adds a copy and deletes one.
      final late = places.seedItem(_mobile, 'late', url: _url.toString());
      places.seedDelete(c);

      await tester.tap(find.widgetWithText(TextButton, 'Remove'));
      await settle(tester);

      expect(places.exists(a), isFalse);
      expect(places.exists(b), isFalse);
      // The new one was never shown, so it stays; the vanished one was
      // skipped without an error.
      expect(copies(), [late]);
      expect(find.text('Removed 2 bookmarks'), findsOneWidget);
    });

    testWidgets('without a host nothing is removed', (tester) async {
      places.seedItem(_mobile, 'page', url: _url.toString());
      await pumpHost(tester, host: const _Host(withHost: false));

      await tester.tap(find.text('remove'));
      await settle(tester);

      expect(places.childTitles(_mobile), ['page']);
    });
  });

  testWidgets('quick add names a built-in folder in a sentence of its own', (
    tester,
  ) async {
    await pumpHost(tester);

    await tester.tap(find.text('add'));
    await settle(tester);

    expect(places.childTitles(_mobile), ['page']);
    expect(find.text('Saved in Mobile Bookmarks'), findsOneWidget);
    expect(find.text('Edit'), findsOneWidget);
  });

  group('Undo', () {
    testWidgets('a partial restore offers Retry, which finishes it in order', (
      tester,
    ) async {
      final guids = [
        for (final title in ['A', 'B', 'C', 'D'])
          places.seedItem(_mobile, title),
      ];
      await pumpHost(tester, host: _Host(deleteGuids: [guids[1], guids[3]]));

      await tester.tap(find.text('delete'));
      await settle(tester);
      expect(find.text('2 bookmarks deleted'), findsOneWidget);

      places.failAddItem = (parent, url) => url.host == 'b.test';
      await tester.tap(find.text('Undo'));
      await settle(tester);

      expect(find.text('Restored 0 of 2 bookmarks'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      places.failAddItem = null;
      await tester.tap(find.text('Retry'));
      await settle(tester);

      expect(places.childTitles(_mobile), ['A', 'B', 'C', 'D']);
      expect(find.text('2 bookmarks restored'), findsOneWidget);
    });

    testWidgets('a tapped Undo holds when the snackbars are cleared while it '
        'animates out', (tester) async {
      final b = places.seedItem(_mobile, 'B');
      await pumpHost(tester, host: _QueueHost(guidsByLabel: {'delete B': b}));

      await tester.tap(find.text('delete B'));
      await settle(tester);
      expect(places.exists(b), isFalse);

      await tester.tap(find.text('Undo'));
      // Mid exit animation, as the back hint clears the snackbars: hiding
      // again replaces the reason the first hide was going to report.
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('clear'));
      await settle(tester);

      expect(places.childTitles(_mobile), ['B']);
    });
  });

  testWidgets('the folder delete confirmation says everything in it goes, '
      'and that it cannot be undone', (tester) async {
    Future<void> ask(int count) async {
      await tester.pumpWidget(
        bookmarkTestApp(
          overrides: bookmarkWidgetOverrides(places),
          home: Builder(
            builder: (context) => FilledButton(
              onPressed: () =>
                  showDeleteFolderDialog(context, bookmarkCount: count),
              child: const Text('ask'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('ask'));
      await settle(tester);
    }

    await ask(3);
    expect(
      find.text(
        'The folder and everything in it are deleted. It holds 3 bookmarks '
        "right now. This can't be undone.",
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Cancel'));
    await settle(tester);

    // No bookmarks counted is not an empty folder: subfolders and separators
    // go too, and sync may add more while the dialog is open.
    await ask(0);
    expect(find.textContaining('empty'), findsNothing);
    expect(
      find.text(
        "The folder and everything in it are deleted. This can't be undone.",
      ),
      findsOneWidget,
    );
  });

  /// The editor of the bookmark [guid], pushed over a list screen.
  Future<void> pumpEntryEditor(WidgetTester tester, String guid) async {
    final entry = BookmarkEntry(
      guid: guid,
      parentGuid: _mobile,
      url: _url,
      title: 'page',
      previewImageUrl: Uri(),
      position: 0,
      dateAdded: 0,
    );
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('list')),
          routes: [
            GoRoute(
              path: 'edit',
              builder: (_, _) => BookmarkEntryEditScreen(
                existingEntry: entry,
                initialInfo: null,
              ),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: bookmarkWidgetOverrides(places),
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: appMessengerBuilder,
          routerConfig: router,
        ),
      ),
    );
    unawaited(router.push('/edit'));
    await settle(tester);
  }

  testWidgets('a failed save keeps the editor open, with what was typed', (
    tester,
  ) async {
    final guid = places.seedItem(_mobile, 'page', url: _url.toString());
    places.failUpdateOf.add(guid);
    await pumpEntryEditor(tester, guid);

    await tester.enterText(find.widgetWithText(TextFormField, 'page'), 'typed');
    await tester.tap(find.byTooltip('Save'));
    await settle(tester);

    expect(find.byType(BookmarkEntryEditScreen), findsOneWidget);
    expect(find.text('typed'), findsOneWidget);
    expect(find.text("Couldn't save the bookmark"), findsOneWidget);
    expect(places.childTitles(_mobile), ['page']);

    // The same save going through closes it.
    places.failUpdateOf.clear();
    await tester.tap(find.byTooltip('Save'));
    await settle(tester);

    expect(find.byType(BookmarkEntryEditScreen), findsNothing);
    expect(places.childTitles(_mobile), ['typed']);
  });

  testWidgets('a failed delete keeps the editor open, with what was typed', (
    tester,
  ) async {
    final guid = places.seedItem(_mobile, 'page', url: _url.toString());
    places.failDeleteOf.add(guid);
    await pumpEntryEditor(tester, guid);

    await tester.enterText(find.widgetWithText(TextFormField, 'page'), 'typed');
    final delete = find.widgetWithText(OutlinedButton, 'Delete');
    await tester.ensureVisible(delete);
    await tester.tap(delete);
    await settle(tester);

    expect(find.byType(BookmarkEntryEditScreen), findsOneWidget);
    expect(find.text('typed'), findsOneWidget);
    expect(find.text("Couldn't delete"), findsOneWidget);
    expect(places.exists(guid), isTrue);

    // The same delete going through closes it.
    places.failDeleteOf.clear();
    await tester.tap(delete);
    await settle(tester);

    expect(find.byType(BookmarkEntryEditScreen), findsNothing);
    expect(places.exists(guid), isFalse);
  });

  testWidgets('a message that replaces the snackbars keeps the Undos not '
      'answered yet: they come back after it', (tester) async {
    final b = places.seedItem(_mobile, 'B');
    final d = places.seedItem(_mobile, 'D');
    await pumpHost(
      tester,
      host: _QueueHost(guidsByLabel: {'delete B': b, 'delete D': d}),
    );
    final repository = ProviderScope.containerOf(
      tester.element(find.byType(_QueueHost)),
    ).read(bookmarksRepositoryProvider.notifier);

    await tester.tap(find.text('delete B'));
    await settle(tester);
    // Queued behind B's snackbar.
    await tester.tap(find.text('delete D'));
    await settle(tester);
    expect(repository.undoableEntryCount, 2);

    await tester.tap(find.text('switch'));
    await settle(tester);
    expect(find.text('New tab opened'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
    expect(repository.undoableEntryCount, 2);

    // B's Undo, then D's, each shown in full again.
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(places.childTitles(_mobile), ['B']);

    await settle(tester);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(places.childTitles(_mobile), ['B', 'D']);
    expect(repository.undoableEntryCount, 0);
  });

  testWidgets('with accessible navigation, a message that replaces an Undo '
      'on screen keeps it: it comes back after it', (tester) async {
    // Flutter then takes the snackbar off without its exit animation, and
    // completes its `closed` within the clear.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    final b = places.seedItem(_mobile, 'B');
    await pumpHost(tester, host: _QueueHost(guidsByLabel: {'delete B': b}));
    final repository = ProviderScope.containerOf(
      tester.element(find.byType(_QueueHost)),
    ).read(bookmarksRepositoryProvider.notifier);

    await tester.tap(find.text('delete B'));
    await settle(tester);
    expect(find.text('Undo'), findsOneWidget);

    await tester.tap(find.text('switch'));
    await settle(tester);
    expect(find.text('New tab opened'), findsOneWidget);
    expect(repository.undoableEntryCount, 1);

    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(places.childTitles(_mobile), ['B']);
    expect(repository.undoableEntryCount, 0);
  });

  testWidgets('an Undo put back by a clear still lets go once it times out', (
    tester,
  ) async {
    final b = places.seedItem(_mobile, 'B');
    await pumpHost(tester, host: _QueueHost(guidsByLabel: {'delete B': b}));
    final repository = ProviderScope.containerOf(
      tester.element(find.byType(_QueueHost)),
    ).read(bookmarksRepositoryProvider.notifier);

    await tester.tap(find.text('delete B'));
    await settle(tester);
    await tester.tap(find.text('clear'));
    await settle(tester);
    expect(find.text('Undo'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await settle(tester);

    expect(find.text('Undo'), findsNothing);
    expect(repository.undoableEntryCount, 0);
    expect(places.exists(b), isFalse);
  });

  group('openPageBookmarkEditor', () {
    /// A host whose router shows the location of any page it is sent to.
    Future<void> pumpEditorHost(WidgetTester tester) async {
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, _) => Consumer(
              builder: (context, ref, _) => Scaffold(
                body: FilledButton(
                  onPressed: () => openPageBookmarkEditor(
                    ref.read,
                    rootNavigatorHost(context),
                    url: _url,
                    title: 'page',
                  ),
                  child: const Text('edit'),
                ),
              ),
            ),
          ),
        ],
        errorBuilder: (_, state) => Scaffold(body: Text('opened ${state.uri}')),
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: bookmarkWidgetOverrides(places),
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: appMessengerBuilder,
            routerConfig: router,
          ),
        ),
      );
    }

    final opened = find.textContaining('opened ');

    testWidgets('the copy chosen opens', (tester) async {
      final work = places.seedFolder(_mobile, 'Work');
      final inWork = places.seedItem(work, 'page in work', url: '$_url');
      places.seedItem(_mobile, 'page', url: '$_url');
      await pumpEditorHost(tester);

      await tester.tap(find.text('edit'));
      await settle(tester);
      expect(find.text('Edit Which Bookmark?'), findsOneWidget);
      await tester.tap(find.text('page in work'));
      await settle(tester);

      expect(opened, findsOneWidget);
      expect(tester.widget<Text>(opened).data, contains(inWork));
    });

    testWidgets('a chosen copy sync deleted meanwhile is said to be gone, and '
        'the one left is not opened in its place', (tester) async {
      final work = places.seedFolder(_mobile, 'Work');
      final inWork = places.seedItem(work, 'page in work', url: '$_url');
      places.seedItem(_mobile, 'page', url: '$_url');
      await pumpEditorHost(tester);

      await tester.tap(find.text('edit'));
      await settle(tester);
      // While the chooser is up.
      places.seedDelete(inWork);
      await tester.tap(find.text('page in work'));
      await settle(tester);

      expect(opened, findsNothing);
      expect(
        find.text(
          'The bookmark you chose was changed or removed in the meantime',
        ),
        findsOneWidget,
      );
    });
  });
}

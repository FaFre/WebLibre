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
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_item.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/screens/bookmark_entry_edit.dart';

import '../bookmark_test_harness.dart';
import '../fake_bookmarks_service.dart';

final _mobile = BookmarkRoot.mobile.id;

void main() {
  late FakeBookmarksService places;

  setUp(() => places = FakeBookmarksService());

  /// Opens the editor of a bookmark saved under [url].
  Future<String> pumpEditor(WidgetTester tester, String url) async {
    final guid = places.seedItem(_mobile, 'old', url: url);
    final node = await places.getBookmark(guid);
    await tester.pumpWidget(
      bookmarkTestApp(
        overrides: bookmarkWidgetOverrides(places),
        home: BookmarkEntryEditScreen(
          initialInfo: null,
          existingEntry: BookmarkItem.parseRecursive(node!)! as BookmarkEntry,
        ),
      ),
    );
    await settle(tester);
    return guid;
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Save'));
    await settle(tester);
  }

  for (final url in [
    'javascript:alert(1)',
    'about:config',
    'https://user:secret@example.test/',
  ]) {
    testWidgets('$url can be renamed, and keeps its address', (tester) async {
      final guid = await pumpEditor(tester, url);

      await tester.enterText(find.byType(TextFormField).first, 'new');
      await save(tester);

      expect(places.childTitles(_mobile), ['new']);
      expect(places.urlOf(guid), url);
    });
  }

  testWidgets('a changed address is still checked', (tester) async {
    final guid = await pumpEditor(tester, 'javascript:alert(1)');

    await tester.enterText(
      find.byType(TextFormField).last,
      'javascript:alert(2)',
    );
    await save(tester);

    expect(find.text('Invalid URL'), findsOneWidget);
    expect(places.urlOf(guid), 'javascript:alert(1)');
  });
}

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
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod/experimental/persist.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:weblibre/domain/services/generic_website.dart';
import 'package:weblibre/features/geckoview/domain/entities/browser_icon.dart';
import 'package:weblibre/features/user/data/providers.dart';
import 'package:weblibre/features/user/domain/providers.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

import '../../../../presentation/widgets/app_messenger_builder.dart';
import 'fake_bookmarks_service.dart';

/// Bookmark rows ask for favicons; none are needed to tell what a row is.
class _NoIcons extends GenericWebsiteService {
  @override
  void build() {}

  @override
  Future<BrowserIcon?> getUrlIcon(
    List<Uri> urlList, {
    bool cacheOnly = false,
  }) async => null;

  @override
  Future<void> refreshIconIfStale(Uri url) async {}
}

/// `persist()` storage kept in memory, for tests without widgets.
Override riverpodDatabaseStorageProviderOverride() =>
    riverpodDatabaseStorageProvider.overrideWith((ref) => Storage.inMemory());

/// What bookmark widgets need to run on [places]: the fake store, an
/// in-memory `persist()` storage and no favicons.
List<Override> bookmarkWidgetOverrides(
  FakeBookmarksService places, {
  Storage<String, String>? storage,
}) => [
  ...fakeBookmarkOverrides(places),
  riverpodDatabaseStorageProvider.overrideWith(
    (ref) => storage ?? Storage.inMemory(),
  ),
  genericWebsiteServiceProvider.overrideWith(_NoIcons.new),
  iconCacheRevisionProvider.overrideWith(
    (ref, origin) => const Stream<int>.empty(),
  ),
];

/// [home] in a localized app over [overrides].
Widget bookmarkTestApp({
  required List<Override> overrides,
  required Widget home,
}) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: appMessengerBuilder,
    home: home,
  ),
);

/// Pumps until the fake store's futures and the sheet animations are done.
/// Not `pumpAndSettle`: a loading spinner would keep it from ever settling.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Finds [text] inside the open bottom sheet, not on the screen behind it.
Finder inSheet(String text) =>
    find.descendant(of: find.byType(BottomSheet), matching: find.text(text));

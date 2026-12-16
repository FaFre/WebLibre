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
import 'package:riverpod/experimental/persist.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/browser_data.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/dialogs/delete_data.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/data/providers.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

class _FakeGecko extends GeckoDeleteBrowserDataService {
  final deleted = <String>[];
  bool failCookies = false;

  @override
  Future<void> deleteCookiesAndSiteData() async {
    if (failCookies) throw Exception('simulated native failure');
    deleted.add('cookies');
  }

  @override
  Future<void> deleteCachedFiles() async => deleted.add('cache');

  @override
  Future<void> deleteDownloads() async => deleted.add('downloads');
}

void main() {
  late _FakeGecko gecko;
  late Storage<String, String> storage;

  setUp(() {
    gecko = _FakeGecko();
    storage = Storage.inMemory();
  });

  /// Starts the app anew on the same [storage] and opens the sheet.
  Future<void> openSheet(
    WidgetTester tester, {
    Set<DeleteBrowsingDataType>? initialSettings,
  }) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDeleteDataDialog(
                  context,
                  initialSettings: initialSettings,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          riverpodDatabaseStorageProvider.overrideWith((ref) => storage),
          browserDataServiceProvider.overrideWith(
            () => BrowserDataService(service: gecko),
          ),
        ],
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder box(String title) => find.widgetWithText(CheckboxListTile, title);

  List<String> ticked(WidgetTester tester) => [
    for (final tile in tester.widgetList<CheckboxListTile>(
      find.byType(CheckboxListTile),
    ))
      if (tile.value!) (tile.title! as Text).data!,
  ];

  Future<void> tick(WidgetTester tester, String title) async {
    await tester.ensureVisible(box(title));
    await tester.tap(box(title));
    await tester.pumpAndSettle();
  }

  final button = find.ancestor(
    of: find.byIcon(Icons.delete_forever),
    matching: find.bySubtype<FilledButton>(),
  );

  Future<void> delete(WidgetTester tester) async {
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('starts with what was deleted the last time, after a restart '
      'too', (tester) async {
    await openSheet(tester);
    expect(ticked(tester), isEmpty);

    final titles = [
      for (final tile in tester.widgetList<CheckboxListTile>(
        find.byType(CheckboxListTile),
      ))
        (tile.title! as Text).data!,
    ];
    final cookies = titles[DeleteBrowsingDataType.cookies.index];
    final cache = titles[DeleteBrowsingDataType.cache.index];
    await tick(tester, cookies);
    await tick(tester, cache);
    await delete(tester);
    expect(gecko.deleted, ['cookies', 'cache']);

    await openSheet(tester);
    expect(ticked(tester), [cookies, cache]);
    // Ticked, not deleted: that still takes the button.
    expect(gecko.deleted, hasLength(2));
  });

  testWidgets('what was ticked but not deleted is not remembered', (
    tester,
  ) async {
    await openSheet(tester);
    await tester.tap(find.byType(CheckboxListTile).first);
    await tester.pumpAndSettle();

    await openSheet(tester);
    expect(ticked(tester), isEmpty);
  });

  testWidgets('a screen that starts it with its own kind of data neither '
      'shows nor changes what is remembered', (tester) async {
    await openSheet(tester);
    await tester.tap(
      find.byType(CheckboxListTile).at(DeleteBrowsingDataType.cache.index),
    );
    await tester.pumpAndSettle();
    await delete(tester);

    await openSheet(
      tester,
      initialSettings: {DeleteBrowsingDataType.downloads},
    );
    expect(ticked(tester), hasLength(1));
    await delete(tester);
    expect(gecko.deleted, ['cache', 'downloads']);

    await openSheet(tester);
    expect(
      tester
          .widget<CheckboxListTile>(
            find
                .byType(CheckboxListTile)
                .at(DeleteBrowsingDataType.cache.index),
          )
          .value,
      isTrue,
    );
    expect(ticked(tester), hasLength(1));
  });

  testWidgets('says so when a deletion fails, and stays to try again', (
    tester,
  ) async {
    const message = 'Some browsing data could not be deleted. Try again.';
    gecko.failCookies = true;
    await openSheet(tester);
    for (final type in [
      DeleteBrowsingDataType.cookies,
      DeleteBrowsingDataType.cache,
    ]) {
      await tester.tap(find.byType(CheckboxListTile).at(type.index));
      await tester.pumpAndSettle();
    }
    await delete(tester);

    expect(gecko.deleted, ['cache']);
    expect(find.text(message), findsOneWidget);
    expect(ticked(tester), hasLength(2));

    gecko.failCookies = false;
    await delete(tester);
    expect(gecko.deleted, ['cache', 'cookies', 'cache']);
    expect(find.byType(CheckboxListTile), findsNothing);
  });

  testWidgets('the Delete button stays on screen in a landscape window', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await openSheet(tester);

    expect(tester.getBottomLeft(button).dy, lessThanOrEqualTo(360));
  });

  testWidgets('the button says how many are ticked', (tester) async {
    await openSheet(tester);
    expect(find.text('Delete'), findsOneWidget);

    await tester.tap(
      find.byType(CheckboxListTile).at(DeleteBrowsingDataType.cookies.index),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byType(CheckboxListTile).at(DeleteBrowsingDataType.cache.index),
    );
    await tester.pumpAndSettle();
    expect(find.text('Delete (2)'), findsOneWidget);
  });
}

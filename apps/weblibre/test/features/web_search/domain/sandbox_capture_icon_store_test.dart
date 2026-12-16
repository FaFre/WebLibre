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
import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:weblibre/data/database/functions/lexo_rank_functions.dart';
import 'package:weblibre/data/database/functions/url_functions.dart';
import 'package:weblibre/domain/services/generic_website.dart';
import 'package:weblibre/features/geckoview/domain/entities/states/tab.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/database.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/providers.dart';
import 'package:weblibre/features/user/data/database/database.dart';
import 'package:weblibre/features/user/data/providers.dart';
import 'package:weblibre/features/web_search/domain/controllers/sandbox_capture_controller.dart';

/// #739: a private sandbox capture's icon stays out of the icon cache, which
/// keeps the origin; a regular one is stored.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late UserDatabase userDb;
  late TabDatabase tabDb;
  late ProviderContainer container;

  setUp(() {
    userDb = UserDatabase(
      NativeDatabase.memory(setup: registerLexorankFunctions),
    );
    tabDb = TabDatabase(
      NativeDatabase.memory(
        setup: (database) {
          registerLexorankFunctions(database);
          registerUrlFunctions(database);
        },
      ),
    );
    container = ProviderContainer(
      overrides: [
        userDatabaseProvider.overrideWith((ref) => userDb),
        tabDatabaseProvider.overrideWith((ref) => tabDb),
        tabStatesProvider.overrideWith(_TabStates.new),
        faviconLookupSettingProvider.overrideWithValue(null),
      ],
    );
    container.read(tabStatesProvider.notifier) as _TabStates
      ..put(_tab('regular', TabMode.regular))
      ..put(_tab('private', TabMode.private))
      ..put(_tab('isolated', TabMode.isolated('iso1_test')));
  });

  tearDown(() async {
    container.dispose();
    await userDb.close();
    await tabDb.close();
  });

  Future<List<String>> storedOrigins() async => [
    for (final row in await userDb.select(userDb.iconCache).get()) row.origin,
  ];

  Future<void> capture(String tabId, String url) => container.read(
    sandboxCaptureIconStoreProvider,
  )(tabId, Uri.parse(url), _icon);

  test('a private capture stores nothing', () async {
    await capture('private', 'https://private.example/page');
    expect(await storedOrigins(), isEmpty);
  });

  test('an unknown tab counts as private', () async {
    await capture('gone', 'https://gone.example/page');
    expect(await storedOrigins(), isEmpty);
  });

  test('a regular or isolated capture stores its icon', () async {
    await capture('regular', 'https://regular.example/page');
    await capture('isolated', 'https://isolated.example/page');
    expect(
      await storedOrigins(),
      unorderedEquals(['https://regular.example', 'https://isolated.example']),
    );
  });
}

TabState _tab(String id, TabMode mode) =>
    TabState.$default(id).copyWith(tabMode: mode);

class _TabStates extends TabStates {
  @override
  Map<String, TabState> build() => const {};

  void put(TabState tab) => state = {...state, tab.id: tab};
}

final _icon = Uint8List.fromList(
  utf8.encode(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16"> '
    '<rect width="16" height="16" fill="#ff0000"/></svg>',
  ),
);

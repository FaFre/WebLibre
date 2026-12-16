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
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_mozilla_components/src/pigeons/gecko.g.dart'
    show IconResult, IconSize, Resource;
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/data/database/functions/lexo_rank_functions.dart';
import 'package:weblibre/domain/services/favicon_resolver.dart';
import 'package:weblibre/domain/services/generic_website.dart';
import 'package:weblibre/features/geckoview/domain/entities/states/history.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/history_menu_item.dart';
import 'package:weblibre/features/proxy/domain/services/app_routing_policy.dart';
import 'package:weblibre/features/user/data/database/database.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/data/providers.dart';

/// #739: opening the Back/Forward menu of a tab, which may be private, never
/// looks a site up, so the host reaches no one and nothing is stored.
void main() {
  testWidgets('a Back/Forward row with lookups on asks no one', (tester) async {
    final db = UserDatabase(
      NativeDatabase.memory(setup: registerLexorankFunctions),
    );
    addTearDown(db.close);
    final resolver = _CountingResolver();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          userDatabaseProvider.overrideWith((ref) => db),
          faviconResolverProvider.overrideWith((ref, lookup) => resolver),
          faviconLookupSettingProvider.overrideWithValue(
            FaviconLookup.duckDuckGo,
          ),
          geckoIconServiceProvider.overrideWithValue(_LetterIcons()),
        ],
        child: MaterialApp(
          home: Material(
            child: HistoryMenuItem(
              selectedTabId: 'private-tab',
              item: HistoryItem(
                url: Uri.parse('https://private-site.example/page'),
                title: 'Private',
              ),
              historyIndex: 0,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(resolver.callCount, 0);
    expect(await db.select(db.iconCache).get(), isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}

final class _CountingResolver implements FaviconResolver {
  int callCount = 0;

  @override
  Future<FaviconResolveResult> resolve(
    Uri url, {
    required AppRoutingPolicy policy,
  }) async {
    callCount++;
    return FaviconResolveResult.hit(_svg);
  }
}

final class _LetterIcons extends GeckoIconService {
  @override
  Future<IconResult> loadIcon({
    required Uri url,
    List<Resource> resources = const [],
    IconSize size = IconSize.defaultSize,
    bool isPrivate = false,
    bool waitOnNetworkLoad = true,
  }) async => IconResult(
    image: _svg,
    color: null,
    source: IconSource.generator,
    maskable: false,
  );
}

final _svg = Uint8List.fromList(
  utf8.encode(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16"> '
    '<rect width="16" height="16" fill="#ff0000"/></svg>',
  ),
);

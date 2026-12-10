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
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:weblibre/data/database/functions/lexo_rank_functions.dart';
import 'package:weblibre/data/database/functions/url_functions.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/database.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_source.dart';

/// `TabDao.upsertTabTransactional` writes the row of a tab the engine has
/// already created and started: a parent that closed after the caller checked
/// it must not fail that write.
void main() {
  late TabDatabase db;

  setUp(() {
    db = TabDatabase(
      NativeDatabase.memory(
        setup: (database) {
          registerLexorankFunctions(database);
          registerUrlFunctions(database);
        },
      ),
    );
  });

  tearDown(() async {
    await db.close();
  });

  Future<String?> parentOf(String id) async =>
      (await db.tabDao.getTabDataById(id).getSingleOrNull())!.parentId;

  test('a child whose parent closed meanwhile is written without it', () async {
    await db.tabDao.insertTab(
      'parent',
      source: TabSource.manual,
      parentId: const Value(null),
    );

    await db.tabDao.upsertTabTransactional(() async {
      // The parent closes while the engine creates the child.
      await (db.delete(db.tab)..where((tab) => tab.id.equals('parent'))).go();
      return 'child';
    }, parentId: const Value('parent'));

    expect(await parentOf('child'), isNull);
  });

  test('a child whose parent is still open keeps it', () async {
    await db.tabDao.insertTab(
      'parent',
      source: TabSource.manual,
      parentId: const Value(null),
    );

    await db.tabDao.upsertTabTransactional(
      () async => 'child',
      parentId: const Value('parent'),
    );

    expect(await parentOf('child'), 'parent');
  });
}

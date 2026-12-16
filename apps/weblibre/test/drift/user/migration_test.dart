// dart format width=80
// ignore_for_file: unused_local_variable, unused_import
import 'package:drift/drift.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:weblibre/features/user/data/database/database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'generated/schema.dart';

import 'generated/schema_v1.dart' as v1;
import 'generated/schema_v2.dart' as v2;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;

  setUpAll(() {
    verifier = SchemaVerifier(GeneratedHelper());
  });

  test('v12 keeps the old fallbacks of an existing profile', () async {
    final schema = await verifier.schemaAt(11);
    // Written by the user before: left alone.
    schema.rawDatabase.execute(
      'INSERT INTO setting ("key", partition_key, "value") '
      "VALUES ('urlCleanerAutoApply', 'general', 1)",
    );
    // Written as NULL by restoring an untouched nullable field: still the old
    // fallback.
    schema.rawDatabase.execute(
      'INSERT INTO setting ("key", partition_key, "value") '
      "VALUES ('lnaBlocking', 'engine', NULL)",
    );
    final db = UserDatabase(schema.newConnection());
    await verifier.migrateAndValidate(db, 12);

    final rows = {
      for (final row in await db.select(db.setting).get())
        row.key: (
          row.partitionKey,
          row.value?.readAs(DriftSqlType.bool, db.typeMapping),
        ),
    };
    expect(rows['enableLocalAiFeatures'], ('general', true));
    expect(rows['urlCleanerAutoApply'], ('general', true));
    expect(rows['lnaBlocking'], ('engine', false));
    await db.close();
  });

  // #739: the icon cache held private tabs' icons with nothing to tell them
  // apart. A profile from before opens with it empty, and so does an older
  // backup once restored, since restoring brings back its older database
  // file, which is migrated when it is opened. Settings stay.
  for (final fromVersion in [11, 12]) {
    test('v13 empties the icon cache of a v$fromVersion database', () async {
      final schema = await verifier.schemaAt(fromVersion);
      schema.rawDatabase
        ..execute(
          'INSERT INTO icon_cache (origin, icon_data, fetch_date) '
          "VALUES ('https://private.example', x'89504e47', 1700000000)",
        )
        ..execute(
          'INSERT INTO icon_cache (origin, icon_data, fetch_date) '
          "VALUES ('https://other.example', x'89504e47', 1700000001)",
        )
        ..execute(
          'INSERT INTO setting ("key", partition_key, "value") '
          "VALUES ('themeMode', 'general', 'dark')",
        );
      final db = UserDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 13);

      expect(await db.select(db.iconCache).get(), isEmpty);
      final theme = await (db.select(
        db.setting,
      )..where((row) => row.key.equals('themeMode'))).getSingleOrNull();
      expect(theme?.key, 'themeMode');
      await db.close();
    });
  }

  group('simple database migrations', () {
    // These simple tests verify all possible schema updates with a simple (no
    // data) migration. This is a quick way to ensure that written database
    // migrations properly alter the schema.
    const versions = GeneratedHelper.versions;
    for (final (i, fromVersion) in versions.indexed) {
      group('from $fromVersion', () {
        for (final toVersion in versions.skip(i + 1)) {
          test('to $toVersion', () async {
            final schema = await verifier.schemaAt(fromVersion);
            final db = UserDatabase(schema.newConnection());
            await verifier.migrateAndValidate(db, toVersion);
            await db.close();
          });
        }
      });
    }
  });

  // The following template shows how to write tests ensuring your migrations
  // preserve existing data.
  // Testing this can be useful for migrations that change existing columns
  // (e.g. by alterating their type or constraints). Migrations that only add
  // tables or columns typically don't need these advanced tests. For more
  // information, see https://drift.simonbinder.eu/migrations/tests/#verifying-data-integrity
  // TODO: This generated template shows how these tests could be written. Adopt
  // it to your own needs when testing migrations with data integrity.
  test('migration from v1 to v2 does not corrupt data', () async {
    // Add data to insert into the old database, and the expected rows after the
    // migration.
    // TODO: Fill these lists
    final oldSettingData = <v1.SettingData>[];
    final expectedNewSettingData = <v2.SettingData>[];

    final oldIconCacheData = <v1.IconCacheData>[];
    final expectedNewIconCacheData = <v2.IconCacheData>[];

    final oldOnboardingData = <v1.OnboardingData>[];
    final expectedNewOnboardingData = <v2.OnboardingData>[];

    await verifier.testWithDataIntegrity(
      oldVersion: 1,
      newVersion: 2,
      createOld: v1.DatabaseAtV1.new,
      createNew: v2.DatabaseAtV2.new,
      openTestedDatabase: UserDatabase.new,
      createItems: (batch, oldDb) {
        batch.insertAll(oldDb.setting, oldSettingData);
        batch.insertAll(oldDb.iconCache, oldIconCacheData);
        batch.insertAll(oldDb.onboarding, oldOnboardingData);
      },
      validateItems: (newDb) async {
        expect(expectedNewSettingData, await newDb.select(newDb.setting).get());
        expect(
          expectedNewIconCacheData,
          await newDb.select(newDb.iconCache).get(),
        );
        expect(
          expectedNewOnboardingData,
          await newDb.select(newDb.onboarding).get(),
        );
      },
    );
  });
}

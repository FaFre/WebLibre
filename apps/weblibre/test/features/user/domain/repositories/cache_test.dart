import 'dart:convert';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:weblibre/data/database/functions/lexo_rank_functions.dart';
import 'package:weblibre/features/user/data/database/database.dart';
import 'package:weblibre/features/user/data/icon_cache_marker.dart';
import 'package:weblibre/features/user/data/providers.dart';
import 'package:weblibre/features/user/domain/providers.dart';
import 'package:weblibre/features/user/domain/repositories/cache.dart';

/// The favicon cache announces changes so readers can drop their decoded icons.
/// A write that leaves a reader rendering the same thing must stay silent —
/// Gecko re-dispatches a page's favicon on essentially every navigation, and
/// announcing those would evict the decoded icon for the site being browsed.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late UserDatabase db;
  late ProviderContainer container;
  late CacheRepository repository;
  late List<String?> announced;

  final url = Uri.parse('https://example.com/page');

  setUp(() {
    db = UserDatabase(
      NativeDatabase.memory(
        setup: (database) {
          registerLexorankFunctions(database);
        },
      ),
    );
    container = ProviderContainer(
      overrides: [userDatabaseProvider.overrideWith((ref) => db)],
    );
    repository = container.read(cacheRepositoryProvider.notifier);

    announced = [];
    final sub = repository.iconInvalidations.listen(
      (event) => announced.add(event.origin),
    );
    addTearDown(sub.cancel);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  /// Lets the broadcast controller deliver before the assertion reads the log.
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('a first icon is announced', () async {
    await repository.cacheIcon(url, _redIcon);
    await settle();

    expect(announced, [url.origin]);
  });

  test('re-writing the same bytes is not announced', () async {
    await repository.cacheIcon(url, _redIcon);
    await repository.cacheIcon(url, Uint8List.fromList(_redIcon));
    await repository.cacheIcon(url, Uint8List.fromList(_redIcon));
    await settle();

    expect(announced, [url.origin]);
  });

  test('replacing an icon with different bytes is announced', () async {
    await repository.cacheIcon(url, _redIcon);
    await repository.cacheIcon(url, _blueIcon);
    await settle();

    expect(announced, [url.origin, url.origin]);
  });

  test('an identical re-write still refreshes the fetch date', () async {
    await repository.cacheIcon(url, _redIcon);
    await db.customUpdate(
      'UPDATE icon_cache SET fetch_date = ? WHERE origin = ?',
      variables: [
        Variable(DateTime.now().subtract(const Duration(days: 40))),
        Variable(url.origin),
      ],
    );

    await repository.cacheIcon(url, Uint8List.fromList(_redIcon));

    final fetchedAt = await repository.getCachedIconFetchDate(url.origin);
    expect(
      DateTime.now().difference(fetchedAt!),
      lessThan(const Duration(minutes: 1)),
    );
  });

  test(
    'a missing marker over an origin with no icon is not announced',
    () async {
      await repository.cacheMissingIcon(url);
      await settle();

      expect(announced, isEmpty);
      expect(
        isMissingIconMarker(await repository.getCachedIconRaw(url.origin)),
        isTrue,
      );
    },
  );

  // #739: a "no icon" answer that arrives after the page supplied its icon
  // (a slow lookup) must not take it away.
  test('a missing marker never replaces a real icon', () async {
    await repository.cacheIcon(url, _redIcon);
    await repository.cacheMissingIcon(url);
    await settle();

    expect(announced, [url.origin]);
    expect(await repository.getCachedIcon(url.origin), _redIcon);
  });

  test('cacheIconIfAbsent over an existing icon is not announced', () async {
    await repository.cacheIcon(url, _redIcon);
    await repository.cacheIconIfAbsent(url, _blueIcon);
    await settle();

    expect(announced, [url.origin]);
    expect(await repository.getCachedIcon(url.origin), _redIcon);
  });

  test('cacheIconIfAbsent over a missing marker is announced', () async {
    await repository.cacheMissingIcon(url);
    await repository.cacheIconIfAbsent(url, _blueIcon);
    await settle();

    expect(announced, [url.origin]);
    expect(await repository.getCachedIcon(url.origin), _blueIcon);
  });

  test('clearing the cache announces every origin at once', () async {
    await repository.cacheIcon(url, _redIcon);
    await repository.clearCache();
    await settle();

    expect(announced, [url.origin, null]);
  });

  group('range deletion (#739)', () {
    Future<void> cacheAt(String origin, DateTime at) => withClock(
      Clock.fixed(at),
      () => repository.cacheIcon(Uri.parse(origin), _redIcon),
    );

    test('removes only the icons fetched in the range', () async {
      await cacheAt('https://before.example', DateTime(2026, 1, 1));
      await cacheAt('https://start.example', DateTime(2026, 2, 1));
      await cacheAt('https://inside.example', DateTime(2026, 2, 15));
      await cacheAt('https://end.example', DateTime(2026, 3, 1));
      await cacheAt('https://after.example', DateTime(2026, 4, 1));
      await settle();
      announced.clear();

      await repository.deleteIconsFetchedBetween(
        DateTime(2026, 2, 1),
        DateTime(2026, 3, 1),
      );
      await settle();

      final left = {
        for (final row in await db.select(db.iconCache).get()) row.origin,
      };
      expect(left, {'https://before.example', 'https://after.example'});
      // The whole-cache event: lookups in flight store nothing.
      expect(announced, [null]);
    });
  });

  test('forgetting "no icon" answers keeps real icons, silently', () async {
    final missing = Uri.parse('https://missing.example/');
    await repository.cacheIcon(url, _redIcon);
    await repository.cacheMissingIcon(missing);
    await settle();
    announced.clear();

    await repository.deleteMissingIconMarkers();
    await settle();

    expect(await repository.getCachedIconRaw(missing.origin), isNull);
    expect(await repository.getCachedIcon(url.origin), _redIcon);
    expect(announced, isEmpty);
  });

  test('a cleared cache is not a revision of each origin (#739)', () async {
    final revisions = <int?>[];
    final sub = container.listen(
      iconCacheRevisionProvider(url.origin),
      (_, next) => revisions.add(next.value),
    );
    addTearDown(sub.close);

    await repository.cacheIcon(url, _redIcon);
    await settle();
    expect(revisions, hasLength(1));

    // Rows still on screen keep what they show rather than resolve again,
    // which would look the deleted sites up and store them again.
    await repository.clearCache();
    await repository.deleteIconsFetchedBetween(DateTime(2000), DateTime(2100));
    await settle();
    expect(revisions, hasLength(1));
  });

  test(
    'revisions never repeat, so a restarted reader cannot miss one',
    () async {
      final revisions = <int>[];
      final sub = repository.iconInvalidations.listen(
        (event) => revisions.add(event.revision),
      );
      addTearDown(sub.cancel);

      await repository.cacheIcon(url, _redIcon);
      await repository.cacheIcon(url, _blueIcon);
      await repository.clearCache();
      await settle();

      expect(revisions, hasLength(3));
      expect(revisions, orderedEquals([...revisions]..sort()));
      expect(revisions.toSet(), hasLength(3));
    },
  );
}

final _redIcon = Uint8List.fromList(
  utf8.encode(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16">'
    ' <rect width="16" height="16" fill="#ff0000"/></svg>',
  ),
);

final _blueIcon = Uint8List.fromList(
  utf8.encode(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16">'
    ' <circle cx="8" cy="8" r="8" fill="#0000ff"/></svg>',
  ),
);

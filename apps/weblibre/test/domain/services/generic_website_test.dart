import 'dart:async';
import 'dart:ui';

import 'package:clock/clock.dart';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_mozilla_components/src/pigeons/gecko.g.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';
import 'package:weblibre/data/database/functions/lexo_rank_functions.dart';
import 'package:weblibre/domain/services/favicon_resolver.dart';
import 'package:weblibre/domain/services/favicon_transport.dart';
import 'package:weblibre/domain/services/generic_website.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/proxy_settings_replication.dart';
import 'package:weblibre/features/proxy/domain/services/app_routing_policy.dart';
import 'package:weblibre/features/proxy/domain/services/container_routing_snapshot.dart';
import 'package:weblibre/features/proxy/domain/services/routed_http_client.dart';
import 'package:weblibre/features/user/data/database/database.dart';
import 'package:weblibre/features/user/data/icon_cache_marker.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/data/providers.dart';
import 'package:weblibre/features/user/domain/repositories/cache.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late UserDatabase db;
  late ProviderContainer container;
  late FakeFaviconResolver resolver;
  late FakeGeckoIconService geckoIcons;
  late GenericWebsiteService service;
  late CacheRepository cacheRepository;

  setUp(() {
    db = UserDatabase(
      NativeDatabase.memory(
        setup: (database) {
          registerLexorankFunctions(database);
        },
      ),
    );
    resolver = FakeFaviconResolver();
    geckoIcons = FakeGeckoIconService();
    container = ProviderContainer(
      overrides: [
        userDatabaseProvider.overrideWith((ref) => db),
        // Routing is exercised in app_routing_policy_test; here it just needs
        // to resolve without the snapshot pipeline behind it.
        containerRoutingSnapshotProvider.overrideWith(
          (ref) => ContainerRoutingSnapshot(
            proxies: const [],
            relations: const {},
            directScopes: const {},
            siteAssignments: const {},
            strictContexts: const {},
          ),
        ),
        // Icon lookups route as the selected tab does. Overridden so this stays
        // a unit test of the icon cache: resolving the real thing would stand up
        // the tab and engine graph behind the selected tab.
        selectedTabRoutingPolicyProvider.overrideWithValue(
          () async => DirectAppRouting(),
        ),
        // Every choice gets the fake, Off included: a test of Off then proves
        // the service never asks a resolver, whatever the provider returns.
        faviconResolverProvider.overrideWith((ref, lookup) => resolver),
        faviconLookupSettingProvider.overrideWith(
          (ref) => ref.watch(_lookupProvider),
        ),
        geckoIconServiceProvider.overrideWithValue(geckoIcons),
      ],
    );
    service = container.read(genericWebsiteServiceProvider.notifier);
    cacheRepository = container.read(cacheRepositoryProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  /// Sets the choice and lets the service react to it.
  Future<void> setLookup(FaviconLookup? value) async {
    container.read(_lookupProvider.notifier).set(value);
    container.read(faviconLookupSettingProvider);
    await pumpEventQueue();
  }

  test('returns cached icons without hitting the resolver', () async {
    final url = Uri.parse('https://cached.example/article');
    await cacheRepository.cacheIcon(url, _cachedSvgBytes);

    final icon = await service.getUrlIcon([url]);

    expect(icon, isNotNull);
    expect(icon!.source, IconSource.disk);
    expect(resolver.callCount, 0);
    expect(geckoIcons.callCount, 0);
  });

  group('off', () {
    test('sends no request and draws a placeholder', () async {
      await setLookup(FaviconLookup.off);
      final url = Uri.parse('https://nothing.example/');

      final icon = await service.getUrlIcon([url]);

      expect(icon?.source, IconSource.generator);
      expect(resolver.callCount, 0);
      expect(await cacheRepository.getCachedIconRaw(url.origin), isNull);
    });

    test('does not retry an expired "no icon" answer either', () async {
      final url = Uri.parse('https://expired.example/');
      await withClock(
        Clock.fixed(DateTime.now().subtract(const Duration(days: 8))),
        () => cacheRepository.cacheMissingIcon(url),
      );
      await setLookup(FaviconLookup.off);

      await service.getUrlIcon([url]);

      expect(resolver.callCount, 0);
    });

    test('settings that have not loaded yet ask no one', () async {
      await setLookup(null);

      await service.getUrlIcon([Uri.parse('https://early.example/')]);

      expect(resolver.callCount, 0);
    });

    test('cacheOnly asks no one, whatever the setting', () async {
      await service.getUrlIcon([
        Uri.parse('https://menu.example/'),
      ], cacheOnly: true);

      expect(resolver.callCount, 0);
    });
  });

  group('from the website (#739, step 4)', () {
    test('asks the site only for lists that allow it', () async {
      await setLookup(FaviconLookup.website);
      final url = Uri.parse('https://saved.example/');

      // Feeds, suggestions, search engines: no flag, no request.
      await service.getUrlIcon([url]);
      expect(resolver.callCount, 0);

      // Bookmarks, history, recently closed tabs.
      await service.getUrlIcon([url], allowSiteLookup: true);
      expect(resolver.callCount, 1);
    });

    test('the flag changes nothing for DuckDuckGo', () async {
      await service.getUrlIcon([Uri.parse('https://any.example/')]);
      expect(resolver.callCount, 1);
    });
  });

  test('caches misses and skips retries until the miss expires', () async {
    final url = Uri.parse('https://missing.example/');
    resolver.enqueue(const FaviconResolveResult.missing());

    final first = await service.getUrlIcon([url]);
    final second = await service.getUrlIcon([url]);

    expect(first?.source, IconSource.generator);
    expect(second?.source, IconSource.generator);
    expect(resolver.callCount, 1);
    expect(
      isMissingIconMarker(await cacheRepository.getCachedIconRaw(url.origin)),
      isTrue,
    );

    // Seven days on, the origin is asked again.
    resolver.enqueue(FaviconResolveResult.hit(_updatedSvgBytes));
    final later = await withClock(
      Clock.fixed(DateTime.now().add(const Duration(days: 8))),
      () => service.getUrlIcon([url]),
    );
    expect(later?.source, IconSource.disk, reason: 'stored, then read back');
    expect(resolver.callCount, 2);
  });

  test('after an error the origin waits five minutes', () async {
    final url = Uri.parse('https://flaky.example/');
    final start = DateTime(2026, 12, 15, 12);
    resolver
      ..enqueue(const FaviconResolveResult.error())
      ..enqueue(FaviconResolveResult.hit(_updatedSvgBytes));

    await withClock(Clock.fixed(start), () async {
      expect((await service.getUrlIcon([url]))?.source, IconSource.generator);
      expect((await service.getUrlIcon([url]))?.source, IconSource.generator);
    });
    expect(resolver.callCount, 1, reason: 'one request during the wait');
    expect(await cacheRepository.getCachedIconRaw(url.origin), isNull);

    final recovered = await withClock(
      Clock.fixed(start.add(const Duration(minutes: 5, seconds: 1))),
      () => service.getUrlIcon([url]),
    );
    expect(recovered?.source, IconSource.disk);
    expect(resolver.callCount, 2);
  });

  test('a blocked route does not start the wait', () async {
    final url = Uri.parse('https://blocked.example/');
    resolver
      ..enqueue(const FaviconResolveResult.blocked())
      ..enqueue(FaviconResolveResult.hit(_updatedSvgBytes));

    await service.getUrlIcon([url]);
    final second = await service.getUrlIcon([url]);

    expect(second?.source, IconSource.disk);
    expect(resolver.callCount, 2);
  });

  test('forgetting the answers asks the origins again', () async {
    final missing = Uri.parse('https://missing.example/');
    final failing = Uri.parse('https://failing.example/');
    final real = Uri.parse('https://real.example/');
    await cacheRepository.cacheIcon(real, _cachedSvgBytes);
    resolver
      ..enqueue(const FaviconResolveResult.missing())
      ..enqueue(const FaviconResolveResult.error());
    await service.getUrlIcon([missing]);
    await service.getUrlIcon([failing]);
    await service.getUrlIcon([missing]);
    await service.getUrlIcon([failing]);
    expect(resolver.callCount, 2, reason: 'the marker and the wait hold');

    await service.forgetLookupAnswers();

    expect(await cacheRepository.getCachedIconRaw(missing.origin), isNull);
    expect(
      await cacheRepository.getCachedIcon(real.origin),
      isNotNull,
      reason: 'real icons stay',
    );
    await service.getUrlIcon([missing]);
    await service.getUrlIcon([failing]);
    expect(resolver.callCount, 4);
  });

  test('skips hosts only the local network knows', () async {
    final urls = [
      Uri.parse('http://localhost:8080/'),
      Uri.parse('https://hiddenservice.onion/'),
      Uri.parse('https://127.0.0.1/'),
      Uri.parse('https://192.168.0.10/'),
      Uri.parse('http://router/'),
      Uri.parse('https://router./'),
      Uri.parse('https://nas.lan/'),
      Uri.parse('https://printer.local/'),
      Uri.parse('https://jira.internal/'),
      Uri.parse('https://box.home/'),
      Uri.parse('https://box.home.arpa/'),
      Uri.parse('https://wiki.corp/'),
      Uri.parse('https://site.test/'),
      Uri.parse('https://site.invalid/'),
      Uri.parse('https://site.i2p/'),
    ];

    for (final url in urls) {
      final icon = await service.getUrlIcon([url]);
      expect(icon?.source, IconSource.generator, reason: '$url');
    }

    expect(resolver.callCount, 0);
  });

  test('a URL without a host shows the placeholder, not a throw', () async {
    expect(await service.getUrlIcon([Uri.parse('https:///x')]), isNull);
    expect(resolver.callCount, 0);
  });

  test('a stored real icon is never looked up again, however old', () async {
    final url = Uri.parse('https://stale.example/');
    await withClock(
      Clock.fixed(DateTime.now().subtract(const Duration(days: 400))),
      () => cacheRepository.cacheIcon(url, _cachedSvgBytes),
    );

    final icon = await service.getUrlIcon([url]);

    expect(icon?.source, IconSource.disk);
    expect(resolver.callCount, 0);
  });

  test('a lookup does not replace an icon stored while it ran', () async {
    final url = Uri.parse('https://race.example/');
    final answer = Completer<FaviconResolveResult>();
    resolver.enqueueFuture(answer.future);

    final lookup = service.getUrlIcon([url]);
    await pumpEventQueue();
    // The page's own icon arrives meanwhile.
    await cacheRepository.cacheIcon(url, _cachedSvgBytes);
    answer.complete(FaviconResolveResult.hit(_updatedSvgBytes));
    await lookup;

    expect(
      listEquals(
        await cacheRepository.getCachedIcon(url.origin),
        _cachedSvgBytes,
      ),
      isTrue,
    );
  });

  test('"no icon" does not replace an icon stored while it ran', () async {
    final url = Uri.parse('https://race-missing.example/');
    final answer = Completer<FaviconResolveResult>();
    resolver.enqueueFuture(answer.future);

    final lookup = service.getUrlIcon([url]);
    await pumpEventQueue();
    await cacheRepository.cacheIcon(url, _cachedSvgBytes);
    answer.complete(const FaviconResolveResult.missing());
    await lookup;

    expect(
      listEquals(
        await cacheRepository.getCachedIcon(url.origin),
        _cachedSvgBytes,
      ),
      isTrue,
    );
  });

  test('a lookup running while the cache is cleared stores nothing', () async {
    final hitUrl = Uri.parse('https://cleared.example/');
    final missUrl = Uri.parse('https://cleared-missing.example/');
    final hit = Completer<FaviconResolveResult>();
    final miss = Completer<FaviconResolveResult>();
    resolver
      ..enqueueFuture(hit.future)
      ..enqueueFuture(miss.future);

    final first = service.getUrlIcon([hitUrl]);
    await pumpEventQueue();
    final second = service.getUrlIcon([missUrl]);
    await pumpEventQueue();
    await cacheRepository.clearCache();
    await pumpEventQueue();
    hit.complete(FaviconResolveResult.hit(_updatedSvgBytes));
    miss.complete(const FaviconResolveResult.missing());
    await Future.wait([first, second]);

    expect(await db.select(db.iconCache).get(), isEmpty);
    expect(await cacheRepository.getCachedIconRaw(hitUrl.origin), isNull);
    expect(await cacheRepository.getCachedIconRaw(missUrl.origin), isNull);
  });

  test('a range deletion also discards lookups in flight', () async {
    final url = Uri.parse('https://range.example/');
    final answer = Completer<FaviconResolveResult>();
    resolver.enqueueFuture(answer.future);

    final lookup = service.getUrlIcon([url]);
    await pumpEventQueue();
    await cacheRepository.deleteIconsFetchedBetween(
      DateTime(2000),
      DateTime(2001),
    );
    await pumpEventQueue();
    answer.complete(FaviconResolveResult.hit(_updatedSvgBytes));
    await lookup;

    expect(await cacheRepository.getCachedIconRaw(url.origin), isNull);
  });

  test('an answer that is no image is not stored', () async {
    final url = Uri.parse('https://garbage.example/');
    resolver.enqueue(
      FaviconResolveResult.hit(Uint8List.fromList(List.filled(64, 7))),
    );

    final icon = await service.getUrlIcon([url]);

    expect(icon?.source, IconSource.generator);
    expect(await cacheRepository.getCachedIconRaw(url.origin), isNull);
  });

  group('primeCachedIcon', () {
    test('stores an icon that decodes', () async {
      final url = Uri.parse('https://primed.example/');
      await service.primeCachedIcon(url, _cachedSvgBytes);
      expect(await cacheRepository.getCachedIcon(url.origin), isNotNull);
    });

    test('drops bytes that do not decode', () async {
      final url = Uri.parse('https://primed-garbage.example/');
      await service.primeCachedIcon(url, Uint8List.fromList([1, 2, 3, 4]));
      expect(await cacheRepository.getCachedIconRaw(url.origin), isNull);
    });

    test('drops an icon over 1 MB', () async {
      final url = Uri.parse('https://primed-huge.example/');
      // A valid SVG, padded past the limit with a comment.
      final huge = Uint8List.fromList([
        ..._cachedSvgBytes,
        ...'<!--${'x' * maxFaviconBytes}-->'.codeUnits,
      ]);
      await service.primeCachedIcon(url, huge);
      expect(await cacheRepository.getCachedIconRaw(url.origin), isNull);
    });
  });
}

/// The lookup choice the test sets; null while "settings" have not loaded.
final _lookupProvider = NotifierProvider<_Lookup, FaviconLookup?>(_Lookup.new);

class _Lookup extends Notifier<FaviconLookup?> {
  @override
  FaviconLookup? build() => FaviconLookup.duckDuckGo;

  // ignore: use_setters_to_change_properties
  void set(FaviconLookup? value) => state = value;
}

final class FakeFaviconResolver implements FaviconResolver {
  int callCount = 0;
  final List<Future<FaviconResolveResult>> _results = [];

  void enqueue(FaviconResolveResult result) {
    _results.add(Future.value(result));
  }

  void enqueueFuture(Future<FaviconResolveResult> result) {
    _results.add(result);
  }

  @override
  Future<FaviconResolveResult> resolve(
    Uri url, {
    required AppRoutingPolicy policy,
  }) async {
    callCount += 1;
    if (_results.isEmpty) {
      return const FaviconResolveResult.error();
    }
    return await _results.removeAt(0);
  }
}

final class FakeGeckoIconService extends GeckoIconService {
  int callCount = 0;

  @override
  Future<IconResult> loadIcon({
    required Uri url,
    List<Resource> resources = const [],
    IconSize size = IconSize.defaultSize,
    bool isPrivate = false,
    bool waitOnNetworkLoad = true,
  }) async {
    callCount += 1;
    return _generatorResult;
  }
}

final _generatorResult = IconResult(
  image: _generatedSvgBytes,
  color: const Color(0xFF5B8DEF).toARGB32(),
  source: IconSource.generator,
  maskable: false,
);

final _cachedSvgBytes = Uint8List.fromList(
  '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16">
<rect width="16" height="16" fill="#ff0000"/>
</svg>'''
      .codeUnits,
);

final _updatedSvgBytes = Uint8List.fromList(
  '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16">
<circle cx="8" cy="8" r="8" fill="#0000ff"/>
</svg>'''
      .codeUnits,
);

final _generatedSvgBytes = Uint8List.fromList(
  '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16">
<rect width="16" height="16" rx="3" fill="#5B8DEF"/>
<text x="8" y="11" text-anchor="middle" font-size="8" fill="#fff">W</text>
</svg>'''
      .codeUnits,
);

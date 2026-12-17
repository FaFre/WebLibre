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
import 'dart:io';
import 'dart:ui';

import 'package:clock/clock.dart';
import 'package:exceptions/exceptions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:http/io_client.dart';
import 'package:riverpod/riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:weblibre/core/http_error_handler.dart';
import 'package:weblibre/data/models/web_page_info.dart';
import 'package:weblibre/domain/services/favicon_resolver.dart';
import 'package:weblibre/domain/services/favicon_transport.dart';
import 'package:weblibre/extensions/http_encoding.dart';
import 'package:weblibre/extensions/uri.dart';
import 'package:weblibre/features/geckoview/domain/entities/browser_icon.dart';
import 'package:weblibre/features/proxy/domain/services/app_routing_policy.dart';
import 'package:weblibre/features/proxy/domain/services/container_routing_snapshot.dart';
import 'package:weblibre/features/proxy/domain/services/routed_http_client.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/cache.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/features/web_feed/utils/feed_finder.dart';
import 'package:weblibre/utils/lru_cache.dart';

part 'generic_website.g.dart';

/// How lookups leave the device: through Gecko, for Secure DNS, when that is
/// their route, and through Dart's client otherwise ([RoutedFaviconTransport]).
@Riverpod(keepAlive: true)
FaviconTransport faviconTransport(Ref ref) => RoutedFaviconTransport(
  privatePolicy: () => resolveAppRoutingPolicy(ref, privateContextId),
  generalPolicy: () => resolveAppRoutingPolicy(ref, generalContextId),
);

/// The resolver [lookup] asks, or null for [FaviconLookup.off], which asks
/// no one.
@Riverpod(keepAlive: true)
FaviconResolver? faviconResolver(Ref ref, FaviconLookup lookup) =>
    switch (lookup) {
      FaviconLookup.off => null,
      FaviconLookup.duckDuckGo => DdgFaviconResolver(
        ref.watch(faviconTransportProvider),
      ),
      FaviconLookup.website => WebsiteFaviconResolver(
        ref.watch(faviconTransportProvider),
        siteOf: GeckoPublicSuffixListApi().getPublicSuffixPlusOne,
      ),
    };

/// The favicon lookup choice once the settings have loaded; null before, when
/// no lookup runs whatever the stored choice is.
@Riverpod(keepAlive: true)
FaviconLookup? faviconLookupSetting(Ref ref) {
  final loaded = ref.watch(
    generalSettingsRepositoryProvider.select((value) => value.hasValue),
  );
  final lookup = ref.watch(
    generalSettingsWithDefaultsProvider.select((value) => value.faviconLookup),
  );
  return loaded ? lookup : null;
}

@Riverpod(keepAlive: true)
GeckoIconService geckoIconService(Ref ref) => GeckoIconService();

/// Host suffixes no public resolver can know, so a lookup would only tell it
/// the name of a private network.
const _privateHostSuffixes = [
  '.local',
  '.internal',
  '.lan',
  '.home',
  '.home.arpa',
  '.corp',
  '.test',
  '.invalid',
  '.i2p',
  '.onion',
];

@Riverpod(keepAlive: true)
class GenericWebsiteService extends _$GenericWebsiteService {
  late CacheRepository _cacheRepository;
  late GeckoIconService _iconsService;
  late final LRUCache<String, BrowserIcon> _browserIconCache;
  final _inFlightIconFetches = <String, Future<BrowserIcon?>>{};

  GenericWebsiteService() : _browserIconCache = LRUCache(50);

  /// How long an origin whose lookup failed is not asked again.
  static const _errorBackoff = Duration(minutes: 5);

  /// Deadlines held by [_lookupNotBefore] before it is pruned.
  static const _maxLookupWaits = 512;

  /// After a failed lookup, the earliest time each origin may be asked again.
  ///
  /// Without it every build of a row would ask again, each waiting for the
  /// resolver's timeout. In memory only: a restart may ask once more.
  final _lookupNotBefore = <String, DateTime>{};

  /// How often the whole cache was cleared (a history deletion, the Clear
  /// button). A lookup stores its answer only if this did not change while it
  /// ran, so a lookup that outlives a clear cannot put back what it deleted.
  var _cacheClears = 0;

  static const _missingIconStaleTtl = Duration(days: 7);

  @override
  void build() {
    _cacheRepository = ref.watch(cacheRepositoryProvider.notifier);
    _iconsService = ref.watch(geckoIconServiceProvider);

    // The decoded-icon cache is keyed by origin with no notion of the row it
    // came from, so it has to be dropped when that row is rewritten — otherwise
    // a newly fetched favicon would sit behind the old decode until the entry
    // happened to be evicted.
    //
    // The write paths below populate `_browserIconCache` *after* awaiting the
    // repository write, and that ordering is what keeps them from being undone
    // by their own invalidation: the announcement is delivered on a microtask
    // queued before the awaiting continuation resumes, so the eviction lands
    // first and the fresh decode survives it. Priming the cache before the
    // write would silently invert that.
    final sub = _cacheRepository.iconInvalidations.listen((event) {
      final origin = event.origin;
      if (origin == null) {
        _cacheClears++;
        _browserIconCache.clear();
      } else {
        _browserIconCache.remove(origin);
      }
    });

    ref.onDispose(sub.cancel);
  }

  /// Forgets every "no icon" answer and every wait after an error, for a new
  /// favicon lookup choice: another provider gives other answers (#739).
  ///
  /// Called where the choice is changed rather than by watching the setting,
  /// so that showing an icon never starts the settings stream.
  Future<void> forgetLookupAnswers() async {
    _lookupNotBefore.clear();
    await _cacheRepository.deleteMissingIconMarkers();
  }

  /// An http(s) URL with a host: the only kind with an origin to look up.
  /// `Uri.origin` throws for anything else (`https:///x`).
  static bool _isHttpUrl(Uri url) => url.isHttpOrHttps && url.host.isNotEmpty;

  /// Whether a public resolver may be asked about [url]'s host: never a name
  /// only the local network knows (an address, a single label, a private
  /// suffix).
  static bool _isResolverEligible(Uri url) {
    if (!_isHttpUrl(url) || url.isLocalhost) {
      return false;
    }

    var host = url.host.toLowerCase();
    if (host.endsWith('.')) {
      host = host.substring(0, host.length - 1);
    }
    if (!host.contains('.')) {
      return false;
    }
    if (_privateHostSuffixes.any(host.endsWith)) {
      return false;
    }

    return InternetAddress.tryParse(host) == null;
  }

  Future<Result<WebPageInfo>> fetchPageInfo({
    required Uri url,
    required AppRoutingPolicy policy,
  }) {
    return Result.fromAsync(() async {
      final result = await compute((args) async {
        final [String urlString, AppRoutingPolicy policy] = args;

        final httpClient = HttpClient();
        // Throws for a blocked policy, which surfaces as a failed Result rather
        // than as an unproxied request to the page being inspected.
        applyRoutingPolicy(httpClient, policy);

        final client = IOClient(httpClient);
        try {
          final baseUri = Uri.parse(urlString);
          final response = await client
              .get(baseUri)
              .timeout(const Duration(seconds: 15));

          final document = html_parser.parse(response.bodyUnicodeFallback);

          final title = document.querySelector('title')?.text;
          final feeds = await FeedFinder(
            url: baseUri,
            document: document,
          ).parse();

          return {
            'title': title,
            'feeds': feeds.map((uri) => uri.toString()).toList(),
          };
        } finally {
          client.close();
        }
      }, <dynamic>[url.toString(), policy]);

      return WebPageInfo(
        url: url,
        title: (result['title'] as String?)?.trim(),
        feeds: Set.from(
          (result['feeds']! as List<String>).map((url) => Uri.tryParse(url)),
        ),
      );
    }, exceptionHandler: handleHttpError);
  }

  Future<BrowserIcon?> getCachedIcon(Uri url) async {
    if (_isHttpUrl(url)) {
      final cachedBrowserIcon = _browserIconCache.get(url.origin);
      if (cachedBrowserIcon?.source == IconSource.generator) {
        _browserIconCache.remove(url.origin);
      } else if (cachedBrowserIcon?.image.value != null) {
        return cachedBrowserIcon;
      } else if (cachedBrowserIcon != null) {
        _browserIconCache.remove(url.origin);
      }

      final cachedIcon = await _cacheRepository.getCachedIcon(url.origin);
      if (cachedIcon != null) {
        final decoded = await BrowserIcon.fromBytes(
          cachedIcon,
          dominantColor: null,
          source: IconSource.disk,
        );
        if (decoded != null) {
          return _browserIconCache.set(url.origin, decoded);
        }
      }
    }

    return null;
  }

  Future<BrowserIcon?> _lookUpIcon(Uri url, FaviconResolver resolver) {
    final origin = url.origin;
    final existing = _inFlightIconFetches[origin];
    if (existing != null) {
      return existing;
    }

    late final Future<BrowserIcon?> inFlight;
    inFlight = _fetchAndCacheIcon(url, resolver).whenComplete(() {
      if (identical(_inFlightIconFetches[origin], inFlight)) {
        _inFlightIconFetches.remove(origin)?.ignore();
      }
    });

    _inFlightIconFetches[origin] = inFlight;
    return inFlight;
  }

  /// Stores [bytes] as [url]'s icon unless it already has one, and only when
  /// they are an image of at most [maxFaviconBytes]: a stored icon that cannot
  /// be decoded would keep a good one out.
  Future<void> primeCachedIcon(Uri url, Uint8List bytes) async {
    if (!_isHttpUrl(url) || bytes.isEmpty || bytes.length > maxFaviconBytes) {
      return;
    }

    final decoded = await BrowserIcon.fromBytes(
      bytes,
      dominantColor: null,
      source: IconSource.download,
    );
    if (decoded == null) return;

    await _cacheRepository.cacheIconIfAbsent(url, bytes);
  }

  /// The icon for the first of [urlList] that has one: stored, or looked up
  /// as the favicon lookup setting allows.
  ///
  /// [cacheOnly] looks nothing up. [allowSiteLookup] lets "From the website"
  /// contact the site; without it that choice asks no one, so a list whose
  /// hosts a third party chose (feeds, suggestions, search engines) never
  /// makes the app contact them (#739).
  Future<BrowserIcon?> getUrlIcon(
    List<Uri> urlList, {
    bool cacheOnly = false,
    bool allowSiteLookup = false,
  }) async {
    final eligibleUrls = urlList.where(_isHttpUrl).toList();
    if (eligibleUrls.isEmpty) {
      return null;
    }

    for (final url in eligibleUrls) {
      final cachedIcon = await getCachedIcon(url);
      if (cachedIcon != null) {
        return cachedIcon;
      }
    }

    // Read now rather than at build: a change applies to the next lookup, and
    // settings that have not loaded yet ask no one.
    final lookup = cacheOnly
        ? FaviconLookup.off
        : ref.read(faviconLookupSettingProvider) ?? FaviconLookup.off;
    final resolver = switch (lookup) {
      FaviconLookup.off => null,
      FaviconLookup.website when !allowSiteLookup => null,
      _ => ref.read(faviconResolverProvider(lookup)),
    };

    if (resolver != null) {
      for (final url in eligibleUrls) {
        if (!_isResolverEligible(url) || _isWaitingAfterError(url.origin)) {
          continue;
        }

        if (await _hasFreshMissingIcon(url)) {
          continue;
        }

        if (!ref.mounted) break;
        final resolved = await _lookUpIcon(url, resolver);
        if (resolved != null) {
          return resolved;
        }
      }
    }

    return await _generateIcon(eligibleUrls.first);
  }

  bool _isWaitingAfterError(String origin) {
    final notBefore = _lookupNotBefore[origin];
    if (notBefore == null) return false;
    if (clock.now().isBefore(notBefore)) return true;

    _lookupNotBefore.remove(origin);
    return false;
  }

  void _waitAfterError(String origin) {
    if (_lookupNotBefore.length >= _maxLookupWaits &&
        !_lookupNotBefore.containsKey(origin)) {
      // Bounded rather than precise: drop the waits that have passed, and
      // start over if that frees nothing. Forgetting costs one more request.
      final now = clock.now();
      _lookupNotBefore.removeWhere((_, at) => !now.isBefore(at));

      if (_lookupNotBefore.length >= _maxLookupWaits) {
        _lookupNotBefore.clear();
      }
    }

    _lookupNotBefore[origin] = clock.now().add(_errorBackoff);
  }

  Future<BrowserIcon?> _fetchAndCacheIcon(
    Uri url,
    FaviconResolver resolver,
  ) async {
    final clearsAtStart = _cacheClears;

    // The lookup tells the resolver which host is being displayed, so it has to
    // travel the route of the tab that is displaying it. Falling back to the
    // general container would hand that host to a third party over a direct
    // connection while the user browses in a proxied one.
    //
    // This applies to every icon, including those requested by surfaces with no
    // tab behind them (bookmarks, settings, history). That is deliberate rather
    // than overreach: the icon cache is global and keyed by origin, so whichever
    // surface asks first decides the route for all of them, and a contextless
    // request routed direct would leak the host just as surely. The cost is
    // bounded — a blocked lookup yields a generated placeholder and is neither
    // negatively cached nor waited on, so it is asked again once the route
    // works.
    final result = await resolver.resolve(
      url,
      policy: await ref.read(selectedTabRoutingPolicyProvider)(),
    );

    // A clear while the lookup ran deleted what it would store: storing it now
    // would put the site back.
    bool mayStore() => ref.mounted && _cacheClears == clearsAtStart;

    switch (result.status) {
      case FaviconResolveStatus.hit:
        final bytes = result.bytes!;
        final decoded = await BrowserIcon.fromBytes(
          bytes,
          dominantColor: null,
          source: IconSource.download,
        );
        if (decoded == null) {
          // Not an image: no better than a failed request.
          _waitAfterError(url.origin);
          return null;
        }

        if (!mayStore()) return decoded;

        // Never over an icon stored meanwhile (the page's own, loaded while
        // the lookup ran): show whatever is stored now.
        await _cacheRepository.cacheIconIfAbsent(url, bytes);
        return await getCachedIcon(url) ?? decoded;
      case FaviconResolveStatus.missing:
        if (mayStore()) {
          await _cacheRepository.cacheMissingIcon(url);
        }
        return null;
      case FaviconResolveStatus.error:
        _waitAfterError(url.origin);
        return null;
      case FaviconResolveStatus.blocked:
        return null;
    }
  }

  Future<bool> _hasFreshMissingIcon(Uri url) async {
    final rawIcon = await _cacheRepository.getCachedIconRaw(url.origin);
    if (!_cacheRepository.isMissingIconBytes(rawIcon)) {
      return false;
    }

    final fetchedAt = await _cacheRepository.getCachedIconFetchDate(url.origin);
    if (fetchedAt == null) {
      return false;
    }

    return clock.now().difference(fetchedAt) < _missingIconStaleTtl;
  }

  /// A placeholder drawn from [url]'s name. Native draws it and stores
  /// nothing, so it can never refill the cache behind a clear.
  Future<BrowserIcon?> _generateIcon(Uri url) async {
    final result = await _iconsService.loadIcon(
      url: url,
      waitOnNetworkLoad: false,
    );

    return await BrowserIcon.fromBytes(
      result.image,
      dominantColor: result.color == null ? null : Color(result.color!),
      source: result.source,
    );
  }
}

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
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_mozilla_components/src/pigeons/gecko.g.dart'
    show GeckoFetchApi, GeckoFetchRequest, GeckoHeader;
import 'package:flutter_test/flutter_test.dart';
import 'package:weblibre/domain/services/favicon_transport.dart';
import 'package:weblibre/features/proxy/domain/services/app_routing_policy.dart';

/// #739, step 3: a lookup goes through Gecko, and so uses Secure DNS, only
/// when that is the route it has to take.
void main() {
  late HttpServer server;
  late List<String> served;
  late _RecordingGeckoFetch gecko;

  setUp(() async {
    served = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      served.add(request.uri.path);
      if (request.uri.path == '/huge') {
        request.response.add(Uint8List(maxFaviconBytes + 1));
      } else if (request.uri.path == '/moved') {
        request.response
          ..statusCode = 301
          ..headers.set('location', '/icon');
      } else {
        request.response.add([1, 2, 3]);
      }
      await request.response.close();
    });
    gecko = _RecordingGeckoFetch();
  });

  tearDown(() => server.close(force: true));

  Uri local(String path) => Uri.parse('http://127.0.0.1:${server.port}$path');

  FaviconTransport transport(AppRoutingPolicy general) =>
      RoutedFaviconTransport(
        generalPolicy: () async => general,
        gecko: GeckoFetchService(api: gecko),
      );

  test(
    'both routes direct: Gecko, private, without cookies or referrer',
    () async {
      final response = await transport(
        DirectAppRouting(),
      ).get(local('/icon'), policy: DirectAppRouting());

      expect(response.statusCode, 200);
      expect(served, isEmpty, reason: 'not the Dart client');
      final request = gecko.requests.single;
      expect(request.private, isTrue);
      expect(request.cookiePolicy, GeckoFetchCookiePolicy.omit);
      expect(request.referrerUrl, isNull);
      expect(request.maxBodyBytes, maxFaviconBytes);
      expect(request.redirect, GeckoFetchRedircet.follow);
    },
  );

  test(
    'a direct tab with a proxied general route stays on Dart, direct',
    () async {
      final response = await transport(
        ProxiedAppRouting(host: '127.0.0.1', port: 1),
      ).get(local('/icon'), policy: DirectAppRouting());

      expect(response.statusCode, 200);
      expect(response.bytes, [1, 2, 3]);
      expect(served, ['/icon']);
      expect(gecko.requests, isEmpty);
    },
  );

  test('a proxied tab goes through Dart and its proxy, never Gecko', () async {
    // No SOCKS server listens on port 1: the request fails, and reaches
    // neither the site directly nor Gecko.
    await expectLater(
      transport(DirectAppRouting()).get(
        local('/icon'),
        policy: ProxiedAppRouting(host: '127.0.0.1', port: 1),
      ),
      throwsA(anything),
    );

    expect(served, isEmpty);
    expect(gecko.requests, isEmpty);
  });

  test('a blocked route sends nothing', () async {
    await expectLater(
      transport(
        DirectAppRouting(),
      ).get(local('/icon'), policy: BlockedAppRouting('test')),
      throwsA(isA<AppRoutingBlockedException>()),
    );

    expect(served, isEmpty);
    expect(gecko.requests, isEmpty);
  });

  test('the Dart client refuses a body over 1 MB', () async {
    await expectLater(
      transport(
        ProxiedAppRouting(host: '127.0.0.1', port: 1),
      ).get(local('/huge'), policy: DirectAppRouting()),
      throwsA(isA<FaviconTooLargeException>()),
    );
  });

  test('without following redirects, a redirect comes back as it is', () async {
    final dart = await transport(
      ProxiedAppRouting(host: '127.0.0.1', port: 1),
    ).get(local('/moved'), policy: DirectAppRouting(), followRedirects: false);
    expect(dart.isRedirect, isTrue);
    expect(dart.location, '/icon');
    expect(served, ['/moved']);

    gecko.response = GeckoFetchResponse(
      url: 'https://site.example/favicon.ico',
      status: 301,
      headers: [
        GeckoHeader(key: 'Location', value: 'https://www.site.example/'),
      ],
      body: Uint8List(0),
    );
    final viaGecko = await transport(DirectAppRouting()).get(
      Uri.parse('https://site.example/favicon.ico'),
      policy: DirectAppRouting(),
      followRedirects: false,
    );
    expect(gecko.requests.single.redirect, GeckoFetchRedircet.manual);
    expect(viaGecko.isRedirect, isTrue);
    expect(viaGecko.location, 'https://www.site.example/');
  });
}

final class _RecordingGeckoFetch extends GeckoFetchApi {
  final requests = <GeckoFetchRequest>[];

  GeckoFetchResponse? response;

  @override
  Future<GeckoFetchResponse> fetch(GeckoFetchRequest request) async {
    requests.add(request);
    return response ??
        GeckoFetchResponse(
          url: request.url,
          status: 200,
          headers: [],
          body: Uint8List.fromList([9]),
        );
  }
}

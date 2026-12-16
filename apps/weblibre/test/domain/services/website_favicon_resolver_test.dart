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
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:weblibre/domain/services/favicon_resolver.dart';
import 'package:weblibre/domain/services/favicon_transport.dart';
import 'package:weblibre/features/proxy/domain/services/app_routing_policy.dart';

/// #739, step 4: "From the website" asks the site for its /favicon.ico,
/// follows redirects only within the site, and maps answers to hit, missing
/// and error.
void main() {
  final image = Uint8List.fromList([1, 2, 3]);
  final notImage = Uint8List.fromList([4, 5, 6]);

  late _ScriptedTransport transport;

  WebsiteFaviconResolver resolver() => WebsiteFaviconResolver(
    transport,
    // Enough of the public suffix list for these hosts.
    siteOf: (host) async =>
        host.split('.').reversed.take(2).toList().reversed.join('.'),
    isImage: (bytes) async => bytes.first == 1,
  );

  Future<FaviconResolveResult> resolve(String url) =>
      resolver().resolve(Uri.parse(url), policy: DirectAppRouting());

  setUp(() => transport = _ScriptedTransport());

  test('asks https://<host>/favicon.ico, also for an http site', () async {
    transport.answers['https://site.example/favicon.ico'] = FaviconHttpResponse(
      statusCode: 200,
      bytes: image,
    );

    final result = await resolve('http://site.example:8080/some/page?q=1');

    expect(result.status, FaviconResolveStatus.hit);
    expect(transport.asked, ['https://site.example/favicon.ico']);
    expect(transport.followed, [false]);
  });

  test('maps hit, missing and error', () async {
    Future<FaviconResolveStatus> answer(FaviconHttpResponse response) async {
      transport = _ScriptedTransport()
        ..answers['https://site.example/favicon.ico'] = response;
      return (await resolve('https://site.example/')).status;
    }

    expect(
      await answer(FaviconHttpResponse(statusCode: 200, bytes: image)),
      FaviconResolveStatus.hit,
    );
    expect(
      await answer(FaviconHttpResponse(statusCode: 200, bytes: notImage)),
      FaviconResolveStatus.missing,
    );
    expect(
      await answer(FaviconHttpResponse(statusCode: 200, bytes: Uint8List(0))),
      FaviconResolveStatus.missing,
    );
    expect(
      await answer(FaviconHttpResponse(statusCode: 404, bytes: Uint8List(0))),
      FaviconResolveStatus.missing,
    );
    expect(
      await answer(FaviconHttpResponse(statusCode: 410, bytes: Uint8List(0))),
      FaviconResolveStatus.missing,
    );
    expect(
      await answer(FaviconHttpResponse(statusCode: 500, bytes: Uint8List(0))),
      FaviconResolveStatus.error,
    );
    expect(
      await answer(FaviconHttpResponse(statusCode: 403, bytes: Uint8List(0))),
      FaviconResolveStatus.error,
    );
  });

  test('a redirect to www of the same site is followed', () async {
    transport.answers
      ..['https://site.example/favicon.ico'] = _redirect(
        'https://www.site.example/favicon.ico',
      )
      ..['https://www.site.example/favicon.ico'] = FaviconHttpResponse(
        statusCode: 200,
        bytes: image,
      );

    expect(
      (await resolve('https://site.example/')).status,
      FaviconResolveStatus.hit,
    );
    expect(transport.asked, [
      'https://site.example/favicon.ico',
      'https://www.site.example/favicon.ico',
    ]);
  });

  test('a relative redirect on the same host is followed', () async {
    transport.answers
      ..['https://site.example/favicon.ico'] = _redirect('/static/favicon.ico')
      ..['https://site.example/static/favicon.ico'] = FaviconHttpResponse(
        statusCode: 200,
        bytes: image,
      );

    expect(
      (await resolve('https://site.example/')).status,
      FaviconResolveStatus.hit,
    );
  });

  test('a redirect to another site or to http is not followed', () async {
    transport.answers['https://site.example/favicon.ico'] = _redirect(
      'https://cdn.other.example/favicon.ico',
    );
    expect(
      (await resolve('https://site.example/')).status,
      FaviconResolveStatus.missing,
    );
    expect(transport.asked, hasLength(1));

    transport = _ScriptedTransport()
      ..answers['https://site.example/favicon.ico'] = _redirect(
        'http://www.site.example/favicon.ico',
      );
    expect(
      (await resolve('https://site.example/')).status,
      FaviconResolveStatus.missing,
    );
    expect(transport.asked, hasLength(1));
  });

  test('a fourth redirect is not followed', () async {
    transport.answers
      ..['https://site.example/favicon.ico'] = _redirect('/a')
      ..['https://site.example/a'] = _redirect('/b')
      ..['https://site.example/b'] = _redirect('/c')
      ..['https://site.example/c'] = _redirect('/d')
      ..['https://site.example/d'] = FaviconHttpResponse(
        statusCode: 200,
        bytes: image,
      );

    expect(
      (await resolve('https://site.example/')).status,
      FaviconResolveStatus.missing,
    );
    expect(transport.asked, hasLength(4));
  });

  test('a blocked route is blocked, a failure an error', () async {
    transport.fail = const AppRoutingBlockedException('test');
    expect(
      (await resolve('https://site.example/')).status,
      FaviconResolveStatus.blocked,
    );

    transport.fail = const FaviconTooLargeException();
    expect(
      (await resolve('https://site.example/')).status,
      FaviconResolveStatus.error,
    );
  });
}

FaviconHttpResponse _redirect(String location) => FaviconHttpResponse(
  statusCode: 301,
  bytes: Uint8List(0),
  location: location,
);

final class _ScriptedTransport implements FaviconTransport {
  final answers = <String, FaviconHttpResponse>{};
  final asked = <String>[];
  final followed = <bool>[];
  Object? fail;

  @override
  Future<FaviconHttpResponse> get(
    Uri url, {
    required AppRoutingPolicy policy,
    bool followRedirects = true,
  }) async {
    if (fail case final error?) throw error;
    asked.add(url.toString());
    followed.add(followRedirects);
    return answers[url.toString()] ??
        FaviconHttpResponse(statusCode: 404, bytes: Uint8List(0));
  }
}

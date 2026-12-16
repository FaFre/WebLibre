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
import 'dart:typed_data';

import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:weblibre/features/proxy/domain/services/app_routing_policy.dart';
import 'package:weblibre/features/proxy/domain/services/routed_http_client.dart';

/// The largest icon a lookup accepts. A favicon is a few kilobytes; anything
/// this large is not one, and reading it would only cost memory.
const maxFaviconBytes = 1024 * 1024;

/// Thrown by [readCappedBody] for a body over its limit.
class FaviconTooLargeException implements Exception {
  const FaviconTooLargeException();
}

/// Reads [response]'s body, refusing one over [maxBytes] before it is read
/// whole: by its declared length when it has one, and while reading otherwise.
Future<Uint8List> readCappedBody(
  http.StreamedResponse response, {
  int maxBytes = maxFaviconBytes,
}) async {
  final declared = response.contentLength;
  if (declared != null && declared > maxBytes) {
    throw const FaviconTooLargeException();
  }

  final builder = BytesBuilder(copy: false);
  await for (final chunk in response.stream) {
    builder.add(chunk);
    if (builder.length > maxBytes) {
      throw const FaviconTooLargeException();
    }
  }
  return builder.takeBytes();
}

/// One answer to a favicon request: its status, its body (at most
/// [maxFaviconBytes]) and, for a redirect, where it points.
class FaviconHttpResponse {
  final int statusCode;
  final Uint8List bytes;
  final String? location;

  const FaviconHttpResponse({
    required this.statusCode,
    required this.bytes,
    this.location,
  });

  bool get isRedirect => const {301, 302, 303, 307, 308}.contains(statusCode);
}

/// How a favicon request leaves the device (#739).
abstract interface class FaviconTransport {
  /// Gets [url] on the route of [policy], with no cookies and no referrer.
  ///
  /// Throws [AppRoutingBlockedException] without sending anything when the
  /// route cannot carry it, and [FaviconTooLargeException] for a body over
  /// [maxFaviconBytes]. With [followRedirects] false a redirect is returned
  /// as it is, for the caller to judge.
  Future<FaviconHttpResponse> get(
    Uri url, {
    required AppRoutingPolicy policy,
    bool followRedirects = true,
  });
}

/// Sends a request through Gecko when that is the route it has to take, so it
/// uses the user's Secure DNS, and through Dart's client otherwise.
///
/// Gecko sends a request of the app over the general route. That is the route
/// the lookup has to take only when the selected tab's route and the general
/// route are both direct, so only then does it go through Gecko:
/// - both direct: Gecko, private, without cookies or referrer;
/// - the tab direct but the general route proxied: Dart, direct as before.
///   Gecko would quietly send it through the general proxy, another route
///   than the one chosen;
/// - the tab proxied: Dart through the SOCKS proxy, which receives the host
///   name, so there is no local DNS lookup;
/// - blocked: nothing is sent.
final class RoutedFaviconTransport implements FaviconTransport {
  RoutedFaviconTransport({
    required Future<AppRoutingPolicy> Function() generalPolicy,
    GeckoFetchService? gecko,
  }) : _generalPolicy = generalPolicy,
       _gecko = gecko ?? GeckoFetchService();

  final Future<AppRoutingPolicy> Function() _generalPolicy;
  final GeckoFetchService _gecko;

  static const _timeout = Duration(seconds: 15);

  @override
  Future<FaviconHttpResponse> get(
    Uri url, {
    required AppRoutingPolicy policy,
    bool followRedirects = true,
  }) async {
    if (policy case BlockedAppRouting(:final reason)) {
      throw AppRoutingBlockedException(reason);
    }

    if (policy is DirectAppRouting &&
        await _generalPolicy() is DirectAppRouting) {
      return await _getWithGecko(url, followRedirects: followRedirects);
    }

    return await _getWithDart(url, policy, followRedirects: followRedirects);
  }

  Future<FaviconHttpResponse> _getWithGecko(
    Uri url, {
    required bool followRedirects,
  }) async {
    final response = await _gecko
        .fetch(
          url: url,
          redirect: followRedirects
              ? GeckoFetchRedircet.follow
              : GeckoFetchRedircet.manual,
          cookiePolicy: GeckoFetchCookiePolicy.omit,
          private: true,
          connectTimeout: _timeout,
          readTimeout: _timeout,
          maxBodyBytes: maxFaviconBytes,
        )
        .timeout(_timeout * 2);

    String? header(String name) => response.headers
        .where((header) => header.key.toLowerCase() == name)
        .firstOrNull
        ?.value;

    return FaviconHttpResponse(
      statusCode: response.status,
      bytes: response.body,
      location: header('location'),
    );
  }

  Future<FaviconHttpResponse> _getWithDart(
    Uri url,
    AppRoutingPolicy policy, {
    required bool followRedirects,
  }) async {
    final httpClient = HttpClient();
    try {
      applyRoutingPolicy(httpClient, policy);
    } on AppRoutingBlockedException {
      httpClient.close(force: true);
      rethrow;
    }

    final client = IOClient(httpClient);
    try {
      return await () async {
        final request = http.Request('GET', url)
          ..followRedirects = followRedirects;
        final response = await client.send(request);
        if (response.isRedirect ||
            const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
          await response.stream.drain<void>();
          return FaviconHttpResponse(
            statusCode: response.statusCode,
            bytes: Uint8List(0),
            location: response.headers['location'],
          );
        }

        return FaviconHttpResponse(
          statusCode: response.statusCode,
          bytes: await readCappedBody(response),
        );
      }().timeout(_timeout);
    } finally {
      client.close();
    }
  }
}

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
import 'dart:typed_data';

import 'package:weblibre/domain/services/favicon_transport.dart';
import 'package:weblibre/features/geckoview/utils/image_helper.dart';
import 'package:weblibre/features/proxy/domain/services/app_routing_policy.dart';

enum FaviconResolveStatus {
  hit,
  missing,
  error,

  /// The route of the lookup cannot carry it, so nothing was sent. Not an
  /// error of the provider: the lookup is asked again once the route works.
  blocked,
}

class FaviconResolveResult {
  final FaviconResolveStatus status;
  final Uint8List? bytes;

  const FaviconResolveResult._({required this.status, this.bytes});

  const FaviconResolveResult.hit(Uint8List bytes)
    : this._(status: FaviconResolveStatus.hit, bytes: bytes);

  const FaviconResolveResult.missing()
    : this._(status: FaviconResolveStatus.missing);

  const FaviconResolveResult.error()
    : this._(status: FaviconResolveStatus.error);

  const FaviconResolveResult.blocked()
    : this._(status: FaviconResolveStatus.blocked);
}

abstract class FaviconResolver {
  /// Resolves the icon for [url] under [policy].
  ///
  /// [policy] is required rather than optional: the lookup tells a third party
  /// every host the user visits, so a caller that forgets to pass routing is
  /// exactly the bug this signature prevents.
  Future<FaviconResolveResult> resolve(
    Uri url, {
    required AppRoutingPolicy policy,
  });
}

/// Asks DuckDuckGo, which learns the host.
final class DdgFaviconResolver implements FaviconResolver {
  DdgFaviconResolver(this._transport);

  final FaviconTransport _transport;

  @override
  Future<FaviconResolveResult> resolve(
    Uri url, {
    required AppRoutingPolicy policy,
  }) async {
    final host = url.host.trim().toLowerCase();
    if (host.isEmpty) {
      return const FaviconResolveResult.error();
    }

    try {
      final response = await _transport.get(
        Uri.https('icons.duckduckgo.com', '/ip2/$host.ico'),
        policy: policy,
      );

      if (response.statusCode == 404) {
        return const FaviconResolveResult.missing();
      }
      if (response.statusCode == 200 && response.bytes.isNotEmpty) {
        return FaviconResolveResult.hit(response.bytes);
      }
      return const FaviconResolveResult.error();
    } on AppRoutingBlockedException {
      // No icon is worth revealing the host over an unproxied connection.
      return const FaviconResolveResult.blocked();
    } catch (_) {
      // Network, TLS, timeout or an oversized body: none of them says the
      // site has no icon.
      return const FaviconResolveResult.error();
    }
  }
}

/// Asks the site itself for `https://<host>/favicon.ico`, also for an http
/// site; the site sees the IP address of the route (#739, step 4).
///
/// Redirects are followed at most [maxRedirects] times, to https and within
/// the same site ([siteOf], the public suffix plus one), as most sites send
/// `/favicon.ico` to their `www` host. A saved address never permits
/// contacting an unrelated site, so anything else means "no icon".
final class WebsiteFaviconResolver implements FaviconResolver {
  WebsiteFaviconResolver(
    this._transport, {
    required Future<String> Function(String host) siteOf,
    Future<bool> Function(Uint8List bytes)? isImage,
  }) : _siteOf = siteOf,
       _isImage = isImage ?? _decodes;

  final FaviconTransport _transport;
  final Future<String> Function(String host) _siteOf;
  final Future<bool> Function(Uint8List bytes) _isImage;

  static const maxRedirects = 3;

  static Future<bool> _decodes(Uint8List bytes) async =>
      await tryDecodeImage(bytes) != null;

  @override
  Future<FaviconResolveResult> resolve(
    Uri url, {
    required AppRoutingPolicy policy,
  }) async {
    final host = url.host.trim().toLowerCase();
    if (host.isEmpty) {
      return const FaviconResolveResult.error();
    }

    try {
      final site = await _siteOf(host);
      var target = Uri.https(host, '/favicon.ico');

      for (var redirects = 0; ; redirects++) {
        final response = await _transport.get(
          target,
          policy: policy,
          followRedirects: false,
        );

        if (response.isRedirect) {
          final location = response.location;
          if (redirects >= maxRedirects || location == null) {
            return const FaviconResolveResult.missing();
          }
          final next = target.resolve(location);
          if (!next.isScheme('https') ||
              next.host.isEmpty ||
              await _siteOf(next.host.toLowerCase()) != site) {
            return const FaviconResolveResult.missing();
          }
          target = next;
          continue;
        }

        return switch (response.statusCode) {
          200 when response.bytes.isNotEmpty =>
            await _isImage(response.bytes)
                ? FaviconResolveResult.hit(response.bytes)
                : const FaviconResolveResult.missing(),
          // A 200 with nothing in it is no image either.
          200 || 404 || 410 => const FaviconResolveResult.missing(),
          _ => const FaviconResolveResult.error(),
        };
      }
    } on AppRoutingBlockedException {
      return const FaviconResolveResult.blocked();
    } catch (_) {
      return const FaviconResolveResult.error();
    }
  }
}

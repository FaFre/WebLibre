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
import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:weblibre/domain/services/generic_website.dart';
import 'package:weblibre/extensions/uri.dart';
import 'package:weblibre/features/geckoview/domain/entities/browser_icon.dart';
import 'package:weblibre/features/user/domain/providers.dart';
import 'package:weblibre/presentation/hooks/cached_future.dart';
import 'package:weblibre/presentation/widgets/safe_raw_image.dart';

/// Origins served by a bundled asset instead of a network-fetched favicon.
/// Lets first-party properties (e.g. the WebLibre search bang) show their
/// brand mark rather than a generic globe or a remotely fetched icon.
const _bundledIconByOrigin = {
  'https://weblibre.eu': 'assets/icon/bang_icon.png',
};

/// An http(s) URL with a host. `Uri.origin` throws for anything else, such
/// as `https:///x`, which then shows the placeholder.
bool _hasOrigin(Uri url) => url.isHttpOrHttps && url.host.isNotEmpty;

class UrlIcon extends StatelessWidget {
  final double iconSize;
  final List<Uri> urlList;
  final bool cacheOnly;

  /// Whether "From the website" may ask the site itself. Only for lists of
  /// sites the user saved or visited whose route is not in doubt: bookmarks
  /// and recently closed tabs (#739).
  final bool allowSiteLookup;

  const UrlIcon(
    this.urlList, {
    required this.iconSize,
    this.cacheOnly = false,
    this.allowSiteLookup = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final eligibleUrls = urlList.where(_hasOrigin).toList();

    for (final url in eligibleUrls) {
      final asset = _bundledIconByOrigin[url.origin];
      if (asset != null) {
        return RepaintBoundary(
          child: ClipRRect(
            borderRadius: faviconBorderRadius(iconSize),
            child: Image.asset(
              asset,
              height: iconSize,
              width: iconSize,
              fit: BoxFit.contain,
            ),
          ),
        );
      }
    }

    return _ResolvedUrlIcon(
      urlList,
      eligibleUrls: eligibleUrls,
      iconSize: iconSize,
      cacheOnly: cacheOnly,
      allowSiteLookup: allowSiteLookup,
    );
  }
}

/// [UrlIcon] for URLs without a bundled icon: resolved from the icon cache,
/// or looked up as the favicon lookup setting allows unless [cacheOnly].
class _ResolvedUrlIcon extends HookConsumerWidget {
  final double iconSize;
  final List<Uri> urlList;
  final List<Uri> eligibleUrls;
  final bool cacheOnly;
  final bool allowSiteLookup;

  const _ResolvedUrlIcon(
    this.urlList, {
    required this.eligibleUrls,
    required this.iconSize,
    required this.cacheOnly,
    required this.allowSiteLookup,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Only a change signal, not the icon bytes: the lookup below is served
    // from an in-memory cache whenever it can be, and this rebuilds the row on
    // the rare occasion that the origin's stored favicon is replaced.
    final cacheRevisions = ref
        .watch(
          iconCacheRevisionsProvider(
            EquatableValue([for (final url in eligibleUrls) url.origin]),
          ),
        )
        .value;

    final icon = useCachedFuture(() => _resolveIcon(ref), [
      EquatableValue(urlList),
      ...cacheRevisions,
      cacheOnly,
      allowSiteLookup,
    ]);

    return Skeletonizer(
      // Only show the skeleton on the *initial* resolve (no data yet).
      // When a fresh favicon arrives later, `useMemoized` produces a new
      // future and `useFuture` flips connectionState back to waiting while
      // preserving the previous data — without this guard, the existing
      // icon would get a skeleton overlay for the brief async gap before the
      // resolve completes, which reads as a flicker.
      enabled:
          icon.connectionState != ConnectionState.done && icon.data == null,
      child: SizedBox.square(
        dimension: iconSize,
        child: (icon.data != null)
            ? RepaintBoundary(
                child: SafeRawImage(
                  image: icon.data?.image,
                  height: iconSize,
                  width: iconSize,
                  fit: BoxFit.fill,
                  fallback: Icon(MdiIcons.web, size: iconSize),
                  borderRadius: faviconBorderRadius(iconSize),
                ),
              )
            : Icon(MdiIcons.web, size: iconSize),
      ),
    );
  }

  /// Resolves through [GenericWebsiteService] rather than decoding the stored
  /// bytes here.
  ///
  /// The service holds the decoded icons in an LRU keyed by origin, so a row
  /// that has been on screen before costs a map lookup instead of a database
  /// read plus a full image decode — which is what it used to cost on every
  /// scroll pass, since the widget decoded the bytes itself and never consulted
  /// that cache. Correctness comes from the eviction side: the service drops an
  /// origin's entry when its icon is rewritten, on the same signal that rebuilds
  /// this widget.
  Future<BrowserIcon?> _resolveIcon(WidgetRef ref) async {
    final service = ref.read(genericWebsiteServiceProvider.notifier);

    return await service.getUrlIcon(
      urlList,
      cacheOnly: cacheOnly,
      allowSiteLookup: allowSiteLookup,
    );
  }
}

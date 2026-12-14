/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

import 'package:flutter_mozilla_components/src/pigeons/gecko.g.dart';

final _apiInstance = GeckoBrowserApi();

class GeckoBrowserService {
  /// The code a write into native is refused with once a newer app half
  /// has been named ([beginAppHalfEpoch]). Definitive, unlike a lost reply.
  static const staleEpoch = 'stale-epoch';

  final GeckoBrowserApi _api;

  GeckoBrowserService({GeckoBrowserApi? api}) : _api = api ?? _apiInstance;

  Future<GeckoComponentVersions> getComponentVersions() {
    return _api.getComponentVersions();
  }

  Future<void> initialize(
    String profileFolder,
    LogLevel logLevel,
    ContentBlocking contentBlocking,
    AddonCollection? addonCollection,
    String? fxaServerOverride,
    String? syncTokenServerOverride, [
    GeckoEngineSettings? startupSettings,
    String? startupUBlockFilterListsPref,
    bool clearStartupUBlockFilterListsPref = false,
  ]) {
    return _api.initialize(
      profileFolder,
      logLevel,
      contentBlocking,
      addonCollection,
      fxaServerOverride,
      syncTokenServerOverride,
      startupSettings,
      startupUBlockFilterListsPref,
      clearStartupUBlockFilterListsPref,
    );
  }

  Future<bool> showNativeFragment() {
    return _api.showNativeFragment();
  }

  Future<void> onTrimMemory(int level) {
    return _api.onTrimMemory(level);
  }

  /// Names the native process: the same while it runs, through any number
  /// of Dart runs, and different in any other.
  Future<String> processToken() {
    return _api.processToken();
  }

  /// Names this Dart app half for every write it makes into native: higher
  /// than any earlier one in the process, and fencing their writes from now
  /// on ([GeckoBrowserApi.beginAppHalfEpoch]). Ask once per app half.
  Future<int> beginAppHalfEpoch() {
    return _api.beginAppHalfEpoch();
  }

  /// Opens [url] in a Custom Tab that stays out of history while any of
  /// [containerIds] is excluded. [excludeFromHistory] is whether one is now,
  /// from the read at [exclusionOrder]. Completes with the window's tab id.
  /// [verbatimUrl] is loaded in place of [url]'s serialisation, as in
  /// `GeckoTabService.addTab`.
  Future<String> openInCustomTab({
    required Uri url,
    String? verbatimUrl,
    required bool private,
    String? contextId,
    required List<String> containerIds,
    required bool excludeFromHistory,
    required HistoryExclusionReadOrder? exclusionOrder,
  }) {
    return _api.openInCustomTab(
      url: verbatimUrl ?? url.toString(),
      private: private,
      contextId: contextId,
      containerIds: containerIds,
      excludeFromHistory: excludeFromHistory,
      exclusionOrder: exclusionOrder,
    );
  }

  Future<bool> isDefaultBrowser() {
    return _api.isDefaultBrowser();
  }

  Future<void> requestDefaultBrowser() {
    return _api.requestDefaultBrowser();
  }

  Future<void> shutdown() {
    return _api.shutdown();
  }
}

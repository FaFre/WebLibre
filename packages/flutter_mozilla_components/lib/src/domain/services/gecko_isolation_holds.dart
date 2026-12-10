/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

import 'package:flutter_mozilla_components/src/domain/services/gecko_browser.dart';
import 'package:flutter_mozilla_components/src/pigeons/gecko.g.dart';

final _apiInstance = GeckoIsolationHoldsApi();

/// Native's isolation holds: the contexts Gecko may serve while no tab row
/// carries them. See [GeckoIsolationHoldsApi] for what each call promises.
class GeckoIsolationHoldsService {
  /// The code a call is refused with once a newer app half has been named
  /// ([GeckoBrowserService.staleEpoch]).
  static const staleEpoch = GeckoBrowserService.staleEpoch;

  final GeckoIsolationHoldsApi _api;

  GeckoIsolationHoldsService({GeckoIsolationHoldsApi? api})
    : _api = api ?? _apiInstance;

  /// Binds the registry to the app half [epoch] names and returns the holds.
  Future<IsolationHoldsSnapshot> bind(int epoch) =>
      _api.bindIsolationHolds(epoch);

  /// The holds now, binding nothing.
  Future<IsolationHoldsSnapshot> read() => _api.readIsolationHolds();

  /// Adds [holds] for the app half [epoch] names.
  Future<IsolationHoldsSnapshot> hold(int epoch, List<IsolationHold> holds) =>
      _api.holdIsolationContexts(epoch, holds);

  /// Ends the holds [holdIds] names for the app half [epoch] names.
  Future<IsolationHoldsSnapshot> release(int epoch, List<String> holdIds) =>
      _api.releaseIsolationHolds(epoch, holdIds);

  /// Ends those of [holdIds] that no tab is recorded on yet, in one step
  /// with reading their tabs, and keeps the rest.
  Future<IsolationHoldsSnapshot> releaseWithoutTab(
    int epoch,
    List<String> holdIds,
  ) => _api.releaseIsolationHoldsWithoutTab(epoch, holdIds);

  Future<List<String>> webAppIsolationContexts() =>
      _api.webAppIsolationContexts();
}

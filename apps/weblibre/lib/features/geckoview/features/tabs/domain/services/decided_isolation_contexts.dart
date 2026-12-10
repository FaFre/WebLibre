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
import 'package:riverpod/riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/isolation_holds.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/isolation_membership.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/pending_isolation_contexts.dart';

part 'decided_isolation_contexts.g.dart';

/// The isolation contexts of the web apps installed, which native launches
/// with no Dart call and no tab row: both routing snapshots count them decided
/// ([decideIsolationContexts]). Those of every profile: one installed in
/// another opens in this one once the user chooses to open it here, as a
/// context in no container.
///
/// Read from native's record of the installs, their launcher shortcuts. An
/// install goes through the app, which adds its context as it asks for the
/// shortcut ([add]): the launcher pins it whenever the user confirms. A
/// shortcut the user removes stays decided until the next start, which routes
/// nothing that is not launched.
///
/// A read that fails gives none: their launches then wait for this app half's
/// routing, or are refused, rather than every request of the browser waiting
/// on a launcher record.
@Riverpod(keepAlive: true)
class WebAppIsolationContexts extends _$WebAppIsolationContexts {
  /// The contexts of the installs this app half asked for ([add]), which a
  /// read may not list yet.
  final _added = <String>{};

  @override
  Future<Set<String>> build() async => {...await _read(), ..._added};

  Future<Set<String>> _read() async {
    try {
      final contexts = await ref
          .read(geckoIsolationHoldsServiceProvider)
          .webAppIsolationContexts();
      return contexts.toSet();
    } catch (error, stackTrace) {
      logger.w(
        "Could not read the installed web apps' isolation contexts; their "
        'launches wait for this app half',
        error: error,
        stackTrace: stackTrace,
      );
      return const {};
    }
  }

  /// Adds [contextId], the context of an install this app half asks for: to
  /// the read once it lands, if it has not yet.
  void add(String contextId) {
    if (!_added.add(contextId)) return;
    if (state.value case final contexts? when !contexts.contains(contextId)) {
      state = AsyncData({...contexts, contextId});
    }
  }
}

/// The isolated contexts both routing snapshots decided
/// ([decideIsolationContexts]): from the same tab rows and holds the
/// membership is read from ([IsolatedContextContainerMap]), the reservations of
/// opens in flight, and the installed web apps.
///
/// Loading until the rows, native's holds and the web apps are read: until
/// then a snapshot would leave out contexts it routes, and their traffic
/// would wait for a snapshot that may list them only after the deadline.
@Riverpod(keepAlive: true)
AsyncValue<DecidedIsolationContexts> decidedIsolationContexts(Ref ref) {
  final tabs = ref.watch(watchIsolatedTabMembershipsProvider);
  final holds = ref.watch(
    isolationHoldsProvider.select(
      (value) => value.whenData((state) => EquatableValue(state.holds)),
    ),
  );
  final reserved = ref.watch(
    pendingIsolationContextsProvider.select(
      (pairs) => EquatableValue(pairs.keys.toSet()),
    ),
  );
  final webApps = ref.watch(webAppIsolationContextsProvider);

  if (!tabs.hasValue || !holds.hasValue || !webApps.hasValue) {
    return const AsyncLoading();
  }
  return AsyncData(
    decideIsolationContexts(
      tabs: tabs.requireValue,
      holds: holds.requireValue.value,
      reserved: reserved.value,
      webApps: webApps.requireValue,
    ),
  );
}

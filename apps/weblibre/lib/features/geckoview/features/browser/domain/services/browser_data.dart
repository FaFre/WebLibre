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

import 'package:flutter/foundation.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/features/bangs/domain/repositories/data.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_close_result.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_membership_gate.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/storage_owners.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/cache.dart';

part 'browser_data.g.dart';

/// For a clear of a container's storage that failed
/// ([BrowserDataService.clearContainerStorage]): how long it is waited for
/// until Gecko ends it, past native's own bound on each clear, while no tab
/// moves between containers (`TabRepository.closeAndReopenContainerTabs`);
/// and how long after Gecko could not say whether it ended it is asked
/// again.
@Riverpod(keepAlive: true)
({Duration settleWait, Duration settleRetry}) containerClearTimeouts(Ref ref) =>
    (
      settleWait: const Duration(seconds: 10),
      settleRetry: const Duration(seconds: 2),
    );

@Riverpod(keepAlive: true)
class BrowserDataService extends _$BrowserDataService {
  /// The [service] seam is test-only injection; production always constructs
  /// the default. Kept `final` so the live singleton's backing service can't be
  /// swapped at runtime.
  @visibleForTesting
  BrowserDataService({GeckoDeleteBrowserDataService? service})
    : _service = service ?? GeckoDeleteBrowserDataService();

  final GeckoDeleteBrowserDataService _service;

  var _onStartContainerDataCleared = false;

  /// Deletes every type in [types], each attempted even when one before it
  /// failed, then throws the first failure, if any.
  ///
  /// Stopping at the first failure would leave everything after it in place:
  /// on Quit, a failed history deletion used to keep the cookies.
  Future<void> deleteData(Set<DeleteBrowsingDataType>? types) async {
    if (types == null) return;

    (Object, StackTrace)? firstFailure;
    for (final type in types) {
      try {
        await deleteDataType(type);
      } catch (e, st) {
        logger.e('Failed to delete ${type.name}', error: e, stackTrace: st);
        firstFailure ??= (e, st);
      }
    }

    if (firstFailure case (final error, final stackTrace)) {
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  /// Deletes one kind of browsing data.
  ///
  /// With [previousSessionTabsOnly], [DeleteBrowsingDataType.tabs] removes only
  /// the tabs the session restore brought back, never one opened since the
  /// engine started — and with [onlyTabIds] as well, only those of them listed
  /// there. Other types ignore both.
  Future<void> deleteDataType(
    DeleteBrowsingDataType type, {
    bool previousSessionTabsOnly = false,
    Set<String>? onlyTabIds,
  }) async {
    switch (type) {
      case DeleteBrowsingDataType.tabs:
        if (previousSessionTabsOnly) {
          await _service.deletePreviousSessionTabs(onlyTabIds: onlyTabIds);
        } else {
          await _service.deleteTabs();
        }
      case DeleteBrowsingDataType.history:
        // The local records go even when the engine fails part way: the page
        // contents indexed here are history too.
        try {
          await _service.deleteBrowsingHistory();
        } finally {
          final db = ref.read(tabDatabaseProvider);
          await db.historyDao.clear();
          // Places visits are gone; drop their container tags too so they
          // don't dangle (and can't re-attach to a future same-URL visit).
          await db.visitContainerDao.clearAll();
          // The recently closed list went with the history.
          await db.tabDao.retainClosedTabContainers(const []);
          // Each stored icon names a site that was visited (#739).
          await ref.read(cacheRepositoryProvider.notifier).clearCache();
        }
      case DeleteBrowsingDataType.recentSearches:
        await ref
            .read(bangDataRepositoryProvider.notifier)
            .clearSearchHistory();
      case DeleteBrowsingDataType.cookies:
        await _service.deleteCookiesAndSiteData();
      case DeleteBrowsingDataType.cache:
        await _service.deleteCachedFiles();
      case DeleteBrowsingDataType.permissions:
        await _service.deleteSitePermissions();
      case DeleteBrowsingDataType.downloads:
        await _service.deleteDownloads();
    }
  }

  /// The ids of every tab the next session restore could bring back, including
  /// ones closed since the session was last saved.
  Future<Set<String>> sessionTabIds() => _service.getSessionTabIds();

  Future<void> clearDataForContext(String contextId) {
    return _service.clearDataForContext(contextId);
  }

  /// Completes once Gecko has ended every clear of [contextIds], one
  /// [clearDataForContext] reported failed for taking too long included:
  /// Gecko carries on with it. Not bounded.
  Future<void> waitUntilContextClearsSettled(List<String> contextIds) {
    return _service.waitUntilContextClearsSettled(contextIds);
  }

  /// Clears [contextIds], the storage of container [containerId] ("Clear
  /// data"), all at once, each running to its end; the first failure is
  /// thrown.
  ///
  /// The container is held from opens and moves from before the first clear
  /// starts until Gecko has ended every one of them
  /// ([ContainerMembershipGate.holdClearing]): a tab opened into the storage
  /// meanwhile, reopened into it, or moved to another container with it,
  /// would lose what it stores. A clear that failed for taking too long goes
  /// on deleting, and is waited for up to [containerClearTimeoutsProvider]'s
  /// `settleWait`; past it, or while Gecko cannot say whether its clears
  /// ended, this throws [ContainerDataClearPendingException], and the
  /// container stays held, its storage only, not every move, until Gecko
  /// confirms they did, asked again every `settleRetry`.
  Future<void> clearContainerStorage(
    String containerId,
    List<String> contextIds,
  ) async {
    // Once the opens, restores and taps already let in are done: none of
    // them runs alongside the clear.
    final release = await ref
        .read(containerMembershipGateProvider.notifier)
        .holdClearing(containerId, contextIds);
    try {
      await Future.wait([
        for (final contextId in contextIds) clearDataForContext(contextId),
      ]);
    } catch (_) {
      final settled = untilClearsSettled(contextIds);
      // Only once Gecko said so: a failed answer says nothing of whether it
      // still deletes.
      unawaited(settled.then((_) => release(), onError: (Object _) {}));
      try {
        await settled.timeout(
          ref.read(containerClearTimeoutsProvider).settleWait,
        );
      } catch (_) {
        logger.w(
          'The data of container $containerId may still be being deleted; '
          'its storage stays held until Gecko says that ended',
        );
        throw ContainerDataClearPendingException(containerId);
      }
      release();
      rethrow;
    }
    release();
  }

  /// The contexts Gecko still clears in this process
  /// ([GeckoDeleteBrowserDataService.contextsBeingCleared]), which an earlier
  /// Dart run may have started, each with the container that owns it, if
  /// any: for the membership gate to hold them as a clear of this run's is
  /// held (`ContainerMembershipGate.recoverClears`).
  /// A context whose owner cannot be looked up is held with none
  /// (`ContainerMembershipGate.clearOf`): its storage is refused all the same.
  Future<List<({String contextId, String? containerId})>>
  unsettledClears() async {
    final owners = ref.read(storageOwnersProvider.notifier);
    Future<String?> ownerOf(String contextId) async {
      try {
        return (await owners.containerOwning(contextId))?.id;
      } catch (e, st) {
        logger.w(
          'Could not find the container of $contextId, which Gecko still '
          'clears',
          error: e,
          stackTrace: st,
        );
        return null;
      }
    }

    return [
      for (final contextId in await _service.contextsBeingCleared())
        (contextId: contextId, containerId: await ownerOf(contextId)),
    ];
  }

  /// Completes once Gecko confirms that every clear of [contextIds] ended
  /// ([waitUntilContextClearsSettled]), asking again after a failed answer.
  /// Throws only once this service is disposed, with nothing confirmed.
  Future<void> untilClearsSettled(List<String> contextIds) async {
    while (true) {
      try {
        await waitUntilContextClearsSettled(contextIds);
        return;
      } catch (e, st) {
        logger.w(
          'Could not ask Gecko whether the clears of $contextIds ended; '
          'asking again',
          error: e,
          stackTrace: st,
        );
      }
      if (!ref.mounted) throw StateError('Disposed before Gecko answered');
      await Future<void>.delayed(
        ref.read(containerClearTimeoutsProvider).settleRetry,
      );
      if (!ref.mounted) throw StateError('Disposed before Gecko answered');
    }
  }

  /// Clears Gecko session-context data for every [contextId], best-effort: a
  /// single failing context is logged and skipped so it never blocks the rest.
  /// The contexts are cleared at the same time: each clear completes once
  /// Gecko confirms it, which can take up to native's bound
  /// (`SESSION_CONTEXT_CLEAR_TIMEOUT_MILLIS`), and one stuck clear must not
  /// hold up the others.
  ///
  /// Not gated by the one-shot startup guard — used both by the guarded
  /// [clearContainerDataOnEngineStart] fallback and directly on explicit Quit.
  Future<void> clearContainerData(List<String> contextIds) async {
    await Future.wait([
      for (final contextId in contextIds)
        clearDataForContext(contextId).catchError((Object e, StackTrace st) {
          logger.e(
            'Failed to clear data for container context $contextId',
            error: e,
            stackTrace: st,
          );
        }),
    ]);
  }

  Future<void> clearContainerDataOnEngineStart(List<String> contextIds) async {
    if (!_onStartContainerDataCleared && contextIds.isNotEmpty) {
      _onStartContainerDataCleared = true;
      await clearContainerData(contextIds);
    }
  }

  @override
  void build() {}
}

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
import 'dart:convert';

import 'package:riverpod/experimental/persist.dart';
import 'package:riverpod_annotation/experimental/persist.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:synchronized/synchronized.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/core/storage_options.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/isolation_context.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_membership_gate.dart';
import 'package:weblibre/features/user/data/providers.dart';

part 'storage_owners.g.dart';

/// What [InstalledWebAppStorages._record] changed: the entry of [contextId]
/// it replaced, [before], null for none. For [InstalledWebAppStorages._undo]
/// when the install is refused.
typedef _StorageChange = ({String contextId, Set<String?>? before});

/// The containers of the isolation groups of the web apps installed in this
/// profile, as they were when each was installed ([install]): none for
/// a new isolated context, the containers of its tabs for an inherited one.
/// [StorageOwners] goes by them for a group with no tab: an installed app's
/// window keeps its group with none for as long as the app is installed,
/// restarts included, and a tap on one of its notifications is checked
/// against the containers its pages took.
///
/// In the profile's own storage, so it names only this profile's installs:
/// the installed web apps' contexts ([WebAppIsolationContexts]) are those of
/// every profile and say nothing of their containers. Installs from before it
/// was kept have no entry, and their groups stay unknown while they have no
/// tab: their taps are refused rather than routed on a guess.
///
/// Kept when a group's data is deleted: the app's window opens it again, in
/// the containers recorded for the install. An entry of an app the user
/// removed routes nothing, as no notification of it comes any more.
@Riverpod(keepAlive: true)
class InstalledWebAppStorages extends _$InstalledWebAppStorages {
  static const _key = 'InstalledWebAppStorages';

  /// One change at a time, each read and written whole.
  final _lock = Lock();

  /// One install at a time, from its record to its rollback ([install]).
  final _installLock = Lock();

  static String _encode(Map<String, Set<String?>> state) => jsonEncode({
    for (final MapEntry(key: contextId, value: containers) in state.entries)
      contextId: containers.toList(),
  });

  static Map<String, Set<String?>> _decode(String encoded) => {
    for (final MapEntry(key: contextId, value: containers)
        in (jsonDecode(encoded) as Map<String, dynamic>).entries)
      contextId: {for (final id in containers as List) id as String?},
  };

  @override
  Future<Map<String, Set<String?>>> build() async {
    await persist(
      ref.watch(riverpodDatabaseStorageProvider),
      key: _key,
      options: foreverStorageOptions,
      encode: _encode,
      decode: _decode,
    ).future;
    return state.value ?? const {};
  }

  /// Runs [pin], the install of a web app in isolation group [contextId],
  /// with its record: records the group before [pin] runs ([_record]), and
  /// puts back what that changed when [pin] answers false, as no app will run
  /// in its storage then. A [pin] that throws keeps the record: the launcher
  /// may have been asked all the same. Answers what [pin] answered.
  ///
  /// One install at a time, from its record to its rollback: two installs of
  /// one group share its record, and one refused while the other goes on
  /// would put back what the other's app relies on.
  Future<bool> install(
    String contextId, {
    required bool newContext,
    required Future<bool> Function() pin,
  }) => _installLock.synchronized(() async {
    final change = await _record(contextId, newContext: newContext);
    final pinned = await pin();
    if (!pinned && change != null) await _undo(change);
    return pinned;
  });

  /// Records isolation group [contextId], about to be installed as a web app,
  /// once it is stored: a [newContext] in no container, its window taking the
  /// general route; an inherited one in the containers of its tabs. An
  /// inherited group with no tab to read them from is left unknown, as are
  /// groups of installs from before there were records. An install of a group
  /// recorded already adds to what was recorded.
  ///
  /// Completes once the record is written to the profile's storage, not only
  /// held here: the launcher pins the app whenever the user confirms, and a
  /// record still on its way could be lost with the process. Null when it
  /// changed nothing, also when it could not be written; the group then stays
  /// unknown while it has no tab, and the install goes ahead.
  Future<_StorageChange?> _record(
    String contextId, {
    required bool newContext,
  }) => _lock.synchronized(() async {
    try {
      final Set<String?> containers;
      if (newContext) {
        containers = const {null};
      } else {
        final tabContainers = await ref
            .read(tabDatabaseProvider)
            .tabDao
            .containerIdsInIsolationGroup(contextId);
        if (tabContainers.isEmpty) {
          logger.w(
            'Web app storage $contextId is inherited but has no tab to read '
            'its containers from; left unknown',
          );
          return null;
        }
        containers = tabContainers.toSet();
      }
      final recorded = await future;
      final before = recorded[contextId];
      final entry = {...?before, ...containers};
      if (before != null && before.length == entry.length) return null;
      await _write({...recorded, contextId: entry});
      return (contextId: contextId, before: before);
    } catch (error, stackTrace) {
      logger.w(
        'Could not record the containers of web app storage $contextId',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  });

  /// Puts back what [change] replaced, for an install native refused: no app
  /// will run in its storage.
  Future<void> _undo(_StorageChange change) => _lock.synchronized(() async {
    try {
      final recorded = {...await future};
      if (change.before case final before?) {
        recorded[change.contextId] = before;
      } else {
        recorded.remove(change.contextId);
      }
      await _write(recorded);
    } catch (error, stackTrace) {
      logger.w(
        'Could not drop the record of web app storage ${change.contextId}',
        error: error,
        stackTrace: stackTrace,
      );
    }
  });

  /// Writes [next] to the profile's storage, then holds it.
  Future<void> _write(Map<String, Set<String?>> next) async {
    await ref
        .read(riverpodDatabaseStorageProvider)
        .write(_key, _encode(next), foreverStorageOptions);
    if (ref.mounted) state = AsyncData(next);
  }

  /// The containers recorded for isolation group [contextId]'s installs, null
  /// for none recorded, also when the records cannot be read.
  Future<Set<String?>?> containersOf(String contextId) async {
    try {
      return (await future)[contextId];
    } catch (error, stackTrace) {
      logger.w(
        'Could not read the containers of the installed web apps',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }
}

/// Which container a storage (session context) belongs to, for a page that
/// opens in it with nothing else to say: the page a notification's service
/// worker opens, or the page of a frozen web app window.
@Riverpod(keepAlive: true)
class StorageOwners extends _$StorageOwners {
  /// The containers of each isolation group's last tabs, remembered when they
  /// went ([rememberDeletedTabs], [rememberLifted]); null for tabs in none.
  /// In memory: a window opened from a tab keeps its group with no tab only
  /// until a restart, and a group goes once its data is deleted ([forget]).
  /// An installed web app's group is known past both from its install
  /// ([InstalledWebAppStorages]).
  final _lastContainers = <String, Set<String?>>{};

  @override
  void build() {}

  /// Remembers the containers of the tab rows just deleted for each isolation
  /// group in [groupContainers] (null for rows in none). Read only once the
  /// group has no tab left: routing then knows its containers no more, and a
  /// page its worker opens (a notification's) would be filed under none.
  void rememberDeletedTabs(Map<String, Set<String?>> groupContainers) {
    _lastContainers.addAll(groupContainers);
  }

  /// Remembers [containerId] as the owner of isolation groups [contextIds],
  /// which its Resume lifts while no tab uses them (a web app window kept
  /// them), unless the containers of their last tabs are known: their
  /// records named it until the lift, and nothing else does after it, also
  /// after a restart since their tabs closed.
  void rememberLifted(Iterable<String> contextIds, String containerId) {
    for (final contextId in contextIds) {
      _lastContainers.putIfAbsent(contextId, () => {containerId});
    }
  }

  /// Drops what is remembered of isolation group [contextId], whose data was
  /// deleted or is being deleted: no page opens in it any more.
  void forget(String contextId) {
    _lastContainers.remove(contextId);
  }

  /// The container that owns storage [contextId]: the one whose freeze holds
  /// it (the owner of its record in native's registry), else the one it
  /// belongs to, which is the container with that cookie store, or for an
  /// isolation group a container of its tabs, or with none left of its last
  /// tabs ([rememberDeletedTabs], [rememberLifted]) or of the web app installs
  /// it was recorded with ([InstalledWebAppStorages]).
  ///
  /// The registry comes first: it still names the container of an isolation
  /// group whose last tab closed while the container was frozen. Null when
  /// none does: the default storage, a context no container uses, a storage
  /// whose container was deleted and that only waits for its data to be
  /// deleted, and an isolation group whose tabs are in no container or whose
  /// containers are not known (its last tabs closed before this process
  /// started).
  ///
  /// A group with tabs goes by them alone, as its routing does: when none of
  /// them is in a container, what its last closed tab was in is not where it
  /// is now, and a page filed there would change the route of the whole
  /// group. A group with none goes by its known containers only when they
  /// name one container and nothing else: of several, or of one and none,
  /// any pick would be a guess that routes the group as that container (a
  /// notification tap holds its window there before its route is checked).
  Future<ContainerData?> containerOwning(String contextId) async {
    if (await _registryOwner(contextId) case final ownerId?) {
      return await _container(ownerId);
    }
    final db = ref.read(tabDatabaseProvider);
    if (!isIsolatedContextId(contextId)) {
      return await db.containerDao
          .getContainerByContextualIdentity(contextId)
          .getSingleOrNull();
    }
    final tabContainers = await db.tabDao.containerIdsInIsolationGroup(
      contextId,
    );
    final containerId = tabContainers.isNotEmpty
        ? tabContainers.nonNulls.firstOrNull
        : _onlyContainer(await _withoutTabs(contextId));
    return containerId == null ? null : await _container(containerId);
  }

  /// The one container [containers] name, null when they name none, more
  /// than one, or one and none.
  static String? _onlyContainer(Set<String?>? containers) =>
      containers != null && containers.length == 1 ? containers.single : null;

  /// The containers isolation group [contextId], which has no tab, took: of
  /// its last tabs, and of the web app installs recorded for it; null when
  /// neither is known.
  Future<Set<String?>?> _withoutTabs(String contextId) async {
    final last = _lastContainers[contextId];
    final installed = await ref
        .read(installedWebAppStoragesProvider.notifier)
        .containersOf(contextId);
    if (last == null && installed == null) return null;
    return {...?last, ...?installed};
  }

  /// Whether isolation group [contextId] has tabs, from which routing derives
  /// its route.
  Future<bool> hasTabs(String contextId) async =>
      await ref
          .read(tabDatabaseProvider)
          .tabDao
          .tabsInIsolationGroup(contextId)
          .getSingle() >
      0;

  /// The containers of the last tabs of isolation group [contextId], which
  /// has none left: remembered when they went, null for tabs in no container;
  /// else the container whose freeze holds it. With them, those recorded for
  /// the web app installs of the group ([InstalledWebAppStorages]): null for
  /// one installed in a new isolated context. Null when none of them is
  /// known, also when one of them was deleted since.
  Future<List<ContainerData?>?> lastContainersOf(String contextId) async {
    var containerIds = _lastContainers[contextId];
    if (containerIds == null) {
      final ownerId = await _registryOwner(contextId);
      if (ownerId != null) containerIds = {ownerId};
    }
    final installed = await ref
        .read(installedWebAppStoragesProvider.notifier)
        .containersOf(contextId);
    if (installed != null) containerIds = {...?containerIds, ...installed};
    if (containerIds == null) return null;
    final containers = <ContainerData?>[];
    for (final containerId in containerIds) {
      if (containerId == null) {
        containers.add(null);
        continue;
      }
      final container = await _container(containerId);
      if (container == null) return null;
      containers.add(container);
    }
    return containers;
  }

  /// The container whose freeze holds storage [contextId]: the owner of its
  /// record in native's registry.
  Future<String?> _registryOwner(String contextId) async {
    final gate = ref.read(containerMembershipGateProvider.notifier);
    await gate.seed();
    return gate.contextRecord(contextId)?.ownerId;
  }

  Future<ContainerData?> _container(String containerId) => ref
      .read(tabDatabaseProvider)
      .containerDao
      .getContainerData(containerId)
      .getSingleOrNull();
}

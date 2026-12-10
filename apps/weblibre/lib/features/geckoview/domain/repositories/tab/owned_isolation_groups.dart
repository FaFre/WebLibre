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
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/daos/tab.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/isolation_holds.dart';

/// Those of [groups], isolation groups whose rows show only container
/// [containerId]'s tabs in them, that are the container's alone as the
/// engine runs them. Not a group whose data another container's tabs use,
/// though no row shows it shared yet: one the engine runs a tab in that
///
/// the user moved out of the container before its tab mode arrived
/// ([TabDao.tabIdsChosenOutside]), or whose row is in another container or in
/// none (a notification window its click's approval filed elsewhere, its tab
/// mode not arrived); nor a group [heldFor], native's holds as just read,
/// holds for another container: the window of a click held there may be
/// running in it before its row says so. [heldFor] is null when the holds
/// could not be read, and the rows decide alone.
///
/// Asked of the engine ([GeckoTabService.getTabIdsInContext]), which knows
/// the group of a window whose row has not caught up, then of the database.
/// For a step that deletes the data of the container's storage, run while no
/// tab moves between containers.
Future<List<String>> groupsOnlyInContainerAsRun(
  TabDao tabDao,
  GeckoTabService tabs,
  String containerId,
  Iterable<String> groups, {
  required Map<String, Set<String?>>? heldFor,
}) async {
  final groupList = groups.toList();
  if (groupList.isEmpty) return const [];
  final groupTabs = await Future.wait(groupList.map(tabs.getTabIdsInContext));
  final running = groupTabs.expand((tabIds) => tabIds).toSet();
  final chosenOutside = await tabDao.tabIdsChosenOutside(containerId, running);
  final rows = Map.fromEntries(await tabDao.getTabsContainerId(running).get());
  bool elsewhere(String tabId) =>
      chosenOutside.contains(tabId) ||
      (rows.containsKey(tabId) && rows[tabId] != containerId);
  return [
    for (final (index, group) in groupList.indexed)
      if (!groupTabs[index].any(elsewhere) &&
          (heldFor == null ||
              (heldFor[group] ?? const {}).every((id) => id == containerId)))
        group,
  ];
}

/// [heldFor] for [groupsOnlyInContainerAsRun]: the containers each context is
/// held for by native's holds as read now, the no container's included;
/// null when they cannot be read.
Future<Map<String, Set<String?>>?> readHeldContexts(
  IsolationHolds holds,
) async {
  try {
    final read = await holds.readNow();
    final heldFor = <String, Set<String?>>{};
    for (final hold in read) {
      heldFor.putIfAbsent(hold.contextId, () => {}).add(hold.containerId);
    }
    return heldFor;
  } catch (e, st) {
    logger.w(
      "Could not read native's isolation holds; the rows decide which "
      'groups are the container\'s alone',
      error: e,
      stackTrace: st,
    );
    return null;
  }
}

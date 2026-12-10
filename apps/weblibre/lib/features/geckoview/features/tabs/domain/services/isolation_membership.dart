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
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart'
    show IsolationHold;
import 'package:weblibre/features/geckoview/features/tabs/data/database/daos/tab.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/isolation_context.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';

/// The containers of each isolation context as its tabs' rows have them,
/// except for the tab of an open native holds the context for ([holds], whose
/// [IsolationHold.tabId] names it) and what the engine opened from it
/// ([openedTabsOf]): until they are filed in the container the open named,
/// they count in that one. The tab list's reconciliation files a tab an
/// interrupted open created with its opener, in a container whose route,
/// strict rules and app-link overrides are not the open's, and a window the
/// tab opens is filed with it there; the tab may even be closed before it is
/// filed, and what it opened lives on in its context.
///
/// A tab whose container the user chose ([IsolatedTabMembership.chosen])
/// counts as its row says, and ends its branch; so does every tab outside
/// those, a sibling of the context in the opener's container included. A hold
/// whose container is not among [containerIds] stands in for nothing: the
/// rows decide, as `PendingIsolationContexts` hands it over.
Map<String, Set<String>> isolationMembershipOf(
  Iterable<IsolatedTabMembership> tabs,
  Iterable<IsolationHold> holds, {
  required Set<String> containerIds,
}) {
  final opened = OpenedTabs(tabs);
  final openTabIds = {for (final hold in holds) ?hold.tabId};
  final standIns = <String, String>{};
  for (final hold in holds) {
    final (tabId, containerId) = (hold.tabId, hold.containerId);
    if (tabId == null ||
        containerId == null ||
        !containerIds.contains(containerId)) {
      continue;
    }
    for (final tab in opened.of(
      tabId,
      hold.contextId,
      boundaries: openTabIds,
    )) {
      if (!tab.chosen) standIns[tab.tabId] = containerId;
    }
  }
  final membership = <String, Set<String>>{};
  for (final tab in tabs) {
    // A tab whose context has not arrived, or a decision without a row,
    // routes nothing.
    final contextId = tab.contextId;
    if (contextId == null) continue;
    final containerId = standIns[tab.tabId] ?? tab.containerId;
    if (containerId == null) continue;
    membership.putIfAbsent(contextId, () => {}).add(containerId);
  }
  return membership;
}

/// The rows of tabs ([IsolatedTabMembership]), by id and by the tab the
/// engine opened them from, for [of].
final class OpenedTabs {
  final Map<String, IsolatedTabMembership> _byId;
  final Map<String, List<IsolatedTabMembership>> _byOpener;

  OpenedTabs(Iterable<IsolatedTabMembership> tabs)
    : _byId = {for (final tab in tabs) tab.tabId: tab},
      _byOpener = {} {
    for (final tab in _byId.values) {
      if (tab.engineOpenerId case final openerId?) {
        _byOpener.putIfAbsent(openerId, () => []).add(tab);
      }
    }
  }

  /// The row of [tabId], or null.
  IsolatedTabMembership? operator [](String tabId) => _byId[tabId];

  /// The row of [tabId], created by an open native holds [contextId] for,
  /// unless it is in another context, and the rows of what the engine opened
  /// from it, transitively, in that context or in none yet, whether [tabId]
  /// still has a row or not. A tab whose container was decided
  /// ([IsolatedTabMembership.chosen], [tabId]'s too, a row or not) is one of
  /// them but ends its branch; a tab of another open, [boundaries], is not
  /// one of them. As the filing reads them (`TabDao.openedTabs`).
  Iterable<IsolatedTabMembership> of(
    String tabId,
    String contextId, {
    Set<String> boundaries = const {},
  }) sync* {
    final seed = _byId[tabId];
    if (seed != null) {
      if (_inContext(seed, contextId)) yield seed;
      if (seed.chosen) return;
    }
    yield* _openedFrom(tabId, contextId, boundaries, throughDecided: false);
  }

  /// The rows of what the engine opened from [tabId], transitively, in
  /// [contextId] or in none yet, their containers decided or not: the windows
  /// that run on in the context once [tabId] is closed. A tab of another
  /// open, [boundaries], is not one of them, nor what it opened.
  Iterable<IsolatedTabMembership> windowsOf(
    String tabId,
    String contextId, {
    Set<String> boundaries = const {},
  }) => _openedFrom(tabId, contextId, boundaries, throughDecided: true);

  Iterable<IsolatedTabMembership> _openedFrom(
    String tabId,
    String contextId,
    Set<String> boundaries, {
    required bool throughDecided,
  }) sync* {
    final seen = {tabId};
    final pending = [tabId];
    while (pending.isNotEmpty) {
      for (final tab
          in _byOpener[pending.removeLast()] ??
              const <IsolatedTabMembership>[]) {
        if (!_inContext(tab, contextId) ||
            boundaries.contains(tab.tabId) ||
            !seen.add(tab.tabId)) {
          continue;
        }
        yield tab;
        if (throughDecided || !tab.chosen) pending.add(tab.tabId);
      }
    }
  }

  static bool _inContext(IsolatedTabMembership tab, String contextId) =>
      tab.contextId == null || tab.contextId == contextId;
}

/// [rows], the containers of each isolation context as the tab rows have
/// them, with those of tabs still being opened ([pending], from
/// `PendingIsolationContexts`) added. Whatever protects an isolated tab by
/// its container, its proxy route as its app-link protection, reads this:
/// the row only follows once the engine has started the tab's load.
Map<String, Set<String>> withPendingIsolationContexts(
  Map<String, Set<String>> rows,
  Map<String, Set<String>> pending,
) => pending.isEmpty
    ? rows
    : {
        ...rows,
        for (final MapEntry(key: contextId, value: containerIds)
            in pending.entries)
          contextId: {...?rows[contextId], ...containerIds},
      };

/// [strict], the strict-mode rules, with the rule of every isolation
/// context derived from its containers in [isolationContexts] alone (the
/// corrected membership: `isolationMembershipOf` and the tabs still being
/// opened): an isolated tab of a strict container loads under its own
/// context, held to the site assignments of its container's base context. A
/// container's base context is in [strict] exactly when strict mode applies
/// to it (strict, with a cookie store of its own, and the feature shown), so
/// that decides.
///
/// [strict] also carries rules for isolation contexts (the isolation half of
/// `strictContextAssignments`), read from the raw tab rows: a tab an
/// interrupted open created, filed with its opener, would be held to the
/// opener's container's assignments there, and that stream can lag behind
/// the rows. Those are dropped (an isolated context id, or one
/// [isolationContexts] has), and only the containers' own rules are kept:
/// derived here, an isolated context's rule always comes with its route,
/// from the same membership, a sibling's container included.
Map<String, List<String>> strictWithIsolationContexts(
  Map<String, List<String>> strict,
  Map<String, Set<String>> isolationContexts,
  Iterable<ContainerData> containers,
) {
  final baseContextById = {
    for (final container in containers)
      container.id: container.metadata.contextualIdentity,
  };
  final merged = {
    for (final MapEntry(key: contextId, value: assignments) in strict.entries)
      if (!isIsolatedContextId(contextId) &&
          !isolationContexts.containsKey(contextId))
        contextId: assignments,
  };
  for (final MapEntry(key: contextId, value: containerIds)
      in isolationContexts.entries) {
    final bases = {
      for (final containerId in containerIds)
        if (baseContextById[containerId] case final base?
            when merged.containsKey(base))
          base,
    };
    if (bases.isEmpty) continue;
    merged[contextId] = bases.toList()..sort();
  }
  return merged;
}

/// The isolated contexts both routing snapshots decided, sorted: [known], the
/// ones whose membership, assignments and overrides they carry, [held], those
/// of them whose policy depends on what only this native process holds, and
/// [webAppsWithoutTabs], those of the installed web apps that no tab row
/// carries.
///
/// An isolated context neither snapshot lists is unknown to the enforcers,
/// which hold its traffic and hand-offs until one does: a context with no row
/// and no record is not certified as taking the general route just because
/// nothing names a container for it.
class DecidedIsolationContexts with FastEquatable {
  final List<String> known;
  final List<String> held;

  /// The installed web apps' contexts no tab row carries, in a container or
  /// in none: launched from the home screen, nothing but the record of the
  /// install says where they belong (`InstalledWebAppStorages`). A group with
  /// a row goes by its rows alone.
  final List<String> webAppsWithoutTabs;

  DecidedIsolationContexts({
    required this.known,
    required this.held,
    this.webAppsWithoutTabs = const [],
  });

  @override
  List<Object?> get hashParameters => [known, held, webAppsWithoutTabs];
}

/// The isolated contexts decided by [tabs], [holds], [reserved] and
/// [webApps] ([DecidedIsolationContexts]):
///
/// - a context a row carries once the row has settled
///   ([IsolatedTabMembership.settled]), a row in no container included: that
///   tab was opened in none, or filed in none, and takes the general route. A
///   placeholder the tab list sync wrote decides nothing until its container
///   is resolved;
/// - a context native holds, in a container or in none (an isolated Custom
///   Tab in no container), and one an open in flight reserved ([reserved]):
///   these are also [DecidedIsolationContexts.held], as their holds end with
///   the process, a context a row carries too included, whose policy may
///   depend on a hold's container;
/// - an installed web app's ([webApps]), which native launches with no Dart
///   call: in whatever container its rows and holds put it, or in none.
DecidedIsolationContexts decideIsolationContexts({
  required Iterable<IsolatedTabMembership> tabs,
  required Iterable<IsolationHold> holds,
  required Iterable<String> reserved,
  required Iterable<String> webApps,
}) {
  final held = {
    for (final hold in holds) hold.contextId,
    ...reserved,
  }.where(isIsolatedContextId).toSet();
  final known = {
    for (final tab in tabs)
      if (tab.contextId case final contextId? when tab.settled) contextId,
    ...held,
    ...webApps,
  }.where(isIsolatedContextId).toSet();
  final carried = {for (final tab in tabs) ?tab.contextId};
  return DecidedIsolationContexts(
    known: known.toList()..sort(),
    held: held.toList()..sort(),
    webAppsWithoutTabs: {
      for (final contextId in webApps)
        if (isIsolatedContextId(contextId) && !carried.contains(contextId))
          contextId,
    }.toList()..sort(),
  );
}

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

import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:weblibre/features/proxy/data/proxy_connection.dart';

/// Why a container cannot be frozen, decided before native is asked.
enum FreezeUnavailability {
  /// The container no longer exists.
  missing,

  /// It shares the default cookie storage; freeze needs a context of its own
  /// (F9).
  needsOwnStorage,

  /// One of its isolated tabs shares its storage with a tab outside it.
  sharedStorage,

  /// The registry was found damaged and the containers are not reconstructed
  /// yet (D23).
  recoveryPending,

  /// An automatic freeze found the container without a schedule any more,
  /// or the freeze feature hidden (phase C2).
  notScheduled,

  /// Native's isolation holds could not be read, so a Custom Tab or web app
  /// window running in an isolated context of the container without a row
  /// would be missed.
  windowsUnknown,
}

/// A container refused a tab opening, duplicating or restoring into it:
/// [ContainerFrozenException], [ContainerBeingDeletedException] or
/// [ContainerRoutingNotReadyException].
sealed class ContainerRefusedTabException implements Exception {
  /// Null only for [ContainerRoutingNotReadyException] of a tab in no
  /// container.
  String? get containerId;
}

/// A tab could not move into or out of a container, an isolated tab could not
/// be created in it, or its storage identity could not change, because the
/// container is frozen or a freeze or Resume of it is running (D19 in
/// `plans/TAB_LOCK_AND_FREEZE_IMPLEMENTATION_PLAN.md`).
class ContainerFrozenException implements ContainerRefusedTabException {
  @override
  final String containerId;

  const ContainerFrozenException(this.containerId);

  @override
  String toString() =>
      'ContainerFrozenException: container $containerId is frozen';
}

/// A tab could not join a container because the container is being deleted.
///
/// Thrown by `ContainerMembershipGate.whileChanging` for the paths that add,
/// restore or move a tab into or out of a container.
class ContainerBeingDeletedException implements ContainerRefusedTabException {
  @override
  final String containerId;

  const ContainerBeingDeletedException(this.containerId);

  @override
  String toString() =>
      'ContainerBeingDeletedException: container $containerId is being deleted';
}

/// A new isolated tab did not open because the proxy extension did not take
/// up the route of the tab's new context in time: its container's
/// ([containerId]), or the one its isolation group was given (a duplicate's,
/// which may be in no container). Opened anyway, its first requests would
/// skip that proxy.
class ContainerRoutingNotReadyException
    implements ContainerRefusedTabException {
  @override
  final String? containerId;

  const ContainerRoutingNotReadyException(this.containerId);

  @override
  String toString() =>
      'ContainerRoutingNotReadyException: container $containerId has no '
      'route installed for a new isolated tab';
}

/// A tab could not be opened into a container, restored there, or moved into
/// or out of it, nor a notification of its storage delivered, because the
/// data of its storage is being deleted ("Clear data" in the container menu),
/// possibly past the clear's own bound: Gecko goes on with it. Opened or
/// moved meanwhile, the tab would lose what it stores to the clear, or take
/// the storage elsewhere while it is deleted. Lifted once Gecko confirms the
/// clear ended (`ContainerMembershipGate.holdClearing`).
class ContainerStorageClearingException
    implements ContainerRefusedTabException {
  /// Null for storage no container is known to own, whose clear an earlier
  /// Dart run started.
  @override
  final String? containerId;

  const ContainerStorageClearingException(this.containerId);

  @override
  String toString() =>
      'ContainerStorageClearingException: the data of container '
      '$containerId is still being deleted';
}

/// The phases of a frozen container's context that no freeze or Resume is
/// still writing. An isolation group whose last tab closed in one of them
/// stays restricted, and is released first by the container's Resume (D32).
const settledFreezePhases = {
  ContextFreezePhase.frozen,
  ContextFreezePhase.failed,
};

/// What came of asking to freeze a container.
sealed class ContainerFreezeOutcome {
  const ContainerFreezeOutcome();
}

/// Nothing was asked of native: [reason].
final class FreezeUnavailable extends ContainerFreezeOutcome
    with FastEquatable {
  final FreezeUnavailability reason;

  FreezeUnavailable(this.reason);

  @override
  List<Object?> get hashParameters => [reason];
}

/// Another operation on the container is running (a freeze, a Resume, a
/// deletion or a membership change); nothing was asked.
final class FreezeBusy extends ContainerFreezeOutcome {
  const FreezeBusy();
}

/// Native ran the freeze; [result] says how far it got. For messages only:
/// the gate reads its own snapshot (D27).
final class FreezeAttempted extends ContainerFreezeOutcome with FastEquatable {
  final FreezeOperationResult result;

  FreezeAttempted(this.result);

  bool get frozen =>
      result.failure == null && result.phase == ContextFreezePhase.frozen;

  @override
  List<Object?> get hashParameters => [result];
}

/// What came of asking to resume a container.
sealed class ContainerResumeOutcome {
  const ContainerResumeOutcome();
}

/// The routing of one of its contexts is not installed, so nothing was
/// lifted (D34).
final class ResumeRoutingNotReady extends ContainerResumeOutcome
    with FastEquatable {
  /// The connections those contexts route through that have no endpoint, for a
  /// screen to ask to start: a frozen container loads nothing, so no failed
  /// load would ever ask (#756). Empty when the routing is only not installed
  /// yet.
  final Set<ProxyConnectionId> connectionsDown;

  ResumeRoutingNotReady({this.connectionsDown = const {}});

  @override
  List<Object?> get hashParameters => [connectionsDown];
}

/// Resume is refused until the containers are reconstructed (D23).
final class ResumeRecoveryPending extends ContainerResumeOutcome {
  const ResumeRecoveryPending();
}

/// A deletion or a membership change of the container is running, or an
/// undo close, which the release of its empty isolation groups waits for.
final class ResumeBusy extends ContainerResumeOutcome {
  const ResumeBusy();
}

/// Nothing was lifted: native's registry could not be read, so which
/// storage the Resume would lift, and whose routes to check first (D34), is
/// not known.
final class ResumeFreezeStateUnknown extends ContainerResumeOutcome {
  const ResumeFreezeStateUnknown();
}

/// Nothing was lifted: an isolated tab of another container, which is still
/// frozen, shares storage this container holds. Lifting it would run that
/// tab. After a damaged registry, such storage is restored under one of the
/// containers only (5.6); the other is resumed first.
final class ResumeSharedWithFrozen extends ContainerResumeOutcome {
  const ResumeSharedWithFrozen();
}

/// Nothing was lifted: the data of an isolated tab's storage, whose last tab
/// closed while the container was frozen, could not be deleted first (D32).
/// Lifted with the container, its service workers and push subscriptions
/// would run again with that data. Tried again by the next Resume.
final class ResumeIsolationCleanupFailed extends ContainerResumeOutcome {
  const ResumeIsolationCleanupFailed();
}

/// Native ran the Resume; [result] says how far it got.
final class ResumeAttempted extends ContainerResumeOutcome with FastEquatable {
  final FreezeOperationResult result;

  /// When it did not finish: what the engine last acknowledged for the
  /// container, read from a snapshot taken right after (D33), so the message
  /// can say whether its activity is still blocked. Null when it resumed, or
  /// when the snapshot could not be read.
  final EngineEnforcement? enforcement;

  ResumeAttempted(this.result, {this.enforcement});

  bool get resumed =>
      result.failure == null && result.phase == ContextFreezePhase.unrestricted;

  @override
  List<Object?> get hashParameters => [result, enforcement];
}

/// Something the start-time reconciliation found that the user should hear
/// about (5.5, 5.6); translated where it is shown.
sealed class ContainerFreezeNotice {
  const ContainerFreezeNotice();
}

/// The registry was found damaged, and [count] containers were frozen to be
/// safe; each is resumed on its own (5.6).
final class ContainersFrozenToBeSafe extends ContainerFreezeNotice
    with FastEquatable {
  final int count;

  ContainersFrozenToBeSafe(this.count);

  @override
  List<Object?> get hashParameters => [count];
}

/// The registry was found damaged, and which containers are frozen could not
/// be restored yet: every container stays frozen until it is (D23).
final class FreezeRecoveryFailed extends ContainerFreezeNotice {
  const FreezeRecoveryFailed();
}

/// A navigation the user asked for did not run: its tab's storage is
/// restricted with no container to resume, as every storage is while the
/// frozen containers are restored after a damaged record (5.6).
final class NavigationWaitsForRecovery extends ContainerFreezeNotice {
  const NavigationWaitsForRecovery();
}

/// A navigation the user asked for in a sleeping tab did not run: the tab's
/// proxy routing is not ready, so it stays asleep rather than load another
/// way (D34).
final class NavigationWaitsForRouting extends ContainerFreezeNotice {
  const NavigationWaitsForRouting();
}

/// An undo close did not bring a tab back: the storage it ran in waits for
/// its site data to be deleted (`releasing`), which every start retries.
final class UndoWaitsForSiteDataDeletion extends ContainerFreezeNotice {
  const UndoWaitsForSiteDataDeletion();
}

/// Deleting [containerIds] did not finish before WebLibre was closed; they
/// are still there, as they were before (5.5).
final class ContainerDeletionNotFinished extends ContainerFreezeNotice
    with FastEquatable {
  final List<String> containerIds;

  ContainerDeletionNotFinished(this.containerIds);

  @override
  List<Object?> get hashParameters => [containerIds];
}

/// Resume pressed on the frozen placeholder of [tabId] did not finish for
/// [containerId]: [outcome] says why. The placeholder is native and has no
/// message of its own (5.5).
final class ResumeNotFinished extends ContainerFreezeNotice with FastEquatable {
  final String tabId;
  final String containerId;
  final ContainerResumeOutcome outcome;

  ResumeNotFinished(this.tabId, this.containerId, this.outcome);

  @override
  List<Object?> get hashParameters => [tabId, containerId, outcome];
}

/// A web notification the user tapped was dismissed: the site's data that its
/// storage holds waits to be deleted (`releasing`, `orphaned`), so no
/// container is left to resume, or it is an isolation group with no tab left
/// that a Resume of its container deletes; nothing could open it (E12).
final class NotificationSiteDataBeingDeleted extends ContainerFreezeNotice {
  const NotificationSiteDataBeingDeleted();
}

/// A web notification the user tapped was dismissed: it came from the storage
/// of a container that was deleted with its site data kept, which has no
/// route of its own any more (E12).
final class NotificationContainerDeleted extends ContainerFreezeNotice {
  const NotificationContainerDeleted();
}

/// A web notification the user tapped did not open: its storage is frozen,
/// and no screen could ask to resume it, or native refused the click although
/// Dart's copy of the registry said nothing about it (E12). The notification
/// stays, and a second tap asks "Resume and open?".
final class NotificationContainerFrozen extends ContainerFreezeNotice {
  const NotificationContainerFrozen();
}

/// A web notification the user tapped did not open: the data of its storage
/// is being deleted ("Clear data" of its container), and its worker would
/// wake in storage Gecko is deleting. The notification stays, to be tapped
/// again once that is done.
final class NotificationStorageClearing extends ContainerFreezeNotice {
  const NotificationStorageClearing();
}

/// A web notification the user tapped did not open: the proxy routing of its
/// storage is not ready, and the site's service worker is not woken without
/// it (E12, D34). The notification stays, to be tapped again.
final class NotificationWaitsForRouting extends ContainerFreezeNotice {
  const NotificationWaitsForRouting();
}

/// A web notification the user tapped did not open: it came from an isolation
/// group that has no tab left, which routing then sends the general way
/// rather than its container's, and the two differ (E12). The notification
/// stays.
final class NotificationGroupWithoutRoute extends ContainerFreezeNotice {
  const NotificationGroupWithoutRoute();
}

/// A page the user opened was not opened in the container its site is
/// assigned to, or the one it was opened into without a screen of its own (a
/// search from a page's text selection, say), which refused it ([refusal]).
/// Nothing opened in its place.
final class PageNotOpened extends ContainerFreezeNotice {
  final ContainerRefusedTabException refusal;

  const PageNotOpened(this.refusal);
}

/// Whether a web notification's service worker may be woken in its storage,
/// which a freeze may restrict (E12), and why not.
enum StorageOpening {
  /// Not restricted, or resumed after the user said yes.
  open,

  /// Stays frozen: the user cancelled, no screen could ask (the user is told
  /// once one is up), or the Resume did not finish. The notification stays,
  /// to be tapped again.
  declined,

  /// The storage's data waits to be deleted, with no container to resume, or
  /// is deleted by the Resume (an isolation group nothing uses). The user was
  /// told, and the notification has nothing left to open.
  dataBeingDeleted,

  /// Every storage is restricted while the frozen containers are restored
  /// after a damaged record (5.6). The user was told; the notification stays.
  waitsForRecovery,
}

/// How far restoring the frozen containers after a damaged registry got
/// (D23), for the Containers screen.
enum FreezeRecoveryStatus {
  /// Not in recovery, or not known yet.
  none,

  /// In recovery; restoring is under way or not started.
  restoring,

  /// In recovery, and the last attempt to restore did not finish.
  failed,
}

/// A navigation the user asked for in a tab of a frozen container, or a page
/// the user opened that its frozen container would refuse, held until the
/// user answers "Resume {container} and open?" (5.2.1, D31).
///
/// Answered by exactly one screen
/// (`ContainerFreezeService.answerResumeAndOpenWith`).
final class ResumeAndOpenRequest {
  /// The container the question names: for a tab, the one whose freeze
  /// holds its storage, as its placeholder names it, which need not be the
  /// container it is filed under (5.6).
  final String containerId;

  /// The tab to wake with the container; null when the page opens in a new
  /// tab once it is resumed.
  final String? tabId;

  /// Whether the container is resumed for a tab to move into or out of it,
  /// rather than for a page to open there: the question says "move".
  final bool moveTab;
  final Completer<bool> _answer = Completer();

  ResumeAndOpenRequest({
    required this.containerId,
    this.tabId,
    this.moveTab = false,
  });

  /// Completes with the answer: whether the container was resumed.
  Future<bool> get answered => _answer.future;

  /// Answers it: [resumed] lets the navigation run; false leaves the
  /// container frozen and drops it.
  void complete({required bool resumed}) {
    if (!_answer.isCompleted) _answer.complete(resumed);
  }
}

/// One container's freeze as the user sees it: the phase its contexts are in
/// and what the engine last acknowledged (3.3).
final class ContainerFreezeView with FastEquatable {
  final ContextFreezePhase phase;
  final EngineEnforcement enforcement;
  final LifecycleOperationState operation;
  final bool recovered;
  final int undeliveredPushCount;

  ContainerFreezeView({
    required this.phase,
    required this.enforcement,
    required this.operation,
    required this.recovered,
    required this.undeliveredPushCount,
  });

  /// The views of every container [snapshot]'s records hold, as native
  /// aggregates them ([OwnerFreezeState]).
  static Map<String, ContainerFreezeView> fromSnapshot(
    LifecycleSnapshot snapshot,
  ) => {
    for (final owner in snapshot.owners)
      owner.ownerId: ContainerFreezeView(
        phase: owner.phase,
        enforcement: owner.enforcement,
        operation: owner.operation,
        recovered: owner.recovered,
        undeliveredPushCount: owner.undeliveredPushCount,
      ),
  };

  /// Shown as frozen: frozen, or a freeze or Resume of it is running or did
  /// not finish. A container whose deletion is under way is not. Native
  /// reports no container in the other phases.
  bool get showsFrozen => switch (phase) {
    ContextFreezePhase.freezing ||
    ContextFreezePhase.frozen ||
    ContextFreezePhase.failed ||
    ContextFreezePhase.resuming => true,
    ContextFreezePhase.unrestricted ||
    ContextFreezePhase.deletionPending ||
    ContextFreezePhase.releasing ||
    ContextFreezePhase.orphaned => false,
  };

  @override
  List<Object?> get hashParameters => [
    phase,
    enforcement,
    operation,
    recovered,
    undeliveredPushCount,
  ];
}

/// How far a freeze's teardown got (barrier 4): [done] of [total] tabs.
final class FreezeProgress with FastEquatable {
  final int done;
  final int total;

  FreezeProgress({required this.done, required this.total});

  @override
  List<Object?> get hashParameters => [done, total];
}

/// Site data still waiting to be deleted (5.5, D32): a container's contexts
/// whose release has not finished, or one orphaned context. Each stays
/// restricted until "Delete data" or a later start releases it.
///
/// The container is usually deleted ([ownerExists] false). One that still
/// exists has isolation groups whose last tab closed and whose release did
/// not finish; it is not frozen for that.
final class PendingSiteData with FastEquatable {
  /// The container's id; null for an orphaned context, whose container is
  /// unknown.
  final String? ownerId;
  final List<String> contextIds;

  /// Found without a container by the owner reconciliation; deleted only when
  /// the user asks.
  final bool orphaned;

  /// Whether the container [ownerId] still exists.
  final bool ownerExists;

  /// The existing container's name, as stored.
  final String? ownerName;

  PendingSiteData({
    required this.ownerId,
    required this.contextIds,
    required this.orphaned,
    this.ownerExists = false,
    this.ownerName,
  });

  @override
  List<Object?> get hashParameters => [
    ownerId,
    contextIds,
    orphaned,
    ownerExists,
    ownerName,
  ];
}

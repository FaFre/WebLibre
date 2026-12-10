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

import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/features/app_links/domain/services/app_link_policy_replication.dart';
import 'package:weblibre/features/geckoview/domain/providers.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/proxy_settings_replication.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/services/startup_browsing_data_cleanup.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/isolation_context.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_membership_gate.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/pending_isolation_contexts.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/storage_owners.dart';
import 'package:weblibre/features/proxy/domain/services/container_routing_snapshot.dart';
import 'package:weblibre/features/proxy/domain/services/tab_routing.dart';
import 'package:weblibre/features/user/domain/repositories/proxy_routing_settings.dart';
import 'package:weblibre/features/web_push/domain/providers.dart';

part 'web_notification_click.g.dart';

const _routeEquality = ListEquality<String>();

/// The hold for the window a click's service worker may open, and the
/// container it holds the storage in (`_holdForWindow`).
typedef _WindowHold = ({
  IsolationContextReservation reservation,
  ContainerData owner,
});

/// How long a tap's delivery and release wait for native's answer
/// ([WebNotificationClickService]): past it, the answer counts as lost.
@Riverpod(keepAlive: true)
Duration notificationClickReplyWait(Ref ref) => const Duration(seconds: 5);

/// Delivers a tap on a web notification to Gecko (E12).
///
/// A tap starts in native (`NotificationActivity`), which decides whether the
/// process serves the notification's profile, parks the tap and brings
/// WebLibre to the front. This picks it up once the engine is up and whenever
/// WebLibre comes back to the front (the process may have been running, so no
/// start announces it), and hands it to Gecko only when the routing is ready
/// for the storage it came from: the click wakes the site's service worker in
/// that storage, whose network traffic must take that container's route and
/// never a direct one. Gecko then runs the site's `notificationclick`
/// handler, whose `clients.openWindow()` opens a tab in the same storage
/// through native's service worker delegate.
///
/// A storage a freeze restricts is asked about first ("Resume {container} and
/// open?", [ContainerFreezeService.resumeStorageToOpen]). Like a tab the user
/// opens, a tap waits for the startup cleanup of browsing data
/// ([StartupBrowsingDataCleanup]). A tap that is not delivered is released to
/// native, which keeps its notification showing, except for one whose
/// storage's data is being deleted or whose container was deleted; the user
/// is told why it did not open ([ContainerFreezeNotices]), and a tap that
/// fails is released all the same.
///
/// keepAlive and started from main.dart: a tap has to be answered whatever
/// screen is up.
@Riverpod(keepAlive: true)
class WebNotificationClickService extends _$WebNotificationClickService {
  var _running = false;
  var _again = false;

  GeckoPushService get _push => ref.read(pushServiceProvider);

  ContainerFreezeNotices get _notices =>
      ref.read(containerFreezeNoticesProvider.notifier);

  @override
  void build() {
    ref.listen(engineReadyStateProvider, (previous, ready) {
      if (ready) {
        logger.d('Looking for web notification taps: the engine is ready');
        unawaited(deliverWaitingClicks());
      }
    }, fireImmediately: true);

    final appLifecycle = AppLifecycleListener(
      onResume: () {
        final ready = ref.read(engineReadyStateProvider);
        logger.d(
          'Looking for web notification taps: WebLibre resumed'
          '${ready ? '' : ', but the engine is not ready'}',
        );
        if (ready) unawaited(deliverWaitingClicks());
      },
    );
    ref.onDispose(appLifecycle.dispose);
  }

  /// Takes every waiting tap, oldest first, and delivers each. A call while one
  /// is running makes it look again once it is done, so a tap that lands after
  /// the last take is not left until the next time WebLibre resumes.
  Future<void> deliverWaitingClicks() async {
    if (_running) {
      logger.d(
        'Web notification taps are being delivered; looking again after',
      );
      _again = true;
      return;
    }
    _running = true;
    try {
      do {
        _again = false;
        await _deliverAll();
      } while (_again);
    } finally {
      _running = false;
    }
  }

  Future<void> _deliverAll() async {
    while (true) {
      final NotificationClickHandoff? click;
      try {
        click = await _push.takeNotificationClick();
      } catch (error, stackTrace) {
        // Tried again the next time a tap is looked for.
        logger.e(
          'Could not take a web notification tap',
          error: error,
          stackTrace: stackTrace,
        );
        return;
      }
      if (click == null) return;

      // Native logs the park under the same id, and a tap it drops instead
      // of handing over.
      logger.i('Delivering web notification tap ${click.clickId}');
      try {
        await _deliver(click);
      } catch (error, stackTrace) {
        // One tap that fails does not hold back the ones behind it, and is
        // not left held by native: released, its notification stays, to be
        // tapped again.
        logger.e(
          'Could not deliver a web notification tap',
          error: error,
          stackTrace: stackTrace,
        );
        await _releaseAfterFailure(click);
      }
    }
  }

  Future<void> _deliver(NotificationClickHandoff click) async {
    // The default storage is never restricted by a freeze.
    final contextId = click.contextId;
    if (contextId != null) {
      final opening = await ref
          .read(containerFreezeServiceProvider.notifier)
          .resumeStorageToOpen(contextId);
      switch (opening) {
        case StorageOpening.open:
          break;
        case StorageOpening.declined || StorageOpening.waitsForRecovery:
          await _release(click, dismissNotification: false);
          return;
        case StorageOpening.dataBeingDeleted:
          // Nothing is left for the notification to open.
          await _release(click, dismissNotification: true);
          return;
      }
    }

    // The window the click's service worker may open runs in the storage
    // before its row carries the storage, and meanwhile the hold of a tab
    // that closed in it can end. So an isolated storage in a container is
    // held in that container for the window, as every open holds its tab's
    // ([PendingIsolationContexts.reserveClick]), before its route is
    // checked: the route checked is then the one the hold keeps.
    final _WindowHold? held;
    try {
      held = await _holdForWindow(click);
    } on ContainerBeingDeletedException {
      await _refuse(click, _Refusal.containerBeingDeleted);
      return;
    } on ContainerFrozenException {
      await _refuse(click, _Refusal.storageRestricted);
      return;
    } on ContainerStorageClearingException {
      await _refuse(click, _Refusal.storageClearing);
      return;
    }
    var handedOver = _HandOver.refused;
    try {
      handedOver = await _checkAndHandOver(click, held);
    } finally {
      if (held != null) {
        final reservation = held.reservation;
        final pending = ref.read(pendingIsolationContextsProvider.notifier);
        switch (handedOver) {
          // Delivered, or perhaps: a lost answer says nothing of what
          // native did, and a window it opened would lose its hold. Native
          // opens none once the window time has passed, and the wait then
          // reads which one it recorded.
          case _HandOver.delivered || _HandOver.uncertain:
            pending.awaitClickWindow(
              reservation,
              Duration(milliseconds: click.windowMillis),
            );
          case _HandOver.refused:
            pending.release(reservation);
        }
      }
    }
  }

  /// The hold for the window [click]'s service worker may open, and the
  /// container it holds the storage in: the container the storage belongs
  /// to, whose every rule the window then takes until its row carries the
  /// storage. For a group with no tab left that is only one its containers
  /// name alone ([StorageOwners.containerOwning]): a hold into a guess would
  /// route the group as that container before the tap is checked. Null for a
  /// storage that needs none: one that is not isolated (a container's own
  /// storage is its container's for as long as the container lives), a
  /// private one, which takes the private route, or an
  /// isolated one in no container, which takes the general route already
  /// while its group has a tab. One whose group has none is decided by
  /// nothing ([isContextKnown]), and its click is refused
  /// ([_StorageRoute.routeIn]).
  ///
  /// Held while no freeze, Resume or deletion of the container runs, and
  /// none starts meanwhile ([ContainerMembershipGate.whileChanging]): one
  /// ends the windows of the clicks held into the container before it reads
  /// what runs there, and would miss this one. Throws
  /// [ContainerBeingDeletedException] or [ContainerFrozenException] while one
  /// runs, or the container is frozen, and as
  /// [PendingIsolationContexts.reserve] does when native does not hold it.
  Future<_WindowHold?> _holdForWindow(NotificationClickHandoff click) async {
    if (!isIsolatedContextId(click.contextId)) return null;
    final owner = await _ownerOf(click);
    if (owner == null) return null;
    // A membership change: refused while the container is frozen, or being
    // frozen or resumed, as well as while it is being deleted.
    final reservation = await ref
        .read(containerMembershipGateProvider.notifier)
        .whileChanging(
          [owner.id],
          () => ref
              .read(pendingIsolationContextsProvider.notifier)
              .reserveClick(click.contextId!, owner.id),
          kind: ContainerChange.membership,
          refusedWhileClearing: true,
          contextIds: [click.contextId],
        );
    return (reservation: reservation, owner: owner);
  }

  /// Checks the route [click]'s storage has to take and hands [click] to
  /// Gecko on it, with the hold [held] when it has one.
  Future<_HandOver> _checkAndHandOver(
    NotificationClickHandoff click,
    _WindowHold? held,
  ) async {
    final contextId = click.contextId;
    final routingContext = tabRoutingContextId(
      contextId: contextId,
      isPrivate: click.private,
    );
    final tabs = ref.read(tabRepositoryProvider.notifier);
    // The hold's policy first: the readiness check below reads the route
    // Gecko enforces, and until the snapshot with the hold is installed that
    // is the one the storage had without it. A group with no tab left
    // inherits the general route then, which may be blocked while the hold
    // gives it its container's direct one: the tap would be refused, and the
    // hold released, for a route it was not going to take.
    if (held case (:final reservation, :final owner)
        when !await tabs.ensureIsolationRoutesInstalled([
          reservation.contextId,
        ], owner)) {
      await _refuse(click, _Refusal.routeNotEnforced);
      return _HandOver.refused;
    }
    if (!await tabs.ensureRoutingReadyForContexts([routingContext])) {
      // Never delivered without a route: the worker would reach the network
      // some other way. The notification stays showing.
      await _refuse(click, _Refusal.routingNotReady);
      return _HandOver.refused;
    }
    // As for a tab the user opens: the startup cleanup deletes the previous
    // session's cookies and site data, which the woken worker would otherwise
    // still use, or lose what it writes now. A cold start's tap can come
    // before the browser screen starts the cleanup, and the wait only waits
    // for one that began.
    final cleanup = ref.read(startupBrowsingDataCleanupProvider.notifier);
    unawaited(cleanup.start());
    await cleanup.waitUntilDone();

    // The hold's whole policy, as for a tab opened into the container: the
    // proxy extension routes the storage as the container, its direct scope
    // and strict rule included, and native protects its app links as the
    // container's. An older snapshot's general route can carry the same
    // proxies while the rest is still on its way, and the window may load
    // its page the moment the click is delivered. Again after every wait
    // (above, it was waited for before the readiness check), and checked
    // again at the hand-over.
    if (held case (:final reservation, :final owner)
        when !await tabs.ensureIsolationRoutesInstalled([
          reservation.contextId,
        ], owner)) {
      await _refuse(click, _Refusal.routeNotEnforced);
      return _HandOver.refused;
    }

    // Last, after every wait: the route Gecko enforces for the storage right
    // now is the one it has to take, read from the snapshot it acknowledged.
    // The readiness check above only said that the route Gecko held then
    // could carry traffic, and a direct one can, also in a snapshot older
    // than the routing Dart computes. Native then checks that the route can
    // carry traffic, with its own verdict.
    final storageRoute = await _storageRoute(click, routingContext);
    if (storageRoute == null) {
      await _refuse(click, _Refusal.containerDeleted);
      return _HandOver.refused;
    }
    final routing = ref.read(containerRoutingSnapshotProvider);
    if (routing == null) {
      await _refuse(click, _Refusal.routingNotComputed);
      return _HandOver.refused;
    }
    if (storageRoute.routeIn(routing) == null) {
      await _refuse(click, _Refusal.groupWithoutRoute);
      return _HandOver.refused;
    }
    // A tap that took a hold waits for the snapshot computed with it: the
    // hold lists the storage as held, which changes the snapshot and not its
    // route when a tab of it is open. An older snapshot passes the route
    // check, and native, which has acknowledged the new one by the time the
    // tap arrives, refuses a tap checked in the old one's generation.
    final replication = ref.read(proxySettingsReplicationProvider.notifier);
    final withHold = held != null;
    if (!await replication.waitUntilInstalled(
      (installed) => _enforces(installed, storageRoute, withHold: withHold),
      timeout: _routeInstallWait,
    )) {
      await _refuse(click, _Refusal.routeNotEnforced);
      return _HandOver.refused;
    }

    // The last read and the hand-over hold the storage's container against
    // a freeze, Resume or deletion ([ContainerMembershipGate.whileChanging]),
    // which would end its ownership or policy between them: a deletion with
    // the site data kept leaves a container's own storage on the general
    // route, which may carry the same proxies, and no hold refuses its
    // window. One that ran before ended the windows of the clicks delivered
    // there already.
    final owner = held?.owner ?? await _ownerOf(click);
    try {
      return await ref
          .read(containerMembershipGateProvider.notifier)
          .whileChanging(
            [owner?.id],
            () => _checkAgainAndHandOver(
              click,
              storageRoute,
              routingContext,
              held,
            ),
            kind: ContainerChange.membership,
            // Its worker would wake in storage Gecko is deleting.
            refusedWhileClearing: true,
            contextIds: [if (!click.private) click.contextId],
          );
    } on ContainerBeingDeletedException {
      await _refuse(click, _Refusal.containerBeingDeleted);
      return _HandOver.refused;
    } on ContainerFrozenException {
      await _refuse(click, _Refusal.storageRestricted);
      return _HandOver.refused;
    } on ContainerStorageClearingException {
      await _refuse(click, _Refusal.storageClearing);
      return _HandOver.refused;
    }
  }

  /// The container [click]'s storage belongs to, null for one in none, and
  /// for the default and private storages.
  Future<ContainerData?> _ownerOf(NotificationClickHandoff click) async {
    final contextId = click.contextId;
    if (contextId == null || click.private) return null;
    return await ref
        .read(storageOwnersProvider.notifier)
        .containerOwning(contextId);
  }

  /// The end of [_checkAndHandOver], holding the storage's container.
  Future<_HandOver> _checkAgainAndHandOver(
    NotificationClickHandoff click,
    _StorageRoute storageRoute,
    String routingContext,
    _WindowHold? held,
  ) async {
    // The storage itself, also for a container that no longer owns it: the
    // clear of a container's storage deletes its isolation groups' data too
    // (`ContainerMembershipGate.holdClearing`).
    if (click.contextId case final contextId?
        when !click.private &&
            ref
                    .read(containerMembershipGateProvider.notifier)
                    .clearOf(contextId) !=
                null) {
      await _refuse(click, _Refusal.storageClearing);
      return _HandOver.refused;
    }
    // Who owns the storage, and whether its group has tabs, can change while
    // the tap waits: a container deleted with its site data kept leaves the
    // storage on the general route, which the wait above then accepts. Read
    // again, after the generation the route was found in: what changes after
    // this read changes the routing, and native refuses a click for a
    // generation it no longer holds. The generation is one whose snapshot
    // gives the storage its whole policy as computed now, and for a tap with
    // a hold is the snapshot computed now ([_enforces]).
    final withHold = held != null;
    final generation = _enforcedGeneration(storageRoute, withHold: withHold);
    final current = await _storageRoute(click, routingContext);
    if (current == null) {
      await _refuse(click, _Refusal.containerDeleted);
      return _HandOver.refused;
    }
    if (generation == null ||
        _enforcedGeneration(current, withHold: withHold) != generation) {
      await _refuse(click, _Refusal.routingMovedOn);
      return _HandOver.refused;
    }
    // And native's app-link protection for the hold's storage as computed
    // now: a change of it during the waits would otherwise judge the
    // window's first navigation by the old one.
    if (held case (:final reservation, owner: _)
        when !ref
            .read(appLinkPolicyReplicationProvider.notifier)
            .coversContext(reservation.contextId)) {
      await _refuse(click, _Refusal.routingMovedOn);
      return _HandOver.refused;
    }

    // Read under the gate as well: the window's tab has no row until Dart
    // files it, and an isolated storage's context is no container's own, so
    // native would let its first visit through. Either reading excluding it
    // keeps it out: a dropped visit can be made again, a recorded one stays.
    final owner = await _ownerOf(click);
    final excludeFromHistory =
        (held?.owner.metadata.excludeFromHistory ?? false) ||
        (owner?.metadata.excludeFromHistory ?? false);

    return await _handOver(
      click,
      generation,
      holdId: held?.reservation.holdId,
      ownerId: held?.owner.id,
      excludeFromHistory: excludeFromHistory,
      // Where the window's tab is filed, carried to its tab-added event
      // (`TabRepository.handleTabAdded`); asked again by native for its
      // history exclusion as the window opens.
      windowOwnerId: held?.owner.id ?? owner?.id,
    );
  }

  /// Hands [click] to Gecko, for the routing [generation] its route was
  /// checked in, with the hold [holdId] for its window, and handles native's
  /// answer. Uncertain when the answer is lost, or the call fails: native
  /// may have delivered it, and the tap is released as after any failure.
  Future<_HandOver> _handOver(
    NotificationClickHandoff click,
    int generation, {
    required String? holdId,
    required String? ownerId,
    required bool excludeFromHistory,
    required String? windowOwnerId,
  }) async {
    final NotificationClickOutcome outcome;
    try {
      // Bounded: a reply that never comes would hold back every tap behind
      // this one, and the wait for its window, which ends its hold.
      outcome = await _push
          .deliverNotificationClick(
            click.clickId,
            routingGeneration: generation,
            holdId: holdId,
            excludeFromHistory: excludeFromHistory,
            ownerContainerId: windowOwnerId,
          )
          .timeout(ref.read(notificationClickReplyWaitProvider));
    } catch (error, stackTrace) {
      logger.e(
        'Could not deliver a web notification tap, which Gecko may have '
        'been given',
        error: error,
        stackTrace: stackTrace,
      );
      await _releaseAfterFailure(click);
      return _HandOver.uncertain;
    }
    switch (outcome) {
      case NotificationClickOutcome.delivered:
        logger.i('Web notification tap ${click.clickId} delivered');
        return _HandOver.delivered;
      case NotificationClickOutcome.contextClearing:
        // Native's own record of the clear, which this run may not have:
        // one started before it, or a moment ago.
        await _refuse(click, _Refusal.storageClearing);
      case NotificationClickOutcome.contextRestricted:
        // The registry says what Dart's copy of it did not: read again, so
        // that the next tap asks to resume.
        await ref.read(containerMembershipGateProvider.notifier).refresh();
        await _refuse(click, _Refusal.storageRestricted);
      case NotificationClickOutcome.routeUnavailable:
        await _refuse(click, _Refusal.routeUnavailable);
      case NotificationClickOutcome.routingChanged:
        logger.i(
          'Web notification tap was checked in routing generation $generation',
        );
        await _refuse(click, _Refusal.routingChanged);
      case NotificationClickOutcome.superseded:
        logger.i(
          'Web notification tap not delivered: its notification was replaced '
          'or closed',
        );
      case NotificationClickOutcome.notFound:
        logger.w('Web notification tap not delivered: native lost it');
      case NotificationClickOutcome.engineUnavailable:
        logger.w('Web notification tap not delivered: no engine yet');
        await _release(click, dismissNotification: false);
      case NotificationClickOutcome.windowHoldEnded:
        // A freeze or deletion of the container ended the hold since it was
        // taken.
        final gate = ref.read(containerMembershipGateProvider.notifier);
        final deleted =
            (ownerId != null && gate.isBeingDeleted(ownerId)) ||
            await _ownerOf(click) == null;
        await _refuse(
          click,
          deleted ? _Refusal.containerBeingDeleted : _Refusal.storageRestricted,
        );
    }
    return _HandOver.refused;
  }

  /// How long a tap waits for Gecko to enforce the route its storage has to
  /// take: about one push of the routing.
  static const _routeInstallWait = Duration(seconds: 5);

  /// Whether [installed], a snapshot Gecko acknowledged, routes the storage
  /// the way [storage] says it has to be routed by the routing Dart
  /// computes now, not by the one it computed when the tap started waiting: a
  /// change meanwhile (the user switched from direct to a proxy, say) would
  /// otherwise be met by the acknowledgement of the push it replaced.
  ///
  /// [withHold] for a tap that holds its storage for the window: [installed]
  /// has to be the snapshot Dart computes now, which has the hold, also when
  /// an older one gives the storage the same policy. Native refuses a tap
  /// checked in a generation older than the one it acknowledged, and Dart
  /// learns of an acknowledgement only after native.
  bool _enforces(
    ContainerRoutingSnapshot installed,
    _StorageRoute storage, {
    required bool withHold,
  }) {
    final current = ref.read(containerRoutingSnapshotProvider);
    if (current == null) return false;
    if (withHold && installed != current) return false;
    final route = storage.routeIn(current);
    final context = storage.routingContext;
    return route != null &&
        isContextKnown(installed, context) &&
        _routeEquality.equals(
          effectiveRelationFor(installed, context),
          route,
        ) &&
        // The rest of the storage's policy that snapshot carries, as a
        // tab's open checks it
        // (`ProxySettingsReplication.waitUntilContextRouted`).
        sameContextRules(installed, current, context);
  }

  /// The generation of the snapshot Gecko acknowledged, while it routes
  /// [storage] as it has to be routed ([_enforces], [withHold] as there);
  /// null otherwise.
  int? _enforcedGeneration(_StorageRoute storage, {required bool withHold}) =>
      ref
          .read(proxySettingsReplicationProvider.notifier)
          .installedGenerationIf(
            (installed) => _enforces(installed, storage, withHold: withHold),
          );

  /// What decides the route the storage of [click] has to take, whose
  /// routing context is [routingContext]: read once, and applied to every
  /// routing snapshot ([_StorageRoute.routeIn]). Null for the storage of a
  /// deleted container whose site data was kept: routing has no route of its
  /// own for it any more and sends it the general way, which is not the one
  /// its pages took.
  ///
  /// Routing derives an isolation group's route from its tabs, so a group
  /// with none left (a web app window keeps it) takes the general route; the
  /// containers of its last tabs are what it has to be checked against
  /// ([StorageOwners.lastContainersOf]), unless the user set the group a
  /// route of its own. A private tap takes the private route, whatever its
  /// storage.
  Future<_StorageRoute?> _storageRoute(
    NotificationClickHandoff click,
    String routingContext,
  ) async {
    final owners = ref.read(storageOwnersProvider.notifier);
    final contextId = click.contextId;
    if (contextId == null || click.private) {
      return _StorageRoute(routingContext);
    }
    if (!isIsolatedContextId(contextId)) {
      return await owners.containerOwning(contextId) == null
          ? null
          : _StorageRoute(routingContext);
    }
    if (await owners.hasTabs(contextId)) return _StorageRoute(routingContext);
    final ownRoute = ref
        .read(proxyRoutingSettingsWithDefaultsProvider)
        .isolationContextRoutes
        .containsKey(contextId);
    if (ownRoute) return _StorageRoute(routingContext);
    return _StorageRoute.tablessGroup(
      routingContext,
      await owners.lastContainersOf(contextId),
    );
  }

  /// Ends [click] without delivering it because of [refusal], and tells the
  /// user why.
  Future<void> _refuse(NotificationClickHandoff click, _Refusal refusal) async {
    logger.w('Web notification tap not delivered: ${refusal.reason}');
    _notices.add(refusal.notice);
    await _release(click, dismissNotification: refusal.dismissesNotification);
  }

  /// Ends [click] without delivering it. Native keeps its notification
  /// showing unless [dismissNotification]; a click it has already lost needs
  /// nothing.
  Future<void> _release(
    NotificationClickHandoff click, {
    required bool dismissNotification,
  }) => _push
      .releaseNotificationClick(
        click.clickId,
        dismissNotification: dismissNotification,
      )
      .timeout(ref.read(notificationClickReplyWaitProvider));

  /// [_release] of a tap whose delivery failed somewhere, the notification
  /// kept. A tap native already let go of (delivered, or released before the
  /// failure) needs nothing, and native says so by doing nothing.
  Future<void> _releaseAfterFailure(NotificationClickHandoff click) async {
    try {
      await _release(click, dismissNotification: false);
    } catch (error, stackTrace) {
      logger.e(
        'Could not release a web notification tap',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}

/// Why a tap was not delivered: logged with [reason], told to the user with
/// [notice], and released to native, which keeps its notification showing
/// unless [dismissesNotification].
enum _Refusal {
  routingNotReady(
    'no route is ready for its storage',
    notice: NotificationWaitsForRouting(),
  ),
  routingNotComputed(
    'the routing is not computed yet',
    notice: NotificationWaitsForRouting(),
  ),
  groupWithoutRoute(
    "its isolation group has no tab left and would not take its "
    "container's route",
    notice: NotificationGroupWithoutRoute(),
  ),
  routeNotEnforced(
    'Gecko does not enforce the route it has to take',
    notice: NotificationWaitsForRouting(),
  ),
  routingMovedOn(
    'Gecko does not enforce the route it has to take now',
    notice: NotificationWaitsForRouting(),
  ),

  /// Its storage's container is being deleted: its window's hold would go
  /// with it.
  containerBeingDeleted(
    'its container is being deleted',
    notice: NotificationContainerDeleted(),
  ),

  /// Its storage's container was deleted with its site data kept: no
  /// container is left to route it, and none will be.
  containerDeleted(
    'its container was deleted',
    notice: NotificationContainerDeleted(),
    dismissesNotification: true,
  ),

  /// The data of its storage is being deleted ("Clear data" of its
  /// container): its worker would wake in storage Gecko is deleting. The
  /// notification stays.
  storageClearing(
    'the data of its storage is being deleted',
    notice: NotificationStorageClearing(),
  ),

  // Native's answers to the hand-over.
  storageRestricted(
    'its storage is restricted',
    notice: NotificationContainerFrozen(),
  ),
  routeUnavailable(
    'the route Gecko enforces for it cannot carry traffic',
    notice: NotificationWaitsForRouting(),
  ),
  routingChanged(
    'the routing changed after it was checked',
    notice: NotificationWaitsForRouting(),
  );

  const _Refusal(
    this.reason, {
    required this.notice,
    this.dismissesNotification = false,
  });

  final String reason;
  final ContainerFreezeNotice notice;
  final bool dismissesNotification;
}

/// How the route a tap's storage has to take follows from a routing
/// snapshot ([WebNotificationClickService._storageRoute]).
final class _StorageRoute {
  _StorageRoute(this.routingContext)
    : _groupWithoutTabs = false,
      _lastContainers = null;

  /// An isolation group with no tab left and no route the user set on it,
  /// whose route routing no longer derives from its container.
  /// [lastContainers] are the containers of its last tabs, null for tabs in
  /// none; null when they are not known.
  _StorageRoute.tablessGroup(
    this.routingContext,
    List<ContainerData?>? lastContainers,
  ) : _groupWithoutTabs = true,
      _lastContainers = lastContainers;

  final String routingContext;
  final bool _groupWithoutTabs;
  final List<ContainerData?>? _lastContainers;

  /// The proxies the storage has to take as [routing] says; null when it
  /// would take another, so its worker must not be woken, and when [routing]
  /// decided nothing for an isolated storage ([isContextKnown]): a group with
  /// no tab and no hold, whose traffic the extension holds.
  ///
  /// Otherwise only an isolation group with no tab and no route the user set
  /// on it can be refused: it goes through only when the route of every one
  /// of its last containers is the route it takes now. When they differ, the
  /// route the group had while it had tabs is not the one it takes now. A
  /// group whose last containers are not known is refused.
  ///
  /// A relation [routing] has for such a group does not exempt it: it comes
  /// from a hold into one of its containers, the tap's own included, and the
  /// other containers may take another route.
  List<String>? routeIn(ContainerRoutingSnapshot routing) {
    // Not decided at all, which is not the general route.
    if (!isContextKnown(routing, routingContext)) return null;
    final route = effectiveRelationFor(routing, routingContext);
    if (!_groupWithoutTabs) return route;
    final containers = _lastContainers;
    if (containers == null) return null;
    final sameRoute = containers.every(
      (container) => _routeEquality.equals(
        effectiveRelationFor(
          routing,
          container?.metadata.contextualIdentity ?? generalContextId,
        ),
        route,
      ),
    );
    return sameRoute ? route : null;
  }
}

/// What came of handing a tap to Gecko
/// ([WebNotificationClickService._checkAndHandOver]).
enum _HandOver {
  delivered,

  /// Not delivered: refused, here or by native.
  refused,

  /// Native's answer was lost, or the call failed: it may have been
  /// delivered.
  uncertain,
}

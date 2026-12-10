/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

import 'package:flutter/services.dart';
import 'package:flutter_mozilla_components/src/pigeons/gecko.g.dart';
import 'package:rxdart/rxdart.dart';

/// Service for UnifiedPush-backed web push.
///
/// Web push is delivered by a separate distributor app (ntfy, Sunup, …) that the
/// user selects. With no distributor selected nothing can be delivered, so the
/// distributor selection doubles as the on/off switch for web push.
///
/// Subscriptions are exposed read-only: Gecko owns the subscription state and
/// offers no app-facing channel to revoke one, so removal must go through the
/// site's notification permission.
class GeckoPushService extends GeckoPushEvents {
  final GeckoPushApi _api;
  final BinaryMessenger? _defaultBinaryMessenger;
  final String _defaultMessageChannelSuffix;

  final _statusSubject = PublishSubject<PushStatus>();
  BinaryMessenger? _eventBinaryMessenger;
  String _eventMessageChannelSuffix = '';
  int? _lastStatusSequence;
  bool _isSetUp = false;
  bool _disposed = false;
  Future<void>? _disposeFuture;

  /// Stream of status snapshots pushed from native, emitted when a distributor
  /// acknowledges registration, fails to register, or is uninstalled.
  ///
  /// Non-replaying: callers that need the current value must subscribe to this
  /// before calling [getPushStatus], or they will miss any transition that lands
  /// between the two.
  Stream<PushStatus> get statusChanges => _statusSubject.stream;

  GeckoPushService({
    BinaryMessenger? binaryMessenger,
    String messageChannelSuffix = '',
  }) : _defaultBinaryMessenger = binaryMessenger,
       _defaultMessageChannelSuffix = messageChannelSuffix,
       _api = GeckoPushApi(
         binaryMessenger: binaryMessenger,
         messageChannelSuffix: messageChannelSuffix,
       );

  /// Sets up the service to receive events from native.
  ///
  /// Must be called before events will be received.
  void setUp({BinaryMessenger? binaryMessenger, String? messageChannelSuffix}) {
    if (_isSetUp || _disposed) {
      return;
    }

    _eventBinaryMessenger = binaryMessenger ?? _defaultBinaryMessenger;
    _eventMessageChannelSuffix =
        messageChannelSuffix ?? _defaultMessageChannelSuffix;
    GeckoPushEvents.setUp(
      this,
      binaryMessenger: _eventBinaryMessenger,
      messageChannelSuffix: _eventMessageChannelSuffix,
    );
    _isSetUp = true;
  }

  Future<PushStatus> getPushStatus() => _api.getPushStatus();

  /// Selects [packageName], which must be one of [PushStatus.available].
  Future<void> setDistributor(String packageName) =>
      _api.setDistributor(packageName);

  /// Forgets the current distributor, disabling web push delivery.
  Future<void> removeDistributor() => _api.removeDistributor();

  Future<void> renewRegistration() => _api.renewRegistration();

  /// Quiesces push before a restart. Writes no profile state — the restart
  /// request carries the target, and the next process applies it.
  Future<void> suspendPushForRestart() => _api.suspendPushForRestart();

  Future<List<PushSubscription>> getSubscriptions() => _api.getSubscriptions();

  /// The web-notification tap waiting for the browser, taken once (E12); null
  /// when none waits.
  Future<NotificationClickHandoff?> takeNotificationClick() =>
      _api.takeNotificationClick();

  /// Hands the tap [clickId] to Gecko and cancels its notification, while
  /// native still holds the routing snapshot of [routingGeneration]. The
  /// window its service worker may open opens only while the isolation hold
  /// [holdId] lasts, and is recorded on it; null for a storage that needs
  /// none. With [excludeFromHistory], the window's tab is kept out of
  /// history from the moment native adds it, as it is when its storage's
  /// container [ownerContainerId] is excluded by the time the window opens.
  Future<NotificationClickOutcome> deliverNotificationClick(
    String clickId, {
    required int routingGeneration,
    String? holdId,
    bool excludeFromHistory = false,
    String? ownerContainerId,
  }) => _api.deliverNotificationClick(
    clickId,
    routingGeneration,
    holdId,
    excludeFromHistory,
    ownerContainerId,
  );

  /// Ends the tap [clickId] without delivering it. Its notification stays
  /// showing, unless [dismissNotification] says nothing is left for it to open.
  Future<void> releaseNotificationClick(
    String clickId, {
    required bool dismissNotification,
  }) => _api.releaseNotificationClick(clickId, dismissNotification);

  /// Ends the windows the taps delivered in the storages [contextIds] may
  /// still have their service workers open, for a deletion of their
  /// container.
  Future<void> endNotificationWindows(List<String> contextIds) =>
      _api.endNotificationWindows(contextIds);

  // GeckoPushEvents implementation

  @override
  Future<void> onPushStatusChanged(int sequence, PushStatus status) async {
    if (_disposed ||
        (_lastStatusSequence != null && sequence <= _lastStatusSequence!)) {
      return;
    }

    _lastStatusSequence = sequence;
    _statusSubject.add(status);
  }

  Future<void> dispose() {
    return _disposeFuture ??= _dispose();
  }

  Future<void> _dispose() async {
    _disposed = true;
    if (_isSetUp) {
      GeckoPushEvents.setUp(
        null,
        binaryMessenger: _eventBinaryMessenger,
        messageChannelSuffix: _eventMessageChannelSuffix,
      );
      _isSetUp = false;
    }
    await _statusSubject.close();
  }
}

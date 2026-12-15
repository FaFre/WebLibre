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
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:simple_intent_receiver/simple_intent_receiver.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/core/startup/startup_bootstrap.dart';
import 'package:weblibre/data/models/received_intent_parameter.dart';
import 'package:weblibre/features/account/domain/services/account_callback_handler.dart';
import 'package:weblibre/features/intent_gatekeeper/domain/entities/intent_source_policy.dart';
import 'package:weblibre/features/intent_gatekeeper/domain/services/intent_gatekeeper.dart';
import 'package:weblibre/features/share_intent/domain/entities/intent_container_mode.dart';
import 'package:weblibre/features/share_intent/domain/services/brokered_intents.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/features/user/domain/services/profile_restart_request.dart';
import 'package:weblibre/utils/input_classification.dart';
import 'package:weblibre/utils/uri_input_parser.dart';
import 'package:weblibre/utils/uri_policy.dart';

part 'sharing_intent.g.dart';

const _alwaysAllowPackageExtra = 'eu.weblibre.gatekeeper.always_allow_package';

const _pdfMimeType = 'application/pdf';

// Android Components' AbstractMediaSessionService.ACTION_SWITCH_TAB and
// EXTRA_TAB_ID: a tap on the media notification, for the tab playing. Pinned
// by a Kotlin test in flutter_mozilla_components, so that an upgrade renaming
// them fails there.
const _mediaSwitchTabAction = 'mozac.feature.mediasession.SWITCH_TAB';
const _mediaTabIdExtra = 'mozac.feature.mediasession.TAB_ID';

/// What a launch carries to open, and whether the sending app handed it over
/// as a file ([isFile]) rather than as a link or text.
typedef _LaunchPayload = ({String value, bool isFile});

/// What a launch carries to open: the link, the shared text or file, or the
/// text to search for. Null for anything else.
///
/// Whether it is a file follows from where it came from, never from what it
/// reads: only a `VIEW` intent's data and a shared stream carry the grant to
/// one. Text another app sends or the user selects stays text even when it
/// reads `content://…`, and opening it as a file would read whatever this app
/// can reach on the sender's say-so.
///
/// Never throws. Extras are whatever the sending app put there, and this also
/// classifies launches during startup, where a throw would stop the app before
/// its UI mounts.
_LaunchPayload? _launchPayload(Intent intent) => switch (intent.action) {
  'android.intent.action.PROCESS_TEXT' => _text(
    _stringExtra(intent, 'android.intent.extra.PROCESS_TEXT'),
  ),
  'android.intent.action.WEB_SEARCH' => _text(_stringExtra(intent, 'query')),
  'android.intent.action.VIEW' => switch (intent.data) {
    final String data => (value: data, isFile: _namesFile(data)),
    null => null,
  },
  'android.intent.action.SEND' =>
    _sharedPdf(intent) ??
        _text(_stringExtra(intent, 'android.intent.extra.TEXT')),
  _ => null,
};

_LaunchPayload? _text(String? value) =>
    value == null ? null : (value: value, isFile: false);

/// Whether [value] names a file: a `content:` grant, which may open, or a
/// `file:` path, which is dropped rather than searched for.
bool _namesFile(String value) =>
    hasAllowedScheme(value, {kSchemeContent.name, kSchemeFile.name});

/// The shared stream, when the sender declares it a PDF, the one file type the
/// browser opens.
///
/// The share filter only takes text, so this is a sender naming the browser
/// for a PDF. Any other stream is a file the browser does not open, and what is
/// shared is the text that came with it, often a link.
_LaunchPayload? _sharedPdf(Intent intent) {
  if (intent.mimeType?.toLowerCase() != _pdfMimeType) return null;

  return switch (_stringExtra(intent, 'android.intent.extra.STREAM')) {
    final String stream when _namesFile(stream) => (
      value: stream,
      isFile: true,
    ),
    _ => null,
  };
}

/// [key]'s extra when it is a string; null when missing or of any other type.
String? _stringExtra(Intent intent, String key) => switch (intent.extra[key]) {
  final String value => value,
  _ => null,
};

/// Whether [intent] may end up opening something in the browser.
///
/// An upper bound, decided from the intent alone: the gatekeeper can still
/// block it, and a file can turn out to be a type the browser does not open.
/// The intents other consumers own — account callbacks, restart requests,
/// media notification taps — are never openable, because the pipeline below
/// suppresses them.
bool isOpenableLaunch(Intent intent) =>
    _extractAccountCallback(intent) == null &&
    restartProfileIdClaim(intent) == null &&
    _launchPayload(intent) != null;

StreamTransformer<Intent, ReceivedIntentParameter>
_buildSharingIntentTransformer(
  IntentGatekeeper gatekeeper,
  GeneralSettingsRepository settingsRepository, {
  required void Function(Intent intent) onUnopened,
}) => StreamTransformer<Intent, ReceivedIntentParameter>.fromHandlers(
  handleData: (intent, sink) async {
    var forwarded = false;

    try {
      await _forwardSharingIntent(intent, gatekeeper, settingsRepository, (
        parameter,
      ) {
        forwarded = true;
        sink.add(parameter);
      });
    } finally {
      if (!forwarded) {
        onUnopened(intent);
      }
    }
  },
);

Future<void> _forwardSharingIntent(
  Intent intent,
  IntentGatekeeper gatekeeper,
  GeneralSettingsRepository settingsRepository,
  void Function(ReceivedIntentParameter parameter) forward,
) async {
  if (_extractAccountCallback(intent) != null) {
    // Account callback intents are consumed by accountCallbackStreamProvider —
    // suppress them from the regular share/sharing intent pipeline so they
    // don't open a browser tab.
    return;
  }

  if (intent.action == _mediaSwitchTabAction) {
    // mediaTabSwitchStreamProvider consumes these, with a tab id or without.
    // They carry nothing to open, and no app asks the gatekeeper for them.
    return;
  }

  if (restartProfileIdClaim(intent) != null) {
    // Same reasoning: profileRestartRequestHandlerProvider consumes these. It
    // carries no URL, so letting it through here would open a blank tab in the
    // profile the user is about to leave.
    //
    // The *claim* rather than the authorization, deliberately: an unauthorized
    // request is refused there and must be dropped here too. Suppressing it is
    // the whole answer — it carries nothing to open — and consuming the
    // authorization twice would spend it on this branch.
    return;
  }

  final alwaysAllowPackage = intent.extra[_alwaysAllowPackageExtra] as String?;
  if (alwaysAllowPackage != null) {
    await settingsRepository.updateSettings(
      (current) => current.copyWith.externalAppIntentPolicies({
        ...current.externalAppIntentPolicies,
        alwaysAllowPackage: IntentSourcePolicy.allow,
      }),
    );
  }

  final shortcutContextId = intent.action == 'android.intent.action.VIEW'
      ? intent.extra['pwa_context_id'] as String?
      : null;
  final shortcutContainerMode =
      intent.extra['shortcut_container_mode'] as String?;
  final hasShortcutContainerMetadata =
      shortcutContextId != null || shortcutContainerMode != null;
  final containerMode = intent.action == 'android.intent.action.VIEW'
      ? hasShortcutContainerMetadata
            ? IntentContainerMode.fromWireValue(
                shortcutContainerMode,
                contextId: shortcutContextId,
              )
            : IntentContainerMode.unassigned
      : IntentContainerMode.useSelected;

  final allowed = await gatekeeper.shouldAllow(
    fromPackageName: intent.fromPackageName,
    url: intent.data,
  );
  if (!allowed) {
    logger.i('Blocked intent from ${intent.fromPackageName ?? 'unknown app'}');
    return;
  }

  final parameter = receivedIntentParameterOf(
    intent,
    // Extract container context from shortcut intents.
    contextId: shortcutContextId,
    containerMode: containerMode,
  );
  if (parameter != null) {
    forward(parameter);
  }
}

/// What [intent] opens once the gatekeeper let it through. Null when it
/// carries nothing to open, or a file the browser does not open.
///
/// A file opens only as a `content:` URI, as it was granted, uncopied. The
/// engine reads one only when this app may read it and it starts like a PDF
/// (GeckoView's `ContentInputStream`), so it decides that for itself, from the
/// bytes rather than from a name or a declared type. A launch queued during
/// startup arrives the same way: its copy is served by the app's own provider
/// (`BrokeredPayloads`).
///
/// A `file:` path is dropped: the engine refuses `file:` loads (Android
/// Components' `GeckoEngineSession.BLOCKED_SCHEMES`), and searching for it
/// would send the path of the user's file to the search engine.
@visibleForTesting
ReceivedIntentParameter? receivedIntentParameterOf(
  Intent intent, {
  String? contextId,
  IntentContainerMode containerMode = IntentContainerMode.useSelected,
}) {
  final payload = _launchPayload(intent);
  if (payload == null) return null;

  if (payload.isFile &&
      parseSharedIntentUrl(payload.value, policy: SchemePolicy.localFile) ==
          null) {
    logger.w(
      'Not opening a file from ${intent.fromPackageName ?? 'unknown app'}: '
      'not one the browser opens',
    );
    return null;
  }

  return ReceivedIntentParameter(
    payload.value,
    null,
    contextId: contextId,
    containerMode: containerMode,
    isLocalFile: payload.isFile,
  );
}

/// Native intent receiver, consumed only by [intentBus]. Sharing and account
/// callback handlers subscribe to [allIntents], not directly to this receiver.
@Riverpod(keepAlive: true)
Raw<IntentReceiver> intentReceiver(Ref ref) {
  final receiver = IntentReceiver.setUp();
  ref.onDispose(receiver.dispose);
  return receiver;
}

/// The one sink every intent reaches Dart through.
///
/// Separate from [allIntents] because the two halves have different audiences:
/// consumers need the stream, and the brokered drain needs the *sink* — at a
/// moment strictly after those consumers exist, which a provider cannot do for its
/// own dependents. See [brokeredIntentDelivery].
class IntentBus {
  IntentBus() : _controller = StreamController<Intent>.broadcast();

  final StreamController<Intent> _controller;
  final List<Intent> _startupQueue = [];
  bool _deliveryStarted = false;

  Stream<Intent> get stream => _controller.stream;

  void emit(Intent intent) {
    if (_deliveryStarted) {
      _controller.add(intent);
    } else {
      _startupQueue.add(intent);
    }
  }

  /// Releases intents received while startup consumers were being installed.
  ///
  /// This is deliberately one-way rather than replaying the last event: a
  /// provider rebuilt later must not reopen an old external link.
  void startDelivery() {
    if (_deliveryStarted) return;

    _deliveryStarted = true;
    for (final intent in _startupQueue) {
      _controller.add(intent);
    }
    _startupQueue.clear();
  }

  void emitError(Object error, StackTrace stackTrace) =>
      _controller.addError(error, stackTrace);

  Future<void> close() => _controller.close();
}

@Riverpod(keepAlive: true)
Raw<IntentBus> intentBus(Ref ref) {
  final receiver = ref.watch(intentReceiverProvider);
  final bus = IntentBus();

  final subscription = receiver.events.listen(bus.emit, onError: bus.emitError);

  ref.onDispose(() {
    unawaited(subscription.cancel());
    unawaited(bus.close());
  });

  return bus;
}

/// Every intent this app acts on: the live ones, plus the ones that arrived
/// before it existed.
///
/// The plugin sends a live intent straight to Dart over Pigeon, which works only
/// when something is already listening. During profile selection, maintenance
/// and restart teardown nothing is, and those launches used to vanish without a
/// trace. The native broker holds them instead, and they are replayed into this
/// same stream, so a replayed launch meets exactly the handlers a live one does.
///
/// The broker is not the same thing as the plugin's own hold, and the two do not
/// overlap. The broker takes launches `MainActivity` never passes on, because no
/// profile is committed yet; the plugin holds the ones it *is* given while this
/// isolate has not yet reached [intentReceiver]. Both end up here.
@Riverpod(keepAlive: true)
Raw<Stream<Intent>> allIntents(Ref ref) => ref.watch(intentBusProvider).stream;

/// Replays the launches the native broker held, once.
///
/// Deliberately not part of [allIntents]. The bus holds native cold-start events
/// until this provider starts delivery, then the broker retires entries as soon as
/// this sink accepts them. Draining as a side effect of building the stream would
/// therefore acknowledge launches before all semantic consumers existed.
///
/// So delivery and the drain are one explicit step, and the caller runs it only
/// after reading every consumer of [allIntents]. Those consumers buffer (see
/// [bufferedIntentStream]), which covers the second half of the problem: the
/// widget that finally acts on a replayed launch mounts later still.
@Riverpod(keepAlive: true)
Future<int> brokeredIntentDelivery(Ref ref) async {
  final bus = ref.watch(intentBusProvider);
  bus.startDelivery();
  // Until now the host kept a copy of what it handed the bus, for a start torn
  // down before its consumers existed to give back. They have it now.
  unawaited(ref.read(intentReceiverProvider).confirmDelivery());

  return await deliverClaimedLaunches(
    await ref.read(brokeredLaunchClaimProvider.notifier).take(),
    engineId: engineInstanceId,
    deliver: (intent) async => bus.emit(intent),
  );
}

/// The broker's queue, claimed ahead of its delivery.
///
/// Startup claims it before the router mounts, to know whether a launch is on
/// its way while the profile picker held it (`StartupLaunchCover` in the
/// browser); [brokeredIntentDelivery] takes the same claim later and delivers
/// it. Claimed at most once per delivery: [take] hands the claim over and
/// forgets it, so a later delivery claims afresh rather than replaying.
@Riverpod(keepAlive: true)
class BrokeredLaunchClaim extends _$BrokeredLaunchClaim {
  Future<List<ClaimedLaunch>>? _claimed;

  @override
  void build() {}

  /// Claims the queue, or returns the claim already taken.
  Future<List<ClaimedLaunch>> claim() =>
      _claimed ??= claimBrokeredIntents(engineId: engineInstanceId);

  /// Hands the claim over for delivery, claiming first if nobody has.
  Future<List<ClaimedLaunch>> take() {
    final claimed = claim();
    _claimed = null;
    return claimed;
  }

  /// Gives back a claim nobody [take]s, so that the next engine to claim gets
  /// its launches now rather than once the claim expires.
  Future<void> abandon() async {
    final claimed = _claimed;
    if (claimed == null) return;

    _claimed = null;
    await releaseClaimedLaunches(await claimed, engineId: engineInstanceId);
  }
}

/// Subscribes to [source] now, and re-publishes it as a broadcast stream that
/// holds events while nothing is listening.
///
/// Both halves matter for a replayed launch. *Now*, because the broker is drained
/// once and a lazily-built stream would not be subscribed yet — the event would
/// reach nobody and be acknowledged anyway. *Held*, because the consumer that acts
/// on it (a browser widget, a route) mounts later, and a plain broadcast stream
/// drops whatever arrives before it does. Pausing the upstream subscription rather
/// than cancelling it is what buffers; the default would tear it down.
Raw<Stream<T>> bufferedIntentStream<T>(Ref ref, Stream<T> source) {
  final controller = StreamController<T>();

  final subscription = source.listen(
    controller.add,
    onError: controller.addError,
  );

  ref.onDispose(() {
    unawaited(subscription.cancel());
    unawaited(controller.close());
  });

  return controller.stream.asBroadcastStream(
    onListen: (upstream) => upstream.resume(),
    onCancel: (upstream) => upstream.pause(),
  );
}

/// Runs the receiver event stream through [transformer] and forwards it into a
/// buffered broadcast stream wired up to [ref]'s lifecycle.
///
/// Centralising this in one helper means the intent-consuming providers below
/// agree on the source: [allIntents] carries the recovered cold-start intent,
/// every live intent, and every launch the broker held while the app could not
/// receive one.
Raw<Stream<T>> _consumeIntents<T>(
  Ref ref,
  Stream<Intent> intents,
  StreamTransformer<Intent, T> transformer,
) => bufferedIntentStream(ref, intents.transform(transformer));

/// Intents the sharing pipeline let go of without passing anything on: blocked
/// by the gatekeeper, owned by another consumer, carrying nothing to open, or a
/// file of a type the browser does not take.
///
/// For whoever is waiting on a launch to tell when it is not coming, rather
/// than waiting out a timeout. Synchronous, so the news lands in the same turn
/// the pipeline gives up.
///
/// The pipeline adds to the controller; listeners take its stream.
@Riverpod(keepAlive: true)
Raw<StreamController<Intent>> unopenedSharingIntents(Ref ref) {
  final controller = StreamController<Intent>.broadcast(sync: true);
  ref.onDispose(controller.close);

  return controller;
}

/// Deletes the copies this pipeline used to make of every file it opened, only
/// to read the file's name (the `uri_to_file` package, since removed). Nothing
/// ever deleted them, and they are the user's documents.
Future<void> _deleteLegacyFileCopies() async {
  try {
    final copies = Directory(
      p.join((await getTemporaryDirectory()).path, 'uri_to_file'),
    );
    if (await copies.exists()) {
      await copies.delete(recursive: true);
    }
  } catch (error) {
    logger.w('Could not delete old copies of opened files: $error');
  }
}

@Riverpod(keepAlive: true)
Raw<Stream<ReceivedIntentParameter>> sharingIntentStream(Ref ref) {
  unawaited(_deleteLegacyFileCopies());

  final intents = ref.watch(allIntentsProvider);
  final gatekeeper = ref.watch(intentGatekeeperProvider.notifier);
  final settingsRepository = ref.watch(
    generalSettingsRepositoryProvider.notifier,
  );
  final unopened = ref.watch(unopenedSharingIntentsProvider);
  return _consumeIntents(
    ref,
    intents,
    _buildSharingIntentTransformer(
      gatekeeper,
      settingsRepository,
      // A handler still awaiting when the container goes reports after the
      // controller has closed.
      onUnopened: (intent) {
        if (!unopened.isClosed) unopened.add(intent);
      },
    ),
  );
}

/// Stream of account callback handoff codes extracted from deep link intents.
@Riverpod(keepAlive: true)
Raw<Stream<AccountCallback>> accountCallbackStream(Ref ref) {
  final intents = ref.watch(allIntentsProvider);
  return _consumeIntents(ref, intents, _accountCallbackTransformer);
}

/// The tabs taps on the media notification asked for (#738): the id of the
/// tab playing, as Android Components put it in the notification's intent.
/// An intent without one, or with another type, yields nothing.
@Riverpod(keepAlive: true)
Raw<Stream<String>> mediaTabSwitchStream(Ref ref) {
  final intents = ref.watch(allIntentsProvider);
  return _consumeIntents(
    ref,
    intents,
    StreamTransformer<Intent, String>.fromHandlers(
      handleData: (intent, sink) {
        if (intent.action != _mediaSwitchTabAction) return;
        if (_stringExtra(intent, _mediaTabIdExtra) case final tabId?) {
          sink.add(tabId);
        }
      },
    ),
  );
}

/// Transformer that yields handoff codes for matching VIEW intents and
/// drops everything else. Shared with the sharing-intent suppression
/// branch via [_extractAccountCallback] so the two streams agree on which
/// intents are "account callbacks".
final _accountCallbackTransformer =
    StreamTransformer<Intent, AccountCallback>.fromHandlers(
      handleData: (intent, sink) {
        final callback = _extractAccountCallback(intent);
        if (callback != null) {
          // The whole callback, not just the code: the echoed nonce is what
          // decides whether it may be redeemed at all.
          sink.add(callback);
        }
      },
    );

AccountCallback? _extractAccountCallback(Intent intent) {
  if (intent.action != 'android.intent.action.VIEW' || intent.data == null) {
    return null;
  }
  return tryParseAccountCallback(intent.data!);
}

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

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:simple_intent_receiver/simple_intent_receiver.dart';
import 'package:weblibre/data/models/received_intent_parameter.dart';
import 'package:weblibre/features/intent_gatekeeper/domain/entities/pending_intent_decision.dart';
import 'package:weblibre/features/intent_gatekeeper/domain/services/intent_gatekeeper.dart';
import 'package:weblibre/features/share_intent/domain/services/sharing_intent.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';

const _switchTab = 'mozac.feature.mediasession.SWITCH_TAB';
const _tabId = 'mozac.feature.mediasession.TAB_ID';

Intent _intent(
  String action, {
  String? data,
  Map<String, Object?> extra = const {},
}) => Intent(action: action, data: data, categories: const [], extra: extra);

/// Lets everything through, and records what it was asked about.
class _Gatekeeper extends IntentGatekeeper {
  // A test fake: the tests read back what it was asked.
  // ignore: riverpod_lint/avoid_public_notifier_properties
  final asked = <String?>[];

  @override
  Stream<PendingIntentDecision> build() => const Stream.empty();

  @override
  Future<bool> shouldAllow({
    required String? fromPackageName,
    required String? url,
  }) async {
    asked.add(url);
    return true;
  }
}

class _Settings extends GeneralSettingsRepository {
  @override
  Stream<GeneralSettings> build() =>
      Stream.value(GeneralSettings.withDefaults());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late StreamController<Intent> intents;
  late ProviderContainer container;
  late _Gatekeeper gatekeeper;
  late List<String> switches;
  late List<ReceivedIntentParameter> shared;

  setUp(() {
    intents = StreamController<Intent>.broadcast();
    gatekeeper = _Gatekeeper();
    container = ProviderContainer(
      overrides: [
        allIntentsProvider.overrideWithValue(intents.stream),
        intentGatekeeperProvider.overrideWith(() => gatekeeper),
        generalSettingsRepositoryProvider.overrideWith(_Settings.new),
      ],
    );
    switches = [];
    shared = [];
    container.read(mediaTabSwitchStreamProvider).listen(switches.add);
    container.read(sharingIntentStreamProvider).listen(shared.add);
  });
  tearDown(() async {
    container.dispose();
    await intents.close();
  });

  test('a media notification tap yields its tab id', () async {
    intents.add(_intent(_switchTab, extra: {_tabId: 'tab-a'}));
    await pumpEventQueue();

    expect(switches, ['tab-a']);
  });

  test(
    'without a tab id, or with one of another type, it yields nothing',
    () async {
      intents
        ..add(_intent(_switchTab))
        ..add(_intent(_switchTab, extra: {_tabId: 42}));
      await pumpEventQueue();

      expect(switches, isEmpty);
    },
  );

  test('it never reaches the gatekeeper, nor opens anything', () async {
    intents
      ..add(_intent(_switchTab, extra: {_tabId: 'tab-a'}))
      ..add(_intent(_switchTab))
      // Asked about, which shows the gatekeeper would have been.
      ..add(_intent('android.intent.action.VIEW', data: 'https://a.example/'));
    await pumpEventQueue();

    expect(gatekeeper.asked, ['https://a.example/']);
    expect(shared, hasLength(1));
  });

  test('it is not an openable launch', () {
    expect(
      isOpenableLaunch(_intent(_switchTab, extra: {_tabId: 'tab-a'})),
      isFalse,
    );
  });
}

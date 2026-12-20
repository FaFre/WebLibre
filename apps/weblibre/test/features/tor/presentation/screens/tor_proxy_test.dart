import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tor/flutter_tor.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/branding/proxy_brands.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers.dart';
import 'package:weblibre/features/tor/domain/services/tor_proxy.dart';
import 'package:weblibre/features/tor/presentation/screens/tor_proxy.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/data/models/proxy_routing_settings.dart';
import 'package:weblibre/features/user/data/models/tor_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/onboarding.dart';
import 'package:weblibre/features/user/domain/repositories/proxy_routing_settings.dart';
import 'package:weblibre/features/user/domain/repositories/tor_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

void main() {
  SwitchListTile torSwitch(WidgetTester tester) => tester.widget(
    find.ancestor(
      of: find.text('$torBrand Service'),
      matching: find.byType(SwitchListTile),
    ),
  );

  Future<_FakeTorProxyService> pump(WidgetTester tester) async {
    final tor = _FakeTorProxyService();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          completedOnboardingRevisionProvider.overrideWithValue(
            const AsyncData(OnboardingRepository.targetRevision),
          ),
          generalSettingsWithDefaultsProvider.overrideWithValue(
            GeneralSettings.withDefaults(),
          ),
          torSettingsRepositoryProvider.overrideWith(
            _FakeTorSettingsRepository.new,
          ),
          torProxyServiceProvider.overrideWith(() => tor),
          watchContainersWithCountProvider.overrideWith(
            (ref) => Stream.value(const []),
          ),
          proxyRoutingSettingsWithDefaultsProvider.overrideWithValue(
            ProxyRoutingSettings.withDefaults(),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TorProxyScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return tor;
  }

  testWidgets('a start that failed leaves the switch off and usable', (
    tester,
  ) async {
    final tor = await pump(tester);

    await tester.tap(find.text('$torBrand Service'));
    await tester.pump();
    expect(torSwitch(tester).value, isTrue);
    expect(torSwitch(tester).onChanged, isNull, reason: 'the start is running');

    tor.start.completeError(Exception('Tor could not start!'));
    await tester.pump();
    await tester.pump();

    expect(torSwitch(tester).value, isFalse);
    expect(torSwitch(tester).onChanged, isNotNull);
    expect(find.textContaining('Tor could not start!'), findsOneWidget);
  });

  testWidgets('Tor can be stopped while it is still connecting', (
    tester,
  ) async {
    final tor = await pump(tester);

    await tester.tap(find.text('$torBrand Service'));
    await tester.pump();
    final connecting = TorStatus(isRunning: true, bootstrapProgress: 10);
    tor.report(connecting);
    tor.start.complete(connecting);
    await tester.pump();
    await tester.pump();

    expect(torSwitch(tester).value, isTrue);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    await tester.tap(find.text('$torBrand Service'));
    await tester.pump();
    await tester.pump();

    expect(tor.stops, 1);
    expect(torSwitch(tester).value, isFalse);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });
}

class _FakeTorProxyService extends TorProxyService {
  final start = Completer<TorStatus>();
  int stops = 0;

  void report(TorStatus status) => state = AsyncData(status);

  @override
  Stream<TorStatus> build() async* {
    yield TorStatus(isRunning: false, bootstrapProgress: 0);
  }

  @override
  Future<TorStatus> requestSync() => future;

  @override
  Future<TorStatus> startOrReconfigure({required bool reconfigureIfRunning}) =>
      start.future;

  @override
  Future<void> disconnect() async {
    stops++;
    report(TorStatus(isRunning: false, bootstrapProgress: 0));
  }
}

class _FakeTorSettingsRepository extends TorSettingsRepository {
  @override
  Stream<TorSettings> build() => Stream.value(TorSettings.withDefaults());
}

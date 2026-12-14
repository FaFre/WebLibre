import 'dart:async';

import 'package:flutter_singbox_proxy/flutter_singbox_proxy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/proxy/data/proxy_connection.dart';
import 'package:weblibre/features/proxy/domain/providers/proxy_connection_options.dart';
import 'package:weblibre/features/proxy/domain/repositories/singbox_proxy_profiles.dart';
import 'package:weblibre/features/proxy/domain/repositories/singbox_proxy_runtime.dart';
import 'package:weblibre/features/proxy/presentation/controllers/ensure_proxy_started.dart';
import 'package:weblibre/features/user/data/database/definitions.drift.dart'
    show ProxyProfile;
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

void main() {
  testWidgets(
    'prompts and retries sing-box start when runtime provider is in error',
    (tester) async {
      final runtimeRepository = _ErrorRuntimeRepository();
      final container = ContainerData(
        id: 'container-1',
        color: Colors.blue,
        orderKey: 'a',
        metadata: ContainerMetadata.withDefaults(
          proxyConnectionId: const SingboxProxyConnectionId('profile-1'),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            // Nothing remembered, so every start asks.
            generalSettingsWithDefaultsProvider.overrideWithValue(
              GeneralSettings.withDefaults(),
            ),
            // "Don't ask again" writes through it, never the real database.
            generalSettingsRepositoryProvider.overrideWith(
              _FakeGeneralSettingsRepository.new,
            ),
            singboxProxyRuntimeRepositoryProvider.overrideWith(
              () => runtimeRepository,
            ),
            proxyConnectionOptionsProvider.overrideWith(
              (ref) => [
                ProxyConnectionOption(
                  id: const SingboxProxyConnectionId('profile-1'),
                  title: 'Mullvad',
                  profileType: SingboxProxyProfileType.socks,
                ),
              ],
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: _EnsureProxyHarness(container: container),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open container'));
      await tester.pumpAndSettle();

      expect(find.text('Start Proxy Connection?'), findsOneWidget);
      expect(find.textContaining('This tab needs Mullvad'), findsOneWidget);

      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();

      expect(runtimeRepository.startedProfileIds, ['profile-1']);
      expect(find.text('result:true'), findsOneWidget);
    },
  );

  testWidgets(
    'prompts for a profile whose endpoint only an ERROR state still names',
    (tester) async {
      // After a failed start native keeps the last endpoints in its ERROR
      // state, with their instance closed. Taken as started, the tab reloaded
      // into the block every ten seconds and nothing ever asked.
      final runtimeRepository = _ErrorRuntimeRepository(
        initial: SingboxProxyRuntimeState(
          status: SingboxProxyRuntimeStatus.error,
          endpoints: [_endpoint('profile-1')],
          message: 'start failed',
        ),
      );
      final container = ContainerData(
        id: 'container-1',
        color: Colors.blue,
        orderKey: 'a',
        metadata: ContainerMetadata.withDefaults(
          proxyConnectionId: const SingboxProxyConnectionId('profile-1'),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            // Nothing remembered, so every start asks.
            generalSettingsWithDefaultsProvider.overrideWithValue(
              GeneralSettings.withDefaults(),
            ),
            // "Don't ask again" writes through it, never the real database.
            generalSettingsRepositoryProvider.overrideWith(
              _FakeGeneralSettingsRepository.new,
            ),
            singboxProxyRuntimeRepositoryProvider.overrideWith(
              () => runtimeRepository,
            ),
            proxyConnectionOptionsProvider.overrideWith(
              (ref) => [
                ProxyConnectionOption(
                  id: const SingboxProxyConnectionId('profile-1'),
                  title: 'Mullvad',
                  profileType: SingboxProxyProfileType.socks,
                ),
              ],
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: _EnsureProxyHarness(container: container),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open container'));
      await tester.pumpAndSettle();

      expect(find.text('Start Proxy Connection?'), findsOneWidget);

      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();

      expect(runtimeRepository.startedProfileIds, ['profile-1']);
      expect(find.text('result:true'), findsOneWidget);
    },
  );

  testWidgets('resolves sing-box prompt title while profile options load', (
    tester,
  ) async {
    final runtimeRepository = _ErrorRuntimeRepository();
    final profilesRepository = _LoadingProfilesRepository([
      _profile(id: 'profile-1', name: 'Mullvad'),
    ]);
    final container = ContainerData(
      id: 'container-1',
      color: Colors.blue,
      orderKey: 'a',
      metadata: ContainerMetadata.withDefaults(
        proxyConnectionId: const SingboxProxyConnectionId('profile-1'),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // Nothing remembered, so every start asks.
          generalSettingsWithDefaultsProvider.overrideWithValue(
            GeneralSettings.withDefaults(),
          ),
          // "Don't ask again" writes through it, never the real database.
          generalSettingsRepositoryProvider.overrideWith(
            _FakeGeneralSettingsRepository.new,
          ),
          singboxProxyRuntimeRepositoryProvider.overrideWith(
            () => runtimeRepository,
          ),
          singboxProxyProfilesRepositoryProvider.overrideWith(
            () => profilesRepository,
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: _EnsureProxyHarness(container: container),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open container'));
    await tester.pumpAndSettle();

    expect(find.textContaining('This tab needs Mullvad'), findsOneWidget);
    expect(find.textContaining('Unknown proxy'), findsNothing);
  });
}

ProxyProfile _profile({required String id, required String name}) {
  final createdAt = DateTime(2026);
  return ProxyProfile(
    id: id,
    name: name,
    type: SingboxProxyProfileType.customOutbound,
    configJson: '{"type":"socks"}',
    autostart: false,
    createdAt: createdAt,
    updatedAt: createdAt,
  );
}

class _EnsureProxyHarness extends ConsumerStatefulWidget {
  final ContainerData container;

  const _EnsureProxyHarness({required this.container});

  @override
  ConsumerState<_EnsureProxyHarness> createState() =>
      _EnsureProxyHarnessState();
}

class _EnsureProxyHarnessState extends ConsumerState<_EnsureProxyHarness> {
  bool? _result;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Text('result:${_result ?? 'pending'}'),
          TextButton(
            onPressed: () async {
              final result = await ensureProxyStartedForContainer(
                context,
                ref,
                widget.container,
              );
              if (!mounted) return;
              setState(() {
                _result = result;
              });
            },
            child: const Text('Open container'),
          ),
        ],
      ),
    );
  }
}

SingboxProxyRuntimeEndpoint _endpoint(String profileId) {
  return SingboxProxyRuntimeEndpoint(
    profileId: SingboxProxyConnectionId(profileId).encode(),
    host: '127.0.0.1',
    port: 1080,
    username: '',
    password: '',
  );
}

class _ErrorRuntimeRepository extends SingboxProxyRuntimeRepository {
  /// The state the runtime reports; it failed to load when null.
  final SingboxProxyRuntimeState? initial;

  final startedProfileIds = <String>[];

  _ErrorRuntimeRepository({this.initial});

  @override
  Future<SingboxProxyRuntimeState> build() {
    if (initial case final initial?) return Future.value(initial);
    return Future<SingboxProxyRuntimeState>.error(StateError('runtime failed'));
  }

  @override
  Future<SingboxProxyRuntimeState> startProfile(
    String profileId, {
    SingboxProxyRuntimeOptions? options,
  }) async {
    startedProfileIds.add(profileId);
    return SingboxProxyRuntimeState(
      status: SingboxProxyRuntimeStatus.running,
      endpoints: [_endpoint('profile-1')],
    );
  }
}

class _LoadingProfilesRepository extends SingboxProxyProfilesRepository {
  final List<ProxyProfile> profiles;

  _LoadingProfilesRepository(this.profiles);

  @override
  Stream<List<ProxyProfile>> build() async* {
    await Completer<void>().future;
  }

  @override
  Future<ProxyProfile?> findProfile(String id) async {
    for (final profile in profiles) {
      if (profile.id == id) return profile;
    }
    return null;
  }
}

class _FakeGeneralSettingsRepository extends GeneralSettingsRepository {
  @override
  Stream<GeneralSettings> build() =>
      Stream.value(GeneralSettings.withDefaults());

  @override
  Future<void> updateSettings(UpdateGeneralSettingsFunc updateWithCurrent) =>
      Future.value();
}

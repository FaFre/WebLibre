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
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:uuid/uuid_value.dart';
import 'package:weblibre/core/filesystem.dart';
import 'package:weblibre/data/database/functions/lexo_rank_functions.dart';
import 'package:weblibre/data/database/functions/url_functions.dart';
import 'package:weblibre/features/geckoview/domain/entities/states/tab.dart';
import 'package:weblibre/features/geckoview/domain/providers/selected_tab.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/features/pwa/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/pwa/presentation/widgets/pwa_install_button.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/database.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/isolation_context.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_source.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/decided_isolation_contexts.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/isolation_holds.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/storage_owners.dart';
import 'package:weblibre/features/user/data/database/database.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/data/providers.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

import '../../../fake_isolation_holds_service.dart';

const _profile = '6f1c2a5e-7d4b-4c1e-9a3f-2b8d0e4f6a11';
const _installChannel =
    'dev.flutter.pigeon.flutter_mozilla_components.GeckoPwaApi.installWebApp';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);

  final Directory root;

  Directory _sub(String name) =>
      Directory(p.join(root.path, name))..createSync(recursive: true);

  @override
  Future<String?> getApplicationSupportPath() async => _sub('files').path;

  @override
  Future<String?> getTemporaryPath() async => _sub('cache').path;
}

/// One `installWebApp` call as native received it, with what Dart had
/// registered at that moment.
typedef _Install = ({String? contextId, Set<String>? registered});

void main() {
  late Directory root;

  // The install sends the process profile with the shortcut.
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    root = await Directory.systemTemp.createTemp('weblibre_pwa_install');
    PathProviderPlatform.instance = _FakePathProvider(root);
    filesystem.resetForTest();
    await filesystem.initializeGlobalPaths();
    await filesystem.activate(UuidValue.withValidation(_profile));
  });

  tearDownAll(() async {
    filesystem.resetForTest();
    if (root.existsSync()) await root.delete(recursive: true);
  });

  /// Opens the manifest sheet for tab `t`, picks [storage] and confirms
  /// Install as App, with native answering the install through [installs],
  /// [nativeInstalls] saying whether it pinned the shortcut. With
  /// [isolatedIn], `t` is an isolated tab of group `iso1_source` in container
  /// `work` (`null` for none), whose row is in the tab database unless
  /// [hasRow] is false.
  Future<ProviderContainer> installAsApp(
    WidgetTester tester, {
    required String storage,
    required List<_Install> installs,
    (String? containerId,)? isolatedIn,
    bool hasRow = true,
    bool nativeInstalls = true,
  }) async {
    // The site icon at the top of the sheet reads the icon cache.
    final db = UserDatabase(
      NativeDatabase.memory(setup: registerLexorankFunctions),
    );
    addTearDown(db.close);
    final tabDb = TabDatabase(
      NativeDatabase.memory(
        setup: (database) {
          registerLexorankFunctions(database);
          registerUrlFunctions(database);
        },
      ),
    );
    addTearDown(tabDb.close);
    final work = ContainerData(
      id: 'work',
      name: 'Work',
      color: Colors.blue,
      orderKey: 'a',
      metadata: ContainerMetadata.withDefaults(contextualIdentity: 'ctx-work'),
    );
    if (isolatedIn case (final containerId,) when hasRow) {
      await tester.runAsync(() async {
        if (containerId != null) await tabDb.containerDao.addContainer(work);
        await tabDb.tabDao.insertTab(
          't',
          source: TabSource.manual,
          parentId: const Value(null),
          containerId: Value(containerId),
          tabMode: Value(TabMode.isolated('iso1_source')),
        );
      });
    }

    final holds = FakeIsolationHoldsService();
    final container = ProviderContainer(
      overrides: [
        generalSettingsWithDefaultsProvider.overrideWithValue(
          GeneralSettings.withDefaults(),
        ),
        userDatabaseProvider.overrideWith((ref) => db),
        tabDatabaseProvider.overrideWith((ref) => tabDb),
        geckoIsolationHoldsServiceProvider.overrideWithValue(holds),
        selectedTabProvider.overrideWithValue('t'),
        tabStateProvider('t').overrideWithValue(
          isolatedIn == null
              ? TabState.$default('t')
              : TabState.$default('t').copyWith(contextId: 'iso1_source'),
        ),
        tabManifestProvider('t').overrideWithValue(null),
        watchTabContainerDataProvider('t').overrideWith(
          (ref) => Stream.value(isolatedIn?.$1 == null ? null : work),
        ),
      ],
    );
    addTearDown(container.dispose);

    // Loaded: while the installs are still being read, `add` only queues the
    // context, which no provider build objects to.
    await tester.runAsync(
      () => container.read(webAppIsolationContextsProvider.future),
    );
    expect(container.read(webAppIsolationContextsProvider).value, isEmpty);

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMessageHandler(_installChannel, (message) async {
      final args =
          GeckoPwaApi.pigeonChannelCodec.decodeMessage(message)!
              as List<Object?>;
      installs.add((
        contextId: args[2] as String?,
        registered: container.read(webAppIsolationContextsProvider).value,
      ));
      return GeckoPwaApi.pigeonChannelCodec.encodeMessage(<Object?>[
        nativeInstalls,
      ]);
    });
    addTearDown(() => messenger.setMockMessageHandler(_installChannel, null));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => showPwaInstallDialog(context, ref),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(storage));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Install as App'));
    await tester.pumpAndSettle();

    return container;
  }

  // Native launches an installed app with no Dart call, and the launcher pins
  // it whenever the user confirms: its new isolated context has to be known to
  // routing before native is asked for the shortcut. Registering it inside the
  // install provider's build wrote another provider while building, which
  // debug builds refuse, so the install failed.
  testWidgets('Install as App with a new isolated context registers the '
      'context before native installs it', (tester) async {
    final installs = <_Install>[];
    final container = await installAsApp(
      tester,
      storage: 'New isolated context',
      installs: installs,
    );

    expect(installs, hasLength(1));
    final contextId = installs.single.contextId;
    expect(isIsolatedContextId(contextId), isTrue);
    expect(installs.single.registered, {contextId});
    expect(container.read(webAppIsolationContextsProvider).value, {contextId});
    expect(find.text('this web app added to home screen'), findsOneWidget);
    // No tab is in it, and none ever was: its window takes the general
    // route, which its notification taps are checked against.
    expect(container.read(installedWebAppStoragesProvider).value, {
      contextId: {null},
    });
  });

  testWidgets("Install as App in the tab's isolated context records the "
      "containers of the group's tabs", (tester) async {
    final installs = <_Install>[];
    final container = await installAsApp(
      tester,
      storage: 'Inherit current isolated context',
      installs: installs,
      isolatedIn: ('work',),
    );

    expect(installs.single.contextId, 'iso1_source');
    expect(installs.single.registered, {'iso1_source'});
    expect(container.read(installedWebAppStoragesProvider).value, {
      'iso1_source': {'work'},
    });
  });

  // Inherit names the tab's group. With no tab row of it to read the
  // containers from, recording it in none would be a guess its notification
  // taps are then checked against.
  testWidgets("Install as App in the tab's isolated context with no tab of "
      'the group recorded leaves its containers unknown', (tester) async {
    final installs = <_Install>[];
    final container = await installAsApp(
      tester,
      storage: 'Inherit current isolated context',
      installs: installs,
      isolatedIn: ('work',),
      hasRow: false,
    );

    expect(installs.single.contextId, 'iso1_source');
    expect(installs.single.registered, {'iso1_source'});
    expect(container.read(installedWebAppStoragesProvider).value, isEmpty);
    expect(find.text('this web app added to home screen'), findsOneWidget);
  });

  testWidgets('Install as App that native refuses drops what it recorded', (
    tester,
  ) async {
    final installs = <_Install>[];
    final container = await installAsApp(
      tester,
      storage: 'New isolated context',
      installs: installs,
      nativeInstalls: false,
    );

    expect(installs, hasLength(1));
    expect(container.read(installedWebAppStoragesProvider).value, isEmpty);
    expect(
      find.text(
        'Failed to add this web app. The site may not support installation.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Install as App in the default storage registers no context', (
    tester,
  ) async {
    final installs = <_Install>[];
    final container = await installAsApp(
      tester,
      storage: 'Default',
      installs: installs,
    );

    expect(installs, hasLength(1));
    expect(installs.single.contextId, isNull);
    expect(installs.single.registered, isEmpty);
    expect(container.read(webAppIsolationContextsProvider).value, isEmpty);
    expect(
      await tester.runAsync(
        () => container.read(installedWebAppStoragesProvider.future),
      ),
      isEmpty,
    );
    expect(find.text('this web app added to home screen'), findsOneWidget);
  });
}

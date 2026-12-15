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

import 'package:flutter/services.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_container_selection.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/history/domain/services/history_exclusion_replication.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/domain/entities/opened_tab_back.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/domain/entities/shared_content_opened.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/domain/services/url_cleaner_catalog_service.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/domain/services/url_cleaner_rule.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/domain/services/url_unshortener_service.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/presentation/dialogs/open_shared_content.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/selected_container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

import '../../../../../presentation/widgets/app_messenger_builder.dart';

// Every API of gecko.g.dart shares one codec; this one is exported.
const _codec = GeckoTrackingProtectionApi.pigeonChannelCodec;
const _resolveAppLink =
    'dev.flutter.pigeon.flutter_mozilla_components.GeckoAppLinksApi.resolveAppLink';

ContainerData _container(String id) => ContainerData(
  id: id,
  name: id,
  color: Colors.blue,
  orderKey: id,
  metadata: ContainerMetadata.withDefaults(contextualIdentity: 'ctx-$id'),
);

final _home = _container('home');
final _work = _container('work');

/// `work.example` is assigned to Work; Home is the selected container.
class _FakeContainers extends ContainerRepository {
  @override
  void build() {}

  @override
  Future<ContainerData?> getContainerData(String id) async =>
      {'home': _home, 'work': _work}[id];

  @override
  Future<String?> siteAssignedContainerId(Uri uri) async =>
      uri.host == 'work.example' ? 'work' : null;
}

class _NoCleanerRules extends UrlCleanerCatalogService {
  @override
  Future<List<UrlCleanerRule>> build() async => const [];
}

class _NoShorteners extends UrlUnshortenerService {
  @override
  Future<Set<String>> build() async => const {};
}

typedef _Opened = ({
  Uri? url,
  String? verbatimUrl,
  TabContainerSelection containerSelection,
  bool launchedFromIntent,
  TabBackBehavior? onBackBehavior,
});

/// Records the tabs the sheet opens instead of opening them.
class _RecordingTabs extends TabRepository {
  _RecordingTabs(this.opened);

  final List<_Opened> opened;

  @override
  void build() {}

  @override
  Future<String> addTab({
    required TabMode tabMode,
    Uri? url,
    String? verbatimUrl,
    required bool selectTab,
    bool startLoading = true,
    String? parentId,
    LoadUrlFlags flags = LoadUrlFlags.NONE,
    Source source = Internal.newTab,
    HistoryMetadataKey? historyMetadata,
    Map<String, String>? additionalHeaders,
    TabContainerSelection containerSelection =
        const TabContainerSelection.useSelected(),
    bool launchedFromIntent = false,
    TabBackBehavior? onBackBehavior,
    void Function(String tabId)? onCreated,
    bool parentIsReferrer = true,
    FutureOr<bool> Function()? stillWanted,
    String? routeOf,
  }) async {
    opened.add((
      url: url,
      verbatimUrl: verbatimUrl,
      containerSelection: containerSelection,
      launchedFromIntent: launchedFromIntent,
      onBackBehavior: onBackBehavior,
    ));
    return 'tab-${opened.length}';
  }

  @override
  Future<T> openCustomTabIn<T>(
    ContainerData? container,
    Future<T> Function(ContainerData? container) launch,
  ) => launch(container);
}

/// Opens every Custom Tab it is asked for, as `custom-1`.
class _CustomTabs extends HistoryExclusionGenerations {
  @override
  Future<String?> openCustomTab({
    required Uri url,
    String? verbatimUrl,
    required bool private,
    required String? contextId,
    required List<String> containerIds,
    bool Function()? stillWanted,
  }) async => 'custom-1';
}

/// Opens [shared] (`https://work.example/` by default) from the sheet as
/// [sheet] is configured, with "Open in new tab", and returns what was asked
/// of the tab repository.
Future<_Opened> _openFromSheet(
  WidgetTester tester,
  OpenSharedContent Function(Uri url) sheet, {
  String shared = 'https://work.example/',
}) async {
  final (:opened, result: _) = await _showSheet(tester, sheet, shared: shared);

  await tester.tap(find.text('Open in new tab'));
  await _settle(tester);

  expect(opened, hasLength(1));
  // The sheet closed over what it opened.
  expect(find.text('under'), findsOneWidget);
  return opened.single;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Shows the sheet for [shared] as [sheet] is configured. Returns the tabs it
/// asks for and what it closes with.
Future<({List<_Opened> opened, Future<Object?> result})> _showSheet(
  WidgetTester tester,
  OpenSharedContent Function(Uri url) sheet, {
  String shared = 'https://work.example/',
}) async {
  tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
    const BasicMessageChannel<Object?>(_resolveAppLink, _codec),
    (message) async => <Object?>[null],
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler(
      const BasicMessageChannel<Object?>(_resolveAppLink, _codec),
      null,
    ),
  );

  final opened = <_Opened>[];
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const Scaffold(body: Text('under')),
        routes: [
          GoRoute(
            path: 'sheet',
            builder: (context, state) =>
                Scaffold(body: sheet(Uri.parse(shared))),
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        containerRepositoryProvider.overrideWith(_FakeContainers.new),
        selectedContainerDataProvider.overrideWith(
          (ref) => Stream.value(_home),
        ),
        generalSettingsWithDefaultsProvider.overrideWithValue(
          GeneralSettings.withDefaults(),
        ),
        urlCleanerCatalogServiceProvider.overrideWith(_NoCleanerRules.new),
        urlUnshortenerServiceProvider.overrideWith(_NoShorteners.new),
        tabRepositoryProvider.overrideWith(() => _RecordingTabs(opened)),
        historyExclusionGenerationsProvider.overrideWith(_CustomTabs.new),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: appMessengerBuilder,
      ),
    ),
  );
  final result = router.push<Object?>('/sheet');
  // The selected container arrives, then the site assignment is looked up.
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(const Duration(milliseconds: 400));
  }

  return (opened: opened, result: result);
}

ContainerData? _containerOf(TabContainerSelection selection) =>
    switch (selection) {
      SpecificContainerTabSelection(:final container) => container,
      _ => fail('expected a specific container, got $selection'),
    };

void main() {
  group('closes with what it opened', () {
    OpenSharedContent sharedLink(Uri url) => OpenSharedContent(sharedUrl: url);

    testWidgets('a tab', (tester) async {
      final (:opened, :result) = await _showSheet(tester, sharedLink);
      await tester.tap(find.text('Open in new tab'));
      await _settle(tester);

      expect(opened, hasLength(1));
      expect(await result, SharedContentOpened.tab);
    });

    testWidgets('something outside the tab list for a Custom Tab', (
      tester,
    ) async {
      final (:opened, :result) = await _showSheet(tester, sharedLink);
      await tester.tap(find.text('Open in custom tab'));
      await _settle(tester);

      expect(opened, isEmpty);
      expect(await result, SharedContentOpened.other);
    });

    testWidgets('nothing when dismissed', (tester) async {
      final (:opened, :result) = await _showSheet(tester, sharedLink);
      await tester.binding.handlePopRoute();
      await _settle(tester);

      expect(find.text('under'), findsOneWidget);
      expect(opened, isEmpty);
      expect(await result, isNull);
    });
  });

  testWidgets('a link another app shares opens in the container its site is '
      'assigned to, and back leaves the app', (tester) async {
    final opened = await _openFromSheet(
      tester,
      (url) => OpenSharedContent(sharedUrl: url),
    );
    expect(_containerOf(opened.containerSelection)?.id, 'work');
    expect(opened.launchedFromIntent, isTrue);
    expect(opened.onBackBehavior, isNull);
    // A link opens as parsed.
    expect(opened.verbatimUrl, isNull);
  });

  testWidgets('a file another app hands over opens by the address it sent, '
      'which Uri would lowercase', (tester) async {
    // Android matches a content authority and the grant on its URI exactly;
    // lowercased, this one names no provider at all.
    const sent =
        'content://com.mi.android.globalFileexplorer.myprovider/'
        'external_files/Download/Report.pdf';

    final opened = await _openFromSheet(
      tester,
      (url) => OpenSharedContent(sharedUrl: url, verbatimUrl: sent),
      shared: sent,
    );

    expect(opened.verbatimUrl, sent);
  });

  testWidgets('a bookmark asked about on Home keeps the container Home shows '
      'for a site assigned to another, and back returns Home (#9)', (
    tester,
  ) async {
    final opened = await _openFromSheet(
      tester,
      (url) => OpenSharedContent(
        sharedUrl: url,
        back: OpenedTabBack.browserHome,
        bookmark: true,
        keepSelectedContainer: true,
      ),
    );
    expect(_containerOf(opened.containerSelection)?.id, 'home');
    expect(opened.launchedFromIntent, isFalse);
    expect(opened.onBackBehavior, isA<ReturnToBrowserHomeTabBackBehavior>());
  });

  testWidgets('a bookmark asked about in the library follows its site, and '
      'back does what it does in any tab', (tester) async {
    final opened = await _openFromSheet(
      tester,
      (url) => OpenSharedContent(
        sharedUrl: url,
        back: OpenedTabBack.tabDefault,
        bookmark: true,
      ),
    );
    expect(_containerOf(opened.containerSelection)?.id, 'work');
    expect(opened.launchedFromIntent, isFalse);
    expect(opened.onBackBehavior, isNull);
  });
}

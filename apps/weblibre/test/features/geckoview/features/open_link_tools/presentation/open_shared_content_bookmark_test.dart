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
import 'package:weblibre/core/routing/routes.dart';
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
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/selected_container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/widgets/compact_container_selector.dart';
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
  TabMode tabMode,
  TabContainerSelection containerSelection,
  bool launchedFromIntent,
  TabBackBehavior? onBackBehavior,
});

/// What the containers refuse, as the membership gate does, and how the user
/// answers "Resume {container} and open?".
class _Freezes {
  /// Containers that refuse a new isolated tab: frozen ones (D19).
  final frozen = <String>{};

  /// Containers that refuse any tab: ones being deleted.
  final deleting = <String>{};

  /// The containers "Resume {container} and open?" was asked for.
  final asked = <String>[];

  /// The isolated Custom Tabs asked for, refused ones included.
  final customTabs = <({String contextId, String? containerId})>[];

  /// How the user answers: by default Resume and open, which lifts the
  /// freeze.
  late Future<bool> Function(String containerId) answer = (containerId) async {
    frozen.remove(containerId);
    return true;
  };

  void refuse(TabMode tabMode, ContainerData? container) {
    final id = container?.id;
    if (id == null) return;
    if (deleting.contains(id)) throw ContainerBeingDeletedException(id);
    if (tabMode is IsolatedTabMode && frozen.contains(id)) {
      throw ContainerFrozenException(id);
    }
  }
}

class _FakeFreezeService extends ContainerFreezeService {
  _FakeFreezeService(this.freezes);

  final _Freezes freezes;

  @override
  void build() {}

  @override
  Future<bool> resumeToOpen(String containerId) {
    freezes.asked.add(containerId);
    return freezes.answer(containerId);
  }
}

/// Records the tabs the sheet opens instead of opening them, refused ones
/// included.
class _RecordingTabs extends TabRepository {
  _RecordingTabs(this.opened, this.freezes);

  final List<_Opened> opened;
  final _Freezes freezes;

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
      tabMode: tabMode,
      containerSelection: containerSelection,
      launchedFromIntent: launchedFromIntent,
      onBackBehavior: onBackBehavior,
    ));
    freezes.refuse(tabMode, switch (containerSelection) {
      SpecificContainerTabSelection(:final container) => container,
      _ => null,
    });
    return 'tab-${opened.length}';
  }

  @override
  Future<String?> openIsolatedCustomTab(
    String contextId,
    ContainerData? container, {
    required Future<String?> Function() launch,
  }) async {
    freezes.customTabs.add((contextId: contextId, containerId: container?.id));
    freezes.refuse(TabMode.isolated(contextId), container);
    return await launch();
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
///
/// [freezes] says what the containers refuse; [settings] default to the
/// defaults.
Future<({List<_Opened> opened, Future<Object?> result})> _showSheet(
  WidgetTester tester,
  OpenSharedContent Function(Uri url) sheet, {
  String shared = 'https://work.example/',
  _Freezes? freezes,
  GeneralSettings? settings,
}) async {
  final refusals = freezes ?? _Freezes();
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
          settings ?? GeneralSettings.withDefaults(),
        ),
        urlCleanerCatalogServiceProvider.overrideWith(_NoCleanerRules.new),
        urlUnshortenerServiceProvider.overrideWith(_NoShorteners.new),
        tabRepositoryProvider.overrideWith(
          () => _RecordingTabs(opened, refusals),
        ),
        historyExclusionGenerationsProvider.overrideWith(_CustomTabs.new),
        containerFreezeServiceProvider.overrideWith(
          () => _FakeFreezeService(refusals),
        ),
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

  // #756: a new isolated tab brings a storage of its own into its container,
  // which a freeze does not cover, so a frozen container refuses it (D19).
  // The sheet asks to resume the container, and opens it once more when it
  // was resumed.
  group('an isolated tab into a frozen container (#756)', () {
    const frozenMessage = 'Resume the container first';
    final isolatedByDefault = GeneralSettings.withDefaults(
      storedDefaultCreateTabType: TabType.isolated,
    );
    OpenSharedContent sharedLink(Uri url) => OpenSharedContent(sharedUrl: url);

    /// Work, where `work.example` opens, is frozen.
    _Freezes workFrozen() => _Freezes()..frozen.add('work');

    void expectSheetOpen() {
      expect(find.text('Open in new tab'), findsOneWidget);
      expect(find.text('under'), findsNothing);
    }

    testWidgets('asks to resume it, and on Resume opens the tab it was asked '
        'for, though the sheet changed meanwhile', (tester) async {
      final freezes = workFrozen();
      final answer = Completer<bool>();
      freezes.answer = (_) => answer.future;
      final (:opened, :result) = await _showSheet(
        tester,
        sharedLink,
        freezes: freezes,
        settings: isolatedByDefault,
      );

      await tester.tap(find.text('Open in new tab'));
      await _settle(tester);
      expect(freezes.asked, ['work']);
      expect(opened, hasLength(1));

      // Edited while Resume runs: another site, which opens in Home.
      await tester.enterText(
        find.byType(TextFormField),
        'https://other.example/',
      );
      await _settle(tester);
      expect(
        tester
            .widget<CompactContainerSelector>(
              find.byType(CompactContainerSelector),
            )
            .selectedContainer
            ?.id,
        'home',
      );

      freezes.frozen.remove('work');
      answer.complete(true);
      await _settle(tester);

      expect(freezes.asked, ['work']);
      expect(opened, hasLength(2));
      for (final open in opened) {
        expect(open.url, Uri.parse('https://work.example/'));
        expect(open.verbatimUrl, isNull);
        expect(_containerOf(open.containerSelection)?.id, 'work');
        expect(open.tabMode, isA<IsolatedTabMode>());
      }
      // The same new storage, not one minted for the second attempt.
      expect(opened.last.tabMode, opened.first.tabMode);
      expect(await result, SharedContentOpened.tab);
      expect(find.text(frozenMessage), findsNothing);
    });

    testWidgets('opens nothing when the user cancels, and the sheet stays', (
      tester,
    ) async {
      final freezes = workFrozen()..answer = (_) async => false;
      final (:opened, result: _) = await _showSheet(
        tester,
        sharedLink,
        freezes: freezes,
        settings: isolatedByDefault,
      );

      await tester.tap(find.text('Open in new tab'));
      await _settle(tester);

      expect(freezes.asked, ['work']);
      expect(opened, hasLength(1));
      expectSheetOpen();
      // The answer says that nothing was opened; the refusal is not repeated.
      expect(find.text(frozenMessage), findsNothing);
    });

    testWidgets('asks the same for an isolated Custom Tab, which opens on '
        'Resume', (tester) async {
      final freezes = workFrozen();
      final (:opened, :result) = await _showSheet(
        tester,
        sharedLink,
        freezes: freezes,
        settings: isolatedByDefault,
      );

      await tester.tap(find.text('Open in custom tab'));
      await _settle(tester);

      expect(freezes.asked, ['work']);
      expect(freezes.customTabs, hasLength(2));
      expect(freezes.customTabs.last, freezes.customTabs.first);
      expect(freezes.customTabs.first.containerId, 'work');
      expect(opened, isEmpty);
      expect(await result, SharedContentOpened.other);
    });

    testWidgets('opens no isolated Custom Tab when the user cancels', (
      tester,
    ) async {
      final freezes = workFrozen()..answer = (_) async => false;
      await _showSheet(
        tester,
        sharedLink,
        freezes: freezes,
        settings: isolatedByDefault,
      );

      await tester.tap(find.text('Open in custom tab'));
      await _settle(tester);

      expect(freezes.asked, ['work']);
      expect(freezes.customTabs, hasLength(1));
      expectSheetOpen();
      expect(find.text(frozenMessage), findsNothing);
    });

    testWidgets('opens nothing once the sheet was dismissed while Resume '
        'ran', (tester) async {
      final freezes = workFrozen();
      final answer = Completer<bool>();
      freezes.answer = (_) => answer.future;
      final (:opened, :result) = await _showSheet(
        tester,
        sharedLink,
        freezes: freezes,
        settings: isolatedByDefault,
      );

      await tester.tap(find.text('Open in new tab'));
      await _settle(tester);
      expect(freezes.asked, ['work']);

      await tester.binding.handlePopRoute();
      await _settle(tester);
      freezes.frozen.remove('work');
      answer.complete(true);
      await _settle(tester);

      expect(opened, hasLength(1));
      expect(await result, isNull);
      expect(find.text('under'), findsOneWidget);
    });

    testWidgets('asks once: a second refusal after Resume is said as before, '
        'and taps while it is asked open nothing', (tester) async {
      final freezes = workFrozen();
      final answer = Completer<bool>();
      // Resumed, and refused again all the same (a freeze started again).
      freezes.answer = (_) => answer.future;
      final (:opened, result: _) = await _showSheet(
        tester,
        sharedLink,
        freezes: freezes,
        settings: isolatedByDefault,
      );

      await tester.tap(find.text('Open in new tab'));
      await _settle(tester);
      await tester.tap(find.text('Open in new tab'));
      await tester.tap(find.text('Open in custom tab'));
      await _settle(tester);

      expect(freezes.asked, ['work']);
      expect(opened, hasLength(1));
      expect(freezes.customTabs, isEmpty);

      answer.complete(true);
      await _settle(tester);

      expect(freezes.asked, ['work']);
      expect(opened, hasLength(2));
      expectSheetOpen();
      expect(find.text(frozenMessage), findsOneWidget);
    });

    testWidgets('a container being deleted is said as before, with nothing '
        'asked', (tester) async {
      final freezes = _Freezes()..deleting.add('work');
      final (:opened, result: _) = await _showSheet(
        tester,
        sharedLink,
        freezes: freezes,
        settings: isolatedByDefault,
      );

      await tester.tap(find.text('Open in new tab'));
      await _settle(tester);

      expect(freezes.asked, isEmpty);
      expect(opened, hasLength(1));
      expectSheetOpen();
      expect(find.text('This container is being deleted'), findsOneWidget);
    });

    testWidgets('a regular tab opens into the frozen container at once, held '
        'there, with nothing asked', (tester) async {
      final freezes = workFrozen();
      final (:opened, :result) = await _showSheet(
        tester,
        sharedLink,
        freezes: freezes,
      );

      await tester.tap(find.text('Open in new tab'));
      await _settle(tester);

      expect(freezes.asked, isEmpty);
      expect(opened, hasLength(1));
      expect(opened.single.tabMode, isA<RegularTabMode>());
      expect(_containerOf(opened.single.containerSelection)?.id, 'work');
      expect(await result, SharedContentOpened.tab);
    });
  });
}

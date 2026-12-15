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

import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_container_selection.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/utils/browser_reveal_actions.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_freeze.dart';
import 'package:weblibre/features/web_search/presentation/open_in_new_tab.dart';
import 'package:weblibre/presentation/widgets/browser_sheet_surface.dart';

import '../../../tabs/presentation/utils/no_container_freezes.dart';
import '../../domain/services/browser_reveal_harness.dart';

const _openedInBackground = 'New tab opened in background';

/// Opens every tab it is asked for as `tab-1`, `tab-2`, …
class _Tabs extends TabRepository {
  // A test fake: the tests read back what it was asked.
  // ignore: riverpod_lint/avoid_public_notifier_properties
  final opened = <Uri?>[];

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
    opened.add(url);
    return 'tab-${opened.length}';
  }

  // ignore: riverpod_lint/avoid_public_notifier_properties
  final selected = <String>[];

  // ignore: riverpod_lint/avoid_public_notifier_properties
  /// What the engine lists as open.
  List<String> openTabIds = ['tab-1', 'tab-2'];

  // ignore: riverpod_lint/avoid_public_notifier_properties
  /// By old tab: the tab that took its place.
  final replacedBy = <String, String>{};

  @override
  Future<String?> openTabStandingFor(String tabId) async {
    final standing = replacedBy[tabId] ?? tabId;
    return openTabIds.contains(standing) ? standing : null;
  }

  // ignore: riverpod_lint/avoid_public_notifier_properties
  /// What [selectTab] reports: false as when the tab's routing is not ready.
  bool selects = true;

  @override
  Future<bool> selectTab(String requestedTabId) async {
    selected.add(requestedTabId);
    return selects;
  }
}

/// The search screen's stand-in: a web search result, opened in a new tab by
/// the app's own opener.
class _SearchWithResult extends HookConsumerWidget {
  const _SearchWithResult();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    body: Column(
      children: [
        const Text('search'),
        TextButton(
          onPressed: () => ref
              .read(webSearchTabOpenerProvider)
              .open(
                context,
                ref,
                Uri.parse('https://result.example/'),
                target: const WebSearchOpenTarget(
                  tabMode: TabMode.regular,
                  containerSelection: TabContainerSelection.unassigned(),
                ),
              ),
          child: const Text('result'),
        ),
      ],
    ),
  );
}

void main() {
  /// The search screen pushed from outside over a container editor with a
  /// draft, as shared text would push it.
  Future<(RevealHarness, Future<Object?>)> searchOverEditor(
    WidgetTester tester, {
    Widget searchPage = const RevealTestPage('search'),
  }) async {
    final harness = await RevealHarness.pump(
      tester,
      searchPage: searchPage,
      overrides: [
        tabRepositoryProvider.overrideWith(_Tabs.new),
        containerFreezeServiceProvider.overrideWith(NoContainerFreezes.new),
      ],
    );
    unawaited(harness.push('/browser/containers/edit'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'draft');
    final searchPushed = harness.push('/browser/search');
    await tester.pumpAndSettle();
    return (harness, searchPushed);
  }

  Future<void> revealFrom(
    WidgetTester tester,
    RevealHarness harness,
    String label,
  ) async {
    final context = harness.contextOf(label);
    final revealed = revealOpenedTab(
      context,
      harness.container.read,
      screenRoute: ModalRoute.of(context),
    );
    await tester.pumpAndSettle();
    await revealed;
  }

  testWidgets('blocked, only the search screen closes, through GoRouter, '
      'and says the tab opened in the background', (tester) async {
    final (harness, searchPushed) = await searchOverEditor(tester);
    var searchPopped = false;
    unawaited(searchPushed.then((_) => searchPopped = true));

    await revealFrom(tester, harness, 'search');

    expect(harness.pageNames, [BrowserRoute.name, ContainerEditRoute.name]);
    expect(searchPopped, isTrue, reason: 'its push completed');
    expect(find.text('search'), findsNothing);
    expect(find.text('draft'), findsOneWidget);
    expect(find.text(_openedInBackground), findsOneWidget);
  });

  testWidgets('a web search result opened in a new tab over an editor '
      'closes only the search screen', (tester) async {
    final (harness, _) = await searchOverEditor(
      tester,
      searchPage: const _SearchWithResult(),
    );

    await tester.tap(find.text('result'));
    await tester.pumpAndSettle();

    final tabs =
        harness.container.read(tabRepositoryProvider.notifier) as _Tabs;
    expect(tabs.opened, [Uri.parse('https://result.example/')]);
    expect(harness.pageNames, [BrowserRoute.name, ContainerEditRoute.name]);
    expect(find.text('draft'), findsOneWidget);
    expect(find.text(_openedInBackground), findsOneWidget);
  });

  testWidgets('a web search result opened with nothing protected under the '
      'search screen goes to the browser', (tester) async {
    final harness = await RevealHarness.pump(
      tester,
      searchPage: const _SearchWithResult(),
      overrides: [
        tabRepositoryProvider.overrideWith(_Tabs.new),
        containerFreezeServiceProvider.overrideWith(NoContainerFreezes.new),
      ],
    );
    unawaited(harness.push('/settings'));
    await tester.pumpAndSettle();
    unawaited(harness.push('/browser/search'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('result'));
    await tester.pumpAndSettle();

    expect(harness.pageNames, [BrowserRoute.name]);
    expect(find.text(_openedInBackground), findsNothing);
  });

  testWidgets('with a newer route over the search screen, both stay', (
    tester,
  ) async {
    final (harness, _) = await searchOverEditor(tester);
    final context = harness.contextOf('search');
    final screenRoute = ModalRoute.of(context);
    unawaited(harness.push('/settings'));
    await tester.pumpAndSettle();

    final revealed = revealOpenedTab(
      context,
      harness.container.read,
      screenRoute: screenRoute,
    );
    await tester.pumpAndSettle();
    await revealed;

    expect(harness.pageNames, [
      BrowserRoute.name,
      ContainerEditRoute.name,
      'SearchRoute',
      'SettingsRoute',
    ]);
    expect(find.text('settings'), findsOneWidget);
  });

  testWidgets('opened from the page preview while blocked, neither the '
      'preview nor the search screen closes', (tester) async {
    final (harness, _) = await searchOverEditor(tester);
    harness.navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('preview')),
      ),
    );
    await tester.pumpAndSettle();

    await revealFrom(tester, harness, 'preview');

    expect(find.text('preview'), findsOneWidget);
    expect(harness.pageNames.last, 'SearchRoute');
    expect(find.text(_openedInBackground), findsOneWidget);
  });

  testWidgets('an edited Open link sheet under the search screen keeps its '
      'text', (tester) async {
    final harness = await RevealHarness.pump(tester);
    unawaited(harness.push('/browser/open_content'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'https://edited.example/');
    unawaited(harness.push('/browser/search'));
    await tester.pumpAndSettle();

    await revealFrom(tester, harness, 'search');

    expect(harness.pageNames, [BrowserRoute.name, OpenSharedContentRoute.name]);
    expect(find.text('https://edited.example/'), findsOneWidget);
  });

  testWidgets('nothing protected: the browser shows and nothing is said', (
    tester,
  ) async {
    final harness = await RevealHarness.pump(tester);
    unawaited(harness.push('/settings'));
    await tester.pumpAndSettle();

    await revealFrom(tester, harness, 'settings');

    expect(harness.pageNames, [BrowserRoute.name]);
    expect(find.text(_openedInBackground), findsNothing);
  });

  group('the Send Tab message', () {
    late _Tabs tabs;

    Future<RevealHarness> pump(WidgetTester tester) {
      tabs = _Tabs();
      return RevealHarness.pump(
        tester,
        overrides: [
          tabRepositoryProvider.overrideWith(() => tabs),
          containerFreezeServiceProvider.overrideWith(NoContainerFreezes.new),
        ],
      );
    }

    void showReceived(RevealHarness harness, String label) =>
        showReceivedTabsMessage(
          harness.contextOf(label),
          harness.container.read,
          ['tab-1', 'tab-2'],
        );

    Future<void> tapShow(WidgetTester tester) async {
      await tester.tap(find.text('Show').last);
      await tester.pumpAndSettle();
    }

    testWidgets(
      'Show selects the last tab of the batch and shows the browser',
      (tester) async {
        final harness = await pump(tester);
        unawaited(harness.push('/settings'));
        await tester.pumpAndSettle();
        showReceived(harness, 'settings');
        await tester.pumpAndSettle();

        expect(find.text('Opened 2 tabs from another device'), findsWidgets);
        await tapShow(tester);

        expect(tabs.selected, ['tab-2']);
        expect(harness.pageNames, [BrowserRoute.name]);
      },
    );

    testWidgets('Show still works once the sheet that showed it is gone', (
      tester,
    ) async {
      final harness = await pump(tester);
      unawaited(
        showBrowserSheet<void>(
          context: harness.contextOf('browser'),
          builder: (_) => const Text('menu'),
        ),
      );
      await tester.pumpAndSettle();
      // Sync now shows the message, then closes the ⋮ menu.
      showReceived(harness, 'menu');
      harness.navigator.pop();
      await tester.pumpAndSettle();
      unawaited(harness.push('/settings'));
      await tester.pumpAndSettle();

      await tapShow(tester);

      expect(tabs.selected, ['tab-2']);
      expect(harness.pageNames, [BrowserRoute.name]);
    });

    testWidgets('no Show while the browser cannot be shown', (tester) async {
      final harness = await pump(tester);
      unawaited(harness.push('/browser/containers/edit'));
      await tester.pumpAndSettle();
      showReceived(harness, 'editor');
      await tester.pumpAndSettle();

      expect(find.text('Opened 2 tabs from another device'), findsWidgets);
      expect(find.text('Show'), findsNothing);
    });

    testWidgets('Show does nothing once the browser cannot be shown', (
      tester,
    ) async {
      final harness = await pump(tester);
      unawaited(harness.push('/settings'));
      await tester.pumpAndSettle();
      showReceived(harness, 'settings');
      await tester.pumpAndSettle();
      unawaited(harness.push('/browser/containers/edit'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'draft');

      await tapShow(tester);

      expect(tabs.selected, isEmpty);
      expect(harness.pageNames.last, ContainerEditRoute.name);
      expect(find.text('draft'), findsOneWidget);
    });

    testWidgets('Show does nothing for a tab closed meanwhile', (tester) async {
      final harness = await pump(tester);
      unawaited(harness.push('/settings'));
      await tester.pumpAndSettle();
      showReceived(harness, 'settings');
      await tester.pumpAndSettle();
      tabs.openTabIds = ['tab-1'];

      await tapShow(tester);

      expect(tabs.selected, isEmpty);
      expect(harness.pageNames.last, 'SettingsRoute');
    });

    testWidgets('Show selects the tab that took the place of the one that '
        'arrived, and shows the browser', (tester) async {
      final harness = await pump(tester);
      unawaited(harness.push('/settings'));
      await tester.pumpAndSettle();
      showReceived(harness, 'settings');
      await tester.pumpAndSettle();
      // Its page redirected into another container's site, which reopened
      // it there.
      tabs
        ..openTabIds = ['tab-1', 'tab-3']
        ..replacedBy['tab-2'] = 'tab-3';

      await tapShow(tester);

      expect(tabs.selected, ['tab-3']);
      expect(harness.pageNames, [BrowserRoute.name]);
    });

    testWidgets('Show stays when the tab could not be selected', (
      tester,
    ) async {
      final harness = await pump(tester);
      unawaited(harness.push('/settings'));
      await tester.pumpAndSettle();
      showReceived(harness, 'settings');
      await tester.pumpAndSettle();
      tabs.selects = false;

      await tapShow(tester);

      expect(tabs.selected, ['tab-2']);
      expect(harness.pageNames.last, 'SettingsRoute');
    });
  });
}

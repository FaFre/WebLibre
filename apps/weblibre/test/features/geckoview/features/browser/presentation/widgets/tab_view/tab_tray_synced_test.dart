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
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/experimental/persist.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/entities/tab_view_filter_options.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/controllers/tab_tray_rows.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/controllers/tab_view_controllers.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/tab_view/tab_list_view.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/domain/entities/opened_tab_back.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/domain/entities/shared_content_opened.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/selected_container.dart';
import 'package:weblibre/features/sync/domain/entities/synced_tab_item.dart';
import 'package:weblibre/features/sync/domain/repositories/sync.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/data/providers.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';

import '../../../domain/services/browser_reveal_harness.dart';

/// [TabViewFilterController] without persistence.
class _TestTabViewFilterController extends TabViewFilterController {
  @override
  TabViewFilterOptions build() => TabViewFilterOptions.withDefaults();
}

/// [SelectedContainer] without persistence: no container selected.
class _TestSelectedContainer extends SelectedContainer {
  @override
  String? build() => null;
}

/// The tab tray listing another device's tabs.
class _Tray extends StatelessWidget {
  final ScrollController scrollController;

  const _Tray(this.scrollController);

  @override
  Widget build(BuildContext context) => Scaffold(
    body: ViewTabListWidget(
      scrollController: scrollController,
      tabsReorderable: false,
      showNewTabFab: false,
      onClose: () {},
    ),
  );
}

void main() {
  /// Taps a synced tab, which asks how to open it.
  Future<RevealHarness> askAboutSyncedTab(WidgetTester tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(800, 900);
    addTearDown(tester.view.reset);
    final scrollController = ScrollController();
    addTearDown(scrollController.dispose);

    final harness = await RevealHarness.pump(
      tester,
      trayPage: _Tray(scrollController),
      overrides: [
        riverpodDatabaseStorageProvider.overrideWith(
          (ref) => Storage<String, String>.inMemory(),
        ),
        generalSettingsWithDefaultsProvider.overrideWith(
          (ref) => GeneralSettings.withDefaults().copyWith(
            enableLocalAiFeatures: false,
          ),
        ),
        effectiveTabsTrayScopeProvider.overrideWith(
          (ref) => TabsTrayScope.synced,
        ),
        syncedTabsForSelectedDeviceProvider.overrideWith(
          (ref) => [
            SyncedTabItem(
              deviceId: 'laptop',
              deviceName: 'Laptop',
              tab: SyncRemoteTab(
                title: 'Synced page',
                url: 'https://weblibre.eu/synced',
                lastUsed: 0,
                inactive: false,
              ),
            ),
          ],
        ),
        tabViewFilterControllerProvider.overrideWith(
          _TestTabViewFilterController.new,
        ),
        selectedContainerProvider.overrideWith(_TestSelectedContainer.new),
        selectedContainerDataProvider.overrideWith((ref) => Stream.value(null)),
        matchSortedContainersWithCountProvider.overrideWith(
          (ref, searchText) => const AsyncData([]),
        ),
        unassignedTabCountProvider.overrideWith((ref, args) => 0),
        syncIsAuthenticatedProvider.overrideWith((ref) => true),
        syncedTabsTotalCountProvider.overrideWith((ref) => Future.value(1)),
        tabTraySearchActiveProvider.overrideWith((ref) => false),
      ],
    );
    unawaited(harness.push(const TabViewRoute().location));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Synced page'));
    await tester.pumpAndSettle();
    expect(harness.pageNames.last, OpenSharedContentRoute.name);
    return harness;
  }

  testWidgets('a synced tab opened in a tab closes the tray, and back in it '
      'does not leave the app', (tester) async {
    final harness = await askAboutSyncedTab(tester);
    final sheet =
        harness.router.routerDelegate.currentConfiguration.matches.last
            as ImperativeRouteMatch;
    expect(
      sheet.matches.uri,
      Uri.parse(
        const OpenSharedContentRoute(
          sharedUrl: 'https://weblibre.eu/synced',
          back: OpenedTabBack.tabDefault,
        ).location,
      ),
    );

    harness.router.pop(SharedContentOpened.tab);
    await tester.pumpAndSettle();

    expect(harness.pageNames, [BrowserRoute.name]);
  });

  testWidgets('opened outside the browser, or not at all, it leaves the tray '
      'open', (tester) async {
    for (final opened in [SharedContentOpened.other, null]) {
      final harness = await askAboutSyncedTab(tester);

      harness.router.pop(opened);
      await tester.pumpAndSettle();

      expect(harness.pageNames, [
        BrowserRoute.name,
        TabViewRoute.name,
      ], reason: '$opened');
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });
}

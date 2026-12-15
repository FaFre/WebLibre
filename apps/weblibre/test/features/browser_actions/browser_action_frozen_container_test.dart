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
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/providers/router.dart';
import 'package:weblibre/features/browser_actions/data/models/browser_action.dart';
import 'package:weblibre/features/browser_actions/domain/services/browser_action_dispatcher.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_lock.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_detail_state.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/split_view/domain/providers/split_view.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_selection_result.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/tab.dart'
    as tab_data;
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_freeze.dart';
import 'package:weblibre/features/gestures/data/models/gesture_settings.dart';
import 'package:weblibre/features/gestures/domain/repositories/gesture_settings.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

import '../../presentation/widgets/app_messenger_builder.dart';

const _frozenMessage = 'Resume the container first';

final _work = ContainerData(
  id: 'work',
  name: 'work',
  color: Colors.blue,
  orderKey: 'work',
  metadata: ContainerMetadata.withDefaults(contextualIdentity: 'ctx-work'),
);

/// The containers that refuse a duplicate of the isolated tab `tab` or a
/// move into them, and the user's answer to "Resume {container} and open?".
class _Freezes {
  final frozen = {'work'};
  final asked = <String>[];
  final duplicated = <String>[];
  final moved = <String>[];

  /// Resumes by default.
  Future<bool> Function(String containerId) answer = (_) async => true;
}

class _Tabs extends TabRepository {
  _Tabs(this.freezes);

  final _Freezes freezes;

  @override
  void build() {}

  @override
  Future<String> duplicateTab({
    required String selectTabId,
    required ContainerData? containerData,
    required bool selectTab,
  }) async {
    freezes.duplicated.add(selectTabId);
    final id = containerData?.id;
    if (freezes.frozen.contains(id)) throw ContainerFrozenException(id!);
    return 'copy-${freezes.duplicated.length}';
  }

  @override
  Future<bool> selectTab(String tabId) async => true;
}

class _TabData extends tab_data.TabDataRepository {
  _TabData(this.freezes);

  final _Freezes freezes;

  @override
  void build() {}

  @override
  Future<ContainerData?> getContainerForCopy(String tabId) async => _work;

  @override
  Future<ContainerMoveResult> assignContainer(
    String tabId,
    ContainerData targetContainer, {
    bool closeOldTab = true,
    Uri? replacementUrl,
  }) async {
    freezes.moved.add(targetContainer.id);
    return freezes.frozen.contains(targetContainer.id)
        ? ContainerMoveResult.containerFrozen
        : ContainerMoveResult.moved;
  }
}

class _Containers extends ContainerRepository {
  @override
  void build() {}

  @override
  Future<ContainerData?> getContainerData(String id) async =>
      id == 'work' ? _work : null;
}

/// The container picker: picks Work.
class _PicksWork extends HookWidget {
  const _PicksWork();

  @override
  Widget build(BuildContext context) {
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => context.pop(const ContainerSelectionResult.selected('work')),
      );
      return null;
    }, const []);
    return const Scaffold(body: SizedBox());
  }
}

class _Freeze extends ContainerFreezeService {
  _Freeze(this.freezes);

  final _Freezes freezes;

  @override
  void build() {}

  @override
  Future<bool> resumeToOpen(String containerId) {
    freezes.asked.add(containerId);
    return freezes.answer(containerId);
  }

  @override
  Future<bool?> resumeToMove(String tabId, String? targetId) {
    freezes.asked.add(targetId!);
    return freezes.answer(targetId);
  }
}

void main() {
  late ProviderContainer container;

  Future<void> pump(WidgetTester tester, _Freezes freezes) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const Scaffold(body: SizedBox()),
        ),
        GoRoute(
          path: '/browser/select_container',
          builder: (context, state) => const _PicksWork(),
        ),
      ],
    );
    addTearDown(router.dispose);

    container = ProviderContainer(
      overrides: [
        routerProvider.overrideWith((ref) => Future.value(router)),
        generalSettingsWithDefaultsProvider.overrideWith(
          (ref) => GeneralSettings.withDefaults(),
        ),
        gestureSettingsWithDefaultsProvider.overrideWith(
          (ref) => GestureSettings.withDefaults(enabled: false),
        ),
        splitPairShownProvider.overrideWithValue(null),
        tabStateProvider.overrideWith((ref, tabId) => null),
        isTabAsleepProvider('tab').overrideWithValue(false),
        tabRepositoryProvider.overrideWith(() => _Tabs(freezes)),
        tab_data.tabDataRepositoryProvider.overrideWith(
          () => _TabData(freezes),
        ),
        containerRepositoryProvider.overrideWith(_Containers.new),
        containerFreezeServiceProvider.overrideWith(() => _Freeze(freezes)),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: appMessengerBuilder,
          routerConfig: router,
        ),
      ),
    );
  }

  Future<void> runAction(WidgetTester tester, BrowserAction action) async {
    final running = container
        .read(browserActionDispatcherProvider.notifier)
        .run(action, tabId: 'tab');
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.runAsync(() => running);
    await tester.pumpAndSettle();
  }

  Future<void> duplicate(WidgetTester tester) =>
      runAction(tester, BrowserAction.duplicateTab);

  testWidgets('a duplicate a frozen container refuses asks to resume it, and '
      'is made once it is resumed', (tester) async {
    final freezes = _Freezes();
    freezes.answer = (containerId) async {
      freezes.frozen.remove(containerId);
      return true;
    };
    await pump(tester, freezes);

    await duplicate(tester);

    expect(freezes.asked, ['work']);
    expect(freezes.duplicated, ['tab', 'tab']);
    expect(find.text(_frozenMessage), findsNothing);
  });

  testWidgets('Cancel makes no duplicate, and the refusal is not said again', (
    tester,
  ) async {
    final freezes = _Freezes()..answer = (_) async => false;
    await pump(tester, freezes);

    await duplicate(tester);

    expect(freezes.asked, ['work']);
    expect(freezes.duplicated, ['tab']);
    expect(find.text(_frozenMessage), findsNothing);
  });

  testWidgets('a second refusal after the Resume is said', (tester) async {
    // Resumed, and refused all the same.
    final freezes = _Freezes();
    await pump(tester, freezes);

    await duplicate(tester);

    expect(freezes.asked, ['work']);
    expect(freezes.duplicated, ['tab', 'tab']);
    expect(find.text(_frozenMessage), findsOneWidget);
  });

  group('moving the tab into a container', () {
    testWidgets('a frozen one is asked to resume, and the tab moves once it '
        'is resumed', (tester) async {
      final freezes = _Freezes();
      freezes.answer = (containerId) async {
        freezes.frozen.remove(containerId);
        return true;
      };
      await pump(tester, freezes);

      await runAction(tester, BrowserAction.moveTabToContainer);

      expect(freezes.asked, ['work']);
      expect(freezes.moved, ['work', 'work']);
      expect(find.text(_frozenMessage), findsNothing);
    });

    testWidgets('Cancel leaves the tab, and the refusal is not said again', (
      tester,
    ) async {
      final freezes = _Freezes()..answer = (_) async => false;
      await pump(tester, freezes);

      await runAction(tester, BrowserAction.moveTabToContainer);

      expect(freezes.asked, ['work']);
      expect(freezes.moved, ['work']);
      expect(find.text(_frozenMessage), findsNothing);
    });
  });
}

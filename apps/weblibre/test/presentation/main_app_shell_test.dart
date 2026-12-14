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
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:exceptions/exceptions.dart';
// What packages that have not moved to material_ui yet read their theme from.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as sdk show Theme;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/providers/router.dart';
import 'package:weblibre/domain/services/app_initialization.dart';
import 'package:weblibre/features/geckoview/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/database.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/providers.dart';
import 'package:weblibre/features/sync/domain/repositories/sync.dart';
import 'package:weblibre/features/web_search/domain/controllers/sandbox_capture_controller.dart';
import 'package:weblibre/presentation/main_app.dart';
import 'package:weblibre/presentation/widgets/navigation_bar_protection.dart';

class _Initialized extends AppInitializationService {
  @override
  Result<
    ({
      bool initialized,
      AppInitializationStage? stage,
      List<ErrorMessage> errors,
    })
  >
  build() => Result.success((
    initialized: true,
    stage: null,
    errors: <ErrorMessage>[],
  ));
}

class _EngineReady extends EngineReadyState {
  @override
  bool build() => true;

  @override
  Future<bool> waitUntilReady({Duration timeout = Duration.zero}) =>
      Future.value(true);
}

final _pageKey = GlobalKey();

/// Pumps the app's own shell around one go_router page built the default way,
/// as most typed routes are.
Future<void> _pumpApp(WidgetTester tester) async {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(body: SizedBox.expand(key: _pageKey)),
      ),
    ],
  );
  addTearDown(router.dispose);

  final theme = ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFB00020)),
    pageTransitionsTheme: const NavigationBarProtectedPageTransitionsTheme(),
  );

  final database = TabDatabase(
    DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ),
  );
  addTearDown(database.close);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appInitializationServiceProvider.overrideWith(_Initialized.new),
        routerProvider.overrideWithValue(AsyncValue.data(router)),
        tabDatabaseProvider.overrideWithValue(database),
        // The shell's snackbar listeners, which would start the engine-backed
        // services behind them.
        syncEventProvider.overrideWith((ref) => Future.value((null, null))),
        sandboxCaptureErrorsProvider.overrideWith(
          (ref) => const Stream.empty(),
        ),
        engineReadyStateProvider.overrideWith(_EngineReady.new),
      ],
      child: MainApp(
        theme: theme,
        darkTheme: theme,
        themeMode: ThemeMode.light,
        uiScaleFactor: 1,
        disableAnimations: false,
        locale: const Locale('de'),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  // go_router picks the page type by looking for a `MaterialApp` above it. When
  // that is not the class go_router itself was built against, every default
  // route falls back to a page without transitions, and so without the theme
  // that keeps screens above the navigation buttons.
  testWidgets('a router page goes through the page transitions theme', (
    tester,
  ) async {
    await _pumpApp(tester);

    expect(find.byType(NavigationBarProtection), findsOneWidget);
  });

  testWidgets('a router page has Material localizations of the app locale', (
    tester,
  ) async {
    await _pumpApp(tester);

    expect(
      MaterialLocalizations.of(_pageKey.currentContext!).backButtonTooltip,
      'Zurück',
    );
  });

  testWidgets('a package on the SDK Material gets the app theme', (
    tester,
  ) async {
    await _pumpApp(tester);

    final context = _pageKey.currentContext!;
    expect(
      sdk.Theme.of(context).colorScheme.primary,
      Theme.of(context).colorScheme.primary,
    );
  });
}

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
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/domain/entities/menu_layout.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/widgets/sections/quick_links_section.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_freeze.dart';
import 'package:weblibre/features/small_web/presentation/controllers/small_web_mode_controller.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

/// Refused by the frozen selected container the first time, as an isolated
/// Small Web tab is; entered after that.
class _SmallWeb extends SmallWebModeController {
  /// One entry per time Small Web was entered.
  final entries = <int>[];

  @override
  String? build() => null;

  @override
  Future<void> enter() async {
    entries.add(entries.length + 1);
    if (entries.length == 1) throw const ContainerFrozenException('home');
  }
}

class _Freeze extends ContainerFreezeService {
  final asked = <String>[];

  @override
  void build() {}

  @override
  Future<bool> resumeToOpen(String containerId) async {
    asked.add(containerId);
    return true;
  }
}

void main() {
  testWidgets('Small Web into a frozen container closes the menu once, and '
      'enters once resumed', (tester) async {
    final smallWeb = _SmallWeb();
    final freeze = _Freeze();
    final navigator = GlobalKey<NavigatorState>();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          smallWebModeControllerProvider.overrideWith(() => smallWeb),
          containerFreezeServiceProvider.overrideWith(() => freeze),
        ],
        child: MaterialApp(
          navigatorKey: navigator,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: Text('browser')),
        ),
      ),
    );
    // The menu, over the browser.
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(
          body: QuickLinksSection(items: [MenuItemType.smallWeb]),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Small Web'));
    await tester.pumpAndSettle();

    expect(freeze.asked, ['home']);
    expect(smallWeb.entries, hasLength(2));
    // Only the menu closed: the browser under it stays.
    expect(find.text('browser'), findsOneWidget);
    expect(navigator.currentState!.canPop(), isFalse);
  });
}

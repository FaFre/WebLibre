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
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/presentation/hooks/menu_controller.dart';

/// A page whose ⋮ menu Back closes, and which can drop the menu's anchor
/// while keeping the hook, as a row does when it starts selecting.
class _Page extends HookWidget {
  final ValueNotifier<bool> showAnchor;

  const _Page({required this.showAnchor});

  @override
  Widget build(BuildContext context) {
    final menu = useMenuController();
    final callbacks = useBackClosesMenu(menu);
    final show = useValueListenable(showAnchor);

    return Scaffold(
      body: Center(
        child: show
            ? MenuAnchor(
                controller: menu,
                onOpen: callbacks.onOpen,
                onClose: callbacks.onClose,
                menuChildren: [
                  MenuItemButton(onPressed: () {}, child: const Text('item')),
                ],
                builder: (context, controller, child) => IconButton(
                  onPressed: controller.open,
                  icon: const Icon(Icons.more_vert),
                ),
              )
            : const Text('no anchor'),
      ),
    );
  }
}

void main() {
  late ValueNotifier<bool> showAnchor;

  setUp(() => showAnchor = ValueNotifier(true));
  tearDown(() => showAnchor.dispose());

  Future<void> pumpPage(WidgetTester tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const Text('below')),
    );
    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => _Page(showAnchor: showAnchor)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  testWidgets('Back closes the open menu and keeps the page', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('item'), findsOneWidget);

    await back(tester);

    expect(find.text('item'), findsNothing);
    expect(find.byType(_Page), findsOneWidget);

    await back(tester);

    expect(find.text('below'), findsOneWidget);
  });

  // MenuAnchor calls no onClose when it goes away with its menu open: a flag
  // kept from onOpen and onClose would stay set and hold every later Back.
  testWidgets('an anchor dropped with its menu open no longer holds Back', (
    tester,
  ) async {
    await pumpPage(tester);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('item'), findsOneWidget);

    showAnchor.value = false;
    await tester.pumpAndSettle();
    expect(find.text('no anchor'), findsOneWidget);

    await back(tester);

    expect(find.text('below'), findsOneWidget);
  });
}

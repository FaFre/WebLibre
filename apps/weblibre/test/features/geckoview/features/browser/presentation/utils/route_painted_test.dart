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
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/utils/route_painted.dart';

/// Stands in for the browser: shows nothing, tells [onBuild] what it found.
class _Browser extends StatelessWidget {
  final ValueChanged<bool> onBuild;

  const _Browser({required this.onBuild});

  @override
  Widget build(BuildContext context) {
    onBuild(isRoutePainted(context));
    return const Scaffold(body: Text('browser'));
  }
}

void main() {
  late bool painted;

  Future<NavigatorState> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(home: _Browser(onBuild: (value) => painted = value)),
    );
    expect(painted, isTrue);
    return tester.state(find.byType(Navigator));
  }

  Future<void> pushPage(WidgetTester tester, NavigatorState navigator) async {
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('page')),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> showSheet(WidgetTester tester, NavigatorState navigator) async {
    showModalBottomSheet<void>(
      context: navigator.context,
      builder: (_) => const Text('sheet'),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('under a dialog or a sheet it is painted', (tester) async {
    final navigator = await pump(tester);

    showDialog<void>(
      context: navigator.context,
      builder: (_) => const Text('dialog'),
    );
    await tester.pumpAndSettle();
    expect(painted, isTrue);

    navigator.pop();
    await showSheet(tester, navigator);
    expect(painted, isTrue);
  });

  testWidgets('under a page it is not, once that has slid in, and is again '
      'from the moment it slides out', (tester) async {
    final navigator = await pump(tester);

    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('page')),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(painted, isTrue, reason: 'still visible beside the page');
    await tester.pumpAndSettle();
    expect(painted, isFalse);

    navigator.pop();
    await tester.pump();
    expect(painted, isTrue);
  });

  // The profile picker, then Manage Profiles: the page is not the route
  // right above the browser, and the engine's surface came back over it when
  // the app did.
  testWidgets('under a page above a sheet it is not', (tester) async {
    final navigator = await pump(tester);
    await showSheet(tester, navigator);

    await pushPage(tester, navigator);
    expect(painted, isFalse);

    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('sheet'), findsOneWidget);
    expect(painted, isTrue);
  });

  testWidgets('under a sheet above a page it is not', (tester) async {
    final navigator = await pump(tester);
    await pushPage(tester, navigator);

    await showSheet(tester, navigator);
    expect(painted, isFalse);
  });
}

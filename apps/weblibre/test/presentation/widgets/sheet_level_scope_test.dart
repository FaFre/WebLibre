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
import 'package:weblibre/presentation/widgets/sheet_level_scope.dart';

/// Opens a modal sheet one level deep and returns how often it stepped up.
///
/// With [scrollable] the content is a [DraggableScrollableSheet], as the
/// browser menu's is.
Future<ValueNotifier<int>> _openSheet(
  WidgetTester tester, {
  required bool scrollable,
}) async {
  final stepsUp = ValueNotifier(0);

  await tester.pumpWidget(
    const MaterialApp(home: Scaffold(body: SizedBox.expand())),
  );

  showModalBottomSheet<void>(
    context: tester.element(find.byType(SizedBox).first),
    isScrollControlled: true,
    builder: (context) => SheetLevelScope(
      atRoot: false,
      onStepUp: () => stepsUp.value++,
      child: scrollable
          ? DraggableScrollableSheet(
              expand: false,
              builder: (context, controller) => ListView(
                controller: controller,
                children: const [Text('content')],
              ),
            )
          : const SizedBox(height: 300, child: Text('content')),
    ),
  );
  await tester.pumpAndSettle();

  return stepsUp;
}

void main() {
  for (final scrollable in [false, true]) {
    final content = scrollable ? 'a scrollable sheet' : 'a sheet';

    testWidgets('Back steps up a level of $content', (tester) async {
      final stepsUp = await _openSheet(tester, scrollable: scrollable);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text('content'), findsOneWidget);
      expect(stepsUp.value, 1);
    });

    testWidgets('dragging $content down closes it', (tester) async {
      final stepsUp = await _openSheet(tester, scrollable: scrollable);

      await tester.fling(find.text('content'), const Offset(0, 500), 1500);
      await tester.pumpAndSettle();

      expect(find.text('content'), findsNothing);
      expect(stepsUp.value, 0);
    });
  }
}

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
import 'package:weblibre/features/geckoview/features/browser/presentation/utils/container_freeze_actions.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_freeze.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

import '../../../../../../presentation/widgets/app_messenger_builder.dart';
import '../../../tabs/presentation/utils/no_container_freezes.dart';

final _work = ContainerData(
  id: 'work',
  name: 'Work',
  color: Colors.blue,
  orderKey: 'work',
  metadata: ContainerMetadata.withDefaults(contextualIdentity: 'ctx-work'),
);

class _Containers extends ContainerRepository {
  @override
  void build() {}

  @override
  Future<ContainerData?> getContainerData(String id) async =>
      id == 'work' ? _work : null;
}

/// A screen whose "ask" button answers [request] as the browser screen does.
Future<void> _pump(WidgetTester tester, ResumeAndOpenRequest request) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        containerRepositoryProvider.overrideWith(_Containers.new),
        containerFreezeServiceProvider.overrideWith(NoContainerFreezes.new),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: appMessengerBuilder,
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => answerResumeAndOpen(context, ref.read, request),
              child: const Text('ask'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('ask'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a move is asked about as a move, and Cancel says the tab was '
      'not moved', (tester) async {
    final request = ResumeAndOpenRequest(containerId: 'work', moveTab: true);
    await _pump(tester, request);

    expect(find.text('Resume Work to move this tab?'), findsOneWidget);
    expect(find.text('Resume and move'), findsOneWidget);
    expect(find.text('Resume Work and open?'), findsNothing);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(await request.answered, isFalse);
    expect(
      find.text('Tab not moved. The container stays frozen.'),
      findsOneWidget,
    );
  });

  testWidgets('a page to open is asked about as before', (tester) async {
    final request = ResumeAndOpenRequest(containerId: 'work');
    await _pump(tester, request);

    expect(find.text('Resume Work and open?'), findsOneWidget);
    expect(find.text('Resume and open'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(await request.answered, isFalse);
    expect(
      find.text('Nothing was opened. The container stays frozen.'),
      findsOneWidget,
    );
  });
}

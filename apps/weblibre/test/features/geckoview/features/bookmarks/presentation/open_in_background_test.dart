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
import 'package:weblibre/features/geckoview/domain/entities/states/tab.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_container_selection.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/entities/bookmark_item.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_list_actions.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_freeze.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

import '../../tabs/presentation/utils/no_container_freezes.dart';

/// Records the mode of every tab it is asked to open, and whether it was to
/// load at once.
class _Tabs extends TabRepository {
  final modes = <TabMode>[];
  final startLoading = <bool>[];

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
    modes.add(tabMode);
    this.startLoading.add(startLoading);
    return 'tab-${modes.length}';
  }
}

BookmarkEntry _entry(String guid) => BookmarkEntry(
  guid: guid,
  parentGuid: BookmarkRoot.mobile.id,
  url: Uri.parse('https://$guid.test/'),
  title: guid,
  previewImageUrl: Uri(),
  position: 0,
  dateAdded: 0,
);

/// Pumps a button that opens [entries] in the background, counting
/// confirmations. Pumps it itself so the `ProviderScope` is the root one.
Future<void> _pumpOpenButton(
  WidgetTester tester,
  _Tabs tabs,
  List<BookmarkEntry> entries, {
  required bool private,
  required void Function() onConfirmed,
}) => tester.pumpWidget(
  ProviderScope(
    overrides: [
      selectedTabStateProvider.overrideWith(
        (ref) => TabState.$default('current'),
      ),
      tabRepositoryProvider.overrideWith(() => tabs),
      containerFreezeServiceProvider.overrideWith(NoContainerFreezes.new),
      generalSettingsWithDefaultsProvider.overrideWith(
        (ref) => GeneralSettings.withDefaults(),
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Consumer(
        builder: (context, ref, _) => Scaffold(
          body: FilledButton(
            onPressed: () => openBookmarksInBackground(
              context,
              ref.read,
              entries,
              private: private,
              onConfirmed: onConfirmed,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  for (final private in [false, true]) {
    group(private ? 'private' : 'regular', () {
      final many = [for (var i = 0; i < 11; i++) _entry('b$i')];

      testWidgets('more than ten selected ask first; Cancel opens nothing '
          'and keeps the selection', (tester) async {
        final tabs = _Tabs();
        var confirmed = 0;
        await _pumpOpenButton(
          tester,
          tabs,
          many,
          private: private,
          onConfirmed: () => confirmed++,
        );

        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        expect(find.text('Open 11 tabs?'), findsOneWidget);
        expect(
          find.text(
            private
                ? 'Every selected bookmark opens in a new private tab in the '
                      'background.'
                : 'Every selected bookmark opens in a new tab in the '
                      'background.',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        expect(tabs.modes, isEmpty);
        expect(confirmed, 0);
      });

      testWidgets('more than ten selected open once confirmed', (tester) async {
        final tabs = _Tabs();
        var confirmed = 0;
        await _pumpOpenButton(
          tester,
          tabs,
          many,
          private: private,
          onConfirmed: () => confirmed++,
        );

        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(confirmed, 1);
        expect(tabs.modes, hasLength(11));
        expect(
          tabs.modes.every((mode) => (mode == TabMode.private) == private),
          isTrue,
        );
      });

      // S1 (pre-ship run 2026-12-10): loaded at once, every site starts its
      // own content process, and the 41st aborts the app (GeckoView has 40).
      testWidgets('the tabs open without loading: each loads when it is '
          'first shown', (tester) async {
        final tabs = _Tabs();
        await _pumpOpenButton(
          tester,
          tabs,
          many,
          private: private,
          onConfirmed: () {},
        );

        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(tabs.startLoading, hasLength(11));
        expect(tabs.startLoading, everyElement(isFalse));
      });

      testWidgets('ten selected open without asking', (tester) async {
        final tabs = _Tabs();
        var confirmed = 0;
        await _pumpOpenButton(
          tester,
          tabs,
          many.take(10).toList(),
          private: private,
          onConfirmed: () => confirmed++,
        );

        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(confirmed, 1);
        expect(tabs.modes, hasLength(10));
      });
    });
  }

  testWidgets('bookmarks opened from an isolated tab each get a group of '
      'their own, not its cookies', (tester) async {
    final tabs = _Tabs();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          selectedTabStateProvider.overrideWith(
            (ref) => TabState.$default(
              'current',
            ).copyWith(tabMode: TabMode.isolated('iso-current')),
          ),
          tabRepositoryProvider.overrideWith(() => tabs),
          containerFreezeServiceProvider.overrideWith(NoContainerFreezes.new),
          generalSettingsWithDefaultsProvider.overrideWith(
            (ref) => GeneralSettings.withDefaults(),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: FilledButton(
                onPressed: () => openBookmarksInBackground(context, ref.read, [
                  _entry('a'),
                  _entry('b'),
                  _entry('c'),
                ]),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final contexts = [
      for (final mode in tabs.modes)
        (mode as IsolatedTabMode).isolationContextId,
    ];
    expect(contexts, hasLength(3));
    expect(contexts.toSet(), hasLength(3));
    expect(contexts, isNot(contains('iso-current')));
  });
}

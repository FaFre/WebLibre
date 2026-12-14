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

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod/experimental/persist.dart';
import 'package:weblibre/data/database/functions/lexo_rank_functions.dart';
import 'package:weblibre/data/database/functions/url_functions.dart';
import 'package:weblibre/features/geckoview/domain/entities/states/history.dart';
import 'package:weblibre/features/geckoview/domain/entities/states/tab.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_close_result.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_container_selection.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_open_withdrawn.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_detail_state.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/database.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_source.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/providers.dart';
import 'package:weblibre/features/user/data/providers.dart';

// Every API of gecko.g.dart shares one codec; this one is exported.
const _codec = GeckoTrackingProtectionApi.pigeonChannelCodec;
const _prefix = 'dev.flutter.pigeon.flutter_mozilla_components';

/// The site the `work` container is assigned.
final _assigned = Uri.parse('https://assigned.example');

/// What the reopen asked [TabRepository.addTab] to open.
typedef _Open = ({
  Uri? url,
  TabMode tabMode,
  TabContainerSelection selection,
  String? parentId,
  bool parentIsReferrer,
});

/// Opens, closes and selects nothing: records what the reopen asks of them.
class _Reopener extends TabRepository {
  final opened = <_Open>[];
  final closed = <String>[];
  final selected = <String>[];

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
    // Asked right before the engine would create the tab, as addTab does.
    if (!(await stillWanted?.call() ?? true)) {
      throw const TabOpenWithdrawnException();
    }
    opened.add((
      url: url,
      tabMode: tabMode,
      selection: containerSelection,
      parentId: parentId,
      parentIsReferrer: parentIsReferrer,
    ));
    return 'reopened';
  }

  @override
  Future<CloseResult> closeTab(
    String tabId, {
    bool keepOffRecentlyClosed = false,
  }) async {
    closed.add(tabId);
    return CloseResult(removedTabIds: [tabId]);
  }

  @override
  Future<bool> isTabLocked(String tabId) async => false;

  @override
  Future<bool> selectTab(String requestedTabId) async {
    selected.add(requestedTabId);
    return true;
  }
}

class _TabStatesOf extends TabStates {
  _TabStatesOf(this.states);

  final Map<String, TabState> states;

  @override
  Map<String, TabState> build() => states;
}

/// The engine's tab store: which tabs are open and which is selected.
void _answerNative({required List<String> open, required String? selected}) {
  void handle(String method, Object? answer) {
    final channel = BasicMessageChannel<Object?>('$_prefix.$method', _codec);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockDecodedMessageHandler<Object?>(
          channel,
          (_) async => <Object?>[answer],
        );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockDecodedMessageHandler<Object?>(channel, null),
    );
  }

  handle('GeckoTabsApi.getSelectedTabId', selected);
  handle('GeckoTabsApi.getTabIds', open);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TabDatabase db;
  late ProviderContainer container;

  setUp(() async {
    db = TabDatabase(
      NativeDatabase.memory(
        setup: (database) {
          registerLexorankFunctions(database);
          registerUrlFunctions(database);
        },
      ),
    );
    addTearDown(db.close);

    await db.containerDao.addContainer(
      ContainerData(
        id: 'work',
        name: 'work',
        color: Colors.blue,
        orderKey: 'a',
        metadata: ContainerMetadata.withDefaults(
          contextualIdentity: 'ctx-work',
          assignedSites: [_assigned],
        ),
      ),
    );
    // The tab the navigation was cancelled in, in no container.
    await db.tabDao.insertTab(
      'source',
      source: TabSource.manual,
      parentId: const Value(null),
      containerId: const Value(null),
    );

    container = ProviderContainer(
      overrides: [
        tabDatabaseProvider.overrideWith((ref) => db),
        tabRepositoryProvider.overrideWith(_Reopener.new),
        tabStatesProvider.overrideWith(
          () => _TabStatesOf({
            'source': TabState.$default(
              'source',
            ).copyWith(hasContentState: true),
          }),
        ),
        riverpodDatabaseStorageProvider.overrideWith(
          (ref) => Storage.inMemory(),
        ),
      ],
    );
    addTearDown(container.dispose);
    _answerNative(open: ['source'], selected: 'source');
  });

  _Reopener repository() =>
      container.read(tabRepositoryProvider.notifier) as _Reopener;

  /// The extension's report: it cancelled the source's navigation to the
  /// assigned site.
  Future<void> reportBlocked() => repository().handleSiteAssignment(
    ContainerSiteAssignment(
      requestId: 'request-1',
      tabId: 'source',
      url: '$_assigned/page',
      blocked: true,
      strict: false,
    ),
  );

  // D13: the replacement closed the source right after asking for the new
  // tab, and Gecko, loading the new tab a moment later, found no referrer
  // window and dropped the load ("referrerWindow is null"): a blank tab.
  test('a replacement for a tab with no page of its own loads without it as '
      'the referrer, since the source closes', () async {
    await reportBlocked();

    final open = repository().opened.single;
    expect(open.url, Uri.parse('$_assigned/page'));
    expect(
      (open.selection as SpecificContainerTabSelection).container.id,
      'work',
    );
    expect(open.parentId, 'source', reason: 'still placed under the source');
    expect(open.parentIsReferrer, isFalse);
    expect(repository().closed, ['source']);
    expect(repository().selected, ['reopened']);
  });

  test('a reopen beside a source that stays open keeps it as the referrer, '
      'as the link it followed', () async {
    container
        .read(tabHistoryStatesProvider.notifier)
        .update(
          'source',
          HistoryState(
            items: [
              HistoryItem(
                url: Uri.parse('https://linking.example/'),
                title: 'linking',
              ),
            ],
            currentIndex: 0,
            canGoBack: false,
            canGoForward: false,
          ),
        );

    await reportBlocked();

    final open = repository().opened.single;
    expect(open.parentId, 'source');
    expect(open.parentIsReferrer, isTrue);
    expect(repository().closed, isEmpty);
  });
}

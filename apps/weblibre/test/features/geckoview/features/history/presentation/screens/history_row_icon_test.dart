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
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/domain/services/generic_website.dart';
import 'package:weblibre/features/geckoview/domain/entities/browser_icon.dart';
import 'package:weblibre/features/geckoview/features/history/domain/entities/history_entry.dart';
import 'package:weblibre/features/geckoview/features/history/domain/repositories/recently_closed_tabs.dart';
import 'package:weblibre/features/geckoview/features/history/presentation/screens/history.dart';
import 'package:weblibre/features/geckoview/features/history/presentation/screens/recently_closed_tabs.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/user/domain/providers.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';

typedef _IconRequest = ({bool cacheOnly, bool allowSiteLookup});

/// Records how each row asks for its icon, by URL.
class _RecordingIcons extends GenericWebsiteService {
  final requests = <String, _IconRequest>{};

  @override
  void build() {}

  @override
  Future<BrowserIcon?> getUrlIcon(
    List<Uri> urlList, {
    bool cacheOnly = false,
    bool allowSiteLookup = false,
  }) async {
    requests[urlList.single.toString()] = (
      cacheOnly: cacheOnly,
      allowSiteLookup: allowSiteLookup,
    );
    return null;
  }
}

final _container = ContainerData(
  id: 'tor',
  name: 'Tor',
  color: Colors.purple,
  orderKey: '0|hzzzzz:',
);

HistoryEntry _visit(
  String url, {
  List<String> containerIds = const [],
  VisitType visitType = VisitType.link,
}) => HistoryEntry(
  visit: VisitInfo(
    url: url,
    title: url,
    visitTime: 0,
    visitType: visitType,
    isRemote: false,
    contentId: visitType == VisitType.download ? 'download-1' : null,
    downloadStatus: visitType == VisitType.download
        ? DownloadStatus.completed
        : null,
  ),
  containerIds: containerIds,
);

RecentlyClosedTabEntry _closed(
  String url, {
  ContainerData? container,
  bool containerDeleted = false,
  bool recorded = true,
}) => RecentlyClosedTabEntry(
  tab: RecentlyClosedTab(id: url, url: url, title: url, lastAccess: 0),
  container: container,
  containerDeleted: containerDeleted,
  closedAt: recorded ? DateTime(2026, 12, 16) : null,
);

void main() {
  late _RecordingIcons icons;

  setUp(() => icons = _RecordingIcons());

  Future<void> pump(WidgetTester tester, Widget body) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          genericWebsiteServiceProvider.overrideWith(() => icons),
          iconCacheRevisionProvider.overrideWith(
            (ref, origin) => const Stream<int>.empty(),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: body),
        ),
      ),
    );
    await tester.pump();
  }

  // The lookup takes the selected tab's route, not the visit's. A row without
  // a container does not say there was none: deleting a container keeps its
  // visits and drops their tags. Asking such a site could reach it directly
  // though it was only ever visited through Tor (#739).
  testWidgets('history never asks a site, and downloads only show stored '
      'icons', (tester) async {
    await pump(
      tester,
      Builder(
        builder: (context) => CustomScrollView(
          slivers: [
            Section(
              context: context,
              title: 'Today',
              items: [
                _visit('https://plain.example/'),
                _visit('https://onion.example/', containerIds: ['tor']),
                _visit(
                  'https://cdn.example/file.zip',
                  visitType: VisitType.download,
                ),
              ],
              selectedIds: const {},
              containersById: {_container.id: _container},
              onTap: (_) {},
              onLongPress: (_) {},
              onDelete: (_) async {},
            ),
          ],
        ),
      ),
    );

    expect(icons.requests, {
      'https://plain.example/': (cacheOnly: false, allowSiteLookup: false),
      'https://onion.example/': (cacheOnly: false, allowSiteLookup: false),
      // Its host is the site's choice, and private downloads are listed too.
      'https://cdn.example/file.zip': (cacheOnly: true, allowSiteLookup: false),
    });
  });

  testWidgets('a recently closed tab asks its site only when it is known to '
      'have been in no container', (tester) async {
    await pump(
      tester,
      ListView(
        children: [
          for (final entry in [
            _closed('https://plain.example/'),
            _closed('https://onion.example/', container: _container),
            _closed('https://gone.example/', containerDeleted: true),
            // A close WebLibre did not record: its container is unknown.
            _closed('https://unknown.example/', recorded: false),
          ])
            RecentlyClosedTabTile(entry: entry),
        ],
      ),
    );

    expect(icons.requests, {
      'https://plain.example/': (cacheOnly: false, allowSiteLookup: true),
      'https://onion.example/': (cacheOnly: false, allowSiteLookup: false),
      'https://gone.example/': (cacheOnly: false, allowSiteLookup: false),
      'https://unknown.example/': (cacheOnly: false, allowSiteLookup: false),
    });
  });
}

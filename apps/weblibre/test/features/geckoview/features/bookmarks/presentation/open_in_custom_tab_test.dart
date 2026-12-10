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
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_container_selection.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_list_actions.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/selected_container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';

// Every API of gecko.g.dart shares one codec; this one is exported.
const _codec = GeckoTrackingProtectionApi.pigeonChannelCodec;
const _openInCustomTab =
    'dev.flutter.pigeon.flutter_mozilla_components.GeckoBrowserApi.openInCustomTab';

ContainerData _container(String id) => ContainerData(
  id: id,
  name: id,
  color: Colors.blue,
  orderKey: id,
  metadata: ContainerMetadata.withDefaults(contextualIdentity: 'ctx-$id'),
);

final _home = _container('home');
final _work = _container('work');

/// The containers by id, and the one `work.example` is assigned to.
class _FakeContainers extends ContainerRepository {
  @override
  void build() {}

  @override
  Future<ContainerData?> getContainerData(String id) async =>
      {'home': _home, 'work': _work}[id];

  @override
  Future<String?> siteAssignedContainerId(Uri uri) async =>
      uri.host == 'work.example' ? 'work' : null;
}

class _SelectedHome extends SelectedContainer {
  @override
  String? build() => 'home';
}

/// Opens [url] the way the bookmark list's Custom Tab setting does, and
/// returns the context id native was asked to open it in.
Future<String?> _openedIn(
  WidgetTester tester,
  Uri url, {
  TabContainerSelection? containerSelection,
}) async {
  final calls = <List<Object?>>[];
  tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
    const BasicMessageChannel<Object?>(_openInCustomTab, _codec),
    (message) async {
      calls.add(message! as List<Object?>);
      return <Object?>[null];
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler(
      const BasicMessageChannel<Object?>(_openInCustomTab, _codec),
      null,
    ),
  );

  late BuildContext context;
  late WidgetRef ref;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        containerRepositoryProvider.overrideWith(_FakeContainers.new),
        selectedContainerProvider.overrideWith(_SelectedHome.new),
      ],
      child: Consumer(
        builder: (c, r, _) {
          context = c;
          ref = r;
          return const SizedBox();
        },
      ),
    ),
  );

  final opened = await tester.runAsync(
    () => containerSelection == null
        ? openBookmarkInCustomTab(context, ref.read, url)
        : openBookmarkInCustomTab(
            context,
            ref.read,
            url,
            containerSelection: containerSelection,
          ),
  );
  expect(opened, isTrue);
  expect(calls, hasLength(1));
  // url, private, contextId
  expect(calls.single[0], url.toString());
  expect(calls.single[1], isFalse);
  return calls.single[2] as String?;
}

void main() {
  testWidgets('the site a bookmark is assigned to wins over the selected '
      'container', (tester) async {
    expect(
      await _openedIn(tester, Uri.parse('https://work.example/page')),
      'ctx-work',
    );
  });

  testWidgets('the site a bookmark is assigned to wins over the container '
      'Home shows', (tester) async {
    expect(
      await _openedIn(
        tester,
        Uri.parse('https://work.example/page'),
        containerSelection: TabContainerSelection.preferred(_home),
      ),
      'ctx-work',
    );
  });

  testWidgets('an unassigned site opens in the selected container by '
      'default', (tester) async {
    expect(
      await _openedIn(tester, Uri.parse('https://other.example/')),
      'ctx-home',
    );
  });

  testWidgets('an unassigned site opens in the container Home shows, not the '
      'selected one', (tester) async {
    expect(
      await _openedIn(
        tester,
        Uri.parse('https://other.example/'),
        containerSelection: TabContainerSelection.preferred(_work),
      ),
      'ctx-work',
    );
  });

  testWidgets('Home showing no container opens an unassigned site in none',
      (tester) async {
    expect(
      await _openedIn(
        tester,
        Uri.parse('https://other.example/'),
        containerSelection: const TabContainerSelection.preferred(null),
      ),
      isNull,
    );
  });

  testWidgets('an address without a host is never looked up as a site',
      (tester) async {
    expect(
      await _openedIn(
        tester,
        Uri.parse('about:memory'),
        containerSelection: TabContainerSelection.preferred(_work),
      ),
      'ctx-work',
    );
  });
}

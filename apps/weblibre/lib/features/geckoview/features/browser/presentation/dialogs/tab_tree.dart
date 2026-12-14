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
import 'package:collection/collection.dart';
import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:graphview/GraphView.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nullability/nullability.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/geckoview/domain/controllers/bottom_sheet.dart';
import 'package:weblibre/features/geckoview/domain/providers/selected_tab.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/tab_view/tab_preview.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/utils/ui_helper.dart';

class TabTreeDialog extends HookConsumerWidget {
  final String tabId;
  final Size childSize;

  const TabTreeDialog(
    this.tabId, {
    super.key,
    this.childSize = const Size(200, 300),
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedTabId = ref.watch(selectedTabProvider);
    final tabs = ref.watch(watchTabDescendantsProvider(tabId));

    final graph = useMemoized(() {
      final graph = Graph()..isTree = true;

      if (tabs.hasValue) {
        for (final MapEntry(:key, :value) in tabs.requireValue.entries) {
          if (value != null) {
            final current = Node.Id(key);
            final parent = Node.Id(value);

            graph.addEdge(parent, current);
          }
        }
      }

      return graph;
    }, [EquatableValue(tabs.value), selectedTabId]);

    final graphViewController = useMemoized(() => GraphViewController());

    final graphAlgo = useMemoized(() {
      final config = BuchheimWalkerConfiguration()
        ..siblingSeparation = 100
        ..levelSeparation = 150
        ..subtreeSeparation = 150
        ..orientation = BuchheimWalkerConfiguration.ORIENTATION_TOP_BOTTOM;

      return BuchheimWalkerAlgorithm(config, TreeEdgeRenderer(config));
    }, [selectedTabId]);

    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Theme.of(context).colorScheme.surface,
          elevation: 0,
          leading: const CloseButton(),
        ),
        floatingActionButton: FloatingActionButton(
          child: const Icon(MdiIcons.target),
          onPressed: () {
            if (selectedTabId != null) {
              final node = graph.nodes.firstWhereOrNull(
                (element) => element.key?.value == selectedTabId,
              );

              if (node != null) {
                graphViewController.animateToNode(ValueKey(selectedTabId));
              } else {
                showErrorMessage(
                  context,
                  AppLocalizations.of(
                    context,
                  ).browser_tabTreeCurrentTabNotInTree,
                );
              }
            }
          },
        ),
        extendBodyBehindAppBar: true,
        body: Skeletonizer(
          enabled: !tabs.hasValue || tabs.value?.isEmpty == true,
          child: Skeleton.replace(
            replacement: const Bone.square(),
            child: GraphView.builder(
              graph: graph,
              algorithm: graphAlgo,
              controller: graphViewController,
              initialNode: selectedTabId.mapNotNull((tabId) => ValueKey(tabId)),
              paint: Paint()
                ..color = Theme.of(context).colorScheme.outline
                ..strokeWidth = 1
                ..style = PaintingStyle.stroke,
              builder: (Node node) {
                final id = node.key!.value as String;
                return SizedBox.fromSize(
                  size: childSize,
                  child: SingleGridTabPreview(
                    key: ValueKey(id),
                    tabId: id,
                    activeTabId: selectedTabId,
                    onClose: () {
                      final tabViewBottomSheet = ref
                          .read(generalSettingsWithDefaultsProvider)
                          .tabViewBottomSheet;

                      if (tabViewBottomSheet) {
                        ref
                            .read(bottomSheetControllerProvider.notifier)
                            .requestDismiss();
                      }

                      const BrowserRoute().go(context);
                    },
                    onDeleted: () {
                      if (graph.nodes.length <= 2) {
                        context.pop();
                      }
                    },
                    sourceSearchQuery: null,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

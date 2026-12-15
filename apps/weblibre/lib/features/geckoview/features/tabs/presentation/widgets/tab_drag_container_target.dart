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
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/providers/global_drop.dart';
import 'package:weblibre/data/models/drag_data.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/utils/tab_lock_actions.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/tab.dart';

class TabDragContainerTarget extends HookConsumerWidget {
  final ContainerData? container;
  final Widget child;

  const TabDragContainerTarget({
    super.key,
    required this.container,
    required this.child,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overlayController = useOverlayPortalController();
    final layerLink = useMemoized(LayerLink.new);

    return DragTarget<TabDragData>(
      onMove: (details) {
        ref
            .read(willAcceptDropProvider.notifier)
            .setData(ContainerDropData(details.data.tabId));

        overlayController.show();
      },
      onLeave: (data) {
        ref.read(willAcceptDropProvider.notifier).clear();

        overlayController.hide();
      },
      onAcceptWithDetails: (details) async {
        ref.read(willAcceptDropProvider.notifier).clear();
        overlayController.hide();

        final tabData = ref.read(tabDataRepositoryProvider.notifier);
        final tabId = details.data.tabId;
        final target = container;
        await moveTabResumingFrozen(
          context,
          ref.read,
          tabId: tabId,
          targetId: target?.id,
          move: () => target != null
              ? tabData.assignContainer(tabId, target)
              : tabData.unassignContainer(tabId),
        );
      },
      builder: (context, candidateData, rejectedData) {
        return OverlayPortal(
          controller: overlayController,
          overlayChildBuilder: (context) => CompositedTransformFollower(
            link: layerLink,
            showWhenUnlinked: false,
            // The follower fills the Overlay (Positioned.fill semantics),
            // so the preview subtree gets loose constraints to paint at its
            // intrinsic size anchored to the leader's top-left.
            child: Align(
              alignment: AlignmentDirectional.topStart,
              child: IgnorePointer(
                child: Transform.scale(scale: 1.1, child: child),
              ),
            ),
          ),
          child: CompositedTransformTarget(
            link: layerLink,
            child: Consumer(
              child: child,
              builder: (context, ref, child) {
                final dragTabId = ref.watch(willAcceptDropProvider);

                return Opacity(
                  opacity: (dragTabId == null) ? 1.0 : 0.0,
                  child: child,
                );
              },
            ),
          ),
        );
      },
    );
  }
}

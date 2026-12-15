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
import 'dart:convert';

import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/design/display_features.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/data/models/drag_data.dart';
import 'package:weblibre/domain/feature_policy/feature_policy.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/utils/tab_lock_actions.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/tab.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/sheet_snack_bar_host.dart';
import 'package:weblibre/utils/ui_helper.dart';

enum _TabDropAction { createContainer, assignParent }

/// A widget that wraps a tab and offers tab relationship actions when another
/// tab is dropped onto it.
///
/// When a tab is dragged and dropped onto this widget:
/// 1. The user chooses whether to create a container or assign a parent.
/// 2. Container creation redirects to the container creation screen.
/// 3. Parent assignment makes the target tab the parent of the dragged tab.
class TabDropTarget extends HookConsumerWidget {
  /// The tab entity that serves as the drop target
  final String targetTabId;

  /// The widget to display (typically the tab preview)
  final Widget child;

  /// Whether drag-and-drop to create containers is enabled
  final bool enabled;

  const TabDropTarget({
    required this.targetTabId,
    required this.child,
    this.enabled = true,
    super.key,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Each choice follows its feature; with both hidden, a drop does nothing.
    final containerShown = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (s) => s.isFeatureShown(FeatureId.tabsDragToContainer),
      ),
    );
    final parentShown = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (s) => s.isFeatureShown(FeatureId.tabsHierarchyDisplay),
      ),
    );

    if (!enabled || (!containerShown && !parentShown)) {
      return child;
    }

    return DragTarget<TabDragData>(
      onWillAcceptWithDetails: (details) {
        // Only accept if dragging a different tab
        return details.data.tabId != targetTabId;
      },
      onAcceptWithDetails: (details) async {
        final draggedTabId = details.data.tabId;

        final action = await showAppBottomSheet<_TabDropAction>(
          context: context,
          anchorPoint: preferredAnchorPoint(MediaQuery.of(context)),
          showDragHandle: true,
          builder: (context) => _TabDropActionSheet(
            containerShown: containerShown,
            parentShown: parentShown,
          ),
        );

        if (action == null || !context.mounted) return;

        switch (action) {
          case _TabDropAction.createContainer:
            await _createContainerForTabs(
              context: context,
              ref: ref,
              draggedTabId: draggedTabId,
              targetTabId: targetTabId,
            );
          case _TabDropAction.assignParent:
            await _assignParentTab(
              context: context,
              ref: ref,
              draggedTabId: draggedTabId,
              targetTabId: targetTabId,
            );
        }
      },
      builder: (context, candidateData, rejectedData) {
        if (candidateData.isEmpty) return child;

        return Container(
          decoration: BoxDecoration(
            border: Border.all(
              color: Theme.of(context).colorScheme.primary,
              width: 2,
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: child,
        );
      },
    );
  }

  Future<void> _createContainerForTabs({
    required BuildContext context,
    required WidgetRef ref,
    required String draggedTabId,
    required String targetTabId,
  }) async {
    final containerRepo = ref.read(containerRepositoryProvider.notifier);
    final tabRepo = ref.read(tabDataRepositoryProvider.notifier);
    final newContainer = await containerRepo.createNewContainer();

    if (!context.mounted) return;

    final result = await ContainerCreateRoute(
      containerData: jsonEncode(newContainer.toJson()),
      tabIds: jsonEncode([draggedTabId, targetTabId]),
    ).push<ContainerData?>(context);

    if (result != null) {
      final results = {
        for (final tabId in [draggedTabId, targetTabId])
          await tabRepo.assignContainer(tabId, result),
      };

      if (context.mounted) {
        final l10n = AppLocalizations.of(context);
        showInfoMessage(
          context,
          l10n.browser_createdContainerNamed(
            result.name ?? l10n.browser_newContainerFallback,
          ),
        );
        // Then why a tab is not in it, once for both tabs.
        for (final moved in results) {
          showContainerMoveResult(context, moved);
        }
      }
    }
  }

  Future<void> _assignParentTab({
    required BuildContext context,
    required WidgetRef ref,
    required String draggedTabId,
    required String targetTabId,
  }) async {
    final didAssign = await ref
        .read(tabDataRepositoryProvider.notifier)
        .setTabParent(tabId: draggedTabId, newParentId: targetTabId);

    if (!context.mounted) return;

    final l10n = AppLocalizations.of(context);
    if (didAssign) {
      showInfoMessage(context, l10n.browser_assignedParentTab);
    } else {
      showErrorMessage(context, l10n.browser_couldNotAssignParentTab);
    }
  }
}

class _TabDropActionSheet extends StatelessWidget {
  const _TabDropActionSheet({
    required this.containerShown,
    required this.parentShown,
  });

  final bool containerShown;
  final bool parentShown;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(l10n.browser_dropTabOntoTabTitle),
            subtitle: Text(l10n.browser_chooseHowTabsRelated),
          ),
          if (containerShown)
            ListTile(
              leading: const Icon(MdiIcons.folderPlus),
              title: Text(l10n.browser_createContainerOption),
              subtitle: Text(l10n.browser_createContainerOptionSubtitle),
              onTap: () =>
                  Navigator.of(context).pop(_TabDropAction.createContainer),
            ),
          if (parentShown)
            ListTile(
              leading: const Icon(MdiIcons.fileTree),
              title: Text(l10n.browser_assignNewParentOption),
              subtitle: Text(l10n.browser_assignNewParentOptionSubtitle),
              onTap: () =>
                  Navigator.of(context).pop(_TabDropAction.assignParent),
            ),
        ],
      ),
    );
  }
}

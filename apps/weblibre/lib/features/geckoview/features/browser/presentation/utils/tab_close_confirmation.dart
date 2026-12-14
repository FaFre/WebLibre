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
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/domain/entities/remembered_prompt.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_close_result.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/utils/close_tab_helper.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

/// How many isolation groups closing [tabIds] deletes the data of: groups
/// all of whose tabs close. A locked tab does not close, so it keeps its group.
int countIsolatedGroupsRemovedByClosingTabs(
  WidgetRef ref,
  Iterable<String> tabIds,
) {
  final locked = ref.read(effectivelyLockedTabIdsProvider).value;
  final idsToClose = tabIds.toSet().difference(locked);
  if (idsToClose.isEmpty) return 0;

  final allStates = ref.read(tabStatesProvider);
  final isolatedCloseCounts = <String, int>{};

  for (final tabId in idsToClose) {
    final contextId = allStates[tabId]?.isolationContextId;
    if (contextId != null) {
      isolatedCloseCounts.update(
        contextId,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
  }

  return isolatedCloseCounts.entries.where((entry) {
    final totalInGroup = allStates.values
        .where((state) => state.isolationContextId == entry.key)
        .length;
    return totalInGroup == entry.value;
  }).length;
}

/// Asks before closing [tabIds] when that deletes the data of isolation
/// groups, or otherwise asks [otherwise], the question the caller has of its
/// own. Returns whether to go ahead.
///
/// One question at most, never one after the other: the groups' question
/// warns of more than any other, so it is the one asked while it would be. Once
/// it is answered with "Don't ask again" ([RememberedPrompt.closeIsolatedTabs])
/// it is not asked, and [otherwise] is.
Future<bool> confirmBulkTabCloseIfNeeded(
  BuildContext context,
  WidgetRef ref,
  Iterable<String> tabIds, {
  Future<bool> Function()? otherwise,
}) async {
  final groupsToDelete = countIsolatedGroupsRemovedByClosingTabs(ref, tabIds);
  final asksAboutGroups =
      groupsToDelete > 0 &&
      ref
              .read(generalSettingsWithDefaultsProvider)
              .rememberedAnswer<PromptConfirmation>(
                RememberedPrompt.closeIsolatedTabs,
              ) ==
          null;

  if (!asksAboutGroups) return await otherwise?.call() ?? true;
  if (!context.mounted) return false;

  return await ui_helper.confirmIsolatedTabClose(
    context,
    ref.read,
    groupCount: groupsToDelete,
  );
}

/// Closes [tabIds] after [confirmBulkTabCloseIfNeeded], keeping locked tabs.
/// Returns what the close did, or null when the user did not go ahead.
Future<CloseResult?> closeTabsWithConfirmation(
  BuildContext context,
  WidgetRef ref,
  Iterable<String> tabIds,
) async {
  final idsToClose = tabIds.toSet().toList();
  if (idsToClose.isEmpty) return null;

  final tabRepository = ref.read(tabRepositoryProvider.notifier);

  if (!await confirmBulkTabCloseIfNeeded(context, ref, idsToClose)) {
    return null;
  }
  if (!context.mounted) {
    return null;
  }

  return await tabRepository.closeTabs(idsToClose);
}

/// [closeTabsWithConfirmation] for bulk closes that report nothing of their
/// own: says what a lock kept open, and only when a lock kept something.
Future<void> closeTabsReportingLocks(
  BuildContext context,
  WidgetRef ref,
  Iterable<String> tabIds,
) async {
  final result = await closeTabsWithConfirmation(context, ref, tabIds);
  if (context.mounted) {
    showLockedTabsKept(
      context,
      result,
      ref.read(tabRepositoryProvider.notifier).undoClose,
    );
  }
}

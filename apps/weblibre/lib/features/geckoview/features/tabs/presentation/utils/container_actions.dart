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
import 'package:flutter_hooks/flutter_hooks.dart' show ObjectRef;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/providers/provider_read.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_lock.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/utils/tab_lock_l10n.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/selected_container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/dialogs/delete_container_dialog.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/utils/container_freeze_l10n.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

/// Ask for confirmation and delete [container], honouring the dialog's
/// wipe-history choice. Returns whether the container was deleted.
///
/// Shared by the container edit screen and the container context menu so both
/// entry points perform the same cleanup.
///
/// A container with locked tabs is not deleted, and says so before asking.
/// Nothing is destroyed before the deletion has succeeded: the history to
/// delete is only read beforehand (its relation rows go with the container),
/// and the history and the app-link override go once the container did.
Future<bool> confirmAndDeleteContainer(
  BuildContext context,
  WidgetRef ref,
  ContainerData container,
) async {
  final locked = await ref
      .read(tabDataRepositoryProvider.notifier)
      .lockedTabIdsInContainer(container.id);
  if (!context.mounted) return false;
  if (locked.isNotEmpty) {
    await _refuseForLockedTabs(context, ref, container, locked.length);
    return false;
  }

  // A record of its own storage: frozen, being frozen or resumed, or a
  // deletion that did not finish. Native deletes that storage's site data
  // with it either way (D28). A record of an isolation group only is not
  // one: its own storage is cleared only if asked.
  final identity = container.metadata.contextualIdentity;
  final frozen =
      identity != null &&
      (ref
              .read(contextFreezeSnapshotProvider)
              .value
              ?.contexts
              .any((context) => context.contextId == identity) ??
          false);
  final decision = await showDeleteContainerDialog(
    context,
    hasOwnStorage: identity != null,
    frozen: frozen,
  );
  if (decision == null || !context.mounted) {
    return false;
  }

  return await _deleteContainer(context, ref, container, decision);
}

Future<bool> _deleteContainer(
  BuildContext context,
  WidgetRef ref,
  ContainerData container,
  DeleteContainerDecision decision,
) async {
  // The cleanup the deletion owes happens in the repository, whether or not
  // this screen is still there when it finishes; only what is said depends on
  // it.
  final result = await ref
      .read(containerRepositoryProvider.notifier)
      .deleteContainer(
        container.id,
        deleteHistory: decision.wipeHistory,
        deleteSiteData: decision.deleteSiteData,
      );
  if (!context.mounted) return result is ContainerDeleted;

  switch (result) {
    case ContainerDeletionBlockedByLockedTabs(:final count):
      await _refuseForLockedTabs(context, ref, container, count);
      return false;
    case ContainerDeletionNeedsSiteData():
      // Frozen since the dialog was answered, or before its snapshot had
      // loaded: its site data goes with it, which was not agreed to. Asked
      // again, with that said; nothing was closed or deleted.
      final again = await showDeleteContainerDialog(
        context,
        hasOwnStorage: true,
        frozen: true,
      );
      if (again == null || !context.mounted) return false;
      return await _deleteContainer(context, ref, container, again);
    case _:
      final outcome = result.describe(AppLocalizations.of(context));
      if (outcome != null) {
        ui_helper.showOutcomeMessage(
          context,
          outcome.text,
          failed: outcome.failed,
        );
      }
      return result is ContainerDeleted;
  }
}

/// Says that [container] holds [count] locked tabs and offers to show them.
Future<void> _refuseForLockedTabs(
  BuildContext context,
  WidgetRef ref,
  ContainerData container,
  int count,
) async {
  final showTabs = await showContainerHasLockedTabsDialog(
    context,
    count: count,
  );
  if (!showTabs || !context.mounted) return;

  await ref
      .read(selectedContainerProvider.notifier)
      .setContainerId(container.id);
  if (context.mounted) const TabViewRoute().go(context);
}

/// Runs [open], which opens a tab into a container.
///
/// A frozen container refuses a new isolated tab, or a duplicate of one: it
/// would bring a context of its own into it, which the freeze does not cover
/// (D19). Then this asks "Resume {container} and open?"
/// ([ContainerFreezeService.resumeToOpen]) and, once the container is
/// resumed, runs [open] once more, unless [stillWanted] says by then that
/// nothing should open. Cancelled, nothing opens (the answer says so).
///
/// Any other refusal, and a second one after the Resume, says why and
/// returns null: a frozen container ("Resume the container first"), or one
/// being deleted.
///
/// [open] runs twice after a Resume: what it needs is read before, and what
/// must happen once, such as closing the menu that asked, is not done in it
/// a second time.
///
/// [resuming], when given, is set from the moment "Resume and open?" is asked
/// until the open it confirmed has run. A refusal meanwhile opens nothing and
/// asks nothing: one question for the opens that share it.
///
/// The message and the freeze service are resolved from [context] and [read]
/// before [open] runs, so they still serve when the menu or dialog that asked
/// has closed in the meantime.
Future<T?> openUnlessContainerRefuses<T>(
  BuildContext context,
  ProviderRead read,
  Future<T> Function() open, {
  bool Function()? stillWanted,
  ObjectRef<bool>? resuming,
}) async {
  final l10n = AppLocalizations.of(context);
  final showInfo = ui_helper.infoMessengerFor(context);
  final freeze = read(containerFreezeServiceProvider.notifier);
  bool wanted() => stillWanted?.call() ?? true;
  try {
    try {
      return await open();
    } on ContainerFrozenException catch (refusal) {
      if ((resuming?.value ?? false) || !wanted()) return null;
      resuming?.value = true;
      try {
        if (!await freeze.resumeToOpen(refusal.containerId) || !wanted()) {
          return null;
        }
        return await open();
      } finally {
        resuming?.value = false;
      }
    }
  } on ContainerRefusedTabException catch (refusal) {
    showInfo(refusal.describe(l10n));
    return null;
  }
}

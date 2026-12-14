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
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/core/providers/provider_read.dart';
import 'package:weblibre/features/geckoview/domain/providers/selected_tab.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/features/pwa/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/pwa/presentation/dialogs/pwa_install_dialog.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/isolation_context.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/decided_isolation_contexts.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/storage_owners.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/utils/ui_helper.dart';

/// Shows the install bottom sheet for sites with a valid PWA manifest.
///
/// The manifest supplies the default name; the sheet itself offers both
/// "Install as App" and a plain shortcut, so the choice comes back in
/// [ShortcutInstallConfig.type].
Future<void> showPwaInstallDialog(BuildContext context, WidgetRef ref) =>
    showPwaInstallDialogUsing(context, ref.read);

/// [showPwaInstallDialog] for callers without a [WidgetRef], such as a
/// keep-alive service that opens it on the navigator's context.
///
/// Installs [tabId], or the selected tab when it is null. A caller that acts
/// on a particular tab — a gesture on a tab card — must pass it, or the
/// selected tab is what ends up on the home screen.
Future<void> showPwaInstallDialogUsing(
  BuildContext context,
  ProviderRead read, {
  String? tabId,
}) async {
  final l10n = AppLocalizations.of(context);
  final selectedTabId = tabId ?? read(selectedTabProvider);
  final manifest = read(tabManifestProvider(selectedTabId));
  final defaultName =
      manifest?.shortName ?? manifest?.name ?? l10n.pwa_defaultWebAppName;
  final tabState = selectedTabId != null
      ? read(tabStateProvider(selectedTabId))
      : null;
  final url = tabState?.url ?? Uri.parse('about:blank');

  final config = await showPwaInstallBottomSheet(
    context,
    tabId: selectedTabId,
    defaultName: defaultName,
    url: url,
  );

  if (!context.mounted) return;
  if (config == null) return;

  await _performInstall(
    context,
    read,
    tabId: selectedTabId,
    config: config,
    defaultName: defaultName,
    manifestBacked: true,
  );
}

/// Shows choice dialog for sites without a manifest.
/// Offers "Add as Shortcut" (always) and "Add as App" (if setting enabled).
Future<void> showShortcutInstallDialog(BuildContext context, WidgetRef ref) =>
    showShortcutInstallDialogUsing(context, ref.read);

/// [showShortcutInstallDialog] for callers without a [WidgetRef]. Pins
/// [tabId], or the selected tab when it is null — see
/// [showPwaInstallDialogUsing].
Future<void> showShortcutInstallDialogUsing(
  BuildContext context,
  ProviderRead read, {
  String? tabId,
}) async {
  final l10n = AppLocalizations.of(context);
  final selectedTabId = tabId ?? read(selectedTabProvider);
  if (selectedTabId == null) return;

  final tabState = read(tabStateProvider(selectedTabId));
  final defaultName = tabState?.title.trim().isNotEmpty == true
      ? tabState!.title
      : l10n.pwa_defaultSiteName;
  final url = tabState?.url ?? Uri.parse('about:blank');

  final settings = read(generalSettingsWithDefaultsProvider);
  final showAppOption = settings.allowNonManifestPwaInstall;

  final config = await showShortcutChoiceBottomSheet(
    context,
    tabId: selectedTabId,
    defaultName: defaultName,
    url: url,
    showAppOption: showAppOption,
  );

  if (!context.mounted) return;
  if (config == null) return;

  await _performInstall(
    context,
    read,
    tabId: selectedTabId,
    config: config,
    defaultName: defaultName,
    manifestBacked: false,
  );
}

/// Runs the install the user picked and reports the outcome.
///
/// Shared by both sheets: with a manifest present or not, the same two
/// install types can come back, so the dispatch lives in one place.
/// [manifestBacked] says which sheet asked, which the failure copy needs.
Future<void> _performInstall(
  BuildContext context,
  ProviderRead read, {
  required String? tabId,
  required ShortcutInstallConfig config,
  required String defaultName,
  required bool manifestBacked,
}) async {
  final l10n = AppLocalizations.of(context);
  final name = config.name;

  // A null override leaves the label to native's own fallback, which is not
  // the same string for both installs. `installWebApp` falls back to the
  // manifest's `short_name ?? name` — exactly what the sheet put in the field
  // — so an unchanged name can still be nulled there. `installBasicShortcut`
  // falls back to the *tab title*, which on a manifest site is a different
  // string than the manifest name the user just confirmed, so the shortcut
  // path always sends the chosen name.
  final overrideName = switch (config.type) {
    ShortcutInstallType.shortcut => name,
    ShortcutInstallType.app => name == defaultName ? null : name,
  };

  try {
    final bool success;
    switch (config.type) {
      case ShortcutInstallType.shortcut:
        success = await read(
          installBasicShortcutProvider(
            tabId: tabId,
            overrideName: overrideName,
            contextId: config.contextId,
          ).future,
        );
      case ShortcutInstallType.app:
        Future<bool> pin() => read(
          installCurrentWebAppProvider(
            tabId: tabId,
            overrideName: overrideName,
            contextId: config.contextId,
          ).future,
        );
        // Decided before the shortcut exists: native launches the app with no
        // Dart call, and the launcher pins it whenever the user confirms,
        // which is no answer the install waits for. A context decided for an
        // install that does not happen routes nothing. Here rather than in the
        // install provider, whose build may not write another provider. Its
        // containers are recorded with it, stored before the launcher can pin
        // it, and put back when native refuses it: its group may have no tab
        // for as long as the app is installed, and its notification taps are
        // checked against them. Which storage the user chose says how: a new
        // context is in no container, an inherited one where its tabs are.
        if (config.contextId case final contextId?
            when isIsolatedContextId(contextId)) {
          read(webAppIsolationContextsProvider.notifier).add(contextId);
          success = await read(installedWebAppStoragesProvider.notifier)
              .install(
                contextId,
                newContext: config.storage == ShortcutStorage.newIsolated,
                pin: pin,
              );
        } else {
          success = await pin();
        }
    }

    if (context.mounted) {
      if (success) {
        showInfoMessage(context, l10n.pwa_addedToHomeScreen(name));
      } else {
        showErrorMessage(context, switch (config.type) {
          ShortcutInstallType.app when manifestBacked =>
            l10n.pwa_installFailedManifestBacked(name),
          _ => l10n.pwa_installFailedGeneric(name),
        });
      }
    }
  } catch (e, stackTrace) {
    logger.e('Failed to add to home screen', error: e, stackTrace: stackTrace);

    if (context.mounted) {
      showErrorMessage(
        context,
        e is StateError
            ? l10n.pwa_noTabSelected
            : l10n.pwa_installFailedGeneric(name),
      );
    }
  }
}

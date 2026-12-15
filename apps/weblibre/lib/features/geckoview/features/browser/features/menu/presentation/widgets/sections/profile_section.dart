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
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/browser_actions/data/models/browser_action.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/domain/entities/menu_layout.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/utils/menu_layout_l10n.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/widgets/menu_card.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/utils/browser_reveal_actions.dart';
import 'package:weblibre/features/keyboard_shortcuts/presentation/widgets/keyboard_shortcut_hint.dart';
import 'package:weblibre/features/sync/domain/entities/sync_repository_state.dart';
import 'package:weblibre/features/sync/domain/repositories/sync.dart';
import 'package:weblibre/features/user/domain/presentation/utils/quit_browser.dart';
import 'package:weblibre/features/user/domain/providers.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/utils/exit_app.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

/// Profile switch, sync, settings and quit.
class ProfileSection extends HookConsumerWidget {
  final List<MenuItemType> items;

  /// What a confirmed quit runs. Defaults to the real teardown.
  final ExitAppCallback onExit;

  const ProfileSection({super.key, required this.items, this.onExit = exitApp});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final profile = ref.watch(
      selectedProfileProvider.select((value) => value.value),
    );
    // With a single profile and Profiles hidden there is nothing to switch
    // to, but this profile's lock, password and backup are never hidden: the
    // entry then opens the profile list, which keeps them and hides only
    // adding profiles.
    final canSwitch = ref.watch(canSwitchProfilesProvider);
    final syncAuthenticated = ref.watch(syncIsAuthenticatedProvider);
    final tiles = <MenuItemType, Widget>{};

    for (final item in items) {
      switch (item) {
        case MenuItemType.profileSwitch:
          tiles[item] = ListTile(
            leading: CircleAvatar(
              backgroundColor: theme.colorScheme.primaryContainer,
              child: Icon(
                Icons.person,
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
            title: Text(profile?.name ?? item.label(context)),
            subtitle: Text(
              canSwitch
                  ? l10n.menu_profileTapToSwitch
                  : l10n.menu_profileManageCurrent,
              style: TextStyle(
                color: theme.colorScheme.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
            onTap: () async {
              Navigator.pop(context);
              if (canSwitch) {
                await const SelectProfileRoute().push(context);
              } else {
                await ProfileListRoute().push(context);
              }
            },
          );

        case MenuItemType.syncNow:
          if (!syncAuthenticated) continue;
          tiles[item] = const _SyncTile();

        case MenuItemType.appSettings:
          tiles[item] = ListTile(
            leading: const Icon(Icons.settings),
            title: Text(item.label(context)),
            trailing: const KeyboardShortcutHint(BrowserAction.openSettings),
            onTap: () async {
              Navigator.pop(context);
              await SettingsRoute().push(context);
            },
          );

        case MenuItemType.quitBrowser:
          tiles[item] = ListTile(
            leading: Icon(MdiIcons.power, color: theme.colorScheme.error),
            title: Text(
              item.label(context),
              style: TextStyle(color: theme.colorScheme.error),
            ),
            trailing: const KeyboardShortcutHint(BrowserAction.quitBrowser),
            onTap: () async {
              // Read the container before popping: dismissing the sheet
              // disposes this widget while the dialog is still up, and a `ref`
              // access after that resolves through a dead element
              // ("No ProviderScope found"). Deliberately no post-dialog
              // `context.mounted` guard — the widget is *expected* to be gone
              // by then, and bailing out would make a confirmed quit do
              // nothing.
              final container = ref.container;
              Navigator.pop(context);
              await quitBrowser(context, container, onExit: onExit);
            },
            onLongPress: () async {
              final container = ref.container;
              Navigator.pop(context);
              await quitBrowser(
                context,
                container,
                confirm: false,
                onExit: onExit,
              );
            },
          );

        default:
          continue;
      }
    }

    return buildMenuCard(
      context,
      children: [for (final item in items) ?tiles[item]],
    );
  }
}

class _SyncTile extends HookConsumerWidget {
  const _SyncTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final syncInfo = ref.watch(
      syncRepositoryProvider.select((value) => value.value?.account),
    );

    final syncStarted = ref.watch(
      syncEventProvider.select(
        (value) => value.isLoading || value.value?.$1 == SyncEvent.started,
      ),
    );
    final isSyncing = syncStarted || syncInfo?.syncing == true;

    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    final controller = useAnimationController(
      duration: disableAnimations ? Duration.zero : const Duration(seconds: 2),
    );

    useEffect(() {
      if (isSyncing && !disableAnimations) {
        controller.repeat();
      } else {
        controller.stop();
        controller.reset();
      }
      return null;
    }, [isSyncing, disableAnimations]);

    return ListTile(
      leading: RotationTransition(
        turns: Tween<double>(begin: 0, end: -1).animate(controller),
        child: const Icon(Icons.sync),
      ),
      title: Text(MenuItemType.syncNow.label(context)),
      onTap: () async {
        await ref.read(syncRepositoryProvider.notifier).syncNow();

        final openedTabs = await ref
            .read(syncRepositoryProvider.notifier)
            .pollIncomingTabsAndOpen();

        if (context.mounted) {
          if (openedTabs.isNotEmpty) {
            showReceivedTabsMessage(context, ref.read, openedTabs);
          } else {
            ui_helper.showInfoMessage(
              context,
              l10n.menu_profileSyncComplete,
              duration: const Duration(seconds: 2),
            );
          }
        }

        if (context.mounted) Navigator.pop(context);
      },
    );
  }
}

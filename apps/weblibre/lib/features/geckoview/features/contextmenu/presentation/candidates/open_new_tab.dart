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
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/design/app_colors.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_container_selection.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/contextmenu/extensions/hit_result.dart';
import 'package:weblibre/features/geckoview/features/contextmenu/presentation/utils/context_menu_source.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/utils/container_actions.dart';
import 'package:weblibre/features/geckoview/features/tabs/utils/background_tab_open.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/widgets/app_menu.dart';

class OpenInNewTab extends HookConsumerWidget {
  final HitResult hitResult;

  /// The tab the long press happened in.
  final String sourceTabId;

  const OpenInNewTab({
    super.key,
    required this.hitResult,
    required this.sourceTabId,
  });

  static bool isSupported(HitResult hitResult) {
    return hitResult.isHttpLink();
  }

  Future<void> _openInNewTab(
    BuildContext context,
    WidgetRef ref,
    TabMode tabMode,
  ) async {
    // Everything from ref before the first await: the dialog can be
    // dismissed while the tab opens, which unmounts this widget.
    final currentTab = readContextMenuSourceTab(ref, sourceTabId);
    final tabs = ref.read(tabRepositoryProvider.notifier);

    // A new isolated tab in a frozen container (the link's site can be
    // assigned to one) is refused (D19).
    final tabId = await openUnlessContainerRefuses(
      context,
      ref.read,
      () => tabs.addTab(
        url: hitResult.tryGetLink(),
        parentId: currentTab?.id,
        selectTab: false,
        tabMode: tabMode,
        // The menu's page's container, in split view the pane's own.
        containerSelection: TabContainerSelection.openedFrom(sourceTabId),
      ),
    );

    if (context.mounted) {
      if (tabId != null) handleBackgroundTabOpened(context, ref, tabId);

      context.pop();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(generalSettingsWithDefaultsProvider);
    final sourceTabMode = ref.watch(
      tabStateProvider(sourceTabId).select((tab) => tab?.tabMode),
    );

    final currentTabMode =
        sourceTabMode ??
        TabMode.fromTabType(settings.effectiveDefaultCreateTabType);

    // Alternative tab types the user can explicitly choose, excluding the type
    // that the main tile action already opens (the current tab's type).
    final alternativeTypes = <TabType>[
      TabType.regular,
      TabType.private,
      if (settings.isolatedTabEntryPointsShown) TabType.isolated,
    ]..remove(currentTabMode.toTabType());

    return ListTile(
      leading: const Icon(MdiIcons.tabPlus),
      title: Text(l10n.contextmenu_openInNewTab),
      trailing: alternativeTypes.isEmpty
          ? null
          : AppMenuAnchor(
              menuChildren: [
                for (final type in alternativeTypes)
                  MenuItemButton(
                    onPressed: () =>
                        _openInNewTab(context, ref, TabMode.fromTabType(type)),
                    leadingIcon: Icon(
                      _iconFor(type),
                      color: _colorFor(context, type),
                    ),
                    child: Text(_labelFor(l10n, type)),
                  ),
              ],
              builder: (context, controller, child) => IconButton(
                icon: const Icon(Icons.expand_more),
                tooltip: l10n.contextmenu_tooltipOpenInDifferentTabType,
                onPressed: () =>
                    controller.isOpen ? controller.close() : controller.open(),
              ),
            ),
      onTap: () => _openInNewTab(context, ref, currentTabMode),
    );
  }
}

IconData _iconFor(TabType type) => switch (type) {
  TabType.private => MdiIcons.dominoMask,
  TabType.isolated => MdiIcons.snowflake,
  _ => MdiIcons.tab,
};

Color? _colorFor(BuildContext context, TabType type) => switch (type) {
  TabType.private => AppColors.of(context).privateTabPurple,
  TabType.isolated => AppColors.of(context).isolatedTabTeal,
  _ => null,
};

String _labelFor(AppLocalizations l10n, TabType type) => switch (type) {
  TabType.private => l10n.contextmenu_newPrivateTab,
  TabType.isolated => l10n.contextmenu_newIsolatedTab,
  _ => l10n.contextmenu_newRegularTab,
};

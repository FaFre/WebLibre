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
import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nullability/nullability.dart';
import 'package:weblibre/core/design/app_colors.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/domain/feature_policy/feature_policy.dart';
import 'package:weblibre/features/geckoview/domain/controllers/bottom_sheet.dart';
import 'package:weblibre/features/geckoview/domain/providers.dart';
import 'package:weblibre/features/geckoview/domain/providers/desktop_mode.dart';
import 'package:weblibre/features/geckoview/domain/providers/selected_tab.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_detail_state.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_session.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/page_bookmark.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_undo.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/page_bookmark_actions.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/utils/clone_tab.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/utils/close_tab_helper.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/utils/tab_lock_actions.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/utils/tab_sleep_actions.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/menu_item_buttons.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/navigation_buttons.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/tab_view/dialogs/tab_parent_picker.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/translation_bottom_sheet.dart';
import 'package:weblibre/features/geckoview/features/find_in_page/presentation/controllers/find_in_page.dart';
import 'package:weblibre/features/geckoview/features/pwa/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/pwa/presentation/widgets/pwa_install_button.dart';
import 'package:weblibre/features/geckoview/features/readerview/presentation/controllers/readerable.dart';
import 'package:weblibre/features/geckoview/features/readerview/presentation/widgets/reader_button.dart';
import 'package:weblibre/features/geckoview/features/split_view/domain/entities/split_pair.dart';
import 'package:weblibre/features/geckoview/features/split_view/domain/providers/split_view.dart';
import 'package:weblibre/features/geckoview/features/split_view/presentation/utils/split_view_actions.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_selection_result.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/widgets/container_relation_visibility.dart';
import 'package:weblibre/features/geckoview/features/tabs/utils/background_tab_open.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/hooks/menu_controller.dart';
import 'package:weblibre/presentation/widgets/app_menu.dart';
import 'package:weblibre/presentation/widgets/website_feed_menu_button.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

class TabMenu extends HookConsumerWidget {
  final MenuAnchorChildBuilder builder;
  final MenuController? controller;
  final String selectedTabId;
  final bool enableFindInPage;
  final bool enableReaderMode;
  final bool enableDesktopMode;
  final bool enableFetchFeeds;
  final bool enableAddBookmark;
  final bool enableAddToHomeScreen;
  final bool enableCloneTab;
  final bool enableContainer;
  final bool enableShare;
  final bool enableExport;
  final bool enableCloseTab;
  final bool enablePinTab;
  final bool enableLockTab;
  final bool enableReloadButton;
  final bool enableNavigationButtons;
  final bool enableHierarchy;
  final bool enableReorder;
  final bool enableSplitView;

  const TabMenu({
    super.key,
    required this.builder,
    required this.selectedTabId,
    this.controller,
    this.enableFindInPage = true,
    this.enableReaderMode = true,
    this.enableDesktopMode = true,
    this.enableFetchFeeds = true,
    this.enableAddBookmark = true,
    this.enableAddToHomeScreen = true,
    this.enableCloneTab = true,
    this.enableContainer = true,
    this.enableShare = true,
    this.enableExport = true,
    this.enableCloseTab = true,
    this.enablePinTab = true,
    this.enableLockTab = true,
    this.enableReloadButton = true,
    this.enableNavigationButtons = true,
    this.enableHierarchy = true,
    this.enableReorder = true,
    this.enableSplitView = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final showFeeds = useState(false);
    final settings = ref.watch(generalSettingsWithDefaultsProvider);

    final controller = this.controller ?? useMenuController();
    final containerWayOut = ref.watch(
      hiddenContainerWayOutProvider(selectedTabId, enabled: enableContainer),
    );
    final tabHasContainer = containerWayOut.inContainer;
    final tabSiteAssigned = containerWayOut.siteAssigned;

    return AppMenuAnchor(
      controller: controller,
      onClose: () {
        showFeeds.value = false;
      },
      builder: builder,
      menuChildren: [
        // At the top, nearest the tab the menu was opened for. The actions
        // run with this widget's context and ref, since the row is gone once
        // the menu closed.
        _TabStateRow(
          tabId: selectedTabId,
          showPin: enablePinTab,
          showLock: enableLockTab,
          onPinned: (pinned) async {
            controller.close();
            await ref
                .read(tabDataRepositoryProvider.notifier)
                .setPinned(selectedTabId, pinned: pinned);
          },
          onToggleLock: () async {
            controller.close();
            await toggleTabLock(context, ref.read, selectedTabId);
          },
          onSleep: () async {
            controller.close();
            await sleepTabsWithConfirmation(context, ref.read, [selectedTabId]);
          },
          onWake: () async {
            controller.close();
            await wakeTabFromMenu(context, ref.read, selectedTabId);
          },
          onKeepAwake: (exempt) async {
            controller.close();
            await setTabKeptAwakeFromMenu(
              context,
              ref.read,
              selectedTabId,
              exempt: exempt,
            );
          },
        ),
        if (enableFindInPage)
          MenuItemButton(
            onPressed: () {
              ref.read(bottomSheetControllerProvider.notifier).requestDismiss();

              ref
                  .read(findInPageControllerProvider(selectedTabId).notifier)
                  .show();
            },
            leadingIcon: const Icon(Icons.search),
            child: Text(l10n.browser_menuFindInPage),
          ),
        if (enableReaderMode)
          ReaderButton(
            buttonBuilder: (isLoading, readerActive, icon) => MenuItemButton(
              onPressed: isLoading
                  ? null
                  : () async {
                      await ref
                          .read(readerableScreenControllerProvider.notifier)
                          .toggleReaderView(!readerActive);
                    },
              leadingIcon: icon,
              trailingIcon: Checkbox(
                value: readerActive,
                onChanged: (value) async {
                  if (value != null && !isLoading) {
                    await ref
                        .read(readerableScreenControllerProvider.notifier)
                        .toggleReaderView(!readerActive);
                    controller.close();
                  }
                },
              ),
              child: Text(l10n.browser_menuReaderMode),
            ),
          ),
        if (enableDesktopMode)
          _DesktopModeMenuItem(
            selectedTabId: selectedTabId,
            controller: controller,
            onToggle: () {
              unawaited(
                ref.read(desktopModeProvider(selectedTabId).notifier).toggle(),
              );
            },
            onEnabledChanged: (value) {
              unawaited(
                ref
                    .read(desktopModeProvider(selectedTabId).notifier)
                    .enabled(value),
              );
            },
          ),
        if (enableFindInPage || enableReaderMode || enableDesktopMode)
          const Divider(),
        if (enableFetchFeeds)
          Visibility(
            visible: showFeeds.value,
            replacement: MenuItemButton(
              closeOnActivate: false,
              leadingIcon: const Icon(Icons.rss_feed),
              child: Text(l10n.browser_menuFetchFeedsOnPage),
              onPressed: () {
                showFeeds.value = true;
              },
            ),
            child: WebsiteFeedMenuButton(selectedTabId),
          ),
        if (enableAddBookmark)
          _BookmarkMenuItem(
            selectedTabId: selectedTabId,
            // This menu's ref and context: the item is gone by the time its
            // onPressed runs, which is after the menu closed.
            onSelected: (pageBookmarkUrl) async {
              final tabState = ref.read(tabStateProvider(selectedTabId));
              final url = pageBookmarkUrl ?? tabState?.url;
              if (tabState == null || url == null) return;
              await openPageBookmarkEditor(
                ref.read,
                rootNavigatorHost(context),
                url: url,
                title: tabState.titleOrAuthority,
              );
            },
          ),
        if (enableAddToHomeScreen) const _AddToHomeScreenMenuItem(),
        if (enableCloneTab)
          SubmenuButton(
            menuChildren: [
              MenuItemButton(
                leadingIcon: const Icon(MdiIcons.tab),
                child: Text(l10n.browser_cloneRegular),
                onPressed: () async {
                  final tabId = await cloneTabAs(
                    context,
                    ref.read,
                    selectedTabId,
                    TabMode.regular,
                  );
                  if (tabId != null && context.mounted) {
                    handleBackgroundTabOpened(context, ref, tabId);
                  }
                },
              ),
              MenuItemButton(
                leadingIcon: Icon(
                  MdiIcons.dominoMask,
                  color: AppColors.of(context).privateTabPurple,
                ),
                child: Text(l10n.browser_clonePrivate),
                onPressed: () async {
                  final tabId = await cloneTabAs(
                    context,
                    ref.read,
                    selectedTabId,
                    TabMode.private,
                  );
                  if (tabId != null && context.mounted) {
                    handleBackgroundTabOpened(context, ref, tabId);
                  }
                },
              ),
              if (settings.isolatedTabEntryPointsShown)
                MenuItemButton(
                  leadingIcon: Icon(
                    MdiIcons.snowflake,
                    color: AppColors.of(context).isolatedTabTeal,
                  ),
                  child: Text(l10n.browser_cloneIsolated),
                  onPressed: () async {
                    final tabId = await cloneTabAs(
                      context,
                      ref.read,
                      selectedTabId,
                      TabMode.newIsolated(),
                    );
                    if (tabId != null && context.mounted) {
                      handleBackgroundTabOpened(context, ref, tabId);
                    }
                  },
                ),
            ],
            leadingIcon: const Icon(MdiIcons.contentDuplicate),
            child: Text(l10n.browser_menuCloneTab),
          ),
        // While containers are hidden the submenu keeps only its ways out —
        // unassign the tab or its site — for a tab that has one (P5).
        if (enableContainer &&
            (settings.containerEntryPointsShown ||
                tabHasContainer ||
                tabSiteAssigned))
          SubmenuButton(
            menuChildren: [
              if (settings.containerEntryPointsShown)
                MenuItemButton(
                  leadingIcon: const Icon(MdiIcons.folderArrowUpDownOutline),
                  child: Text(l10n.browser_menuAssignContainer),
                  onPressed: () async {
                    final selection = await const ContainerSelectionRoute()
                        .push<ContainerSelectionResult?>(context);

                    final tabData = ref.read(
                      tabDataRepositoryProvider.notifier,
                    );
                    switch (selection) {
                      case ContainerSelectionSelected(:final containerId):
                        final containerData = await ref
                            .read(containerRepositoryProvider.notifier)
                            .getContainerData(containerId);

                        if (containerData != null && context.mounted) {
                          final tabState = ref.read(
                            tabStateProvider(selectedTabId),
                          )!;

                          await moveTabResumingFrozen(
                            context,
                            ref.read,
                            tabId: tabState.id,
                            targetId: containerData.id,
                            move: () => tabData.assignContainer(
                              tabState.id,
                              containerData,
                            ),
                          );
                        }
                      case ContainerSelectionUnassigned():
                        if (!context.mounted) return;
                        final tabState = ref.read(
                          tabStateProvider(selectedTabId),
                        )!;

                        await moveTabResumingFrozen(
                          context,
                          ref.read,
                          tabId: tabState.id,
                          targetId: null,
                          move: () => tabData.unassignContainer(tabState.id),
                        );
                      case null:
                        break;
                    }
                  },
                ),
              if (settings.containerEntryPointsShown)
                ContainerRelationUnassignedVisibility(
                  tabId: selectedTabId,
                  child: MenuItemButton(
                    leadingIcon: const Icon(MdiIcons.webPlus),
                    child: Text(l10n.browser_menuUrlRelation),
                    onPressed: () async {
                      final selection = await const ContainerSelectionRoute()
                          .push<ContainerSelectionResult?>(context);

                      if (selection case ContainerSelectionSelected(
                        :final containerId,
                      )) {
                        final containerData = await ref
                            .read(containerRepositoryProvider.notifier)
                            .getContainerData(containerId);

                        if (containerData != null) {
                          final tabState = ref.read(
                            tabStateProvider(selectedTabId),
                          );
                          final origin = tabState?.url.origin.mapNotNull(
                            Uri.parse,
                          );

                          if (origin != null) {
                            await ref
                                .read(containerRepositoryProvider.notifier)
                                .replaceContainer(
                                  containerData.copyWith.metadata(
                                    containerData.metadata.copyWith
                                        .assignedSites([
                                          ...?containerData
                                              .metadata
                                              .assignedSites,
                                          origin,
                                        ]),
                                  ),
                                );
                          }
                        }
                      }
                    },
                  ),
                ),
              ContainerRelationAssignedVisibility(
                tabId: selectedTabId,
                child: MenuItemButton(
                  leadingIcon: const Icon(MdiIcons.webMinus),
                  child: Text(l10n.browser_menuUnassignUrlRelation),
                  onPressed: () async {
                    final tabState = ref.read(tabStateProvider(selectedTabId));
                    final origin = tabState?.url.origin.mapNotNull(Uri.parse);

                    if (origin != null) {
                      final containerId = await ref
                          .read(containerRepositoryProvider.notifier)
                          .siteAssignedContainerId(origin);

                      if (containerId != null) {
                        final containerData = await ref
                            .read(containerRepositoryProvider.notifier)
                            .getContainerData(containerId);

                        if (containerData != null) {
                          final updatedSites = containerData
                              .metadata
                              .assignedSites
                              ?.where((site) => site != origin)
                              .toList();

                          await ref
                              .read(containerRepositoryProvider.notifier)
                              .replaceContainer(
                                containerData.copyWith.metadata(
                                  containerData.metadata.copyWith.assignedSites(
                                    updatedSites,
                                  ),
                                ),
                              );
                        }
                      }
                    }
                  },
                ),
              ),
              ContainerAssignedVisibility(
                tabId: selectedTabId,
                child: MenuItemButton(
                  leadingIcon: const Icon(MdiIcons.folderCancelOutline),
                  child: Text(l10n.browser_menuUnassignContainer),
                  onPressed: () async {
                    final tabState = ref.read(tabStateProvider(selectedTabId))!;
                    final tabData = ref.read(
                      tabDataRepositoryProvider.notifier,
                    );

                    await moveTabResumingFrozen(
                      context,
                      ref.read,
                      tabId: tabState.id,
                      targetId: null,
                      move: () => tabData.unassignContainer(tabState.id),
                    );
                  },
                ),
              ),
            ],
            leadingIcon: const Icon(MdiIcons.folder),
            child: Text(l10n.browser_menuContainerSubmenu),
          ),
        // Changing or detaching a parent edits the tab tree (`switch.tree_tabs`).
        if (enableHierarchy &&
            settings.isFeatureShown(FeatureId.tabsHierarchyDisplay))
          _TabHierarchySubmenu(
            selectedTabId: selectedTabId,
            controller: controller,
            onChangeParent: () async {
              await showTabParentPicker(
                context: context,
                ref: ref,
                tabId: selectedTabId,
              );
            },
            onDetachFromParent: () async {
              await ref
                  .read(tabDataRepositoryProvider.notifier)
                  .setTabParent(tabId: selectedTabId, newParentId: null);
            },
          ),
        if (enableReorder)
          SubmenuButton(
            leadingIcon: const Icon(MdiIcons.swapVertical),
            menuChildren: [
              MenuItemButton(
                leadingIcon: const Icon(MdiIcons.chevronUp),
                onPressed: () async {
                  await ref
                      .read(tabDataRepositoryProvider.notifier)
                      .moveTabAmongSiblings(
                        selectedTabId,
                        down:
                            settings.tabListDirection ==
                            TabDirection.newestFirst,
                      );
                },
                child: Text(l10n.browser_menuMoveUp),
              ),
              MenuItemButton(
                leadingIcon: const Icon(MdiIcons.chevronDown),
                onPressed: () async {
                  await ref
                      .read(tabDataRepositoryProvider.notifier)
                      .moveTabAmongSiblings(
                        selectedTabId,
                        down:
                            settings.tabListDirection !=
                            TabDirection.newestFirst,
                      );
                },
                child: Text(l10n.browser_menuMoveDown),
              ),
            ],
            child: Text(l10n.browser_menuReorder),
          ),
        if (enableShare)
          SubmenuButton(
            menuChildren: [
              CopyAddressMenuItemButton(selectedTabId: selectedTabId),
              OpenInAppMenuItemButton(selectedTabId: selectedTabId),
              ShareScreenshotMenuItemButton(selectedTabId: selectedTabId),
              ShareMenuItemButton(selectedTabId: selectedTabId),
              SendTabToDeviceMenuItemButton(selectedTabId: selectedTabId),
              ShowQrCodeMenuItemButton(selectedTabId: selectedTabId),
            ],
            leadingIcon: const Icon(Icons.share),
            child: Text(l10n.browser_menuShare),
          ),
        if (enableExport)
          SubmenuButton(
            menuChildren: [
              ShareMarkdownActionMenuItemButton(
                selectedTabId: selectedTabId,
                title: Text(l10n.browser_menuCopyAsMarkdown),
                // ignore: deprecated_member_use
                icon: const Icon(MdiIcons.languageMarkdownOutline),
                shareMarkdownAction: (content, fileName) async {
                  await Clipboard.setData(ClipboardData(text: content));

                  if (context.mounted) {
                    ui_helper.showInfoMessage(
                      context,
                      l10n.browser_markdownCopiedToClipboard,
                    );
                  }
                },
              ),
              ShareMarkdownActionMenuItemButton(
                selectedTabId: selectedTabId,
                title: Text(l10n.browser_menuExportAsMarkdown),
                // ignore: deprecated_member_use
                icon: const Icon(MdiIcons.languageMarkdown),
                shareMarkdownAction: (content, fileName) async {
                  await FilePicker.saveFile(
                    fileName: fileName ?? 'page',
                    bytes: utf8.encode(content),
                  );
                },
              ),
              SaveToPdfMenuItemButton(selectedTabId: selectedTabId),
              ExportScreenshotMenuItemButton(selectedTabId: selectedTabId),
              PrintMenuItemButton(selectedTabId: selectedTabId),
            ],
            leadingIcon: const Icon(MdiIcons.fileExport),
            child: Text(l10n.browser_menuExportSubmenu),
          ),
        _TranslatePageMenuItem(
          selectedTabId: selectedTabId,
          controller: controller,
        ),
        // The actions run with this widget's context and ref: a menu item's
        // onPressed fires after the menu closed and unmounted the item.
        if (enableSplitView) ...[
          _ShowBothSplitPagesMenuItem(
            tabId: selectedTabId,
            onShowBoth: () async {
              await showBothSplitPages(context, ref.read, selectedTabId);
            },
          ),
          _SplitViewMenuItem(
            tabId: selectedTabId,
            onEnd: () => ref.read(splitViewControllerProvider.notifier).end(),
            onSplitWithAnother: () async {
              await openSplitPicker(context, ref.read, selectedTabId);
            },
            onShowBeside: () async {
              await showBesideCurrentTab(context, ref.read, selectedTabId);
            },
          ),
        ],
        if (enableCloseTab)
          _CloseTabMenuItem(
            tabId: selectedTabId,
            onClose: () =>
                closeTabWithConfirmationAndUndo(context, ref, selectedTabId),
          ),
        if (enableReloadButton || enableNavigationButtons) const Divider(),
        if (enableReloadButton)
          MenuItemButton(
            onPressed: () async {
              final sessionController = ref.read(
                tabSessionProvider(tabId: selectedTabId).notifier,
              );

              await sessionController.reload();
              controller.close();
            },
            leadingIcon: const Icon(Icons.refresh),
            child: Text(l10n.browser_menuReload),
          ),
        if (enableNavigationButtons)
          _NavigationButtonsRow(
            selectedTabId: selectedTabId,
            controller: controller,
          ),
      ],
    );
  }
}

/// "Show both" for a tab whose split shows only one page. The divider, the
/// usual way to the split controls, is off screen then.
///
/// Like [_SplitViewMenuItem] it leaves the action to [TabMenu].
class _ShowBothSplitPagesMenuItem extends ConsumerWidget {
  final String tabId;
  final VoidCallback onShowBoth;

  const _ShowBothSplitPagesMenuItem({
    required this.tabId,
    required this.onShowBoth,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showsOnePage = ref.watch(
      splitPairShownProvider.select(
        (pair) => pair != null && pair.contains(tabId) && pair.focusedOnly,
      ),
    );
    if (!showsOnePage) return const SizedBox.shrink();

    return MenuItemButton(
      onPressed: onShowBoth,
      leadingIcon: const Icon(MdiIcons.viewSplitVertical),
      child: Text(AppLocalizations.of(context).splitView_showBothPages),
    );
  }
}

/// Split view for the tab this menu is for: end the split it is in, split the
/// current tab with another one, or show this tab beside the current one.
///
/// Only decides which entry applies; [TabMenu] runs it, since this widget is
/// gone by the time a menu item's onPressed fires.
class _SplitViewMenuItem extends ConsumerWidget {
  final String tabId;
  final VoidCallback onEnd;
  final VoidCallback onSplitWithAnother;
  final VoidCallback onShowBeside;

  const _SplitViewMenuItem({
    required this.tabId,
    required this.onEnd,
    required this.onSplitWithAnother,
    required this.onShowBeside,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final shown = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (settings) => settings.isFeatureShown(FeatureId.tabsSplitView),
      ),
    );
    final isMember = ref.watch(
      splitPairShownProvider.select((pair) => pair?.contains(tabId) ?? false),
    );
    final currentTabId = ref.watch(selectedTabProvider);
    final thisMode = ref.watch(
      tabStateProvider(tabId).select((s) => s?.tabMode),
    );
    final currentMode = ref.watch(
      selectedTabStateProvider.select((s) => s?.tabMode),
    );

    if (!shown) return const SizedBox.shrink();

    if (isMember) {
      return MenuItemButton(
        onPressed: onEnd,
        leadingIcon: const Icon(MdiIcons.closeBoxMultipleOutline),
        child: Text(l10n.splitView_end),
      );
    }

    if (tabId == currentTabId) {
      return MenuItemButton(
        onPressed: onSplitWithAnother,
        leadingIcon: const Icon(MdiIcons.viewSplitVertical),
        child: Text(l10n.splitView_splitWithAnotherTab),
      );
    }

    if (currentTabId != null && canShareSplit(thisMode, currentMode)) {
      return MenuItemButton(
        onPressed: onShowBeside,
        leadingIcon: const Icon(MdiIcons.viewSplitVertical),
        child: Text(l10n.splitView_showBesideCurrentTab),
      );
    }

    return const SizedBox.shrink();
  }
}

class _DesktopModeMenuItem extends ConsumerWidget {
  final String selectedTabId;
  final MenuController controller;
  final VoidCallback onToggle;
  final ValueChanged<bool> onEnabledChanged;

  const _DesktopModeMenuItem({
    required this.selectedTabId,
    required this.controller,
    required this.onToggle,
    required this.onEnabledChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(desktopModeProvider(selectedTabId));

    return MenuItemButton(
      onPressed: onToggle,
      leadingIcon: const Icon(MdiIcons.monitor),
      trailingIcon: Checkbox(
        value: enabled,
        onChanged: (value) {
          if (value != null) {
            onEnabledChanged(value);
            controller.close();
          }
        },
      ),
      child: Text(AppLocalizations.of(context).browser_menuDesktopMode),
    );
  }
}

/// "Add Bookmark", or "Edit Bookmark" once the page has one. Its own widget so
/// the bookmark lookup runs only while the menu is open, not for every tab
/// that can show this menu.
///
/// A menu item runs its action after the menu has closed and the item is
/// disposed, so the action is the menu's ([onSelected]), never this widget's
/// ref or context. It gets the address the item looked up.
class _BookmarkMenuItem extends ConsumerWidget {
  final String selectedTabId;
  final Future<void> Function(Uri? pageBookmarkUrl) onSelected;

  const _BookmarkMenuItem({
    required this.selectedTabId,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final pageBookmarkUrl = ref.watch(pageBookmarkUrlProvider(selectedTabId));
    final isBookmarked =
        ref.watch(pageBookmarkedProvider(selectedTabId)) ?? false;

    return MenuItemButton(
      leadingIcon: Icon(
        isBookmarked ? MdiIcons.bookmark : MdiIcons.bookmarkPlus,
      ),
      child: Text(
        isBookmarked
            ? l10n.browser_menuEditBookmark
            : l10n.browser_menuAddBookmark,
      ),
      onPressed: () => onSelected(pageBookmarkUrl),
    );
  }
}

class _AddToHomeScreenMenuItem extends ConsumerWidget {
  const _AddToHomeScreenMenuItem();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isInstallable = ref.watch(isCurrentTabInstallableProvider);
    final isShortcutable = ref.watch(isCurrentTabShortcutableProvider);

    return Visibility(
      visible: isInstallable || isShortcutable,
      child: MenuItemButton(
        closeOnActivate: false,
        leadingIcon: const Icon(Icons.add_to_home_screen),
        child: Text(AppLocalizations.of(context).browser_menuAddToHomeScreen),
        onPressed: () async {
          if (isInstallable) {
            await showPwaInstallDialog(context, ref);
          } else {
            await showShortcutInstallDialog(context, ref);
          }

          if (context.mounted) {
            MenuController.maybeOf(context)?.close();
          }
        },
      ),
    );
  }
}

/// `MenuItemButton.onPressed` is dispatched as a post-frame callback by
/// Flutter's menu_anchor — by the time it fires, this widget (and any
/// context/ref it could watch) has been deactivated as the menu overlay
/// tears down. So the actual navigation/mutation ([onChangeParent] /
/// [onDetachFromParent]) is passed in from TabMenu.build, closing over
/// TabMenu's own context/ref, which live above the menu overlay and stay
/// mounted with the trigger button.
class _TabHierarchySubmenu extends ConsumerWidget {
  final String selectedTabId;
  final MenuController controller;
  final VoidCallback onChangeParent;
  final VoidCallback onDetachFromParent;

  const _TabHierarchySubmenu({
    required this.selectedTabId,
    required this.controller,
    required this.onChangeParent,
    required this.onDetachFromParent,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final tabData = ref.watch(
      watchTabDbDataProvider(selectedTabId).select((value) => value.value),
    );
    final hasParent = tabData?.parentId != null;

    return SubmenuButton(
      leadingIcon: const Icon(MdiIcons.fileTree),
      menuChildren: [
        MenuItemButton(
          leadingIcon: const Icon(MdiIcons.swapHorizontal),
          onPressed: () {
            controller.close();
            onChangeParent();
          },
          child: Text(l10n.browser_menuChangeParent),
        ),
        MenuItemButton(
          leadingIcon: const Icon(MdiIcons.fileTreeOutline),
          onPressed: hasParent ? onDetachFromParent : null,
          child: Text(l10n.browser_menuDetachFromParent),
        ),
      ],
      child: Text(l10n.browser_menuHierarchy),
    );
  }
}

class _TranslatePageMenuItem extends ConsumerWidget {
  final String selectedTabId;
  final MenuController controller;

  const _TranslatePageMenuItem({
    required this.selectedTabId,
    required this.controller,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engineState = ref.watch(translationEngineStateProvider);
    final translationState = ref.watch(
      tabTranslationStateProvider(selectedTabId),
    );
    final readerActive = ref.watch(
      tabStateProvider(
        selectedTabId,
      ).select((s) => s?.readerableState.active ?? false),
    );
    // No page to translate until the tab is woken.
    final asleep = ref.watch(isTabAsleepProvider(selectedTabId));

    // Hide when reader mode is active (Fenix-aligned)
    if (readerActive || asleep || engineState?.isEngineSupported != true) {
      return const SizedBox.shrink();
    }

    final isTranslated = translationState.isTranslated;

    return MenuItemButton(
      closeOnActivate: false,
      leadingIcon: Icon(
        Icons.translate,
        color: isTranslated ? Theme.of(context).colorScheme.primary : null,
      ),
      onPressed: () async {
        controller.close();
        if (context.mounted) {
          await showTranslationBottomSheet(
            context,
            selectedTabId: selectedTabId,
          );
        }
      },
      child: Text(
        isTranslated
            ? AppLocalizations.of(context).browser_pageTranslated
            : AppLocalizations.of(context).browser_menuTranslatePage,
      ),
    );
  }
}

/// "Close tab", disabled for a locked tab (the Lock toggle at the top of the
/// menu unlocks it).
///
/// Its own widget so the lock is followed only while the menu is open, not by
/// every tab chip the menu is anchored to. [TabMenu] runs the close, since
/// this widget is gone by the time a menu item's onPressed fires.
class _CloseTabMenuItem extends HookConsumerWidget {
  final String tabId;
  final VoidCallback onClose;

  const _CloseTabMenuItem({required this.tabId, required this.onClose});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLocked = ref.watch(isTabLockedProvider(tabId));

    return MenuItemButton(
      onPressed: isLocked ? null : onClose,
      leadingIcon: const Icon(MdiIcons.tabMinus),
      child: Text(AppLocalizations.of(context).browser_menuCloseTab),
    );
  }
}

/// Pin, Lock, Sleep and Keep awake as one row of labeled toggles, so the
/// tab's state actions take one row of the menu instead of four and show its
/// state before acting: a toggle that is on has a tonal indicator, and its
/// label names what a tap does. Lock is never offered for a private tab;
/// while an unlock did not finish it says Retry, in the error color. Keep
/// awake appears only where it changes something ([isTabKeepAwakeOffered]).
/// Sleep follows its feature, except that a tab held asleep keeps Wake (P5).
/// The row brings its own divider, and draws nothing while it has no toggle.
///
/// Only decides what each toggle shows; [TabMenu] runs the actions, since
/// this widget is gone once the menu closed.
class _TabStateRow extends HookConsumerWidget {
  final String tabId;
  final bool showPin;
  final bool showLock;
  final void Function(bool pinned) onPinned;
  final VoidCallback onToggleLock;
  final VoidCallback onSleep;
  final VoidCallback onWake;
  final void Function(bool exempt) onKeepAwake;

  const _TabStateRow({
    required this.tabId,
    required this.showPin,
    required this.showLock,
    required this.onPinned,
    required this.onToggleLock,
    required this.onSleep,
    required this.onWake,
    required this.onKeepAwake,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final isPinned = ref.watch(
      watchPinnedTabIdsProvider.select(
        (v) => v.value?.contains(tabId) ?? false,
      ),
    );
    final isPrivate = ref.watch(
      tabStateProvider(
        tabId,
      ).select((state) => state?.tabMode is PrivateTabMode),
    );
    final isLocked = ref.watch(isTabLockedProvider(tabId));
    final unlockIncomplete = ref.watch(isTabUnlockIncompleteProvider(tabId));
    final held = ref.watch(isTabSleepHeldProvider(tabId));
    final exempt = ref.watch(isTabSleepExemptProvider(tabId));
    final keepAwakeOffered = ref.watch(isTabKeepAwakeOfferedProvider(tabId));
    final sleepShown = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (settings) => settings.isFeatureShown(FeatureId.tabsSleep),
      ),
    );

    final toggles = [
      if (showPin)
        Expanded(
          child: _TabStateToggle(
            icon: MdiIcons.pin,
            label: isPinned
                ? l10n.browser_unpinTabShort
                : l10n.browser_pinTabShort,
            semanticsLabel: isPinned
                ? l10n.browser_unpinTab
                : l10n.browser_pinTab,
            on: isPinned,
            onTap: () => onPinned(!isPinned),
          ),
        ),
      if (showLock && !isPrivate)
        Expanded(
          child: _TabStateToggle(
            icon: unlockIncomplete
                ? MdiIcons.lockAlertOutline
                : MdiIcons.lockOutline,
            label: unlockIncomplete
                ? l10n.common_retry
                : isLocked
                ? l10n.browser_unlockTabShort
                : l10n.browser_lockTabShort,
            semanticsLabel: lockTabActionLabel(
              l10n,
              locked: isLocked,
              unlockIncomplete: unlockIncomplete,
            ),
            on: isLocked,
            error: unlockIncomplete,
            onTap: onToggleLock,
          ),
        ),
      if (sleepShown || held)
        Expanded(
          child: _TabStateToggle(
            icon: MdiIcons.sleep,
            label: held
                ? l10n.browser_wakeTabShort
                : l10n.browser_sleepTabShort,
            semanticsLabel: sleepTabActionLabel(l10n, held: held),
            on: held,
            onTap: held ? onWake : onSleep,
          ),
        ),
      if (keepAwakeOffered)
        Expanded(
          child: _TabStateToggle(
            icon: MdiIcons.coffee,
            label: exempt
                ? l10n.browser_allowTabSleeping
                : l10n.browser_keepTabAwake,
            description: l10n.browser_keepTabAwakeDescription,
            on: exempt,
            onTap: () => onKeepAwake(!exempt),
          ),
        ),
    ];
    if (toggles.isEmpty) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: toggles,
          ),
        ),
        const Divider(),
      ],
    );
  }
}

/// One toggle of [_TabStateRow]: an icon over a short label, like the menu
/// sheet's navigation row, with a tonal indicator behind the icon while
/// [on]. [error] marks a state that needs a retry.
class _TabStateToggle extends StatelessWidget {
  final IconData icon;
  final String label;

  /// The action's full name for screen readers ("Lock tab"), when [label]
  /// is a shortened one.
  final String? semanticsLabel;

  /// What the toggle does beyond its label, for a toggle whose label cannot
  /// say it: read out after the label, and shown on a long press or hover.
  final String? description;
  final bool on;
  final bool error;
  final VoidCallback onTap;

  const _TabStateToggle({
    required this.icon,
    required this.label,
    this.semanticsLabel,
    this.description,
    required this.on,
    this.error = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final (indicator, iconColor, labelColor) = error
        ? (
            colorScheme.errorContainer,
            colorScheme.onErrorContainer,
            colorScheme.error,
          )
        : on
        ? (
            colorScheme.secondaryContainer,
            colorScheme.onSecondaryContainer,
            colorScheme.onSurface,
          )
        : (
            Colors.transparent,
            colorScheme.onSurface,
            colorScheme.onSurfaceVariant,
          );

    final toggle = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: kThemeChangeDuration,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              decoration: BoxDecoration(
                color: indicator,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(icon, size: 24, color: iconColor),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(color: labelColor, fontSize: 12),
            ),
          ],
        ),
      ),
    );

    final description = this.description;
    return Semantics(
      button: true,
      label: semanticsLabel ?? label,
      hint: description,
      excludeSemantics: true,
      onTap: onTap,
      child: description == null
          ? toggle
          : Tooltip(
              message: description,
              // Read out as the hint above.
              excludeFromSemantics: true,
              child: toggle,
            ),
    );
  }
}

class _NavigationButtonsRow extends ConsumerWidget {
  final String selectedTabId;
  final MenuController controller;

  const _NavigationButtonsRow({
    required this.selectedTabId,
    required this.controller,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(tabHistoryStateProvider(selectedTabId));

    final isLoading = ref.watch(
      selectedTabStateProvider.select((state) => state?.isLoading ?? false),
    );

    return Row(
      children: [
        Expanded(
          child: NavigateBackButton(
            selectedTabId: selectedTabId,
            isLoading: isLoading,
            menuControllerToClose: controller,
            canGoBack: history.canGoBack,
          ),
        ),
        const SizedBox(height: 48, child: VerticalDivider()),
        Expanded(
          child: NavigateForwardButton(
            selectedTabId: selectedTabId,
            menuControllerToClose: controller,
            canGoForward: history.canGoForward,
          ),
        ),
      ],
    );
  }
}

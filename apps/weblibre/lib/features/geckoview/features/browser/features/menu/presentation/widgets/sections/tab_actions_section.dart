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
import 'package:share_plus/share_plus.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:weblibre/core/design/app_colors.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/browser_actions/data/models/browser_action.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_detail_state.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_session.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/domain/entities/menu_layout.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/utils/menu_layout_l10n.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/widgets/menu_card.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/dialogs/content_selection_dialog.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/dialogs/qr_code.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/utils/clone_tab.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/utils/tab_lock_actions.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/utils/tab_sleep_actions.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/domain/services/url_cleaner_catalog_service.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/presentation/hooks/url_cleaner_controller.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/presentation/widgets/url_cleaner_tile.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_selection_result.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/widgets/container_relation_visibility.dart';
import 'package:weblibre/features/geckoview/features/tabs/utils/background_tab_open.dart';
import 'package:weblibre/features/geckoview/features/top_sites/domain/repositories/top_site_repository.dart';
import 'package:weblibre/features/keyboard_shortcuts/presentation/widgets/keyboard_shortcut_hint.dart';
import 'package:weblibre/features/sync/domain/repositories/sync.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/features/web_search/domain/controllers/sandbox_capture_controller.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/controllers/website_title.dart';
import 'package:weblibre/presentation/hooks/cached_future.dart';
import 'package:weblibre/presentation/utils/list_format_l10n.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

/// Actions on the tab itself.
///
/// [MenuItemType.moreDisclosure] is a position in the item list rather than a
/// row: everything the user placed after it folds away behind a "More" row
/// until it is tapped. Switching the marker off shows the whole section flat,
/// and dragging it decides how much stays in view — which is how the shipped
/// "More: Clone Tab, Export, Pin Shortcut, Fetch Feeds" split survives being
/// user-configurable.
class TabActionsSection extends HookConsumerWidget {
  final String selectedTabId;
  final List<MenuItemEntry> items;

  const TabActionsSection({
    super.key,
    required this.selectedTabId,
    required this.items,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showContainerUi = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (value) => value.containerEntryPointsShown,
      ),
    );
    final containerWayOut = ref.watch(
      hiddenContainerWayOutProvider(selectedTabId, enabled: true),
    );
    final isPrivate = ref.watch(
      tabStateProvider(
        selectedTabId,
      ).select((state) => state?.tabMode is PrivateTabMode),
    );
    final showMore = useState(false);

    // Private tabs cannot be locked, so the row is not offered for one; left
    // out here rather than by the row itself, which would leave a divider.
    final offered = [
      for (final item in items)
        if (!(isPrivate && item.type == MenuItemType.lockTab)) item,
    ];

    // Every item is listed, including the Containers row while containers
    // are hidden: it stays, reduced to its ways out (P5); see
    // _ContainerExpansion.
    final markerIndex = offered.indexWhere(
      (item) => item.type == MenuItemType.moreDisclosure,
    );
    final upfront = markerIndex == -1
        ? offered
        : offered.sublist(0, markerIndex);
    final folded = markerIndex == -1
        ? const <MenuItemEntry>[]
        : offered.sublist(markerIndex + 1);

    // While hidden, the Containers row is only its ways out, each shown when
    // it applies. The "More" row names only what it reveals, so it does not
    // advertise the hidden feature when none of them applies.
    final inContainer = containerWayOut.inContainer;
    final siteAssigned = containerWayOut.siteAssigned;
    bool revealsSomething(MenuItemEntry item) =>
        showContainerUi ||
        item.type != MenuItemType.containers ||
        item.visibleItems.any(
          (row) => switch (row.type) {
            MenuItemType.unassignContainer => inContainer,
            MenuItemType.unassignUrlFromContainer => siteAssigned,
            _ => true,
          },
        );
    final foldedShown = folded.where(revealsSomething).toList();

    return buildMenuCard(
      context,
      children: [
        for (final item in upfront)
          _buildItem(item, showContainerUi: showContainerUi),
        // A marker with nothing behind it would be a "More" row that reveals an
        // empty card, so it only earns its place once something is folded.
        if (foldedShown.isNotEmpty && !showMore.value)
          ListTile(
            leading: const Icon(Icons.more_horiz),
            title: Text(MenuItemType.moreDisclosure.label(context)),
            // The items' own names, not their state ("Lock Tab" for a locked
            // tab too): the line says what is behind the row.
            subtitle: Text(
              _moreSummary(AppLocalizations.of(context), [
                for (final item in foldedShown) item.type.label(context),
              ]),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.expand_more),
            onTap: () => showMore.value = true,
          )
        else
          for (final item in folded)
            _buildItem(item, showContainerUi: showContainerUi),
      ],
    );
  }

  Widget _buildItem(
    MenuItemEntry item, {
    required bool showContainerUi,
  }) => switch (item.type) {
    MenuItemType.containers => _ContainerExpansion(
      selectedTabId: selectedTabId,
      items: item.visibleItems,
      exitsOnly: !showContainerUi,
    ),
    MenuItemType.share => _ShareExpansion(
      selectedTabId: selectedTabId,
      items: item.visibleItems,
    ),
    MenuItemType.cloneTab => _CloneTabExpansion(
      selectedTabId: selectedTabId,
      items: item.visibleItems,
    ),
    MenuItemType.export => _ExportExpansion(
      selectedTabId: selectedTabId,
      items: item.visibleItems,
    ),
    MenuItemType.pinTopSite => _PinTopSiteTile(selectedTabId: selectedTabId),
    MenuItemType.fetchFeeds => _FetchFeedsTile(selectedTabId: selectedTabId),
    MenuItemType.lockTab => _LockTabTile(selectedTabId: selectedTabId),
    MenuItemType.sleepTab => _SleepTabTile(selectedTabId: selectedTabId),
    _ => const SizedBox.shrink(),
  };
}

class _ContainerExpansion extends ConsumerWidget {
  final String selectedTabId;
  final List<MenuItemEntry> items;

  /// Containers are hidden: only the ways out of a container are offered,
  /// as plain rows that show up only when they apply (P5). The guarded rows
  /// are already filtered out of [items].
  final bool exitsOnly;

  const _ContainerExpansion({
    required this.selectedTabId,
    required this.items,
    required this.exitsOnly,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);

    final children = orderMenuChildren(items, {
      MenuItemType.manageContainers: () => buildMenuSubTile(
        l10n.menu_containersManage,
        icon: MdiIcons.folder,
        onTap: () async {
          Navigator.pop(context);
          await const ContainerListRoute().push(context);
        },
      ),
      MenuItemType.assignContainer: () => buildMenuSubTile(
        l10n.menu_containersAssign,
        icon: MdiIcons.folderArrowUpDownOutline,
        onTap: () async {
          final selection = await const ContainerSelectionRoute()
              .push<ContainerSelectionResult?>(context);

          final tabData = ref.read(tabDataRepositoryProvider.notifier);
          switch (selection) {
            case ContainerSelectionSelected(:final containerId):
              final containerData = await ref
                  .read(containerRepositoryProvider.notifier)
                  .getContainerData(containerId);

              if (containerData != null && context.mounted) {
                final tabState = ref.read(tabStateProvider(selectedTabId))!;
                await moveTabResumingFrozen(
                  context,
                  ref.read,
                  tabId: tabState.id,
                  targetId: containerData.id,
                  move: () =>
                      tabData.assignContainer(tabState.id, containerData),
                );
              }
            case ContainerSelectionUnassigned():
              if (!context.mounted) return;
              final tabState = ref.read(tabStateProvider(selectedTabId))!;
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

          if (context.mounted) Navigator.pop(context);
        },
      ),
      MenuItemType.assignUrlToContainer: () =>
          ContainerRelationUnassignedVisibility(
            tabId: selectedTabId,
            child: buildMenuSubTile(
              l10n.menu_containersAssignUrl,
              icon: MdiIcons.webPlus,
              onTap: () async {
                final selection = await const ContainerSelectionRoute()
                    .push<ContainerSelectionResult?>(context);

                if (selection case ContainerSelectionSelected(
                  :final containerId,
                )) {
                  final containerData = await ref
                      .read(containerRepositoryProvider.notifier)
                      .getContainerData(containerId);

                  if (containerData != null) {
                    final tabState = ref.read(tabStateProvider(selectedTabId));
                    final origin = tabState?.url.origin.mapNotNull(Uri.parse);

                    if (origin != null) {
                      await ref
                          .read(containerRepositoryProvider.notifier)
                          .replaceContainer(
                            containerData.copyWith.metadata(
                              containerData.metadata.copyWith.assignedSites([
                                ...?containerData.metadata.assignedSites,
                                origin,
                              ]),
                            ),
                          );
                    }
                  }
                }

                if (context.mounted) Navigator.pop(context);
              },
            ),
          ),
      MenuItemType.unassignUrlFromContainer: () =>
          ContainerRelationAssignedVisibility(
            tabId: selectedTabId,
            child: buildMenuSubTile(
              l10n.menu_containersUnassignUrl,
              icon: MdiIcons.webMinus,
              onTap: () async {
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
                      final updatedSites = containerData.metadata.assignedSites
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

                if (context.mounted) Navigator.pop(context);
              },
            ),
          ),
      MenuItemType.unassignContainer: () => ContainerAssignedVisibility(
        tabId: selectedTabId,
        child: buildMenuSubTile(
          l10n.menu_containersUnassign,
          icon: MdiIcons.folderCancelOutline,
          onTap: () async {
            final tabState = ref.read(tabStateProvider(selectedTabId))!;
            final tabData = ref.read(tabDataRepositoryProvider.notifier);
            await moveTabResumingFrozen(
              context,
              ref.read,
              tabId: tabState.id,
              targetId: null,
              move: () => tabData.unassignContainer(tabState.id),
            );
            if (context.mounted) Navigator.pop(context);
          },
        ),
      ),
    });

    if (exitsOnly) {
      return Column(mainAxisSize: MainAxisSize.min, children: children);
    }

    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        leading: const Icon(MdiIcons.folder),
        title: Text(l10n.menu_containersExpansionTitle),
        children: children,
      ),
    );
  }
}

class _ShareExpansion extends HookConsumerWidget {
  final String selectedTabId;
  final List<MenuItemEntry> items;

  const _ShareExpansion({required this.selectedTabId, required this.items});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(generalSettingsWithDefaultsProvider);
    final catalogRules = ref.watch(
      urlCleanerCatalogServiceProvider.select((value) => value.value),
    );
    final tabState = ref.watch(tabStateProvider(selectedTabId));
    final sandboxSourceUri = ref.watch(
      sandboxSourceUriForTabProvider(tabId: selectedTabId),
    );
    final asleep = ref.watch(isTabAsleepProvider(selectedTabId));
    // Sandbox-captured tabs: every share/copy/QR/cleaner action must operate
    // on the canonical source URL — never the loopback loader.
    final tabUrl = sandboxSourceUri ?? tabState?.url;

    final cleanedUrl = useState<Uri?>(null);
    final cleaner = useUrlCleanerController(
      sourceUrl: (cleanedUrl.value ?? tabUrl)?.toString(),
      rules: catalogRules,
      cleanerEnabled: settings.urlCleanerEnabled,
      allowReferralMarketing: settings.urlCleanerAllowReferralMarketing,
      autoApply: settings.urlCleanerAutoApply,
      getCurrentUrl: () => (cleanedUrl.value ?? tabUrl)?.toString(),
      onApplyCleanedUrl: (cleanedUrlValue) {
        cleanedUrl.value = Uri.parse(cleanedUrlValue);
      },
    );

    void applyCleanUrl() {
      if (cleaner.applyCleanUrl()) {
        ui_helper.showInfoMessage(context, l10n.menu_shareUrlCleaned);
      }
    }

    void applySelectedTrackingRemovals(String previewUrl) {
      if (cleaner.applyPreviewUrl(previewUrl)) {
        ui_helper.showInfoMessage(context, l10n.menu_shareUrlPreviewApplied);
      }
    }

    final effectiveUrl = cleanedUrl.value ?? tabUrl;
    final cleaningHappened = cleanedUrl.value != null;
    final hasActiveTracking = cleaner.result?.removedParams.isNotEmpty ?? false;
    final cleanedTrailing = cleaningHappened
        ? Icon(
            hasActiveTracking
                ? MdiIcons.shieldLinkVariantOutline
                : MdiIcons.shieldLinkVariant,
            size: 18,
            color: Theme.of(context).colorScheme.primary,
          )
        : null;
    final showCleanerTile = tabUrl != null && cleaner.showTile;

    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        leading: const Icon(Icons.share),
        title: Text(l10n.menu_shareExpansionTitle),
        children: [
          if (showCleanerTile)
            UrlCleanerTile(
              result: cleaner.details!,
              currentUrl: effectiveUrl?.toString() ?? '',
              allowReferralMarketing: settings.urlCleanerAllowReferralMarketing,
              onClean: applyCleanUrl,
              onApplySelectedRemovals: applySelectedTrackingRemovals,
            ),
          ...orderMenuChildren(items, {
            MenuItemType.copyAddress: () => buildMenuSubTile(
              l10n.menu_shareCopyAddress,
              icon: MdiIcons.contentCopy,
              trailing: cleanedTrailing,
              onTap: () async {
                await Clipboard.setData(
                  ClipboardData(text: effectiveUrl.toString()),
                );
                if (context.mounted) Navigator.pop(context);
              },
            ),
            MenuItemType.shareScreenshot: () => buildMenuSubTile(
              l10n.menu_shareScreenshot,
              icon: Icons.mobile_screen_share,
              // An asleep tab has no page to take a picture of.
              enabled: !asleep,
              onTap: () async {
                final screenshot = await ref
                    .read(selectedTabSessionProvider)
                    .requestScreenshot();

                final ts = ref.read(tabStateProvider(selectedTabId))!;

                if (screenshot != null) {
                  final file = XFile.fromData(
                    screenshot,
                    mimeType: 'image/png',
                  );

                  await SharePlus.instance.share(
                    ShareParams(files: [file], subject: ts.titleOrAuthority),
                  );
                }

                if (context.mounted) Navigator.pop(context);
              },
            ),
            MenuItemType.shareLink: () => buildMenuSubTile(
              l10n.menu_shareLink,
              icon: Icons.share,
              trailing: cleanedTrailing,
              onTap: () async {
                await SharePlus.instance.share(ShareParams(uri: effectiveUrl));
                if (context.mounted) Navigator.pop(context);
              },
            ),
            MenuItemType.sendToDevice: () =>
                _SendToDeviceExpansion(selectedTabId: selectedTabId),
            MenuItemType.showQrCode: () => buildMenuSubTile(
              l10n.menu_shareShowQrCode,
              icon: Icons.qr_code,
              trailing: cleanedTrailing,
              onTap: () async {
                if (context.mounted) {
                  Navigator.pop(context);
                  await showQrCode(context, effectiveUrl.toString());
                }
              },
            ),
          }),
        ],
      ),
    );
  }
}

class _SendToDeviceExpansion extends ConsumerWidget {
  final String selectedTabId;

  const _SendToDeviceExpansion({required this.selectedTabId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final isAuthenticated = ref.watch(syncIsAuthenticatedProvider);
    final devices = ref.watch(syncDevicesProvider);

    if (!isAuthenticated) return const SizedBox.shrink();

    return Skeletonizer(
      enabled: devices.isLoading && devices.value == null,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.only(left: 56, right: 16),
          leading: const Icon(Icons.send_outlined, size: 20),
          title: Text(
            l10n.menu_sendToDeviceExpansionTitle,
            style: const TextStyle(fontSize: 14),
          ),
          children: devices.when(
            data: (deviceList) {
              final targets = deviceList
                  .where(
                    (device) => !device.isCurrentDevice && device.canSendTab,
                  )
                  .toList(growable: false);

              if (targets.isEmpty) {
                return [
                  ListTile(
                    contentPadding: const EdgeInsets.only(left: 72, right: 16),
                    title: Text(
                      l10n.menu_sendToDeviceNone,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ];
              }

              return targets
                  .map(
                    (device) => ListTile(
                      contentPadding: const EdgeInsets.only(
                        left: 72,
                        right: 16,
                      ),
                      leading: const Icon(Icons.devices_other, size: 18),
                      title: Text(
                        device.displayName,
                        style: const TextStyle(fontSize: 13),
                      ),
                      dense: true,
                      onTap: () async {
                        final tabState = ref.read(
                          tabStateProvider(selectedTabId),
                        );
                        if (tabState == null) return;

                        final sendUrl =
                            ref.read(
                              sandboxSourceUriForTabProvider(
                                tabId: tabState.id,
                              ),
                            ) ??
                            tabState.url;
                        final title = tabState.title.isNotEmpty
                            ? tabState.title
                            : sendUrl.toString();

                        final success = await ref
                            .read(syncRepositoryProvider.notifier)
                            .sendTabToDevice(
                              deviceId: device.deviceId,
                              title: title,
                              url: sendUrl.toString(),
                              private: tabState.tabMode == TabMode.private,
                            );

                        if (context.mounted) {
                          Navigator.pop(context);
                          if (success) {
                            ui_helper.showInfoMessage(
                              context,
                              l10n.menu_sendToDeviceSuccess(device.displayName),
                            );
                          } else {
                            ui_helper.showErrorMessage(
                              context,
                              l10n.menu_sendToDeviceSendFailed,
                            );
                          }
                        }
                      },
                    ),
                  )
                  .toList(growable: false);
            },
            loading: () => [
              ListTile(
                contentPadding: const EdgeInsets.only(left: 72, right: 16),
                leading: const Icon(Icons.devices_other, size: 18),
                title: Text(
                  l10n.menu_sendToDeviceLoading,
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ],
            error: (_, _) => [
              ListTile(
                contentPadding: const EdgeInsets.only(left: 72, right: 16),
                title: Text(
                  l10n.menu_sendToDeviceLoadFailed,
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CloneTabExpansion extends ConsumerWidget {
  final String selectedTabId;
  final List<MenuItemEntry> items;

  const _CloneTabExpansion({required this.selectedTabId, required this.items});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final appColors = AppColors.of(context);

    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        leading: const Icon(MdiIcons.contentDuplicate),
        title: Text(l10n.menu_cloneTabExpansionTitle),
        children: orderMenuChildren(items, {
          MenuItemType.cloneRegularTab: () => buildMenuSubTile(
            l10n.menu_cloneTypeRegular,
            icon: MdiIcons.tab,
            onTap: () async {
              final tabId = await cloneTabAs(
                context,
                ref.read,
                selectedTabId,
                TabMode.regular,
              );
              if (tabId != null && context.mounted) {
                handleBackgroundTabOpened(context, ref, tabId);
                Navigator.pop(context);
              }
            },
          ),
          MenuItemType.clonePrivateTab: () => buildMenuSubTile(
            l10n.menu_cloneTypePrivate,
            icon: MdiIcons.dominoMask,
            iconColor: appColors.privateTabPurple,
            onTap: () async {
              final tabId = await cloneTabAs(
                context,
                ref.read,
                selectedTabId,
                TabMode.private,
              );
              if (tabId != null && context.mounted) {
                handleBackgroundTabOpened(context, ref, tabId);
                Navigator.pop(context);
              }
            },
          ),
          MenuItemType.cloneIsolatedTab: () => buildMenuSubTile(
            l10n.menu_cloneTypeIsolated,
            icon: MdiIcons.snowflake,
            iconColor: appColors.isolatedTabTeal,
            onTap: () async {
              final tabId = await cloneTabAs(
                context,
                ref.read,
                selectedTabId,
                TabMode.newIsolated(),
              );
              if (tabId != null && context.mounted) {
                handleBackgroundTabOpened(context, ref, tabId);
                Navigator.pop(context);
              }
            },
          ),
        }),
      ),
    );
  }
}

class _ExportExpansion extends ConsumerWidget {
  final String selectedTabId;
  final List<MenuItemEntry> items;

  const _ExportExpansion({required this.selectedTabId, required this.items});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    // PDF, PNG and print read the live page, which an asleep tab does not
    // have; Markdown comes from the tab's saved content.
    final asleep = ref.watch(isTabAsleepProvider(selectedTabId));

    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        leading: const Icon(MdiIcons.fileExport),
        title: Text(l10n.menu_exportExpansionTitle),
        children: orderMenuChildren(items, {
          MenuItemType.copyAsMarkdown: () => buildMenuSubTile(
            l10n.menu_exportCopyAsMarkdown,
            // ignore: deprecated_member_use
            icon: MdiIcons.languageMarkdownOutline,
            onTap: () async {
              await _handleMarkdownExport(context, ref, selectedTabId, (
                content,
                fileName,
              ) async {
                await Clipboard.setData(ClipboardData(text: content));
                if (context.mounted) {
                  ui_helper.showInfoMessage(
                    context,
                    l10n.menu_exportMarkdownCopied,
                  );
                }
              }, Text(l10n.menu_exportCopyAsMarkdown));
            },
          ),
          MenuItemType.exportAsMarkdown: () => buildMenuSubTile(
            l10n.menu_exportAsMarkdown,
            // ignore: deprecated_member_use
            icon: MdiIcons.languageMarkdown,
            onTap: () async {
              await _handleMarkdownExport(context, ref, selectedTabId, (
                content,
                fileName,
              ) async {
                await FilePicker.saveFile(
                  fileName: fileName ?? 'page',
                  bytes: utf8.encode(content),
                );
              }, Text(l10n.menu_exportAsMarkdown));
            },
          ),
          MenuItemType.exportAsPdf: () => buildMenuSubTile(
            l10n.menu_exportAsPdf,
            icon: MdiIcons.filePdfBox,
            enabled: !asleep,
            onTap: () async {
              await ref
                  .read(tabSessionProvider(tabId: selectedTabId).notifier)
                  .saveToPdf();
              if (context.mounted) Navigator.pop(context);
            },
          ),
          MenuItemType.exportAsPng: () => buildMenuSubTile(
            l10n.menu_exportAsPng,
            icon: MdiIcons.fileImage,
            enabled: !asleep,
            onTap: () async {
              final screenshot = await ref
                  .read(selectedTabSessionProvider)
                  .requestScreenshot();

              final ts = ref.read(tabStateProvider(selectedTabId))!;

              if (screenshot != null) {
                await FilePicker.saveFile(
                  fileName: '${ts.titleOrAuthority}.png',
                  bytes: screenshot,
                );
              }

              if (context.mounted) Navigator.pop(context);
            },
          ),
          MenuItemType.printPage: () => buildMenuSubTile(
            l10n.menu_exportPrint,
            icon: MdiIcons.printer,
            enabled: !asleep,
            trailing: const KeyboardShortcutHint(BrowserAction.printPage),
            onTap: () async {
              try {
                await ref
                    .read(tabSessionProvider(tabId: selectedTabId).notifier)
                    .printContent();
              } catch (e) {
                if (context.mounted) {
                  ui_helper.showErrorMessage(
                    context,
                    l10n.menu_exportPrintFailed,
                  );
                }
              }
              if (context.mounted) Navigator.pop(context);
            },
          ),
        }),
      ),
    );
  }

  Future<void> _handleMarkdownExport(
    BuildContext context,
    WidgetRef ref,
    String tabId,
    Future<void> Function(String content, String? fileName) shareAction,
    Widget title,
  ) async {
    final tabData = await ref
        .read(tabDataRepositoryProvider.notifier)
        .getTabDataById(tabId);

    if (tabData == null || tabData.fullContentMarkdown.isEmpty) {
      if (context.mounted) Navigator.pop(context);
      return;
    }

    final shouldShowDialog =
        tabData.isProbablyReaderable == true &&
        tabData.extractedContentMarkdown.isNotEmpty;

    if (shouldShowDialog && context.mounted) {
      Navigator.pop(context);
      await showContentSelectionDialog(
        context,
        title: title,
        tabData: tabData,
        shareMarkdownAction: shareAction,
      );
    } else {
      await shareAction(
        tabData.fullContentMarkdown!,
        tabData.title ?? tabData.url?.authority,
      );
      if (context.mounted) Navigator.pop(context);
    }
  }
}

class _PinTopSiteTile extends HookConsumerWidget {
  final String selectedTabId;

  const _PinTopSiteTile({required this.selectedTabId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final tabState = ref.watch(tabStateProvider(selectedTabId));
    final sandboxSourceUri = ref.watch(
      sandboxSourceUriForTabProvider(tabId: selectedTabId),
    );
    final url = sandboxSourceUri ?? tabState?.url;

    final isPinned = useCachedFuture(
      () => url != null
          ? ref.read(topSiteRepositoryProvider.notifier).isPinnedTopSiteUrl(url)
          : Future.value(false),
      [url],
    );

    final pinned = isPinned.data ?? false;

    return ListTile(
      leading: Icon(pinned ? MdiIcons.pinOff : MdiIcons.pin),
      title: Text(
        pinned ? l10n.menu_pinUnpinFromShortcuts : l10n.menu_pinPinToShortcuts,
      ),
      onTap: () async {
        if (tabState == null || url == null) return;
        Navigator.pop(context);
        try {
          if (pinned) {
            await ref
                .read(topSiteRepositoryProvider.notifier)
                .unpinSiteByUrl(url);
            if (context.mounted) {
              ui_helper.showInfoMessage(context, l10n.menu_pinUnpinnedMessage);
            }
          } else {
            await ref
                .read(topSiteRepositoryProvider.notifier)
                .addPinnedSite(title: tabState.titleOrAuthority, url: url);
            if (context.mounted) {
              ui_helper.showInfoMessage(context, l10n.menu_pinPinnedMessage);
            }
          }
        } catch (e) {
          if (context.mounted) {
            ui_helper.showErrorMessage(context, l10n.menu_pinUpdateFailed);
          }
        }
      },
    );
  }
}

/// How many hidden rows the "More" row names before it only counts the rest.
const _moreNamedCount = 3;

/// The "More" row's subtitle: the hidden rows' [names], or the first
/// [_moreNamedCount] of them and how many more, so it stays about one line.
String _moreSummary(AppLocalizations l10n, List<String> names) =>
    names.length <= _moreNamedCount
    ? formatList(l10n, names)
    : l10n.menu_moreDisclosureSummary(
        formatList(l10n, names.take(_moreNamedCount)),
        names.length - _moreNamedCount,
      );

/// The lock row's title for a tab in that state, in the Title Case of the
/// sheet's other rows (the tab menu's [lockTabActionLabel] is not).
String _lockTabTitle(
  AppLocalizations l10n, {
  required bool locked,
  required bool unlockIncomplete,
}) => unlockIncomplete
    ? l10n.menu_retryUnlockTab
    : locked
    ? l10n.menu_unlockTab
    : l10n.menu_lockTab;

/// The sleep row's title, in the Title Case of the sheet's other rows (the
/// tab menu's [sleepTabActionLabel] is not).
String _sleepTabTitle(AppLocalizations l10n, {required bool held}) =>
    held ? l10n.menu_wakeTab : l10n.menu_sleepTab;

/// "Lock Tab" / "Unlock Tab", or, while an unlock did not finish, a retry.
class _LockTabTile extends HookConsumerWidget {
  final String selectedTabId;

  const _LockTabTile({required this.selectedTabId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final isLocked = ref.watch(isTabLockedProvider(selectedTabId));
    final unlockIncomplete = ref.watch(
      isTabUnlockIncompleteProvider(selectedTabId),
    );

    return ListTile(
      leading: Icon(
        lockTabActionIcon(locked: isLocked, unlockIncomplete: unlockIncomplete),
      ),
      title: Text(
        _lockTabTitle(
          l10n,
          locked: isLocked,
          unlockIncomplete: unlockIncomplete,
        ),
      ),
      // Like the sheet's other action rows, no explanation; the subtitle only
      // reports an unlock that did not finish, because that is a state.
      subtitle: unlockIncomplete
          ? Text(l10n.browser_tabUnlockIncompleteMessage)
          : null,
      trailing: unlockIncomplete ? const Icon(Icons.refresh) : null,
      onTap: () async {
        // Reported from the sheet's context: the snackbar outlives the sheet.
        await toggleTabLock(context, ref.read, selectedTabId);
        if (context.mounted) Navigator.pop(context);
      },
    );
  }
}

/// "Put Tab to Sleep", or "Wake Tab" for a tab held asleep.
class _SleepTabTile extends HookConsumerWidget {
  final String selectedTabId;

  const _SleepTabTile({required this.selectedTabId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final held = ref.watch(isTabSleepHeldProvider(selectedTabId));

    return ListTile(
      leading: Icon(sleepTabActionIcon(held: held)),
      title: Text(_sleepTabTitle(l10n, held: held)),
      onTap: () async {
        // Reported from the sheet's context: the snackbar outlives the sheet.
        if (held) {
          await wakeTabFromMenu(context, ref.read, selectedTabId);
        } else {
          await sleepTabsWithConfirmation(context, ref.read, [selectedTabId]);
        }
        if (context.mounted) Navigator.pop(context);
      },
    );
  }
}

class _FetchFeedsTile extends HookConsumerWidget {
  final String selectedTabId;

  const _FetchFeedsTile({required this.selectedTabId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final showFeeds = useState(false);
    // The feeds are found in the page, which an asleep tab does not have.
    final asleep = ref.watch(isTabAsleepProvider(selectedTabId));

    if (!showFeeds.value) {
      return ListTile(
        enabled: !asleep,
        leading: const Icon(Icons.rss_feed),
        title: Text(l10n.menu_fetchFeedsTitle),
        onTap: () {
          showFeeds.value = true;
        },
      );
    }

    // Fetching the feeds is a request to the site: only once asked for.
    return _FetchedFeedsTile(selectedTabId: selectedTabId);
  }
}

class _FetchedFeedsTile extends ConsumerWidget {
  final String selectedTabId;

  const _FetchedFeedsTile({required this.selectedTabId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final feedsAsync = ref.watch(websiteFeedProviderProvider(selectedTabId));

    return feedsAsync.when(
      skipLoadingOnReload: true,
      data: (feeds) {
        if (feeds.value.isEmpty) {
          return ListTile(
            leading: const Icon(Icons.rss_feed_outlined),
            title: Text(l10n.menu_fetchFeedsNone),
            enabled: false,
          );
        }

        return ListTile(
          leading: const Icon(Icons.rss_feed),
          title: Text(l10n.menu_fetchFeedsAvailable),
          trailing: Badge(label: Text(feeds.value!.length.toString())),
          onTap: () async {
            Navigator.pop(context);
            await SelectFeedDialogRoute(
              feedsJson: jsonEncode(
                feeds.value!.map((feed) => feed.toString()).toList(),
              ),
            ).push(context);
          },
        );
      },
      error: (_, _) => const SizedBox.shrink(),
      loading: () => ListTile(
        leading: const Icon(Icons.rss_feed),
        title: Text(l10n.menu_fetchFeedsLoading),
        trailing: const SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }
}

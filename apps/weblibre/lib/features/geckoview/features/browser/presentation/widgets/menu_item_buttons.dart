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

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nullability/nullability.dart';
import 'package:share_plus/share_plus.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_detail_state.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_session.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/dialogs/content_selection_dialog.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/dialogs/qr_code.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/database/definitions.drift.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/tab.dart';
import 'package:weblibre/features/sync/domain/repositories/sync.dart';
import 'package:weblibre/features/web_search/domain/controllers/sandbox_capture_controller.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/hooks/cached_future.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

class ShareMenuItemButton extends HookConsumerWidget {
  const ShareMenuItemButton({super.key, required this.selectedTabId});

  final String? selectedTabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);

    return MenuItemButton(
      leadingIcon: const Icon(Icons.share),
      closeOnActivate: false,
      onPressed: () async {
        final tabState = ref.read(tabStateProvider(selectedTabId))!;
        final shareUrl =
            ref.read(sandboxSourceUriForTabProvider(tabId: tabState.id)) ??
            tabState.url;

        await SharePlus.instance.share(ShareParams(uri: shareUrl));

        if (context.mounted) {
          MenuController.maybeOf(context)?.close();
        }
      },
      child: Text(l10n.browser_shareLink),
    );
  }
}

class ShowQrCodeMenuItemButton extends HookConsumerWidget {
  const ShowQrCodeMenuItemButton({super.key, required this.selectedTabId});

  final String? selectedTabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);

    return MenuItemButton(
      leadingIcon: const Icon(Icons.qr_code),
      closeOnActivate: false,
      onPressed: () async {
        final tabState = ref.read(tabStateProvider(selectedTabId))!;
        final qrUrl =
            ref.read(sandboxSourceUriForTabProvider(tabId: tabState.id)) ??
            tabState.url;

        await showQrCode(context, qrUrl.toString());

        if (context.mounted) {
          MenuController.maybeOf(context)?.close();
        }
      },
      child: Text(l10n.browser_showQrCode),
    );
  }
}

class SaveToPdfMenuItemButton extends HookConsumerWidget {
  const SaveToPdfMenuItemButton({super.key, required this.selectedTabId});

  final String? selectedTabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Reads the page, which an asleep tab does not have until it is woken.
    final asleep = ref.watch(isTabAsleepProvider(selectedTabId));
    final l10n = AppLocalizations.of(context);

    return MenuItemButton(
      leadingIcon: const Icon(MdiIcons.filePdfBox),
      closeOnActivate: false,
      onPressed: asleep
          ? null
          : () async {
              await ref
                  .read(tabSessionProvider(tabId: selectedTabId).notifier)
                  .saveToPdf();

              if (context.mounted) {
                MenuController.maybeOf(context)?.close();
              }
            },
      child: Text(l10n.browser_exportAsPdf),
    );
  }
}

class PrintMenuItemButton extends HookConsumerWidget {
  const PrintMenuItemButton({super.key, required this.selectedTabId});

  final String? selectedTabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Reads the page, which an asleep tab does not have until it is woken.
    final asleep = ref.watch(isTabAsleepProvider(selectedTabId));
    final l10n = AppLocalizations.of(context);

    return MenuItemButton(
      leadingIcon: const Icon(MdiIcons.printer),
      closeOnActivate: false,
      onPressed: asleep
          ? null
          : () async {
              try {
                await ref
                    .read(tabSessionProvider(tabId: selectedTabId).notifier)
                    .printContent();
              } catch (e) {
                if (context.mounted) {
                  ui_helper.showErrorMessage(
                    context,
                    l10n.browser_failedToPrintPage,
                  );
                }
              }

              if (context.mounted) {
                MenuController.maybeOf(context)?.close();
              }
            },
      child: Text(l10n.browser_print),
    );
  }
}

class ShareMarkdownActionMenuItemButton extends HookConsumerWidget {
  const ShareMarkdownActionMenuItemButton({
    super.key,
    required this.selectedTabId,
    required this.icon,
    required this.title,
    required this.shareMarkdownAction,
  });

  final String selectedTabId;
  final Widget icon;
  final Widget title;
  final Future<void> Function(String content, String? fileName)
  shareMarkdownAction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MenuItemButton(
      leadingIcon: icon,
      closeOnActivate: false,
      onPressed: () => _handleShare(context, ref),
      child: title,
    );
  }

  Future<void> _handleShare(BuildContext context, WidgetRef ref) async {
    final tabData = await ref
        .read(tabDataRepositoryProvider.notifier)
        .getTabDataById(selectedTabId);

    if (tabData == null || tabData.fullContentMarkdown.isEmpty) {
      if (context.mounted) {
        MenuController.maybeOf(context)?.close();
      }
      return;
    }

    final shouldShowDialog =
        tabData.isProbablyReaderable == true &&
        tabData.extractedContentMarkdown.isNotEmpty;

    if (shouldShowDialog && context.mounted) {
      await _showContentSelectionDialog(context, tabData);
    } else {
      await shareMarkdownAction(
        tabData.fullContentMarkdown!,
        tabData.title ?? tabData.url?.authority,
      );
    }

    if (context.mounted) {
      MenuController.maybeOf(context)?.close();
    }
  }

  Future<void> _showContentSelectionDialog(
    BuildContext context,
    TabData tabData,
  ) async {
    await showContentSelectionDialog(
      context,
      title: title,
      tabData: tabData,
      shareMarkdownAction: shareMarkdownAction,
    );
  }
}

class ShareScreenshotMenuItemButton extends HookConsumerWidget {
  const ShareScreenshotMenuItemButton({super.key, required this.selectedTabId});

  final String? selectedTabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Reads the page, which an asleep tab does not have until it is woken.
    final asleep = ref.watch(isTabAsleepProvider(selectedTabId));
    final l10n = AppLocalizations.of(context);

    return MenuItemButton(
      leadingIcon: const Icon(Icons.mobile_screen_share),
      closeOnActivate: false,
      onPressed: asleep
          ? null
          : () async {
              final screenshot = await ref
                  .read(selectedTabSessionProvider)
                  .requestScreenshot();

              final tabState = ref.read(tabStateProvider(selectedTabId))!;

              if (screenshot != null) {
                final file = XFile.fromData(screenshot, mimeType: 'image/png');

                await SharePlus.instance.share(
                  ShareParams(
                    files: [file],
                    subject: tabState.titleOrAuthority,
                  ),
                );
              }

              if (context.mounted) {
                MenuController.maybeOf(context)?.close();
              }
            },
      child: Text(l10n.browser_shareScreenshot),
    );
  }
}

class ExportScreenshotMenuItemButton extends HookConsumerWidget {
  const ExportScreenshotMenuItemButton({
    super.key,
    required this.selectedTabId,
  });

  final String? selectedTabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Reads the page, which an asleep tab does not have until it is woken.
    final asleep = ref.watch(isTabAsleepProvider(selectedTabId));
    final l10n = AppLocalizations.of(context);

    return MenuItemButton(
      leadingIcon: const Icon(MdiIcons.fileImage),
      closeOnActivate: false,
      onPressed: asleep
          ? null
          : () async {
              final screenshot = await ref
                  .read(selectedTabSessionProvider)
                  .requestScreenshot();

              final tabState = ref.read(tabStateProvider(selectedTabId))!;

              if (screenshot != null) {
                await FilePicker.saveFile(
                  fileName: '${tabState.titleOrAuthority}.png',
                  bytes: screenshot,
                );
              }

              if (context.mounted) {
                MenuController.maybeOf(context)?.close();
              }
            },
      child: Text(l10n.browser_exportAsPng),
    );
  }
}

class OpenInAppMenuItemButton extends HookConsumerWidget {
  const OpenInAppMenuItemButton({super.key, required this.selectedTabId});

  static final _service = GeckoAppLinksService();

  final String? selectedTabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabState = ref.watch(tabStateProvider(selectedTabId));
    final url = tabState?.url;
    final appLink = useCachedFuture(
      // ignore: discarded_futures useFuture
      () => url != null ? _service.resolveAppLink(url) : Future.value(null),
      [url],
    );

    final target = appLink.data;
    if (target == null) {
      return const SizedBox.shrink();
    }

    final l10n = AppLocalizations.of(context);
    final appName = target.appName;

    return MenuItemButton(
      leadingIcon: const Icon(Icons.open_in_new),
      closeOnActivate: false,
      child: Text(
        appName != null
            ? l10n.browser_openInNamedApp(appName)
            : l10n.browser_openInApp,
      ),
      onPressed: () async {
        if (url == null) return;

        final success = await _service.launchAppLink(url);

        if (success && context.mounted) {
          MenuController.maybeOf(context)?.close();
        }
      },
    );
  }
}

class CopyAddressMenuItemButton extends HookConsumerWidget {
  const CopyAddressMenuItemButton({super.key, required this.selectedTabId});

  final String? selectedTabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);

    return MenuItemButton(
      leadingIcon: const Icon(MdiIcons.contentCopy),
      closeOnActivate: false,
      child: Text(l10n.browser_copyAddress),
      onPressed: () async {
        final tabState = ref.read(tabStateProvider(selectedTabId))!;
        final copyUrl =
            ref.read(sandboxSourceUriForTabProvider(tabId: tabState.id)) ??
            tabState.url;

        await Clipboard.setData(ClipboardData(text: copyUrl.toString()));

        if (context.mounted) {
          MenuController.maybeOf(context)?.close();
        }
      },
    );
  }
}

class SendTabToDeviceMenuItemButton extends ConsumerWidget {
  final String? selectedTabId;

  const SendTabToDeviceMenuItemButton({super.key, required this.selectedTabId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAuthenticated = ref.watch(syncIsAuthenticatedProvider);

    final tabId = selectedTabId;
    if (tabId == null || !isAuthenticated) {
      return const SizedBox.shrink();
    }

    // The device list is only loaded while there is a tab to send.
    return _SendTabToDeviceSubmenu(selectedTabId: tabId);
  }
}

class _SendTabToDeviceSubmenu extends ConsumerWidget {
  final String selectedTabId;

  const _SendTabToDeviceSubmenu({required this.selectedTabId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final devices = ref.watch(syncDevicesProvider);

    return Skeletonizer(
      enabled: devices.isLoading && devices.value == null,
      child: SubmenuButton(
        leadingIcon: const Icon(Icons.send_outlined),
        menuChildren: devices.when(
          data: (deviceList) {
            final targets = deviceList
                .where((device) => !device.isCurrentDevice && device.canSendTab)
                .toList(growable: false);

            if (targets.isEmpty) {
              return [
                MenuItemButton(child: Text(l10n.browser_noTargetDevices)),
              ];
            }

            return targets
                .map((device) {
                  return MenuItemButton(
                    closeOnActivate: false,
                    leadingIcon: const Icon(Icons.devices_other),
                    child: Text(device.displayName),
                    onPressed: () async {
                      final tabState = ref.read(
                        tabStateProvider(selectedTabId),
                      );
                      if (tabState == null) {
                        return;
                      }

                      final sendUrl =
                          ref.read(
                            sandboxSourceUriForTabProvider(tabId: tabState.id),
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
                        if (success) {
                          ui_helper.showInfoMessage(
                            context,
                            l10n.browser_sentTabToDevice(device.displayName),
                          );
                        } else {
                          ui_helper.showErrorMessage(
                            context,
                            l10n.browser_failedToSendTab,
                          );
                        }

                        MenuController.maybeOf(context)?.close();
                      }
                    },
                  );
                })
                .toList(growable: false);
          },
          loading: () => [
            MenuItemButton(
              leadingIcon: const Icon(Icons.devices_other),
              child: Text(l10n.browser_loadingDevices),
            ),
          ],
          error: (_, _) => [
            MenuItemButton(child: Text(l10n.browser_failedToLoadDevices)),
          ],
        ),
        child: Text(l10n.browser_sendToDevice),
      ),
    );
  }
}

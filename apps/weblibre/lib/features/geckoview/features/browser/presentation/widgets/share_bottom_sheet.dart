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

import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:weblibre/core/design/display_features.dart';
import 'package:weblibre/features/geckoview/domain/providers/selected_tab.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_session.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/dialogs/qr_code.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/domain/entities/url_cleaner_result.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/domain/services/url_cleaner_catalog_service.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/domain/services/url_cleaner_service.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/presentation/dialogs/tracking_details_dialog.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/presentation/hooks/url_cleaner_controller.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/sync/domain/repositories/sync.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/features/web_search/domain/controllers/sandbox_capture_controller.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/hooks/cached_future.dart';
import 'package:weblibre/presentation/widgets/sheet_snack_bar_host.dart';
import 'package:weblibre/presentation/widgets/uri_breadcrumb.dart';
import 'package:weblibre/presentation/widgets/url_icon.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

Future<void> showShareBottomSheet(
  BuildContext context, {
  required String selectedTabId,
}) {
  return showAppBottomSheet(
    context: context,
    anchorPoint: preferredAnchorPoint(MediaQuery.of(context)),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (context) => ShareBottomSheet(selectedTabId: selectedTabId),
  );
}

class ShareBottomSheet extends HookConsumerWidget {
  final String selectedTabId;

  const ShareBottomSheet({super.key, required this.selectedTabId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(generalSettingsWithDefaultsProvider);
    final catalogRules = ref.watch(
      urlCleanerCatalogServiceProvider.select((value) => value.value),
    );

    final rawTabUrl = ref.watch(
      tabStateProvider(selectedTabId).select((v) => v?.url),
    );
    final sandboxSourceUri = ref.watch(
      sandboxSourceUriForTabProvider(tabId: selectedTabId),
    );
    // For sandbox-captured tabs every share/copy/QR/cleaner action must
    // operate on the canonical source URL — never the loopback loader.
    final tabUrl = sandboxSourceUri ?? rawTabUrl;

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
        ui_helper.showInfoMessage(context, l10n.browser_urlCleaned);
      }
    }

    void applySelectedTrackingRemovals(String previewUrl) {
      if (cleaner.applyPreviewUrl(previewUrl)) {
        ui_helper.showInfoMessage(context, l10n.browser_urlPreviewApplied);
      }
    }

    final effectiveUrl = cleanedUrl.value ?? tabUrl;
    final cleaningHappened = cleanedUrl.value != null;
    final hasActiveTracking = cleaner.result?.removedParams.isNotEmpty ?? false;
    final trackingStatusTrailing = cleaningHappened
        ? Icon(
            hasActiveTracking
                ? MdiIcons.shieldLinkVariantOutline
                : MdiIcons.shieldLinkVariant,
            size: 18,
            color: Theme.of(context).colorScheme.primary,
          )
        : null;
    final showCleanerTile = tabUrl != null && cleaner.showTile;
    // A screenshot is taken of the engine view, which only ever renders the
    // selected tab, so it would show a different page for any other tab (the
    // sheet can be opened for one from its card in the tab view).
    final canShareScreenshot = ref.watch(selectedTabProvider) == selectedTabId;

    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header with URL and tracking status
            _ShareHeader(
              url: effectiveUrl,
              cleanerResult: showCleanerTile ? cleaner.details : null,
              allowReferralMarketing: settings.urlCleanerAllowReferralMarketing,
              onClean: applyCleanUrl,
              onApplySelectedRemovals: applySelectedTrackingRemovals,
            ),

            // Copy Address
            ListTile(
              leading: const Icon(MdiIcons.contentCopy),
              title: Text(l10n.browser_copyAddress),
              trailing: trackingStatusTrailing,
              onTap: () async {
                await Clipboard.setData(
                  ClipboardData(text: effectiveUrl.toString()),
                );
                if (context.mounted) Navigator.pop(context);
              },
            ),

            // Open in App (conditional)
            _OpenInAppTile(selectedTabId: selectedTabId),

            // Share Screenshot
            if (canShareScreenshot)
              ListTile(
                leading: const Icon(Icons.mobile_screen_share),
                title: Text(l10n.browser_shareScreenshot),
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

            // Share Link
            ListTile(
              leading: const Icon(Icons.share),
              title: Text(l10n.browser_shareLink),
              trailing: trackingStatusTrailing,
              onTap: () async {
                await SharePlus.instance.share(ShareParams(uri: effectiveUrl));
                if (context.mounted) Navigator.pop(context);
              },
            ),

            // Send To Device (conditional)
            _SendToDeviceTile(selectedTabId: selectedTabId),

            // Show QR Code
            ListTile(
              leading: const Icon(Icons.qr_code),
              title: Text(l10n.browser_showQrCode),
              trailing: trackingStatusTrailing,
              onTap: () async {
                if (context.mounted) {
                  Navigator.pop(context);
                  await showQrCode(context, effectiveUrl.toString());
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ShareHeader extends StatelessWidget {
  final Uri? url;
  final UrlCleanerResult? cleanerResult;
  final bool allowReferralMarketing;
  final VoidCallback? onClean;
  final ValueChanged<String>? onApplySelectedRemovals;

  const _ShareHeader({
    required this.url,
    required this.allowReferralMarketing,
    this.cleanerResult,
    this.onClean,
    this.onApplySelectedRemovals,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final hasTappableDetails = cleanerResult?.removedParams.isNotEmpty ?? false;

    // Mirrors UrlCleanerTile: the header reports what the URL in hand still
    // carries, so a partially cleaned URL keeps showing the warning.
    final progress = cleanerResult == null
        ? null
        : urlCleanerProgress(url?.toString() ?? '', cleanerResult!);
    final paramCount = progress?.remaining.length ?? 0;
    final hasTracking = paramCount > 0;
    final urlWasCleaned = progress?.isFullyCleaned ?? false;

    return InkWell(
      onTap: hasTappableDetails
          ? () {
              showDialog(
                context: context,
                anchorPoint: preferredAnchorPoint(MediaQuery.of(context)),
                builder: (context) => TrackingDetailsDialog(
                  currentUrl: url.toString(),
                  result: cleanerResult!,
                  allowReferralMarketing: allowReferralMarketing,
                  onApplySelectedRemovals: onApplySelectedRemovals,
                ),
              );
            }
          : null,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (url != null)
                    // Wrapped with the query: that is what the cleaner
                    // changes, and what the highlight below says changed.
                    UriBreadcrumb(
                      uri: url!,
                      // Opening a menu never looks a site up, the
                      // selected tab's site may be a private one (#739).
                      icon: UrlIcon([url!], iconSize: 20, cacheOnly: true),
                      showHttpScheme: false,
                      showQuery: true,
                      wrap: true,
                      maxLines: 4,
                      style: TextStyle(
                        color: urlWasCleaned
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                      ),
                    )
                  else
                    const SizedBox.shrink(),
                  const SizedBox(height: 4),
                  if (hasTracking)
                    Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 14,
                          color: colorScheme.error,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          l10n.browser_trackingParametersDetected(paramCount),
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.error,
                          ),
                        ),
                      ],
                    )
                  else if (urlWasCleaned)
                    Row(
                      children: [
                        Icon(
                          MdiIcons.checkCircle,
                          size: 14,
                          color: colorScheme.primary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          l10n.browser_linkIsClean,
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            if (hasTracking && onClean != null)
              IconButton.filledTonal(
                onPressed: onClean,
                icon: const Icon(MdiIcons.linkVariantRemove),
                tooltip: l10n.browser_removeTrackingTooltip,
              ),
          ],
        ),
      ),
    );
  }
}

class _OpenInAppTile extends HookConsumerWidget {
  final String selectedTabId;

  static final _service = GeckoAppLinksService();

  const _OpenInAppTile({required this.selectedTabId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabState = ref.watch(tabStateProvider(selectedTabId));
    final url = tabState?.url;
    final appLink = useCachedFuture(
      () => url != null ? _service.resolveAppLink(url) : Future.value(null),
      [url],
    );

    final target = appLink.data;
    if (target == null) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context);
    final appName = target.appName;

    return ListTile(
      leading: const Icon(Icons.open_in_new),
      title: Text(
        appName != null
            ? l10n.browser_openInNamedApp(appName)
            : l10n.browser_openInApp,
      ),
      onTap: () async {
        if (url == null) return;
        final success = await _service.launchAppLink(url);
        if (success && context.mounted) Navigator.pop(context);
      },
    );
  }
}

class _SendToDeviceTile extends ConsumerWidget {
  final String selectedTabId;

  const _SendToDeviceTile({required this.selectedTabId});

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
          leading: const Icon(Icons.send_outlined),
          title: Text(l10n.browser_sendToDevice),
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
                    title: Text(l10n.browser_noTargetDevices),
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
                      title: Text(device.displayName),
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
                              l10n.browser_sentTabToDevice(device.displayName),
                            );
                          } else {
                            ui_helper.showErrorMessage(
                              context,
                              l10n.browser_failedToSendTab,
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
                title: Text(l10n.browser_loadingDevices),
              ),
            ],
            error: (_, _) => [
              ListTile(
                contentPadding: const EdgeInsets.only(left: 72, right: 16),
                title: Text(l10n.browser_failedToLoadDevices),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

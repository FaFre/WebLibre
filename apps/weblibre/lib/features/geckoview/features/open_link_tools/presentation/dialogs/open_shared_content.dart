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

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_material_design_icons/flutter_material_design_icons.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart'
    show GeckoAppLinksService;
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/design/app_colors.dart';
import 'package:weblibre/core/design/display_features.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/extensions/uri.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_container_selection.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/history/domain/services/history_exclusion_replication.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/domain/entities/opened_tab_back.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/domain/entities/shared_content_opened.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/domain/services/url_cleaner_catalog_service.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/domain/services/url_unshortener_service.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/presentation/controllers/open_shared_content_unshorten_controller.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/presentation/hooks/url_cleaner_controller.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/presentation/widgets/attribution_link.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/presentation/widgets/url_cleaner_tile.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/animated_tab_type_switcher.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/isolation_context.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_selection_result.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/selected_container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/utils/container_actions.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/widgets/compact_container_selector.dart';
import 'package:weblibre/features/share_intent/domain/entities/intent_container_mode.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/hooks/cached_future.dart';
import 'package:weblibre/presentation/hooks/debouncer.dart';
import 'package:weblibre/presentation/utils/localized_spans.dart';
import 'package:weblibre/utils/form_validators.dart';
import 'package:weblibre/utils/ui_helper.dart';

/// The "open in..." sheet: a link, file or bookmark opened in a tab of the
/// chosen kind, a Custom Tab or another app. Closes with what it opened
/// ([SharedContentOpened]), or null when dismissed.
class OpenSharedContent extends HookConsumerWidget {
  final Uri sharedUrl;

  /// [sharedUrl] as it was handed over, for a file: shown as it is, and
  /// opened by it while the field still holds it (`SharedUrl.verbatimUrl`).
  final String? verbatimUrl;

  final String? contextId;
  final IntentContainerMode containerMode;

  /// What back does in the tab it opens once the page history runs out.
  final OpenedTabBack back;

  /// Whether it asks about one of the user's bookmarks, which may be any
  /// address the browser opens: the scheme decides whether it needs a host
  /// (`about:memory` does not). A link another app sent needs one.
  final bool bookmark;

  /// Whether the selected container stays the first choice for a site
  /// assigned to another container, until the user picks one: the search
  /// screen it was asked from would have opened the page there.
  final bool keepSelectedContainer;

  static final _appLinksService = GeckoAppLinksService();

  const OpenSharedContent({
    super.key,
    required this.sharedUrl,
    this.verbatimUrl,
    this.contextId,
    this.containerMode = IntentContainerMode.useSelected,
    this.back = OpenedTabBack.leaveApp,
    this.bookmark = false,
    this.keepSelectedContainer = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final formKey = useMemoized(() => GlobalKey<FormState>());
    final textController = useTextEditingController(
      text: verbatimUrl ?? sharedUrl.toString(),
    );
    final appColors = AppColors.of(context);

    final globalSelectedContainer = ref.watch(
      selectedContainerDataProvider.select((value) => value.value),
    );
    final selectedContainer = useState<ContainerData?>(
      containerMode == IntentContainerMode.useSelected
          ? globalSelectedContainer
          : null,
    );
    final containerSelectionTouched = useRef(false);
    // Set from the moment "Resume and open?" is asked until the open it
    // confirmed has run (`openUnlessContainerRefuses`): one prompt per sheet.
    // A tap on either open button meanwhile does nothing.
    final resumingFrozen = useRef(false);
    final defaultTabType = ref.read(
      generalSettingsWithDefaultsProvider.select(
        (value) => value.effectiveDefaultCreateTabType,
      ),
    );

    // If the intent carried an isolated context, preselect the isolated tab
    // type and preserve the existing context id so opening doesn't mint a
    // fresh one.
    final carriedIsolatedContextId = useMemoized(
      () => isIsolatedContextId(contextId) ? contextId : null,
      [contextId],
    );

    final selectedTabType = useState(
      carriedIsolatedContextId != null ? TabType.isolated : defaultTabType,
    );

    TabMode resolveTabMode() {
      if (selectedTabType.value == TabType.isolated &&
          carriedIsolatedContextId != null) {
        return TabMode.isolated(carriedIsolatedContextId);
      }
      return TabMode.fromTabType(selectedTabType.value);
    }

    final settings = ref.watch(generalSettingsWithDefaultsProvider);
    final catalogRules = ref.watch(
      urlCleanerCatalogServiceProvider.select((value) => value.value),
    );
    final supportedShortenerHosts = ref.watch(
      urlUnshortenerServiceProvider.select((value) => value.value),
    );

    final currentUrl = useValueListenable(textController).text;

    // Debounce the URL to avoid running expensive operations on every keystroke.
    final debouncedUrl = useState(currentUrl);
    final debouncer = useDebouncer(const Duration(milliseconds: 300));
    useEffect(() {
      debouncer.eventOccured(() => debouncedUrl.value = currentUrl);
      return null;
    }, [currentUrl]);

    final parsedDebouncedUrl = parseValidatedUrl(
      debouncedUrl.value,
      eagerParsing: false,
    );

    final selectionUrlKey =
        parsedDebouncedUrl != null &&
            parsedDebouncedUrl.hasAuthority &&
            parsedDebouncedUrl.isHttpOrHttps
        ? parsedDebouncedUrl.toString()
        : null;

    useEffect(
      () {
        if (containerSelectionTouched.value) {
          return null;
        }

        var cancelled = false;

        unawaited(
          Future(() async {
            ContainerData? resolved;
            final containerRepo = ref.read(
              containerRepositoryProvider.notifier,
            );

            // Priority: explicit intent container (PWA shortcut) > site
            // assignment for the URL > mode default.
            if (containerMode == IntentContainerMode.specific &&
                contextId != null &&
                !isIsolatedContextId(contextId)) {
              resolved = await containerRepo.getContainerByContextualIdentity(
                contextId!,
              );
            } else {
              if (selectionUrlKey != null && !keepSelectedContainer) {
                final siteAssignedId = await containerRepo
                    .siteAssignedContainerId(Uri.parse(selectionUrlKey));
                if (siteAssignedId != null) {
                  resolved = await containerRepo.getContainerData(
                    siteAssignedId,
                  );
                }
              }

              resolved ??= switch (containerMode) {
                IntentContainerMode.useSelected => globalSelectedContainer,
                IntentContainerMode.unassigned ||
                IntentContainerMode.specific => null,
              };
            }

            if (cancelled ||
                !context.mounted ||
                containerSelectionTouched.value) {
              return;
            }

            selectedContainer.value = resolved;
          }),
        );

        return () {
          cancelled = true;
        };
      },
      [
        containerMode,
        contextId,
        selectionUrlKey,
        globalSelectedContainer,
        keepSelectedContainer,
      ],
    );

    final appLink = useCachedFuture(
      // ignore: discarded_futures useFuture
      () => parsedDebouncedUrl != null
          ? _appLinksService.resolveAppLink(parsedDebouncedUrl)
          : Future.value(null),
      [parsedDebouncedUrl],
    );

    final shouldShowUnshortenerTile =
        settings.unshortenerEnabled &&
        ref
            .read(urlUnshortenerServiceProvider.notifier)
            .isSupportedShortenerUrl(
              debouncedUrl.value,
              supportedShortenerHosts ?? const <String>{},
            );

    final unshortenState = ref.watch(
      openSharedContentUnshortenControllerProvider,
    );
    final cleaner = useUrlCleanerController(
      // Avoid expensive matching work on every keystroke.
      sourceUrl: debouncedUrl.value,
      rules: catalogRules,
      cleanerEnabled: settings.urlCleanerEnabled,
      allowReferralMarketing: settings.urlCleanerAllowReferralMarketing,
      autoApply: settings.urlCleanerAutoApply,
      getCurrentUrl: () => textController.text,
      onApplyCleanedUrl: (cleanedUrl) {
        textController.text = cleanedUrl;
      },
    );

    void applyCleanUrl() {
      if (cleaner.applyCleanUrl()) {
        showInfoMessage(context, l10n.openLinkTools_urlCleanedMessage);
      }
    }

    void applySelectedTrackingRemovals(String previewUrl) {
      if (cleaner.applyPreviewUrl(previewUrl)) {
        showInfoMessage(context, l10n.openLinkTools_urlPreviewAppliedMessage);
      }
    }

    // Closes the sheet with what it [opened] once that is open, unless it was
    // dismissed meanwhile: a dismissed sheet stays mounted through its exit
    // animation, and popping then would close the screen under it.
    void closeIfCurrent(
      ModalRoute<Object?>? route,
      SharedContentOpened opened,
    ) {
      if (context.mounted && (route?.isCurrent ?? false)) context.pop(opened);
    }

    // The file as it was handed over, while the field holds it unedited; an
    // edited address opens as parsed, like any typed one.
    String? unchangedVerbatimUrl() =>
        textController.text == verbatimUrl ? verbatimUrl : null;

    // Opens with [open], asking to resume a frozen container that refuses
    // it (`openUnlessContainerRefuses`). Opened again after the Resume only
    // while the sheet is still the current route: dismissed, it opens
    // nothing.
    Future<T?> openUnlessRefused<T>(
      ModalRoute<Object?>? route,
      Future<T> Function() open,
    ) => openUnlessContainerRefuses(
      context,
      ref.read,
      open,
      stillWanted: () => context.mounted && (route?.isCurrent ?? false),
      resuming: resumingFrozen,
    );

    Future<void> openTab(TabMode tabMode) async {
      if (resumingFrozen.value) return;
      if (formKey.currentState?.validate() == true) {
        final parsedUrl = parseValidatedUrl(
          textController.text,
          eagerParsing: false,
        );
        if (parsedUrl == null) {
          return;
        }

        // Fixed at the tap and read before the awaits: a retry after
        // "Resume and open" opens what the user confirmed, though the sheet
        // can be edited while the Resume runs.
        final route = ModalRoute.of(context);
        final tabs = ref.read(tabRepositoryProvider.notifier);
        final verbatim = unchangedVerbatimUrl();
        final container = selectedContainer.value;
        final containerSelection = container == null
            ? const TabContainerSelection.unassigned()
            : TabContainerSelection.specific(container);

        final tabId = await openUnlessRefused(
          route,
          () => tabs.addTab(
            url: parsedUrl,
            verbatimUrl: verbatim,
            tabMode: tabMode,
            containerSelection: containerSelection,
            launchedFromIntent: back == OpenedTabBack.leaveApp,
            onBackBehavior: back == OpenedTabBack.browserHome
                ? const ReturnToBrowserHomeTabBackBehavior()
                : null,
            selectTab: true,
          ),
        );

        if (tabId != null) closeIfCurrent(route, SharedContentOpened.tab);
      }
    }

    Future<void> openCustomTab(TabMode tabMode) async {
      if (resumingFrozen.value) return;
      if (formKey.currentState?.validate() == true) {
        final parsedUrl = parseValidatedUrl(
          textController.text,
          eagerParsing: false,
        );
        if (parsedUrl == null) {
          return;
        }

        final container = selectedContainer.value;
        final contextId = tabMode is IsolatedTabMode
            ? tabMode.isolationContextId
            : container?.metadata.contextualIdentity;
        final containerIds = [?container?.id];
        // Read before the awaits, which this sheet may not outlive.
        final route = ModalRoute.of(context);
        final tabs = ref.read(tabRepositoryProvider.notifier);
        final exclusions = ref.read(
          historyExclusionGenerationsProvider.notifier,
        );

        // Opens the window, unless the sheet was dismissed meanwhile: then
        // nothing opens. Asked last before the launch, as a dismissed sheet
        // stays mounted through its exit animation.
        // Read with [parsedUrl], which the field may no longer hold once
        // the custom tab is launched.
        final verbatim = unchangedVerbatimUrl();

        Future<String?> launch() => exclusions.openCustomTab(
          url: parsedUrl,
          verbatimUrl: verbatim,
          private: tabMode is PrivateTabMode,
          contextId: contextId,
          containerIds: containerIds,
          stillWanted: () => context.mounted && (route?.isCurrent ?? false),
        );

        // Either way under the container's membership gate, so a deletion
        // finds the window. An isolated one brings a new isolation context,
        // held by native and routed by its container, if any, before it
        // loads.
        final opened = await openUnlessRefused(
          route,
          () => tabMode is IsolatedTabMode
              ? tabs.openIsolatedCustomTab(
                  contextId!,
                  container,
                  launch: launch,
                )
              : tabs.openCustomTabIn(container, (_) => launch()),
        );
        if (opened != null) {
          closeIfCurrent(route, SharedContentOpened.other);
        }
      }
    }

    Future<void> openInApp() async {
      if (formKey.currentState?.validate() == true) {
        final uri = parseValidatedUrl(textController.text, eagerParsing: false);
        if (uri == null) return;

        final route = ModalRoute.of(context);
        final success = await _appLinksService.launchAppLink(uri);

        if (success) {
          closeIfCurrent(route, SharedContentOpened.other);
        } else if (context.mounted) {
          showErrorMessage(context, l10n.openLinkTools_couldNotOpenInApp);
        }
      }
    }

    return SafeArea(
      child: Form(
        key: formKey,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            MediaQuery.of(context).viewInsets.bottom + 16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.openLinkTools_openLinkTitle,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: textController,
                keyboardType: TextInputType.url,
                minLines: 1,
                maxLines: 10,
                validator: (value) {
                  return validateUrl(
                    value,
                    eagerParsing: false,
                    l10n: l10n,
                    // The parser's scheme policy still asks a host of the
                    // schemes that need one.
                    requireAuthority: !bookmark,
                  );
                },
              ),
              const SizedBox(height: 8),
              // URL Cleaner tile
              if (settings.urlCleanerEnabled && cleaner.result != null) ...[
                if (cleaner.result!.blocked)
                  ListTile(
                    leading: Icon(
                      MdiIcons.alertCircle,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    title: Text(l10n.openLinkTools_urlBlockedByClearUrls),
                    dense: true,
                  )
                else if (cleaner.showTile)
                  UrlCleanerTile(
                    result: cleaner.details!,
                    currentUrl: currentUrl,
                    allowReferralMarketing:
                        settings.urlCleanerAllowReferralMarketing,
                    onClean: applyCleanUrl,
                    onApplySelectedRemovals: applySelectedTrackingRemovals,
                  ),
              ],
              // Unshortener UI
              if (shouldShowUnshortenerTile) ...[
                if (unshortenState != null)
                  unshortenState.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.symmetric(vertical: 4),
                      child: LinearProgressIndicator(),
                    ),
                    error: (error, _) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        l10n.openLinkTools_unshortenFailedWithError('$error'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    data: (result) {
                      if (!result.success) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            l10n.openLinkTools_unshortenFailedWithError(
                              '${result.error}',
                            ),
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                              fontSize: 12,
                            ),
                          ),
                        );
                      }
                      final remaining = result.remainingCalls;
                      final limit = result.usageCount;
                      if (remaining != null &&
                          limit != null &&
                          limit > 0 &&
                          remaining < limit ~/ 2) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            l10n.openLinkTools_unshortenRemainingCalls(
                              remaining,
                              limit,
                            ),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        );
                      }
                      return const SizedBox.shrink();
                    },
                  ),
                _OpenActionTile(
                  title: l10n.openLinkTools_unshortenTileTitle,
                  subtitle: l10n.openLinkTools_unshortenTileSubtitle,
                  icon: MdiIcons.linkVariant,
                  showTrailingDivider: false,
                  trailing: IconButton(
                    icon: const Icon(Icons.info_outline),
                    tooltip: l10n.openLinkTools_unshortenerInfoTooltip,
                    onPressed: () {
                      unawaited(_showUnshortenerInfoDialog(context));
                    },
                  ),
                  onTap: () async {
                    final result = await ref
                        .read(
                          openSharedContentUnshortenControllerProvider.notifier,
                        )
                        .unshorten(
                          url: textController.text,
                          token: settings.unshortenerToken,
                        );
                    if (!context.mounted) return;
                    if (result?.success == true && result?.finalUrl != null) {
                      textController.text = result!.finalUrl!;
                    }
                  },
                ),
              ],
              if (appLink.data != null)
                _OpenActionTile(
                  title: appLink.data?.appName != null
                      ? l10n.openLinkTools_openInAppNamed(
                          appLink.data!.appName!,
                        )
                      : l10n.openLinkTools_openInAppGeneric,
                  subtitle: l10n.openLinkTools_openInAppSubtitle,
                  icon: Icons.open_in_new,
                  onTap: openInApp,
                ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8.0),
                child: Builder(
                  builder: (context) {
                    final tabTypeSwitcher = AnimatedTabTypeSwitcher(
                      selected: selectedTabType.value,
                      onChanged: (value) => selectedTabType.value = value,
                      showIsolatedOption:
                          settings.isolatedTabEntryPointsShown ||
                          carriedIsolatedContextId != null,
                      selectedBackgroundColor: switch (selectedTabType.value) {
                        TabType.regular => null,
                        TabType.private => appColors.privateSelectionOverlay,
                        TabType.isolated => appColors.isolatedSelectionOverlay,
                        TabType.child => null,
                      },
                    );

                    // A selected container keeps its way out while
                    // containers are hidden (P5).
                    if (!settings.containerEntryPointsShown &&
                        selectedContainer.value == null) {
                      return Center(child: tabTypeSwitcher);
                    }

                    return Row(
                      children: [
                        Expanded(
                          flex: 4,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: tabTypeSwitcher,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          flex: 2,
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: CompactContainerSelector(
                              selectedContainer: selectedContainer.value,
                              emphasizeSelection: false,
                              onSelectionChanged: (selection) async {
                                containerSelectionTouched.value = true;
                                switch (selection) {
                                  case ContainerSelectionSelected(
                                    :final containerId,
                                  ):
                                    selectedContainer.value = await ref
                                        .read(
                                          containerRepositoryProvider.notifier,
                                        )
                                        .getContainerData(containerId);
                                  case ContainerSelectionUnassigned():
                                    selectedContainer.value = null;
                                }
                              },
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              _OpenActionTile(
                title: l10n.openLinkTools_openInNewTabTitle,
                subtitle: l10n.openLinkTools_openInNewTabSubtitle,
                icon: MdiIcons.tab,
                onTap: () => openTab(resolveTabMode()),
              ),
              _OpenActionTile(
                title: l10n.openLinkTools_openInCustomTabTitle,
                subtitle: l10n.openLinkTools_openInCustomTabSubtitle,
                icon: MdiIcons.applicationOutline,
                onTap: () => openCustomTab(resolveTabMode()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _showUnshortenerInfoDialog(BuildContext context) {
  final l10n = AppLocalizations.of(context);
  final textColor = Theme.of(context).textTheme.bodyMedium?.color;
  final linkStyle = TextStyle(
    color: Theme.of(context).colorScheme.primary,
    decoration: TextDecoration.underline,
    decorationColor: Theme.of(context).colorScheme.primary,
  );

  return showDialog<void>(
    context: context,
    anchorPoint: preferredAnchorPoint(MediaQuery.of(context)),
    builder: (context) => AlertDialog(
      title: Text(l10n.openLinkTools_unshortenerAttributionTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RichText(
              text: TextSpan(
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: textColor),
                children: localizedSpans(
                  l10n.openLinkTools_unshortenerAttributionBody(
                    spanPlaceholder(0),
                  ),
                  spans: [
                    WidgetSpan(
                      alignment: PlaceholderAlignment.baseline,
                      baseline: TextBaseline.alphabetic,
                      child: AttributionLink(
                        label: 'https://unshorten.me/',
                        url: 'https://unshorten.me/',
                        style: linkStyle,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              l10n.openLinkTools_unshortenerRateLimitNotice,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            RichText(
              text: TextSpan(
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: textColor),
                children: localizedSpans(
                  l10n.openLinkTools_privacyPolicyLabel(spanPlaceholder(0)),
                  spans: [
                    WidgetSpan(
                      alignment: PlaceholderAlignment.baseline,
                      baseline: TextBaseline.alphabetic,
                      child: AttributionLink(
                        label: 'https://unshorten.me/privacy-policy',
                        url: 'https://unshorten.me/privacy-policy',
                        style: linkStyle,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: Navigator.of(context).pop,
          child: Text(l10n.common_close),
        ),
      ],
    ),
  );
}

class _OpenActionTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData icon;
  final Widget? trailing;
  final bool showTrailingDivider;
  final VoidCallback? onTap;

  const _OpenActionTile({
    required this.title,
    this.subtitle,
    required this.icon,
    this.trailing,
    this.showTrailingDivider = true,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(title),
      subtitle: subtitle != null ? Text(subtitle!) : null,
      leading: Icon(icon),
      trailing: trailing == null
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showTrailingDivider)
                  const SizedBox(height: 24, child: VerticalDivider(width: 16)),
                trailing!,
              ],
            ),
      onTap: onTap,
    );
  }
}

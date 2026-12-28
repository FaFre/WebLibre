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

import 'package:fading_scroll/fading_scroll.dart';
import 'package:fast_equatable/fast_equatable.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:weblibre/core/design/app_colors.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/bangs/data/models/bang_data.dart';
import 'package:weblibre/features/bangs/data/models/web_search_bang.dart';
import 'package:weblibre/features/bangs/domain/providers/bangs.dart';
import 'package:weblibre/features/bangs/domain/providers/search.dart';
import 'package:weblibre/features/bangs/domain/services/bang_query.dart';
import 'package:weblibre/features/bangs/domain/services/reverse_match.dart';
import 'package:weblibre/features/browser_actions/data/models/browser_action.dart';
import 'package:weblibre/features/browser_actions/domain/services/browser_action_dispatcher.dart';
import 'package:weblibre/features/geckoview/domain/controllers/bottom_sheet.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_container_selection.dart';
import 'package:weblibre/features/geckoview/domain/providers/selected_tab.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_session.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/bookmark_list_actions.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/utils/browser_reveal_actions.dart';
import 'package:weblibre/features/geckoview/features/find_in_page/presentation/controllers/find_in_page.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/domain/entities/opened_tab_back.dart';
import 'package:weblibre/features/geckoview/features/open_link_tools/domain/entities/shared_content_opened.dart';
import 'package:weblibre/features/geckoview/features/search/domain/providers/search_autofocus.dart';
import 'package:weblibre/features/geckoview/features/search/domain/providers/search_module_order.dart';
import 'package:weblibre/features/geckoview/features/search/domain/providers/search_modules_view.dart';
import 'package:weblibre/features/geckoview/features/search/domain/providers/search_source_policy.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/hooks/list_start.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/animated_tab_type_switcher.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/bottom_field_layout.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/clipboard_fill.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/module_surface_scope.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/module_surface_slivers.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/search_field.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/search_module_reorder_view.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/search_modules/action_search.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/search_modules/bookmark_search.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/search_modules/combined_history_suggestions.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/search_modules/feed_search.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/search_modules/history_suggestions.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/search_modules/local_history_suggestions.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/search_modules/popular_sites_suggestions.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/search_modules/search_providers_section.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/search_modules/search_term_suggestions_section.dart';
import 'package:weblibre/features/geckoview/features/search/presentation/widgets/search_modules/tab_search.dart';
import 'package:weblibre/features/geckoview/features/split_view/presentation/utils/split_view_actions.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/isolation_context.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/models/container_data.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_selection_result.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/selected_container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/utils/container_actions.dart';
import 'package:weblibre/features/geckoview/features/tabs/presentation/widgets/compact_container_selector.dart';
import 'package:weblibre/features/proxy/presentation/controllers/ensure_proxy_started.dart';
import 'package:weblibre/features/search_credits/domain/repositories/web_search_settings.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/presentation/utils/profile_switch_handler.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/features/web_search/domain/controllers/search_controller.dart';
import 'package:weblibre/features/web_search/presentation/open_in_new_tab.dart';
import 'package:weblibre/features/web_search/presentation/widgets/route_through_tor_toggle.dart';
import 'package:weblibre/features/web_search/presentation/widgets/search_filter_chips.dart';
import 'package:weblibre/features/web_search/presentation/widgets/search_mode_selector.dart';
import 'package:weblibre/features/web_search/presentation/widgets/web_search_results_section.dart';
import 'package:weblibre/l10n/generated/app_localizations.dart';
import 'package:weblibre/presentation/hooks/on_listenable_change_selector.dart';
import 'package:weblibre/presentation/hooks/sampled_value_notifier.dart';
import 'package:weblibre/utils/input_classification.dart';
import 'package:weblibre/utils/text_field_line_count.dart';
import 'package:weblibre/utils/ui_helper.dart' as ui_helper;

/// Where back leads from a tab this screen opened, once that tab has run out of
/// page history.
///
/// This screen is a route, and the `go` that follows an open replaces it rather
/// than stacking on it, so there is nothing left to pop back to. Without a
/// behaviour the tab falls through to the double-back-to-close prompt: the same
/// shortcut that leads home when tapped on the home page closed its tab when
/// tapped on the new tab page (#623). Home is the surface both of them sit on.
///
/// Two tabs keep the fallthrough. One launched from an intent belongs to the
/// app that sent us here — [TabRepository.addTab] gives it
/// [BackgroundAppTabBackBehavior] — and one opened as a child has its opener
/// underneath it, which is what the double-back handling is right for.
TabBackBehavior? resolveSearchTabBackBehavior({
  required bool launchedFromIntent,
  required String? parentId,
}) {
  if (launchedFromIntent || parentId != null) {
    return null;
  }

  return const ReturnToBrowserHomeTabBackBehavior();
}

class SearchScreen extends HookConsumerWidget {
  final String? initialSearchText;
  final TabType tabType;
  final bool launchedFromIntent;
  final bool autoSubmitSearch;

  /// When provided, URLs will be loaded into this existing tab.
  /// When null, a new tab will be created.
  final String? tabId;

  /// Picker mode: the result is shown beside this tab in split view.
  final String? splitWithTabId;

  const SearchScreen({
    super.key,
    required this.initialSearchText,
    required this.tabType,
    this.launchedFromIntent = false,
    this.autoSubmitSearch = false,
    this.tabId,
    this.splitWithTabId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final appColors = AppColors.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final formKey = useMemoized(() => GlobalKey<FormState>());

    final createChildTabsOption = ref.watch(
      generalSettingsWithDefaultsProvider.select(
        (value) => value.childTabEntryPointsShown,
      ),
    );
    final settings = ref.watch(generalSettingsWithDefaultsProvider);

    final initialTabType =
        !settings.showIsolatedTabUi && tabType == TabType.isolated
        ? TabType.regular
        : tabType;

    final selectedTabType = useState(initialTabType);
    final currentTabTabType = ref.watch(selectedTabTypeProvider);

    useEffect(() {
      if (!settings.showIsolatedTabUi &&
          selectedTabType.value == TabType.isolated) {
        selectedTabType.value = TabType.regular;
      }
      return null;
    }, [settings.showIsolatedTabUi]);

    final selectedContainer = ref.watch(
      selectedContainerDataProvider.select((value) => value.value),
    );
    // Picker mode has a container of its own: the source tab's, until one
    // is picked in the selector. Picking never switches the browser's
    // container, which would bring home up over the page the pick is for.
    final splitSourceContainer = ref.watch(
      watchTabContainerDataProvider(
        splitWithTabId,
      ).select((value) => value.value),
    );
    final pickedContainer = useState<({ContainerData? container})?>(null);

    // When editing an existing tab, get its state
    // If tab no longer exists (null), fall back to new tab mode
    final existingTabState = ref.watch(tabStateProvider(tabId));
    final selectedTabIsolationContextId = ref.watch(
      selectedTabStateProvider.select((state) => state?.isolationContextId),
    );

    // Determine if we're in edit mode (tabId provided AND tab still exists)
    final isEditMode = tabId != null && existingTabState != null;

    // Picker mode for split view; never combined with editing a tab.
    final splitSourceId = isEditMode ? null : splitWithTabId;

    // The container the selector shows, and new pages go to.
    final shownContainer = splitSourceId == null
        ? selectedContainer
        : pickedContainer.value != null
        ? pickedContainer.value!.container
        : splitSourceContainer;

    /// A new page in [container], or unassigned when null.
    TabContainerSelection containerSelectionFor(ContainerData? container) =>
        container == null
        ? const TabContainerSelection.unassigned()
        : TabContainerSelection.specific(container);

    // In picker mode, the container picked in the selector; null while none
    // was, and the page goes to the source's container (site assignment
    // still wins), read when it opens.
    final pickedContainerSelection = pickedContainer.value == null
        ? null
        : containerSelectionFor(pickedContainer.value!.container);

    Future<void> pickContainer(ContainerSelectionResult selection) async {
      final ContainerData? container;
      switch (selection) {
        case ContainerSelectionSelected(:final containerId):
          container = await ref
              .read(containerRepositoryProvider.notifier)
              .getContainerData(containerId);
          if (container == null) return;
        case ContainerSelectionUnassigned():
          container = null;
      }
      if (context.mounted) {
        pickedContainer.value = (container: container);
      }
    }

    final splitSourcePrivate = ref.watch(
      tabStateProvider(
        splitSourceId,
      ).select((state) => state?.tabMode is PrivateTabMode),
    );

    // In picker mode the open-tab results leave out the source and every tab
    // of the other privacy class, which could not be shown beside it.
    final splitExcludedTabIds = ref
        .watch(
          tabSortKeysProvider.select(
            (keys) => EquatableValue(
              splitSourceId == null
                  ? <String>{}
                  : splitPickerExcludedTabIds(
                      sourceTabId: splitSourceId,
                      modes: keys.value.map(
                        (id, sortKeys) => MapEntry(id, sortKeys.tabMode),
                      ),
                    ),
            ),
          ),
        )
        .value;

    final effectiveTabMode = isEditMode
        ? existingTabState.tabMode
        : switch (selectedTabType.value) {
            TabType.regular => TabMode.regular,
            TabType.private => TabMode.private,
            TabType.isolated => TabMode.newIsolated(),
            TabType.child => switch (currentTabTabType) {
              TabType.private => TabMode.private,
              TabType.isolated => TabMode.isolated(
                selectedTabIsolationContextId ?? newIsolatedContextId(),
              ),
              _ => TabMode.regular,
            },
          };

    final privateTabMode = effectiveTabMode is PrivateTabMode;
    final sourcePolicy = ref.watch(
      searchSourcePolicyProvider(privateMode: privateTabMode),
    );

    // A private web search shows only on a screen opened for private tabs, or
    // the one it was made on: its query and results outlive both. Switching
    // the tab type here keeps what is on screen, to open a result in the other
    // kind of tab.
    final showsPrivateWebSearch = useRef(privateTabMode);
    bool showsWebSearch(MetaSearchState state) =>
        !state.isPrivate || showsPrivateWebSearch.value;

    final previousWebSearchQuery = ref.watch(
      metaSearchControllerProvider.select((s) {
        if (s.status != WebSearchStatus.idle &&
            s.query.isNotEmpty &&
            showsWebSearch(s)) {
          return s.query;
        }
        return null;
      }),
    );

    final searchTextController = useTextEditingController(
      text: initialSearchText ?? previousWebSearchQuery,
    );
    final sampledSearchText = useSampledValueNotifier(
      source: searchTextController,
      sampleDuration: const Duration(milliseconds: 150),
    );
    final hasUserProvidedInput = useState(
      initialSearchText?.isNotEmpty == true || previousWebSearchQuery != null,
    );

    // Track if we started with a URL (edit mode) to show empty state initially
    final startedWithUrl = useMemoized(() {
      if (initialSearchText == null || initialSearchText!.isEmpty) return false;
      return classifyAddressBarInput(initialSearchText!)
          is NavigateInputClassification;
    });
    final hasUserModifiedInput = useState(false);
    final isUrlInput = useState(false);

    // Holds the original URL when reverse bang-matching has swapped the
    // address-bar text for an extracted query. First tap of the clear button
    // restores this URL; a subsequent tap clears the field normally.
    final revertUrl = useState<String?>(null);
    final reverseMatchedQuery = useState<String?>(null);

    // This screen's own bang state (see [InlineBang]).
    final searchScreen = useMemoized(Object.new);

    // Keeps the address bar's provider icon, and what the modules search for,
    // in step with the bang in the field. Also for text the screen opens with
    // (shared, selected on a page, scanned), which arrives as no change event.
    // Submitting resolves again from the submitted text, so a lookup still in
    // flight here can never decide where a search goes.
    //
    // Not on opening for the query of restored web search results: its bang
    // was lifted out already, and a `!word` left in it is a search term.
    useOnListenableChangeSelector(
      searchTextController,
      () => searchTextController.text,
      () => unawaited(
        ref
            .read(inlineBangProvider(searchScreen).notifier)
            .resolve(searchTextController.text),
      ),
      fireImmediately: initialSearchText != null,
    );

    useOnListenableChangeSelector(
      searchTextController,
      () => searchTextController.text,
      () {
        final text = searchTextController.text;
        hasUserProvidedInput.value = text.isNotEmpty;

        final metaState = ref.read(metaSearchControllerProvider);

        if (text.isEmpty &&
            metaState.status != WebSearchStatus.idle &&
            showsWebSearch(metaState)) {
          ref.read(metaSearchControllerProvider.notifier).reset();
        }

        if (startedWithUrl) {
          hasUserModifiedInput.value = text != initialSearchText;
        }
        isUrlInput.value =
            text.isNotEmpty &&
            classifyAddressBarInput(text) is NavigateInputClassification;
      },
    );

    final showNoInputSections =
        (startedWithUrl && !hasUserModifiedInput.value) ||
        (!hasUserProvidedInput.value && searchTextController.text.isEmpty);

    final searchFocusNode = useFocusNode();
    final pauseTime = useRef<DateTime?>(null);
    final textFieldKey = useMemoized(() => GlobalKey());
    // Right for a one-line field, until the field itself is measured.
    final preferredHeight = useState(singleLineSearchFieldHeight(context));

    useOnListenableChangeSelector(
      searchFocusNode,
      () => searchFocusNode.hasFocus,
      () {
        if (searchFocusNode.hasFocus &&
            (isEditMode || previousWebSearchQuery != null)) {
          searchTextController.selection = TextSelection(
            baseOffset: 0,
            extentOffset: searchTextController.text.length,
          );
        }
      },
    );

    useEffect(() {
      if (isEditMode || previousWebSearchQuery != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          searchTextController.selection = TextSelection(
            baseOffset: 0,
            extentOffset: searchTextController.text.length,
          );
        });
      }
      return null;
    }, []);

    // Try to recognise the current URL as a bang search. If a bang matches,
    // swap the URL for its extracted query and pre-select the bang so the
    // user can refine the search instead of editing the raw URL.
    useEffect(() {
      if (!startedWithUrl || initialSearchText == null) return null;
      final uri = Uri.tryParse(initialSearchText!);
      if (uri == null) return null;

      unawaited(() async {
        final match = await ref
            .read(reverseBangMatcherProvider.notifier)
            .match(uri);
        if (!context.mounted) return;
        if (match == null) return;
        // Bail out if the user has already started editing while we matched.
        if (searchTextController.text != initialSearchText) return;

        revertUrl.value = initialSearchText;
        reverseMatchedQuery.value = match.query;
        searchTextController.value = TextEditingValue(
          text: match.query,
          selection: TextSelection(
            baseOffset: 0,
            extentOffset: match.query.length,
          ),
        );
        // Mutual exclusion: clear any site-scoped selection so the global
        // auto-match isn't hidden behind a stale site bang (mirrors the
        // SmartBangSelector selection logic).
        final tabHost = existingTabState?.url.host;
        if (tabHost != null && tabHost.isNotEmpty) {
          ref
              .read(selectedBangTriggerProvider(domain: tabHost).notifier)
              .clearTrigger();
        }
        ref
            .read(selectedBangTriggerProvider().notifier)
            .setTrigger(match.bang.toKey());
      }());

      return null;
    }, []);

    //Request initial focus in a way our useOnListenableChangeSelector is triggered
    useEffect(() {
      if (ref.read(searchAutofocusSuppressionProvider)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          ref.read(searchAutofocusSuppressionProvider.notifier).clear();
        });

        return null;
      }

      //Wait for first frame then request focus
      unawaited(
        Future.delayed(const Duration(milliseconds: 1000 ~/ 60)).whenComplete(
          () {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              searchFocusNode.requestFocus();
            });
          },
        ),
      );

      return null;
    }, []);

    Future<void> measureHeightWithRetry() async {
      const delays = [25, 50, 75, 100];

      for (final delay in delays) {
        await Future.delayed(Duration(milliseconds: delay));
        final measuredHeight = getTextFieldHeight(textFieldKey);

        if (measuredHeight != null) {
          // Add 2px to account for SearchField container border
          preferredHeight.value = measuredHeight + 2;
          return;
        }
      }
    }

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        measureHeightWithRetry(); // ignore: discarded_futures
      });

      return null;
    }, [textFieldKey, isEditMode]);

    useOnListenableChangeSelector(
      isEditMode ? searchTextController : null,
      () => searchTextController.text,
      () {
        measureHeightWithRetry(); // ignore: discarded_futures
      },
    );

    useOnAppLifecycleStateChange((previous, current) {
      switch (current) {
        case AppLifecycleState.hidden:
        case AppLifecycleState.paused:
          //Fixes issue with disappearing keyboard after resume (even we request focus)
          searchFocusNode.unfocus();
          pauseTime.value ??= DateTime.now();
        case AppLifecycleState.inactive:
        case AppLifecycleState.detached:
          // Transient focus loss (IME input-method picker via long-press
          // spacebar, notification shade, split-screen) reports `inactive`
          // while the field is still visible. Unfocusing here would tear down
          // the input connection and dismiss the keyboard/picker, so leave
          // focus untouched and only react to genuine backgrounding above.
          break;
        case AppLifecycleState.resumed:
          if (pauseTime.value == null ||
              DateTime.now().difference(pauseTime.value!) <
                  const Duration(minutes: 1)) {
            pauseTime.value = null;
            break;
          }

          pauseTime.value = null;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            searchFocusNode.requestFocus();
          });
      }
    });

    final defaultSearchBang = ref.watch(
      defaultSearchBangDataProvider.select((value) => value.value),
    );

    // Watch both selection providers - only one should be set at a time
    // due to mutual exclusion in SmartBangSelector. Outside edit mode there is
    // no site, and the site selection is the global one.
    final siteSelectedBang = ref.watch(
      selectedBangDataProvider(
        domain: isEditMode ? existingTabState.url.host : null,
      ),
    );
    final globalSelectedBang = ref.watch(selectedBangDataProvider());

    // The active selection is whichever one is set (site takes priority if both somehow set)
    final selectedBang = siteSelectedBang ?? globalSelectedBang;

    // A bang written into the field beats a chip: it is the more explicit and
    // more recent statement of where this one search should go.
    final inlineBang = ref.watch(inlineBangProvider(searchScreen));

    // Opened for no text of its own, back from a result say, the screen goes
    // on with the last web search. That one is WebLibre search's whichever
    // provider is the default, for as long as the field holds it: another
    // query goes to the default again.
    final restoredWebSearch = useMemoized(
      () => initialSearchText == null ? previousWebSearchQuery : null,
    );
    final holdsRestoredWebSearch = useListenableSelector(
      searchTextController,
      () =>
          restoredWebSearch != null &&
          restoredWebSearch == previousWebSearchQuery &&
          restoredWebSearch == searchTextController.text.trim(),
    );
    final webSearchBang = ref.watch(
      bangDataProvider(webSearchBangKey).select((value) => value.value),
    );
    final restoredBang =
        holdsRestoredWebSearch &&
            settings.defaultSearchProvider != webSearchBangKey
        ? webSearchBang
        : null;

    final activeBang =
        inlineBang?.bang ?? selectedBang ?? restoredBang ?? defaultSearchBang;

    // The user named a provider for this search instead of falling back to the
    // default. That drives the field's provider icon, and it also settles what
    // enter means: search with that provider, not open the completed URL.
    final showBangIcon =
        inlineBang != null || selectedBang != null || restoredBang != null;

    // A picked provider belongs to this visit to the search screen, results
    // included. Kept past it, the chip silently routes every later search.
    // The host is tracked per build, since an edited tab can navigate while
    // this screen is open. Cleared after the frame: the tree is locked while
    // this screen unmounts, and the chip's listeners must not rebuild then.
    final selectedBangSiteHost = useRef<String?>(null);
    selectedBangSiteHost.value = isEditMode ? existingTabState.url.host : null;
    useEffect(() {
      final container = ref.container;
      return () {
        final siteHost = selectedBangSiteHost.value;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (siteHost != null && siteHost.isNotEmpty) {
            container
                .read(selectedBangTriggerProvider(domain: siteHost).notifier)
                .clearTrigger();
          }
          container.read(selectedBangTriggerProvider().notifier).clearTrigger();
        });
      };
    }, const []);

    // What the rest of the modules should search for. A resolved bang is an
    // instruction, not a search term, so it is lifted out before bookmarks,
    // history and the rest see the text. An unresolved `!foo` stays put — it
    // is just a word the user typed.
    final sampledQueryText = useValueNotifier(sampledSearchText.value);
    useEffect(() {
      void sync() {
        final value = sampledSearchText.value;
        // Only the text matters downstream; selection and composing belong to
        // the field the user is actually editing.
        sampledQueryText.value = inlineBang == null
            ? value
            : TextEditingValue(text: parseBangInput(value.text).query);
      }

      sync();
      sampledSearchText.addListener(sync);
      return () => sampledSearchText.removeListener(sync);
    }, [sampledSearchText, sampledQueryText, inlineBang]);

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        measureHeightWithRetry(); // ignore: discarded_futures
      });

      return null;
    }, [showBangIcon]);

    /// Opens [uri] where this screen opens addresses: the tab it edits, or a
    /// new tab of the kind chosen on it. A [tabMode] opens a new tab of that
    /// kind instead, whatever the screen shows.
    Future<void> openUriInTab(
      Uri uri, {
      String? findInPageQuery,
      TabMode? tabMode,
    }) async {
      // This screen, which closes alone when something under it keeps the
      // browser hidden; read before the first await.
      final screenRoute = ModalRoute.of(context);
      // Picker mode leaves for the browser as soon as the tab exists and
      // pairs from there, so everything it needs afterwards is read now.
      final picker = splitSourceId == null
          ? null
          : SplitPickerDestination.capture(
              context,
              ref.read,
              sourceTabId: splitSourceId,
              pickedContainer: pickedContainerSelection,
            );
      final sheets = ref.read(bottomSheetControllerProvider.notifier);

      Future<void> highlight(String openedTabId) async {
        if (findInPageQuery != null && findInPageQuery.isNotEmpty) {
          await ref
              .read(findInPageControllerProvider(openedTabId).notifier)
              .findAll(text: findInPageQuery);
        }
      }

      final String targetTabId;
      if (isEditMode && tabMode == null) {
        targetTabId = tabId!;
        await ref
            .read(tabSessionProvider(tabId: targetTabId).notifier)
            .loadUrl(url: uri);
        await highlight(targetTabId);
      } else {
        final parentId =
            tabMode == null && selectedTabType.value == TabType.child
            ? ref.read(selectedTabProvider)
            : null;

        // Fixed now: opened again, the same tab, after "Resume and open".
        final tabs = ref.read(tabRepositoryProvider.notifier);
        final openMode = tabMode ?? effectiveTabMode;
        final containerSelection = picker != null
            ? picker.containerSelection
            : containerSelectionFor(selectedContainer);
        final openedTabId = await openUnlessContainerRefuses(
          context,
          ref.read,
          () => tabs.addTab(
            url: uri,
            tabMode: openMode,
            parentId: parentId,
            launchedFromIntent: launchedFromIntent,
            // In picker mode the new page is selected only once it is
            // paired, so the split appears at once.
            selectTab: splitSourceId == null,
            containerSelection: containerSelection,
            onBackBehavior: resolveSearchTabBackBehavior(
              launchedFromIntent: launchedFromIntent,
              parentId: parentId,
            ),
            // Typed by the user, not linked from the parent's page.
            parentIsReferrer: false,
          ),
        );
        // Refused into a frozen container, and said so; the screen stays.
        if (openedTabId == null) return;
        targetTabId = openedTabId;

        // Before picker mode leaves this screen, after which [ref] is gone.
        await highlight(targetTabId);

        if (picker != null) {
          // Back to the browser first: pairing waits for the new page to
          // report its first state (and for its routing), and the picker
          // must not stay up meanwhile. The pair appears once it is formed.
          sheets.requestDismiss();
          await picker.present(targetTabId);
          return;
        }
      }

      // To the browser, unless this screen was pushed over work a jump would
      // discard (an editor shared text was sent over): then only this screen
      // closes, and the tab waits behind that work.
      if (context.mounted) {
        await revealOpenedTab(context, ref.read, screenRoute: screenRoute);
      }
    }

    /// A bookmark, from the pinned folder or the search results, opens as
    /// Bookmark Open Behavior says, as it does on Home, but only from a
    /// regular search. A private or isolated one was asked for as such, and
    /// keeps its kind whatever the setting says: Private and Isolated protect
    /// different things (no history, and a separate set of cookies and site
    /// data of its own), so neither may stand in for the other, and a Custom
    /// Tab or regular tab would drop both. That holds for a private or
    /// isolated tab's address being edited too. Picking the page for a split
    /// view leaves it to this screen, which needs a tab to pair.
    ///
    /// "Ask", the default, asks before anything loads, as the bookmark list
    /// does, when this screen would open a new regular tab: in it, the page
    /// would be in history before the user could choose a private one. A
    /// regular tab being edited, or a child tab asked for, is where the page
    /// was meant to go.
    Future<void> openBookmarkHere(Uri uri) async {
      if (splitSourceId != null || effectiveTabMode is! RegularTabMode) {
        await openUriInTab(uri);
        return;
      }

      final setting = ref
          .read(generalSettingsWithDefaultsProvider)
          .effectiveBookmarkOpenSetting;

      if (setting == BookmarkOpenSetting.ask) {
        if (isEditMode || selectedTabType.value != TabType.regular) {
          await openUriInTab(uri);
          return;
        }
        final screenRoute = ModalRoute.of(context);
        final opened = await askHowToOpenBookmark(
          context,
          uri,
          // As a tab this screen opens: back leads home, or out of the app
          // for a search another app started.
          back: launchedFromIntent
              ? OpenedTabBack.leaveApp
              : OpenedTabBack.browserHome,
          // In this screen's container, as its own tab would open, even
          // for a site assigned to another: that one may record history
          // this one keeps out.
          keepSelectedContainer: true,
        );
        if (!context.mounted) return;
        switch (opened) {
          // A tab, as from [openUriInTab].
          case SharedContentOpened.tab:
            await revealOpenedTab(context, ref.read, screenRoute: screenRoute);
          case SharedContentOpened.other:
            ref.read(bottomSheetControllerProvider.notifier).requestDismiss();
            const BrowserRoute().go(context);
          case null:
            break;
        }
        return;
      }

      if (setting == BookmarkOpenSetting.customTab) {
        // The site's container first, else the one this screen shows; out
        // of history while either is excluded.
        final opened = await openBookmarkInCustomTab(
          context,
          ref.read,
          uri,
          containerSelection: TabContainerSelection.preferred(
            selectedContainer,
          ),
        );
        if (opened && context.mounted) {
          ref.read(bottomSheetControllerProvider.notifier).requestDismiss();
          const BrowserRoute().go(context);
        }
        return;
      }

      final tabMode = bookmarkTabMode(setting);
      await openUriInTab(
        uri,
        tabMode: tabMode is RegularTabMode ? null : tabMode,
      );
    }

    /// Records the bang search, dispatches to the in-app web search engine for
    /// `wl` and returns null in that case, otherwise returns the resolved URI.
    Future<Uri?> resolveSearchUri(BangData bang, String query) async {
      if (!privateTabMode) {
        await ref
            .read(bangSearchProvider.notifier)
            .triggerBangSearch(bang, query);
      }

      if (isWebSearchBang(bang)) {
        final settings = ref.read(webSearchSettingsControllerProvider);
        if (privateTabMode) showsPrivateWebSearch.value = true;
        await ref
            .read(metaSearchControllerProvider.notifier)
            .submit(
              query,
              isPrivate: privateTabMode,
              mode: settings.searchMode,
              language: settings.language,
              region: settings.region,
              safeSearch: settings.safeSearch,
              timeRange: settings.timeRange,
            );
        return null;
      }

      return bang.getTemplateUrl(query);
    }

    Future<void> submitSearch(String query) async {
      if (formKey.currentState?.validate() != true) {
        return;
      }

      // Suggestion rows carry the typed text forward verbatim, bang and all.
      final inline = await ref
          .read(inlineBangProvider(searchScreen).notifier)
          .resolve(query);
      final bang = inline?.bang ?? activeBang;

      if (bang == null) {
        return;
      }

      final uri = await resolveSearchUri(bang, inline?.query ?? query);
      if (uri != null) {
        await openUriInTab(uri);
      }
    }

    /// Leaves the search screen for the browser, then runs [action] there.
    ///
    /// The screen goes first: actions that open a screen or sheet must land on
    /// the browser, not stack on top of a search the user has finished with.
    Future<void> runBrowserAction(BrowserAction action) async {
      // Read up front: this widget and its ref are gone once the route is left.
      final dispatcher = ref.read(browserActionDispatcherProvider.notifier);
      final pageTabId = isEditMode ? tabId : null;

      ref.read(bottomSheetControllerProvider.notifier).requestDismiss();
      const BrowserRoute().go(context);

      await WidgetsBinding.instance.endOfFrame;
      await dispatcher.run(action, tabId: pageTabId);
    }

    Future<void> selectContainer(ContainerDataWithCount container) async {
      final result = await ref
          .read(selectedContainerProvider.notifier)
          .setContainerId(container.id);

      if (!context.mounted) return;

      if (result == SetContainerResult.success) {
        await ensureProxyStartedForContainer(context, ref, container);
      }

      if (context.mounted && result == SetContainerResult.success) {
        const TabViewRoute().go(context);
      }
    }

    /// A row of the Actions section. Browser actions leave for the browser
    /// first; the rest either navigate the way their own screens do or ask
    /// first (a profile switch restarts the browser).
    Future<void> selectActionItem(ActionSearchItem item) async {
      switch (item) {
        case BrowserActionSearchItem(:final action):
          await runBrowserAction(action);
        case ContainerSearchItem(:final container):
          await selectContainer(container);
        case ProfileSearchItem(:final profile):
          await handleSwitchProfile(context, ref, profile);
        case FeedSearchItem(:final feed):
          await FeedArticleListRoute(feedId: feed.url).push(context);
        case SettingSearchItem(:final target):
          await target.openFromSearch(context, ref);
      }
    }

    final autoSubmittedInitialSearch = useRef(false);
    useEffect(() {
      if (!autoSubmitSearch ||
          autoSubmittedInitialSearch.value ||
          initialSearchText == null ||
          initialSearchText!.trim().isEmpty ||
          // The provider for text without a bang has yet to load.
          activeBang == null) {
        return null;
      }

      autoSubmittedInitialSearch.value = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(submitSearch(initialSearchText!));
      });

      return null;
    }, [autoSubmitSearch, initialSearchText, activeBang]);

    // The query the web search results at hand are for, null without any.
    final webSearchQuery = ref.watch(
      metaSearchControllerProvider.select(
        (s) =>
            (s.status != WebSearchStatus.idle || s.query.isNotEmpty) &&
                showsWebSearch(s)
            ? s.query
            : null,
      ),
    );
    // They outlive the search and this screen, so they are shown only while
    // the field still asks for them: not for another query being typed, or
    // passed in, which gets the suggestions until it is submitted.
    final resultsMatchField = useListenableSelector(searchTextController, () {
      final text = searchTextController.text;
      final query = inlineBang == null ? text : parseBangInput(text).query;
      return query.trim() == webSearchQuery;
    });
    // Restored ones need not wait for a provider to load, which would show,
    // and send, their query as one being typed.
    final showWebSearchResults =
        (isWebSearchBang(activeBang) ||
            (holdsRestoredWebSearch &&
                inlineBang == null &&
                selectedBang == null)) &&
        resultsMatchField;

    // By default the field follows the tab bar, so the input opens where the
    // user just tapped (see [SearchFieldPlacement]). At the bottom, the list
    // above it runs bottom-up: the first module, and each module's best match,
    // end up next to the field and the thumb. Web search results are the
    // exception — they are read top to bottom and page in at the end, so they
    // keep the normal direction.
    final fieldAtBottom =
        ref.watch(effectiveSearchFieldPlacementProvider) ==
        SearchFieldPlacement.bottom;
    final reverseList = fieldAtBottom && !showWebSearchResults;

    // Persist the results scroll offset across navigation so returning to
    // the search screen after opening a result restores the user's place
    // instead of jumping back to the top. The offset provider is reset on
    // every fresh submit/reset of the web search controller.
    final scrollController = useScrollController(
      initialScrollOffset: showWebSearchResults
          ? ref.read(webSearchScrollOffsetProvider)
          : 0,
    );
    final showWebSearchResultsRef = useRef(showWebSearchResults);
    showWebSearchResultsRef.value = showWebSearchResults;
    useEffect(() {
      void listener() {
        // An offset in the suggestions or the new-tab page is not a place in
        // the results and must not be restored as one.
        if (scrollController.hasClients && showWebSearchResultsRef.value) {
          ref
              .read(webSearchScrollOffsetProvider.notifier)
              .update(scrollController.offset);
        }
      }

      scrollController.addListener(listener);
      return () => scrollController.removeListener(listener);
    }, [scrollController]);

    // The screen is two surfaces in one: before anything is typed it is the
    // new-tab page, afterwards it is the search results page. They are mutually
    // exclusive, so a single scope covers both.
    final activeSurface = showNoInputSections
        ? ModuleSurface.newTab
        : ModuleSurface.search;

    // With the field at the bottom, the new-tab page, the suggestions and the
    // web results take turns in one scroll view, and an offset in one is no
    // place in the next: the direction may flip, and the new-tab page may have
    // landed far from the field. With it at the top, the results and what is
    // shown while they are edited still do. The results go on where they were
    // left.
    useListStart(
      scrollController,
      reverseList ? activeSurface : showWebSearchResults,
      start: showWebSearchResults ? ref.read(webSearchScrollOffsetProvider) : 0,
    );

    final reorderActive = ref.watch(searchReorderModeProvider(activeSurface));
    final shortcutsReorderActive = ref.watch(
      topSitesReorderModeProvider(activeSurface),
    );

    /// Shows an open tab picked here: beside the source in picker mode,
    /// otherwise on its own.
    Future<void> selectChosenTab(String tabId) async {
      if (splitSourceId != null && splitSourceId != tabId) {
        await SplitPickerDestination.capture(
          context,
          ref.read,
          sourceTabId: splitSourceId,
        ).pair(tabId);
        return;
      }
      await ref.read(tabRepositoryProvider.notifier).selectTab(tabId);
    }

    // Text submitted by itself is not being searched for by typing: nobody
    // picks from suggestions, so the suggestion provider is not told it. Once
    // edited, the text is the user's as any other.
    final submittedByItself = useListenableSelector(
      searchTextController,
      () => autoSubmitSearch && searchTextController.text == initialSearchText,
    );
    final fetchRemoteSuggestions =
        sourcePolicy.remoteSuggestions && !submittedByItself;

    final moduleCallbacks = ModuleSurfaceCallbacks(
      onUriSelected: openUriInTab,
      onBookmarkSelected: openBookmarkHere,
      searchTextController: searchTextController,
      submitSearch: submitSearch,
      onActionItemSelected: selectActionItem,
      actionTabId: isEditMode ? tabId : null,
      onArticleSelected: (article) {
        FeedArticleRoute(articleId: article.id).pushReplacement(context);
      },
      onTabSelected: (tabId) async {
        await selectChosenTab(tabId);

        if (context.mounted) {
          ref.read(bottomSheetControllerProvider.notifier).requestDismiss();
          const BrowserRoute().go(context);
        }
      },
      onContainerSelected: selectContainer,
      excludedTabIds: splitExcludedTabIds,
    );

    final searchWidgets = <SearchModuleType, Widget>{
      // The bang picker is the one module that wants the raw text: `!g` is
      // what it filters on.
      SearchModuleType.searchProviders: SearchProvidersSection(
        searchTextController: searchTextController,
        domain: isEditMode ? existingTabState.url.host : null,
      ),
      SearchModuleType.searchSuggestions: SearchTermSuggestionsSection(
        // Remounted when the policy flips, so switching to a private tab
        // cannot leave the regular section's provider subscription behind.
        key: ValueKey(fetchRemoteSuggestions),
        searchScreen: searchScreen,
        searchTextController: searchTextController,
        submitSearch: submitSearch,
        fetchRemoteSuggestions: fetchRemoteSuggestions,
      ),
      SearchModuleType.tabs: TabSearch(
        searchTextListenable: sampledQueryText,
        excludedTabIds: splitExcludedTabIds,
        selectTab: splitSourceId == null ? null : selectChosenTab,
      ),
      SearchModuleType.actions: ActionSearch(
        searchTextListenable: sampledQueryText,
        pageTabId: isEditMode ? tabId : null,
        onItemSelected: selectActionItem,
      ),
      SearchModuleType.bookmarks: BookmarkSearch(
        searchTextListenable: sampledQueryText,
        onUriSelected: openBookmarkHere,
      ),
      SearchModuleType.articles: FeedSearch(
        searchTextNotifier: sampledQueryText,
      ),
      SearchModuleType.history: HistorySuggestions(
        searchTextListenable: sampledQueryText,
        onUriSelected: openUriInTab,
      ),
      SearchModuleType.localHistory: LocalHistorySuggestions(
        searchTextListenable: sampledQueryText,
        onUriSelected: openUriInTab,
      ),
      SearchModuleType.combinedHistory: CombinedHistorySuggestions(
        searchTextListenable: sampledQueryText,
        onUriSelected: openUriInTab,
      ),
      SearchModuleType.popularSites: PopularSitesSuggestions(
        searchTextListenable: sampledQueryText,
        onUriSelected: openUriInTab,
      ),
    };

    final searchOrder = ref.watch(
      searchModuleOrderProvider(ModuleSurface.search),
    );

    // The split view picker only offers what opens a web page beside the
    // source: feed articles open in the reader screen, actions act on the
    // browser.
    bool splitPickerOffersModule(SearchModuleType type) => switch (type) {
      SearchModuleType.articles ||
      SearchModuleType.recentArticles ||
      SearchModuleType.actions ||
      SearchModuleType.quickActions => false,
      _ => true,
    };

    bool canShowSearchModule(SearchModuleType type) {
      if (!sourcePolicy.allowsModule(type)) {
        return false;
      }

      if (splitSourceId != null && !splitPickerOffersModule(type)) {
        return false;
      }

      // Modules that follow a hidden feature are skipped, never removed from
      // the saved layout (`home.module_feature_filter`).
      if (searchModuleFeature(type) case final feature?
          when !settings.isFeatureShown(feature)) {
        return false;
      }

      if (!isUrlInput.value) {
        return true;
      }

      return switch (type) {
        SearchModuleType.searchProviders ||
        SearchModuleType.searchSuggestions ||
        SearchModuleType.actions ||
        SearchModuleType.articles => false,
        _ => true,
      };
    }

    // Whether to surface an in-app close button so the page can be dismissed
    // without a system back button/gesture (opt-in, e.g. for e-ink devices).
    // Only meaningful when there is a route to pop back to.
    final showCloseButton = context.canPop() && settings.showSearchCloseButton;

    final closeButton = showCloseButton
        ? IconButton(
            tooltip: l10n.common_close,
            icon: const Icon(Icons.close),
            onPressed: () => context.pop(),
          )
        : null;

    // The tab-type switcher and container selector. Edit mode has neither: the
    // tab it edits already has both.
    final Widget? toolbarTitle = isEditMode
        ? null
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8.0),
            child: Builder(
              builder: (context) {
                final tabTypeSwitcher = Focus(
                  canRequestFocus: false,
                  child: AnimatedTabTypeSwitcher(
                    selected: selectedTabType.value,
                    onChanged: (value) {
                      selectedTabType.value = value;
                      // Restore focus to search field after segment change
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        searchFocusNode.requestFocus();
                      });
                    },
                    showChildOption: createChildTabsOption,
                    // The picker offers only tab types of the source's
                    // privacy class; a child follows the selected tab.
                    allowedTypes: splitSourceId == null
                        ? null
                        : splitPickerTabTypes(
                            sourcePrivate: splitSourcePrivate,
                            selectedTabType: currentTabTabType,
                          ),
                    showIsolatedOption: settings.isolatedTabEntryPointsShown,
                    selectedBackgroundColor: switch (selectedTabType.value) {
                      TabType.regular => null,
                      TabType.private => appColors.privateSelectionOverlay,
                      TabType.isolated => appColors.isolatedSelectionOverlay,
                      TabType.child => switch (currentTabTabType) {
                        TabType.private => appColors.privateSelectionOverlay,
                        TabType.isolated => appColors.isolatedSelectionOverlay,
                        _ => null,
                      },
                    },
                  ),
                );

                // A selected container keeps its way out while containers
                // are hidden (P5): the selector then only leaves it.
                if (!settings.containerEntryPointsShown &&
                    shownContainer == null) {
                  return Center(
                    child: Transform.scale(scale: 1.08, child: tabTypeSwitcher),
                  );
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
                          selectedContainer: shownContainer,
                          emphasizeSelection: false,
                          onSelectionChanged: splitSourceId == null
                              ? null
                              : pickContainer,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          );

    final searchField = SearchField(
      textFieldKey: textFieldKey,
      showBangIcon: showBangIcon,
      explicitBangSelected: showBangIcon,
      textEditingController: searchTextController,
      focusNode: searchFocusNode,
      maxLines: isEditMode ? 3 : 1,
      privateMode: privateTabMode,
      label: Text(l10n.search_searchFieldLabel),
      unfocusOnTapOutside: false,
      onClearPressed: () {
        final url = revertUrl.value;
        if (url != null &&
            searchTextController.text == reverseMatchedQuery.value) {
          // First press after a reverse-match swap: restore the
          // original URL and drop the auto-selected bang. The
          // user can press again to actually clear.
          searchTextController.value = TextEditingValue(
            text: url,
            selection: TextSelection(baseOffset: 0, extentOffset: url.length),
          );
          revertUrl.value = null;
          reverseMatchedQuery.value = null;
          ref.read(selectedBangTriggerProvider().notifier).clearTrigger();
        } else {
          revertUrl.value = null;
          reverseMatchedQuery.value = null;
          searchTextController.clear();
        }
      },
      onSubmitted: (value) async {
        if (value.isEmpty) return;

        switch (classifyAddressBarInput(value)) {
          case NavigateInputClassification(:final uri):
            await openUriInTab(uri);
          case SearchInputClassification(:final query):
            // A completion taken with enter is submitted without having been
            // put into the field, which the results are matched to.
            if (searchTextController.text != value) {
              searchTextController.value = TextEditingValue(
                text: value,
                selection: TextSelection.collapsed(offset: value.length),
              );
            }

            // Resolved from the submitted text rather than the
            // provider's state so a lookup still in flight for
            // the last keystroke cannot misroute the search.
            final inline = await ref
                .read(inlineBangProvider(searchScreen).notifier)
                .resolve(query);

            // Read from both providers - use site if set, otherwise global
            final siteBang = isEditMode
                ? ref.read(
                    selectedBangDataProvider(domain: existingTabState.url.host),
                  )
                : null;
            final globalBang = ref.read(selectedBangDataProvider());
            final bang =
                inline?.bang ??
                siteBang ??
                globalBang ??
                restoredBang ??
                await ref.read(defaultSearchBangProvider.future);

            if (bang == null) return;

            // `!g` on its own carries no query, which every
            // bang already reads as "open the site itself".
            final uri = await resolveSearchUri(bang, inline?.query ?? query);
            // Null: a web search, dispatched in-app.
            if (uri == null) return;
            await openUriInTab(uri);
          case InvalidInputClassification():
            if (context.mounted) {
              ui_helper.showErrorMessage(context, l10n.search_invalidAddress);
            }
        }
      },
      activeBang: activeBang,
      showSuggestions: true,
    );

    final scrollView = CustomScrollView(
      controller: scrollController,
      reverse: reverseList,
      slivers: [
        if (!fieldAtBottom)
          SliverAppBar(
            floating: true,
            pinned: true,
            automaticallyImplyLeading: false,
            leading: closeButton,
            backgroundColor: colorScheme.surface,
            scrolledUnderElevation: 0,
            shadowColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            // Collapse the toolbar in edit mode (no tab-type switcher), but
            // keep it when the close button needs somewhere to render.
            toolbarHeight: (isEditMode && !showCloseButton)
                ? 0
                : kToolbarHeight,
            titleSpacing: 0.0,
            title: toolbarTitle,
            bottom: PreferredSize(
              preferredSize: Size.fromHeight(preferredHeight.value),
              child: searchField,
            ),
          ),
        // In a reversed list the first sliver sits right above the field, so
        // the prompt stays beside it there too. It is pinned there because the
        // page may open away from the field, and part of the list rather than
        // of the bottom bar because a short window would not fit it.
        SliverClipboardFillLink(
          controller: searchTextController,
          pinned: reverseList,
        ),
        // Next to the clipboard prompt, so a reversed list keeps it close to
        // the field as well.
        if (isWebSearchBang(activeBang))
          const SliverPadding(
            padding: EdgeInsets.fromLTRB(0, 8, 0, 4),
            sliver: SliverToBoxAdapter(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _WebSearchOptionsRow(),
                  WebSearchTorBootstrapProgress(),
                ],
              ),
            ),
          ),
        if (reorderActive)
          SearchModuleReorderView(surface: activeSurface)
        else if (showWebSearchResults) ...[
          // Once a web search has been dispatched, the screen shows
          // the fetched results only — search suggestions and search
          // providers belong to the normal search page, not the
          // results view.
          WebSearchResultsSection(
            resolveOpenTarget: () {
              final parentId = (selectedTabType.value == TabType.child)
                  ? ref.read(selectedTabProvider)
                  : null;
              return splitSourceId != null
                  ? WebSearchOpenTarget.splitPartner(
                      tabMode: effectiveTabMode,
                      sourceTabId: splitSourceId,
                      containerSelection: pickedContainerSelection,
                      parentId: parentId,
                    )
                  : WebSearchOpenTarget(
                      tabMode: effectiveTabMode,
                      containerSelection: containerSelectionFor(
                        selectedContainer,
                      ),
                      parentId: parentId,
                    );
            },
          ),
        ] else if (showNoInputSections)
          ModuleSurfaceSliverList(
            surface: ModuleSurface.newTab,
            callbacks: moduleCallbacks,
            moduleFilter: splitSourceId == null
                ? null
                : splitPickerOffersModule,
          )
        else ...[
          for (final entry in searchOrder)
            if (searchWidgets.containsKey(entry.type) &&
                entry.visible &&
                canShowSearchModule(entry.type))
              searchWidgets[entry.type]!,
          const CustomizeSectionsButton(surface: ModuleSurface.search),
        ],
      ],
    );

    // With the keyboard covering half the screen, what is left of the list is
    // too small to browse, wherever the field sits. A drag hides the keyboard
    // but keeps the field focused, so tapping it brings the keyboard straight
    // back. Only the list's own drags count: nested strips report a non-zero
    // depth, and programmatic scrolls carry no drag details.
    final keyboardHidingScrollView =
        NotificationListener<ScrollStartNotification>(
          onNotification: (notification) {
            if (notification.depth == 0 &&
                notification.dragDetails != null &&
                searchFocusNode.hasFocus) {
              unawaited(
                SystemChannels.textInput.invokeMethod<void>('TextInput.hide'),
              );
            }
            return false;
          },
          child: scrollView,
        );

    // Arranging this surface's sections or shortcuts is a mode on top of the
    // screen, not a route, so back leaves the arrangement before it leaves the
    // screen — the same ladder the "Done" button offers.
    return PopScope(
      canPop: !reorderActive && !shortcutsReorderActive,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        ref
            .read(topSitesReorderModeProvider(activeSurface).notifier)
            .deactivate();
        ref
            .read(searchReorderModeProvider(activeSurface).notifier)
            .deactivate();
      },
      child: Scaffold(
        body: SafeArea(
          child: Form(
            key: formKey,
            child: ModuleSurfaceScope(
              surface: activeSurface,
              pinnedHeaderBackgroundColor: Theme.of(context).canvasColor,
              reversed: reverseList,
              child: !fieldAtBottom
                  ? keyboardHidingScrollView
                  : BottomFieldLayout(
                      body: keyboardHidingScrollView,
                      footer: ColoredBox(
                        color: colorScheme.surface,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (closeButton != null || toolbarTitle != null)
                              SizedBox(
                                height: kToolbarHeight,
                                child: Row(
                                  children: [
                                    ?closeButton,
                                    if (toolbarTitle != null)
                                      Expanded(child: toolbarTitle),
                                  ],
                                ),
                              ),
                            searchField,
                          ],
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Horizontally scrollable row of web-search filter pills.
///
/// Order: Tor toggle first (always-visible safety control), then search
/// mode, then the locale/freshness/safety filter pills. The row itself
/// scrolls horizontally — adding more chips later doesn't break the
/// layout on narrow screens.
class _WebSearchOptionsRow extends StatelessWidget {
  const _WebSearchOptionsRow();

  @override
  Widget build(BuildContext context) {
    return FadingScroll(
      fadingSize: 15,
      builder: (context, controller) {
        return SingleChildScrollView(
          controller: controller,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: const Row(
            children: [
              WebSearchStatusChip(),
              RouteThroughTorToggle(),
              SizedBox(width: 8),
              SearchModeSelector(),
              SizedBox(width: 8),
              LanguageSelector(),
              SizedBox(width: 8),
              CountrySelector(),
              SizedBox(width: 8),
              FreshnessSelector(),
              SizedBox(width: 8),
              SafeSearchSelector(),
            ],
          ),
        );
      },
    );
  }
}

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

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_mozilla_components/flutter_mozilla_components.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:synchronized/synchronized.dart';
import 'package:weblibre/core/logger.dart';
import 'package:weblibre/core/providers/router.dart';
import 'package:weblibre/core/routing/routes.dart';
import 'package:weblibre/features/browser_actions/data/models/browser_action.dart';
import 'package:weblibre/features/browser_actions/domain/entities/browser_action_feedback.dart';
import 'package:weblibre/features/browser_actions/domain/entities/browser_action_policy.dart';
import 'package:weblibre/features/browser_actions/presentation/utils/browser_action_feedback_l10n.dart';
import 'package:weblibre/features/geckoview/domain/controllers/bottom_sheet.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_close_result.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_container_selection.dart';
import 'package:weblibre/features/geckoview/domain/entities/tab_lock.dart';
import 'package:weblibre/features/geckoview/domain/providers/desktop_mode.dart';
import 'package:weblibre/features/geckoview/domain/providers/selected_tab.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_detail_state.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_session.dart';
import 'package:weblibre/features/geckoview/domain/providers/tab_state.dart';
import 'package:weblibre/features/geckoview/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/domain/providers/page_bookmark.dart';
import 'package:weblibre/features/geckoview/features/bookmarks/presentation/utils/page_bookmark_actions.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/entities/font_size_constants.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/entities/sheet.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/entities/tab_list_scope.dart';
import 'package:weblibre/features/geckoview/features/browser/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/browser/features/menu/presentation/widgets/browser_menu_sheet.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/controllers/toolbar_visibility.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/dialogs/delete_data.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/utils/close_tab_helper.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/font_size_bottom_sheet.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/share_bottom_sheet.dart';
import 'package:weblibre/features/geckoview/features/browser/presentation/widgets/translation_bottom_sheet.dart';
import 'package:weblibre/features/geckoview/features/find_in_page/presentation/controllers/find_in_page.dart';
import 'package:weblibre/features/geckoview/features/history/domain/repositories/recently_closed_tabs.dart';
import 'package:weblibre/features/geckoview/features/pwa/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/pwa/presentation/widgets/pwa_install_button.dart';
import 'package:weblibre/features/geckoview/features/readerview/presentation/controllers/readerable.dart';
import 'package:weblibre/features/geckoview/features/split_view/domain/entities/split_pair.dart';
import 'package:weblibre/features/geckoview/features/split_view/domain/providers/split_view.dart';
import 'package:weblibre/features/geckoview/features/split_view/presentation/utils/split_view_actions.dart';
import 'package:weblibre/features/geckoview/features/tabs/data/entities/tab_mode.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_cycle.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/entities/container_selection_result.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/providers/selected_container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/container.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/repositories/tab.dart';
import 'package:weblibre/features/geckoview/features/tabs/domain/services/container_freeze.dart';
import 'package:weblibre/features/geckoview/features/tabs/utils/background_tab_open.dart';
import 'package:weblibre/features/gestures/domain/repositories/gesture_settings.dart';
import 'package:weblibre/features/proxy/domain/providers/connection_activity.dart';
import 'package:weblibre/features/qr_scanner/presentation/dialogs/qr_scanner_dialog.dart';
import 'package:weblibre/features/settings/domain/providers/kept_when.dart';
import 'package:weblibre/features/user/data/models/engine_settings.dart';
import 'package:weblibre/features/user/data/models/general_settings.dart';
import 'package:weblibre/features/user/domain/presentation/utils/quit_browser.dart';
import 'package:weblibre/features/user/domain/providers.dart';
import 'package:weblibre/features/user/domain/repositories/engine_settings.dart';
import 'package:weblibre/features/user/domain/repositories/general_settings.dart';
import 'package:weblibre/features/web_feed/presentation/utils/page_feeds.dart';
import 'package:weblibre/features/web_search/domain/controllers/sandbox_capture_controller.dart';
import 'package:weblibre/presentation/widgets/reveal_feature.dart';
import 'package:weblibre/presentation/widgets/speech_to_text_button.dart';
import 'package:weblibre/utils/move_to_background.dart';

part 'browser_action_dispatcher.g.dart';

/// Carries out [BrowserAction]s against the currently selected tab.
///
/// The single meaning of every action: gestures and keyboard shortcuts only
/// resolve their trigger to an action and hand it here, so an action cannot
/// behave differently depending on how it was invoked.
@Riverpod(keepAlive: true)
class BrowserActionDispatcher extends _$BrowserActionDispatcher {
  @override
  void build() {}

  /// Runs [action] on [tabId], or on the selected tab when none is given.
  ///
  /// [tabId] is for triggers that belong to one tab, such as a swipe on its
  /// card in the tab view, so the action lands on that tab rather than on
  /// whichever one is selected.
  ///
  /// Actions that work on a page do nothing while no tab is selected; the ones
  /// that act on the browser itself (opening a tab, a screen, switching
  /// containers) still run. The ones that work on the page's content
  /// ([needsLivePage]) say the tab is asleep instead of running on a tab with
  /// no page.
  ///
  /// A binding to an action whose feature is hidden asks once whether to show
  /// that feature, and does nothing if declined: every trigger that
  /// reaches here is something the user did on purpose.
  Future<void> run(BrowserAction action, {String? tabId}) async {
    // Checked before asking to show anything: a page action with no page
    // would do nothing after the user said "Show".
    tabId ??= ref.read(selectedTabProvider);
    if (tabId == null && requiresTab(action)) return;

    try {
      // Inside the try: gestures and shortcuts never await run(), so an
      // error here would go unhandled.
      //
      // Before anything is asked or decided, like the check above: an asleep
      // tab has no page for the action to work on, and showing a feature
      // would not change that. Saying so is all there is to do; waking is the
      // user's choice (D10).
      if (tabId != null &&
          needsLivePage(action) &&
          // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
          ref.read(isTabAsleepProvider(tabId))) {
        await _showFeedback(BrowserActionFeedback.pageAsleep);
        return;
      }

      // A toggle means the opposite of what the user sees now. Showing the
      // feature below can bring a stored state back, so decide first.
      final turnGesturesOn = !ref
          .read(gestureSettingsWithDefaultsProvider)
          .effectiveEnabled;
      // The same for split view: a pair kept while it was hidden comes back on
      // screen once it is shown, but the user saw one page and asked to split.
      final splitBefore = splitToggleStateOf(
        tabId == null ? null : _shownSplitPairWith(tabId),
      );

      // Asking reports a failed save itself; the action then does not run.
      if (!await _ensureShown(action)) return;

      await _execute(
        action,
        tabId,
        turnGesturesOn: turnGesturesOn,
        splitBefore: splitBefore,
      );
    } on ContainerRefusedTabException catch (refusal) {
      // A new isolated tab, or a duplicate of one, would bring a context of
      // its own into a frozen container (D19); or the container is going.
      await _showFeedback(switch (refusal) {
        ContainerFrozenException() => BrowserActionFeedback.containerFrozen,
        ContainerBeingDeletedException() =>
          BrowserActionFeedback.containerBeingDeleted,
        ContainerStorageClearingException() =>
          BrowserActionFeedback.containerStorageClearing,
        ContainerRoutingNotReadyException() =>
          BrowserActionFeedback.containerRoutingNotReady,
      });
    } catch (error, stackTrace) {
      logger.e(
        'Error executing browser action ${action.name}',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<bool> _ensureShown(BrowserAction action) async {
    final settings = ref.read(generalSettingsWithDefaultsProvider);
    if (action.isShownIn(settings)) return true;
    if (_keptInUse(action)) return true;

    final context = await _navigatorContext();
    if (context == null || !context.mounted) return false;
    return await askToRevealFeature(
      context,
      ref.container,
      action.owningFeature,
    );
  }

  /// Whether [action] opens the screen of a connection that is in place
  /// while its feature is hidden: its status and controls stay reachable
  /// (P5), as the browser menu and Settings keep them. Adding a new one is
  /// not covered and still asks.
  ///
  /// One-off reads that hold nothing open. Their inputs are kept alive and
  /// loaded, except the container list behind "Tor is routed", which may
  /// still be loading here: then the binding asks, as it did before.
  bool _keptInUse(BrowserAction action) => switch (action) {
    // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
    BrowserAction.showTor => ref.read(torInUseProvider),
    // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
    BrowserAction.showProxySettings => ref.read(connectionsInUseProvider),
    _ => false,
  };

  /// Whether [action] needs a selected tab to mean anything.
  ///
  /// Anything not listed is assumed to act on the page, which is the safe
  /// default for a newly added action.
  static bool requiresTab(BrowserAction action) => switch (action) {
    BrowserAction.focusAddressBar ||
    BrowserAction.scanQrCode ||
    BrowserAction.voiceSearch ||
    BrowserAction.newTab ||
    BrowserAction.newPrivateTab ||
    BrowserAction.reopenClosedTab ||
    BrowserAction.selectTab1 ||
    BrowserAction.selectTab2 ||
    BrowserAction.selectTab3 ||
    BrowserAction.selectTab4 ||
    BrowserAction.selectTab5 ||
    BrowserAction.selectTab6 ||
    BrowserAction.selectTab7 ||
    BrowserAction.selectTab8 ||
    BrowserAction.selectLastTab ||
    BrowserAction.showFontSize ||
    BrowserAction.resetFontSize ||
    BrowserAction.showBrowserMenu ||
    BrowserAction.showTabView ||
    BrowserAction.showDownloads ||
    BrowserAction.showAddons ||
    BrowserAction.openSettings ||
    BrowserAction.showKeyboardShortcuts ||
    BrowserAction.clearBrowsingData ||
    BrowserAction.nextContainer ||
    BrowserAction.previousContainer ||
    BrowserAction.showHome ||
    BrowserAction.showHistory ||
    BrowserAction.showBookmarks ||
    BrowserAction.showContainers ||
    BrowserAction.toggleTabBar ||
    BrowserAction.toggleGestures ||
    BrowserAction.moveToBackground ||
    BrowserAction.quitBrowser ||
    BrowserAction.showFeeds ||
    BrowserAction.showProfiles ||
    BrowserAction.showProxySettings ||
    BrowserAction.showTor ||
    BrowserAction.showSyncSettings ||
    BrowserAction.showContentBlockerLists ||
    BrowserAction.showErrorLogs ||
    BrowserAction.showAbout ||
    BrowserAction.newContainer ||
    BrowserAction.newBookmarkFolder ||
    BrowserAction.addFeed ||
    BrowserAction.newSearchEngine ||
    BrowserAction.newProfile ||
    BrowserAction.newProxyProfile ||
    BrowserAction.backupProfile => false,
    _ => true,
  };

  /// Whether [action] works on the page's content or its engine session, which
  /// a tab that is asleep (D10) does not have: there is nothing to scroll,
  /// search, read in reader view, translate, print or take a manifest from
  /// until the user wakes it.
  ///
  /// The same actions the toolbar and the menus leave out or disable while
  /// the selected tab sleeps, so a gesture or shortcut tells the user
  /// ([BrowserActionFeedback.pageAsleep]) instead of doing nothing.
  ///
  /// Not listed, because they keep working: navigations, which wake the tab
  /// first (5.2.1); everything that reads only the tab's address or title
  /// (copy link, share, bookmarks, open in a private tab, duplicate); and
  /// whatever applies once the page loads (desktop site, font size).
  static bool needsLivePage(BrowserAction action) => switch (action) {
    BrowserAction.scrollTop ||
    BrowserAction.scrollBottom ||
    BrowserAction.pageUp ||
    BrowserAction.pageDown ||
    BrowserAction.findInPage ||
    BrowserAction.findNext ||
    BrowserAction.findPrevious ||
    BrowserAction.toggleReaderMode ||
    BrowserAction.translatePage ||
    BrowserAction.printPage ||
    BrowserAction.addToHomeScreen ||
    BrowserAction.subscribeToPageFeed => true,
    _ => false,
  };

  /// Performs [action]. [tabId] is only null for actions [requiresTab] lets
  /// through.
  ///
  /// [turnGesturesOn] is what [BrowserAction.toggleGestures] does, decided
  /// before the feature was shown; [splitBefore] is the split toggle's state
  /// as the user saw it then, for the split view toggles.
  Future<void> _execute(
    BrowserAction action,
    String? tabId, {
    required bool turnGesturesOn,
    required SplitToggleState splitBefore,
  }) async {
    final tabRepository = ref.read(tabRepositoryProvider.notifier);
    // Only evaluated by the page actions, which [run] never lets through
    // without a selected tab.
    late final pageTabId = tabId!;

    switch (action) {
      case BrowserAction.focusAddressBar:
        await _focusAddressBar(tabId);
      case BrowserAction.scanQrCode:
        final context = await _navigatorContext();
        if (context != null && context.mounted) {
          final code = (await showQrScannerDialog(context))?.code;
          if (code != null) await _searchWith(code, tabId);
        }
      case BrowserAction.voiceSearch:
        final context = await _navigatorContext();
        if (context != null && context.mounted) {
          final text = await dictateText(context);
          if (text != null) await _searchWith(text, tabId);
        }
      case BrowserAction.back:
        await ref.read(tabSessionProvider(tabId: pageTabId).notifier).goBack();
      case BrowserAction.forward:
        await ref
            .read(tabSessionProvider(tabId: pageTabId).notifier)
            .goForward();
      case BrowserAction.reload:
        await ref.read(tabSessionProvider(tabId: pageTabId).notifier).reload();
      case BrowserAction.hardReload:
        await ref
            .read(tabSessionProvider(tabId: pageTabId).notifier)
            .reload(flags: LoadUrlFlags.BYPASS_CACHE);
      case BrowserAction.scrollTop:
        await ref
            .read(tabSessionProvider(tabId: pageTabId).notifier)
            .scrollToTop();
      case BrowserAction.scrollBottom:
        await ref
            .read(tabSessionProvider(tabId: pageTabId).notifier)
            .scrollToBottom();
      case BrowserAction.pageUp:
        await ref.read(tabSessionProvider(tabId: pageTabId).notifier).pageUp();
      case BrowserAction.pageDown:
        await ref
            .read(tabSessionProvider(tabId: pageTabId).notifier)
            .pageDown();
      case BrowserAction.newTab:
        await _openNewTab(tabId);
      case BrowserAction.newPrivateTab:
        await _pushLocation(
          const SearchRoute(tabType: TabType.private).location,
        );
      case BrowserAction.closeTab:
        // Confirms the last tab of an isolation group and offers undo, like the
        // tab bar's close button: a stroke or a key press is no less likely to
        // be a mistake than a tap.
        final context = await _navigatorContext();
        if (context != null && context.mounted) {
          await closeTabWithConfirmationAndUndoUsing(
            context,
            ref.read,
            pageTabId,
          );
        }
      case BrowserAction.reopenClosedTab:
        await _reopenClosedTab();
      case BrowserAction.duplicateTab:
        final containerData = await ref
            .read(tabDataRepositoryProvider.notifier)
            .getContainerForCopy(pageTabId);
        // A duplicate of an isolated tab brings a context of its own, which a
        // frozen container refuses (D19).
        final duplicateId = await _resumingFrozen(
          () => tabRepository.duplicateTab(
            selectTabId: pageTabId,
            containerData: containerData,
            selectTab: false,
          ),
        );
        if (duplicateId != null) await _handleBackgroundTabOpened(duplicateId);
      case BrowserAction.nextTab:
        await tabRepository.selectNextTab(pageTabId);
      case BrowserAction.previousTab:
        await tabRepository.selectPreviousTab(pageTabId);
      case BrowserAction.lastUsedTab:
        await tabRepository.selectPreviouslyOpenedTab(pageTabId);
      case BrowserAction.selectTab1:
        await _selectTabAt(1);
      case BrowserAction.selectTab2:
        await _selectTabAt(2);
      case BrowserAction.selectTab3:
        await _selectTabAt(3);
      case BrowserAction.selectTab4:
        await _selectTabAt(4);
      case BrowserAction.selectTab5:
        await _selectTabAt(5);
      case BrowserAction.selectTab6:
        await _selectTabAt(6);
      case BrowserAction.selectTab7:
        await _selectTabAt(7);
      case BrowserAction.selectTab8:
        await _selectTabAt(8);
      case BrowserAction.selectLastTab:
        await _selectTabAt(null);
      case BrowserAction.moveTabBackward:
        await _moveTab(pageTabId, towardEnd: false, toEdge: false);
      case BrowserAction.moveTabForward:
        await _moveTab(pageTabId, towardEnd: true, toEdge: false);
      case BrowserAction.moveTabToStart:
        await _moveTab(pageTabId, towardEnd: false, toEdge: true);
      case BrowserAction.moveTabToEnd:
        await _moveTab(pageTabId, towardEnd: true, toEdge: true);
      case BrowserAction.togglePinTab:
        final pinned =
            ref.read(watchPinnedTabIdsProvider).value?.contains(pageTabId) ??
            false;
        await ref
            .read(tabDataRepositoryProvider.notifier)
            .setPinned(pageTabId, pinned: !pinned);
        await _showFeedback(
          pinned
              ? BrowserActionFeedback.tabUnpinned
              : BrowserActionFeedback.tabPinned,
        );
      case BrowserAction.toggleLockTab:
        final (:outcome, :wasLocked) = await tabRepository.toggleTabLocked(
          pageTabId,
        );
        await _showFeedback(switch (outcome) {
          TabLockOutcome.applied =>
            wasLocked
                ? BrowserActionFeedback.tabUnlocked
                : BrowserActionFeedback.tabLocked,
          TabLockOutcome.privateTab => BrowserActionFeedback.tabLockPrivate,
          TabLockOutcome.unlockIncomplete =>
            BrowserActionFeedback.tabUnlockIncomplete,
          TabLockOutcome.unavailable || TabLockOutcome.notPersisted =>
            wasLocked
                ? BrowserActionFeedback.tabUnlockFailed
                : BrowserActionFeedback.tabLockFailed,
        });
      case BrowserAction.nextContainer:
        await _switchContainer(ContainerCycleDirection.next);
      case BrowserAction.previousContainer:
        await _switchContainer(ContainerCycleDirection.previous);
      case BrowserAction.toggleReaderMode:
        // One-shot reads from this keep-alive service take no subscription,
        // so nothing auto-disposed is pinned by them.
        final readerableState =
            // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
            ref.read(tabStateProvider(pageTabId))?.readerableState;
        final readerActive = readerableState?.active ?? false;
        final settings = ref.read(generalSettingsWithDefaultsProvider);
        // Asking the engine for reader view on a page that has none changes
        // nothing at all, unless reader view is enforced: then it is tried on
        // any page, as the toolbar and menu do.
        final forced =
            settings.enableReadability && settings.enforceReadability;
        if (!readerActive &&
            !forced &&
            !(readerableState?.readerable ?? false)) {
          await _showFeedback(BrowserActionFeedback.readerViewUnavailable);
          return;
        }
        await ref
            .read(readerableScreenControllerProvider.notifier)
            .toggleReaderView(!readerActive);
      case BrowserAction.toggleDesktopMode:
        await ref.read(desktopModeProvider(pageTabId).notifier).toggle();
      case BrowserAction.findInPage:
        ref.read(findInPageControllerProvider(pageTabId).notifier).show();
      case BrowserAction.findNext:
        await _findNext(pageTabId, forward: true);
      case BrowserAction.findPrevious:
        await _findNext(pageTabId, forward: false);
      case BrowserAction.showFontSize:
        final context = await _navigatorContext();
        if (context != null && context.mounted) {
          await showFontSizeBottomSheet(context);
        }
      case BrowserAction.increaseFontSize:
        await _adjustFontSize(increase: true);
      case BrowserAction.decreaseFontSize:
        await _adjustFontSize(increase: false);
      case BrowserAction.resetFontSize:
        await _setFontSize(fontSizeDefault);
      case BrowserAction.showBrowserMenu:
        final context = await _navigatorContext();
        if (context != null && context.mounted) {
          await showBrowserMenuSheet(context);
        }
      case BrowserAction.showHome:
        ref.read(forceBrowserHomeProvider.notifier).request();
      case BrowserAction.toggleTabBar:
        // Keyed by the nullable tab id: the home screen, with no tab selected,
        // has a tab bar too.
        final controller = ref.read(
          toolbarVisibilityControllerProvider(tabId).notifier,
        );
        // Dismissing is the only state the user cannot leave by scrolling, so
        // the same action has to bring the bar back.
        if (ref.read(toolbarVisibilityControllerProvider(tabId)) ==
            ToolbarVisibility.dismissed) {
          controller.forceShow();
        } else {
          controller.dismiss();
        }
      case BrowserAction.toggleGestures:
        // Set rather than toggled: showing the feature may already have
        // brought stored gestures back, and toggling would turn them off.
        await ref
            .read(gestureSettingsRepositoryProvider.notifier)
            .setGesturesOn(turnGesturesOn);
        // Turned off by a gesture, gestures stop answering with no hint why.
        await _showFeedback(
          turnGesturesOn
              ? BrowserActionFeedback.gesturesEnabled
              : BrowserActionFeedback.gesturesDisabled,
        );
      case BrowserAction.showHistory:
        await _pushLocation(const HistoryRoute().location);
      case BrowserAction.showBookmarks:
        await _pushLocation(
          BookmarkListRoute(entryGuid: BookmarkRoot.root.id).location,
        );
      case BrowserAction.showContainers:
        await _pushLocation(const ContainerListRoute().location);
      case BrowserAction.showTabView:
        await _showTabView();
      case BrowserAction.showDownloads:
        await _pushLocation(const HistoryDownloadsRoute().location);
      case BrowserAction.showAddons:
        await _pushLocation(const AddonManagerRoute().location);
      case BrowserAction.openSettings:
        await _pushLocation(SettingsRoute().location);
      case BrowserAction.showKeyboardShortcuts:
        await _pushLocation(const KeyboardShortcutsOverviewRoute().location);
      case BrowserAction.toggleBookmark:
        await _openBookmarkEditor(pageTabId);
      case BrowserAction.quickToggleBookmark:
        await _toggleBookmark(pageTabId);
      case BrowserAction.sharePage:
        final context = await _navigatorContext();
        if (context != null && context.mounted) {
          await showShareBottomSheet(context, selectedTabId: pageTabId);
        }
      case BrowserAction.translatePage:
        final context = await _navigatorContext();
        if (context != null && context.mounted) {
          await showTranslationBottomSheet(context, selectedTabId: pageTabId);
        }
      case BrowserAction.printPage:
        await ref
            .read(tabSessionProvider(tabId: pageTabId).notifier)
            .printContent();
      case BrowserAction.clearBrowsingData:
        final context = await _navigatorContext();
        if (context != null && context.mounted) {
          await showDeleteDataDialog(context);
        }
      case BrowserAction.moveToBackground:
        await moveToBackground();
      case BrowserAction.openInPrivateTab:
        await _openInPrivateTab(pageTabId);
      case BrowserAction.moveTabToContainer:
        await _moveTabToContainer(pageTabId);
      case BrowserAction.splitView:
        await _toggleSplitView(pageTabId, splitBefore);
      case BrowserAction.splitWithAnotherTab:
        final context = await _navigatorContext();
        if (context != null && context.mounted) {
          await showSplitPartnerPicker(
            context,
            ref.read,
            sourceTabId: pageTabId,
            pair: _splitPairWith(pageTabId),
          );
        }
      case BrowserAction.toggleSplitSinglePage:
        if (_splitPairWith(pageTabId) == null) {
          await _showFeedback(BrowserActionFeedback.noSplitView);
        } else {
          // Decided by what was on screen: only with both pages shown does it
          // hide one. A kept pair that showing split view just brought back
          // was one page to the user, so it shows both.
          ref
              .read(splitViewControllerProvider.notifier)
              .setFocusedOnly(splitBefore == SplitToggleState.shown);
        }
      case BrowserAction.showSplitControls:
        if (_splitPairWith(pageTabId) == null) {
          await _showFeedback(BrowserActionFeedback.noSplitView);
        } else {
          ref
              .read(bottomSheetControllerProvider.notifier)
              .show(SplitViewSheet());
        }
      case BrowserAction.focusOtherSplitPane:
        final partner = _splitPairWith(pageTabId)?.partnerOf(pageTabId);
        if (partner == null) {
          await _showFeedback(BrowserActionFeedback.noSplitView);
        } else {
          await tabRepository.selectTab(partner);
        }
      case BrowserAction.swapSplitPanes:
        if (_splitPairWith(pageTabId) == null) {
          await _showFeedback(BrowserActionFeedback.noSplitView);
        } else {
          ref.read(splitViewControllerProvider.notifier).swap();
        }
      case BrowserAction.endSplitView:
        if (_splitPairWith(pageTabId) == null) {
          await _showFeedback(BrowserActionFeedback.noSplitView);
        } else {
          ref.read(splitViewControllerProvider.notifier).end();
        }
      case BrowserAction.copyLink:
        await Clipboard.setData(
          ClipboardData(text: _pageUrl(pageTabId).toString()),
        );
      case BrowserAction.siteSettings:
        // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
        final tabState = ref.read(tabStateProvider(pageTabId));
        if (tabState != null) {
          ref
              .read(bottomSheetControllerProvider.notifier)
              .show(SiteSettingsSheet(tabState: tabState));
        }
      case BrowserAction.addToHomeScreen:
        // Checked against [pageTabId], not the selected tab: a swipe on a tab
        // card installs that card's page.
        // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
        final installable = ref.read(isTabInstallableProvider(pageTabId));
        final shortcutable =
            // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
            ref.read(isTabShortcutableProvider(pageTabId));
        if (!installable && !shortcutable) {
          await _showFeedback(BrowserActionFeedback.homeScreenUnavailable);
          return;
        }

        final context = await _navigatorContext();
        if (context != null && context.mounted) {
          // A manifest makes it an installable app; without one, the site can
          // still become a plain shortcut — the same choice the menu makes.
          if (installable) {
            await showPwaInstallDialogUsing(
              context,
              ref.read,
              tabId: pageTabId,
            );
          } else {
            await showShortcutInstallDialogUsing(
              context,
              ref.read,
              tabId: pageTabId,
            );
          }
        }
      case BrowserAction.subscribeToPageFeed:
        final context = await _navigatorContext();
        if (context != null && context.mounted) {
          await subscribeToPageFeedsUsing(context, ref.read, tabId: pageTabId);
        }
      case BrowserAction.showFeeds:
        await _pushLocation(FeedListRoute().location);
      case BrowserAction.showProfiles:
        await _pushLocation(ProfileListRoute().location);
      case BrowserAction.showProxySettings:
        await _pushLocation(const ProxySettingsRoute().location);
      case BrowserAction.showTor:
        await _pushLocation(const TorProxyRoute().location);
      case BrowserAction.showSyncSettings:
        await _pushLocation(SyncSettingsRoute().location);
      case BrowserAction.showContentBlockerLists:
        await _pushLocation(UBlockFilterListsRoute().location);
      case BrowserAction.showErrorLogs:
        await _pushLocation(ErrorLogsRoute().location);
      case BrowserAction.showAbout:
        await _pushLocation(AboutRoute().location);
      case BrowserAction.newContainer:
        final container = await ref
            .read(containerRepositoryProvider.notifier)
            .createNewContainer();
        await _pushLocation(
          ContainerCreateRoute(
            containerData: jsonEncode(container.toJson()),
          ).location,
        );
      case BrowserAction.newBookmarkFolder:
        await _pushLocation(
          BookmarkFolderAddRoute(parentGuid: BookmarkRoot.mobile.id).location,
        );
      case BrowserAction.addFeed:
        await _pushLocation(const FeedAddRoute(uri: null).location);
      case BrowserAction.newSearchEngine:
        await _pushLocation(const NewUserBangRoute().location);
      case BrowserAction.newProfile:
        await _pushLocation(CreateProfileRoute().location);
      case BrowserAction.newProxyProfile:
        await _pushLocation(const SingboxProxyProfileEditorRoute().location);
      case BrowserAction.backupProfile:
        final profile = await ref.read(selectedProfileProvider.future);
        await _pushLocation(
          BackupProfileRoute(profile: jsonEncode(profile.toJson())).location,
        );
      case BrowserAction.quitBrowser:
        final context = await _navigatorContext();
        if (context != null && context.mounted) {
          await quitBrowser(context, ref.container);
        }
    }
  }

  /// The address the page actions work with: the page a sandboxed capture was
  /// taken from rather than the capture itself, like the menu's copy and share.
  Uri _pageUrl(String tabId) {
    // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
    final sandboxSource = ref.read(
      sandboxSourceUriForTabProvider(tabId: tabId),
    );
    // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
    return sandboxSource ?? ref.read(tabStateProvider(tabId))!.url;
  }

  /// Opens the page in a new private tab, in the same container, in the
  /// background like the menu's private clone, which is also why a private tab
  /// is simply duplicated.
  Future<void> _openInPrivateTab(String tabId) async {
    // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
    final tabState = ref.read(tabStateProvider(tabId));
    if (tabState == null) return;

    final containerData = await ref
        .read(tabDataRepositoryProvider.notifier)
        .getContainerForCopy(tabId);
    final tabRepository = ref.read(tabRepositoryProvider.notifier);

    final privateTabId = tabState.tabMode is PrivateTabMode
        ? await tabRepository.duplicateTab(
            selectTabId: tabId,
            containerData: containerData,
            selectTab: false,
          )
        : await tabRepository.addTab(
            url: _pageUrl(tabId),
            tabMode: TabMode.private,
            containerSelection: containerData == null
                ? const TabContainerSelection.unassigned()
                : TabContainerSelection.specific(containerData),
            selectTab: false,
          );
    await _handleBackgroundTabOpened(privateTabId);
  }

  /// Runs [open]. When a frozen container refuses the tab it opens, asks
  /// "Resume {container} and open?" and, once it is resumed, runs [open] once
  /// more. Null when the user cancelled or the Resume did not finish (the
  /// answer says so). A second refusal is thrown, and [run] says it.
  ///
  /// The screens' `openUnlessContainerRefuses` does the same, but says a
  /// refusal with a widget's messenger; an action says it with
  /// [_showFeedback], as [run] does.
  Future<T?> _resumingFrozen<T>(Future<T> Function() open) async {
    try {
      return await open();
    } on ContainerFrozenException catch (refusal) {
      final freeze = ref.read(containerFreezeServiceProvider.notifier);
      if (!await freeze.resumeToOpen(refusal.containerId) || !ref.mounted) {
        return null;
      }
      return await open();
    }
  }

  /// Follows up on a tab opened in the background the way the menu does:
  /// "New tab opened" with Switch, or switching at once, as the user chose.
  /// The new tab can look just like the one it came from, so selecting it
  /// silently would read as nothing having happened.
  Future<void> _handleBackgroundTabOpened(String tabId) async {
    final context = await _navigatorContext();
    if (context != null && context.mounted) {
      handleBackgroundTabOpenedUsing(context, ref.read, tabId);
    } else if (ref.mounted) {
      await ref.read(tabRepositoryProvider.notifier).selectTab(tabId);
    }
  }

  final _reopenLock = Lock();

  /// Reopens one closed tab per call, each after the previous one finished: a
  /// repeated key press must not pick the entry an unfinished restore is
  /// still taking off the list. A failed reopen is reported by [run]; the
  /// next one goes ahead.
  Future<void> _reopenClosedTab() =>
      _reopenLock.synchronized(_reopenNextClosedTab);

  /// Reopens the tabs closed last while the engine can still undo that, and
  /// otherwise the newest tab on the recently closed list, which is where
  /// closed tabs go once their undo has run out.
  Future<void> _reopenNextClosedTab() async {
    if (!ref.mounted) return;
    // A refused undo said why; reopening an older tab instead would not be
    // what was asked for.
    final undone = await ref.read(tabRepositoryProvider.notifier).undoClose();
    if (undone != UndoCloseOutcome.nothingToUndo) return;
    if (!ref.mounted) return;

    // The list is auto-disposed: held open until the restore is done, and
    // released right after, so this keep-alive service does not pin it.
    // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
    final subscription = ref.listen(
      recentlyClosedTabsRepositoryProvider,
      (previous, next) {},
    );
    try {
      // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
      final entries = await ref.read(
        recentlyClosedTabsRepositoryProvider.future,
      );
      final newest = entries.firstOrNull;
      final tabId = newest == null
          ? null
          // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
          : await ref
                .read(recentlyClosedTabsRepositoryProvider.notifier)
                .restore(newest, selectTab: true);
      if (tabId == null) {
        await _showFeedback(BrowserActionFeedback.noClosedTabs);
      }
    } finally {
      subscription.close();
    }
  }

  /// Asks for a container and moves the tab into it, or out of its container
  /// when the user picks "none" — the tab menu's "Assign container".
  Future<void> _moveTabToContainer(String tabId) async {
    final router = await ref.read(routerProvider.future);
    if (!ref.mounted) return;

    final selection = await router.push<ContainerSelectionResult?>(
      const ContainerSelectionRoute().location,
    );
    if (!ref.mounted) return;

    final tabData = ref.read(tabDataRepositoryProvider.notifier);
    final String? targetId;
    final Future<ContainerMoveResult> Function() move;
    switch (selection) {
      case ContainerSelectionSelected(:final containerId):
        final containerData = await ref
            .read(containerRepositoryProvider.notifier)
            .getContainerData(containerId);
        if (containerData == null) return;
        targetId = containerData.id;
        move = () => tabData.assignContainer(tabId, containerData);
      case ContainerSelectionUnassigned():
        targetId = null;
        move = () => tabData.unassignContainer(tabId);
      case null:
        return;
    }
    var result = await move();
    // A tab moves neither into nor out of a frozen container (D19): the one
    // that refused is asked to resume, and the tab moves once more, as the
    // screens do (`moveTabResumingFrozen`). Cancelled, the answer says so.
    if (result == ContainerMoveResult.containerFrozen && ref.mounted) {
      switch (await ref
          .read(containerFreezeServiceProvider.notifier)
          .resumeToMove(tabId, targetId)) {
        case true:
          result = await move();
        case false:
          return;
        case null:
          break;
      }
    }
    switch (result) {
      case ContainerMoveResult.moved:
        break;
      case ContainerMoveResult.lockedNeedsSameContext:
        await _showFeedback(BrowserActionFeedback.lockedTabCannotMove);
      case ContainerMoveResult.locksUnavailable:
        await _showFeedback(BrowserActionFeedback.tabMoveFailed);
      case ContainerMoveResult.containerBeingDeleted:
        await _showFeedback(BrowserActionFeedback.containerBeingDeleted);
      case ContainerMoveResult.containerFrozen:
        await _showFeedback(BrowserActionFeedback.containerFrozen);
      case ContainerMoveResult.containerStorageClearing:
        await _showFeedback(BrowserActionFeedback.containerStorageClearing);
    }
  }

  /// What tapping the address bar does: edit the selected tab's address, or
  /// start a new search when there is no tab.
  Future<void> _focusAddressBar(String? tabId) async {
    final tabState =
        // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
        tabId == null ? null : ref.read(tabStateProvider(tabId));

    final route = tabState == null
        ? SearchRoute(
            tabType: ref
                .read(generalSettingsWithDefaultsProvider)
                .effectiveDefaultCreateTabType,
          )
        : SearchRoute(
            tabId: tabState.id,
            searchText: searchTextForTab(
              tabState,
              // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
              ref.read(sandboxSourceUriForTabProvider(tabId: tabState.id)),
            ),
            tabType: tabState.tabMode.toTabType(),
          );

    await _pushLocation(route.location);
  }

  /// Opens the search screen with [text] in the field, like the toolbar's
  /// scan and dictation buttons: aimed at the selected tab, so submitting
  /// navigates it, or at a new tab of the default type when there is none.
  ///
  /// Never navigates by itself: a scanned code or a misheard word is untrusted
  /// input, and the user confirms it in the field first.
  Future<void> _searchWith(String text, String? tabId) async {
    final tabState =
        // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
        tabId == null ? null : ref.read(tabStateProvider(tabId));

    await _pushLocation(
      SearchRoute(
        tabId: tabState?.id,
        searchText: text.isEmpty ? SearchRoute.emptySearchText : text,
        tabType:
            tabState?.tabMode.toTabType() ??
            ref
                .read(generalSettingsWithDefaultsProvider)
                .effectiveDefaultCreateTabType,
      ).location,
    );
  }

  /// Moves the selection one container along the chip order, wrapping at the
  /// ends, and resumes that container's most recently used tab.
  ///
  /// Resuming a tab is what makes this useful from web content: leaving the
  /// selected tab behind in another container would only ever land on the home
  /// screen (see [shouldShowBrowserHome]), which is still what happens when the
  /// target container has no tabs left.
  ///
  /// Unlike the tray's two-finger swipe this cannot offer to start the
  /// container's proxy — a stroke gesture has no context to host the dialog —
  /// so it relies on [SelectedContainer.setContainerId] refusing a container
  /// whose routing is not ready, like the quick tab switcher does.
  ///
  /// Only runs while containers are shown: both actions belong to
  /// `container.core`, which [run] has already offered to show.
  Future<void> _switchContainer(ContainerCycleDirection direction) async {
    // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
    final cycleOrder = ref.read(containerCycleOrderProvider);
    final index = adjacentContainerIndex(
      cycleOrder.map((container) => container?.id).toList(),
      ref.read(selectedContainerProvider),
      direction,
    );
    if (index == null) return;

    final container = cycleOrder[index];
    if (container == null) {
      ref.read(selectedContainerProvider.notifier).clearContainer();
    } else {
      final result = await ref
          .read(selectedContainerProvider.notifier)
          .setContainerId(container.id);
      if (result == SetContainerResult.failed) return;
    }

    if (!ref.mounted) return;

    await ref
        .read(tabRepositoryProvider.notifier)
        .resumeLatestContainerTab(container?.id);
  }

  /// Opens the bookmark editor for the page, so the user picks the name and
  /// folder: the page's existing bookmark when it has one (the one picked when
  /// it has several), otherwise a new one filled in like the menu's "Add
  /// bookmark". Repeating it never removes or duplicates anything.
  Future<void> _openBookmarkEditor(String tabId) async {
    // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
    final tabState = ref.read(tabStateProvider(tabId));
    // Before the page's address: for a tab that is gone, that would open the
    // tab database for nothing (`sandboxSourceUriForTab`).
    if (tabState == null) return;
    // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
    final url = ref.read(pageBookmarkUrlProvider(tabId));
    if (url == null) return;

    await openPageBookmarkEditor(
      ref.read,
      _navigatorContext,
      url: url,
      title: tabState.titleOrAuthority,
    );
  }

  /// Adds the current page to bookmarks, or removes it if already bookmarked,
  /// as the contextual toolbar's bookmark toggle button does
  /// ([togglePageBookmark]).
  Future<void> _toggleBookmark(String tabId) async {
    // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
    final tabState = ref.read(tabStateProvider(tabId));
    // Before the page's address: for a tab that is gone, that would open the
    // tab database for nothing (`sandboxSourceUriForTab`).
    if (tabState == null) return;
    // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
    final url = ref.read(pageBookmarkUrlProvider(tabId));
    if (url == null) return;

    await togglePageBookmark(
      ref.read,
      _navigatorContext,
      url: url,
      title: tabState.titleOrAuthority,
    );
  }

  /// [BrowserAction.splitView]: the split toggle for the selected tab
  /// ([toggleSplitView]), with the picker when there is no tab to show beside
  /// it. Aimed at another tab (a swipe on its card), it shows that tab beside
  /// the current one, as the tab menu's "Show beside current tab" does.
  ///
  /// [state] is the toggle's state from before split view was shown, if it
  /// had to be ([splitBefore] in [_execute]).
  Future<void> _toggleSplitView(String tabId, SplitToggleState state) async {
    final selected = ref.read(selectedTabProvider);
    final context = await _navigatorContext();
    if (context == null || !context.mounted) return;

    if (selected != null && tabId != selected) {
      await showBesideCurrentTab(context, ref.read, tabId);
      return;
    }

    final done = await toggleSplitView(
      ref.read,
      tabId: tabId,
      state: state,
      onError: splitErrorReporter(context),
    );
    if (!done && context.mounted) {
      await showSplitPartnerPicker(context, ref.read, sourceTabId: tabId);
    }
  }

  /// The pair [tabId] is shown in, if any; null while split view is hidden.
  SplitPair? _shownSplitPairWith(String tabId) {
    final pair = ref.read(splitPairShownProvider);
    return pair != null && pair.contains(tabId) ? pair : null;
  }

  /// The split pair while it contains [tabId], i.e. while it is on screen
  /// with that page. Actions only run while split view is shown.
  SplitPair? _splitPairWith(String tabId) {
    final pair = ref.read(splitViewControllerProvider);
    return pair != null && pair.contains(tabId) ? pair : null;
  }

  /// Tells the user [feedback] in a snackbar.
  Future<void> _showFeedback(BrowserActionFeedback feedback) async {
    final context = await _navigatorContext();
    if (context != null && context.mounted) {
      showBrowserActionFeedback(context, feedback);
    }
  }

  /// Resolves the root navigator's [BuildContext] for actions that open a
  /// dialog/sheet. Null when the navigator is not currently mounted.
  Future<BuildContext?> _navigatorContext() async {
    final router = await ref.read(routerProvider.future);
    if (!ref.mounted) return null;
    return router.routerDelegate.navigatorKey.currentContext;
  }

  Future<void> _pushLocation(String location) async {
    final router = await ref.read(routerProvider.future);
    if (!ref.mounted) return;
    await router.push(location);
  }

  Future<void> _adjustFontSize({required bool increase}) {
    final current = ref.read(engineSettingsWithDefaultsProvider).fontSizeFactor;
    return _setFontSize(
      increase ? current + fontSizeStep : current - fontSizeStep,
    );
  }

  Future<void> _setFontSize(double factor) async {
    final settings = ref.read(engineSettingsWithDefaultsProvider);

    // Manual adjustment is a no-op while automatic font sizing is enabled;
    // the toolbar's font buttons say so, and so does this.
    if (settings.automaticFontSizeAdjustment) {
      await _showFeedback(BrowserActionFeedback.fontSizeAutomatic);
      return;
    }

    final rounded = (factor.clamp(fontSizeMin, fontSizeMax) * 10).round() / 10;
    if (rounded == settings.fontSizeFactor) return;

    await ref
        .read(engineSettingsRepositoryProvider.notifier)
        .updateSettings(
          (currentSettings) => currentSettings.copyWith.fontSizeFactor(rounded),
        );
  }

  /// Selects the tab at [position] in the selected container's tab bar, or its
  /// last tab when [position] is null (see [shortcutTabTarget]).
  Future<void> _selectTabAt(int? position) async {
    // The rendered order is kept alive by this provider, including the
    // selected container's rows; null means the tree data has not arrived.
    if (ref.read(sequentialTabNavigationOrderProvider).value == null) return;

    // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
    final items = ref
        .read(
          visibleTabListItemsProvider(
            containerId: ref.read(selectedContainerProvider),
            scope: TabListScope.presentation,
          ),
        )
        .value;

    final target = shortcutTabTarget([
      for (final item in items) item.tabId,
    ], position);
    if (target != null) {
      await ref.read(tabRepositoryProvider.notifier).selectTab(target);
    }
  }

  /// Moves [tabId] among its siblings along the tab bar: one place, or with
  /// [toEdge] all the way to the start or end of its group.
  ///
  /// Storage order runs against the bar when the bar shows the newest tab
  /// first, so the direction is flipped for it.
  Future<void> _moveTab(
    String tabId, {
    required bool towardEnd,
    required bool toEdge,
  }) async {
    final newestFirst =
        ref.read(generalSettingsWithDefaultsProvider).tabBarDirection ==
        TabDirection.newestFirst;

    await ref
        .read(tabDataRepositoryProvider.notifier)
        .moveTabAmongSiblings(
          tabId,
          down: towardEnd != newestFirst,
          toEdge: toEdge,
        );
  }

  /// Steps through the matches of the find bar's last search, or opens the
  /// find bar when nothing has been searched for yet.
  Future<void> _findNext(String tabId, {required bool forward}) async {
    final lastSearchText = ref
        .read(findInPageControllerProvider(tabId))
        .lastSearchText;
    final controller = ref.read(findInPageControllerProvider(tabId).notifier);

    if (lastSearchText == null || lastSearchText.isEmpty) {
      controller.show();
      return;
    }

    await controller.findNext(fallbackText: lastSearchText, forward: forward);
  }

  /// Opens the tab view the way the tab bar's tab count button does: as a
  /// sheet or as its own screen, depending on the user's setting.
  Future<void> _showTabView() async {
    if (ref.read(bottomSheetControllerProvider) != null) return;

    if (ref.read(generalSettingsWithDefaultsProvider).tabViewBottomSheet) {
      ref.read(bottomSheetControllerProvider.notifier).show(ViewTabsSheet());
    } else {
      await _pushLocation(const TabViewRoute().location);
    }
  }

  Future<void> _openNewTab(String? tabId) async {
    final router = await ref.read(routerProvider.future);
    if (!ref.mounted) return;

    final settings = ref.read(generalSettingsWithDefaultsProvider);
    final selectedTabType = tabId == null
        ? null
        : ref.read(tabStatesProvider)[tabId]?.tabMode.toTabType();

    final route = SearchRoute(
      tabType: selectedTabType ?? settings.effectiveDefaultCreateTabType,
    );
    await router.push(route.location);
  }
}

/// The tab a Ctrl+1…9 style shortcut selects in [order]: the tab at
/// [position], counted from one, or the last tab when [position] is null.
///
/// A position past the end selects nothing, as in Firefox, rather than falling
/// back to the last tab.
@visibleForTesting
String? shortcutTabTarget(List<String> order, int? position) {
  assert(position == null || position >= 1, 'Positions count from one');

  if (order.isEmpty) return null;
  if (position == null) return order.last;
  return position <= order.length ? order[position - 1] : null;
}

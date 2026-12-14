/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

import 'dart:typed_data';

import 'package:flutter_mozilla_components/src/data/models/load_url_flags.dart';
import 'package:flutter_mozilla_components/src/data/models/source.dart';
import 'package:flutter_mozilla_components/src/pigeons/gecko.g.dart'
    hide IconSource;

final _apiInstance = GeckoTabsApi();

class GeckoTabService {
  final GeckoTabsApi _api;

  GeckoTabService({GeckoTabsApi? api}) : _api = api ?? _apiInstance;

  /// The ids of every tab in the native store right now. The tab list events
  /// are debounced and can lag behind it.
  Future<List<String>> getTabIds() {
    return _api.getTabIds();
  }

  /// The selected tab in the native store right now. The selected-tab events
  /// are debounced and can lag behind it.
  Future<String?> getSelectedTabId() {
    return _api.getSelectedTabId();
  }

  /// The tabs in the native store right now that run in session context
  /// [contextId], private ones included.
  Future<List<String>> getTabIdsInContext(String contextId) {
    return _api.getTabIdsInContext(contextId);
  }

  /// The custom tabs and web app windows running in one of [contextIds].
  Future<List<String>> getCustomTabIdsInContexts(List<String> contextIds) {
    return _api.getCustomTabIdsInContexts(contextIds);
  }

  Future<void> syncEvents({
    bool onSelectedTabChange = false,
    bool onTabListChange = false,
    bool onRestoreComplete = false,
    bool onTabContentStateChange = false,
    bool onIconChange = false,
    bool onSecurityInfoStateChange = false,
    bool onHistoryStateChange = false,
    bool onFindResults = false,
    bool onThumbnailChange = false,
    bool onBrowserExtensionsChange = false,
    bool onPageExtensionsChange = false,
    bool onBrowserExtensionIcons = false,
    bool onPageExtensionIcons = false,
    bool onTranslationStateChange = false,
    bool onTabLifecycleChange = false,
  }) {
    return _api.syncEvents(
      onSelectedTabChange: onSelectedTabChange,
      onTabListChange: onTabListChange,
      onRestoreComplete: onRestoreComplete,
      onTabContentStateChange: onTabContentStateChange,
      onIconChange: onIconChange,
      onSecurityInfoStateChange: onSecurityInfoStateChange,
      onHistoryStateChange: onHistoryStateChange,
      onFindResults: onFindResults,
      onThumbnailChange: onThumbnailChange,
      onReaderableStateChange: false,
      onBrowserExtensionsChange: onBrowserExtensionsChange,
      onPageExtensionsChange: onPageExtensionsChange,
      onBrowserExtensionIcons: onBrowserExtensionIcons,
      onPageExtensionIcons: onPageExtensionIcons,
      onTranslationStateChange: onTranslationStateChange,
      onTabLifecycleChange: onTabLifecycleChange,
    );
  }

  Future<void> selectTab({required String tabId}) {
    return _api.selectTab(tabId: tabId);
  }

  /// Removes [tabId] unless it is locked, and reports what happened.
  Future<TabRemovalResult> removeTab({required String tabId}) {
    return _api.removeTab(tabId: tabId);
  }

  /// Removes [tabId], which has no row, so that it cannot be brought back,
  /// and starts its engine session's close at once; whether it is gone.
  Future<bool> removeUnsavedTab({required String tabId}) {
    return _api.removeUnsavedTab(tabId: tabId);
  }

  /// [verbatimUrl] is loaded in place of [url]'s serialisation, for an address
  /// that must reach the engine as it was written: Dart's [Uri] lowercases a
  /// host and rewrites escapes, and Android matches a `content:` authority
  /// and its grant exactly.
  Future<String> addTab({
    Uri? url,
    String? verbatimUrl,
    bool selectTab = true,
    bool startLoading = true,
    String? parentId,
    LoadUrlFlags flags = LoadUrlFlags.NONE,
    String? contextId,
    Source source = Internal.newTab,
    bool private = false,
    HistoryMetadataKey? historyMetadata,
    Map<String, String>? additionalHeaders,
    bool excludeFromHistory = false,
    bool parentIsReferrer = true,
    String? isolationHoldId,
  }) {
    return _api.addTab(
      url: verbatimUrl ?? (url ?? Uri.parse('about:blank')).toString(),
      selectTab: selectTab,
      startLoading: startLoading,
      parentId: parentId,
      flags: flags.toValue(),
      contextId: contextId,
      source: source.toValue(),
      private: private,
      historyMetadata: historyMetadata,
      additionalHeaders: additionalHeaders,
      excludeFromHistory: excludeFromHistory,
      parentIsReferrer: parentIsReferrer,
      isolationHoldId: isolationHoldId,
    );
  }

  Future<void> removeAllTabs({required bool recoverable}) {
    return _api.removeAllTabs(recoverable: recoverable);
  }

  /// Removes [ids], keeping locked tabs, and reports what happened.
  Future<TabRemovalResult> removeTabs({required List<String> ids}) {
    return _api.removeTabs(ids: ids);
  }

  Future<void> removeNormalTabs() {
    return _api.removeNormalTabs();
  }

  Future<void> removePrivateTabs() {
    return _api.removePrivateTabs();
  }

  /// The tabs the pending undo close would bring back, each with the context
  /// it ran in; empty when there is none.
  Future<List<PendingUndoTab>> pendingUndoTabs() {
    return _api.pendingUndoTabs();
  }

  /// Restores the most recently closed tabs, if the engine still has them,
  /// once they are back in the engine's store; only when they are exactly
  /// [expectedTabIds], as [pendingUndoTabs] listed them.
  ///
  /// Returns the ids of the tabs that came back; empty when there were none
  /// to restore, or other ones, and then the tab list does not change at all.
  Future<List<String>> undo(List<String> expectedTabIds) {
    return _api.undo(expectedTabIds);
  }

  /// Drops the pending undo close when it would bring back one of [tabIds] or
  /// a tab that ran in one of [contextIds]. Returns whether it dropped it.
  Future<bool> discardUndoOf({
    required List<String> tabIds,
    required List<String> contextIds,
  }) {
    return _api.discardUndoOf(tabIds, contextIds);
  }

  //restoreTabs invokes splitted
  Future<void> restoreTabsByList({
    required List<RecoverableTab> tabs,
    String? selectTabId,
    RestoreLocation restoreLocation = RestoreLocation.end,
  }) {
    return _api.restoreTabsByList(
      tabs: tabs,
      selectTabId: selectTabId,
      restoreLocation: restoreLocation,
    );
  }

  //The calls with engin storage for restore are not supported at the moment

  //selectOrAddTab invokes splitted
  /// Selects an already existing tab with the matching [HistoryMetadataKey] or otherwise
  /// creates a new tab with the given [url].
  Future<String> selectOrAddTabByHistory({
    required Uri url,
    required HistoryMetadataKey historyMetadata,
  }) {
    return _api.selectOrAddTabByHistory(
      url: url.toString(),
      historyMetadata: historyMetadata,
    );
  }

  /// Selects an already existing tab displaying [url] or otherwise creates a new tab.
  Future<String> selectOrAddTabByUrl({
    required Uri url,
    bool private = false,
    Source source = Internal.newTab,
    LoadUrlFlags flags = LoadUrlFlags.NONE,
    bool ignoreFragment = false,
  }) {
    return _api.selectOrAddTabByUrl(
      url: url.toString(),
      private: private,
      source: source.toValue(),
      flags: flags.toValue(),
      ignoreFragment: ignoreFragment,
    );
  }

  Future<String> duplicateTab({
    required String? selectTabId,
    required String? newContextId,
    bool selectNewTab = true,
    bool excludeFromHistory = false,
    String? isolationHoldId,
  }) {
    return _api.duplicateTab(
      selectTabId: selectTabId,
      selectNewTab: selectNewTab,
      newContextId: newContextId,
      excludeFromHistory: excludeFromHistory,
      isolationHoldId: isolationHoldId,
    );
  }

  Future<void> moveTabs({
    required List<String> tabIds,
    required String targetTabId,
    required bool placeAfter,
  }) {
    return _api.moveTabs(
      tabIds: tabIds,
      targetTabId: targetTabId,
      placeAfter: placeAfter,
    );
  }

  Future<String> migratePrivateTabUseCase({
    required String tabId,
    Uri? alternativeUrl,
  }) {
    return _api.migratePrivateTabUseCase(
      tabId: tabId,
      alternativeUrl: alternativeUrl?.toString(),
    );
  }

  /// DER encoding of the server certificate for [tabId], or null when the
  /// engine reports none (see `GeckoTabsApi.getSecurityCertificate`).
  Future<Uint8List?> getSecurityCertificate({required String tabId}) {
    return _api.getSecurityCertificate(tabId: tabId);
  }

  Future<List<String>> addMultipleTabs({
    required List<AddTabParams> tabs,
    String? selectTabId,
    bool excludeFromHistory = false,
  }) {
    return _api.addMultipleTabs(
      tabs: tabs,
      selectTabId: selectTabId,
      excludeFromHistory: excludeFromHistory,
    );
  }
}

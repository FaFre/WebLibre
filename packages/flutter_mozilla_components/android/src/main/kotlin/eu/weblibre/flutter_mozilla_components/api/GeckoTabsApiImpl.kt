/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.api

import eu.weblibre.flutter_mozilla_components.history.HistoryExclusions
import eu.weblibre.flutter_mozilla_components.pigeons.AddTabParams
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoTabsApi
import eu.weblibre.flutter_mozilla_components.pigeons.HistoryMetadataKey as PigeonHistoryMetadataKey
import eu.weblibre.flutter_mozilla_components.pigeons.LoadUrlFlagsValue
import eu.weblibre.flutter_mozilla_components.pigeons.PendingUndoTab
import eu.weblibre.flutter_mozilla_components.pigeons.RestoreLocation as PigeonRestoreLocation
import eu.weblibre.flutter_mozilla_components.pigeons.RecoverableTab as PigeonRecoverableTab
import eu.weblibre.flutter_mozilla_components.pigeons.SourceValue
import eu.weblibre.flutter_mozilla_components.pigeons.WebExtensionActionType
import eu.weblibre.flutter_mozilla_components.pigeons.WebExtensionData
import eu.weblibre.flutter_mozilla_components.GlobalComponents
import eu.weblibre.flutter_mozilla_components.tabs.IsolationHoldRegistry
import eu.weblibre.flutter_mozilla_components.ext.EventSequence
import eu.weblibre.flutter_mozilla_components.ext.toWebPBytes
import eu.weblibre.flutter_mozilla_components.tabs.discardUndoOf
import eu.weblibre.flutter_mozilla_components.tabs.removeTabsNonRecoverably
import eu.weblibre.flutter_mozilla_components.tabs.reportRemoval
import eu.weblibre.flutter_mozilla_components.pigeons.FindResultState
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoStateEvents
import eu.weblibre.flutter_mozilla_components.pigeons.HistoryItem
import eu.weblibre.flutter_mozilla_components.pigeons.HistoryState
import eu.weblibre.flutter_mozilla_components.pigeons.ReaderableState
import eu.weblibre.flutter_mozilla_components.pigeons.RestoreLocation
import eu.weblibre.flutter_mozilla_components.pigeons.SecurityInfoState
import eu.weblibre.flutter_mozilla_components.pigeons.TabContentState
import eu.weblibre.flutter_mozilla_components.pigeons.TabRemovalResult
import eu.weblibre.flutter_mozilla_components.pigeons.TabTranslationStateData
import eu.weblibre.flutter_mozilla_components.pigeons.TranslationEngineStateData
import eu.weblibre.flutter_mozilla_components.pigeons.TranslationLanguage
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import mozilla.components.browser.icons.BrowserIcons
import mozilla.components.browser.icons.IconRequest
import mozilla.components.browser.session.storage.RecoverableBrowserState
import mozilla.components.browser.state.action.EngineAction
import mozilla.components.browser.state.action.TabListAction
import mozilla.components.browser.state.action.TranslationsAction
import mozilla.components.browser.state.selector.findTab
import mozilla.components.browser.state.selector.findTabOrCustomTab
import mozilla.components.browser.state.selector.selectedTab
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.state.LastMediaAccessState
import mozilla.components.browser.state.state.ReaderState
import mozilla.components.browser.state.state.SessionState
import mozilla.components.browser.state.state.createTab
import mozilla.components.browser.state.state.recover.RecoverableTab
import mozilla.components.browser.state.state.recover.TabState
import mozilla.components.browser.thumbnails.storage.ThumbnailStorage
import mozilla.components.concept.base.images.ImageLoadRequest
import mozilla.components.concept.storage.HistoryMetadataKey
import mozilla.components.feature.tabs.TabsUseCases
import org.json.JSONObject
import org.mozilla.gecko.util.ThreadUtils.runOnUiThread
import mozilla.components.feature.addons.logger
import mozilla.components.concept.engine.EngineSession
import mozilla.components.concept.engine.webextension.Action
import mozilla.components.concept.engine.translate.TranslationOperation

class GeckoTabsApiImpl : GeckoTabsApi {
    companion object {
        private const val TAG = "GeckoTabsApi"
        private val coroutineScope = CoroutineScope(Dispatchers.Default)
    }

    private val components by lazy {
        requireNotNull(GlobalComponents.components) { "Components not initialized" }
    }

    private fun restoreSource(source: SourceValue): SessionState.Source {
        return SessionState.Source.restore(
            source.id.toInt(),
            source.caller?.packageId,
            source.caller?.category?.value?.toInt()
        )
    }

    private fun mapTab(tab: PigeonRecoverableTab): RecoverableTab {
        return RecoverableTab(
            engineSessionState = tab.engineSessionStateJson?.let { json ->
                components.core.engine.createSessionState(JSONObject(json))
            },
            state = TabState(
                id = tab.state.id,
                url = tab.state.url,
                parentId = tab.state.parentId,
                title = tab.state.title,
                searchTerm = tab.state.searchTerm,
                contextId = tab.state.contextId,
                readerState = ReaderState(
                    readerable = tab.state.readerState.readerable,
                    active = tab.state.readerState.active,
                    checkRequired = tab.state.readerState.checkRequired,
                    connectRequired = tab.state.readerState.connectRequired,
                    baseUrl = tab.state.readerState.baseUrl,
                    activeUrl = tab.state.readerState.activeUrl,
                    scrollY = tab.state.readerState.scrollY?.toInt()
                ),
                lastAccess = tab.state.lastAccess,
                createdAt = tab.state.createdAt,
                lastMediaAccessState = LastMediaAccessState(
                    lastMediaUrl = tab.state.lastMediaAccessState.lastMediaUrl,
                    lastMediaAccess = tab.state.lastMediaAccessState.lastMediaAccess,
                    mediaSessionActive = tab.state.lastMediaAccessState.mediaSessionActive
                ),
                private = tab.state.private,
                historyMetadata = tab.state.historyMetadata?.let { metadata ->
                    HistoryMetadataKey(
                        url = metadata.url,
                        searchTerm = metadata.searchTerm,
                        referrerUrl = metadata.referrerUrl
                    )
                },
                source = restoreSource(tab.state.source),
                index = tab.state.index.toInt(),
                hasFormData = tab.state.hasFormData
            )
        )
    }

    private fun mapRestoreLocation(location: PigeonRestoreLocation): TabListAction.RestoreAction.RestoreLocation {
        return when (location) {
            RestoreLocation.BEGINNING -> TabListAction.RestoreAction.RestoreLocation.BEGINNING
            RestoreLocation.END -> TabListAction.RestoreAction.RestoreLocation.END
            RestoreLocation.AT_INDEX -> TabListAction.RestoreAction.RestoreLocation.AT_INDEX
        }
    }

    // [sequence] is captured by the caller, synchronously, before this
    // suspends: encode/IO here can finish out of order across overlapping
    // calls for different tabs (or the same tab called again before the
    // first finishes), so grabbing EventSequence.next() in here would let a
    // slower, older change claim a higher sequence number than a faster,
    // newer one — see FlutterEventMiddleware for the same fix.
    private suspend fun handleIconChange(tab: SessionState, sequence: Long) {
        try {
            val iconBytes: ByteArray?
            if (tab.content.icon != null) {
                iconBytes = tab.content.icon?.toWebPBytes()
            } else {
                iconBytes = null
            }

            withContext(Dispatchers.Main) {
                components.flutterEvents.onIconChange(
                    sequence,
                    tab.id,
                    iconBytes
                ) { }
            }
        } catch (e: Exception) {
            logger.error("$TAG: Failed to handle icon change for tab ${tab.id}", e)
        }
    }

    private suspend fun handleThumbnailChange(tab: SessionState, sequence: Long) {
        try {
            val bitmap = components.core.thumbnailStorage.loadThumbnail(
                ImageLoadRequest(
                    id = tab.id,
                    size = 1024,
                    isPrivate = tab.content.private
                )
            ).await()

            bitmap?.let {
                val bytes = it.toWebPBytes()
                withContext(Dispatchers.Main) {
                    components.flutterEvents.onThumbnailChange(
                        sequence,
                        tab.id,
                        bytes
                    ) { }
                }
            }
        } catch (e: Exception) {
            logger.error("$TAG: Failed to handle thumbnail change for tab ${tab.id}", e)
        }
    }

    override fun getTabIds(): List<String> {
        return components.core.store.state.tabs.map { it.id }
    }

    override fun getSelectedTabId(): String? {
        return components.core.store.state.selectedTabId
    }

    override fun getTabIdsInContext(contextId: String): List<String> {
        return components.core.store.state.tabs
            .filter { it.contextId == contextId }
            .map { it.id }
    }

    // Mid-handover too: a window whose session the outgoing store still holds
    // is running, and a deletion or freeze checking for it must find it.
    override fun getCustomTabIdsInContexts(contextIds: List<String>): List<String> =
        GlobalComponents.customTabIdsInContexts(contextIds)

    override fun syncEvents(
        onSelectedTabChange: Boolean,
        onTabListChange: Boolean,
        onRestoreComplete: Boolean,
        onTabContentStateChange: Boolean,
        onIconChange: Boolean,
        onSecurityInfoStateChange: Boolean,
        onReaderableStateChange: Boolean,
        onHistoryStateChange: Boolean,
        onFindResults: Boolean,
        onThumbnailChange: Boolean,
        onBrowserExtensionsChange: Boolean,
        onPageExtensionsChange: Boolean,
        onBrowserExtensionIcons: Boolean,
        onPageExtensionIcons: Boolean,
        onTranslationStateChange: Boolean,
        onTabLifecycleChange: Boolean,
    ) {
        try {
            val tabs = components.core.store.state.tabs.map { it.copy() }
            val selectedTab = components.core.store.state.selectedTabId

            if (onSelectedTabChange) {
                components.flutterEvents.onSelectedTabChange(
                    EventSequence.next(),
                    selectedTab
                ) { }
            }

            if (onTabListChange) {
                components.flutterEvents.onTabListChange(
                    EventSequence.next(),
                    tabs.map { it.id }) { }
            }

            if (onRestoreComplete) {
                components.flutterEvents.onRestoreCompleteChange(
                    EventSequence.next(),
                    components.core.store.state.restoreComplete
                ) { }
            }

            if (onTabLifecycleChange) {
                components.core.tabLifecycle.states().forEach { state ->
                    components.flutterEvents.onTabLifecycleChange(EventSequence.next(), state) { }
                }
            }

            tabs.forEach { tab ->
                if (onTabContentStateChange) {
                    components.flutterEvents.onTabContentStateChange(
                        EventSequence.next(),
                        TabContentState(
                            id = tab.id,
                            parentId = tab.parentId,
                            contextId = tab.contextId,
                            url = tab.content.url,
                            title = tab.content.title,
                            progress = tab.content.progress.toLong(),
                            isPrivate = tab.content.private,
                            isFullScreen = tab.content.fullScreen,
                            isLoading = tab.content.loading,
                            showToolbarAsExpanded = tab.content.showToolbarAsExpanded,
                        )
                    ) { }
                }

                if (onIconChange) {
                    val sequence = EventSequence.next()
                    coroutineScope.launch { handleIconChange(tab, sequence) }
                }

                if (onSecurityInfoStateChange) {
                    components.flutterEvents.onSecurityInfoStateChange(
                        EventSequence.next(),
                        tab.id,
                        SecurityInfoState(
                            tab.content.securityInfo.isSecure,
                            tab.content.securityInfo.host,
                            tab.content.securityInfo.issuer
                        )
                    ) { }
                }

                if (onReaderableStateChange) {
                    components.flutterEvents.onReaderableStateChange(
                        EventSequence.next(),
                        tab.id,
                        ReaderableState(
                            tab.readerState.readerable,
                            tab.readerState.active
                        )
                    ) { }
                }

                if (onHistoryStateChange) {
                    components.flutterEvents.onHistoryStateChange(
                        EventSequence.next(),
                        tab.id,
                        HistoryState(
                            items = tab.content.history.items.map { item ->
                                HistoryItem(url = item.uri, title = item.title)
                            },
                            currentIndex = tab.content.history.currentIndex.toLong(),
                            canGoBack = tab.content.canGoBack,
                            canGoForward = tab.content.canGoForward
                        )
                    ) { }
                }

                if (onFindResults) {
                    components.flutterEvents.onFindResults(
                        EventSequence.next(),
                        tab.id,
                        tab.content.findResults.map { result ->
                            FindResultState(
                                activeMatchOrdinal = result.activeMatchOrdinal.toLong(),
                                numberOfMatches = result.numberOfMatches.toLong(),
                                isDoneCounting = result.isDoneCounting
                            )
                        }
                    ) { }
                }

                if (onThumbnailChange) {
                    val sequence = EventSequence.next()
                    coroutineScope.launch { handleThumbnailChange(tab, sequence) }
                }
            }

            // Sync extension events
            if (onBrowserExtensionsChange || onPageExtensionsChange ||
                onBrowserExtensionIcons || onPageExtensionIcons) {
                syncExtensionEvents(
                    onBrowserExtensionsChange,
                    onPageExtensionsChange,
                    onBrowserExtensionIcons,
                    onPageExtensionIcons
                )
            }

            // Sync translation events
            if (onTranslationStateChange) {
                syncTranslationEvents(tabs)
            }
        } catch (e: Exception) {
            logger.error("$TAG: Failed to sync events", e)
        }
    }

    private fun syncTranslationEvents(tabs: List<mozilla.components.browser.state.state.TabSessionState>) {
        try {
            val browserState = components.core.store.state

            // Retry initialization when support status is still unknown.
            if (browserState.translationEngine.isEngineSupported == null) {
                components.core.store.dispatch(TranslationsAction.InitTranslationsBrowserState)
            }

            // Fetch supported languages when engine is supported but languages are still missing.
            if (
                browserState.translationEngine.isEngineSupported == true &&
                (
                    browserState.translationEngine.supportedLanguages?.fromLanguages == null ||
                        browserState.translationEngine.supportedLanguages?.toLanguages == null
                    )
            ) {
                components.core.store.dispatch(
                    TranslationsAction.OperationRequestedAction(
                        tabId = browserState.selectedTabId,
                        operation = TranslationOperation.FETCH_SUPPORTED_LANGUAGES,
                    )
                )
            }

            val translationEngine = browserState.translationEngine

            // Emit browser-level engine state
            val fromLanguages = translationEngine.supportedLanguages?.fromLanguages?.map { lang ->
                TranslationLanguage(code = lang.code, localizedDisplayName = lang.localizedDisplayName ?: lang.code)
            }
            val toLanguages = translationEngine.supportedLanguages?.toLanguages?.map { lang ->
                TranslationLanguage(code = lang.code, localizedDisplayName = lang.localizedDisplayName ?: lang.code)
            }

            components.flutterEvents.onTranslationEngineStateChange(
                EventSequence.next(),
                TranslationEngineStateData(
                    isEngineSupported = translationEngine.isEngineSupported,
                    fromLanguages = fromLanguages,
                    toLanguages = toLanguages,
                )
            ) { }

            // Emit per-tab translation state
            tabs.forEach { tab ->
                val translationsState = tab.translationsState
                components.flutterEvents.onTabTranslationStateChange(
                    EventSequence.next(),
                    TabTranslationStateData(
                        tabId = tab.id,
                        isTranslated = translationsState.isTranslated,
                        isTranslateProcessing = translationsState.isTranslateProcessing,
                        isOfferTranslate = translationsState.isOfferTranslate,
                        isExpectedTranslate = translationsState.isExpectedTranslate,
                        detectedLanguageCode = translationsState.translationEngineState?.detectedLanguages?.documentLangTag,
                        userPreferredLanguageCode = translationsState.translationEngineState?.detectedLanguages?.userPreferredLangTag,
                        requestedFromLanguage = translationsState.translationEngineState?.requestedTranslationPair?.fromLanguage,
                        requestedToLanguage = translationsState.translationEngineState?.requestedTranslationPair?.toLanguage,
                        translationErrorName = translationsState.translationError?.errorName,
                        displayError = translationsState.translationError?.displayError,
                    )
                ) { }
            }
        } catch (e: Exception) {
            logger.error("$TAG: Failed to sync translation events", e)
        }
    }

    private fun syncExtensionEvents(
        onBrowserExtensionsChange: Boolean,
        onPageExtensionsChange: Boolean,
        onBrowserExtensionIcons: Boolean,
        onPageExtensionIcons: Boolean
    ) {
        try {
            val state = components.core.store.state
            val selectedTab = state.selectedTab
            val extensions = state.extensions.values.filter { it.enabled }

            extensions.forEach { extension ->
                // Send what WebExtensionToolbarFeature sends: the actions as the
                // selected tab shows them. The feature only re-sends when the
                // tab's extension state changes, so anything else sent here
                // would stay on screen until then.
                if (extension.allowedInPrivateBrowsing == false && selectedTab?.content?.private == true) {
                    return@forEach
                }

                val tabActions = selectedTab?.extensionState?.get(extension.id)
                val browserAction = extension.browserAction
                val pageAction = extension.pageAction

                // Sync browser action
                if (browserAction != null) {
                    if (onBrowserExtensionsChange) {
                        val shownAction = browserAction.copyWithOverride(tabActions?.browserAction)
                        val data = WebExtensionData(
                            extensionId = extension.id,
                            title = shownAction.title,
                            enabled = shownAction.enabled,
                            badgeText = shownAction.badgeText,
                            badgeTextColor = shownAction.badgeTextColor?.toLong(),
                            badgeBackgroundColor = shownAction.badgeBackgroundColor?.toLong(),
                        )
                        components.addonEvents.onUpsertWebExtensionAction(
                            EventSequence.next(),
                            extension.id,
                            WebExtensionActionType.BROWSER,
                            data
                        ) { }
                    }

                    if (onBrowserExtensionIcons) {
                        syncExtensionIcon(extension.id, browserAction, WebExtensionActionType.BROWSER)
                    }
                }

                // Sync page action. Unlike browser actions, page actions are
                // only shown while enabled.
                val shownPageAction = pageAction?.copyWithOverride(tabActions?.pageAction)
                if (pageAction != null && shownPageAction?.enabled == true) {
                    if (onPageExtensionsChange) {
                        val data = WebExtensionData(
                            extensionId = extension.id,
                            title = shownPageAction.title,
                            enabled = shownPageAction.enabled,
                            badgeText = shownPageAction.badgeText,
                            badgeTextColor = shownPageAction.badgeTextColor?.toLong(),
                            badgeBackgroundColor = shownPageAction.badgeBackgroundColor?.toLong(),
                        )
                        components.addonEvents.onUpsertWebExtensionAction(
                            EventSequence.next(),
                            extension.id,
                            WebExtensionActionType.PAGE,
                            data
                        ) { }
                    }

                    if (onPageExtensionIcons) {
                        syncExtensionIcon(extension.id, pageAction, WebExtensionActionType.PAGE)
                    }
                }
            }
        } catch (e: Exception) {
            logger.error("$TAG: Failed to sync extension events", e)
        }
    }

    /**
     * Loads [action]'s icon and sends it. The global action's icon, like
     * WebExtensionToolbarFeature: per-tab icons are not mirrored.
     */
    private fun syncExtensionIcon(
        extensionId: String,
        action: Action,
        actionType: WebExtensionActionType,
    ) {
        // Taken before the load and encode, which can finish out of order —
        // see handleIconChange.
        val sequence = EventSequence.next()
        coroutineScope.launch(Dispatchers.Main) {
            try {
                val icon = action.loadIcon?.invoke(128) ?: return@launch
                val imageBytes = withContext(Dispatchers.Default) { icon.toWebPBytes() }
                components.addonEvents.onUpdateWebExtensionIcon(
                    sequence,
                    extensionId,
                    actionType,
                    imageBytes
                ) { }
            } catch (e: Exception) {
                logger.error("$TAG: Failed to load ${actionType.name.lowercase()} action icon for $extensionId", e)
            }
        }
    }

    override fun selectTab(tabId: String) {
        try {
            components.useCases.tabsUseCases.selectTab(tabId = tabId)
            logger.debug("$TAG: Selected tab $tabId")
        } catch (e: Exception) {
            logger.error("$TAG: Failed to select tab $tabId", e)
            throw e
        }
    }

    override fun removeTab(tabId: String): TabRemovalResult {
        try {
            val result = components.core.store.reportRemoval(listOf(tabId)) {
                components.useCases.tabsUseCases.removeTab(tabId = tabId)
            }
            logger.debug("$TAG: Removed tab $tabId: $result")
            return result
        } catch (e: Exception) {
            logger.error("$TAG: Failed to remove tab $tabId", e)
            throw e
        }
    }

    override suspend fun removeUnsavedTab(tabId: String): Boolean {
        val core = components.core
        val removed = withContext(Dispatchers.Main) {
            val store = core.store
            // Taken before the removal unlinks it; the removal only schedules
            // its close (TabsRemovedMiddleware).
            val engineSession = store.state.findTab(tabId)?.engineState?.engineSession
            // Not undoable, and kept off recently closed: with no row, a tab
            // brought back from either has no container to load in.
            val removed = store.removeTabsNonRecoverably(
                listOf(tabId),
                beforeRemoval = core.recentlyClosedFilterMiddleware::discard,
            )
            if (tabId in removed) {
                // GeckoSession.close is a no-op once closed, so the scheduled
                // close that follows does nothing. It only starts the teardown
                // on Gecko's thread; nothing reports when that is done.
                engineSession?.close()
            }
            tabId in removed
        }
        if (!removed) {
            logger.warn("$TAG: Unsaved tab $tabId not removed")
            return false
        }
        // Durable before it returns: an autosave may have written the tab
        // already, and a process that ends before the next one would restore
        // it with no row to say its container, nor a hold for its context.
        // The writer saves the store as it is when it writes, so no autosave
        // that read the store before the removal lands after this.
        withContext(Dispatchers.IO) {
            core.sessionWriter.saveCurrentStateOrThrow()
        }
        return true
    }

    override fun addTab(
        url: String,
        selectTab: Boolean,
        startLoading: Boolean,
        parentId: String?,
        flags: LoadUrlFlagsValue,
        contextId: String?,
        source: SourceValue,
        private: Boolean,
        historyMetadata: PigeonHistoryMetadataKey?,
        additionalHeaders: Map<String, String>?,
        excludeFromHistory: Boolean,
        parentIsReferrer: Boolean,
        isolationHoldId: String?,
    ): String {
        try {
            val loadFlags = EngineSession.LoadUrlFlags.select(flags.value.toInt())

            // Inlined from TabsUseCases.AddNewTabUseCase so the exclusion can be
            // marked *between* creating the tab and dispatching it, exactly as
            // addMultipleTabs does. `Store.dispatch` runs the middleware chain
            // synchronously on the calling thread, so by the time the use case
            // returned an id, HistoryMetadataMiddleware had already observed
            // AddTabAction and written the tab's first Places metadata — and with
            // the id still unmarked, a container without cookie isolation has no
            // contextId to be recognised by either.
            val tab = createTab(
                url = url,
                private = private,
                source = restoreSource(source),
                contextId = contextId,
                parent = parentId?.let { components.core.store.state.findTab(it) },
                historyMetadata = historyMetadata?.let { metadata ->
                    HistoryMetadataKey(
                        url = metadata.url,
                        searchTerm = metadata.searchTerm,
                        referrerUrl = metadata.referrerUrl
                    )
                },
                initialLoadFlags = loadFlags,
                initialAdditionalHeaders = additionalHeaders,
                desktopMode = components.core.store.state.desktopMode,
            )

            if (excludeFromHistory) {
                HistoryExclusions.markProvisional(tab.id)
            }
            // Before the tab exists: a Dart run recreated from here on finds
            // the open by its tab.
            IsolationHoldRegistry.recordTab(isolationHoldId, tab.id)

            components.core.store.dispatch(
                TabListAction.AddTabAction(tab, select = selectTab)
            )

            if (startLoading) {
                components.core.store.dispatch(
                    EngineAction.LoadUrlAction(
                        tabId = tab.id,
                        url = url,
                        flags = loadFlags,
                        additionalHeaders = additionalHeaders,
                        // With the parent included, Gecko loads the page with
                        // the parent page as triggering principal; content may
                        // not link to privileged about: pages that way.
                        includeParent = parentIsReferrer
                    )
                )
            }

            logger.debug("$TAG: Added new tab with ID ${tab.id}")
            return tab.id
        } catch (e: Exception) {
            logger.error("$TAG: Failed to add tab", e)
            throw e
        }
    }

    override fun removeAllTabs(recoverable: Boolean) {
        try {
            components.useCases.tabsUseCases.removeAllTabs(recoverable = recoverable)
            logger.debug("$TAG: Removed all tabs, recoverable: $recoverable")
        } catch (e: Exception) {
            logger.error("$TAG: Failed to remove all tabs", e)
            throw e
        }
    }

    override fun removeTabs(ids: List<String>): TabRemovalResult {
        try {
            val result = components.core.store.reportRemoval(ids) {
                components.useCases.tabsUseCases.removeTabs(ids = ids)
            }
            logger.debug("$TAG: Removed tabs: ${ids.joinToString()}: $result")
            return result
        } catch (e: Exception) {
            logger.error("$TAG: Failed to remove tabs", e)
            throw e
        }
    }

    override fun removeNormalTabs() {
        try {
            components.useCases.tabsUseCases.removeNormalTabs()
            logger.debug("$TAG: Removed all normal tabs")
        } catch (e: Exception) {
            logger.error("$TAG: Failed to remove normal tabs", e)
            throw e
        }
    }

    override fun removePrivateTabs() {
        try {
            components.useCases.tabsUseCases.removePrivateTabs()
            logger.debug("$TAG: Removed all private tabs")
        } catch (e: Exception) {
            logger.error("$TAG: Failed to remove private tabs", e)
            throw e
        }
    }

    /**
     * Undoes the last close and answers once its tabs are back in the store.
     *
     * AC's `UndoMiddleware` restores in a coroutine it launches on the main
     * thread, after the undo was dispatched, from the undo history as it was at
     * that moment: clearing the history afterwards (`discardUndoOf`) does not
     * stop it. So the undo is not over when the dispatch returns, and the app
     * holds off container deletions until this answers.
     */
    override fun pendingUndoTabs(): List<PendingUndoTab> =
        components.core.store.state.undoHistory.tabs.map { PendingUndoTab(it.state.id, it.state.contextId) }

    override suspend fun undo(expectedTabIds: List<String>): List<String> = withContext(Dispatchers.Main) {
        try {
            val store = components.core.store
            // Read before dispatching, the way UndoMiddleware.restore reads it. With none
            // recoverable (the history is empty, or its timeout cleared it) the undo is a
            // no-op and the app hears nothing back.
            val undone = store.state.undoHistory.tabs.map { it.state.id }
            if (undone.isEmpty()) return@withContext emptyList()
            // A close since the caller checked them replaced the undo: not what it checked.
            if (undone.toSet() != expectedTabIds.toSet()) {
                logger.debug("$TAG: Undo skipped: it would restore other tabs than the ones checked")
                return@withContext emptyList()
            }

            components.useCases.tabsUseCases.undo()
            val landed = withTimeoutOrNull(UNDO_RESTORE_TIMEOUT_MILLIS) {
                store.stateFlow.first { state ->
                    val open = state.tabs.mapTo(HashSet()) { it.id }
                    undone.all { it in open }
                }
            }
            if (landed == null) {
                logger.warn("$TAG: Undone tabs not all back after ${UNDO_RESTORE_TIMEOUT_MILLIS}ms")
            }
            val restored = undone.filter { store.state.findTab(it) != null }
            logger.debug("$TAG: Performed undo operation (restored ${restored.size} tabs)")
            restored
        } catch (e: Exception) {
            if (e is CancellationException) throw e
            logger.error("$TAG: Failed to perform undo", e)
            throw e
        }
    }

    override fun discardUndoOf(tabIds: List<String>, contextIds: List<String>): Boolean {
        try {
            val discarded = components.core.store.discardUndoOf(tabIds.toSet(), contextIds.toSet())
            logger.debug("$TAG: Undo discarded for a deleted container: $discarded")
            return discarded
        } catch (e: Exception) {
            logger.error("$TAG: Failed to discard the pending undo", e)
            throw e
        }
    }

    override fun restoreTabsByList(
        tabs: List<PigeonRecoverableTab>,
        selectTabId: String?,
        restoreLocation: PigeonRestoreLocation
    ) {
        try {
            components.useCases.tabsUseCases.restore(
                tabs = tabs.map { mapTab(it) },
                restoreLocation = mapRestoreLocation(restoreLocation),
                selectTabId = selectTabId
            )
            logger.debug("$TAG: Restored ${tabs.size} tabs")
        } catch (e: Exception) {
            logger.error("$TAG: Failed to restore tabs", e)
            throw e
        }
    }

    // The two selectOrAddTab entry points below deliberately carry no
    // excludeFromHistory flag, unlike addTab/addMultipleTabs/duplicateTab. Neither
    // this API nor AC's SelectOrAddUseCase takes a contextId, so a tab created
    // here has none — and Dart's `syncTabs` inserts the row it discovers with no
    // container_id. The tab is therefore uncontained in both stores and correctly
    // records history; there is no exclusion to mark, provisional or otherwise.
    //
    // If a contextId or container is ever threaded through either method, that
    // stops being true and they need the same createTab → markProvisional →
    // dispatch shape as addTab: a tab is always absent from `knownTabIds` when
    // AddTabAction is observed, so the provisional mark is the only thing that can
    // identify it as excluded to HistoryMetadataMiddleware.
    override fun selectOrAddTabByHistory(
        url: String,
        historyMetadata: PigeonHistoryMetadataKey
    ): String {
        try {
            return components.useCases.tabsUseCases.selectOrAddTab(
                url = url,
                historyMetadata = HistoryMetadataKey(
                    url = historyMetadata.url,
                    searchTerm = historyMetadata.searchTerm,
                    referrerUrl = historyMetadata.referrerUrl
                )
            ).also {
                logger.debug("$TAG: Selected or added tab by history with ID $it")
            }
        } catch (e: Exception) {
            logger.error("$TAG: Failed to select or add tab by history", e)
            throw e
        }
    }

    override fun selectOrAddTabByUrl(
        url: String,
        private: Boolean,
        source: SourceValue,
        flags: LoadUrlFlagsValue,
        ignoreFragment: Boolean
    ): String {
        try {
            return components.useCases.tabsUseCases.selectOrAddTab(
                url = url,
                private = private,
                source = restoreSource(source),
                flags = EngineSession.LoadUrlFlags.select(flags.value.toInt()),
                ignoreFragment = ignoreFragment
            ).also {
                logger.debug("$TAG: Selected or added tab by URL with ID $it")
            }
        } catch (e: Exception) {
            logger.error("$TAG: Failed to select or add tab by URL", e)
            throw e
        }
    }

    override fun duplicateTab(
        selectTabId: String?,
        selectNewTab: Boolean,
        newContextId: String?,
        excludeFromHistory: Boolean,
        isolationHoldId: String?,
    ): String {
        try {
            val tabState = selectTabId?.let { components.core.store.state.findTab(it) }
                ?: throw IllegalArgumentException("Tab not found")

            val duplicate = createTab(
                url = tabState.content.url,
                private = tabState.content.private,
                contextId = newContextId,
                parent = tabState,
                engineSessionState = tabState.engineState.engineSessionState,
            )

            // Before dispatching: the duplicate carries the source's URL, so
            // HistoryMetadataMiddleware writes its Places metadata while handling
            // AddTabAction — synchronously, inside the dispatch below. See addTab.
            if (excludeFromHistory) {
                HistoryExclusions.markProvisional(duplicate.id)
            }
            IsolationHoldRegistry.recordTab(isolationHoldId, duplicate.id)

            components.core.store.dispatch(
                TabListAction.AddTabAction(
                    duplicate,
                    select = selectNewTab,
                ),
            )

            logger.debug("$TAG: Duplicated tab $selectTabId to new tab ${duplicate.id}")

            return duplicate.id
        } catch (e: Exception) {
            logger.error("$TAG: Failed to duplicate tab", e)
            throw e
        }
    }

    override fun moveTabs(tabIds: List<String>, targetTabId: String, placeAfter: Boolean) {
        try {
            components.useCases.tabsUseCases.moveTabs(
                tabIds = tabIds,
                targetTabId = targetTabId,
                placeAfter = placeAfter
            )
            logger.debug("$TAG: Moved tabs ${tabIds.joinToString()} to $targetTabId")
        } catch (e: Exception) {
            logger.error("$TAG: Failed to move tabs", e)
            throw e
        }
    }

    override fun migratePrivateTabUseCase(tabId: String, alternativeUrl: String?): String {
        try {
            return components.useCases.tabsUseCases.migratePrivateTabUseCase(
                tabId = tabId,
                alternativeUrl = alternativeUrl
            ).also {
                logger.debug("$TAG: Migrated private tab $tabId")
            }
        } catch (e: Exception) {
            logger.error("$TAG: Failed to migrate private tab", e)
            throw e
        }
    }

    override fun getSecurityCertificate(tabId: String): ByteArray? {
        return components.core.store.state.findTabOrCustomTab(tabId)
            ?.content?.securityInfo?.certificate?.encoded
    }

    override fun addMultipleTabs(
        tabs: List<AddTabParams>,
        selectTabId: String?,
        excludeFromHistory: Boolean
    ): List<String> {
        try {
            val tabSessionStates = tabs.map { params ->
                createTab(
                    url = params.url,
                    private = params.private,
                    source = restoreSource(params.source),
                    contextId = params.contextId,
                    //ParentId currently not supported for multiple tabs
                    //parent = params.parentId?.let { components.core.store.state.findTab(it) },
                    historyMetadata = params.historyMetadata?.let { metadata ->
                        HistoryMetadataKey(
                            url = metadata.url,
                            searchTerm = metadata.searchTerm,
                            referrerUrl = metadata.referrerUrl
                        )
                    },
                    desktopMode = components.core.store.state.desktopMode
                )
            }

            // Before the tabs are dispatched (and therefore before any of them can
            // load): see addTab.
            if (excludeFromHistory) {
                tabSessionStates.forEach { HistoryExclusions.markProvisional(it.id) }
            }
            tabs.zip(tabSessionStates).forEach { (params, tab) ->
                IsolationHoldRegistry.recordTab(params.isolationHoldId, tab.id)
            }

            components.core.store.dispatch(
                TabListAction.AddMultipleTabsAction(
                    tabs = tabSessionStates
                )
            )

            // Load URLs for tabs that need loading
            tabs.zip(tabSessionStates).forEach { (params, tabState) ->
                if (params.startLoading) {
                    components.core.store.dispatch(
                        EngineAction.LoadUrlAction(
                            tabId = tabState.id,
                            url = params.url,
                            flags = EngineSession.LoadUrlFlags.select(params.flags.value.toInt()),
                            additionalHeaders = params.additionalHeaders,
                            includeParent = true
                        )
                    )
                }
            }

            selectTabId?.let {
                components.useCases.tabsUseCases.selectTab(tabId = it)
            }

            val createdTabIds = tabSessionStates.map { it.id }
            logger.debug("$TAG: Added ${tabs.size} tabs: ${createdTabIds.joinToString()}")
            return createdTabIds
        } catch (e: Exception) {
            logger.error("$TAG: Failed to add multiple tabs", e)
            throw e
        }
    }
}

/**
 * How long [GeckoTabsApiImpl.undo] waits for AC's restore, which is one
 * dispatch on the main thread away; only a stalled main thread takes longer.
 */
private const val UNDO_RESTORE_TIMEOUT_MILLIS = 5_000L

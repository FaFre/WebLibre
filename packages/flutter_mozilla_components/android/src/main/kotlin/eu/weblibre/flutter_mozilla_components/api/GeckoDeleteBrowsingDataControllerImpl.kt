/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.api

import androidx.core.net.toUri
import eu.weblibre.flutter_mozilla_components.GlobalComponents
import eu.weblibre.flutter_mozilla_components.pigeons.ClearDataType
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoDeleteBrowsingDataController
import eu.weblibre.flutter_mozilla_components.middleware.clearRecentlyClosedTabs
import eu.weblibre.flutter_mozilla_components.tabs.TabCloseProtection
import eu.weblibre.flutter_mozilla_components.tabs.removeTabsNonRecoverably
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import mozilla.components.browser.engine.gecko.await
import mozilla.components.browser.state.action.EngineAction
import mozilla.components.browser.state.selector.allTabs
import mozilla.components.browser.state.selector.normalTabs
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.state.SessionState
import mozilla.components.browser.session.storage.RecoverableBrowserState
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.concept.engine.Engine
import mozilla.components.concept.engine.translate.ModelManagementOptions
import mozilla.components.concept.engine.translate.ModelOperation
import mozilla.components.concept.engine.translate.OperationLevel
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException


/** How long a session context's data clear may take ([GeckoDeleteBrowsingDataControllerImpl.clearDataForSessionContext]). */
private const val SESSION_CONTEXT_CLEAR_TIMEOUT_MILLIS = 30_000L

/**
 * The session context clears Gecko is still running, by context, until Gecko
 * answers each: done or failed. A clear reported failed for taking too long
 * ([SESSION_CONTEXT_CLEAR_TIMEOUT_MILLIS]) is not cancelled and stays here,
 * so a caller can wait for it to end before it lets anything use the context
 * again ([GeckoDeleteBrowsingDataControllerImpl.awaitSessionContextClearsSettled]).
 * Kept in the process, as the clears are.
 */
internal object UnsettledContextClears {
    private val running = HashMap<String, MutableSet<CompletableDeferred<Unit>>>()

    @Synchronized
    fun begin(contextId: String): CompletableDeferred<Unit> =
        CompletableDeferred<Unit>().also { running.getOrPut(contextId) { mutableSetOf() }.add(it) }

    @Synchronized
    fun end(contextId: String, clear: CompletableDeferred<Unit>) {
        clear.complete(Unit)
        val clears = running[contextId] ?: return
        clears.remove(clear)
        if (clears.isEmpty()) running.remove(contextId)
    }

    @Synchronized
    fun of(contextIds: Collection<String>): List<CompletableDeferred<Unit>> =
        contextIds.flatMap { running[it].orEmpty() }

    /** Whether Gecko has not answered every clear of [contextId] yet. */
    @Synchronized
    fun isClearing(contextId: String?): Boolean = contextId != null && contextId in running

    /** Every context [isClearing] says so of. */
    @Synchronized
    fun contextIds(): List<String> = running.keys.toList()
}

/**
 * GeckoView's history clear flag (`HISTORY` in `GeckoViewStorageController.sys.mjs`,
 * mapped to `nsIClearDataService.CLEAR_HISTORY`), which neither GeckoView's Java API
 * nor [Engine.BrowsingData] names.
 */
private const val GECKO_CLEAR_HISTORY = 1 shl 3

class GeckoDeleteBrowsingDataControllerImpl : GeckoDeleteBrowsingDataController {
    private val components by lazy {
        requireNotNull(GlobalComponents.components) { "Components not initialized" }
    }

    /**
     * GeckoView's storage clearing APIs warn that any open session may re-accumulate
     * previously cleared data. We synchronously close the underlying [EngineSession]
     * (so its in-memory cookie/storage state is torn down before the clear runs) and
     * then unlink it from the browser store. The next reload spins up a fresh engine
     * session that reads from the cleared storage.
     *
     * NOTE: We deliberately don't use [EngineAction.SuspendEngineSessionAction] here -
     * its middleware runs `engineSession.close()` inside a `scope.launch`, racing with
     * the `clearData` call we're about to issue.
     */
    private fun closeMatchingSessions(
        store: BrowserStore,
        predicate: (SessionState) -> Boolean,
    ) {
        val tabs = store.state.allTabs.filter {
            it.engineState.engineSession != null && predicate(it)
        }

        tabs.forEach { it.engineState.engineSession?.close() }
        tabs.forEach { store.dispatch(EngineAction.UnlinkEngineSessionAction(it.id)) }
    }

    /** [Engine.clearData] as a suspend call that fails with the engine's own error. */
    private suspend fun clearData(data: Engine.BrowsingData, host: String? = null) {
        suspendCancellableCoroutine<Unit> { continuation ->
            components.core.engine.clearData(
                data = data,
                host = host,
                onSuccess = { continuation.resume(Unit) },
                onError = { continuation.resumeWithException(it) },
            )
        }
    }

    /**
     * Clears Gecko's network history: the Alt-Svc mappings (persisted in the
     * profile, so a site can recognise a returning browser across sessions
     * after its cookies are gone), the connection history and the list of hosts
     * that failed over DNS-over-HTTPS.
     *
     * Only Gecko's `browser:purge-session-history` notification drops Alt-Svc,
     * and GeckoView sends it only for its history clear flag. That flag (`1 << 3`)
     * is mapped in `GeckoViewStorageController.sys.mjs` but not exposed by
     * `StorageController.ClearFlags` or [Engine.BrowsingData], so it is passed
     * raw. It also forgets which sites without stored data the user interacted
     * with (storage-access heuristics), and runs Gecko's Places history cleaner,
     * which GeckoView does not ship; GeckoView reports success whatever single
     * cleaners do.
     */
    private suspend fun clearNetworkHistory() {
        clearData(Engine.BrowsingData.select(GECKO_CLEAR_HISTORY))
    }

    /**
     * [Engine.clearTrackingProtectionData] as a suspend call that fails with the
     * engine's own error. Gecko clears its stats database whether or not
     * recording is enabled.
     */
    private suspend fun clearTrackingProtectionData() {
        suspendCancellableCoroutine<Unit> { continuation ->
            components.core.engine.clearTrackingProtectionData(
                onSuccess = { continuation.resume(Unit) },
                onError = { continuation.resumeWithException(it) },
            )
        }
    }

    /**
     * Removes every tab and writes the now-empty session to disk before returning.
     *
     * The store applies the removal synchronously, but the session file is only
     * rewritten by [mozilla.components.browser.session.storage.AutoSave], which is
     * debounced — and skips scheduling entirely while an earlier save is in flight.
     * A process that ends first (Quit's `exit(0)`, or Android killing it) restores
     * the removed tabs on the next launch. Callers rely on the removal being
     * durable once this returns, so a session that could not be written throws
     * rather than reporting success.
     *
     * The write goes through [eu.weblibre.flutter_mozilla_components.components.CurrentStateSessionWriter],
     * which autosaves share, so an autosave holding a pre-removal snapshot cannot
     * overwrite it afterwards.
     */
    override suspend fun deleteTabs() {
        withContext(Dispatchers.Main) {
            // Every tab, normal and private. Locked tabs stay: TabCloseGuardMiddleware
            // removes only the unlocked ones, still non-recoverably, and they are
            // saved with the session below.
            components.useCases.tabsUseCases.removeAllTabs.invoke(false)
        }
        withContext(Dispatchers.IO) {
            components.core.sessionWriter.saveCurrentStateOrThrow()
        }
    }

    /**
     * Every tab the next session restore could bring back: the open normal tabs,
     * and the tabs still in the saved session. The file lags behind the store —
     * autosave is debounced — so a tab closed just before a Quit can still be on
     * disk, and a process that dies before the Quit's own write restores it.
     *
     * Both are read under the session writer's lock, so no write is half done: one
     * that had already read the store but not yet written it would otherwise land
     * after the file was read, bringing back a tab closed since. Any write after
     * this reads the store later, and adds no tab that is open now.
     */
    override suspend fun getSessionTabIds(): List<String> {
        val core = components.core
        return withContext(Dispatchers.IO) {
            core.sessionWriter.whileNotWriting {
                core.store.state.restorableTabIds(core.sessionStorage.restore())
            }
        }
    }

    /**
     * Deletes browsing history and the records derived from it, including
     * Gecko's tracker statistics (`useContentBlockingDatabase`): per-day blocked
     * counts are a dated record of when the user browsed, so they go with the
     * history, as in Fenix.
     */
    override suspend fun deleteBrowsingHistory() {
        val core = components.core
        withContext(Dispatchers.Main) {
            core.historyStorage.deleteEverything()
            core.store.purgeHistoryOnceRestored()
            core.icons.clear()
            // The closed tabs are history, with their back history.
            core.store.clearRecentlyClosedTabs(
                core.recentlyClosedFilterMiddleware,
                core.orderedRecentlyClosedStorage,
            )
            clearNetworkHistory()
            // Last, as the one step that fails on an engine error: it must not
            // keep the rest of the history.
            clearTrackingProtectionData()
        }
    }

    override suspend fun deleteCookiesAndSiteData() {
        withContext(Dispatchers.Main) {
            closeMatchingSessions(components.core.store) { true }

            clearData(
                Engine.BrowsingData.select(
                    Engine.BrowsingData.COOKIES,
                    Engine.BrowsingData.AUTH_SESSIONS,
                ),
            )
            clearData(Engine.BrowsingData.select(Engine.BrowsingData.DOM_STORAGES))
            // Alt-Svc mappings recognise a returning browser like a cookie does.
            clearNetworkHistory()
        }
    }

    override suspend fun deleteCachedFiles() {
        withContext(Dispatchers.Main) {
            components.core.engine.manageTranslationsLanguageModel(
                options = ModelManagementOptions(
                    operation = ModelOperation.DELETE,
                    operationLevel = OperationLevel.CACHE,
                ),
                onSuccess = { },
                onError = { },
            )
            clearData(Engine.BrowsingData.select(Engine.BrowsingData.ALL_CACHES))
        }
    }

    override suspend fun deleteSitePermissions() {
        withContext(Dispatchers.Main) {
            clearData(Engine.BrowsingData.select(Engine.BrowsingData.ALL_SITE_SETTINGS))
        }
        withContext(Dispatchers.Default) {
            components.core.permissionStorage.deleteAllSitePermissions()
        }
    }

    /**
     * Removes the tabs the session restore brought back, and only those, once the
     * restore has completed; then writes the session like [deleteTabs].
     *
     * The startup deletion uses this rather than [deleteTabs]: it can run late (a
     * slow restore, a retry after a failure), and by then the tab list may hold tabs
     * opened in this session — a launch link, the home page. Those are not the
     * previous session's data and must survive.
     *
     * With [onlyTabIds], only the restored tabs listed there go: a deletion an
     * earlier Quit could not finish names the tabs it meant, so it can never reach
     * a tab opened in a later session, however many starts it takes.
     *
     * See [removePreviousSessionTabs] for why the removal is not undoable.
     */
    override suspend fun deletePreviousSessionTabs(onlyTabIds: List<String>?) {
        val core = components.core
        core.store.stateFlow.first { it.restoreComplete }

        withContext(Dispatchers.Main) {
            core.store.removePreviousSessionTabs(
                core.previousSessionTabIds,
                onlyTabIds = onlyTabIds?.toSet(),
                beforeRemoval = core.recentlyClosedFilterMiddleware::discard,
            )
        }
        withContext(Dispatchers.IO) {
            core.sessionWriter.saveCurrentStateOrThrow()
        }
    }

    /**
     * Removes every download from the store and from its database before returning.
     *
     * The use case only updates the store; [mozilla.components.feature.downloads.DownloadMiddleware]
     * deletes the database rows in a coroutine nobody can await, so a process ending
     * right after would bring the downloads back. Deleting the rows here as well makes
     * the removal durable; both hit the same Room singleton, and deleting twice is
     * harmless.
     */
    override suspend fun deleteDownloads() {
        withContext(Dispatchers.Main) {
            components.useCases.downloadsUseCases.removeAllDownloads.invoke()
        }
        withContext(Dispatchers.IO) {
            components.core.downloadStorage.removeAllDownloads()
        }
    }

    override suspend fun clearDataForSessionContext(contextId: String) {
        withContext(Dispatchers.Main) {
            // Detach engine sessions for any tab in this context so they don't
            // re-accumulate data while the clear runs.
            closeMatchingSessions(components.core.store) { it.contextId == contextId }

            // Acknowledged: completes once Gecko's site data and quota storage of
            // the context are deleted, and fails when either could not be. Callers
            // count on it: isolation cleanup before a group's own route may go (a
            // service worker registration left behind would run without it), the
            // container menu before it says the data is cleared. Bounded as the
            // freeze's release is; past that it is reported as failed, and isolation
            // cleanup tries again. Gecko carries on with it all the same, and it is
            // tracked until Gecko answers ([UnsettledContextClears]).
            val clear = components.core.runtime.storageController
                .clearDataForSessionContextWithResult(contextId)
            val settled = UnsettledContextClears.begin(contextId)
            clear.accept(
                { UnsettledContextClears.end(contextId, settled) },
                { UnsettledContextClears.end(contextId, settled) },
            )
            withTimeoutOrNull(SESSION_CONTEXT_CLEAR_TIMEOUT_MILLIS) {
                clear.await()
                true
            } ?: throw IllegalStateException(
                "Clearing the data of $contextId did not finish in time",
            )
        }
    }

    override suspend fun awaitSessionContextClearsSettled(contextIds: List<String>) {
        UnsettledContextClears.of(contextIds).awaitAll()
    }

    override fun contextsBeingCleared(): List<String> = UnsettledContextClears.contextIds()

    override suspend fun clearDataForHost(host: String, dataTypes: List<ClearDataType>) {
        withContext(Dispatchers.Main) {
            if (dataTypes.contains(ClearDataType.ALL_SITE_DATA) && (dataTypes.contains(
                    ClearDataType.ONLY_COOKIES
                ) || dataTypes.contains(ClearDataType.ONLY_CACHES))
            ) {
                throw Exception("Cookies/Cache must be exclusively!")
            }

            // Convert ClearDataType to Engine.BrowsingData flags
            val browsingDataTypes = dataTypes.map { dataType ->
                when (dataType) {
                    ClearDataType.AUTH_SESSIONS -> Engine.BrowsingData.AUTH_SESSIONS
                    ClearDataType.ALL_SITE_DATA -> Engine.BrowsingData.ALL_SITE_DATA
                    ClearDataType.ONLY_COOKIES -> Engine.BrowsingData.COOKIES
                    ClearDataType.ONLY_CACHES -> Engine.BrowsingData.ALL_CACHES
                }
            }.toIntArray()

            // Find tabs on this host so we can detach their engine sessions
            // before clearing (across every container — the base-domain clear
            // below covers all partitions, so any open session on this host in
            // any container could otherwise re-accumulate cleared data).
            val matchingTabs = components.core.store.state.allTabs.filter { tab ->
                val tabHost = runCatching { tab.content.url.toUri().host }.getOrNull()
                    ?: return@filter false
                tabHost == host || tabHost.endsWith(".$host")
            }

            // GeckoView warns that open sessions may re-accumulate previously
            // cleared data. Close them synchronously before clearing.
            matchingTabs.forEach { it.engineState.engineSession?.close() }
            matchingTabs.forEach {
                components.core.store.dispatch(EngineAction.UnlinkEngineSessionAction(it.id))
            }

            // Clear data for the specific host only. clearDataFromBaseDomain
            // (used by engine.clearData(host=)) deletes the site under an
            // empty OriginAttributes pattern, which already matches ALL
            // partitions — including every container's
            // `geckoViewSessionContextId`. So this clears this host across all
            // containers WITHOUT touching other sites in those containers.
            //
            // Do NOT fall back to clearDataForSessionContext here: that wipes a
            // container's entire storage (every unrelated site in it), which is
            // the container-wide data-loss reported in #524.
            clearData(
                data = Engine.BrowsingData.select(*browsingDataTypes),
                host = host,
            )
        }
    }
}

/**
 * Purges the back and forward history of every tab once the session restore has
 * completed, as [GeckoDeleteBrowsingDataControllerImpl.deletePreviousSessionTabs]
 * waits for it. Loaded tabs purge their engine session; for tabs without one, AC's
 * reducer drops the saved state that holds their history (our engine build passes
 * the action on to it: `a-c-weblibre-purge-history.patch` in fennec-components).
 * A tab restored after the purge would bring its history back, and the restore
 * reads the session file off the main thread ([readSessionFile]), so the startup
 * deletion can come before the restored tabs reach the store.
 */
internal suspend fun BrowserStore.purgeHistoryOnceRestored() {
    stateFlow.first { it.restoreComplete }
    dispatch(EngineAction.PurgeHistoryAction)
}

/**
 * Removes whichever of [previousSessionTabIds] are still open — limited to
 * [onlyTabIds] when given — and nothing else. Locked tabs are kept.
 *
 * Not undoable, and [beforeRemoval] gets the ids first; see
 * [removeTabsNonRecoverably].
 */
internal fun BrowserStore.removePreviousSessionTabs(
    previousSessionTabIds: Set<String>,
    onlyTabIds: Set<String>? = null,
    beforeRemoval: (List<String>) -> Unit = {},
    isLocked: (String) -> Boolean = TabCloseProtection::isLocked,
) {
    val tabIds = state.tabs.map { it.id }.filter {
        it in previousSessionTabIds && (onlyTabIds == null || it in onlyTabIds)
    }
    // Locked tabs are kept; the deletion still completes for the rest.
    removeTabsNonRecoverably(tabIds, beforeRemoval, isLocked)
}

/**
 * The ids of the open normal tabs and of the tabs in [saved], the session on disk:
 * everything a session restore could bring back.
 */
internal fun BrowserState.restorableTabIds(saved: RecoverableBrowserState?): List<String> =
    (normalTabs.map { it.id } + saved?.tabs.orEmpty().map { it.state.id }).distinct()

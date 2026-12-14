/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.middleware

import eu.weblibre.flutter_mozilla_components.pigeons.UploadMetadataReviewMode
import android.content.Context
import android.content.ContextWrapper
import android.net.Uri
import androidx.core.net.toUri
import eu.weblibre.flutter_mozilla_components.components.StaleUploads
import eu.weblibre.flutter_mozilla_components.feature.uploadreview.UploadReviewCoordinator
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import mozilla.components.browser.state.action.BrowserAction
import mozilla.components.browser.state.action.ContentAction
import mozilla.components.browser.state.action.CrashAction
import mozilla.components.browser.state.action.CustomTabListAction
import mozilla.components.browser.state.action.EngineAction
import mozilla.components.browser.state.action.TabListAction
import mozilla.components.browser.state.selector.findTabOrCustomTab
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.concept.engine.prompt.PromptRequest
import mozilla.components.lib.state.Middleware
import mozilla.components.lib.state.Store
import java.io.File
import java.util.UUID

/**
 * Keeps each tab's uploads to itself, and deletes them once that tab can no
 * longer send them.
 *
 * Gecko uploads from a copy: AC copies each chosen file into `uploads/` under
 * the cache directory of the context the picker hands back, named after the
 * original. AC's `FileUploadsDirCleanerMiddleware` keeps one list of those names
 * for the whole browser and deletes all of them when *any* tab moves to another
 * host, so a document chosen in one tab was gone before that tab sent its form.
 * The single folder also let two files of the same name overwrite each other,
 * and copies from the photo picker were never listed at all.
 *
 * Here each file prompt's callbacks get a context whose cache directory is a
 * new folder inside the tab's own ([StaleUploads.tabDir]), so every pick lands
 * apart, and the tab's folder goes when that tab moves to another host or
 * closes. A page reads the file when its form is sent, before the navigation
 * that follows. Anything still there when the process ends goes at the next
 * start.
 *
 * This relies on AC copying through the cache directory of the context it is
 * given (`Uri.toFileUri`); check that on every AC upgrade.
 *
 * Because the store holds the wrapped copy, not the request Gecko handed over,
 * a dismissal that names Gecko's request (`EngineObserver.onPromptDismissed`
 * dispatches `ConsumePromptRequestAction` with it) would not match anything:
 * the reducer removes with `promptRequests - request`, and a copy is a
 * different request. Such an action is rewritten to name the copy.
 *
 * Gecko never reports a file prompt whose page went away (unlike select and
 * date prompts, nothing dismisses it), so its request stays in the store and a
 * picker that was open across the navigation would still deliver to it. When a
 * tab's new page replaces the old one, the file requests pending in it at that
 * moment are marked, and a later selection for one of them dismisses it
 * instead: nothing is copied for a page that has gone. The request stays in the
 * store until the picker returns, so AC's launch bookkeeping is untouched.
 *
 * The replacement is the tab's first URL change after it started loading: a
 * page load sends its start before its location change, and a load that never
 * replaces the page (a download) ends without one. The start alone is too early,
 * because a picker opened while a slow navigation is in flight asks after it.
 * This is a heuristic: GeckoView drops the flag that tells a same-document URL
 * change (`pushState`, a fragment) from a new page, so one of those between the
 * start and the new page is taken for the new page, and a picker opened after
 * it is missed.
 *
 * With [reviews] and a [mode] other than Off, a non-empty selection is not
 * copied here: it is claimed by the [UploadReviewCoordinator], which prepares
 * the files and answers Gecko itself. The triggers that end a review come
 * from here too: the tab's new page (inferred as above, so a review claimed
 * between the page start and the new page goes as well), a move to another
 * host, the tab closing, its engine session going, Gecko's own dismissal, and
 * a newer file prompt in the tab.
 */
class TabUploadsMiddleware(
    private val cacheDir: () -> File,
    private val scope: CoroutineScope = CoroutineScope(Dispatchers.IO + SupervisorJob()),
    private val reviews: UploadReviewCoordinator? = null,
    private val mode: () -> UploadMetadataReviewMode = { UploadMetadataReviewMode.OFF },
) : Middleware<BrowserState, BrowserAction> {

    override fun invoke(
        store: Store<BrowserState, BrowserAction>,
        next: (BrowserAction) -> Unit,
        action: BrowserAction,
    ) {
        when (action) {
            is ContentAction.UpdatePromptRequestAction -> {
                val request = action.promptRequest
                if (request is PromptRequest.File) {
                    // The newest prompt wins over a review still running in the tab.
                    reviews?.cancel(action.sessionId)
                    // Before the reducer, so the store only ever holds the wrapped
                    // request: the picker answers whatever it finds there.
                    val pick = Pick()
                    val wrapped = request.inTabFolder(action.sessionId, pick)
                    next(action.copy(promptRequest = wrapped))
                    remember(store.state, action.sessionId, request, wrapped, pick)
                    return
                }
            }

            is ContentAction.ConsumePromptRequestAction -> {
                val request = action.promptRequest
                if (request is PromptRequest.File) {
                    // Gecko's dismissal names its own request; AC's consume after a
                    // pick names the wrapped one, which no review is keyed by.
                    reviews?.dismissedByEngine(action.sessionId, request.uid)
                    val wrapped = forget(action.sessionId, request)
                    if (wrapped != null && wrapped !== request) {
                        next(action.copy(promptRequest = wrapped))
                        return
                    }
                }
            }

            is ContentAction.UpdateLoadingStateAction -> {
                if (action.loading) {
                    loadsAwaitingPage += action.sessionId
                } else {
                    loadsAwaitingPage -= action.sessionId
                }
            }

            is ContentAction.UpdateUrlAction -> {
                if (loadsAwaitingPage.remove(action.sessionId)) {
                    markPendingStale(store.state, action.sessionId)
                    reviews?.cancel(action.sessionId)
                }
                val tab = store.state.findTabOrCustomTab(action.sessionId)
                if (tab != null && tab.content.url.host() != action.url.host()) {
                    reviews?.cancel(action.sessionId)
                    release(action.sessionId)
                }
            }

            is EngineAction.UnlinkEngineSessionAction -> reviews?.cancel(action.tabId)

            is CrashAction.SessionCrashedAction -> reviews?.cancel(action.tabId)

            is TabListAction.RemoveTabAction,
            is TabListAction.RemoveTabsAction,
            is TabListAction.RemoveAllTabsAction,
            is TabListAction.RemoveAllNormalTabsAction,
            is TabListAction.RemoveAllPrivateTabsAction,
            is CustomTabListAction.RemoveCustomTabAction,
            is CustomTabListAction.RemoveAllCustomTabsAction,
            -> {
                // Bulk closes keep some tabs (pinned, the other mode), so ask the
                // reducer rather than mirroring its rules here.
                val before = store.state.tabIds()
                next(action)
                (before - store.state.tabIds()).forEach { tabId ->
                    wrappedRequests.remove(tabId)
                    loadsAwaitingPage -= tabId
                    reviews?.cancel(tabId)
                    release(tabId)
                }
                return
            }

            else -> Unit
        }

        next(action)
    }

    /**
     * Per tab, each file request Gecko handed over and the copy the store holds
     * in its place. Read and written on the store's thread only.
     */
    private val wrappedRequests = mutableMapOf<String, MutableList<WrappedRequest>>()

    /**
     * Tabs that started loading and whose new page has not replaced the old one
     * yet. Read and written on the store's thread only.
     */
    private val loadsAwaitingPage = mutableSetOf<String>()

    private class WrappedRequest(
        val original: PromptRequest.File,
        val wrapped: PromptRequest.File,
        val pick: Pick,
    )

    /**
     * Whether the page a request was made for has gone. Set on the store's
     * thread, read in the picker's callbacks on Main.
     */
    private class Pick {
        @Volatile var stale = false

        /** Whether a review took the selection over, and answers Gecko itself. */
        @Volatile var claimed = false
    }

    /** Marks the file requests [tabId] holds right now: requests made after this are not affected. */
    private fun markPendingStale(state: BrowserState, tabId: String) {
        val held = state.findTabOrCustomTab(tabId)?.content?.promptRequests ?: return
        wrappedRequests[tabId]?.forEach { entry ->
            if (held.any { it.uid == entry.wrapped.uid }) entry.pick.stale = true
        }
    }

    private fun remember(
        state: BrowserState,
        tabId: String,
        original: PromptRequest.File,
        wrapped: PromptRequest.File,
        pick: Pick,
    ) {
        val held = state.findTabOrCustomTab(tabId)?.content?.promptRequests ?: return
        val entries = wrappedRequests.getOrPut(tabId) { mutableListOf() }
        // Only requests still in the store can be dismissed, so this never
        // outgrows the tab's pending prompts.
        entries.retainAll { entry -> held.any { it.uid == entry.wrapped.uid } }
        entries += WrappedRequest(original, wrapped, pick)
    }

    /**
     * Forgets the entry [request] belongs to, as Gecko's original or as the
     * wrapped copy, and returns the copy; null when this middleware never
     * wrapped it.
     */
    private fun forget(tabId: String, request: PromptRequest.File): PromptRequest.File? {
        val entries = wrappedRequests[tabId] ?: return null
        val index = entries.indexOfFirst { it.original == request || it.wrapped == request }
        if (index < 0) return null
        val entry = entries.removeAt(index)
        if (entries.isEmpty()) wrappedRequests.remove(tabId)
        return entry.wrapped
    }

    private fun PromptRequest.File.inTabFolder(tabId: String, pick: Pick): PromptRequest.File {
        val onSingle = onSingleFileSelected
        val onMultiple = onMultipleFilesSelected
        val dismiss = onDismiss
        val handOver = onPreparedFilesSelected
        val originalUid = uid

        /** Hands a non-empty selection to the review; false when the review is off. */
        fun claimed(uris: List<Uri>): Boolean {
            val reviews = reviews ?: return false
            val mode = mode()
            if (mode == UploadMetadataReviewMode.OFF || uris.isEmpty()) return false
            pick.claimed = true
            reviews.claim(tabId, originalUid, uris, mode, dismiss, handOver)
            return true
        }

        return copy(
            onSingleFileSelected = { context, uri: Uri ->
                when {
                    pick.stale -> dismiss()
                    claimed(listOf(uri)) -> Unit
                    else -> onSingle(pickContext(context, tabId), uri)
                }
            },
            onMultipleFilesSelected = { context, uris ->
                when {
                    pick.stale -> dismiss()
                    claimed(uris.toList()) -> Unit
                    else -> onMultiple(pickContext(context, tabId), uris)
                }
            },
            // The patched picker sends none after a selection; kept as a guard,
            // since a claimed request is the review's to answer.
            onDismiss = { if (!pick.claimed) dismiss() },
        )
    }

    private fun pickContext(context: Context, tabId: String): Context {
        val folder = File(StaleUploads.tabDir(cacheDir(), tabId), UUID.randomUUID().toString())
        folder.mkdirs()
        return PickContext(context, folder)
    }

    /**
     * Moves the folder aside before the action goes on, so a file the tab's next
     * page chooses lands in a fresh folder the delete never reaches.
     */
    private fun release(tabId: String) {
        val cacheDir = cacheDir()
        if (StaleUploads.detachTab(cacheDir, tabId)) {
            scope.launch { StaleUploads.deleteDetached(cacheDir) }
        }
    }

    private fun BrowserState.tabIds(): Set<String> =
        tabs.mapTo(mutableSetOf()) { it.id } + customTabs.map { it.id }

    private fun String.host(): String? = toUri().host
}

/** A picker's context whose cache directory is the folder its copy goes in. */
private class PickContext(base: Context, private val folder: File) : ContextWrapper(base) {
    override fun getCacheDir(): File = folder
}

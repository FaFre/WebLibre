/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.middleware

import eu.weblibre.flutter_mozilla_components.pigeons.UploadMetadataReviewMode
import android.content.Context
import android.net.Uri
import eu.weblibre.flutter_mozilla_components.components.StaleUploads
import eu.weblibre.flutter_mozilla_components.feature.uploadreview.UploadDecision
import eu.weblibre.flutter_mozilla_components.feature.uploadreview.UploadReviewCoordinator
import eu.weblibre.flutter_mozilla_components.feature.uploadreview.UploadReviewState
import eu.weblibre.flutter_mozilla_components.feature.uploadreview.UploadSource
import eu.weblibre.flutter_mozilla_components.feature.uploadreview.UploadSpaceBudget
import eu.weblibre.flutter_mozilla_components.handOverCustomTabs
import java.io.File
import java.nio.file.Files
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import mozilla.components.browser.state.action.ContentAction
import mozilla.components.browser.state.action.CrashAction
import mozilla.components.browser.state.action.CustomTabListAction
import mozilla.components.browser.state.action.EngineAction
import mozilla.components.browser.state.action.TabListAction
import mozilla.components.browser.state.selector.findCustomTab
import mozilla.components.browser.state.selector.findTab
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.state.createCustomTab
import mozilla.components.browser.state.state.createTab
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.concept.engine.prompt.PreparedFilesOutcome
import mozilla.components.concept.engine.prompt.PromptRequest
import mozilla.components.support.ktx.android.net.toFileUri
import org.junit.After
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/**
 * Picks go through AC's own `Uri.toFileUri`, as `GeckoPromptDelegate` does, so
 * these also catch AC no longer copying into the context's cache directory.
 */
@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class TabUploadsMiddlewareTest {
    private val context: Context = RuntimeEnvironment.getApplication()
    private val cacheDir = Files.createTempDirectory("weblibre_tab_uploads").toFile()
    private val sources = Files.createTempDirectory("weblibre_tab_upload_sources").toFile()

    /** Off unless a test turns the review on: then AC's copy path is what runs. */
    private var mode = UploadMetadataReviewMode.OFF

    /** Picks are plain files here; the app reads them through the content resolver. */
    private object FileSource : UploadSource {
        override fun name(uri: Uri) = File(uri.path!!).name

        override fun size(uri: Uri) = File(uri.path!!).length()

        override fun open(uri: Uri) = File(uri.path!!).inputStream()
    }

    private val reviews = UploadReviewCoordinator(
        context,
        cacheDir = { cacheDir },
        source = FileSource,
        budget = UploadSpaceBudget({ 1L shl 40 }),
        main = Dispatchers.Unconfined,
        io = Dispatchers.Unconfined,
        bounds = { 640 to 480 },
    )

    private val store = BrowserStore(
        initialState = BrowserState(
            tabs = listOf(
                createTab("https://a.example/form", id = TAB_A),
                createTab("https://b.example", id = TAB_B),
            ),
            selectedTabId = TAB_A,
        ),
        middleware = listOf(
            TabUploadsMiddleware(
                cacheDir = { cacheDir },
                scope = CoroutineScope(Dispatchers.Unconfined),
                reviews = reviews,
                mode = { mode },
            ),
        ),
    )

    @After
    fun tearDown() {
        cacheDir.deleteRecursively()
        sources.deleteRecursively()
    }

    /** Chooses a file named [name] in [tabId]; returns the copy Gecko would send. */
    private fun choose(tabId: String, name: String, content: String = name): File {
        val source = File(Files.createTempDirectory(sources.toPath(), "pick").toFile(), name)
        source.writeText(content)

        var copy: File? = null
        val request = PromptRequest.File(
            mimeTypes = emptyArray(),
            onSingleFileSelected = { context, uri ->
                copy = File(requireNotNull(uri.toFileUri(context, PromptRequest.File.DEFAULT_UPLOADS_DIR_NAME).path))
            },
            onMultipleFilesSelected = { _, _ -> },
            onDismiss = {},
        )
        store.dispatch(ContentAction.UpdatePromptRequestAction(tabId, request))

        val stored = store.state.findTab(tabId)!!.content.promptRequests.last() as PromptRequest.File
        stored.onSingleFileSelected(context, Uri.fromFile(source))
        store.dispatch(ContentAction.ConsumePromptRequestAction(tabId, stored))

        return requireNotNull(copy).also { assertEquals(content, it.readText()) }
    }

    private fun navigate(tabId: String, url: String) {
        store.dispatch(ContentAction.UpdateUrlAction(tabId, url))
    }

    @Test
    fun `a file chosen in one tab survives another tab moving to another host`() {
        val upload = choose(TAB_A, "letter.pdf")

        navigate(TAB_B, "https://elsewhere.example")

        assertTrue(upload.exists())
    }

    @Test
    fun `a tab's files go once it moves to another host`() {
        val upload = choose(TAB_A, "letter.pdf")

        navigate(TAB_A, "https://a.example/sent")
        assertTrue(upload.exists())

        navigate(TAB_A, "https://elsewhere.example")
        assertFalse(upload.exists())
    }

    @Test
    fun `a file chosen after the tab moved on is kept`() {
        choose(TAB_A, "first.pdf")
        navigate(TAB_A, "https://elsewhere.example")

        val upload = choose(TAB_A, "second.pdf")

        assertTrue(upload.exists())
    }

    @Test
    fun `closing a tab deletes its files and no one else's`() {
        val inA = choose(TAB_A, "a.pdf")
        val inB = choose(TAB_B, "b.pdf")

        store.dispatch(TabListAction.RemoveTabAction(TAB_A))
        assertFalse(inA.exists())
        assertTrue(inB.exists())

        store.dispatch(TabListAction.RemoveAllTabsAction())
        assertFalse(inB.exists())
    }

    @Test
    fun `files of the same name stay apart`() {
        val first = choose(TAB_A, "scan.pdf", content = "first")
        val second = choose(TAB_A, "scan.pdf", content = "second")
        val elsewhere = choose(TAB_B, "scan.pdf", content = "third")

        assertNotEquals(first, second)
        assertEquals("first", first.readText())
        assertEquals("second", second.readText())
        assertEquals("third", elsewhere.readText())
    }

    private fun fileRequest(onDismiss: () -> Unit = {}) = PromptRequest.File(
        mimeTypes = emptyArray(),
        onSingleFileSelected = { _, _ -> },
        onMultipleFilesSelected = { _, _ -> },
        onDismiss = onDismiss,
    )

    private fun prompts(tabId: String) = store.state.findTab(tabId)!!.content.promptRequests

    @Test
    fun `Gecko's dismissal of a file request removes the copy the store holds`() {
        val original = fileRequest()
        store.dispatch(ContentAction.UpdatePromptRequestAction(TAB_A, original))
        assertNotEquals(original, prompts(TAB_A).single())

        // What EngineObserver.onPromptDismissed dispatches: Gecko's own request.
        store.dispatch(ContentAction.ConsumePromptRequestAction(TAB_A, original))

        assertTrue(prompts(TAB_A).isEmpty())
    }

    @Test
    fun `Gecko's dismissal removes only the request it names`() {
        val first = fileRequest()
        val second = fileRequest()
        store.dispatch(ContentAction.UpdatePromptRequestAction(TAB_A, first))
        store.dispatch(ContentAction.UpdatePromptRequestAction(TAB_A, second))
        store.dispatch(ContentAction.UpdatePromptRequestAction(TAB_B, fileRequest()))
        val secondCopy = prompts(TAB_A).last()

        store.dispatch(ContentAction.ConsumePromptRequestAction(TAB_A, first))

        assertEquals(listOf(secondCopy), prompts(TAB_A))
        assertEquals(1, prompts(TAB_B).size)
    }

    @Test
    fun `consuming the copy, as the picker does, still removes it`() {
        val original = fileRequest()
        store.dispatch(ContentAction.UpdatePromptRequestAction(TAB_A, original))
        val copy = prompts(TAB_A).single()

        store.dispatch(ContentAction.ConsumePromptRequestAction(TAB_A, copy))
        assertTrue(prompts(TAB_A).isEmpty())

        // A late dismissal of the consumed request removes nothing else.
        val next = fileRequest()
        store.dispatch(ContentAction.UpdatePromptRequestAction(TAB_A, next))
        store.dispatch(ContentAction.ConsumePromptRequestAction(TAB_A, original))
        assertEquals(1, prompts(TAB_A).size)
    }

    @Test
    fun `requests it did not wrap pass through untouched`() {
        val alert = PromptRequest.Alert(
            title = "",
            message = "",
            hasShownManyDialogs = false,
            onConfirm = {},
            onDismiss = {},
        )
        store.dispatch(ContentAction.UpdatePromptRequestAction(TAB_A, alert))
        assertEquals(listOf<PromptRequest>(alert), prompts(TAB_A))

        store.dispatch(ContentAction.ConsumePromptRequestAction(TAB_A, alert))
        assertTrue(prompts(TAB_A).isEmpty())

        // A file request the middleware never saw is left to the reducer.
        store.dispatch(ContentAction.ConsumePromptRequestAction(TAB_A, fileRequest()))
        assertTrue(prompts(TAB_A).isEmpty())
    }

    /** A file request that records what reaches Gecko: the copy a pick makes, the files, dismissals. */
    private class Recorded {
        var copy: File? = null
        var multiple: Array<Uri>? = null
        var dismissed = 0

        /** The names handed over through the patched adapter's prepared-files callback. */
        var prepared: List<String>? = null
        val request = PromptRequest.File(
            mimeTypes = emptyArray(),
            onSingleFileSelected = { context, uri ->
                copy = File(requireNotNull(uri.toFileUri(context, PromptRequest.File.DEFAULT_UPLOADS_DIR_NAME).path))
            },
            onMultipleFilesSelected = { _, uris -> multiple = uris },
            onDismiss = { dismissed++ },
            onPreparedFilesSelected = { _, files ->
                prepared = files.map { it.name }
                PreparedFilesOutcome.CONFIRMED
            },
        )
    }

    /** Offers [recorded] in [tabId] and returns the copy the store holds, which the picker answers. */
    private fun offer(tabId: String, recorded: Recorded): PromptRequest.File {
        store.dispatch(ContentAction.UpdatePromptRequestAction(tabId, recorded.request))
        return prompts(tabId).last() as PromptRequest.File
    }

    private fun source(name: String): Uri =
        Uri.fromFile(File(Files.createTempDirectory(sources.toPath(), "pick").toFile(), name).apply { writeText(name) })

    /** What `EngineObserver.onLoadingStateChange` dispatches when Gecko starts loading a page. */
    private fun pageStart(tabId: String) = store.dispatch(ContentAction.UpdateLoadingStateAction(tabId, loading = true))

    private fun pageStop(tabId: String) = store.dispatch(ContentAction.UpdateLoadingStateAction(tabId, loading = false))

    private fun filesOf(tabId: String) = StaleUploads.tabDir(cacheDir, tabId).walk().filter { it.isFile }.toSet()

    private fun assertDismissedWithoutCopy(recorded: Recorded) {
        assertNull(recorded.copy)
        assertNull(recorded.multiple)
        assertEquals(1, recorded.dismissed)
    }

    private fun assertPicked(recorded: Recorded, name: String) {
        assertEquals(name, recorded.copy?.readText())
        assertEquals(0, recorded.dismissed)
    }

    @Test
    fun `a pick for a request pending when its tab's new page arrives dismisses it and copies nothing`() {
        val sent = choose(TAB_A, "sent.pdf")
        val recorded = Recorded()
        val stored = offer(TAB_A, recorded)

        pageStart(TAB_A)
        navigate(TAB_A, "https://a.example/next")
        // The request stays until the picker returns, so AC's launch is released by its own result.
        assertEquals(listOf<PromptRequest>(stored), prompts(TAB_A))

        stored.onSingleFileSelected(context, source("letter.pdf"))

        assertDismissedWithoutCopy(recorded)
        // A file the page took before it went is left alone; nothing new was copied.
        assertEquals(setOf(sent), filesOf(TAB_A))
        assertTrue(sent.exists())
    }

    @Test
    fun `a picker opened while a navigation is in flight is marked when the new page arrives`() {
        // The device's order: the page start, then the prompt, then the new page behind the picker.
        pageStart(TAB_A)
        val recorded = Recorded()
        val stored = offer(TAB_A, recorded)
        navigate(TAB_A, "https://a.example/slow")

        stored.onSingleFileSelected(context, source("letter.pdf"))

        assertDismissedWithoutCopy(recorded)
        assertTrue(filesOf(TAB_A).isEmpty())
    }

    @Test
    fun `a reload marks the pending request too`() {
        val recorded = Recorded()
        val stored = offer(TAB_A, recorded)

        // Gecko reports a reload's page with the unchanged URL.
        pageStart(TAB_A)
        navigate(TAB_A, "https://a.example/form")

        stored.onMultipleFilesSelected(context, arrayOf(source("scan.pdf")))
        assertDismissedWithoutCopy(recorded)
    }

    @Test
    fun `a new page in one tab leaves another tab's picker alone`() {
        val inB = Recorded()
        val stored = offer(TAB_B, inB)

        pageStart(TAB_A)
        navigate(TAB_A, "https://a.example/next")

        stored.onSingleFileSelected(context, source("letter.pdf"))
        assertPicked(inB, "letter.pdf")
    }

    @Test
    fun `a request made on the new page is picked as usual`() {
        pageStart(TAB_A)
        navigate(TAB_A, "https://a.example/next")
        val recorded = Recorded()
        val stored = offer(TAB_A, recorded)
        // Its own pushState while it still loads is not a new page.
        navigate(TAB_A, "https://a.example/next?tab=2")
        pageStop(TAB_A)

        stored.onSingleFileSelected(context, source("letter.pdf"))
        assertPicked(recorded, "letter.pdf")
    }

    @Test
    fun `a URL change with no page start leaves the request alone`() {
        val recorded = Recorded()
        val stored = offer(TAB_A, recorded)

        // pushState or a fragment: no page start comes before it.
        navigate(TAB_A, "https://a.example/form#details")

        stored.onSingleFileSelected(context, source("letter.pdf"))
        assertPicked(recorded, "letter.pdf")
    }

    @Test
    fun `a load that ends without a new page, as a download does, leaves the request alone`() {
        val recorded = Recorded()
        val stored = offer(TAB_A, recorded)

        pageStart(TAB_A)
        pageStop(TAB_A)
        // A later same-document URL change belongs to the page that stayed.
        navigate(TAB_A, "https://a.example/form#done")

        stored.onSingleFileSelected(context, source("letter.pdf"))
        assertPicked(recorded, "letter.pdf")
    }

    private fun photo(): Uri {
        val bytes = javaClass.getResourceAsStream("/uploadreview/exif_full.jpg")!!.use { it.readBytes() }
        return Uri.fromFile(File(Files.createTempDirectory(sources.toPath(), "pick").toFile(), "IMG_1.jpg").apply { writeBytes(bytes) })
    }

    private fun review(tabId: String = TAB_A) = reviews.state.value[tabId]

    private fun reviewFolders(tabId: String = TAB_A) =
        StaleUploads.tabDir(cacheDir, tabId).listFiles { file -> file.name.startsWith("review-") }.orEmpty().toList()

    /** Offers a request in [TAB_A] and picks a photo with metadata, which the review claims. */
    private fun claimed(): Pair<Recorded, PromptRequest.File> {
        val recorded = Recorded()
        val stored = offer(TAB_A, recorded)
        stored.onSingleFileSelected(context, photo())
        // What AC's picker does right after the selection callback.
        store.dispatch(ContentAction.ConsumePromptRequestAction(TAB_A, stored))
        assertIs<UploadReviewState.AwaitingDecision>(review())
        return recorded to stored
    }

    @Test
    fun `with the review on, a selection is claimed and nothing reaches the page before the decision`() {
        mode = UploadMetadataReviewMode.ASK
        val (recorded, stored) = claimed()

        assertNull(recorded.copy, "AC's own copy does not run")
        assertNull(recorded.prepared)
        // The patched picker sends none after a selection; a stray one is not passed on.
        stored.onDismiss()
        assertEquals(0, recorded.dismissed)

        reviews.decide(review()!!.reviewId, UploadDecision.REMOVE_METADATA)
        assertEquals(listOf("image.jpg"), recorded.prepared)
        assertEquals(0, recorded.dismissed)
    }

    @Test
    fun `Off mode and an empty selection pass through as before`() {
        val off = Recorded()
        offer(TAB_A, off).onSingleFileSelected(context, photo())
        assertEquals("IMG_1.jpg", off.copy?.name)
        assertNull(review())

        mode = UploadMetadataReviewMode.ASK
        val cancelled = Recorded()
        // The photo picker's cancel: an empty array.
        offer(TAB_A, cancelled).onMultipleFilesSelected(context, emptyArray())
        assertEquals(0, cancelled.multiple?.size)
        assertNull(review())
    }

    @Test
    fun `a review claimed after the page start ends when the new page arrives, and its decision is ignored`() {
        mode = UploadMetadataReviewMode.ASK
        pageStart(TAB_A)
        val (recorded, _) = claimed()
        val reviewId = review()!!.reviewId

        // The same host: only the inferred new page can end it.
        navigate(TAB_A, "https://a.example/next")

        assertNull(review())
        assertEquals(1, recorded.dismissed)
        assertTrue(reviewFolders().isEmpty())
        reviews.decide(reviewId, UploadDecision.REMOVE_METADATA)
        assertNull(recorded.prepared)
        assertEquals(1, recorded.dismissed)
    }

    @Test
    fun `a same-document URL change or a load that keeps the page leaves the review alone`() {
        mode = UploadMetadataReviewMode.ASK
        claimed()

        navigate(TAB_A, "https://a.example/form#details")
        pageStart(TAB_A)
        pageStop(TAB_A)
        navigate(TAB_A, "https://a.example/form#done")

        assertIs<UploadReviewState.AwaitingDecision>(review())
    }

    @Test
    fun `every other trigger ends a running review`() {
        mode = UploadMetadataReviewMode.ASK
        val triggers = listOf<Pair<String, () -> Unit>>(
            "host change" to { navigate(TAB_A, "https://elsewhere.example") },
            "engine session unlinked" to { store.dispatch(EngineAction.UnlinkEngineSessionAction(TAB_A)) },
            "session crashed" to { store.dispatch(CrashAction.SessionCrashedAction(TAB_A)) },
            "newer file prompt" to { offer(TAB_A, Recorded()) },
            "tab closed" to { store.dispatch(TabListAction.RemoveTabAction(TAB_A)) },
        )
        for ((name, trigger) in triggers) {
            val (recorded, _) = claimed()
            trigger()
            assertNull(review(), name)
            assertEquals(1, recorded.dismissed, name)
            assertTrue(reviewFolders().isEmpty(), name)
        }
    }

    @Test
    fun `Gecko's own dismissal ends the review without answering it`() {
        mode = UploadMetadataReviewMode.ASK
        val (recorded, _) = claimed()

        // EngineObserver.onPromptDismissed names Gecko's request, not the copy the store held.
        store.dispatch(ContentAction.ConsumePromptRequestAction(TAB_A, recorded.request))

        assertNull(review())
        assertEquals(0, recorded.dismissed)
        assertTrue(reviewFolders().isEmpty())
    }

    @Test
    fun `a picker answered after its Custom Tab moved to the next components' store is dismissed, not reviewed out of sight`() {
        mode = UploadMetadataReviewMode.ASK
        store.dispatch(CustomTabListAction.AddCustomTabAction(createCustomTab("https://c.example/form", id = CUSTOM_TAB)))
        val recorded = Recorded()
        store.dispatch(ContentAction.UpdatePromptRequestAction(CUSTOM_TAB, recorded.request))

        // The app half starts while the picker is open: Core.retireLifecycle,
        // then the window's tab moves over with its pending request.
        reviews.retire()
        val next = BrowserStore()
        handOverCustomTabs(from = store, to = next)

        val carried = next.state.findCustomTab(CUSTOM_TAB)!!.content.promptRequests.single() as PromptRequest.File
        carried.onSingleFileSelected(context, photo())

        // The page can ask again; no review waits where no window looks.
        assertDismissedWithoutCopy(recorded)
        assertNull(recorded.prepared)
        assertNull(review(CUSTOM_TAB))
        assertTrue(reviewFolders(CUSTOM_TAB).isEmpty())
    }

    private companion object {
        const val TAB_A = "tab-a"
        const val TAB_B = "tab-b"
        const val CUSTOM_TAB = "custom-tab"
    }
}

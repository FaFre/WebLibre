/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.addons

import eu.weblibre.flutter_mozilla_components.pigeons.UploadMetadataReviewMode
import android.content.Context
import android.net.Uri
import eu.weblibre.flutter_mozilla_components.components.StaleUploads
import eu.weblibre.flutter_mozilla_components.feature.uploadreview.UploadReviewCoordinator
import eu.weblibre.flutter_mozilla_components.feature.uploadreview.UploadReviewState
import eu.weblibre.flutter_mozilla_components.feature.uploadreview.UploadSource
import eu.weblibre.flutter_mozilla_components.feature.uploadreview.UploadSpaceBudget
import eu.weblibre.flutter_mozilla_components.middleware.TabUploadsMiddleware
import java.io.File
import java.nio.file.Files
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import mozilla.components.browser.state.action.ContentAction
import mozilla.components.browser.state.selector.findCustomTab
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.state.createCustomTab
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
 * An add-on page's navigation reaches `TabUploadsMiddleware` only through
 * [AddonSessionNavigation]: the popup's custom tab has no `EngineObserver`.
 * These drive it as Gecko would while a picker is in front of the popup.
 */
@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class AddonSessionNavigationTest {
    private val context: Context = RuntimeEnvironment.getApplication()
    private val cacheDir = Files.createTempDirectory("weblibre_addon_uploads").toFile()
    private val sources = Files.createTempDirectory("weblibre_addon_upload_sources").toFile()
    private var mode = UploadMetadataReviewMode.OFF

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
        initialState = BrowserState(customTabs = listOf(createCustomTab("", id = ADDON_TAB))),
        middleware = listOf(
            TabUploadsMiddleware(
                cacheDir = { cacheDir },
                scope = CoroutineScope(Dispatchers.Unconfined),
                reviews = reviews,
                mode = { mode },
            ),
        ),
    )

    /** What the popup registers on its engine session. */
    private val navigation = AddonSessionNavigation(store, ADDON_TAB)

    @After
    fun tearDown() {
        cacheDir.deleteRecursively()
        sources.deleteRecursively()
    }

    private class Recorded {
        var copy: File? = null
        var dismissed = 0
        val request = PromptRequest.File(
            mimeTypes = emptyArray(),
            onSingleFileSelected = { context, uri ->
                copy = File(requireNotNull(uri.toFileUri(context, PromptRequest.File.DEFAULT_UPLOADS_DIR_NAME).path))
            },
            onMultipleFilesSelected = { _, _ -> },
            onDismiss = { dismissed++ },
            onPreparedFilesSelected = { _, _ -> PreparedFilesOutcome.CONFIRMED },
        )
    }

    private fun load(url: String) {
        navigation.onLoadingStateChange(true)
        navigation.onLocationChange(url, hasUserGesture = false)
        navigation.onLoadingStateChange(false)
    }

    private fun offer(recorded: Recorded): PromptRequest.File {
        store.dispatch(ContentAction.UpdatePromptRequestAction(ADDON_TAB, recorded.request))
        return store.state.findCustomTab(ADDON_TAB)!!.content.promptRequests.last() as PromptRequest.File
    }

    private fun photo(): Uri {
        val bytes = javaClass.getResourceAsStream("/uploadreview/exif_full.jpg")!!.use { it.readBytes() }
        return Uri.fromFile(File(Files.createTempDirectory(sources.toPath(), "pick").toFile(), "IMG_1.jpg").apply { writeBytes(bytes) })
    }

    private fun uploads() = StaleUploads.tabDir(cacheDir, ADDON_TAB).walk().filter { it.isFile }.toList()

    @Test
    fun `the add-on page's URL and loading state reach the store`() {
        load("moz-extension://addon/options.html")

        val content = store.state.findCustomTab(ADDON_TAB)!!.content
        assertEquals("moz-extension://addon/options.html", content.url)
        assertEquals(false, content.loading)
    }

    @Test
    fun `a pick returning after the add-on page was replaced behind the picker is dismissed, and nothing is copied`() {
        load("moz-extension://addon/options.html")
        // The C6 order: the navigation starts, the input opens the picker, the new page arrives behind it.
        navigation.onLoadingStateChange(true)
        val recorded = Recorded()
        val stored = offer(recorded)
        navigation.onLocationChange("moz-extension://addon/options.html?saved=1", hasUserGesture = false)

        stored.onSingleFileSelected(context, photo())

        assertNull(recorded.copy)
        assertEquals(1, recorded.dismissed)
        assertTrue(uploads().isEmpty())
    }

    @Test
    fun `a review the add-on page's pick started ends when the page is replaced`() {
        mode = UploadMetadataReviewMode.ASK
        load("moz-extension://addon/options.html")
        val recorded = Recorded()
        val stored = offer(recorded)
        navigation.onLoadingStateChange(true)
        stored.onSingleFileSelected(context, photo())
        store.dispatch(ContentAction.ConsumePromptRequestAction(ADDON_TAB, stored))
        assertIs<UploadReviewState.AwaitingDecision>(reviews.state.value[ADDON_TAB])

        navigation.onLocationChange("moz-extension://addon/other.html", hasUserGesture = false)

        assertNull(reviews.state.value[ADDON_TAB])
        assertEquals(1, recorded.dismissed)
        assertTrue(uploads().isEmpty())
    }

    private companion object {
        const val ADDON_TAB = "addon-popup"
    }
}

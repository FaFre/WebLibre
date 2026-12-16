package eu.weblibre.flutter_mozilla_components.feature.pageicons

import android.content.Context
import android.graphics.Bitmap
import org.robolectric.RuntimeEnvironment
import android.util.Base64
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import mozilla.components.browser.icons.IconRequest
import mozilla.components.browser.state.selector.findTab
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.state.createTab
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.concept.fetch.Client
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.mock
import org.mockito.Mockito.verifyNoInteractions
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * #739, step 2: a tab gets the icon its page fetched itself, decoded here
 * without network access or cache.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
// Real decoding: legacy graphics decode any bytes into a bitmap.
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class PageIconFeatureTest {
    private val context: Context get() = RuntimeEnvironment.getApplication()

    private val png: ByteArray by lazy {
        val out = ByteArrayOutputStream()
        Bitmap.createBitmap(32, 32, Bitmap.Config.ARGB_8888)
            .compress(Bitmap.CompressFormat.PNG, 100, out)
        out.toByteArray()
    }

    private fun dataUrl(bytes: ByteArray) =
        "data:image/png;base64," + Base64.encodeToString(bytes, Base64.NO_WRAP)

    private val client: Client = mock(Client::class.java)

    private fun store() = BrowserStore(
        BrowserState(
            tabs = listOf(
                createTab(PAGE, id = "normal"),
                createTab(PAGE, id = "container", contextId = "container-work"),
                createTab(PAGE, id = "isolated", contextId = "iso1_abc"),
                createTab(PAGE, id = "private", private = true),
            ),
        ),
    )

    private fun feature(store: BrowserStore) = PageIconFeature(
        store = store,
        decoder = PageIconFeature.decoder(context, client),
        mainDispatcher = Dispatchers.Unconfined,
        loadScope = CoroutineScope(Dispatchers.Unconfined),
    )

    private fun message(href: String, url: String = PAGE) = JSONObject()
        .put("url", url)
        .put(
            "icons",
            JSONArray().put(
                JSONObject()
                    .put("type", "icon")
                    .put("href", href)
                    .put("sizes", JSONArray().put("32x32"))
                    .put("mimeType", "image/png"),
            ),
        )

    @Test
    fun theParserReadsAcsMessageFormatAndTypeNames() {
        val request = JSONObject()
            .put("url", PAGE)
            .put(
                "icons",
                JSONArray()
                    .put(JSONObject().put("type", "shortcut icon").put("href", "$PAGE/a.ico"))
                    .put(
                        JSONObject()
                            .put("type", "apple-touch-icon")
                            .put("href", "$PAGE/b.png")
                            .put("sizes", JSONArray().put("180x180"))
                            .put("mimeType", "image/png")
                            .put("maskable", true),
                    )
                    .put(JSONObject().put("type", "og:image").put("href", "$PAGE/c.jpg"))
                    .put(JSONObject().put("type", "unknown-rel").put("href", "$PAGE/d.png")),
            )
            .toPageIconRequest(isPrivate = true)

        assertNotNull(request)
        assertEquals(PAGE, request.url)
        assertTrue(request.isPrivate)
        assertEquals(
            listOf(
                IconRequest.Resource.Type.FAVICON,
                IconRequest.Resource.Type.APPLE_TOUCH_ICON,
                IconRequest.Resource.Type.OPENGRAPH,
            ),
            request.resources.map { it.type },
        )
        val touch = request.resources[1]
        assertEquals(180, touch.sizes.single().width)
        assertEquals("image/png", touch.mimeType)
        assertTrue(touch.maskable)
        assertNull(request.resources[0].mimeType)
        assertNull(JSONObject().put("icons", JSONArray()).toPageIconRequest(false))
    }

    @Test
    fun everyKindOfTabGetsTheIconItsPageFetched(): Unit = runBlocking {
        val store = store()
        val feature = feature(store)

        for (tab in listOf("normal", "container", "isolated", "private")) {
            feature.onPageIcon(tab, message(dataUrl(png)))!!.join()
            assertNotNull(store.state.findTab(tab)!!.content.icon, tab)
        }
    }

    @Test
    fun anUnknownTabGetsNothing() {
        assertNull(feature(store()).onPageIcon("gone", message(dataUrl(png))))
    }

    @Test
    fun aNetworkAddressInAMessageIsNeverFetched() {
        val store = store()

        val job = feature(store).onPageIcon("container", message("$PAGE/icon.png"))

        assertNull(job)
        assertNull(store.state.findTab("container")!!.content.icon)
        verifyNoInteractions(client)
    }

    @Test
    fun bytesThatDoNotDecodeGiveNoIcon(): Unit = runBlocking {
        val store = store()

        feature(store).onPageIcon("normal", message(dataUrl(byteArrayOf(1, 2, 3, 4))))?.join()

        assertNull(store.state.findTab("normal")!!.content.icon)
    }

    @Test
    fun decodingKeepsNothingInAcsCache(): Unit = runBlocking {
        feature(store()).onPageIcon("private", message(dataUrl(png)))!!.join()

        val cached = listOf(context.noBackupFilesDir, context.cacheDir).flatMap { dir ->
            File(dir, "mozac_browser_icons").walkTopDown()
                .filter { it.isFile && !it.name.startsWith("journal") }
                .toList()
        }
        assertTrue(cached.isEmpty(), cached.toString())
    }

    private companion object {
        const val PAGE = "https://site.example"
    }
}

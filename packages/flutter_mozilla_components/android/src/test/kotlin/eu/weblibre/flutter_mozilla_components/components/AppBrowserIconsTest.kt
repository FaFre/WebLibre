package eu.weblibre.flutter_mozilla_components.components

import android.content.Context
import android.graphics.Bitmap
import android.util.Base64
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import mozilla.components.browser.icons.IconRequest
import mozilla.components.concept.fetch.Client
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.mock
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.RobolectricTestRunner

/**
 * #739: an icon loaded through the app's BrowserIcons leaves nothing in AC's
 * own disk cache, which history deletions and the Clear button would miss.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class AppBrowserIconsTest {
    private val context: Context = RuntimeEnvironment.getApplication()

    /**
     * The entries of AC's icon disk cache. Its `journal` files are left out:
     * AC's disk *loader* opens the cache to read it, which creates them empty.
     */
    private fun acCacheFiles(): List<File> =
        listOf(context.noBackupFilesDir, context.cacheDir).flatMap { dir ->
            File(dir, "mozac_browser_icons").walkTopDown()
                .filter { it.isFile && !it.name.startsWith("journal") }
                .toList()
        }

    @Test
    fun aLoadedIconLeavesNothingInAcsCache(): Unit = runBlocking {
        val out = ByteArrayOutputStream()
        Bitmap.createBitmap(32, 32, Bitmap.Config.ARGB_8888)
            .compress(Bitmap.CompressFormat.PNG, 100, out)
        val dataUrl = "data:image/png;base64," +
            Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)

        appBrowserIcons(context, mock(Client::class.java)).loadIcon(
            IconRequest(
                url = "https://site.example/",
                resources = listOf(
                    IconRequest.Resource(
                        url = dataUrl,
                        type = IconRequest.Resource.Type.FAVICON,
                    ),
                ),
            ),
        ).await()

        assertTrue(acCacheFiles().isEmpty(), acCacheFiles().toString())
    }
}

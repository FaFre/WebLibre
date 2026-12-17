/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.components

import java.io.IOException
import kotlin.test.assertFailsWith
import kotlinx.coroutines.runBlocking
import mozilla.components.concept.engine.manifest.WebAppManifest
import mozilla.components.concept.fetch.Request
import mozilla.components.feature.pwa.ManifestStorage
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.mock
import org.mockito.Mockito.verify
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/**
 * A web app's changed manifest is stored without downloading its icon, which
 * AC would do on the general route with the normal tabs' cookies.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class WebAppShortcutsTest {
    private val context = RuntimeEnvironment.getApplication()

    @Test
    fun `a changed manifest is stored although its icon cannot be loaded`(): Unit = runBlocking {
        val storage = mock(ManifestStorage::class.java)
        val manifest = WebAppManifest(
            name = "The app",
            startUrl = "https://app.example/",
            icons = listOf(WebAppManifest.Icon(src = ICON)),
        )

        // As ManifestUpdateFeature does. Anything but an IOException from the
        // client would get past AC's loader and fail this.
        webAppShortcutManager(context, storage).updateShortcuts(context, listOf(manifest))

        verify(storage).saveManifest(manifest)
    }

    @Test
    fun `its client makes no request`() {
        assertFailsWith<IOException> { RefusingClient.fetch(Request(ICON)) }
    }

    private companion object {
        const val ICON = "https://app.example/icon.png"
    }
}

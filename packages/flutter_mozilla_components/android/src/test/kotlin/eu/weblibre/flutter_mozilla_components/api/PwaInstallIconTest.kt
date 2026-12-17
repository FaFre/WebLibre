/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.api

import android.content.Context
import android.os.Looper
import eu.weblibre.flutter_mozilla_components.Components
import eu.weblibre.flutter_mozilla_components.GlobalComponents
import eu.weblibre.flutter_mozilla_components.components.Core
import java.io.IOException
import java.util.Collections
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.state.createTab
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.concept.engine.manifest.WebAppManifest
import mozilla.components.concept.fetch.Client
import mozilla.components.concept.fetch.Request
import mozilla.components.concept.fetch.Response
import mozilla.components.feature.pwa.ManifestStorage
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.mock
import org.mockito.Mockito.`when`
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** The icon a web app is installed with, downloaded as the tab it is installed from. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class PwaInstallIconTest {
    private val context: Context = RuntimeEnvironment.getApplication()
    private val sent = Collections.synchronizedList(mutableListOf<Request>())
    private val recording = object : Client() {
        override fun fetch(request: Request): Response {
            sent += request
            throw IOException("No network in tests")
        }
    }
    private val manifest = WebAppManifest(
        name = "App",
        startUrl = PAGE,
        icons = listOf(WebAppManifest.Icon(src = "$PAGE/icon.png", purpose = setOf(WebAppManifest.Icon.Purpose.ANY))),
    )

    @Before
    fun setUp() {
        val store = BrowserStore(
            BrowserState(
                tabs = listOf(
                    createTab(PAGE, id = "container", contextId = "container-work", webAppManifest = manifest),
                    createTab(PAGE, id = "private", contextId = "container-work", private = true, webAppManifest = manifest),
                    createTab(PAGE, id = "normal", webAppManifest = manifest),
                ),
            ),
        )
        val core = mock(Core::class.java)
        `when`(core.store).thenReturn(store)
        `when`(core.client).thenReturn(recording)
        `when`(core.webAppManifestStorage).thenReturn(mock(ManifestStorage::class.java))
        val components = mock(Components::class.java)
        `when`(components.core).thenReturn(core)
        setComponents(components)
    }

    @After
    fun tearDown() = setComponents(null)

    private fun setComponents(components: Components?) {
        GlobalComponents::class.java.getDeclaredField("_components").apply { isAccessible = true }
            .set(GlobalComponents, components)
    }

    /** Off the main thread, which the install switches to. */
    @OptIn(ExperimentalCoroutinesApi::class)
    private fun install(tabId: String, contextId: String?): Boolean {
        val installed = CoroutineScope(Dispatchers.IO).async {
            GeckoPwaApiImpl(context).installWebApp(tabId, PROFILE, contextId, null)
        }
        while (!installed.isCompleted) {
            shadowOf(Looper.getMainLooper()).idle()
            Thread.yield()
        }
        return installed.getCompleted()
    }

    @Test
    fun `the icon is requested as the tab, whatever storage the app will use`() {
        assertTrue(install("container", contextId = null))
        assertTrue(install("container", contextId = "iso1_new"))
        assertTrue(install("private", contextId = null))
        assertTrue(install("normal", contextId = "container-work"))

        assertEquals(List(4) { "$PAGE/icon.png" }, sent.map { it.url })
        assertEquals(
            listOf("container-work" to false, "container-work" to false, "container-work" to true, null to false),
            sent.map { it.contextId to it.private },
        )
    }

    private companion object {
        const val PAGE = "https://site.example"
        const val PROFILE = "11111111-2222-3333-4444-555555555555"
    }
}

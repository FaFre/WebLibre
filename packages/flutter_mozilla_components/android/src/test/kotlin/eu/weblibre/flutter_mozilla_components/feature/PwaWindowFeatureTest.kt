/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature

import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlinx.coroutines.Dispatchers
import mozilla.components.browser.state.action.ContentAction
import mozilla.components.browser.state.selector.findCustomTab
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.state.createCustomTab
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.concept.engine.EngineSession
import mozilla.components.concept.engine.window.WindowRequest
import mozilla.components.feature.session.SessionUseCases
import org.junit.After
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.mock
import org.mockito.Mockito.mockingDetails
import org.mockito.Mockito.verify
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * D1-a: a web app's popup opens in the web app's own window, so the window
 * Gecko opened for it is closed rather than left loading out of sight.
 */
@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class PwaWindowFeatureTest {
    private val store = BrowserStore(
        BrowserState(customTabs = listOf(createCustomTab("https://app.example/", id = "app"))),
    )
    private val loadUrl = mock(SessionUseCases.DefaultLoadUrlUseCase::class.java)
    private val feature = PwaWindowFeature(store, loadUrl, "app", Dispatchers.Unconfined)

    @After
    fun stop() {
        feature.stop()
    }

    @Test
    fun `a popup loads in the web app's window and Gecko's window for it closes`() {
        val popup = mock(EngineSession::class.java)
        feature.start()

        store.dispatch(
            ContentAction.UpdateWindowRequestAction(
                "app",
                object : WindowRequest {
                    override val type = WindowRequest.Type.OPEN
                    override val url = "https://app.example/sign-in"
                    override fun prepare() = popup
                },
            ),
        )

        verify(popup).close()
        val load = mockingDetails(loadUrl).invocations.single { it.method.name == "invoke" }
        assertEquals(listOf<Any?>("https://app.example/sign-in", "app"), load.arguments.take(2))
        assertNull(store.state.findCustomTab("app")?.content?.windowRequest)
    }
}

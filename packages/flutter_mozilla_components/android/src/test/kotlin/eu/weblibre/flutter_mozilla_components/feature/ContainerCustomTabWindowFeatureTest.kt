/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import eu.weblibre.flutter_mozilla_components.Components
import eu.weblibre.flutter_mozilla_components.activities.ExternalAppBrowserActivity
import eu.weblibre.flutter_mozilla_components.components.Core
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import mozilla.components.browser.state.action.ContentAction
import mozilla.components.browser.state.action.EngineAction
import mozilla.components.browser.state.engine.EngineMiddleware
import mozilla.components.browser.state.selector.findCustomTab
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.state.createCustomTab
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.concept.engine.Engine
import mozilla.components.concept.engine.EngineSession
import mozilla.components.concept.engine.window.WindowRequest
import org.junit.After
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.`when`
import org.mockito.Mockito.mock
import org.mockito.Mockito.mockingDetails
import org.mockito.Mockito.never
import org.mockito.Mockito.verify
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * D1: a window a Custom Tab's page opens runs on the session Gecko opened for
 * it, so the page keeps it as its child and it loads once; only such a window
 * closes when its page calls `window.close()`.
 */
@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class ContainerCustomTabWindowFeatureTest {
    /** Records the windows it starts, or refuses them as the system can. */
    class RecordingActivity : Activity() {
        val started = mutableListOf<Intent>()
        var refuseStarts = false
        var finishedAndRemoved = false

        override fun startActivity(intent: Intent) {
            if (refuseStarts) throw ActivityNotFoundException("refused")
            started += intent
        }

        override fun finishAndRemoveTask() {
            finishedAndRemoved = true
        }
    }

    private val activity = Robolectric.buildActivity(RecordingActivity::class.java).setup().get()

    // With AC's engine middleware: it links sessions, and closes the session
    // of a removed tab.
    private val store = BrowserStore(
        BrowserState(
            customTabs = listOf(createCustomTab(OPENER, id = "opener", contextId = "container-work")),
        ),
        middleware = EngineMiddleware.create(
            engine = mock(Engine::class.java),
            scope = CoroutineScope(Dispatchers.Unconfined),
        ),
    )

    private val components = mock(Components::class.java).also { components ->
        val core = mock(Core::class.java)
        `when`(components.core).thenReturn(core)
        `when`(core.store).thenReturn(store)
    }

    private var feature: ContainerCustomTabWindowFeature? = null

    private fun start(isPopupWindow: Boolean = false, isRestricted: Boolean = false) {
        feature = ContainerCustomTabWindowFeature(
            activity = activity,
            components = components,
            sessionId = "opener",
            isPopupWindow = isPopupWindow,
            mainDispatcher = Dispatchers.Unconfined,
            isRestricted = { isRestricted },
        ).also { it.start() }
    }

    @After
    fun stop() {
        feature?.stop()
    }

    private fun requestOf(type: WindowRequest.Type, session: EngineSession) = object : WindowRequest {
        override val type = type
        override val url = if (type == WindowRequest.Type.OPEN) POPUP else ""
        override fun prepare() = session
    }

    private fun pageAsks(type: WindowRequest.Type, session: EngineSession) {
        store.dispatch(ContentAction.UpdateWindowRequestAction("opener", requestOf(type, session)))
    }

    private fun requestConsumed() = store.state.findCustomTab("opener")?.content?.windowRequest == null

    @Test
    fun `a popup window runs on the session Gecko opened for it`() {
        val popup = mock(EngineSession::class.java)
        start()

        pageAsks(WindowRequest.Type.OPEN, popup)

        val window = store.state.customTabs.single { it.id != "opener" }
        assertSame(popup, window.engineState.engineSession)
        assertEquals("container-work", window.contextId)
        assertEquals(POPUP, window.content.url)
        // Nothing loads it a second time: not the app's use case, and not AC's
        // link, which loads on the session itself unless told to skip.
        verify(components, never()).useCases
        assertTrue(mockingDetails(popup).invocations.none { it.method.name == "loadUrl" })
        val intent = activity.started.single()
        assertEquals(window.id, intent.getStringExtra(ExternalAppBrowserActivity.EXTRA_CUSTOM_TAB_SESSION_ID))
        assertTrue(intent.getBooleanExtra(ExternalAppBrowserActivity.EXTRA_POPUP_WINDOW, false))
        assertTrue(requestConsumed())
    }

    @Test
    fun `a popup window the system refuses leaves no tab and closes Gecko's session`() {
        val popup = mock(EngineSession::class.java)
        activity.refuseStarts = true
        start()

        pageAsks(WindowRequest.Type.OPEN, popup)

        assertEquals(listOf("opener"), store.state.customTabs.map { it.id })
        verify(popup).close()
        assertTrue(requestConsumed())
    }

    @Test
    fun `a request handled after the opener's container froze opens nothing`() {
        val popup = mock(EngineSession::class.java)
        start(isRestricted = true)

        pageAsks(WindowRequest.Type.OPEN, popup)

        assertEquals(listOf("opener"), store.state.customTabs.map { it.id })
        assertTrue(activity.started.isEmpty())
        verify(popup).close()
        assertTrue(requestConsumed())
    }

    @Test
    fun `a popup window closes when its page calls window close`() {
        val own = mock(EngineSession::class.java)
        store.dispatch(EngineAction.LinkEngineSessionAction("opener", own, skipLoading = true))
        start(isPopupWindow = true)

        pageAsks(WindowRequest.Type.CLOSE, own)

        assertTrue(activity.finishedAndRemoved)
        assertTrue(requestConsumed())
    }

    @Test
    fun `a window an app opened stays when its page calls window close`() {
        val own = mock(EngineSession::class.java)
        store.dispatch(EngineAction.LinkEngineSessionAction("opener", own, skipLoading = true))
        start(isPopupWindow = false)

        pageAsks(WindowRequest.Type.CLOSE, own)

        assertFalse(activity.finishedAndRemoved)
        assertTrue(requestConsumed())
    }

    private companion object {
        const val OPENER = "https://opener.example/"
        const val POPUP = "https://popup.example/sign-in"
    }
}

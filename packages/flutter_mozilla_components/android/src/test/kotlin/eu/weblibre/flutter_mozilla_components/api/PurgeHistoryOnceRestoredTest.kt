/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/. */

package eu.weblibre.flutter_mozilla_components.api

import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import mozilla.components.browser.state.action.RestoreCompleteAction
import mozilla.components.browser.state.action.TabListAction
import mozilla.components.browser.state.engine.EngineMiddleware
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.state.recover.RecoverableTab
import mozilla.components.browser.state.state.recover.TabState
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.concept.engine.Engine
import mozilla.components.concept.engine.EngineSessionState
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.mock
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * The startup history deletion can arrive while the session file is still being
 * read (`readSessionFile`), before the restored tabs reach the store. Their back and
 * forward history lives in their saved engine state until they load.
 *
 * The store has AC's engine middleware, as the app's does: without our AC patch
 * (`a-c-weblibre-purge-history.patch`) that middleware keeps the purge from the
 * reducer, and a bare store would pass where the app fails.
 */
@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class PurgeHistoryOnceRestoredTest {
    private val restoredTab = RecoverableTab(
        engineSessionState = mock(EngineSessionState::class.java),
        state = TabState(id = "restored", url = "https://example.org"),
    )

    private fun store() = BrowserStore(
        initialState = BrowserState(restoreComplete = false),
        middleware = EngineMiddleware.create(
            mock(Engine::class.java),
            scope = CoroutineScope(Dispatchers.Unconfined),
            trimMemoryAutomatically = false,
        ),
    )

    private fun BrowserStore.restore() = dispatch(
        TabListAction.RestoreAction(
            tabs = listOf(restoredTab),
            restoreLocation = TabListAction.RestoreAction.RestoreLocation.BEGINNING,
        ),
    )

    @Test
    fun `a tab restored after the deletion started loses its history too`() = runBlocking {
        val store = store()

        // Runs until it waits: the purge has started before the tabs arrive.
        val purge = launch(start = CoroutineStart.UNDISPATCHED) { store.purgeHistoryOnceRestored() }
        store.restore()
        assertNotNull(store.state.tabs.single().engineState.engineSessionState)
        store.dispatch(RestoreCompleteAction)
        purge.join()

        assertNull(store.state.tabs.single().engineState.engineSessionState)
    }

    @Test
    fun `a deletion in a session whose restore completed purges at once`() = runBlocking {
        val store = store()
        store.restore()
        store.dispatch(RestoreCompleteAction)

        val purge = launch(start = CoroutineStart.UNDISPATCHED) { store.purgeHistoryOnceRestored() }

        assertTrue(purge.isCompleted)
        assertNull(store.state.tabs.single().engineState.engineSessionState)
    }
}

/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.middleware

import android.graphics.Bitmap
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertSame
import mozilla.components.browser.state.action.MediaSessionAction
import mozilla.components.browser.state.selector.findTabOrCustomTab
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.state.createCustomTab
import mozilla.components.browser.state.state.createTab
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.concept.engine.mediasession.MediaSession
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.mock
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * AC's media notification loads the album art over the general route, whatever
 * tab plays, so a container's tab must not offer it any.
 */
@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class ContainerMediaArtworkMiddlewareTest {
    private val artwork: suspend () -> Bitmap? = { null }

    private val store = BrowserStore(
        initialState = BrowserState(
            tabs = listOf(
                createTab(PAGE, id = "normal"),
                createTab(PAGE, id = "container", contextId = "container-work"),
                createTab(PAGE, id = "isolated", contextId = "iso1_abc"),
            ),
            customTabs = listOf(
                createCustomTab(PAGE, id = "custom"),
                createCustomTab(PAGE, id = "container-custom", contextId = "container-work"),
            ),
        ),
        middleware = listOf(ContainerMediaArtworkMiddleware),
    )

    /** What the media notification of [tabId] reads after the page named a track with a picture. */
    private fun metadataAfterPlaying(tabId: String): MediaSession.Metadata {
        store.dispatch(MediaSessionAction.ActivatedMediaSessionAction(tabId, mock(MediaSession.Controller::class.java)))
        store.dispatch(
            MediaSessionAction.UpdateMediaMetadataAction(
                tabId,
                MediaSession.Metadata("Title", "Artist", "Album", artwork),
            ),
        )
        return store.state.findTabOrCustomTab(tabId)!!.mediaSessionState!!.metadata!!
    }

    @Test
    fun `a container's tab, isolated tab and custom tab offer no album art`() {
        for (tabId in listOf("container", "isolated", "container-custom")) {
            val metadata = metadataAfterPlaying(tabId)
            assertNull(metadata.getArtwork, tabId)
            assertEquals(listOf("Title", "Artist", "Album"), metadata.run { listOf(title, artist, album) }, tabId)
        }
    }

    @Test
    fun `tabs outside a container keep theirs`() {
        for (tabId in listOf("normal", "custom")) {
            assertSame(artwork, metadataAfterPlaying(tabId).getArtwork, tabId)
        }
    }

    private companion object {
        const val PAGE = "https://site.example"
    }
}

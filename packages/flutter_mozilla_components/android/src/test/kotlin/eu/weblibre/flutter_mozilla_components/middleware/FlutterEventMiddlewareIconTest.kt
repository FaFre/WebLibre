package eu.weblibre.flutter_mozilla_components.middleware

import android.graphics.Bitmap
import android.os.Looper
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoStateEvents
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue
import mozilla.components.browser.state.action.ContentAction
import mozilla.components.browser.state.selector.findTab
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.state.createTab
import mozilla.components.browser.state.store.BrowserStore
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.mock
import org.mockito.Mockito.mockingDetails
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/**
 * #739: Flutter stores a page icon by origin for good, so the icon of a
 * private or unknown tab never goes there; the tab still gets it.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class FlutterEventMiddlewareIconTest {
    private val events: GeckoStateEvents = mock(GeckoStateEvents::class.java)

    private val store = BrowserStore(
        BrowserState(
            tabs = listOf(
                createTab(PAGE, id = "regular"),
                createTab(PAGE, id = "private", private = true),
            ),
        ),
        middleware = listOf(FlutterEventMiddleware(events)),
    )

    private val icon = Bitmap.createBitmap(16, 16, Bitmap.Config.ARGB_8888)

    private fun iconUpdates() =
        mockingDetails(events).invocations.count { it.method.name == "onIconUpdate" }

    /** Lets the encode run off the main thread and its post land on it. */
    private fun settle(until: () -> Boolean = { false }) {
        repeat(50) {
            shadowOf(Looper.getMainLooper()).idle()
            if (until()) return
            Thread.sleep(20)
        }
    }

    @Test
    fun aRegularTabsIconGoesToFlutter() {
        store.dispatch(ContentAction.UpdateIconAction("regular", PAGE, icon))

        settle { iconUpdates() > 0 }
        assertEquals(1, iconUpdates())
        assertNotNull(store.state.findTab("regular")!!.content.icon)
    }

    @Test
    fun aPrivateTabsIconStaysOutButTheTabShowsIt() {
        store.dispatch(ContentAction.UpdateIconAction("private", PAGE, icon))

        settle()
        assertEquals(0, iconUpdates())
        // What feeds TabState.icon (onIconChange) still changes.
        assertNotNull(store.state.findTab("private")!!.content.icon)
    }

    @Test
    fun anUnknownTabsIconStaysOut() {
        store.dispatch(ContentAction.UpdateIconAction("gone", PAGE, icon))

        settle()
        assertEquals(0, iconUpdates())
    }

    @Test
    fun onlyAKnownNonPrivateTabMayStore() {
        val state = store.state
        assertTrue(FlutterEventMiddleware.mayStoreIconOf(state, "regular"))
        assertFalse(FlutterEventMiddleware.mayStoreIconOf(state, "private"))
        assertFalse(FlutterEventMiddleware.mayStoreIconOf(state, "gone"))
    }

    private companion object {
        const val PAGE = "https://site.example/"
    }
}

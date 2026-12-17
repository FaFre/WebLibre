/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature

import android.app.Activity
import android.app.ActivityManager.TaskDescription
import android.content.pm.ActivityInfo
import android.graphics.Bitmap
import android.view.View
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlinx.coroutines.Dispatchers
import mozilla.components.browser.state.action.ContentAction
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.state.createCustomTab
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.concept.engine.manifest.WebAppManifest
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * A web app's entry in Recents shows the icon its page loaded. Nothing here
 * can request one: the feature is given no client and no `BrowserIcons`.
 */
@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class WebAppWindowFeatureTest {
    /** Records each description, with the icon before Android scales it. */
    class RecordingActivity : Activity() {
        val descriptions = mutableListOf<TaskDescription>()

        override fun setTaskDescription(taskDescription: TaskDescription) {
            descriptions += taskDescription
        }
    }

    private class Owner : LifecycleOwner {
        override val lifecycle = LifecycleRegistry(this)
    }

    private val activity = Robolectric.buildActivity(RecordingActivity::class.java).setup().get()
    private val owner = Owner()
    private val store = BrowserStore(
        BrowserState(customTabs = listOf(createCustomTab(PAGE, id = "app", contextId = "container-work"))),
    )

    private fun start(manifest: WebAppManifest = manifest()) {
        // Added to a window that already shows, as the fragment does.
        owner.lifecycle.currentState = Lifecycle.State.RESUMED
        owner.lifecycle.addObserver(
            WebAppWindowFeature(activity, store, "app", manifest, Dispatchers.Unconfined),
        )
    }

    private fun manifest(
        display: WebAppManifest.DisplayMode = WebAppManifest.DisplayMode.STANDALONE,
        orientation: WebAppManifest.Orientation = WebAppManifest.Orientation.ANY,
    ) = WebAppManifest(
        name = "The app",
        startUrl = PAGE,
        display = display,
        orientation = orientation,
        icons = listOf(WebAppManifest.Icon(src = "$PAGE/manifest-icon.png")),
    )

    private fun icon() = Bitmap.createBitmap(32, 32, Bitmap.Config.ARGB_8888)

    private fun pageLoads(icon: Bitmap) {
        store.dispatch(ContentAction.UpdateIconAction("app", PAGE, icon))
    }

    @Suppress("DEPRECATION")
    private fun shownIcon() = activity.descriptions.last().icon

    @Test
    fun `Recents gets the app's name at once and the page's icon when it arrives`() {
        start()
        assertEquals("The app", activity.descriptions.last().label)
        assertNull(shownIcon())

        val first = icon()
        pageLoads(first)
        assertEquals("The app", activity.descriptions.last().label)
        assertEquals(first, shownIcon())

        // Also once the user left the app and came back.
        owner.lifecycle.currentState = Lifecycle.State.CREATED
        owner.lifecycle.currentState = Lifecycle.State.RESUMED
        assertEquals(first, shownIcon())
        val second = icon()
        pageLoads(second)
        assertEquals(second, shownIcon())
    }

    @Test
    fun `a page without an icon leaves the last one`() {
        start()
        val icon = icon()
        pageLoads(icon)

        store.dispatch(ContentAction.UpdateUrlAction("app", "https://login.example/"))

        assertEquals(icon, shownIcon())
    }

    @Test
    fun `a window opened on a page that has its icon shows it`() {
        val icon = icon()
        pageLoads(icon)

        start()

        assertEquals(icon, shownIcon())
    }

    @Test
    fun `nothing is set once the window is gone`() {
        start()
        owner.lifecycle.currentState = Lifecycle.State.DESTROYED
        val before = activity.descriptions.size

        pageLoads(icon())

        assertEquals(before, activity.descriptions.size)
    }

    @Test
    fun `orientation and full screen follow the manifest`() {
        start(
            manifest(
                display = WebAppManifest.DisplayMode.FULLSCREEN,
                orientation = WebAppManifest.Orientation.LANDSCAPE,
            ),
        )

        assertEquals(ActivityInfo.SCREEN_ORIENTATION_USER_LANDSCAPE, activity.requestedOrientation)
        assertNotEquals(0, hiddenBars())
    }

    @Test
    fun `a standalone app keeps the system bars`() {
        start()

        assertEquals(ActivityInfo.SCREEN_ORIENTATION_USER, activity.requestedOrientation)
        assertEquals(0, hiddenBars())
    }

    @Suppress("DEPRECATION")
    private fun hiddenBars() = assertNotNull(activity.window.decorView).systemUiVisibility and
        (View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION)

    private companion object {
        const val PAGE = "https://app.example/"
    }
}

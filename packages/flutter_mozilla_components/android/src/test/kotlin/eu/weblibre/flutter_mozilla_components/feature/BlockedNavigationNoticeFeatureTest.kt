/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature

import android.app.Activity
import android.os.Looper
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.TextView
import com.google.android.material.snackbar.Snackbar
import java.time.Duration
import kotlin.test.assertEquals
import kotlin.test.assertNull
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/**
 * The blocked-navigation notice across its window's stop and start: only a
 * notice still showing at the stop comes back.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class BlockedNavigationNoticeFeatureTest {
    private lateinit var activity: Activity
    private lateinit var root: FrameLayout
    private lateinit var feature: BlockedNavigationNoticeFeature
    private val opened = mutableListOf<String>()

    @Before
    fun setUp() {
        // Themed itself: the Snackbar inflates from its parent, the window's
        // content view, not from the view it is given.
        val controller = Robolectric.buildActivity(Activity::class.java)
        controller.get().setTheme(com.google.android.material.R.style.Theme_MaterialComponents_Light_NoActionBar)
        activity = controller.setup().get()
        root = FrameLayout(activity)
        activity.setContentView(root)
        feature = BlockedNavigationNoticeFeature(root, SESSION) { opened += it }
        settle()
    }

    @After
    fun tearDown() {
        feature.stop()
        settle()
        BlockedCustomTabNavigations.take(SESSION)
    }

    /** Runs the Snackbar's posted show/dismiss steps and their animations. */
    private fun settle() = shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(1))

    private fun texts(view: View = activity.window.decorView): List<String> = when (view) {
        is TextView -> listOf(view.text.toString())
        is ViewGroup -> (0 until view.childCount).flatMap { texts(view.getChildAt(it)) }
        else -> emptyList()
    }

    private fun noticeShowing() = texts().any { it.contains("assigned.example") }

    private fun stopAndStart() {
        feature.stop()
        settle()
        feature.start()
        settle()
    }

    @Test
    fun `a notice still showing when the window stops comes back when it starts`() {
        BlockedCustomTabNavigations.put(SESSION, URL)
        feature.start()
        settle()
        assertEquals(true, noticeShowing())

        feature.stop()
        settle()
        assertEquals(false, noticeShowing())

        feature.start()
        settle()
        assertEquals(true, noticeShowing())
    }

    @Test
    fun `a notice another Snackbar replaced does not come back`() {
        BlockedCustomTabNavigations.put(SESSION, URL)
        feature.start()
        settle()

        // An app-link offer takes the surface.
        Snackbar.make(root, "Open in app?", Snackbar.LENGTH_INDEFINITE).show()
        settle()
        assertEquals(false, noticeShowing())

        stopAndStart()
        assertEquals(false, noticeShowing())
        assertNull(BlockedCustomTabNavigations.take(SESSION))
    }

    @Test
    fun `a notice acted on opens the page in the browser and does not come back`() {
        BlockedCustomTabNavigations.put(SESSION, URL)
        feature.start()
        settle()

        val action = activity.window.decorView
            .findViewById<View>(com.google.android.material.R.id.snackbar_action)
        action.performClick()
        // Opening the browser stops this window before the notice's dismissal
        // comes through.
        stopAndStart()

        assertEquals(listOf(URL), opened)
        assertEquals(false, noticeShowing())
        assertNull(BlockedCustomTabNavigations.take(SESSION))
    }

    // S2 (pre-ship run 2026-12-10): the text was German, its button English.
    @Test
    @Config(sdk = [28], qualifiers = "de")
    fun `in a German UI the notice and its button are German`() {
        BlockedCustomTabNavigations.put(SESSION, URL)
        feature.start()
        settle()

        val action = activity.window.decorView
            .findViewById<TextView>(com.google.android.material.R.id.snackbar_action)
        assertEquals(true, texts().any { it == "assigned.example kann in diesem Fenster nicht geöffnet werden" })
        assertEquals("Im Browser öffnen", action.text.toString())
    }

    private companion object {
        const val SESSION = "ct"
        const val URL = "https://assigned.example/page"
    }
}

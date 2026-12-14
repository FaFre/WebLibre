/*
 * Copyright (c) 2024-2026 Fabian Freund.
 *
 * This file is part of WebLibre
 * (see https://weblibre.eu).
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU Affero General Public License as
 * published by the Free Software Foundation, either version 3 of the
 * License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Affero General Public License for more details.
 *
 * You should have received a copy of the GNU Affero General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>.
 */
package eu.weblibre.flutter_mozilla_components.activities

import android.app.Activity
import android.content.Intent
import android.os.Looper
import androidx.fragment.app.Fragment
import eu.weblibre.flutter_mozilla_components.PwaSessionCreator
import eu.weblibre.flutter_mozilla_components.WebAuthnResultReceiver
import eu.weblibre.flutter_mozilla_components.startup.StartupArbiter
import kotlin.test.assertEquals
import kotlinx.coroutines.CompletableDeferred
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.util.ReflectionHelpers
import org.robolectric.util.ReflectionHelpers.ClassParameter

/**
 * The security key or passkey screen is started on the activity, so its result
 * reaches the activity only and has to be handed to the browser fragment.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class ExternalAppBrowserActivityWebAuthnResultTest {
    class Receiver : Fragment(), WebAuthnResultReceiver {
        val received = mutableListOf<Triple<Int, Int, Intent?>>()

        override fun onWebAuthnResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
            received += Triple(requestCode, resultCode, data)
            return true
        }
    }

    @Before
    fun setUp() {
        // No profile committed: the window opens without a lock, and starts.
        StartupArbiter.resetForTest()
        // A session that never arrives, so the window shows no fragment of its own.
        ExternalAppBrowserActivity.createPwaSession = { _, _, _ -> CompletableDeferred<String>().await() }
    }

    @After
    fun tearDown() {
        ExternalAppBrowserActivity.createPwaSession = PwaSessionCreator::create
    }

    @Test
    fun aResultOfTheActivityReachesTheBrowserFragment() {
        val intent = Intent(RuntimeEnvironment.getApplication(), ExternalAppBrowserActivity::class.java)
            .putExtra(ExternalAppBrowserActivity.EXTRA_WEB_APP_MANIFEST_URL, "https://app.example/")
        val controller = Robolectric.buildActivity(ExternalAppBrowserActivity::class.java, intent)
        controller.get().setTheme(com.google.android.material.R.style.Theme_Material3_DayNight_NoActionBar)
        controller.setup()
        shadowOf(Looper.getMainLooper()).idle()
        val activity = controller.get()

        val receiver = Receiver()
        activity.supportFragmentManager.beginTransaction().add(receiver, null).commitNow()

        val data = Intent("result")
        // As the system delivers it: the method is protected.
        ReflectionHelpers.callInstanceMethod<Unit>(
            Activity::class.java,
            activity,
            "onActivityResult",
            ClassParameter.from(Int::class.javaPrimitiveType, 10),
            ClassParameter.from(Int::class.javaPrimitiveType, Activity.RESULT_OK),
            ClassParameter.from(Intent::class.java, data),
        )

        assertEquals(listOf(Triple(10, Activity.RESULT_OK, data as Intent?)), receiver.received)

        controller.pause().stop().destroy()
    }
}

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
package eu.weblibre.flutter_mozilla_components.feature

import android.app.Activity
import java.lang.reflect.Proxy
import kotlin.test.assertNull
import kotlin.test.assertSame
import mozilla.components.concept.engine.Engine
import mozilla.components.concept.engine.activity.ActivityDelegate
import mozilla.components.feature.webauthn.WebAuthnFeature
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class SharedSlotWebAuthnFeatureTest {
    /** The engine's single delegate slot. */
    private var delegate: ActivityDelegate? = null

    private val engine = Proxy.newProxyInstance(
        Engine::class.java.classLoader,
        arrayOf(Engine::class.java),
    ) { _, method, args ->
        when (method.name) {
            "registerActivityDelegate" -> delegate = args[0] as ActivityDelegate
            "unregisterActivityDelegate" -> delegate = null
            else -> error("Unexpected engine call: ${method.name}")
        }
        Unit
    } as Engine

    private fun window(): Pair<SharedSlotWebAuthnFeature, WebAuthnFeature> {
        val feature = WebAuthnFeature(engine, Activity(), exitFullScreen = {}, currentTab = { null })
        return SharedSlotWebAuthnFeature(feature) to feature
    }

    @Test
    fun aWindowStoppedAfterTheNextOneStartedLeavesItsDelegate() {
        val (browser, browserDelegate) = window()
        val (customTab, customTabDelegate) = window()

        // Android's order: the new window starts, then the old one stops.
        browser.start()
        customTab.start()
        browser.stop()
        assertSame(customTabDelegate, delegate)

        // And the way back.
        browser.start()
        customTab.stop()
        assertSame(browserDelegate, delegate)

        browser.stop()
        assertNull(delegate)
    }

    @Test
    fun closingAWindowHandsTheDelegateBackToOneThatStayedStarted() {
        val (browser, browserDelegate) = window()
        val (customTab, _) = window()

        // Side by side, or a translucent window on top: the first never stops.
        browser.start()
        customTab.start()
        customTab.stop()
        assertSame(browserDelegate, delegate)

        browser.stop()
        assertNull(delegate)
    }
}

/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.components

import android.content.Context
import eu.weblibre.flutter_mozilla_components.Components
import eu.weblibre.flutter_mozilla_components.GlobalComponents
import eu.weblibre.flutter_mozilla_components.NoopBinaryMessenger
import eu.weblibre.flutter_mozilla_components.pigeons.BrowserExtensionEvents
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoStateEvents
import kotlin.test.assertEquals
import mozilla.components.browser.state.action.DefaultDesktopModeAction
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.store.BrowserStore
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.mock
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/**
 * The desktop default AC reads when a page opens a window (D1). A Custom Tab
 * handed over to a new component set keeps its session and the settings of
 * the `Core` that created it, whose own store no longer hears the default.
 */
@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class CoreDesktopModeTest {
    private val application: Context = RuntimeEnvironment.getApplication()

    @Test
    fun `a window opens on the default of the store in use now, not the one its settings came from`() {
        GlobalComponents.startupSettings = null
        val inUse = BrowserStore(BrowserState(desktopMode = true))
        val messenger = NoopBinaryMessenger()
        val settings = Core(
            application,
            mock(Components::class.java),
            GeckoStateEvents(messenger),
            BrowserExtensionEvents(messenger),
            activeStore = { inUse },
        ).engineSettings

        // This Core's own store is never the one asked: here it cannot even be
        // built (it needs a Gecko runtime), which makes asking it fail.
        assertEquals(Result.success(true), runCatching { settings.desktopModeEnabled })

        inUse.dispatch(DefaultDesktopModeAction.DesktopModeUpdated(false))
        assertEquals(Result.success(false), runCatching { settings.desktopModeEnabled })
    }
}

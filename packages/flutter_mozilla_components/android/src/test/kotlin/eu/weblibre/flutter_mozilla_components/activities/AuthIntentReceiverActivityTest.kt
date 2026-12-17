/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.activities

import android.content.Intent
import androidx.browser.customtabs.CustomTabsIntent
import androidx.core.net.toUri
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import mozilla.components.browser.state.action.CustomTabListAction
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.state.CustomTabSessionState
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.feature.session.SessionUseCases
import mozilla.components.feature.tabs.CustomTabsUseCases
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/** The tab [AuthIntentReceiverActivity] opens for a Firefox Accounts sign-in. */
@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class AuthIntentReceiverActivityTest {
    @Test
    fun `the sign-in tab is a mobile one while the browser asks for desktop sites`() {
        val added = mutableListOf<CustomTabSessionState>()
        // Only records: nothing here has an engine to load the page in.
        val store = BrowserStore(
            BrowserState(desktopMode = true),
            middleware = listOf { _, _, action ->
                if (action is CustomTabListAction.AddCustomTabAction) added += action.tab
            },
        )
        val signIn = Intent(Intent.ACTION_VIEW, "https://accounts.firefox.com/authorization".toUri())
            .putExtra(CustomTabsIntent.EXTRA_SESSION, null as android.os.Bundle?)

        val processed = AuthIntentReceiverActivity.authProcessor(
            CustomTabsUseCases(store, SessionUseCases(store).loadUrl).add,
            RuntimeEnvironment.getApplication().resources,
            isPrivate = false,
        ).process(signIn)

        assertTrue(processed)
        assertEquals("https://accounts.firefox.com/authorization", added.single().content.url)
        assertFalse(added.single().content.desktopMode)
    }
}

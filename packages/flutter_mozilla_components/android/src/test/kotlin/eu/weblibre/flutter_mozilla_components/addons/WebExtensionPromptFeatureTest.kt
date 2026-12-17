/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

package eu.weblibre.flutter_mozilla_components.addons

import eu.weblibre.flutter_mozilla_components.feature.PromptSheetTestActivity
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoAddonEvents
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.state.extension.WebExtensionPromptRequest.AfterInstallation.Permissions
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.concept.engine.webextension.WebExtension
import mozilla.components.feature.addons.Addon
import mozilla.components.feature.addons.AddonManager
import mozilla.components.feature.addons.ui.PermissionsDialogFragment
import org.junit.After
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.mock
import org.mockito.Mockito.`when`
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

private const val ADDON = "addon@example.org"
private const val DIALOG_TAG = "ADDONS_PERMISSIONS_DIALOG_FRAGMENT"

/** What a permissions dialog recreated with its window still answers. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class WebExtensionPromptFeatureTest {
    private val window = Robolectric.buildActivity(PromptSheetTestActivity::class.java).setup()
    private val fragments = window.get().supportFragmentManager
    private val extension = mock(WebExtension::class.java).also { `when`(it.id).thenReturn(ADDON) }

    private val answers = mutableListOf<Boolean>()
    private val pending = Permissions.Optional(
        extension,
        permissions = listOf("tabs", "history"),
        origins = emptyList(),
        dataCollectionPermissions = emptyList(),
        onConfirm = { answers += it },
    )

    private val feature = WebExtensionPromptFeature(
        store = BrowserStore(BrowserState(webExtensionPromptRequest = pending)),
        context = window.get(),
        fragmentManager = fragments,
        addonManager = mock(AddonManager::class.java),
        addonEvents = mock(GeckoAddonEvents::class.java),
    )

    private fun recreatedDialog(promptInstanceId: String): PermissionsDialogFragment {
        val dialog = PermissionsDialogFragment.newInstance(
            addon = Addon(ADDON),
            permissions = listOf("tabs"),
            origins = emptyList(),
            dataCollectionPermissions = emptyList(),
            promptInstanceId = promptInstanceId,
        )
        dialog.showNow(fragments, DIALOG_TAG)
        return dialog
    }

    @After
    fun tearDown() {
        feature.stop()
        window.close()
    }

    // The add-on is the same, so going by it granted the pending request from a
    // dialog that never listed all of it.
    @Test
    fun `a dialog of an earlier request cannot grant the pending one`() {
        val dialog = recreatedDialog(promptInstanceId = "an earlier request")

        feature.start()
        dialog.onPositiveButtonClicked?.invoke(Addon(ADDON), false, false)

        assertEquals(emptyList(), answers)
        assertNull(fragments.findFragmentByTag(DIALOG_TAG))
    }

    @Test
    fun `the pending request's own dialog still answers it`() {
        val dialog = recreatedDialog(promptInstanceId = pending.instanceId)

        feature.start()
        assertNotNull(dialog.onPositiveButtonClicked).invoke(Addon(ADDON), false, false)

        assertEquals(listOf(true), answers)
    }
}

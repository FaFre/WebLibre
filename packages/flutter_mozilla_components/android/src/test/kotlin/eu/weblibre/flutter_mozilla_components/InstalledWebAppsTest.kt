/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components

import android.content.Context
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.net.Uri
import kotlin.test.assertEquals
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class InstalledWebAppsTest {
    private val context: Context = RuntimeEnvironment.getApplication()

    @Before
    fun pinShortcuts() {
        pin("a", contextId = "iso1_a", profileId = "profile-a")
        pin("b", contextId = "iso1_b", profileId = "profile-b")
        pin("legacy", contextId = "iso1_legacy", profileId = null)
        pin("plain", contextId = "iso1_plain", profileId = "profile-a", type = "basic")
    }

    private fun pin(id: String, contextId: String, profileId: String?, type: String = PwaConstants.SHORTCUT_TYPE_PWA) {
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse("https://$id.example/"))
            .putExtra(PwaConstants.EXTRA_SHORTCUT_TYPE, type)
            .putExtra(PwaConstants.EXTRA_PWA_CONTEXT_ID, contextId)
        if (profileId != null) intent.putExtra(PwaConstants.EXTRA_PWA_PROFILE_UUID, profileId)
        val shortcut = ShortcutInfo.Builder(context, id).setShortLabel(id).setIntent(intent).build()
        context.getSystemService(ShortcutManager::class.java).requestPinShortcut(shortcut, null)
    }

    /** A profile's own list: what it installed, and what was installed before shortcuts named one. */
    @Test
    fun `a profile's web apps are those that name it or none`() {
        assertEquals(
            setOf("a", "legacy"),
            InstalledWebApps.shortcuts(context, "profile-a").map { it.id }.toSet(),
        )
    }

    /**
     * Every profile's web app contexts: one installed in another profile opens in this one too once
     * the user chooses to open it here, and has to be decided to load.
     */
    @Test
    fun `the decided contexts are those of every profile's web apps`() {
        assertEquals(setOf("iso1_a", "iso1_b", "iso1_legacy"), InstalledWebApps.contextIds(context))
    }
}

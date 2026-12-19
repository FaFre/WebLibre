/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature

import android.content.Context
import android.os.Looper
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.ExperimentalCoroutinesApi
import org.json.JSONObject
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.inOrder
import org.mockito.Mockito.mock
import org.mockito.Mockito.never
import org.mockito.Mockito.times
import org.mockito.Mockito.verify
import org.mockito.Mockito.`when`
import org.mozilla.geckoview.GeckoResult
import org.mozilla.geckoview.GeckoRuntime
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.ContentPermission
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.ContentPermission.VALUE_ALLOW
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.ContentPermission.VALUE_DENY
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.ContentPermission.VALUE_PROMPT
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.PERMISSION_GEOLOCATION
import org.mozilla.geckoview.StorageController
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

private const val ORIGIN = "https://maps.example:443"
private const val WORK = "container-work"

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class GeckoContextPermissionsTest {
    private val prefs = RuntimeEnvironment.getApplication().getSharedPreferences("test", Context.MODE_PRIVATE)
    private val storage = mock(StorageController::class.java)
    private val runtime = mock(GeckoRuntime::class.java).also { `when`(it.storageController).thenReturn(storage) }

    /** The context ID as Gecko stores it: "gvctx" and the ID in hex. */
    private fun entry(perm: String, value: Int, contextId: String?) = ContentPermission.fromJson(
        JSONObject().apply {
            put("uri", "https://maps.example/")
            put("principal", "principal")
            put("perm", perm)
            put("value", value)
            contextId?.let { put("contextId", "gvctx" + it.toByteArray().joinToString("") { byte -> "%02x".format(byte) }) }
        },
    )!!

    private fun geckoHolds(vararg entries: ContentPermission) {
        `when`(storage.allPermissions).thenReturn(GeckoResult.fromValue(entries.toList()))
        `when`(storage.getPermissions(ORIGIN, WORK, false)).thenReturn(GeckoResult.fromValue(emptyList()))
    }

    /** One lookup, with the main thread free for it: that is where Gecko is asked. */
    @OptIn(ExperimentalCoroutinesApi::class)
    private fun lookUp() {
        val lookup = CoroutineScope(Dispatchers.Unconfined).async {
            GeckoContextPermissions(prefs) { runtime }.of(ORIGIN, WORK, private = false)
        }
        shadowOf(Looper.getMainLooper()).idle()
        lookup.getCompleted()
    }

    /**
     * alpha-7 asked for location in a container every time, and Gecko kept each
     * answer for good all the same. After the update, an Allow given once must
     * not let the site have the location from then on.
     */
    @Test
    fun `a location answer from before containers had their own is asked again once`() {
        val allowed = entry("geolocation", VALUE_ALLOW, WORK)
        val denied = entry("geolocation", VALUE_DENY, "container-personal")
        val normalTabs = entry("geolocation", VALUE_ALLOW, contextId = null)
        val notifications = entry("desktop-notification", VALUE_ALLOW, WORK)
        geckoHolds(allowed, denied, normalTabs, notifications)

        lookUp()
        lookUp()

        // Before the lookup, so not even the first one finds the old answer.
        inOrder(storage).apply {
            verify(storage).setPermission(allowed, VALUE_PROMPT)
            verify(storage, times(2)).getPermissions(ORIGIN, WORK, false)
        }
        verify(storage).setPermission(denied, VALUE_PROMPT)
        verify(storage, never()).setPermission(normalTabs, VALUE_PROMPT)
        verify(storage, never()).setPermission(notifications, VALUE_PROMPT)
        // Once: an answer remembered after that stays.
        verify(storage, times(1)).allPermissions
    }

    @Test
    fun `an answer to remember is stored under its context`() {
        GeckoContextPermissions(prefs) { runtime }
            .remember(ORIGIN, WORK, private = false, type = PERMISSION_GEOLOCATION, value = VALUE_ALLOW)

        verify(storage).setPermission(ORIGIN, WORK, false, PERMISSION_GEOLOCATION, VALUE_ALLOW)
    }
}

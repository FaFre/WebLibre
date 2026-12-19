/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.components

import android.content.Context
import eu.weblibre.flutter_mozilla_components.Components
import eu.weblibre.flutter_mozilla_components.NoopBinaryMessenger
import eu.weblibre.flutter_mozilla_components.feature.ContextEntry
import eu.weblibre.flutter_mozilla_components.pigeons.BrowserExtensionEvents
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoStateEvents
import kotlin.test.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.mock
import org.mockito.Mockito.verify
import org.mockito.Mockito.`when`
import org.mozilla.geckoview.GeckoRuntime
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.ContentPermission
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.PERMISSION_GEOLOCATION
import org.mozilla.geckoview.StorageController
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/**
 * A profile switch arms the restart before it shuts Gecko down, and from then
 * on the process has no committed profile, as in this test: EngineProvider
 * refuses a runtime, while the one in use still has to take back a container's
 * temporary answers.
 */
@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class CoreContextPermissionsTest {
    private val application: Context = RuntimeEnvironment.getApplication()

    @Test
    fun `a container's permissions are still reached once a restart is on its way`() {
        val storage = mock(StorageController::class.java)
        val inUse = mock(GeckoRuntime::class.java)
        `when`(inUse.storageController).thenReturn(storage)
        val messenger = NoopBinaryMessenger()
        val core = Core(
            application,
            mock(Components::class.java),
            GeckoStateEvents(messenger),
            BrowserExtensionEvents(messenger),
        )
        Core::class.java.getDeclaredField("runtime\$delegate").apply { isAccessible = true }.set(core, lazyOf(inUse))
        val answer = mock(ContentPermission::class.java)

        val reset = runCatching {
            core.contextPermissions.set(
                ContextEntry(PERMISSION_GEOLOCATION, ContentPermission.VALUE_ALLOW, thirdPartyOrigin = null, gecko = answer),
                ContentPermission.VALUE_PROMPT,
            )
        }

        assertEquals(Result.success(Unit), reset)
        verify(storage).setPermission(answer, ContentPermission.VALUE_PROMPT)
    }
}

/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.api

import eu.weblibre.flutter_mozilla_components.Components
import eu.weblibre.flutter_mozilla_components.GlobalComponents
import eu.weblibre.flutter_mozilla_components.components.Core
import eu.weblibre.flutter_mozilla_components.feature.ContextTemporaryPermissions
import eu.weblibre.flutter_mozilla_components.feature.FakeContextPermissions
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.mock
import org.mockito.Mockito.`when`
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.ContentPermission.VALUE_ALLOW
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.ContentPermission.VALUE_PROMPT
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.PERMISSION_GEOLOCATION
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

private const val ORIGIN = "https://maps.example:443"
private const val WORK = "container-work"

/**
 * Quit, a profile switch and an in-app restart end the process: an answer given
 * without "Remember" in a container has to be reset while Gecko still runs.
 */
@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class ShutdownSitePermissionsTest {
    private val gecko = FakeContextPermissions()
    private val temporaries = ContextTemporaryPermissions(gecko, CoroutineScope(Dispatchers.Unconfined))

    @Before
    fun setUp() {
        val core = mock(Core::class.java)
        `when`(core.contextTemporaryPermissions).thenReturn(temporaries)
        val components = mock(Components::class.java)
        `when`(components.existingCore).thenReturn(core)
        setComponents(components)
    }

    @After
    fun tearDown() = setComponents(null)

    private fun setComponents(components: Components?) {
        GlobalComponents::class.java.getDeclaredField("_components").apply { isAccessible = true }
            .set(GlobalComponents, components)
    }

    @Test
    fun `the engine stays up until a container's temporary answer is reset`() {
        temporaries.add(ContextTemporaryPermissions.Key(ORIGIN, WORK, false, PERMISSION_GEOLOCATION))
        gecko.decide(ORIGIN, WORK, PERMISSION_GEOLOCATION, VALUE_ALLOW)
        val geckoAnswers = CompletableDeferred<Unit>().also { gecko.holdNext = it }

        val shutdown = CoroutineScope(Dispatchers.Unconfined).launch { GeckoBrowserApiImpl().shutdown() }

        assertFalse(shutdown.isCompleted, "shut down before the reset")
        assertNotNull(GlobalComponents.components, "torn down before the reset")

        geckoAnswers.complete(Unit)

        assertEquals(VALUE_PROMPT, gecko.valueOf(ORIGIN, WORK, PERMISSION_GEOLOCATION))
        assertTrue(shutdown.isCompleted)
        assertNull(GlobalComponents.components)
    }

    @Test
    fun `with nothing to reset it asks Gecko nothing`() {
        val shutdown = CoroutineScope(Dispatchers.Unconfined).launch { GeckoBrowserApiImpl().shutdown() }

        assertTrue(shutdown.isCompleted)
        assertEquals(emptyList(), gecko.asked)
        assertNull(GlobalComponents.components)
    }
}

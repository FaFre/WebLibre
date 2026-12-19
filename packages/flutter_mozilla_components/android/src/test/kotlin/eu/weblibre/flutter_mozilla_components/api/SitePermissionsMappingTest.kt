/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.api

import eu.weblibre.flutter_mozilla_components.pigeons.SitePermissionStatus
import kotlin.test.Test
import kotlin.test.assertEquals
import mozilla.components.concept.engine.permission.SitePermissions
import mozilla.components.concept.engine.permission.SitePermissions.Status

class SitePermissionsMappingTest {
    private val stored = SitePermissions(
        origin = "https://router.example",
        localDeviceAccess = Status.ALLOWED,
        localNetworkAccess = Status.BLOCKED,
        bluetooth = Status.BLOCKED,
        savedAt = 1L,
    )

    /** The site sheet shows them, so a remembered answer can be seen and changed. */
    @Test
    fun localNetworkAndDeviceAnswersReachTheApp() {
        val shown = stored.toPigeonSitePermissions()

        assertEquals(SitePermissionStatus.ALLOWED, shown.localDeviceAccess)
        assertEquals(SitePermissionStatus.BLOCKED, shown.localNetworkAccess)
    }

    /**
     * The site sheet writes back what it read with one permission changed:
     * every other remembered answer has to come back as it was, not as "ask".
     */
    @Test
    fun savingAnotherPermissionKeepsTheRememberedOnes() {
        val edited = stored.toPigeonSitePermissions().copy(camera = SitePermissionStatus.ALLOWED)

        val saved = edited.toMozillaSitePermissions(stored)

        assertEquals(Status.ALLOWED, saved.camera)
        assertEquals(Status.ALLOWED, saved.localDeviceAccess)
        assertEquals(Status.BLOCKED, saved.localNetworkAccess)
        assertEquals(Status.BLOCKED, saved.bluetooth)
    }
}

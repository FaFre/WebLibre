/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.notifications

import eu.weblibre.flutter_mozilla_components.pigeons.NotificationWindowFiling
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class ServiceWorkerWindowsTest {
    private val work = NotificationWindowFiling(ownerContainerId = "work", holdId = "open:click")

    @Test
    fun `a marked tab is a service worker's window with its click's decision, once`() {
        ServiceWorkerWindows.mark("tab-1", work)

        assertEquals(work, ServiceWorkerWindows.take("tab-1"))
        assertNull(ServiceWorkerWindows.take("tab-1"))
    }

    @Test
    fun `another tab is not`() {
        ServiceWorkerWindows.mark("tab-2", work)

        assertNull(ServiceWorkerWindows.take("tab-3"))
        ServiceWorkerWindows.forget("tab-2")
    }

    @Test
    fun `a forgotten tab is not`() {
        ServiceWorkerWindows.mark("tab-4", work)
        ServiceWorkerWindows.forget("tab-4")

        assertNull(ServiceWorkerWindows.take("tab-4"))
    }
}

/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature

import kotlin.test.AfterTest
import kotlin.test.assertEquals
import kotlin.test.assertNull
import org.junit.Test

class BlockedCustomTabNavigationsTest {
    @AfterTest
    fun drain() {
        BlockedCustomTabNavigations.take("ct")
        BlockedCustomTabNavigations.take("other")
    }

    @Test
    fun `a report waits for a window that is not up yet, the latest one`() {
        BlockedCustomTabNavigations.put("ct", "https://assigned.example/a")
        BlockedCustomTabNavigations.put("ct", "https://assigned.example/b")

        assertEquals("https://assigned.example/b", BlockedCustomTabNavigations.take("ct"))
        assertNull(BlockedCustomTabNavigations.take("ct"))
    }

    @Test
    fun `a window that is up is told at once, and only about its own tab`() {
        var told = 0
        val listener: () -> Unit = { told++ }
        BlockedCustomTabNavigations.register("ct", listener)

        BlockedCustomTabNavigations.put("other", "https://assigned.example/")
        assertEquals(0, told)
        BlockedCustomTabNavigations.put("ct", "https://assigned.example/")
        assertEquals(1, told)

        BlockedCustomTabNavigations.unregister("ct", listener)
        BlockedCustomTabNavigations.put("ct", "https://assigned.example/again")
        assertEquals(1, told)
    }
}

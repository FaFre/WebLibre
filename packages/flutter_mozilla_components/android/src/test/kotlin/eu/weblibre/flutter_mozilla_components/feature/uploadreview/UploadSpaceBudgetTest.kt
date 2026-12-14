/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature.uploadreview

import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import org.junit.Test

class UploadSpaceBudgetTest {
    /** Live free space, as the filesystem would report it. */
    private var free = 1_000L

    private val budget = UploadSpaceBudget({ free }, keepFree = 100, chunkBytes = 50)

    /** Writes [bytes] through [reservation], as the copy does: accounted first, then on disk. */
    private fun write(reservation: UploadSpaceBudget.Reservation, bytes: Long): Boolean =
        reservation.consume(bytes).also { if (it) free -= bytes }

    @Test
    fun `a batch larger than the space left is refused up front`() {
        assertNull(budget.reserve(901))
    }

    @Test
    fun `an exact fit is accepted`() {
        assertNotNull(budget.reserve(900))
        assertEquals(0, budget.available())
    }

    @Test
    fun `unknown free space fails closed`() {
        free = 0
        val unknown = UploadSpaceBudget({ null })
        assertNull(unknown.reserve(0))
    }

    @Test
    fun `two reviews whose unwritten reservations together exceed the space can't both start`() {
        assertNotNull(budget.reserve(500))
        // Alone it would fit (900 free above the reserve), but 500 are promised already.
        assertNull(budget.reserve(500))
        assertNotNull(budget.reserve(400))
    }

    @Test
    fun `written bytes are not subtracted twice`() {
        val first = budget.reserve(600)!!
        assertTrue(write(first, 300))
        // Live free space is 700 now, and 300 of the first review are still to come:
        // 700 − 100 − 300 = 300 can be reserved, no less.
        assertEquals(300, budget.available())
        assertNotNull(budget.reserve(300))
    }

    @Test
    fun `a size the provider understated extends the reservation in chunks until it no longer fits`() {
        val reservation = budget.reserve(100)!!
        assertTrue(write(reservation, 100))
        // Past the stated size: each step reads the live free space again.
        assertTrue(write(reservation, 50))
        assertTrue(write(reservation, 700))
        assertEquals(50, budget.available())
        assertFalse(write(reservation, 60))
    }

    @Test
    fun `space another app takes while writing stops the write at the next check`() {
        val reservation = budget.reserve(400)!!
        assertTrue(write(reservation, 40))
        free -= 600 // someone else fills the disk
        assertFalse(write(reservation, 40))
    }

    @Test
    fun `releasing gives back what was not written, once`() {
        val reservation = budget.reserve(600)!!
        assertTrue(write(reservation, 200))
        reservation.release()
        reservation.release()
        assertEquals(700, budget.available())
        assertFalse(reservation.consume(1))
    }
}

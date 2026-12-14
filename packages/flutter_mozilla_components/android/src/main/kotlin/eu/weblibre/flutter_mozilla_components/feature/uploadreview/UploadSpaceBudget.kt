/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature.uploadreview

import eu.weblibre.flutter_mozilla_components.ext.availableBytes
import java.io.File

/**
 * The space every running upload review may still write, shared by all of
 * them, so two reviews in different tabs or windows never both count the same
 * free space.
 *
 * Available = live free space − [keepFree] − the bytes running reviews have
 * reserved but **not yet written**. Bytes already written are gone from the
 * live free space, so subtracting them again would refuse batches that fit.
 * An exact fit is accepted. There is no batch ceiling: a large video upload
 * that works today keeps working, as long as the space is there.
 *
 * Every write is checked as it happens, because other apps use space too: a
 * write that needs more than its reservation extends it in [chunkBytes] steps,
 * and each step reads the live free space again.
 */
class UploadSpaceBudget(
    private val freeBytes: () -> Long?,
    private val keepFree: Long = KEEP_FREE_BYTES,
    private val chunkBytes: Long = CHUNK_BYTES,
) {
    /** Reserved by running reviews and not written yet. Guarded by `this`. */
    private var unwritten = 0L

    /** Reserves [bytes] up front, or null when they don't fit. */
    fun reserve(bytes: Long): Reservation? = synchronized(this) {
        if (!fitsLocked(bytes)) return null
        unwritten += bytes
        Reservation(bytes)
    }

    /** What could still be reserved now; for tests and logs. */
    fun available(): Long? = synchronized(this) {
        freeBytes()?.let { it - keepFree - unwritten }
    }

    private fun fitsLocked(bytes: Long): Boolean {
        // Unknown free space fails closed: the review stops with "not enough
        // storage" rather than filling the disk.
        val free = freeBytes() ?: return false
        return free - keepFree - unwritten >= bytes
    }

    /** One review's share. Released when the review hands over, is cancelled or fails. */
    inner class Reservation internal constructor(private var remaining: Long) {
        private var released = false

        /** Written since the live free space was last read. */
        private var sinceCheck = 0L

        /**
         * Accounts for [bytes] about to be written. Takes them from what is
         * reserved and extends the reservation when that runs out (a provider
         * that understated a size, or gave none). Within the reservation, the
         * live free space is read again every [chunkBytes]. False when the
         * bytes no longer fit: the write must not happen.
         */
        fun consume(bytes: Long): Boolean = synchronized(this@UploadSpaceBudget) {
            if (released) return false
            if (bytes > remaining) {
                val extra = maxOf(chunkBytes, bytes - remaining)
                if (!fitsLocked(extra)) return false
                remaining += extra
                unwritten += extra
                sinceCheck = 0
            } else if (sinceCheck + bytes >= chunkBytes) {
                if (!fitsLocked(0)) return false
                sinceCheck = 0
            }
            sinceCheck += bytes
            remaining -= bytes
            unwritten -= bytes
            true
        }

        /** Gives back what was reserved and not written. Idempotent. */
        fun release() = synchronized(this@UploadSpaceBudget) {
            if (released) return
            released = true
            unwritten -= remaining
            remaining = 0
        }
    }

    companion object {
        /** Kept free for the rest of the system. */
        const val KEEP_FREE_BYTES = 256L * 1024 * 1024

        /** How much a write past its reservation extends it by. */
        const val CHUNK_BYTES = 8L * 1024 * 1024

        @Volatile private var shared: UploadSpaceBudget? = null

        /**
         * The process's budget. Every `Core` writes uploads into the same
         * [cacheDir], the root application context's, so one budget covers them.
         */
        fun shared(cacheDir: () -> File): UploadSpaceBudget =
            shared ?: synchronized(this) {
                shared ?: UploadSpaceBudget({ cacheDir().availableBytes() }).also { shared = it }
            }
    }
}

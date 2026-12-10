/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature

import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * Extension writes reach Dart through this throttle: never more than one event
 * per window, and never a write left without an event after it.
 */
class BookmarkChangeSignalTest {
    /** A clock and a scheduler that only move when the test says so. */
    private class ManualTime : BookmarkChangeSignal.Scheduler {
        var now = 0L
        private val pending = mutableListOf<Pair<Long, () -> Unit>>()

        override fun schedule(
            delayMs: Long,
            block: () -> Unit,
        ): BookmarkChangeSignal.Cancellable {
            val task = (now + delayMs) to block
            pending += task
            return BookmarkChangeSignal.Cancellable { pending -= task }
        }

        fun advanceBy(ms: Long) {
            val target = now + ms
            while (true) {
                val next = pending.filter { it.first <= target }.minByOrNull { it.first } ?: break
                pending -= next
                now = next.first
                next.second()
            }
            now = target
        }

        val pendingCount get() = pending.size
    }

    private val time = ManualTime()
    private val emitted = mutableListOf<Long>()
    private val signal = BookmarkChangeSignal(
        windowMs = 500,
        now = { time.now },
        scheduler = time,
    ) { emitted += time.now }

    @Test
    fun `a single write emits once, at once`() {
        signal.onWrite()
        time.advanceBy(2_000)

        assertEquals(listOf(0L), emitted)
    }

    @Test
    fun `writes inside the window fold into one trailing event`() {
        signal.onWrite()
        time.advanceBy(100)
        signal.onWrite()
        time.advanceBy(100)
        signal.onWrite()
        time.advanceBy(2_000)

        assertEquals(listOf(0L, 500L), emitted)
    }

    @Test
    fun `a long burst emits periodically and once more after its last write`() {
        // A write every 50 ms for 2 s.
        repeat(41) {
            signal.onWrite()
            time.advanceBy(50)
        }
        time.advanceBy(2_000)

        // Leading at 0, then one at the end of each window while writes keep
        // coming. The last write, at 2000, comes right after the event at 2000,
        // so it gets a trailing one of its own at 2500. Nothing stays pending.
        assertEquals(listOf(0L, 500L, 1000L, 1500L, 2000L, 2500L), emitted)
        assertEquals(0, time.pendingCount)
    }

    @Test
    fun `the last write of a burst is always followed by an event`() {
        signal.onWrite()
        time.advanceBy(499)
        signal.onWrite()

        assertEquals(listOf(0L), emitted)
        time.advanceBy(1)
        assertEquals(listOf(0L, 500L), emitted)
    }

    @Test
    fun `a write after a quiet window is a new leading event`() {
        signal.onWrite()
        time.advanceBy(800)
        signal.onWrite()

        assertEquals(listOf(0L, 800L), emitted)
    }

    @Test
    fun `cancel drops the pending trailing event`() {
        signal.onWrite()
        time.advanceBy(100)
        signal.onWrite()
        signal.cancel()
        time.advanceBy(2_000)

        assertEquals(listOf(0L), emitted)
        assertEquals(0, time.pendingCount)
    }
}

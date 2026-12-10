/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature

import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import eu.weblibre.flutter_mozilla_components.GlobalComponents
import eu.weblibre.flutter_mozilla_components.ext.EventSequence

/**
 * Tells Dart that bookmarks changed without the app writing them: a
 * WebExtension (Floccus and the like) wrote through `browser.bookmarks`, which
 * [GeckoBookmarksExtensionBridge] answers.
 *
 * A sync of many bookmarks is many writes, so this throttles with a leading
 * and a trailing call. The first write after a quiet window emits at once;
 * writes within [windowMs] of an emission fold into one trailing emission at
 * the end of that window. A long burst therefore emits once per window, and
 * the last write is always followed by an event, so Dart never stays behind.
 *
 * [now] and [scheduler] are injectable for tests. All calls happen on one
 * thread (the main thread in the app), so there is no locking.
 */
class BookmarkChangeSignal(
    private val windowMs: Long = DEFAULT_WINDOW_MS,
    private val now: () -> Long = SystemClock::elapsedRealtime,
    private val scheduler: Scheduler = MainThreadScheduler,
    private val emit: () -> Unit,
) {
    /** Runs a block after a delay, and can take it back. */
    interface Scheduler {
        fun schedule(delayMs: Long, block: () -> Unit): Cancellable
    }

    fun interface Cancellable {
        fun cancel()
    }

    private var lastEmittedAt: Long? = null
    private var trailing: Cancellable? = null

    /** A write just succeeded. */
    fun onWrite() {
        // A trailing event is already due, and will cover this write too.
        if (trailing != null) return

        val time = now()
        val last = lastEmittedAt
        if (last == null || time - last >= windowMs) {
            fire(time)
            return
        }

        trailing = scheduler.schedule(windowMs - (time - last)) {
            trailing = null
            fire(now())
        }
    }

    /**
     * Drops a pending trailing event, for when the Flutter engine detaches:
     * there is nobody left to tell, and the next engine reloads anyway.
     */
    fun cancel() {
        trailing?.cancel()
        trailing = null
    }

    private fun fire(time: Long) {
        lastEmittedAt = time
        emit()
    }

    private object MainThreadScheduler : Scheduler {
        private val handler by lazy { Handler(Looper.getMainLooper()) }

        override fun schedule(delayMs: Long, block: () -> Unit): Cancellable {
            val runnable = Runnable(block)
            handler.postDelayed(runnable, delayMs)
            return Cancellable { handler.removeCallbacks(runnable) }
        }
    }

    companion object {
        const val DEFAULT_WINDOW_MS = 500L

        /** The app's signal, sending to [GlobalComponents.bookmarkChangeEvents]. */
        val instance: BookmarkChangeSignal by lazy {
            BookmarkChangeSignal {
                GlobalComponents.bookmarkChangeEvents
                    ?.onExternalBookmarksChanged(EventSequence.next()) {}
            }
        }
    }
}

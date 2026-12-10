/*
 * Copyright (c) 2024-2026 Fabian Freund.
 *
 * This file is part of WebLibre
 * (see https://weblibre.eu).
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU Affero General Public License as
 * published by the Free Software Foundation, either version 3 of the
 * License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Affero General Public License for more details.
 *
 * You should have received a copy of the GNU Affero General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>.
 */
package eu.weblibre.flutter_mozilla_components.startup

/**
 * Names the Dart app half this process answers to. Android can recreate
 * Flutter (a new engine, or a hot restart) while the process, and Gecko with
 * it, lives on, and what a Dart run wrote into native outlives it. A new app
 * half [begin]s before its first write; from then on, every registry that
 * takes Dart's writes refuses or ignores those of the halves before it
 * ([whileCurrent]): `HistoryExclusions`, `IsolationHoldRegistry` and
 * `AppLinkPolicyStore`. One epoch for all of them, so none takes a replaced
 * half's write that another already refuses.
 *
 * Not the process token (`StartupArbiter.processInstanceId`), which names
 * the native process, the same for every Dart run it hosts.
 */
object AppHalfEpoch {
    /** The Pigeon error code a replaced app half's write is refused with. */
    const val STALE_CODE = "stale-epoch"

    private val lock = Any()

    /** Never reset: it orders the process. */
    @Volatile
    private var newest = 0L

    /** Names a new app half: higher than every earlier one. */
    fun begin(): Long = synchronized(lock) { ++newest }

    /** The app half [begin] named last; 0 before the first. */
    val current: Long get() = newest

    /**
     * Runs [write] for the app half [epoch] names while it is the newest, and
     * returns what it returns; null, running nothing, once a newer one has
     * begun. A [begin] waits for it: a write that had only checked [current]
     * could land after the newer half began, and that half's first read
     * would not see it.
     *
     * The caller takes its own lock inside [write], never this one inside
     * its own. For a write on a worker thread, which would hold a [begin] on
     * the platform thread up for its I/O, the writer's own lock serves
     * instead: compare with [current] under it, in the step that commits, as
     * `AppLinkPolicyStore.setPolicy` does.
     */
    fun <T : Any> whileCurrent(epoch: Long, write: () -> T): T? = synchronized(lock) {
        if (epoch == newest) write() else null
    }
}

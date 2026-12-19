/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.components

import android.content.Context
import android.content.SharedPreferences
import androidx.core.content.edit
import eu.weblibre.flutter_mozilla_components.ProfilePrefs
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import mozilla.components.concept.storage.Storage
import mozilla.components.support.base.log.logger.Logger

/**
 * Places' own maintenance (pruning visits once the database passes
 * [DB_SIZE_LIMIT_BYTES], among others), run from a running full set of
 * components at most once a day per profile.
 *
 * AC's `PlacesHistoryStorageWorker` waits for an idle device and a battery
 * that is not low. By then this process is usually gone, and a process
 * WorkManager starts for the worker builds no components, so its
 * `GlobalPlacesDependencyProvider` throws and the run fails (F4 of
 * `plans/GECKO_162_UPGRADE_AND_WIRING_REVIEW_2026-12-17.md`). The worker stays
 * registered: it does its job when this process happens to be alive.
 */
internal object PlacesMaintenance {
    /**
     * AC's limit (`PlacesHistoryStorageWorker.DB_SIZE_LIMIT_IN_BYTES`, internal
     * there, so not readable from here).
     */
    const val DB_SIZE_LIMIT_BYTES = 75 * 1024 * 1024

    const val INTERVAL_MS = 24L * 60 * 60 * 1000

    /** After the start's own disk and database work. */
    const val START_DELAY_MS = 2L * 60 * 1000

    private const val LAST_RUN_PREF = "browser.weblibre.placesMaintenanceLastRun"

    private val logger = Logger("PlacesMaintenance")

    /**
     * Runs [storage]'s maintenance [START_DELAY_MS] from now if the profile's
     * last run is a day old, unless [isCurrent] says the components holding
     * [storage] were replaced meanwhile (a profile switch). Null when no
     * profile is committed, which has nowhere to keep the time of the run.
     */
    fun schedule(
        context: Context,
        storage: Storage,
        scope: CoroutineScope,
        isCurrent: () -> Boolean,
        clock: () -> Long = System::currentTimeMillis,
    ): Job? {
        val key = ProfilePrefs.key(LAST_RUN_PREF) ?: return null
        val prefs = ProfilePrefs.of(context)
        return scope.launch {
            delay(START_DELAY_MS)
            if (isCurrent()) runIfDue(prefs, key, storage, clock)
        }
    }

    /**
     * Runs the maintenance when [key] in [prefs] holds a run a day old or none,
     * and records the run once it succeeded: a failed one is tried again at the
     * next start.
     */
    suspend fun runIfDue(
        prefs: SharedPreferences,
        key: String,
        storage: Storage,
        clock: () -> Long,
    ) {
        val lastRun = prefs.getLong(key, 0L)
        val now = clock()
        // A clock set back makes the last run lie in the future: due as well.
        if (now - lastRun in 0 until INTERVAL_MS) return
        try {
            storage.runMaintenance(DB_SIZE_LIMIT_BYTES.toUInt())
            prefs.edit { putLong(key, clock()) }
            logger.info("Places maintenance ran")
        } catch (e: Exception) {
            logger.warn("Places maintenance failed; trying again at the next start", e)
        }
    }
}

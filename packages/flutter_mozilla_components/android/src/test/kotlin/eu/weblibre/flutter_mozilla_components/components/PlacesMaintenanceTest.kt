/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.components

import android.content.Context
import kotlin.test.assertEquals
import kotlinx.coroutines.runBlocking
import mozilla.components.concept.storage.Storage
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/** F4: Places' maintenance runs from a running app, once a day per profile. */
@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class PlacesMaintenanceTest {
    private class RecordingStorage(private val fails: Boolean = false) : Storage {
        val runs = mutableListOf<UInt>()

        override suspend fun warmUp() = Unit

        override suspend fun runMaintenance(dbSizeLimit: UInt) {
            runs += dbSizeLimit
            if (fails) throw IllegalStateException("closed")
        }
    }

    private val prefs = RuntimeEnvironment.getApplication()
        .getSharedPreferences("places-maintenance-test", Context.MODE_PRIVATE)
        .also { it.edit().clear().commit() }

    private val day = PlacesMaintenance.INTERVAL_MS
    private val now = 100 * day

    private fun run(storage: Storage) = runBlocking {
        PlacesMaintenance.runIfDue(prefs, KEY, storage, clock = { now })
    }

    @Test
    fun `a profile that never ran it runs it with AC's size limit`() {
        val storage = RecordingStorage()

        run(storage)

        assertEquals(listOf(PlacesMaintenance.DB_SIZE_LIMIT_BYTES.toUInt()), storage.runs)
        assertEquals(now, prefs.getLong(KEY, 0L))
    }

    @Test
    fun `it runs again only after a day`() {
        prefs.edit().putLong(KEY, now - day + 1).commit()
        val early = RecordingStorage()
        run(early)
        assertEquals(emptyList(), early.runs)

        prefs.edit().putLong(KEY, now - day).commit()
        val due = RecordingStorage()
        run(due)
        assertEquals(1, due.runs.size)
    }

    @Test
    fun `a run that failed is tried again at the next start`() {
        prefs.edit().putLong(KEY, now - 2 * day).commit()

        run(RecordingStorage(fails = true))

        assertEquals(now - 2 * day, prefs.getLong(KEY, 0L))
    }

    @Test
    fun `a clock set back does not hold it off`() {
        prefs.edit().putLong(KEY, now + day).commit()
        val storage = RecordingStorage()

        run(storage)

        assertEquals(1, storage.runs.size)
    }

    private companion object {
        const val KEY = "browser.weblibre.placesMaintenanceLastRun.test"
    }
}

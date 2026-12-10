/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/. */

package eu.weblibre.flutter_mozilla_components.history

import android.app.Application
import eu.weblibre.flutter_mozilla_components.ActiveProfile
import eu.weblibre.flutter_mozilla_components.pigeons.HistoryExclusionReadOrder
import eu.weblibre.flutter_mozilla_components.startup.AppHalfEpoch
import eu.weblibre.flutter_mozilla_components.startup.StartupArbiter
import eu.weblibre.flutter_mozilla_components.startup.StartupPaths
import java.io.File
import java.nio.file.Files
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import org.json.JSONObject
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

private const val PROFILE = "0199a0b1-2222-7222-8222-222222222222"

/**
 * The snapshot a cold start reads ([HistoryExclusions.loadPersisted]) is
 * fenced like the one in memory: a replaced app half's late snapshot is
 * written to neither.
 */
@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class HistoryExclusionsEpochTest {
    private val application: Application get() = RuntimeEnvironment.getApplication()
    private val tempDirs = mutableListOf<File>()

    @Before
    fun setUp() {
        reset()
        commitProfile()
    }

    @After
    fun tearDown() {
        // The next test's app half starts from nothing excluded.
        HistoryExclusions.update(
            context = null,
            excludedTabIds = emptyList(),
            knownTabIds = emptyList(),
            excludedContextIds = emptyList(),
            excludedContainerIds = emptyList(),
            order = HistoryExclusionReadOrder(AppHalfEpoch.begin(), 1L),
        )
        HistoryExclusions.forgetAll()
        reset()
        tempDirs.forEach { it.deleteRecursively() }
    }

    private fun reset() {
        StartupArbiter.resetForTest()
        ActiveProfile.resetForTest()
    }

    /** Commits [PROFILE], as a start does: its snapshot is persisted under its key. */
    private fun commitProfile() {
        val filesDir = Files.createTempDirectory("weblibre_history_exclusions").toFile()
        tempDirs += filesDir
        val paths = StartupPaths(filesDir)
        val profileDir = File(paths.profilesDir, "profile-$PROFILE")
        profileDir.mkdirs()
        File(profileDir, StartupPaths.PROFILE_METADATA_FILE_NAME).writeText(
            JSONObject().put("id", PROFILE).put("name", "Profile").toString(),
        )
        StartupArbiter.initialize(paths, { })
        StartupArbiter.tryCommitExternal(null, trusted = false)
    }

    /** A snapshot from Dart that excludes the tabs [excluded], read at [epoch] / [generation]. */
    private fun snapshot(excluded: List<String>, epoch: Long, generation: Long) =
        HistoryExclusions.update(
            context = application,
            excludedTabIds = excluded,
            knownTabIds = listOf("tab-a", "tab-b"),
            excludedContextIds = emptyList(),
            excludedContainerIds = emptyList(),
            order = HistoryExclusionReadOrder(epoch, generation),
        )

    private fun excluded(tabId: String) = HistoryExclusions.isExcluded(tabId, contextId = null)

    @Test
    fun `a new app half fences a late snapshot of the half it replaced, persisted copy included`() {
        val replaced = AppHalfEpoch.begin()
        snapshot(listOf("tab-a"), replaced, 1L)

        val replacement = AppHalfEpoch.begin()
        // Read by the replaced half before it stopped, arriving only now,
        // before the replacement's first snapshot.
        snapshot(listOf("tab-b"), replaced, 2L)
        assertTrue(excluded("tab-a"))
        assertFalse(excluded("tab-b"))

        // A cold start reads the last snapshot taken, not the late one.
        HistoryExclusions.loadPersisted(application)
        assertTrue(excluded("tab-a"))
        assertFalse(excluded("tab-b"))

        snapshot(listOf("tab-b"), replacement, 1L)
        HistoryExclusions.loadPersisted(application)
        assertFalse(excluded("tab-a"))
        assertTrue(excluded("tab-b"))
    }
}

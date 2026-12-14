/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components

import android.content.Context
import androidx.core.content.edit
import eu.weblibre.flutter_mozilla_components.pigeons.UploadMetadataReviewMode
import eu.weblibre.flutter_mozilla_components.startup.StartupArbiter
import eu.weblibre.flutter_mozilla_components.startup.StartupPaths
import java.io.File
import java.nio.file.Files
import kotlin.test.assertEquals
import org.json.JSONObject
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

private const val PROFILE_A = "0199a0b1-1111-7111-8111-111111111111"
private const val PROFILE_B = "0199a0b1-2222-7222-8222-222222222222"

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class UploadMetadataPreferenceTest {
    private val context: Context = RuntimeEnvironment.getApplication()
    private val tempDirs = mutableListOf<File>()

    @Before
    fun setUp() {
        StartupArbiter.resetForTest()
    }

    @After
    fun tearDown() {
        StartupArbiter.resetForTest()
        tempDirs.forEach { it.deleteRecursively() }
    }

    /** Commits [profileId] as this process's profile, as a headless start does. */
    private fun commitProfile(profileId: String) {
        StartupArbiter.resetForTest()
        val filesDir = Files.createTempDirectory("weblibre_upload_review_pref").toFile()
        tempDirs += filesDir
        val paths = StartupPaths(filesDir)
        val profileDir = File(paths.profilesDir, "profile-$profileId")
        profileDir.mkdirs()
        File(profileDir, StartupPaths.PROFILE_METADATA_FILE_NAME).writeText(
            JSONObject().put("id", profileId).put("name", "Profile").toString(),
        )
        StartupArbiter.initialize(paths, { })
        StartupArbiter.tryCommitExternal(null, trusted = false)
        assertEquals("profile-$profileId", ActiveProfile.prefix)
    }

    @Test
    fun `before a profile is committed it reads Ask and drops writes`() {
        UploadMetadataPreference.write(context, UploadMetadataReviewMode.OFF)
        assertEquals(UploadMetadataReviewMode.ASK, UploadMetadataPreference.read(context))

        commitProfile(PROFILE_A)
        assertEquals(UploadMetadataReviewMode.ASK, UploadMetadataPreference.read(context))
    }

    @Test
    fun `each profile keeps its own choice`() {
        commitProfile(PROFILE_A)
        UploadMetadataPreference.write(context, UploadMetadataReviewMode.REMOVE_AUTOMATICALLY)
        assertEquals(UploadMetadataReviewMode.REMOVE_AUTOMATICALLY, UploadMetadataPreference.read(context))
        UploadMetadataPreference.write(context, UploadMetadataReviewMode.OFF)
        assertEquals(UploadMetadataReviewMode.OFF, UploadMetadataPreference.read(context))

        commitProfile(PROFILE_B)
        assertEquals(UploadMetadataReviewMode.ASK, UploadMetadataPreference.read(context))

        commitProfile(PROFILE_A)
        assertEquals(UploadMetadataReviewMode.OFF, UploadMetadataPreference.read(context))
    }

    @Test
    fun `a value this build does not know reads as Ask`() {
        commitProfile(PROFILE_A)
        val key = requireNotNull(ProfilePrefs.key("browser.weblibre.uploadMetadataReview"))
        ProfilePrefs.of(context).edit { putString(key, "SOMETHING_NEWER") }

        assertEquals(UploadMetadataReviewMode.ASK, UploadMetadataPreference.read(context))
    }
}

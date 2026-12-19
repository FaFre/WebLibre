/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.api

import androidx.paging.DataSource
import eu.weblibre.flutter_mozilla_components.PermissionStorage
import eu.weblibre.flutter_mozilla_components.pigeons.SitePermissionStatus
import eu.weblibre.flutter_mozilla_components.pigeons.SitePermissions as PigeonSitePermissions
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import mozilla.components.concept.engine.permission.PermissionRequest
import mozilla.components.concept.engine.permission.SitePermissions
import mozilla.components.concept.engine.permission.SitePermissions.Status
import mozilla.components.concept.engine.permission.SitePermissionsStorage

class GeckoSitePermissionsApiTest {
    /** Keyed like AC's database: the name has to match exactly. */
    private class ExactNameStorage : SitePermissionsStorage {
        val rows = mutableMapOf<String, SitePermissions>()

        override suspend fun save(sitePermissions: SitePermissions, request: PermissionRequest?, private: Boolean) {
            rows[sitePermissions.origin] = sitePermissions
        }

        override suspend fun update(sitePermissions: SitePermissions, private: Boolean) {
            rows[sitePermissions.origin] = sitePermissions
        }

        override suspend fun findSitePermissionsBy(
            origin: String,
            includeTemporary: Boolean,
            private: Boolean,
        ): SitePermissions? = rows[origin]

        override suspend fun remove(sitePermissions: SitePermissions, private: Boolean) {
            rows.remove(sitePermissions.origin)
        }

        override suspend fun removeAll() = rows.clear()

        override suspend fun all(): List<SitePermissions> = rows.values.toList()

        override suspend fun getSitePermissionsPaged(): DataSource.Factory<Int, SitePermissions> =
            throw UnsupportedOperationException()
    }

    private val stored = ExactNameStorage()
    private val api = GeckoSitePermissionsApiImpl { PermissionStorage(stored, Dispatchers.Unconfined) }

    /** What AC's prompt saves when the user remembers an answer: the origin with its port spelled out. */
    private fun rememberedByAPrompt() {
        stored.rows["https://maps.example:443"] = SitePermissions(
            origin = "https://maps.example:443",
            location = Status.ALLOWED,
            camera = Status.BLOCKED,
            savedAt = 1L,
        )
    }

    @Test
    fun theSheetFindsWhatAPromptRemembered() = runBlocking {
        rememberedByAPrompt()

        val shown = api.getSitePermissions("https://maps.example", private = false)

        assertEquals(SitePermissionStatus.ALLOWED, shown?.location)
        assertEquals(SitePermissionStatus.BLOCKED, shown?.camera)
        // The repository writes only under the name it asked with.
        assertEquals("https://maps.example", shown?.origin)
    }

    @Test
    fun anEditFromTheSheetChangesThatRowAndReadsBack() = runBlocking {
        rememberedByAPrompt()
        val shown = assertNotNull(api.getSitePermissions("https://maps.example", private = false))

        api.setSitePermissions(shown.copy(camera = SitePermissionStatus.ALLOWED), private = false)

        assertEquals(setOf("https://maps.example:443"), stored.rows.keys)
        val again = api.getSitePermissions("https://maps.example", private = false)
        assertEquals(SitePermissionStatus.ALLOWED, again?.camera)
        assertEquals(SitePermissionStatus.ALLOWED, again?.location)
    }

    /** The sheet's first edit of a site creates the row: where AC's prompts will look for it. */
    @Test
    fun aFirstEditFromTheSheetIsKeptWherePromptsLook() = runBlocking {
        api.setSitePermissions(
            PigeonSitePermissions(origin = "https://maps.example", location = SitePermissionStatus.BLOCKED, savedAt = 1L),
            private = false,
        )

        assertEquals(setOf("https://maps.example:443"), stored.rows.keys)
        assertEquals(
            SitePermissionStatus.BLOCKED,
            api.getSitePermissions("https://maps.example", private = false)?.location,
        )
    }

    /** No prompt ever read a row an older sheet saved without the port: it must not start answering now. */
    @Test
    fun aRowSavedWithoutThePortStaysOutOfForce() = runBlocking {
        stored.rows["https://maps.example"] = SitePermissions(
            origin = "https://maps.example",
            camera = Status.ALLOWED,
            savedAt = 1L,
        )

        assertNull(api.getSitePermissions("https://maps.example", private = false))
    }

    @Test
    fun deletingFromTheSheetRemovesWhatAPromptRemembered() = runBlocking {
        rememberedByAPrompt()

        api.deleteSitePermissions("https://maps.example", private = false)

        assertEquals(emptySet(), stored.rows.keys)
    }

    @Test
    fun anOriginWithItsOwnPortKeepsIt() {
        assertEquals("http://printer.example:8080", storageKeyOf("http://printer.example:8080"))
    }
}

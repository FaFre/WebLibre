/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.api

import androidx.paging.DataSource
import eu.weblibre.flutter_mozilla_components.PermissionStorage
import eu.weblibre.flutter_mozilla_components.pigeons.AutoplayStatus
import eu.weblibre.flutter_mozilla_components.pigeons.SitePermissionStatus
import eu.weblibre.flutter_mozilla_components.pigeons.SitePermissions as PigeonSitePermissions
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import eu.weblibre.flutter_mozilla_components.feature.ContextTemporaryPermissions
import eu.weblibre.flutter_mozilla_components.feature.FakeContextPermissions
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import mozilla.components.concept.engine.permission.PermissionRequest
import mozilla.components.concept.engine.permission.SitePermissions
import mozilla.components.concept.engine.permission.SitePermissions.Status
import mozilla.components.concept.engine.permission.SitePermissionsStorage
import org.mozilla.geckoview.GeckoSession.PermissionDelegate
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.ContentPermission.VALUE_ALLOW
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.ContentPermission.VALUE_DENY
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.ContentPermission.VALUE_PROMPT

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
    private val contexts = FakeContextPermissions()
    private val temporaries = ContextTemporaryPermissions(contexts, CoroutineScope(Dispatchers.Unconfined))
    private val api = GeckoSitePermissionsApiImpl(
        storage = { PermissionStorage(stored, Dispatchers.Unconfined) },
        contexts = { contexts },
        temporaries = { temporaries },
    )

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

        val shown = api.getSitePermissions("https://maps.example", private = false, contextId = null)

        assertEquals(SitePermissionStatus.ALLOWED, shown?.location)
        assertEquals(SitePermissionStatus.BLOCKED, shown?.camera)
        // The repository writes only under the name it asked with.
        assertEquals("https://maps.example", shown?.origin)
    }

    @Test
    fun anEditFromTheSheetChangesThatRowAndReadsBack() = runBlocking {
        rememberedByAPrompt()
        val shown = assertNotNull(api.getSitePermissions("https://maps.example", private = false, contextId = null))

        api.setSitePermissions(shown.copy(camera = SitePermissionStatus.ALLOWED), private = false, contextId = null)

        assertEquals(setOf("https://maps.example:443"), stored.rows.keys)
        val again = api.getSitePermissions("https://maps.example", private = false, contextId = null)
        assertEquals(SitePermissionStatus.ALLOWED, again?.camera)
        assertEquals(SitePermissionStatus.ALLOWED, again?.location)
    }

    /** The sheet's first edit of a site creates the row: where AC's prompts will look for it. */
    @Test
    fun aFirstEditFromTheSheetIsKeptWherePromptsLook() = runBlocking {
        api.setSitePermissions(
            PigeonSitePermissions(origin = "https://maps.example", location = SitePermissionStatus.BLOCKED, savedAt = 1L),
            private = false,
            contextId = null,
        )

        assertEquals(setOf("https://maps.example:443"), stored.rows.keys)
        assertEquals(
            SitePermissionStatus.BLOCKED,
            api.getSitePermissions("https://maps.example", private = false, contextId = null)?.location,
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

        assertNull(api.getSitePermissions("https://maps.example", private = false, contextId = null))
    }

    @Test
    fun deletingFromTheSheetRemovesWhatAPromptRemembered() = runBlocking {
        rememberedByAPrompt()

        api.deleteSitePermissions("https://maps.example", private = false)

        assertEquals(emptySet(), stored.rows.keys)
    }

    // A container's sheet: its own decisions, only those it can change.

    private val work = "container-work"

    @Test
    fun aContainersSheetShowsItsOwnDecisionsAndNoneItCannotChange() = runBlocking {
        rememberedByAPrompt()
        contexts.decide("https://maps.example:443", work, PermissionDelegate.PERMISSION_GEOLOCATION, VALUE_DENY)
        contexts.decide("https://maps.example:443", work, PermissionDelegate.PERMISSION_STORAGE_ACCESS, VALUE_ALLOW)
        contexts.decide("https://maps.example:443", work, PermissionDelegate.PERMISSION_DESKTOP_NOTIFICATION, VALUE_PROMPT)
        contexts.decide("https://maps.example:443", work, PermissionDelegate.PERMISSION_LOCAL_NETWORK_ACCESS, VALUE_ALLOW)
        // Answered without "Remember": reset on the next load.
        temporaries.add(
            ContextTemporaryPermissions.Key(
                "https://maps.example:443",
                work,
                false,
                PermissionDelegate.PERMISSION_LOCAL_NETWORK_ACCESS,
            ),
        )

        val shown = assertNotNull(api.getSitePermissions("https://maps.example", private = false, contextId = work))

        assertEquals(SitePermissionStatus.BLOCKED, shown.location)
        assertEquals("https://maps.example", shown.origin)
        // Not the normal tabs' camera, nor anything the sheet could not change here.
        assertNull(shown.camera)
        assertNull(shown.crossOriginStorageAccess)
        assertNull(shown.notification)
        assertNull(shown.localNetworkAccess)
        assertNull(shown.autoplayAudible)
    }

    /** Gecko keeps the rules' own answer too, so the badge needs them to tell it from a change. */
    @Test
    fun aContainersDecisionsComeWithTheAutoplayRulesWhichAnEditDoesNotWrite() = runBlocking {
        rememberedByAPrompt()
        contexts.decide("https://maps.example:443", work, PermissionDelegate.PERMISSION_AUTOPLAY_AUDIBLE, VALUE_ALLOW)
        contexts.decide("https://maps.example:443", work, PermissionDelegate.PERMISSION_AUTOPLAY_INAUDIBLE, VALUE_DENY)

        val shown = assertNotNull(api.getSitePermissions("https://maps.example", private = false, contextId = work))

        assertEquals(AutoplayStatus.ALLOWED, shown.autoplayAudible)
        assertEquals(AutoplayStatus.BLOCKED, shown.autoplayInaudible)
        assertEquals(AutoplayStatus.BLOCKED, shown.autoplayAudibleDefault)
        assertEquals(AutoplayStatus.BLOCKED, shown.autoplayInaudibleDefault)
        api.setSitePermissions(shown, private = false, contextId = work)
        assertEquals(emptyList(), contexts.changes)

        // A normal tab's row keeps AC's defaults.
        val normal = assertNotNull(api.getSitePermissions("https://maps.example", private = false, contextId = null))
        assertNull(normal.autoplayAudibleDefault)
        assertNull(normal.autoplayInaudibleDefault)
    }

    @Test
    fun aContainerThatDecidedNothingShowsNothing() = runBlocking {
        rememberedByAPrompt()

        assertNull(api.getSitePermissions("https://maps.example", private = false, contextId = work))
    }

    @Test
    fun anEditInAContainerChangesThatContainersDecisionOnly() = runBlocking {
        rememberedByAPrompt()
        contexts.decide("https://maps.example:443", work, PermissionDelegate.PERMISSION_GEOLOCATION, VALUE_ALLOW)
        contexts.decide("https://maps.example:443", "container-personal", PermissionDelegate.PERMISSION_GEOLOCATION, VALUE_ALLOW)
        val shown = assertNotNull(api.getSitePermissions("https://maps.example", private = false, contextId = work))

        api.setSitePermissions(shown.copy(location = SitePermissionStatus.BLOCKED), private = false, contextId = work)

        assertEquals(VALUE_DENY, contexts.valueOf("https://maps.example:443", work, PermissionDelegate.PERMISSION_GEOLOCATION))
        assertEquals(
            VALUE_ALLOW,
            contexts.valueOf("https://maps.example:443", "container-personal", PermissionDelegate.PERMISSION_GEOLOCATION),
        )
        assertEquals(Status.ALLOWED, stored.rows.getValue("https://maps.example:443").location)
    }

    @Test
    fun anEditForADecisionTheContainerDoesNotHoldChangesNothing() = runBlocking {
        contexts.decide("https://maps.example:443", work, PermissionDelegate.PERMISSION_GEOLOCATION, VALUE_ALLOW)

        api.setSitePermissions(
            PigeonSitePermissions(
                origin = "https://maps.example",
                location = SitePermissionStatus.ALLOWED,
                notification = SitePermissionStatus.ALLOWED,
                savedAt = 0L,
            ),
            private = false,
            contextId = work,
        )

        assertEquals(emptyList(), contexts.changes)
        assertEquals(emptySet(), stored.rows.keys)
    }

    @Test
    fun anOriginWithItsOwnPortKeepsIt() {
        assertEquals("http://printer.example:8080", storageKeyOf("http://printer.example:8080"))
    }
}

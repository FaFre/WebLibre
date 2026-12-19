/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import mozilla.components.browser.state.state.createTab
import mozilla.components.concept.engine.permission.Permission
import mozilla.components.concept.engine.permission.PermissionRequest
import mozilla.components.concept.engine.permission.SitePermissions
import mozilla.components.concept.engine.permission.SitePermissions.AutoplayStatus
import mozilla.components.concept.engine.permission.SitePermissions.Status
import mozilla.components.concept.engine.permission.SitePermissionsStorage
import org.mockito.Mockito.mock
import org.mockito.Mockito.verify
import org.mockito.Mockito.`when`
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.ContentPermission.VALUE_ALLOW
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.ContentPermission.VALUE_DENY
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.ContentPermission.VALUE_PROMPT
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.PERMISSION_AUTOPLAY_AUDIBLE
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.PERMISSION_DESKTOP_NOTIFICATION
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.PERMISSION_GEOLOCATION
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.PERMISSION_STORAGE_ACCESS

private const val ORIGIN = "https://maps.example:443"
private const val WORK = "container-work"

class ContextSitePermissionsTest {
    private val gecko = FakeContextPermissions()
    private val temporaries = ContextTemporaryPermissions(gecko, CoroutineScope(Dispatchers.Unconfined))

    /** WebLibre's rules block both kinds of autoplay. */
    private fun storage(contextId: String = WORK) = ContextSitePermissionsStorage(
        contextId = contextId,
        private = false,
        permissions = gecko,
        temporaries = temporaries,
        autoplayAudible = AutoplayStatus.BLOCKED,
        autoplayInaudible = AutoplayStatus.BLOCKED,
    )

    private fun request(permission: Permission): PermissionRequest = mock(PermissionRequest::class.java).also {
        `when`(it.uri).thenReturn("https://maps.example/route")
        `when`(it.permissions).thenReturn(listOf(permission))
    }

    @Test
    fun theLookupReturnsTheContextsOwnDecision() = runBlocking {
        gecko.decide(ORIGIN, WORK, PERMISSION_GEOLOCATION, VALUE_ALLOW)

        val found = storage().findSitePermissionsBy(ORIGIN, private = false)

        assertEquals(Status.ALLOWED, found?.location)
        assertEquals(Status.NO_DECISION, found?.camera)
        assertEquals(listOf(WORK), gecko.asked)
    }

    @Test
    fun anotherContextsDecisionDoesNotAnswer() = runBlocking {
        gecko.decide(ORIGIN, "container-personal", PERMISSION_GEOLOCATION, VALUE_ALLOW)

        assertNull(storage().findSitePermissionsBy(ORIGIN, private = false))
    }

    /** A site with something decided would otherwise allow inaudible autoplay, the SitePermissions default. */
    @Test
    fun autoplayTheContextDidNotDecideFollowsTheRules() = runBlocking {
        gecko.decide(ORIGIN, WORK, PERMISSION_GEOLOCATION, VALUE_ALLOW)
        gecko.decide(ORIGIN, WORK, PERMISSION_AUTOPLAY_AUDIBLE, VALUE_ALLOW)

        val found = storage().findSitePermissionsBy(ORIGIN, private = false)

        assertEquals(AutoplayStatus.BLOCKED, found?.autoplayInaudible)
        assertEquals(AutoplayStatus.ALLOWED, found?.autoplayAudible)
    }

    @Test
    fun anAnswerWithoutRememberIsNotARememberedOne() = runBlocking {
        storage().saveTemporary(request(Permission.ContentGeoLocation()))
        // Gecko stores the answer as soon as it is given.
        gecko.decide(ORIGIN, WORK, PERMISSION_GEOLOCATION, VALUE_ALLOW)

        assertNull(storage().findSitePermissionsBy(ORIGIN, private = false))
        assertEquals(Status.ALLOWED, storage().findSitePermissionsBy(ORIGIN, includeTemporary = true, private = false)?.location)
    }

    @Test
    fun theResetAsksAgainForWhatWasAnsweredWithoutRemember() {
        storage().saveTemporary(request(Permission.ContentGeoLocation()))
        gecko.decide(ORIGIN, WORK, PERMISSION_GEOLOCATION, VALUE_ALLOW)
        gecko.decide(ORIGIN, "container-personal", PERMISSION_GEOLOCATION, VALUE_ALLOW)

        temporaries.reset()

        assertEquals(VALUE_PROMPT, gecko.valueOf(ORIGIN, WORK, PERMISSION_GEOLOCATION))
        assertEquals(VALUE_ALLOW, gecko.valueOf(ORIGIN, "container-personal", PERMISSION_GEOLOCATION))
    }

    private val locationKey = ContextTemporaryPermissions.Key(ORIGIN, WORK, false, PERMISSION_GEOLOCATION)

    @Test
    fun aLookupWhileTheResetRunsStillLeavesTheAnswerOut() = runBlocking {
        storage().saveTemporary(request(Permission.ContentGeoLocation()))
        gecko.decide(ORIGIN, WORK, PERMISSION_GEOLOCATION, VALUE_ALLOW)
        val waiting = CompletableDeferred<Unit>().also { gecko.holdNext = it }

        temporaries.reset()

        // A request on the new page while the reset waits for Gecko is not answered by the old Allow.
        assertNull(storage().findSitePermissionsBy(ORIGIN, private = false))
        waiting.complete(Unit)
        assertEquals(VALUE_PROMPT, gecko.valueOf(ORIGIN, WORK, PERMISSION_GEOLOCATION))
        assertFalse(temporaries.holds(locationKey))
    }

    @Test
    fun aResetThatFailsKeepsTheAnswerOutAndTheNextOneResetsIt() = runBlocking {
        storage().saveTemporary(request(Permission.ContentGeoLocation()))
        gecko.decide(ORIGIN, WORK, PERMISSION_GEOLOCATION, VALUE_ALLOW)
        gecko.failNext = true

        temporaries.reset()

        assertNull(storage().findSitePermissionsBy(ORIGIN, private = false))
        assertEquals(VALUE_ALLOW, gecko.valueOf(ORIGIN, WORK, PERMISSION_GEOLOCATION))

        temporaries.reset()

        assertEquals(VALUE_PROMPT, gecko.valueOf(ORIGIN, WORK, PERMISSION_GEOLOCATION))
        assertFalse(temporaries.holds(locationKey))
    }

    @Test
    fun aResetGeckoHasNotAppliedYetKeepsTheMark() = runBlocking {
        storage().saveTemporary(request(Permission.ContentGeoLocation()))
        gecko.decide(ORIGIN, WORK, PERMISSION_GEOLOCATION, VALUE_ALLOW)
        gecko.applyWrites = false

        temporaries.reset()

        assertTrue(temporaries.holds(locationKey))
        assertNull(storage().findSitePermissionsBy(ORIGIN, private = false))
    }

    /** Gecko stores a first location answer only once Android's own permission prompt is done. */
    @Test
    fun anAnswerGeckoStoresAfterTheResetIsStillLeftOutAndResetLater() = runBlocking {
        storage().saveTemporary(request(Permission.ContentGeoLocation()))
        temporaries.reset()

        gecko.decide(ORIGIN, WORK, PERMISSION_GEOLOCATION, VALUE_ALLOW)

        assertNull(storage().findSitePermissionsBy(ORIGIN, private = false))
        temporaries.reset()
        assertEquals(VALUE_PROMPT, gecko.valueOf(ORIGIN, WORK, PERMISSION_GEOLOCATION))
        assertFalse(temporaries.holds(locationKey))
    }

    /** The "ask" an earlier reset left is not this answer's reset. */
    @Test
    fun anAskOlderThanTheAnswerDoesNotConfirmItsReset() = runBlocking {
        gecko.decide(ORIGIN, WORK, PERMISSION_GEOLOCATION, VALUE_PROMPT)
        storage().saveTemporary(request(Permission.ContentGeoLocation()))
        temporaries.reset()

        gecko.decide(ORIGIN, WORK, PERMISSION_GEOLOCATION, VALUE_ALLOW)

        assertNull(storage().findSitePermissionsBy(ORIGIN, private = false))
        temporaries.reset()
        assertEquals(VALUE_PROMPT, gecko.valueOf(ORIGIN, WORK, PERMISSION_GEOLOCATION))
        assertFalse(temporaries.holds(locationKey))
    }

    /** Gecko stores the Deny at once, the Allow after it only once Android's own permission prompt is done. */
    @Test
    fun resettingAnEarlierAnswerDoesNotConfirmTheResetOfALaterOne() = runBlocking {
        val location = request(Permission.ContentGeoLocation())
        storage().saveTemporary(location)
        gecko.decide(ORIGIN, WORK, PERMISSION_GEOLOCATION, VALUE_DENY)
        storage().saveTemporary(location)
        temporaries.reset()
        assertEquals(VALUE_PROMPT, gecko.valueOf(ORIGIN, WORK, PERMISSION_GEOLOCATION))

        gecko.decide(ORIGIN, WORK, PERMISSION_GEOLOCATION, VALUE_ALLOW)

        assertNull(storage().findSitePermissionsBy(ORIGIN, private = false))
        temporaries.reset()
        assertEquals(VALUE_PROMPT, gecko.valueOf(ORIGIN, WORK, PERMISSION_GEOLOCATION))

        // Remembered later, it counts.
        storage().save(SitePermissions(ORIGIN, location = Status.ALLOWED, savedAt = 0L), location, private = false)
        gecko.decide(ORIGIN, WORK, PERMISSION_GEOLOCATION, VALUE_ALLOW)
        assertEquals(Status.ALLOWED, storage().findSitePermissionsBy(ORIGIN, private = false)?.location)
    }

    /** Quit must not hang on a Gecko that does not answer. */
    @Test
    fun theResetBeforeAShutdownGivesUpWhenGeckoDoesNotAnswer() = runBlocking {
        storage().saveTemporary(request(Permission.ContentGeoLocation()))
        gecko.decide(ORIGIN, WORK, PERMISSION_GEOLOCATION, VALUE_ALLOW)
        gecko.holdNext = CompletableDeferred()

        temporaries.resetBeforeShutdown(timeoutMillis = 1)

        assertTrue(temporaries.holds(locationKey))
    }

    /** AC saves a dismissed storage access request as a temporary answer; Gecko stores nothing for it. */
    @Test
    fun dismissingStorageAccessLeavesAnotherPairsGrantAlone() = runBlocking {
        val player = "https://player.example"
        gecko.decide(ORIGIN, WORK, PERMISSION_STORAGE_ACCESS, VALUE_ALLOW, thirdPartyOrigin = player)

        storage().saveTemporary(request(Permission.ContentCrossOriginStorageAccess()))
        temporaries.reset()

        assertEquals(VALUE_ALLOW, gecko.valueOf(ORIGIN, WORK, PERMISSION_STORAGE_ACCESS, thirdPartyOrigin = player))
    }

    @Test
    fun aNewerAnswerDuringTheResetIsNeitherOverwrittenNorUnmarked() = runBlocking {
        val location = request(Permission.ContentGeoLocation())
        storage().saveTemporary(location)
        gecko.decide(ORIGIN, WORK, PERMISSION_GEOLOCATION, VALUE_ALLOW)
        val waiting = CompletableDeferred<Unit>().also { gecko.holdNext = it }
        temporaries.reset()

        // Asked again on the new page and answered, again without "Remember".
        storage().saveTemporary(location)
        gecko.decide(ORIGIN, WORK, PERMISSION_GEOLOCATION, VALUE_DENY)
        waiting.complete(Unit)

        assertEquals(VALUE_DENY, gecko.valueOf(ORIGIN, WORK, PERMISSION_GEOLOCATION))
        assertTrue(temporaries.holds(locationKey))
        assertNull(storage().findSitePermissionsBy(ORIGIN, private = false))
    }

    @Test
    fun rememberingLaterKeepsTheAnswerThroughTheReset() = runBlocking {
        val location = request(Permission.ContentGeoLocation())
        storage().saveTemporary(location)
        gecko.decide(ORIGIN, WORK, PERMISSION_GEOLOCATION, VALUE_DENY)

        storage().save(SitePermissions(ORIGIN, location = Status.BLOCKED, savedAt = 0L), location, private = false)
        temporaries.reset()

        assertEquals(VALUE_DENY, gecko.valueOf(ORIGIN, WORK, PERMISSION_GEOLOCATION))
    }

    /** AC updates instead of saving when the context already decided something for the site. */
    @Test
    fun rememberingLaterKeepsTheAnswerThroughTheResetAlsoWhenUpdating() = runBlocking {
        storage().saveTemporary(request(Permission.ContentNotification()))
        gecko.decide(ORIGIN, WORK, PERMISSION_DESKTOP_NOTIFICATION, VALUE_ALLOW)

        storage().update(SitePermissions(ORIGIN, notification = Status.ALLOWED, savedAt = 0L), private = false)
        temporaries.reset()

        assertEquals(VALUE_ALLOW, gecko.valueOf(ORIGIN, WORK, PERMISSION_DESKTOP_NOTIFICATION))
    }

    /**
     * Gecko drops a context's answers when the app ends, however it ends, so
     * one to remember has to be stored. Location is why this does not wait for
     * Gecko's entry: the first Allow is there only after Android's own prompt.
     */
    @Test
    fun anAnswerToRememberIsKeptPastTheEndOfTheApp() = runBlocking {
        val location = request(Permission.ContentGeoLocation())

        storage().save(SitePermissions(ORIGIN, location = Status.ALLOWED, savedAt = 0L), location, private = false)

        assertEquals(listOf(Triple(WORK, PERMISSION_GEOLOCATION, VALUE_ALLOW)), gecko.remembered)
    }

    /** AC updates instead of saving when the context already decided something for the site. */
    @Test
    fun anAnswerToRememberIsKeptPastTheEndOfTheAppAlsoWhenUpdating() = runBlocking {
        storage().update(SitePermissions(ORIGIN, notification = Status.BLOCKED, savedAt = 0L), private = false)

        assertEquals(listOf(Triple(WORK, PERMISSION_DESKTOP_NOTIFICATION, VALUE_DENY)), gecko.remembered)
    }

    @Test
    fun anAnswerWithoutRememberIsNotKeptPastTheEndOfTheApp() {
        storage().saveTemporary(request(Permission.ContentGeoLocation()))

        assertEquals(emptyList(), gecko.remembered)
    }

    @Test
    fun clearingTheNormalTabsTemporaryAnswersAlsoResetsTheContexts() {
        val ac = mock(SitePermissionsStorage::class.java)
        storage().saveTemporary(request(Permission.ContentGeoLocation()))
        gecko.decide(ORIGIN, WORK, PERMISSION_GEOLOCATION, VALUE_ALLOW)

        TemporaryResettingSitePermissionsStorage(ac, temporaries).clearTemporaryPermissions()

        verify(ac).clearTemporaryPermissions()
        assertEquals(VALUE_PROMPT, gecko.valueOf(ORIGIN, WORK, PERMISSION_GEOLOCATION))
    }

    @Test
    fun cameraAndMicrophoneAreNotRememberedInAContext() {
        val inWork = createTab(url = "https://maps.example", contextId = WORK)
        val isolated = createTab(url = "https://maps.example", contextId = "iso1_abc")
        val normal = createTab(url = "https://maps.example")

        assertFalse(mayRemember(inWork, request(Permission.ContentVideoCamera())))
        assertFalse(mayRemember(isolated, request(Permission.ContentAudioMicrophone())))
        assertTrue(mayRemember(inWork, request(Permission.ContentGeoLocation())))
        assertTrue(mayRemember(normal, request(Permission.ContentVideoCamera())))
    }
}

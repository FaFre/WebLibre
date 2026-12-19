/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.notifications

import android.app.Notification
import android.content.Context
import android.graphics.Bitmap
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import java.util.concurrent.Executor
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.runBlocking
import mozilla.components.browser.icons.BrowserIcons
import mozilla.components.browser.icons.Icon
import mozilla.components.browser.icons.IconRequest
import mozilla.components.concept.engine.permission.SitePermissions
import mozilla.components.concept.engine.permission.SitePermissionsStorage
import mozilla.components.concept.engine.webnotifications.WebNotification
import mozilla.components.concept.engine.webnotifications.WebNotificationAction
import mozilla.components.support.base.android.NotificationsDelegate
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.ArgumentMatchers.any
import org.mockito.Mockito.mock
import org.mockito.Mockito.verifyNoInteractions
import org.mockito.Mockito.`when`
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.mozilla.geckoview.WebNotification as GeckoWebNotification

private const val PROFILE = "0199a0b1-1111-7111-8111-111111111111"
private const val ORIGIN = "https://example.org"

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class ProfileWebNotificationsTest {
    private val application: Context = RuntimeEnvironment.getApplication()
    private val notificationManager = NotificationManagerCompat.from(application)

    /** The background work of each show, run when the test says. */
    private val queued = ArrayDeque<Runnable>()
    private val sitePermissions = mock(SitePermissionsStorage::class.java)
    private val icons = mock(BrowserIcons::class.java)

    /** The (origin, context) pairs Gecko keeps a notification Allow for. */
    private val contextGrants = mutableSetOf<Pair<String, String>>()

    private fun delegateWith(storage: SitePermissionsStorage) = ProfileWebNotifications(
        context = application,
        profileId = PROFILE,
        browserIcons = icons,
        smallIcon = android.R.drawable.star_on,
        sitePermissionsStorage = storage,
        contextAllowsNotifications = { origin, contextId -> (origin to contextId) in contextGrants },
        notificationsDelegate = NotificationsDelegate(notificationManager),
        coroutineContext = Executor { queued.addLast(it) }.asCoroutineDispatcher(),
    )

    private val delegate = delegateWith(sitePermissions)

    @Before
    fun setUp() = GeckoPostings.resetForTest()

    @After
    fun tearDown() = GeckoPostings.resetForTest()

    private fun runQueued() {
        while (queued.isNotEmpty()) queued.removeFirst().run()
    }

    /** GeckoView builds these itself; a mock with its final fields set is enough to read them. */
    private fun geckoNotification(tag: String = "chat", contextId: String? = null): GeckoWebNotification {
        val notification = mock(GeckoWebNotification::class.java)
        listOf("tag" to tag, "origin" to ORIGIN, "sessionContextId" to contextId).forEach { (name, value) ->
            GeckoWebNotification::class.java.getDeclaredField(name).apply { isAccessible = true }
                .set(notification, value)
        }
        return notification
    }

    /** A notification of a web extension, which needs no site permission. */
    private fun notification(title: String, tag: String = "chat") = WebNotification(
        title = title,
        tag = tag,
        body = null,
        sourceUrl = null,
        iconUrl = null,
        direction = null,
        lang = null,
        requireInteraction = false,
        engineNotification = geckoNotification(tag),
        triggeredByWebExtension = true,
        privateBrowsing = false,
        actions = arrayOf(WebNotificationAction("reply", "Reply")),
    )

    private fun shownTitles() = notificationManager.activeNotifications
        .filter { it.tag == "chat" }
        .map { it.notification.extras.getCharSequence(NotificationCompat.EXTRA_TITLE).toString() }

    /**
     * The posting the shown notification's tap and buttons carry, one each,
     * as [NotificationActivity][eu.weblibre.flutter_mozilla_components.activities.NotificationActivity]
     * reads them, and the posting the notification itself is.
     */
    private fun tapPayload(): Pair<List<String?>, String?> {
        val notification = notificationManager.activeNotifications.single { it.tag == "chat" }.notification
        val intents = listOf(notification.contentIntent) + notification.actions.map { it.actionIntent }
        val carried = intents.map { WebNotificationClickIntents.parse(shadowOf(it).savedIntent)?.instance }
        return carried to notification.extras.getString(WebNotificationClickIntents.EXTRA_INSTANCE)
    }

    private fun Deferred<Boolean>.answer(): Boolean {
        assertTrue(isCompleted)
        return runBlocking { await() }
    }

    @Test
    fun `a posting is published and reported shown`() {
        val shown = delegate.onShowNotification(notification("first"))
        runQueued()

        assertEquals(listOf("first"), shownTitles())
        assertTrue(shown.answer())
    }

    // Android bundles an app's notifications that have no group of their own
    // (a web app's site controls, Tor's, a download's), and a tap on the
    // collapsed bundle only opens the app: the site's click never reaches
    // Gecko (D10). Up to Android 15 a group of its own with no summary keeps a
    // posting out of that bundle. From Android 16, with forced grouping on,
    // Android bundles such groups as well, so this checks what is posted, not
    // what Android shows.
    @Test
    fun `a posting has a group of its own, out of the bundle Android up to 15 makes of the app's ungrouped notifications`() {
        delegate.onShowNotification(notification("first"))
        delegate.onShowNotification(notification("second", tag = "news"))
        runQueued()

        val shown = notificationManager.activeNotifications.associate { it.tag to it.notification }
        val chat = assertNotNull(shown.getValue("chat").group)
        val news = assertNotNull(shown.getValue("news").group)
        assertNotEquals(chat, news)
        shown.values.forEach { assertEquals(0, it.flags and Notification.FLAG_GROUP_SUMMARY) }
    }

    @Test
    fun `a private tab's page gets no notification, whatever its permission`() {
        val page = notification("private").copy(
            sourceUrl = ORIGIN,
            triggeredByWebExtension = false,
            privateBrowsing = true,
        )

        val shown = delegate.onShowNotification(page)
        runQueued()

        assertEquals(false, shown.answer())
        assertEquals(emptyList<String>(), shownTitles())
        // Refused before any lookup: no stored or private grant changes it.
        verifyNoInteractions(sitePermissions)
    }

    /** A page's notification, from a normal tab or from the context named. */
    private fun page(contextId: String?) = notification("first").copy(
        sourceUrl = ORIGIN,
        triggeredByWebExtension = false,
        engineNotification = geckoNotification(contextId = contextId),
    )

    @Test
    fun `a grant given in a container lets its page notify`() {
        contextGrants += "$ORIGIN:443" to "container-work"

        val shown = delegate.onShowNotification(page(contextId = "container-work"))
        runQueued()

        assertEquals(true, shown.answer())
        assertEquals(listOf("first"), shownTitles())
    }

    @Test
    fun `a normal tab's grant does not let a container's page notify`() {
        // AC's storage, which holds the normal tabs' Allow for the site.
        val normalTabsAllow = object : SitePermissionsStorage by sitePermissions {
            override suspend fun findSitePermissionsBy(
                origin: String,
                includeTemporary: Boolean,
                private: Boolean,
            ) = SitePermissions(origin = origin, notification = SitePermissions.Status.ALLOWED, savedAt = 1L)
        }
        // Allowed in another container, not in this one.
        contextGrants += "$ORIGIN:443" to "container-personal"

        val shown = delegateWith(normalTabsAllow).onShowNotification(page(contextId = "container-work"))
        runQueued()

        assertEquals(false, shown.answer())
        assertEquals(emptyList<String>(), shownTitles())
    }

    @Test
    fun `a normal tab's page still goes by the normal tabs' grant`() {
        val normalTabsAllow = object : SitePermissionsStorage by sitePermissions {
            override suspend fun findSitePermissionsBy(
                origin: String,
                includeTemporary: Boolean,
                private: Boolean,
            ) = SitePermissions(origin = origin, notification = SitePermissions.Status.ALLOWED, savedAt = 1L)
        }

        val shown = delegateWith(normalTabsAllow).onShowNotification(page(contextId = null))
        runQueued()

        assertEquals(true, shown.answer())
    }

    // The icon is requested without the tab's context, so a container's site
    // would see the address of the general route.
    @Test
    fun `a container's notification is shown without requesting its icon`() {
        val icon = Icon(Bitmap.createBitmap(32, 32, Bitmap.Config.ARGB_8888), source = Icon.Source.DOWNLOAD)
        `when`(icons.loadIcon(anyRequest())).thenReturn(CompletableDeferred(icon))
        fun withIcon(contextId: String?) = notification("first").copy(
            sourceUrl = ORIGIN,
            iconUrl = "$ORIGIN/icon.png",
            engineNotification = geckoNotification(contextId = contextId),
        )

        for (contextId in listOf("container-work", "iso1_abc")) {
            delegate.onShowNotification(withIcon(contextId))
            runQueued()

            assertEquals(listOf("first"), shownTitles())
            assertNull(notificationManager.activeNotifications.single().notification.getLargeIcon())
            verifyNoInteractions(icons)
        }

        // A normal tab's site still gets its icon.
        delegate.onShowNotification(withIcon(contextId = null))
        runQueued()

        assertNotNull(notificationManager.activeNotifications.single().notification.getLargeIcon())
    }

    /** Mockito's matcher returns null, which Kotlin refuses for this parameter. */
    private fun anyRequest(): IconRequest = any(IconRequest::class.java) ?: IconRequest(ORIGIN)

    @Test
    fun `a replacement's tap carries the replacement`() {
        delegate.onShowNotification(notification("first"))
        runQueued()
        delegate.onShowNotification(notification("second"))
        runQueued()

        val (carried, shown) = tapPayload()
        assertEquals(listOf("second"), shownTitles())
        assertEquals(listOf(shown, shown), carried)
        assertEquals(true, GeckoPostings.holds("chat", shown!!))
    }

    @Test
    fun `a posting built after its replacement is not published over it`() {
        // Gecko gives both before either is built, and the earlier one's
        // build (a slow icon, say) finishes last.
        val first = delegate.onShowNotification(notification("first"))
        val second = delegate.onShowNotification(notification("second"))
        queued.removeLast().run()
        assertEquals(listOf("second"), shownTitles())
        val (carried, shown) = tapPayload()
        runQueued()

        assertEquals(listOf("second"), shownTitles())
        // The earlier build, discarded, did not change what the replacement's
        // tap and button carry: the posting that shows, which the delivery
        // takes as current.
        assertEquals(carried, tapPayload().first)
        assertEquals(listOf(shown, shown), carried)
        assertEquals(true, GeckoPostings.holds("chat", shown!!))
        // Reported shown, not dismissed: a dismissal by tag would close the replacement.
        assertTrue(first.answer())
        assertTrue(second.answer())
    }

    @Test
    fun `a closed posting is not brought back by its late build`() {
        val shown = delegate.onShowNotification(notification("first"))
        delegate.onCloseNotification(notification("first"))
        runQueued()

        assertEquals(emptyList<String>(), shownTitles())
        assertTrue(shown.answer())
    }

    @Test
    fun `the posting shown is the one the delivery takes as current`() {
        delegate.onShowNotification(notification("first"))
        runQueued()

        val instance = ProfileWebNotifications.shown(notificationManager, "chat")?.instance
        assertEquals(true, GeckoPostings.holds("chat", instance!!))
    }

    @Test
    fun `a replacement that cannot be built takes the posting it replaced with it`() {
        delegate.onShowNotification(notification("first"))
        runQueued()

        // Its icon cannot be loaded (the mocked icon loader has no answer):
        // building it throws.
        val broken = notification("second").copy(sourceUrl = ORIGIN, iconUrl = "$ORIGIN/icon.png")
        val shown = delegate.onShowNotification(broken)
        runQueued()

        // Gecko holds the replacement only, which shows nowhere: the earlier
        // posting would be a tap target for nothing.
        assertEquals(false, shown.answer())
        assertEquals(emptyList<String>(), shownTitles())
        assertNull(GeckoPostings.holds("chat", "anything"))
    }
}

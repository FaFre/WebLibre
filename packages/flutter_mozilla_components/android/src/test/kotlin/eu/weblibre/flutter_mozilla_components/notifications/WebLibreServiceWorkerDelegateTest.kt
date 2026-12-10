/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.notifications

import android.os.Parcelable
import eu.weblibre.flutter_mozilla_components.api.GeckoIsolationHoldsApiImpl
import eu.weblibre.flutter_mozilla_components.api.GeckoPushApiImpl
import eu.weblibre.flutter_mozilla_components.feature.RoutingResolution
import eu.weblibre.flutter_mozilla_components.notifications.PendingNotificationClicks.Approval
import eu.weblibre.flutter_mozilla_components.notifications.PendingNotificationClicks.WindowContext
import eu.weblibre.flutter_mozilla_components.pigeons.IsolationHold
import eu.weblibre.flutter_mozilla_components.pigeons.FlutterError
import eu.weblibre.flutter_mozilla_components.pigeons.IsolationHoldLifetime
import eu.weblibre.flutter_mozilla_components.pigeons.NotificationWindowFiling
import eu.weblibre.flutter_mozilla_components.startup.AppHalfEpoch
import eu.weblibre.flutter_mozilla_components.startup.LaunchRouting
import eu.weblibre.flutter_mozilla_components.tabs.IsolationHoldRegistry
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertSame
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.json.JSONArray
import org.json.JSONObject
import org.junit.runner.RunWith
import org.mockito.Mockito.mock
import org.mozilla.geckoview.GeckoSession
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

private const val PROFILE = "0199a0b1-1111-7111-8111-111111111111"

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class WebLibreServiceWorkerDelegateTest {
    private val session = mock(GeckoSession::class.java)
    private val opened = mutableListOf<WindowContext>()

    /** The window tabs marked out of history. */
    private val excluded = mutableListOf<String>()

    /** The containers excluded from history now. */
    private val excludedContainers = mutableSetOf<String>()

    /** What happened to each window's tab, in order: recorded, excluded, marked, added. */
    private val steps = mutableListOf<String>()

    /** The decision each window's tab carries to its added event. */
    private val filings = mutableMapOf<String, NotificationWindowFiling>()

    /** The routing installed in this process, as the extension holds it: every storage direct. */
    /** Direct for every context, the isolated ones the taps here run in decided. */
    private var installed = JSONObject(
        """{"relations": {"general": []}, "knownIsolationContexts": ["iso1_a", "iso1_b", "iso1_open"]}""",
    )

    /** Storages a freeze restricts. */
    private val frozen = mutableSetOf<String?>()

    /** The storages Gecko is still deleting the data of. */
    private val clearing = mutableSetOf<String?>()

    /** [installedRouteOf], reading [installed]. */
    private fun routeOf(window: WindowContext) =
        RoutingResolution.usableRoute(installed, LaunchRouting.contextIdFor(window.contextId, window.private))

    private val delegate = WebLibreServiceWorkerDelegate(
        isRestricted = { it in frozen },
        installedRoute = ::routeOf,
        isHeld = { IsolationHoldRegistry.isHeld(PROFILE, it) },
        recordWindow = { holdId, tabId ->
            steps += "record $tabId"
            IsolationHoldRegistry.recordTab(PROFILE, holdId, tabId)
        },
        isContainerExcluded = { it in excludedContainers },
        excludeFromHistory = {
            steps += "exclude $it"
            excluded += it
        },
        markWindow = { tabId, filing ->
            steps += "mark $tabId"
            filings[tabId] = filing
        },
        isClearing = { it in clearing },
    ) { window ->
        opened += window
        val tabId = "window-${opened.size}"
        WebLibreServiceWorkerDelegate.CreatedWindow(session, tabId) { steps += "add $tabId" }
    }

    /** The app half's epoch in the registry, as Dart binds it. */
    private var epoch = 0L

    private val api = GeckoIsolationHoldsApiImpl(webAppContextIds = { emptySet() }, committedProfileId = { PROFILE })

    @Before
    fun setUp() {
        PendingNotificationClicks.resetForTest()
        epoch = AppHalfEpoch.begin()
        IsolationHoldRegistry.bind(PROFILE, epoch)
    }

    @After
    fun tearDown() {
        PendingNotificationClicks.resetForTest()
        IsolationHoldRegistry.reset()
    }

    /**
     * A click delivered on the route [installed] gives its storage, with the
     * hold [holdId] Dart took for its window, as `NotificationClickDelivery.deliver`
     * records it.
     */
    private fun deliveredClick(
        contextId: String?,
        private: Boolean = false,
        holdId: String? = null,
        excludeFromHistory: Boolean = false,
        ownerContainerId: String? = null,
    ) {
        val click = PendingNotificationClicks.Click(
            id = PendingNotificationClicks.newId(),
            profileId = PROFILE,
            tag = "chat",
            instance = "posting-1",
            contextId = contextId,
            private = private,
            action = null,
            engineNotification = mock(Parcelable::class.java),
        )
        PendingNotificationClicks.markDelivered(
            click,
            Approval(requireNotNull(routeOf(click.window)), holdId, excludeFromHistory, ownerContainerId),
        )
    }

    private fun open(contextId: String?, private: Boolean = false) =
        delegate.onOpenWindow("https://example.org/inbox", contextId, private).poll(1000)

    /** Holds [contextId] in [containerId] under [holdId], as Dart does for an open or a click. */
    private fun hold(holdId: String, contextId: String = "iso1_open", containerId: String = "work") {
        IsolationHoldRegistry.hold(
            PROFILE,
            epoch,
            listOf(
                IsolationHold(
                    holdId = holdId,
                    contextId = contextId,
                    containerId = containerId,
                    lifetime = IsolationHoldLifetime.OPEN,
                ),
            ),
        )
    }

    private fun release(holdId: String) = IsolationHoldRegistry.release(PROFILE, epoch, listOf(holdId))

    /** The tab native recorded on [holdId]. */
    private fun tabOf(holdId: String) =
        IsolationHoldRegistry.read(PROFILE).holds.single { it.holdId == holdId }.tabId

    @Test
    fun `a window nobody's click asked for is refused`() {
        assertNull(open("gvctx.work"))
        assertEquals(emptyList<WindowContext>(), opened)
    }

    @Test
    fun `the window opens in the storage Gecko says the worker runs in`() {
        deliveredClick("gvctx.work")

        assertSame(session, open("gvctx.work"))
        assertEquals(listOf(WindowContext("gvctx.work", private = false)), opened)
    }

    @Test
    fun `the window of a container kept out of history is marked before it is returned`() {
        deliveredClick("iso1_a", excludeFromHistory = true)
        deliveredClick("iso1_b")

        assertSame(session, open("iso1_a"))
        assertSame(session, open("iso1_b"))
        assertEquals(listOf("window-1"), excluded)
    }

    @Test
    fun `a window is marked when its container was excluded after its click was delivered`() {
        deliveredClick("iso1_a", ownerContainerId = "work")
        deliveredClick("iso1_b", ownerContainerId = "home")
        excludedContainers += "work"

        assertSame(session, open("iso1_a"))
        assertSame(session, open("iso1_b"))
        assertEquals(listOf("window-1"), excluded)
    }

    @Test
    fun `a window's tab is recorded on its hold, kept out of history and given its click's decision before it is added`() {
        hold("open:click")
        deliveredClick("iso1_open", holdId = "open:click", excludeFromHistory = true, ownerContainerId = "work")

        assertSame(session, open("iso1_open"))

        // Adding it runs the middleware chain on the spot, its added event
        // included, which has to find all three.
        assertEquals(listOf("record window-1", "exclude window-1", "mark window-1", "add window-1"), steps)
        assertEquals(NotificationWindowFiling(ownerContainerId = "work", holdId = "open:click"), filings["window-1"])
        assertEquals("window-1", tabOf("open:click"))
    }

    @Test
    fun `a window whose click named no container carries that, and no hold`() {
        deliveredClick("iso1_a")

        assertSame(session, open("iso1_a"))

        assertEquals(listOf("mark window-1", "add window-1"), steps)
        assertEquals(NotificationWindowFiling(ownerContainerId = null, holdId = null), filings["window-1"])
    }

    @Test
    fun `a container's window carries the container its click was delivered for`() {
        deliveredClick("gvctx.work", ownerContainerId = "work")

        assertSame(session, open("gvctx.work"))

        assertEquals(NotificationWindowFiling(ownerContainerId = "work", holdId = null), filings["window-1"])
    }

    @Test
    fun `a window whose tab cannot be added takes its mark back`() {
        val forgotten = mutableListOf<String>()
        val failing = WebLibreServiceWorkerDelegate(
            isRestricted = { false },
            installedRoute = ::routeOf,
            isHeld = { true },
            recordWindow = { _, _ -> },
            isContainerExcluded = { false },
            excludeFromHistory = {},
            markWindow = { tabId, filing -> filings[tabId] = filing },
            forgetWindow = { forgotten += it },
            isClearing = { false },
        ) { WebLibreServiceWorkerDelegate.CreatedWindow(session, "window-x") { error("store gone") } }
        deliveredClick("gvctx.work", ownerContainerId = "work")

        assertFailsWith<IllegalStateException> {
            failing.onOpenWindow("https://example.org/inbox", "gvctx.work", false)
        }
        assertEquals(listOf("window-x"), forgotten)
    }

    @Test
    fun `a refused window creates, marks and adds nothing`() {
        assertNull(open("gvctx.work"))

        assertEquals(emptyList<String>(), steps)
        assertEquals(emptyMap<String, NotificationWindowFiling>(), filings)
    }

    @Test
    fun `a window without its storage is refused, also with a click delivered`() {
        deliveredClick("gvctx.work")

        assertNull(delegate.onOpenWindow("https://example.org/inbox").poll(1000))
        assertEquals(emptyList<WindowContext>(), opened)
    }

    @Test
    fun `a click of another storage does not explain a window`() {
        deliveredClick("gvctx.work")

        assertNull(open(null))
        assertNull(open("gvctx.work", private = true))
        assertEquals(emptyList<WindowContext>(), opened)
    }

    @Test
    fun `a click whose handler opened no window does not hold another storage back`() {
        // "Mark as read" in work, then a tap in the default storage.
        deliveredClick("gvctx.work")
        deliveredClick(null)

        assertSame(session, open(null))
        assertEquals(listOf(WindowContext(null, private = false)), opened)
    }

    @Test
    fun `the window of a worker in private browsing is private`() {
        deliveredClick("gvctx.work", private = true)

        assertSame(session, open("gvctx.work", private = true))
        assertEquals(listOf(WindowContext("gvctx.work", private = true)), opened)
    }

    /** An isolated storage on its own proxy, the general route direct. */
    private val onItsProxy = """
        {
          "relations": {"iso1_open": ["proxy-1"], "general": []},
          "proxies": [{"id": "proxy-1"}, {"id": "proxy-2"}],
          "knownIsolationContexts": ["iso1_open"]
        }
    """.trimIndent()

    @Test
    fun `a click delivered on its storage's proxy gets no window once that relation is gone, though the general route carries traffic`() {
        // The relation went with the hold of the tab that closed. The general
        // route is direct, then through another live proxy: either way a
        // route the click was never checked against.
        for (general in listOf("[]", """["proxy-2"]""")) {
            installed = JSONObject(onItsProxy)
            deliveredClick("iso1_open")
            installed = JSONObject(onItsProxy).apply {
                put("relations", JSONObject("""{"general": $general}"""))
            }

            assertNull(open("iso1_open"))
        }
        assertEquals(emptyList<WindowContext>(), opened)
    }

    @Test
    fun `a click delivered on its storage's proxy gets no window once the routing no longer knows the storage`() {
        installed = JSONObject(onItsProxy)
        deliveredClick("iso1_open")
        installed = JSONObject(onItsProxy).apply {
            put("relations", JSONObject("""{"general": []}"""))
            put("knownIsolationContexts", JSONArray())
        }

        assertNull(open("iso1_open"))
        assertEquals(emptyList<WindowContext>(), opened)
    }

    @Test
    fun `a routing change elsewhere leaves a delivered click its window`() {
        installed = JSONObject(onItsProxy)
        deliveredClick("iso1_open")
        installed = JSONObject(onItsProxy).apply {
            getJSONObject("relations").put("iso1_other", JSONArray(listOf("proxy-2")))
            put("knownIsolationContexts", JSONArray(listOf("iso1_open", "iso1_other")))
        }

        assertSame(session, open("iso1_open"))
        assertEquals(listOf(WindowContext("iso1_open", private = false)), opened)
    }

    @Test
    fun `a click whose storage was frozen since gets no window`() {
        deliveredClick("gvctx.work")
        frozen += "gvctx.work"

        assertNull(open("gvctx.work"))
        assertEquals(emptyList<WindowContext>(), opened)
    }

    @Test
    fun `a click whose storage a clear started on since gets no window while the clear runs`() {
        deliveredClick("gvctx.work")
        clearing += "gvctx.work"

        assertNull(open("gvctx.work"))
        assertEquals(emptyList<WindowContext>(), opened)

        // Once Gecko answered the clear, the click opens its window.
        clearing -= "gvctx.work"
        assertNotNull(open("gvctx.work"))
        assertEquals(1, opened.size)
    }

    /** A container's isolated storage that bypasses the global proxy, with the general route direct too. */
    private val directContainer = """
        {
          "relations": {"iso1_open": [], "general": []},
          "directScopes": {"iso1_open": "work"},
          "knownIsolationContexts": ["iso1_open"]
        }
    """.trimIndent()

    @Test
    fun `a click's window keeps its own hold when the hold of a tab that closed ends after Dart's last look`() {
        // The storage's tab closed. Dart has made its last read of the
        // storage's tabs, found none, and is retiring that tab's hold. The
        // click came with a hold of its own, which no hand-over of another
        // hold ends. The worker asks before the retired hold's release
        // lands, or after it: either way the window opens, under the click's
        // hold.
        for (releasedFirst in listOf(false, true)) {
            tearDown()
            setUp()
            opened.clear()
            installed = JSONObject(onItsProxy)
            hold("open:closed-tab")
            hold("open:click")
            deliveredClick("iso1_open", holdId = "open:click")

            if (releasedFirst) release("open:closed-tab")
            assertSame(session, open("iso1_open"))
            if (!releasedFirst) release("open:closed-tab")

            // Its tab is recorded on the click's hold as it is added: that
            // hold stands for the window until its row carries the storage.
            assertEquals("window-1", tabOf("open:click"))
            assertEquals(listOf(WindowContext("iso1_open", private = false)), opened)
        }
    }

    @Test
    fun `a click whose hold has ended gets no window, though the installed routing still gives the route`() {
        // The ordering the hold exists for: the hold ended after the final
        // read, and the next snapshot has not dropped the route yet. The
        // window would start on a route nothing keeps.
        installed = JSONObject(onItsProxy)
        hold("open:click")
        deliveredClick("iso1_open", holdId = "open:click")
        release("open:click")

        assertNull(open("iso1_open"))
        assertEquals(emptyList<WindowContext>(), opened)
    }

    @Test
    fun `a direct container's click gets no window once its hold is gone, though the general route is direct too`() {
        // Approved in a container that bypasses the global proxy and has an
        // app-link override: both routes are direct, so the proxy ids are the
        // same, and only the hold says the storage is still the container's,
        // its override and strict rules with it.
        installed = JSONObject(directContainer)
        hold("open:click")
        deliveredClick("iso1_open", holdId = "open:click")
        release("open:click")
        installed = JSONObject("""{"relations": {"general": []}, "knownIsolationContexts": ["iso1_open"]}""")

        assertEquals(emptyList<String>(), routeOf(WindowContext("iso1_open", private = false)))
        assertNull(open("iso1_open"))
        assertEquals(emptyList<WindowContext>(), opened)
    }

    @Test
    fun `a direct container's click opens its window while its hold keeps the container`() {
        installed = JSONObject(directContainer)
        hold("open:click")
        deliveredClick("iso1_open", holdId = "open:click")

        assertSame(session, open("iso1_open"))
        assertEquals("window-1", tabOf("open:click"))
    }

    @Test
    fun `of two clicks of one storage either side of a route change, a window opens only on the one whose route it has`() {
        // The first click was approved on the storage's proxy, the second
        // after the storage moved to another one. Gecko does not say whose
        // handler asks, and they can ask in either order.
        installed = JSONObject(onItsProxy)
        hold("open:first")
        deliveredClick("iso1_open", holdId = "open:first")
        installed = JSONObject(onItsProxy).apply {
            put("relations", JSONObject("""{"iso1_open": ["proxy-2"], "general": []}"""))
        }
        hold("open:second")
        deliveredClick("iso1_open", holdId = "open:second")

        // Whoever asks first gets the window on the route the storage has,
        // under the second click's hold; the first click's approval no longer
        // holds, so a second window is refused.
        assertSame(session, open("iso1_open"))
        assertNull(open("iso1_open"))
        assertEquals("window-1", tabOf("open:second"))
        assertNull(tabOf("open:first"))
    }

    @Test
    fun `a click delivered with a hold gets no window once another app half has bound the registry`() {
        // A later Dart run ends the earlier run's holds by what it read when
        // it bound the registry: a window recorded on one after that would go
        // with it.
        installed = JSONObject(onItsProxy)
        hold("open:click")
        deliveredClick("iso1_open", holdId = "open:click")

        api.bindIsolationHolds(AppHalfEpoch.begin())

        assertNull(open("iso1_open"))
    }

    @Test
    fun `a click the replaced app half delivers after its replacement began gets no window once that one binds`() {
        installed = JSONObject(onItsProxy)
        hold("open:click")

        val replacement = AppHalfEpoch.begin()
        // The replaced half's delivery, under way as the replacement began.
        deliveredClick("iso1_open", holdId = "open:click")
        api.bindIsolationHolds(replacement)

        assertNull(open("iso1_open"))
    }

    @Test
    fun `a window a click opened stays on its hold when another app half binds the registry`() {
        installed = JSONObject(onItsProxy)
        hold("open:click")
        deliveredClick("iso1_open", holdId = "open:click")
        assertSame(session, open("iso1_open"))

        val bound = api.bindIsolationHolds(AppHalfEpoch.begin())

        assertEquals(listOf("open:click" to "window-1"), bound.holds.map { it.holdId to it.tabId })
    }

    @Test
    fun `a bind again by the same app half leaves its clicks their windows`() {
        // A rebuild or a retry: the clicks are this half's own.
        installed = JSONObject(onItsProxy)
        hold("open:click")
        deliveredClick("iso1_open", holdId = "open:click")

        api.bindIsolationHolds(epoch)

        assertSame(session, open("iso1_open"))
    }

    @Test
    fun `a bind that is refused leaves every click its window`() {
        installed = JSONObject(onItsProxy)
        hold("open:click")
        deliveredClick("iso1_open", holdId = "open:click")

        val newer = AppHalfEpoch.begin()
        // A half replaced before it bound, and a process with no profile.
        assertFailsWith<FlutterError> { api.bindIsolationHolds(epoch) }
        assertFailsWith<FlutterError> {
            GeckoIsolationHoldsApiImpl(webAppContextIds = { emptySet() }, committedProfileId = { null }).bindIsolationHolds(newer)
        }

        assertSame(session, open("iso1_open"))
    }

    @Test
    fun `a freeze or deletion that ends its container's click windows refuses those not opened, and keeps the hold of one that was`() {
        installed = JSONObject(onItsProxy)
        hold("open:opened")
        deliveredClick("iso1_open", holdId = "open:opened")
        assertSame(session, open("iso1_open"))
        hold("open:waiting")
        deliveredClick("iso1_open", holdId = "open:waiting")

        // What a freeze or deletion of the container asks before it reads
        // what runs there.
        val after = GeckoIsolationHoldsApiImpl(webAppContextIds = { emptySet() }, committedProfileId = { PROFILE })
            .releaseIsolationHoldsWithoutTab(epoch, listOf("open:opened", "open:waiting"))

        assertEquals(listOf("open:opened" to "window-1"), after.holds.map { it.holdId to it.tabId })
        assertNull(open("iso1_open"))
        assertEquals(1, opened.size)
    }

    @Test
    fun `a click in a container's own storage gets no window once the container's deletion ended its windows`() {
        // Deleted with its site data kept, the storage goes the general way,
        // which may carry the same proxy ids; it has no hold to refuse it.
        deliveredClick("gvctx.work")

        GeckoPushApiImpl(RuntimeEnvironment.getApplication()).endNotificationWindows(listOf("gvctx.work"))

        assertNull(open("gvctx.work"))
        assertEquals(emptyList<WindowContext>(), opened)
    }

    @Test
    fun `another app half binding the registry leaves a click without a hold its window`() {
        deliveredClick("gvctx.work")

        api.bindIsolationHolds(AppHalfEpoch.begin())

        assertSame(session, open("gvctx.work"))
    }
}

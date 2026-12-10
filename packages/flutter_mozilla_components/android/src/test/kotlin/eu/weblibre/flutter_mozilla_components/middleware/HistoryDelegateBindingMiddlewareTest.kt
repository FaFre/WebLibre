/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/. */

package eu.weblibre.flutter_mozilla_components.middleware

import eu.weblibre.flutter_mozilla_components.history.HistoryExclusions
import eu.weblibre.flutter_mozilla_components.pigeons.HistoryExclusionReadOrder
import eu.weblibre.flutter_mozilla_components.startup.AppHalfEpoch
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import mozilla.components.browser.state.action.BrowserAction
import mozilla.components.browser.state.action.CustomTabListAction
import mozilla.components.browser.state.action.EngineAction
import mozilla.components.browser.state.action.TabListAction
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.state.createCustomTab
import mozilla.components.browser.state.state.createTab
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.concept.engine.DefaultSettings
import mozilla.components.concept.engine.EngineSession
import mozilla.components.concept.engine.history.HistoryTrackingDelegate
import mozilla.components.concept.storage.PageVisit
import mozilla.components.lib.state.Middleware
import org.mockito.Mockito.`when`
import org.mockito.Mockito.mock

/**
 * A Custom Tab opened for a container excluded from history is marked before
 * it is added (`openInCustomTab`). No snapshot ever lists a Custom Tab, so
 * the mark has to go when the tab does.
 */
class HistoryDelegateBindingMiddlewareTest {
    private val store = BrowserStore(
        middleware = listOf(
            HistoryDelegateBindingMiddleware(mock(HistoryTrackingDelegate::class.java)),
        ),
    )

    @AfterTest
    fun forgetMarks() {
        HistoryExclusions.forgetAll()
        exclude(containerIds = emptyList())
    }

    /**
     * The Dart app half this test runs as, named before its first read.
     * [AppHalfEpoch] lives as long as the process, so each test starts as a
     * half newer than every earlier one.
     */
    private var epoch = AppHalfEpoch.begin()

    /** Generations as Dart hands them out, one per read. */
    private var lastGeneration = 0L

    private fun nextOrder() = HistoryExclusionReadOrder(epoch, ++lastGeneration)

    /** A hot restart or a new engine: a new app half counts from the start. */
    private fun replaceAppHalf() {
        epoch = AppHalfEpoch.begin()
        lastGeneration = 0L
    }

    /** A snapshot from Dart with no tabs, excluding [containerIds]. */
    private fun exclude(
        containerIds: List<String>,
        order: HistoryExclusionReadOrder = nextOrder(),
    ) = HistoryExclusions.update(
        context = null,
        excludedTabIds = emptyList(),
        knownTabIds = emptyList(),
        excludedContextIds = emptyList(),
        excludedContainerIds = containerIds,
        order = order,
    )

    private fun addCustomTab(id: String = "ct") = store.dispatch(
        CustomTabListAction.AddCustomTabAction(createCustomTab("https://a.example", id = id)),
    )

    @Test
    fun `a Custom Tab follows its container in and out of history while it is open`() {
        HistoryExclusions.registerCustomTab(
            "ct",
            containerIds = listOf("work"),
            excludedNow = false,
            order = nextOrder(),
        )
        store.dispatch(
            CustomTabListAction.AddCustomTabAction(createCustomTab("https://a.example", id = "ct")),
        )
        assertFalse(HistoryExclusions.isExcluded("ct", contextId = null))

        // "Exclude from History" turned on in the browser, the tab still open.
        exclude(containerIds = listOf("work"))
        assertTrue(HistoryExclusions.isExcluded("ct", contextId = null))

        exclude(containerIds = emptyList())
        assertFalse(HistoryExclusions.isExcluded("ct", contextId = null))

        // Excluded again, then closed: nothing of it is left behind.
        exclude(containerIds = listOf("work"))
        store.dispatch(CustomTabListAction.RemoveCustomTabAction("ct"))
        assertFalse(HistoryExclusions.isExcluded("ct", contextId = null))
        assertFalse(HistoryExclusions.anyExclusionActive)
    }

    @Test
    fun `an excluded Custom Tab stays excluded until it is removed`() {
        HistoryExclusions.markProvisional("ct")
        store.dispatch(
            CustomTabListAction.AddCustomTabAction(createCustomTab("https://a.example", id = "ct")),
        )

        assertTrue(HistoryExclusions.isExcluded("ct", contextId = null))

        store.dispatch(CustomTabListAction.RemoveCustomTabAction("ct"))

        assertFalse(HistoryExclusions.isExcluded("ct", contextId = null))
        assertFalse(HistoryExclusions.anyExclusionActive)
    }

    @Test
    fun `a Custom Tab opened while its container is excluded records again once it is not`() {
        HistoryExclusions.registerCustomTab(
            "ct",
            containerIds = listOf("work"),
            excludedNow = true,
            order = nextOrder(),
        )
        store.dispatch(
            CustomTabListAction.AddCustomTabAction(createCustomTab("https://a.example", id = "ct")),
        )
        // Before any snapshot: the exclusion read as it opened holds.
        assertTrue(HistoryExclusions.isExcluded("ct", contextId = null))

        exclude(containerIds = listOf("work"))
        assertTrue(HistoryExclusions.isExcluded("ct", contextId = null))

        // "Exclude from History" turned off in the browser, the tab still open.
        exclude(containerIds = emptyList())
        assertFalse(HistoryExclusions.isExcluded("ct", contextId = null))
        assertFalse(HistoryExclusions.anyExclusionActive)

        exclude(containerIds = listOf("work"))
        assertTrue(HistoryExclusions.isExcluded("ct", contextId = null))
    }

    @Test
    fun `a snapshot read before the Custom Tab opened does not lift its exclusion`() {
        // Read before "Exclude from History" was turned on, sent before the tab
        // opened, and arriving after it.
        val stale = nextOrder()
        HistoryExclusions.registerCustomTab(
            "ct",
            containerIds = listOf("work"),
            excludedNow = true,
            order = nextOrder(),
        )
        store.dispatch(
            CustomTabListAction.AddCustomTabAction(createCustomTab("https://a.example", id = "ct")),
        )

        exclude(containerIds = emptyList(), order = stale)
        assertTrue(HistoryExclusions.isExcluded("ct", contextId = null))

        // The snapshot read after the change takes over, and so do later ones.
        exclude(containerIds = listOf("work"))
        assertTrue(HistoryExclusions.isExcluded("ct", contextId = null))
        exclude(containerIds = emptyList())
        assertFalse(HistoryExclusions.isExcluded("ct", contextId = null))
    }

    @Test
    fun `a Custom Tab stays out of history while either of its containers is excluded`() {
        // Opened in the site's container from the excluded one being browsed.
        HistoryExclusions.registerCustomTab(
            "ct",
            containerIds = listOf("site", "browsing"),
            excludedNow = true,
            order = nextOrder(),
        )
        store.dispatch(
            CustomTabListAction.AddCustomTabAction(createCustomTab("https://a.example", id = "ct")),
        )

        exclude(containerIds = listOf("browsing"))
        assertTrue(HistoryExclusions.isExcluded("ct", contextId = null))
        exclude(containerIds = listOf("site"))
        assertTrue(HistoryExclusions.isExcluded("ct", contextId = null))
        exclude(containerIds = emptyList())
        assertFalse(HistoryExclusions.isExcluded("ct", contextId = null))
    }

    @Test
    fun `an excluded Custom Tab for no container stays excluded whatever the snapshots say`() {
        HistoryExclusions.registerCustomTab(
            "ct",
            containerIds = emptyList(),
            excludedNow = true,
            order = null,
        )
        store.dispatch(
            CustomTabListAction.AddCustomTabAction(createCustomTab("https://a.example", id = "ct")),
        )

        exclude(containerIds = emptyList())

        assertTrue(HistoryExclusions.isExcluded("ct", contextId = null))
    }

    @Test
    fun `removing every tab leaves an open Custom Tab excluded`() {
        HistoryExclusions.markProvisional("ct")
        HistoryExclusions.markProvisional("popup")
        store.dispatch(
            CustomTabListAction.AddCustomTabAction(createCustomTab("https://a.example", id = "ct")),
        )
        store.dispatch(TabListAction.AddTabAction(createTab("https://b.example", id = "popup")))

        // Delete Browsing Data → Open Tabs, with no tab locked.
        store.dispatch(TabListAction.RemoveAllTabsAction(recoverable = false))

        assertTrue(store.state.customTabs.any { it.id == "ct" })
        assertTrue(HistoryExclusions.isExcluded("ct", contextId = null))
        assertFalse(HistoryExclusions.isExcluded("popup", contextId = null))
    }

    @Test
    fun `removing every Custom Tab forgets only their marks`() {
        HistoryExclusions.markProvisional("ct1")
        HistoryExclusions.markProvisional("ct2")
        // A popup from an excluded page, not in WebLibre's rows yet.
        HistoryExclusions.markProvisional("popup")
        store.dispatch(
            CustomTabListAction.AddCustomTabAction(createCustomTab("https://a.example", id = "ct1")),
        )
        store.dispatch(
            CustomTabListAction.AddCustomTabAction(createCustomTab("https://b.example", id = "ct2")),
        )
        store.dispatch(TabListAction.AddTabAction(createTab("https://c.example", id = "popup")))

        store.dispatch(CustomTabListAction.RemoveAllCustomTabsAction)

        assertFalse(HistoryExclusions.isExcluded("ct1", contextId = null))
        assertFalse(HistoryExclusions.isExcluded("ct2", contextId = null))
        assertTrue(HistoryExclusions.isExcluded("popup", contextId = null))
    }

    @Test
    fun `a window a Custom Tab opens follows its containers, and its launch mark while it holds`() {
        val launch = nextOrder()
        HistoryExclusions.registerCustomTab(
            "ct",
            containerIds = listOf("work"),
            excludedNow = true,
            order = launch,
        )
        HistoryExclusions.registerCustomTabOpenedBy("window", openerId = "ct")
        // Before any snapshot, as the opener: excluded.
        assertTrue(HistoryExclusions.isExcluded("window", contextId = null))

        // A snapshot from before the launch read leaves both marks.
        exclude(
            containerIds = emptyList(),
            order = launch.copy(generation = launch.generation - 1),
        )
        assertTrue(HistoryExclusions.isExcluded("window", contextId = null))

        // A later one answers for both, from their containers.
        exclude(containerIds = emptyList())
        assertFalse(HistoryExclusions.isExcluded("window", contextId = null))
        exclude(containerIds = listOf("work"))
        assertTrue(HistoryExclusions.isExcluded("window", contextId = null))
        assertFalse(HistoryExclusions.isExcluded("other", contextId = null))
    }

    @Test
    fun `an excluded Custom Tab outlives its app half, and the next half's first snapshot answers for it`() {
        // Opened late in a long-running half, while "work" is excluded.
        lastGeneration = 500L
        HistoryExclusions.registerCustomTab(
            "ct",
            containerIds = listOf("work"),
            excludedNow = true,
            order = nextOrder(),
        )
        addCustomTab()

        replaceAppHalf()
        // The new half has not pushed yet: what the old one held still holds.
        assertTrue(HistoryExclusions.isExcluded("ct", contextId = null))

        // Its first snapshot counts from one, and still takes over.
        exclude(containerIds = emptyList())
        assertFalse(HistoryExclusions.isExcluded("ct", contextId = null))
        assertFalse(HistoryExclusions.anyExclusionActive)

        // From then on the tab follows its container both ways.
        exclude(containerIds = listOf("work"))
        assertTrue(HistoryExclusions.isExcluded("ct", contextId = null))
        exclude(containerIds = emptyList())
        assertFalse(HistoryExclusions.isExcluded("ct", contextId = null))
    }

    @Test
    fun `a late snapshot from a replaced app half changes nothing`() {
        HistoryExclusions.registerCustomTab(
            "ct",
            containerIds = listOf("work"),
            excludedNow = false,
            order = nextOrder(),
        )
        addCustomTab()
        exclude(containerIds = listOf("work"))
        // Read by the old half, still on its way when the half is replaced.
        val late = nextOrder()

        replaceAppHalf()
        exclude(containerIds = emptyList(), order = late)
        // The old policy stays until the new half's own first snapshot.
        assertTrue(HistoryExclusions.isExcluded("ct", contextId = null))

        exclude(containerIds = listOf("work"))
        exclude(containerIds = emptyList(), order = late)
        assertTrue(HistoryExclusions.isExcluded("ct", contextId = null))
    }

    @Test
    fun `a late snapshot from a replaced app half does not lift a newer half's mark`() {
        lastGeneration = 40L
        val late = nextOrder()

        replaceAppHalf()
        HistoryExclusions.registerCustomTab(
            "ct",
            containerIds = listOf("work"),
            excludedNow = true,
            order = nextOrder(),
        )
        addCustomTab()

        // Of a higher generation, but from the half that came before.
        exclude(containerIds = emptyList(), order = late)
        assertTrue(HistoryExclusions.isExcluded("ct", contextId = null))

        exclude(containerIds = emptyList())
        assertFalse(HistoryExclusions.isExcluded("ct", contextId = null))
    }

    @Test
    fun `a Custom Tab a replaced app half read for stays out of history until the new half has pushed`() {
        val oldRead = nextOrder()

        // Named, but no snapshot of the new half yet: the old one's is in force.
        replaceAppHalf()
        // The old half's launch, reaching native only now.
        HistoryExclusions.registerCustomTab(
            "ct",
            containerIds = listOf("work"),
            excludedNow = true,
            order = oldRead,
        )
        addCustomTab()
        assertTrue(HistoryExclusions.isExcluded("ct", contextId = null))

        exclude(containerIds = emptyList())
        assertFalse(HistoryExclusions.isExcluded("ct", contextId = null))
    }

    @Test
    fun `a Custom Tab a replaced app half read for follows its containers once the new half has pushed`() {
        val oldRead = nextOrder()

        replaceAppHalf()
        exclude(containerIds = emptyList())
        // The old half's launch, reaching native only now: the snapshot in
        // force began reading after that half stopped, so it knows more.
        HistoryExclusions.registerCustomTab(
            "ct",
            containerIds = listOf("work"),
            excludedNow = true,
            order = oldRead,
        )
        addCustomTab()
        assertFalse(HistoryExclusions.isExcluded("ct", contextId = null))

        exclude(containerIds = listOf("work"))
        assertTrue(HistoryExclusions.isExcluded("ct", contextId = null))
    }

    @Test
    fun `a window opened from an old half's Custom Tab is answered for by the next half's first snapshot`() {
        HistoryExclusions.registerCustomTab(
            "ct",
            containerIds = listOf("work"),
            excludedNow = true,
            order = nextOrder(),
        )
        HistoryExclusions.registerCustomTabOpenedBy("window", openerId = "ct")

        replaceAppHalf()
        assertTrue(HistoryExclusions.isExcluded("window", contextId = null))

        exclude(containerIds = emptyList())
        assertFalse(HistoryExclusions.isExcluded("ct", contextId = null))
        assertFalse(HistoryExclusions.isExcluded("window", contextId = null))
    }

    @Test
    fun `an excluded Custom Tab for no container stays excluded across app halves`() {
        HistoryExclusions.registerCustomTab(
            "ct",
            containerIds = emptyList(),
            excludedNow = true,
            order = null,
        )
        addCustomTab()

        replaceAppHalf()
        exclude(containerIds = emptyList())

        assertTrue(HistoryExclusions.isExcluded("ct", contextId = null))
    }

    /** Records everything it is offered, as Places would. */
    private object RecordsEverything : HistoryTrackingDelegate {
        override suspend fun onVisited(uri: String, visit: PageVisit) = Unit
        override suspend fun onTitleChanged(uri: String, title: String) = Unit
        override suspend fun onPreviewImageChange(uri: String, previewImageUrl: String) = Unit
        override suspend fun getVisited(uris: List<String>) = uris.map { false }
        override suspend fun getVisited() = emptyList<String>()
        override fun shouldStoreUri(uri: String) = true
    }

    /** A session whose settings hold the delegate bound to it. */
    private fun engineSession(): EngineSession {
        val settings = DefaultSettings()
        return mock(EngineSession::class.java).also {
            `when`(it.settings).thenReturn(settings)
        }
    }

    @Test
    fun `a popup of a notification window marked out of history inherits the mark before Dart files either`() {
        val recordingStore = BrowserStore(
            middleware = listOf(HistoryDelegateBindingMiddleware(RecordsEverything)),
        )
        // The window, marked before it is added (`WebLibreServiceWorkerDelegate`):
        // its click was held into a container excluded from history.
        val window = createTab("about:blank", id = "window", contextId = "iso1_w", engineSession = engineSession())
        HistoryExclusions.markProvisional("window")
        recordingStore.dispatch(TabListAction.AddTabAction(window))

        // Its page opens a popup at once, which the engine adds with its
        // session: no snapshot has listed either tab yet.
        val popupSession = engineSession()
        recordingStore.dispatch(
            TabListAction.AddTabAction(
                createTab(
                    "https://a.example/popup",
                    id = "popup",
                    contextId = "iso1_w",
                    parent = window,
                    engineSession = popupSession,
                ),
            ),
        )
        val delegate = popupSession.settings.historyTrackingDelegate!!
        assertTrue(HistoryExclusions.isExcluded("popup", contextId = "iso1_w"))
        assertFalse(delegate.shouldStoreUri("https://a.example/popup"))

        // A snapshot that does not list the popup leaves its mark.
        HistoryExclusions.update(
            context = null,
            excludedTabIds = emptyList(),
            knownTabIds = listOf("other"),
            excludedContextIds = emptyList(),
            excludedContainerIds = emptyList(),
            order = nextOrder(),
        )
        assertTrue(HistoryExclusions.isExcluded("popup", contextId = "iso1_w"))

        // Once Dart files both in the excluded container, the snapshot answers
        // for them: still excluded.
        HistoryExclusions.update(
            context = null,
            excludedTabIds = listOf("window", "popup"),
            knownTabIds = listOf("window", "popup"),
            excludedContextIds = emptyList(),
            excludedContainerIds = listOf("work"),
            order = nextOrder(),
        )
        assertTrue(HistoryExclusions.isExcluded("popup", contextId = "iso1_w"))
        assertFalse(delegate.shouldStoreUri("https://a.example/popup"))
    }

    @Test
    fun `a closing Custom Tab's session keeps its exclusion through teardown`() {
        val recordingStore = BrowserStore(
            middleware = listOf(HistoryDelegateBindingMiddleware(RecordsEverything)),
        )
        HistoryExclusions.registerCustomTab(
            "ct",
            containerIds = listOf("work"),
            excludedNow = false,
            order = nextOrder(),
        )
        exclude(containerIds = listOf("work"))
        val session = engineSession()
        recordingStore.dispatch(
            CustomTabListAction.AddCustomTabAction(createCustomTab("https://a.example", id = "ct")),
        )
        recordingStore.dispatch(
            EngineAction.LinkEngineSessionAction("ct", session, timestamp = 0),
        )
        val delegate = session.settings.historyTrackingDelegate!!
        assertFalse(delegate.shouldStoreUri("https://a.example"))

        recordingStore.dispatch(CustomTabListAction.RemoveCustomTabAction("ct"))

        // The marks are gone, but Gecko has not closed the session yet: what
        // it still reports stays out of Places.
        assertFalse(HistoryExclusions.isExcluded("ct", contextId = null))
        assertFalse(HistoryExclusions.anyExclusionActive)
        assertFalse(delegate.shouldStoreUri("https://a.example"))
    }

    @Test
    fun `a normal-tab removal naming a Custom Tab leaves it following its container`() {
        val recordingStore = BrowserStore(
            middleware = listOf(HistoryDelegateBindingMiddleware(RecordsEverything)),
        )
        HistoryExclusions.registerCustomTab(
            "ct",
            containerIds = listOf("work"),
            excludedNow = false,
            order = nextOrder(),
        )
        exclude(containerIds = emptyList())
        val session = engineSession()
        recordingStore.dispatch(
            CustomTabListAction.AddCustomTabAction(createCustomTab("https://a.example", id = "ct")),
        )
        recordingStore.dispatch(
            EngineAction.LinkEngineSessionAction("ct", session, timestamp = 0),
        )
        val delegate = session.settings.historyTrackingDelegate!!

        // As a WebExtension's tabs.remove does for a Custom Tab: nothing leaves.
        recordingStore.dispatch(TabListAction.RemoveTabAction("ct"))
        assertTrue(recordingStore.state.customTabs.any { it.id == "ct" })

        // "Exclude from History" turned on afterwards still reaches its session.
        exclude(containerIds = listOf("work"))
        assertTrue(HistoryExclusions.isExcluded("ct", contextId = null))
        assertFalse(delegate.shouldStoreUri("https://a.example"))
    }

    @Test
    fun `a closing tab's session stays excluded after the snapshot drops it`() {
        val recordingStore = BrowserStore(
            middleware = listOf(HistoryDelegateBindingMiddleware(RecordsEverything)),
        )
        fun snapshot(excludedTabIds: List<String>) = HistoryExclusions.update(
            context = null,
            excludedTabIds = excludedTabIds,
            knownTabIds = excludedTabIds,
            excludedContextIds = emptyList(),
            excludedContainerIds = emptyList(),
            order = nextOrder(),
        )
        // A tab of an excluded container without a cookie store of its own.
        snapshot(excludedTabIds = listOf("t"))
        val session = engineSession()
        recordingStore.dispatch(TabListAction.AddTabAction(createTab("https://b.example", id = "t")))
        recordingStore.dispatch(EngineAction.LinkEngineSessionAction("t", session, timestamp = 0))
        val delegate = session.settings.historyTrackingDelegate!!

        recordingStore.dispatch(TabListAction.RemoveTabAction("t"))
        // Its row deleted, Dart's next snapshot no longer lists it.
        snapshot(excludedTabIds = emptyList())

        assertFalse(HistoryExclusions.isExcluded("t", contextId = null))
        assertFalse(delegate.shouldStoreUri("https://b.example"))
    }

    @Test
    fun `a removed tab's mark lasts until the middleware after this one saw the removal`() {
        val excludedWhenRemoved = mutableListOf<Boolean>()
        // Asks as RecentlyClosedFilterMiddleware does, which keeps a tab
        // excluded from history off the recently closed list.
        val filter: Middleware<BrowserState, BrowserAction> = { _, next, action ->
            if (action is TabListAction.RemoveTabAction) {
                excludedWhenRemoved += HistoryExclusions.isExcluded(action.tabId, contextId = null)
            }
            next(action)
        }
        val chainedStore = BrowserStore(
            initialState = BrowserState(tabs = listOf(createTab("https://a.example", id = "t"))),
            middleware = listOf(
                HistoryDelegateBindingMiddleware(mock(HistoryTrackingDelegate::class.java)),
                filter,
            ),
        )
        // Excluded before any snapshot lists it: only a provisional mark.
        HistoryExclusions.markProvisional("t")

        chainedStore.dispatch(TabListAction.RemoveTabAction("t"))

        assertEquals(listOf(true), excludedWhenRemoved)
        assertFalse(HistoryExclusions.isExcluded("t", contextId = null))
    }
}

/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.notifications

import eu.weblibre.flutter_mozilla_components.api.UnsettledContextClears
import eu.weblibre.flutter_mozilla_components.history.HistoryExclusions
import eu.weblibre.flutter_mozilla_components.lifecycle.TabLifecycleRegistry
import eu.weblibre.flutter_mozilla_components.notifications.PendingNotificationClicks.Approval
import eu.weblibre.flutter_mozilla_components.notifications.PendingNotificationClicks.WindowContext
import eu.weblibre.flutter_mozilla_components.pigeons.NotificationWindowFiling
import eu.weblibre.flutter_mozilla_components.tabs.IsolationHoldRegistry
import mozilla.components.browser.engine.gecko.GeckoEngineSession
import mozilla.components.browser.state.action.TabListAction
import mozilla.components.browser.state.state.SessionState
import mozilla.components.browser.state.state.createTab
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.concept.engine.Settings
import mozilla.components.support.base.log.logger.Logger
import org.mozilla.geckoview.GeckoResult
import org.mozilla.geckoview.GeckoRuntime
import org.mozilla.geckoview.GeckoSession
import org.mozilla.geckoview.GeckoSessionSettings

/**
 * Gives a service worker's `clients.openWindow()` a tab: what a site's
 * `notificationclick` handler usually does with a tap.
 *
 * Not AC's `registerServiceWorkerDelegate`: the tab has to be marked as a
 * service worker's window ([ServiceWorkerWindows]) for the tab added event.
 * The page opens in the storage Gecko says the worker runs in, its session
 * context and private mode (WebLibre's GeckoView patch), so a container's
 * page keeps its container's proxy route and isolation, and a private one
 * stays out of history and the restored session. Only for a notification
 * click delivered in that same storage ([PendingNotificationClicks.takeWindow]),
 * and nowhere when Gecko does not say the storage: refusing makes the site's
 * `openWindow()` fail, which is better than a page in a guessed identity.
 *
 * Nor once that click's [Approval] no longer holds: its worker may open the
 * window up to [PendingNotificationClicks.WINDOW_MILLIS] after the click, and
 * meanwhile the storage can be frozen ([isRestricted]), or routed otherwise
 * than its click was delivered on ([installedRoute]). Its traffic would then
 * take a route the click was never checked against: another container's
 * proxy, or the general route. Any other change of the routing leaves the
 * window alone.
 *
 * An isolated storage in a container keeps its container, and with it every
 * rule of the container (its route, strict rules, app-link override), by the
 * isolation hold Dart took for the window before it delivered the click
 * ([Approval.holdId]): the hold of a tab that closed can end meanwhile, after
 * Dart's last look at the storage's tabs, and the general route can carry
 * traffic the same way while the container's other rules are gone. The window
 * opens only while that hold lasts ([isHeld]), and its tab is recorded on it
 * ([recordWindow]) before it is added, so the hold stands for the window until
 * the window's row carries the storage. Both on the main thread, where Gecko
 * asks for the window and Dart's calls to the registry run, so no release
 * lands between them. A window whose container kept its tabs out of history
 * when its click was delivered ([Approval.excludeFromHistory]), or does now
 * ([Approval.ownerContainerId]), is marked so before it is added as well.
 *
 * The tab carries the click's decision to its added event ([markWindow]):
 * the container the approval names, or none. Dart files the tab by it, and
 * asks nobody later who owns the storage. All three before the tab is added,
 * as `GeckoTabsApiImpl` does for its opens: adding it runs the middleware
 * chain, its added event and Places' first metadata included, on the spot.
 *
 * [createWindow] is the part that needs a Gecko runtime, so the decision can be
 * tested without one.
 */
class WebLibreServiceWorkerDelegate(
    private val isRestricted: (String?) -> Boolean,
    /** The route the installed routing gives a storage, null for none ([installedRouteOf]). */
    private val installedRoute: (WindowContext) -> List<String>?,
    /** Whether the committed profile holds an isolation hold now ([IsolationHoldRegistry.isHeld]). */
    private val isHeld: (holdId: String) -> Boolean,
    /** Records a window's tab on the hold its click came with ([IsolationHoldRegistry.recordTab]). */
    private val recordWindow: (holdId: String, tabId: String) -> Unit,
    /** Whether a container is excluded from history now ([HistoryExclusions.isContainerExcluded]). */
    private val isContainerExcluded: (containerId: String) -> Boolean,
    /** Keeps a window's tab out of history until Dart files it ([HistoryExclusions.markProvisional]). */
    private val excludeFromHistory: (tabId: String) -> Unit,
    /** Gives a window's tab its click's decision for its added event ([ServiceWorkerWindows.mark]). */
    private val markWindow: (tabId: String, NotificationWindowFiling) -> Unit = ServiceWorkerWindows::mark,
    /** Takes [markWindow] back for a tab that was never added ([ServiceWorkerWindows.forget]). */
    private val forgetWindow: (tabId: String) -> Unit = ServiceWorkerWindows::forget,
    /**
     * Whether Gecko is still deleting a storage's data ([UnsettledContextClears]):
     * a click delivered just before a clear of it started opens no window
     * while it runs.
     */
    private val isClearing: (String?) -> Boolean = UnsettledContextClears::isClearing,
    private val createWindow: (WindowContext) -> CreatedWindow,
) : GeckoRuntime.ServiceWorkerDelegate {
    /**
     * A window [createWindow] made: its session and the id of its tab, which
     * is not in the tab list until [add].
     */
    class CreatedWindow(val session: GeckoSession, val tabId: String, val add: () -> Unit)

    private val logger = Logger("WebLibreServiceWorkerDelegate")

    constructor(
        runtime: GeckoRuntime,
        engineSettings: Settings?,
        store: () -> BrowserStore,
    ) : this(
        // What its click was delivered on (NotificationClickDelivery.deliver).
        isRestricted = TabLifecycleRegistry::isRestricted,
        installedRoute = ::installedRouteOf,
        isHeld = ::isWindowHoldHeld,
        recordWindow = { holdId, tabId -> IsolationHoldRegistry.recordTab(holdId, tabId) },
        isContainerExcluded = HistoryExclusions::isContainerExcluded,
        excludeFromHistory = HistoryExclusions::markProvisional,
        createWindow = { window ->
            val settings = GeckoSessionSettings.Builder()
                .usePrivateMode(window.private)
                .contextId(window.contextId)
                .build()
            val geckoSession = GeckoSession(settings)
            val engineSession = GeckoEngineSession(
                runtime = runtime,
                privateMode = window.private,
                defaultSettings = engineSettings,
                contextId = window.contextId,
                geckoSessionProvider = { geckoSession },
                openGeckoSession = false,
            )
            // What `TabsUseCases.addTab` does with an engine session, written
            // out so the tab's id is known before it is added. The worker
            // loads its page through the session, so no URL here and no
            // navigation of ours.
            val browserStore = store()
            val tab = createTab(
                url = "about:blank",
                private = window.private,
                source = SessionState.Source.Internal.None,
                contextId = window.contextId,
                engineSession = engineSession,
                // As every new tab, as `addTab` gave it.
                desktopMode = browserStore.state.desktopMode,
            )
            CreatedWindow(geckoSession, tab.id) {
                browserStore.dispatch(TabListAction.AddTabAction(tab, select = true))
            }
        },
    )

    /** Only called without the worker's storage, which is never guessed. */
    override fun onOpenWindow(url: String): GeckoResult<GeckoSession> {
        logger.warn("A service worker asked to open a window without saying its storage; refused")
        return GeckoResult.fromValue(null)
    }

    override fun onOpenWindow(
        url: String,
        sessionContextId: String?,
        privateBrowsing: Boolean,
    ): GeckoResult<GeckoSession> {
        val window = WindowContext(sessionContextId, privateBrowsing)
        val approval = PendingNotificationClicks.takeWindow(window) { stillHolds(window, it) }
        if (approval == null) {
            logger.warn(
                "A service worker asked to open a window with no notification click of its storage " +
                    "that still holds (none delivered, or its storage frozen, being cleared, routed " +
                    "otherwise or out of its container since); refused",
            )
            return GeckoResult.fromValue(null)
        }
        val created = createWindow(window)
        // Before the tab is added: its added event, which Dart files the tab
        // by, and Places' first metadata come with that.
        approval.holdId?.let { recordWindow(it, created.tabId) }
        // Before Gecko has the session, so before the worker's page can
        // commit a visit: Dart files the tab, and its container's exclusion
        // reaches native with it, only later. Excluded when the click was
        // delivered, or by now: the worker may open its window a while after.
        if (approval.excludeFromHistory || approval.ownerContainerId?.let(isContainerExcluded) == true) {
            excludeFromHistory(created.tabId)
        }
        markWindow(
            created.tabId,
            NotificationWindowFiling(ownerContainerId = approval.ownerContainerId, holdId = approval.holdId),
        )
        try {
            created.add()
        } catch (error: Throwable) {
            forgetWindow(created.tabId)
            throw error
        }
        return GeckoResult.fromValue(created.session)
    }

    private fun stillHolds(window: WindowContext, approval: Approval) =
        !isRestricted(window.contextId) &&
            !isClearing(window.contextId) &&
            installedRoute(window) == approval.route &&
            approval.holdId?.let(isHeld) != false
}

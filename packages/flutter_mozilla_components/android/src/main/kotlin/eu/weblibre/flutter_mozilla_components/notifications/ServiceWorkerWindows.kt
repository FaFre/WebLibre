/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.notifications

import eu.weblibre.flutter_mozilla_components.pigeons.NotificationWindowFiling

/**
 * The tabs [WebLibreServiceWorkerDelegate] made for a service worker's
 * `clients.openWindow()`, from before their tab is added until the tab added
 * event takes them ([take]), each with where it goes: the decision of the
 * notification click native let it open on ([PendingNotificationClicks.Approval]).
 *
 * Dart needs both: the engine creates and selects the tab on its own, and
 * nothing else tells it from a tab an extension opens, nor where it belongs.
 * Gecko only lets a service worker open a window while it handles a
 * notification click, so such a tab is always the page a tap opened. Marked
 * by the tab's id before its add action is dispatched, as the delegate
 * creates the tab first, so the event that action raises finds it.
 */
object ServiceWorkerWindows {
    private val windows = HashMap<String, NotificationWindowFiling>()

    /** Marks tab [tabId] as a service worker's window filed by [filing], before it is added. */
    @Synchronized
    fun mark(tabId: String, filing: NotificationWindowFiling) {
        windows[tabId] = filing
    }

    /** Where tab [tabId], being added, goes if it is a service worker's window; null for any other tab. Used up once. */
    @Synchronized
    fun take(tabId: String): NotificationWindowFiling? = windows.remove(tabId)

    /** Forgets [tabId], marked for a window whose tab was never added. */
    @Synchronized
    fun forget(tabId: String) {
        windows.remove(tabId)
    }
}

/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components

import android.app.Activity
import eu.weblibre.flutter_mozilla_components.activities.ExternalAppBrowserActivity
import mozilla.components.browser.state.action.CustomTabListAction
import mozilla.components.browser.state.action.EngineAction
import mozilla.components.browser.state.state.CustomTabConfig
import mozilla.components.browser.state.state.SessionState
import mozilla.components.browser.state.state.createCustomTab
import mozilla.components.concept.engine.EngineSession

/**
 * Opens [url] in a new Custom Tab window under [contextId] and returns the
 * tab's id. [register] runs with that id before the tab is added: its
 * session's history delegate decides at the first visit
 * ([eu.weblibre.flutter_mozilla_components.history.HistoryExclusions]).
 *
 * The page loads only once the window's activity was started. When starting
 * it throws, the tab is removed again before anything loaded, and the error
 * goes to the caller: Dart then lets go of the route it held for the tab's
 * context, which a session left loading would go on using.
 *
 * [popupSession] is the session Gecko opened for a window a page asked for
 * (`window.open`), already loading [url]: the window runs on it, so the page
 * that asked keeps it as its child (`window.opener`, `postMessage`,
 * `window.close()`), and nothing loads [url] a second time. When starting
 * fails, removing the tab closes that session too (AC's
 * `TabsRemovedMiddleware`).
 */
internal fun launchCustomTab(
    activity: Activity,
    components: Components,
    url: String,
    contextId: String?,
    private: Boolean,
    config: CustomTabConfig,
    popupSession: EngineSession? = null,
    register: (tabId: String) -> Unit,
): String {
    val store = components.core.store
    val tab = createCustomTab(
        url = url,
        contextId = contextId,
        config = config,
        source = SessionState.Source.Internal.CustomTab,
        private = private,
        // The browser-wide default, as AC's `AddCustomTabUseCase` gives every
        // Custom Tab an app opens.
        desktopMode = store.state.desktopMode,
    )
    register(tab.id)

    store.dispatch(CustomTabListAction.AddCustomTabAction(tab))
    popupSession?.let {
        store.dispatch(EngineAction.LinkEngineSessionAction(tab.id, it, skipLoading = true))
    }
    try {
        activity.startActivity(
            ExternalAppBrowserActivity.createIntent(
                context = activity,
                customTabSessionId = tab.id,
                // The window decides what routing this launch needs from the
                // intent, not from the session (`LaunchRouting.contextIdFor`),
                // and the fallback to the ordinary browser reopens the URL from
                // it as well. Left off, a tab created for a container is served
                // — and recovered — as if it belonged to no container at all.
                pwaContextId = contextId,
                isPrivate = private,
                popupWindow = popupSession != null,
            ),
        )
    } catch (e: Exception) {
        // Its marks go with it (HistoryDelegateBindingMiddleware).
        store.dispatch(CustomTabListAction.RemoveCustomTabAction(tab.id))
        throw e
    }
    if (popupSession == null) {
        components.useCases.sessionUseCases.loadUrl(url, tab.id)
    }
    return tab.id
}

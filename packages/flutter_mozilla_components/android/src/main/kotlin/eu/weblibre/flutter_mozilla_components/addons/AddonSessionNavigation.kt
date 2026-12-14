/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.addons

import mozilla.components.browser.state.action.ContentAction
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.concept.engine.EngineSession

/**
 * Reports an add-on page's loads and URL changes to the store, as AC's
 * `EngineObserver` does for a tab. The popup's custom tab is added to the
 * store already linked, so it has no `EngineObserver`; without these,
 * `TabUploadsMiddleware` never learns that the page went away, and a picker
 * open across the navigation would still deliver to it (and have its files
 * reviewed) for the old page.
 *
 * Registered for the session's whole life, not only while the window is
 * started: a picker in front of the popup stops it, and that is exactly when
 * the navigation matters.
 */
internal class AddonSessionNavigation(
    private val store: BrowserStore,
    private val tabId: String,
) : EngineSession.Observer {
    override fun onLoadingStateChange(loading: Boolean) {
        store.dispatch(ContentAction.UpdateLoadingStateAction(tabId, loading))
    }

    override fun onLocationChange(url: String, hasUserGesture: Boolean) {
        store.dispatch(ContentAction.UpdateUrlAction(tabId, url, hasUserGesture))
    }
}

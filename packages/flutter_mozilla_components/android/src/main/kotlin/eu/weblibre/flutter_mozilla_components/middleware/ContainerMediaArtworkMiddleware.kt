/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.middleware

import mozilla.components.browser.state.action.BrowserAction
import mozilla.components.browser.state.action.MediaSessionAction
import mozilla.components.browser.state.selector.findTabOrCustomTab
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.lib.state.Middleware

/**
 * Keeps the album art of a container's or isolated tab out of the media
 * notification.
 *
 * `getArtwork` makes Gecko download the picture again on a channel that names
 * no tab and no context, so it takes the general route: any page that plays
 * media could learn the address a proxied container hides. No tap and no
 * permission is needed. Without it AC shows the tab's icon, which the page
 * loaded itself. Private tabs need nothing here: AC shows no picture for them.
 */
val ContainerMediaArtworkMiddleware: Middleware<BrowserState, BrowserAction> =
    { store, next, action ->
        if (action is MediaSessionAction.UpdateMediaMetadataAction &&
            store.state.findTabOrCustomTab(action.tabId)?.contextId != null
        ) {
            next(action.copy(metadata = action.metadata.copy(getArtwork = null)))
        } else {
            next(action)
        }
    }

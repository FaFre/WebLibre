/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

package eu.weblibre.flutter_mozilla_components.components

import mozilla.components.concept.fetch.Client
import mozilla.components.concept.fetch.Request
import mozilla.components.concept.fetch.Response

/** The storage a tab browses in, which decides the cookies and proxy route of its requests. */
internal data class TabContext(val contextId: String?, val private: Boolean) {
    companion object {
        /** A normal tab in no container. */
        val NORMAL = TabContext(contextId = null, private = false)
    }
}

/**
 * Sends every request as one of the tab [context] names, whatever the component
 * that built it says. Since GeckoView 162 a request marked private takes the
 * private tabs' proxy route, so a component that sets the flag only to leave
 * out cookies (AC's icon loader) would pick a route with it. The cookie policy
 * stays as the component set it.
 */
internal class TabContextClient(
    private val client: Client,
    private val context: () -> TabContext,
) : Client() {
    override fun fetch(request: Request): Response {
        val context = context()
        return client.fetch(
            request.copy(private = context.private).also {
                // Not part of what copy() keeps.
                it.referrerUrl = request.referrerUrl
                it.conservative = request.conservative
                it.contextId = context.contextId
            },
        )
    }
}

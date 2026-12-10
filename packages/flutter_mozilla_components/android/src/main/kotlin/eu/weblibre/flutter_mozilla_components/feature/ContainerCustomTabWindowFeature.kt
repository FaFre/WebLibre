/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature

import android.app.Activity
import eu.weblibre.flutter_mozilla_components.Components
import eu.weblibre.flutter_mozilla_components.history.HistoryExclusions
import eu.weblibre.flutter_mozilla_components.launchCustomTab
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.distinctUntilChangedBy
import kotlinx.coroutines.flow.mapNotNull
import mozilla.components.browser.state.action.ContentAction
import mozilla.components.browser.state.selector.findCustomTab
import mozilla.components.concept.engine.window.WindowRequest
import mozilla.components.lib.state.ext.flowScoped
import mozilla.components.support.base.feature.LifecycleAwareFeature
import mozilla.components.support.base.log.logger.Logger

/**
 * Opens the windows a Custom Tab asks for (`window.open`, target=_blank) as
 * Custom Tabs of its own: under its context, private when it is, and kept out
 * of history while it is ([HistoryExclusions.registerCustomTabOpenedBy]).
 *
 * Android Components' `CustomTabWindowFeature` sends a fresh Custom Tabs
 * intent instead, which opens the window under no context at all: outside
 * the container's cookies and proxy route, and recorded in history even when
 * the container is excluded. Its styling is carried over as that feature
 * does, without the calling app's session token, which belongs to the window
 * the app opened.
 */
internal class ContainerCustomTabWindowFeature(
    private val activity: Activity,
    private val components: Components,
    private val sessionId: String,
    private val mainDispatcher: CoroutineDispatcher = Dispatchers.Main,
) : LifecycleAwareFeature {

    private val logger = Logger("ContainerCustomTabWindowFeature")

    private var scope: CoroutineScope? = null

    override fun start() {
        val store = components.core.store
        scope = store.flowScoped(dispatcher = mainDispatcher) { flow ->
            flow
                .mapNotNull { state -> state.findCustomTab(sessionId) }
                .distinctUntilChangedBy { it.content.windowRequest }
                .collect { opener ->
                    val request = opener.content.windowRequest
                    if (request?.type == WindowRequest.Type.OPEN) {
                        try {
                            launchCustomTab(
                                activity = activity,
                                components = components,
                                url = request.url,
                                contextId = opener.contextId,
                                private = opener.content.private,
                                config = opener.config.copy(sessionToken = null),
                                register = { tabId ->
                                    HistoryExclusions.registerCustomTabOpenedBy(
                                        tabId = tabId,
                                        openerId = opener.id,
                                    )
                                },
                            )
                        } catch (e: Exception) {
                            // Refused by the system: no window, and nothing
                            // loads; the page that asked goes on.
                            logger.warn("Could not open a window for $sessionId", e)
                        }
                        store.dispatch(ContentAction.ConsumeWindowRequestAction(sessionId))
                    }
                }
        }
    }

    override fun stop() {
        scope?.cancel()
    }
}

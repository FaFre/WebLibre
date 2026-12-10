/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature

import eu.weblibre.flutter_mozilla_components.lifecycle.TabLifecycleRegistry
import eu.weblibre.flutter_mozilla_components.tabs.TabCloseProtection
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.mapNotNull
import mozilla.components.browser.state.action.ContentAction
import mozilla.components.browser.state.selector.findTab
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.concept.engine.window.WindowRequest
import mozilla.components.feature.tabs.TabsUseCases
import mozilla.components.lib.state.ext.flowScoped
import mozilla.components.support.base.feature.LifecycleAwareFeature
import mozilla.components.support.ktx.kotlinx.coroutines.flow.filterChanged

/**
 * AC 159.0's `WindowFeature` for the main browser, aware of split view.
 *
 * AC's feature watches every tab, not just the selected one, and opens each
 * `window.open` with `selectTab = true`. With two pages on screen that would
 * let the unfocused page take focus without the user touching it. This copy
 * differs in one place: a popup from a page that is on screen but not focused
 * opens in the background. Everything else, popups from the focused page or
 * from a background tab included, behaves exactly as before. It also records
 * the URL each popup was opened for ([PopupRequests]), and leaves a locked tab
 * open when its page calls `window.close()` ([TabCloseProtection]), and opens
 * nothing for a page whose container froze after it asked ([TabLifecycleRegistry]).
 *
 * Derived from android-components `WindowFeature` (MPL-2.0).
 *
 * @param visibleTabIds The tabs on screen right now.
 */
class SplitAwareWindowFeature(
    private val store: BrowserStore,
    private val tabsUseCases: TabsUseCases,
    private val visibleTabIds: () -> Set<String>,
    private val mainDispatcher: CoroutineDispatcher = Dispatchers.Main,
    private val isLocked: (String) -> Boolean = TabCloseProtection::isLocked,
    private val isRestricted: (String?) -> Boolean = { TabLifecycleRegistry.isRestricted(it) },
) : LifecycleAwareFeature {

    private var scope: CoroutineScope? = null

    override fun start() {
        scope = store.flowScoped(dispatcher = mainDispatcher) { flow ->
            flow
                .mapNotNull { state -> state.tabs }
                .filterChanged { it.content.windowRequest }
                .collect { tab ->
                    val windowRequest = tab.content.windowRequest
                    when (windowRequest?.type) {
                        WindowRequest.Type.CLOSE ->
                            consumeWindowRequest(tab.id) {
                                store.state.tabs
                                    .find { it.engineState.engineSession === windowRequest.prepare() }
                                    // A locked tab ignores the page's window.close();
                                    // the request is still consumed.
                                    ?.takeUnless { isLocked(it.id) }
                                    ?.let { tabsUseCases.removeTab(it.id) }
                            }
                        WindowRequest.Type.OPEN ->
                            consumeWindowRequest(tab.id) {
                                // A request made before the opener's container
                                // froze, consumed after (B4w): no tab, and the
                                // prepared session goes.
                                if (isRestricted(tab.contextId)) {
                                    windowRequest.prepare().close()
                                    return@consumeWindowRequest
                                }
                                // Handled from a state the store may have
                                // moved past: an opener removed since opens no
                                // popup, as one removed before the request
                                // came out. Its context's route may be ending
                                // with it (an open's hold), and a popup it left
                                // would run in that context with no tab that
                                // ever carried it. The store reduces each
                                // action as it is dispatched, and removals are
                                // dispatched on this thread too, so none lands
                                // between this check and the add.
                                if (store.state.findTab(tab.id) == null) {
                                    windowRequest.prepare().close()
                                    return@consumeWindowRequest
                                }
                                val popupId = tabsUseCases.addTab(
                                    selectTab = shouldSelectPopupOf(tab.id),
                                    parentId = tab.id,
                                    engineSession = windowRequest.prepare(),
                                    private = tab.content.private,
                                    contextId = tab.contextId,
                                )
                                // The tab is on about:blank until it loads; a
                                // cancelled first navigation is matched to it
                                // by the URL it was opened for.
                                PopupRequests.record(popupId, windowRequest.url)
                                windowRequest.start()
                            }
                        else -> Unit
                    }
                }
        }
    }

    internal fun shouldSelectPopupOf(openerId: String): Boolean =
        openerId == store.state.selectedTabId || openerId !in visibleTabIds()

    private fun consumeWindowRequest(tabId: String, consume: () -> Unit) {
        consume()
        store.dispatch(ContentAction.ConsumeWindowRequestAction(tabId))
    }

    override fun stop() {
        scope?.cancel()
    }
}

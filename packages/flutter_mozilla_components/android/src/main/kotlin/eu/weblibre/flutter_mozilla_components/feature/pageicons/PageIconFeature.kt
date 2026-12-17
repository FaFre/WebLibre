/*
 * Copyright (c) 2024-2026 Fabian Freund.
 *
 * This file is part of WebLibre
 * (see https://weblibre.eu).
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU Affero General Public License as
 * published by the Free Software Foundation, either version 3 of the
 * License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Affero General Public License for more details.
 *
 * You should have received a copy of the GNU Affero General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>.
 */
package eu.weblibre.flutter_mozilla_components.feature.pageicons

import android.content.Context
import androidx.annotation.VisibleForTesting
import eu.weblibre.flutter_mozilla_components.feature.BuiltInExtensionInstalls
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import mozilla.components.browser.icons.BrowserIcons
import mozilla.components.browser.icons.Icon
import mozilla.components.browser.icons.loader.DataUriIconLoader
import mozilla.components.browser.state.action.ContentAction
import mozilla.components.browser.state.selector.findTabOrCustomTab
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.concept.engine.Engine
import mozilla.components.concept.engine.EngineSession
import mozilla.components.concept.engine.webextension.MessageHandler
import mozilla.components.concept.engine.webextension.WebExtension
import mozilla.components.concept.fetch.Client
import mozilla.components.lib.state.ext.flowScoped
import mozilla.components.support.base.log.logger.Logger
import mozilla.components.support.ktx.kotlinx.coroutines.flow.filterChanged
import mozilla.components.support.webextensions.BuiltInWebExtensionController
import org.json.JSONObject

/**
 * Gives each tab the icon its page fetched itself, in place of AC's
 * `BrowserIcons.install` (#739).
 *
 * AC's content script reports the icon links of a page, and AC downloads the
 * best one through `GeckoViewFetchClient`: a request without a tab and with
 * the default origin attributes, so it took the general route and carried the
 * normal tabs' cookies, whatever tab the page is in. A Tor container's page
 * icon went out directly, and told the site the normal identity.
 *
 * Our copy of the extension (`assets/extensions/page_icons`, under AC's id so
 * it replaces AC's copy in place) fetches the icon from the content script.
 * That request carries the page's origin attributes: its route (the engine's
 * request context patch, bug 1948114) and its cookie jar. The bytes come here
 * as a `data:` URL and are decoded by [decoder], which has no network loader
 * and no cache, so nothing is downloaded here and nothing of a private tab is
 * kept. A failed or blocked fetch sends nothing: the tab shows the stored icon
 * or a placeholder, and no other request path is tried.
 */
class PageIconFeature(
    private val store: BrowserStore,
    private val decoder: BrowserIcons,
    private val mainDispatcher: CoroutineDispatcher = Dispatchers.Main,
    private val loadScope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.IO),
) {
    private val controller = BuiltInWebExtensionController(
        EXTENSION_ID,
        EXTENSION_URL,
        MESSAGING_ID,
    )

    private var sessionScope: CoroutineScope? = null

    fun install(engine: Engine) {
        BuiltInExtensionInstalls.install(
            EXTENSION_ID,
            controller,
            engine,
            onSuccess = { extension ->
                logger.debug("Installed the page icons extension ${extension.id}")
                sessionScope?.cancel()
                sessionScope = store.flowScoped(dispatcher = mainDispatcher) { flow ->
                    registerHandlers(flow, extension)
                }
            },
            onError = { throwable ->
                logger.error("Could not install the page icons extension", throwable)
            },
        )
    }

    /**
     * As `BrowserIcons.subscribeToUpdates`, one handler per engine session, but
     * also for custom tabs: a web app's entry in Recents and the media
     * notification of a container's custom tab show the icon of the page.
     *
     * A handler that is there already is replaced, where AC keeps it: the
     * session of a custom tab handed over by an outgoing store
     * (`handOverCustomTabs`) still has the one that reports to that store.
     */
    @VisibleForTesting
    internal suspend fun registerHandlers(flow: Flow<BrowserState>, extension: WebExtension) {
        // Only the ID and the session: `filterChanged` passes on every tab that
        // is not equal to the one before, so each page update would register.
        flow.map { state ->
            (state.tabs + state.customTabs).mapNotNull { tab ->
                tab.engineState.engineSession?.let { tab.id to it }
            }
        }
            .filterChanged { (_, engineSession) -> engineSession }
            .collect { (tabId, engineSession) ->
                extension.registerContentMessageHandler(
                    engineSession,
                    MESSAGING_ID,
                    Handler(tabId),
                )
            }
    }

    private inner class Handler(private val tabId: String) : MessageHandler {
        override fun onMessage(message: Any, source: EngineSession?): Any {
            if (message is JSONObject) {
                onPageIcon(tabId, message)
            }
            // Anything but null or Unit: mozilla-mobile/android-components#2969.
            return ""
        }
    }

    /**
     * Decodes the icon [message] carries and gives it to [tabId]. Only
     * `data:image/` resources are taken: a network address in a message is
     * never fetched from here. Returns the decode, for tests.
     */
    @VisibleForTesting
    internal fun onPageIcon(tabId: String, message: JSONObject): Job? {
        val tab = store.state.findTabOrCustomTab(tabId) ?: return null
        val parsed = message.toPageIconRequest(tab.content.private) ?: return null
        val request = parsed.copy(
            resources = parsed.resources.filter { it.url.startsWith(DATA_IMAGE_PREFIX) },
        )
        if (request.resources.isEmpty()) return null

        return loadScope.launch {
            val icon = decoder.loadIcon(request).await()
            // A letter drawn because the bytes did not decode is not the
            // page's icon, and Flutter would store it as one.
            if (icon.source == Icon.Source.GENERATOR) return@launch

            store.dispatch(ContentAction.UpdateIconAction(tabId, request.url, icon.bitmap))
        }
    }

    internal companion object {
        private val logger = Logger("PageIcons")

        /** AC's id, so this replaces AC's copy of the extension in place. */
        const val EXTENSION_ID = "icons@mozac.org"
        const val EXTENSION_URL = "resource://android/assets/extensions/page_icons/"
        const val MESSAGING_ID = "MozacBrowserIcons"

        private const val DATA_IMAGE_PREFIX = "data:image/"

        /**
         * Decodes `data:` icons and nothing else: no network loader, no
         * preparer and no cache. [client] is never used: the loader that
         * would use it is not there.
         */
        fun decoder(context: Context, client: Client): BrowserIcons =
            BrowserIcons(
                context,
                client,
                preparers = emptyList(),
                loaders = listOf(DataUriIconLoader()),
                processors = emptyList(),
            )
    }
}

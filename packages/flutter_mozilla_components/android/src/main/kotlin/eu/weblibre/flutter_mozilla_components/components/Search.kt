/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.components

import android.content.Context
import mozilla.components.feature.awesomebar.provider.ClipboardSuggestionProvider
import mozilla.components.feature.awesomebar.provider.HistoryStorageSuggestionProvider
import mozilla.components.feature.awesomebar.provider.SessionSuggestionProvider

class Search(
    private val context: Context,
    private val core: Core,
    private val useCases: UseCases,
) {
    // No icons: AC downloads a suggestion's icon in the background on the
    // general route, and asked Mozilla's CDN for popular sites. The Flutter row
    // falls back to the icon cache and the favicon lookup setting (#739).
    val sessionSuggestions by lazy {
        SessionSuggestionProvider(
            store = core.store,
            icons = null,
            selectTabUseCase = useCases.tabsUseCases.selectTab,
            switchToTabDescription = "Switch to tab"
        )
    }

    val clipboardSuggestions by lazy {
        ClipboardSuggestionProvider(
            context,
            useCases.sessionUseCases.loadUrl,
        )
    }

    val historySuggestions by lazy {
        HistoryStorageSuggestionProvider(
            core.historyStorage,
            useCases.sessionUseCases.loadUrl,
            icons = null,
            engine = core.engine,
        )
    }
}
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
package eu.weblibre.flutter_mozilla_components.components

import android.content.Context
import kotlinx.coroutines.Dispatchers
import mozilla.components.browser.icons.BrowserIcons
import mozilla.components.concept.fetch.Client

/**
 * AC's [BrowserIcons] as the app uses it (#739).
 *
 * No preparers: AC's default ones add an icon on Mozilla's CDN for 2,000
 * popular sites and rank it above the page's own, and fill requests from AC's
 * own caches. No processors: nothing writes AC's own disk and memory caches,
 * which history deletions and the Clear button would miss. The loaders stay:
 * they use the links a page supplies.
 */
internal fun appBrowserIcons(context: Context, client: Client): BrowserIcons =
    BrowserIcons(
        context,
        client,
        preparers = emptyList(),
        processors = emptyList(),
        // AC's default is a thread pool per instance, which nothing stops.
        jobDispatcher = Dispatchers.IO,
    )

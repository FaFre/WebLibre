/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.components

import android.content.Context
import java.io.IOException
import mozilla.components.concept.fetch.Client
import mozilla.components.concept.fetch.Request
import mozilla.components.concept.fetch.Response
import mozilla.components.feature.pwa.ManifestStorage
import mozilla.components.feature.pwa.WebAppShortcutManager

/**
 * AC's shortcut manager, which the app only uses to store a web app's changed
 * manifest. It also downloads the manifest's icon for the shortcut, on the
 * general route and with the normal tabs' cookies, whatever container the app
 * runs in. That icon reaches no shortcut: AC looks for one whose ID is the
 * start URL, and ours have a hash (`GeckoPwaApiImpl`). So it gets no network.
 */
internal fun webAppShortcutManager(context: Context, storage: ManifestStorage) =
    WebAppShortcutManager(context, RefusingClient, storage)

/** Fails every request, as a lost connection would. */
internal object RefusingClient : Client() {
    override fun fetch(request: Request): Response =
        throw IOException("This client makes no requests")
}

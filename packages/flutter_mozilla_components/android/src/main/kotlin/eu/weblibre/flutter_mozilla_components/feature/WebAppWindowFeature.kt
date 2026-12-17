/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature

import android.app.Activity
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.mapNotNull
import mozilla.components.browser.state.selector.findCustomTab
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.concept.engine.manifest.WebAppManifest
import mozilla.components.feature.pwa.ext.applyOrientation
import mozilla.components.feature.pwa.ext.toTaskDescription
import mozilla.components.lib.state.ext.flowScoped
import mozilla.components.support.ktx.android.view.enterImmersiveMode

/**
 * The window of an installed web app: full screen, orientation and its entry
 * in Recents. In place of AC's `WebAppActivityFeature`, which downloads the
 * manifest's icon for that entry on every resume.
 *
 * That request names no tab, so it took the general route with the normal
 * tabs' cookies, whatever container the app runs in. Here the entry gets the
 * icon the app's page loaded itself (`PageIconFeature`) and nothing is
 * requested. Until it arrives, Recents shows WebLibre's icon with the app's
 * name. A page without an icon leaves the last one, so the entry keeps its
 * picture while the app moves between pages.
 */
class WebAppWindowFeature(
    private val activity: Activity,
    private val store: BrowserStore,
    private val sessionId: String,
    private val manifest: WebAppManifest,
    private val mainDispatcher: CoroutineDispatcher = Dispatchers.Main,
) : DefaultLifecycleObserver {
    private var scope: CoroutineScope? = null

    override fun onCreate(owner: LifecycleOwner) {
        activity.setTaskDescription(manifest.toTaskDescription(null))
        scope = store.flowScoped(dispatcher = mainDispatcher) { flow ->
            flow.mapNotNull { state -> state.findCustomTab(sessionId)?.content?.icon }
                .distinctUntilChanged()
                .collect { icon -> activity.setTaskDescription(manifest.toTaskDescription(icon)) }
        }
    }

    override fun onResume(owner: LifecycleOwner) {
        if (manifest.display == WebAppManifest.DisplayMode.FULLSCREEN) {
            activity.enterImmersiveMode()
        }
        activity.applyOrientation(manifest)
    }

    override fun onDestroy(owner: LifecycleOwner) {
        scope?.cancel()
        scope = null
    }
}

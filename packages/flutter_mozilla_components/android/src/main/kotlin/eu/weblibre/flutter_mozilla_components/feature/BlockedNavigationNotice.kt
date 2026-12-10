/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature

import android.view.View
import androidx.core.net.toUri
import com.google.android.material.snackbar.Snackbar
import eu.weblibre.flutter_mozilla_components.R
import mozilla.components.support.base.feature.LifecycleAwareFeature

/**
 * The navigation the container extension last cancelled in each Custom Tab
 * another app opened, until that tab's window shows it
 * ([BlockedNavigationNoticeFeature]).
 *
 * A browser tab's cancelled navigation is reopened in the site's container
 * by the app; a Custom Tab has no such place, so its window says what
 * happened instead. The report can come before the window is there: a Custom
 * Tab's first page is loaded before its activity starts
 * (`IntentReceiverActivity`). So it waits here, and a window already up is
 * told at once, as [eu.weblibre.flutter_mozilla_components.applinks.NativeAppLinkPromptNotifier]
 * does for app-link prompts. A later one replaces an earlier one of the same
 * tab; only a few are kept, for windows that never came up.
 *
 * Main thread only, as the report handler and the window are.
 */
internal object BlockedCustomTabNavigations {
    private const val LIMIT = 16
    private val urls = LinkedHashMap<String, String>()
    private val listeners = HashMap<String, () -> Unit>()

    fun put(sessionId: String, url: String) {
        urls.remove(sessionId)
        urls[sessionId] = url
        while (urls.size > LIMIT) urls.remove(urls.keys.first())
        listeners[sessionId]?.invoke()
    }

    /** The URL waiting for [sessionId]'s window, which no longer waits after this. */
    fun take(sessionId: String): String? = urls.remove(sessionId)

    fun register(sessionId: String, listener: () -> Unit) {
        listeners[sessionId] = listener
    }

    fun unregister(sessionId: String, listener: () -> Unit) {
        listeners.remove(sessionId, listener)
    }
}

/**
 * Says in a Custom Tab another app opened that a page could not open in this
 * window, and offers to open its address in the browser ([openInBrowser]).
 *
 * A notice the user can swipe away, not a dialog: the navigation may have been
 * started by a script rather than by the user, and a page that keeps
 * navigating must not be able to stack modal prompts. It promises no
 * container: the browser opens the address as its own settings for links from
 * outside say, which may be a private tab. And the address is opened as a new
 * page: a cancelled form is not sent again.
 *
 * A notice still showing when the window stops goes back to wait, and comes
 * back when it starts again. One that ended before (swiped away, acted on, or
 * replaced by another Snackbar, such as an app-link offer) does not: it does
 * not take the surface back from what replaced it.
 */
internal class BlockedNavigationNoticeFeature(
    private val rootView: View,
    private val sessionId: String,
    private val openInBrowser: (url: String) -> Unit,
) : LifecycleAwareFeature {
    private var notice: Snackbar? = null
    private var shownUrl: String? = null
    private val listener: () -> Unit = { show() }

    override fun start() {
        BlockedCustomTabNavigations.register(sessionId, listener)
        show()
    }

    override fun stop() {
        BlockedCustomTabNavigations.unregister(sessionId, listener)
        // Taken down here, so it is saved, and its dismissal below is not one
        // of the ones that end it.
        val showing = notice
        val url = shownUrl
        notice = null
        shownUrl = null
        if (showing != null && url != null) BlockedCustomTabNavigations.put(sessionId, url)
        showing?.dismiss()
    }

    private fun show() {
        val url = BlockedCustomTabNavigations.take(sessionId) ?: return
        val site = url.toUri().host?.takeIf { it.isNotEmpty() } ?: url
        val previous = notice
        val next = Snackbar.make(
            rootView,
            rootView.context.getString(R.string.weblibre_blocked_navigation_notice, site),
            Snackbar.LENGTH_INDEFINITE,
        )
        next
            .setAction(R.string.weblibre_launch_action_open_in_browser) {
                // Ended now, not at its dismissal: opening the browser stops
                // this window first, and [stop] would save it again.
                if (notice === next) {
                    notice = null
                    shownUrl = null
                }
                openInBrowser(url)
            }
            .addCallback(
                object : Snackbar.Callback() {
                    override fun onDismissed(transientBottomBar: Snackbar?, event: Int) {
                        // However it went, unless [stop] took it down first or
                        // a newer notice replaced it.
                        if (notice === transientBottomBar) {
                            notice = null
                            shownUrl = null
                        }
                    }
                },
            )
        notice = next
        shownUrl = url
        previous?.dismiss()
        next.show()
    }
}

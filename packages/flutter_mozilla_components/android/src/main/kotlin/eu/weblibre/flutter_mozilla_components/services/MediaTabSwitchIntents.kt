/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.services

import android.content.Intent
import mozilla.components.feature.media.service.AbstractMediaSessionService

/** The intent a tap on the media notification opens the app with (#738). */
object MediaTabSwitchIntents {
    /**
     * Whether [intent], the intent an activity is created with, is a media
     * notification tap that was handled before, as `NotificationActivity`
     * decides for a web notification tap.
     *
     * Two ways bring the old tap back after a process death. An activity
     * [restored] from saved state (its task stayed in Recents) is created with
     * the intent it first had. A task relaunched from Recents without its
     * activity starts again from the intent that started it, flagged as
     * launched from history. Either way, acting on it would switch to the
     * tab once more whenever the app is reopened. A new tap to an activity
     * that exists, restored or not, arrives through `onNewIntent` instead.
     */
    fun isReplayedTap(intent: Intent?, restored: Boolean): Boolean =
        intent?.action == AbstractMediaSessionService.ACTION_SWITCH_TAB &&
            (restored || (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0)
}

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
package eu.weblibre.flutter_mozilla_components

import android.content.Intent
import eu.weblibre.flutter_mozilla_components.services.MediaTabSwitchIntents
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import mozilla.components.feature.media.service.AbstractMediaSessionService
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * The media notification's tap intent (#738). Dart reads it by two strings
 * (`_mediaSwitchTabAction` and `_mediaTabIdExtra` in `sharing_intent.dart`):
 * an Android Components upgrade that renames them fails here, rather than
 * leaving the tap silently ignored. `MainActivity` opens a tap that Recents
 * relaunched as the app only ([MediaTabSwitchIntents.isReplayedTap]).
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class MediaSwitchTabIntentTest {
    @Test
    fun `the action and extra match what Dart mirrors`() {
        assertEquals(
            "mozac.feature.mediasession.SWITCH_TAB",
            AbstractMediaSessionService.ACTION_SWITCH_TAB,
        )
        assertEquals(
            "mozac.feature.mediasession.TAB_ID",
            AbstractMediaSessionService.EXTRA_TAB_ID,
        )
    }

    private fun tap(flags: Int = 0) =
        Intent(AbstractMediaSessionService.ACTION_SWITCH_TAB)
            .putExtra(AbstractMediaSessionService.EXTRA_TAB_ID, "tab-a")
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or flags)

    @Test
    fun `a tap an activity is restored or relaunched with is a replay`() {
        // Restored from saved state, after a process death.
        assertTrue(MediaTabSwitchIntents.isReplayedTap(tap(), restored = true))
        // The task relaunched from Recents without its activity.
        assertTrue(
            MediaTabSwitchIntents.isReplayedTap(
                tap(Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY),
                restored = false,
            ),
        )
    }

    @Test
    fun `a new tap is not, and neither is another restored launch`() {
        assertFalse(MediaTabSwitchIntents.isReplayedTap(tap(), restored = false))
        assertFalse(
            MediaTabSwitchIntents.isReplayedTap(
                Intent(Intent.ACTION_MAIN)
                    .addFlags(Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY),
                restored = true,
            ),
        )
        assertFalse(MediaTabSwitchIntents.isReplayedTap(null, restored = true))
    }
}

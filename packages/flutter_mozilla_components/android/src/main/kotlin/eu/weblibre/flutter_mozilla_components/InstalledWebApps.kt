/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components

import android.content.Context
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import androidx.core.content.getSystemService

/**
 * The web apps installed for a profile, as their pinned launcher shortcuts
 * record them. The shortcuts are the record of an install: each carries its own
 * label, profile and storage context in its intent extras, and two installs of
 * the same URL in different contexts are two shortcuts. Needs no browser
 * components.
 */
internal object InstalledWebApps {
    /**
     * The pinned web app shortcuts of the profile [profileId] names: those
     * that name it, and those that name none (installed before shortcuts
     * carried a profile). Every one while [profileId] is null.
     */
    fun shortcuts(context: Context, profileId: String?): List<ShortcutInfo> {
        val pinned = context.getSystemService<ShortcutManager>()?.pinnedShortcuts
            ?: return emptyList()
        return pinned.filter { shortcut ->
            val intent = shortcut.intent ?: return@filter false
            if (intent.getStringExtra(PwaConstants.EXTRA_SHORTCUT_TYPE) !=
                PwaConstants.SHORTCUT_TYPE_PWA
            ) {
                return@filter false
            }
            val shortcutProfile = intent.getStringExtra(PwaConstants.EXTRA_PWA_PROFILE_UUID)
            profileId == null ||
                shortcutProfile == null ||
                shortcutProfile.equals(profileId, ignoreCase = true)
        }
    }

    /**
     * The storage contexts of the web apps installed in every profile ([shortcuts]). One of another
     * profile opens in this one too, once the user chooses to open it here
     * (`IntentReceiverActivity`): in this profile its context is in no container, and it has to be
     * decided as one of this profile's own to load. A process runs one profile for good, so every
     * other profile's shortcuts were pinned before it started.
     */
    fun contextIds(context: Context): Set<String> =
        shortcuts(context, profileId = null).mapNotNullTo(sortedSetOf()) { shortcut ->
            shortcut.intent?.getStringExtra(PwaConstants.EXTRA_PWA_CONTEXT_ID)
                ?.takeIf { it.isNotEmpty() }
        }
}

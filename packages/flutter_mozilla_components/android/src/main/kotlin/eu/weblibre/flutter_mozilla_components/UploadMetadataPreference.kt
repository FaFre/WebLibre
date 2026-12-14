/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components

import android.content.Context
import androidx.core.content.edit
import eu.weblibre.flutter_mozilla_components.pigeons.UploadMetadataReviewMode

/**
 * How images picked for upload are reviewed (`TabUploadsMiddleware`).
 *
 * Flutter owns the setting and replicates it here, because the windows that
 * upload are not all Flutter's: a Custom Tab or web app started before (or
 * without) a Flutter engine reads the last value. Same shape as
 * [DownloadLocationPreference].
 *
 * Profile-scoped ([ProfilePrefs.key]): settings live in the profile's own
 * database. Ask when unset, unknown, or read before a profile is committed:
 * the protection is on until the user turns it off.
 */
object UploadMetadataPreference {
    private const val PREF_KEY = "browser.weblibre.uploadMetadataReview"

    fun read(context: Context): UploadMetadataReviewMode {
        val key = ProfilePrefs.key(PREF_KEY) ?: return UploadMetadataReviewMode.ASK
        val stored = ProfilePrefs.of(context).getString(key, null)
        return UploadMetadataReviewMode.entries.firstOrNull { it.name == stored } ?: UploadMetadataReviewMode.ASK
    }

    /**
     * Without a committed profile there is no key to write under; the value is
     * dropped rather than written unscoped. Dart replicates on every start, so
     * the write lands again once a profile is committed.
     */
    fun write(context: Context, mode: UploadMetadataReviewMode) {
        val key = ProfilePrefs.key(PREF_KEY) ?: return
        ProfilePrefs.of(context).edit { putString(key, mode.name) }
    }
}

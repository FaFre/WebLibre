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
package eu.weblibre.flutter_mozilla_components.startup

import android.content.Context
import androidx.core.content.FileProvider
import java.io.File

/**
 * Serves the copies the app takes over of files shared with a queued launch, so
 * the engine can open them.
 *
 * A launch queued during startup carries a copy of its file, because the
 * sender's `content:` grant dies with the process. The engine opens a file
 * another app hands over only as `content:`: Android Components refuses every
 * `file:` load (`GeckoEngineSession.BLOCKED_SCHEMES`, bug 1684761), and
 * GeckoView reads a `content:` URI only when it starts with `%PDF-` and belongs
 * to this app, an exported provider or a grant.
 *
 * Its own subclass, so its manifest entry cannot merge with another library's
 * `FileProvider`. Not exported and never granted: only this app reads it. Its one
 * root is the directory Dart's `BrokeredPayloads` copies into
 * (`res/xml/queued_launch_paths.xml`), so nothing else in the cache or the
 * profile is reachable through it.
 */
class QueuedLaunchFileProvider : FileProvider() {
    companion object {
        private fun authority(context: Context) = "${context.packageName}.queued_launches"

        /**
         * The `content:` URI the engine opens [path] by, or null when [path] is
         * not one of the copies this provider serves.
         *
         * Resolved against the application context: `FileProvider` keeps the
         * roots of the first context it is asked with, and a `ProfileContext`
         * has a cache directory of its own. Dart copies into the application's
         * (`path_provider`'s temporary directory).
         */
        fun contentUriFor(context: Context, path: String): String? {
            val application = context.applicationContext
            return try {
                getUriForFile(application, authority(application), File(path)).toString()
            } catch (_: IllegalArgumentException) {
                null
            }
        }
    }
}

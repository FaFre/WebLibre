/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.settings

import eu.weblibre.flutter_mozilla_components.ProfileContext
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoEngineSettings
import eu.weblibre.flutter_mozilla_components.startup.AtomicJsonFile
import java.io.File
import java.io.IOException
import mozilla.components.support.base.log.logger.Logger

/**
 * The engine settings Dart last sent for a profile: what an engine is created
 * with when no Flutter engine is there to send them (a Custom Tab, a web app, a
 * push). Gecko does not keep them itself, so without these such a start runs on
 * built-in defaults, Secure DNS off among them.
 *
 * A file in the profile's own folder, not its shared preferences: those lie
 * outside it, and deleting or restoring a profile only handles the ones it is
 * told about. These name the user's DNS servers and exceptions.
 */
internal object StoredEngineSettings {
    private const val FILE_NAME = "engine_settings.json"

    private val logger = Logger("StoredEngineSettings")

    internal fun file(context: ProfileContext) = File(context.filesDir, FILE_NAME)

    /** Null when nothing was stored yet, or it cannot be read. */
    fun read(context: ProfileContext): GeckoEngineSettings? =
        (AtomicJsonFile(file(context)).read() as? AtomicJsonFile.Read.Present)
            ?.let { engineSettingsFromJson(it.json) }

    /** Dart sends them on every start; only a change is written. */
    fun write(context: ProfileContext, settings: GeckoEngineSettings) {
        if (read(context) == settings) return
        try {
            AtomicJsonFile(file(context)).write(settings.toJson())
        } catch (e: IOException) {
            logger.error("Could not store the engine settings for the next start", e)
        }
    }
}

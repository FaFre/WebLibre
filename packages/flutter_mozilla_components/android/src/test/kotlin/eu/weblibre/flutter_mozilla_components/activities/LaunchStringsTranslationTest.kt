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
package eu.weblibre.flutter_mozilla_components.activities

import android.content.Context
import android.content.res.Configuration
import eu.weblibre.flutter_mozilla_components.R
import java.util.Locale
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/**
 * The launch window's status panel, [RoutingUnavailableDialog] and the
 * blocked-navigation notice share the `weblibre_launch_*` strings: German
 * has all of them or the screens mix languages (S2, pre-ship run 2026-12-10:
 * the notice's text was German, its "Open in browser" English).
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class LaunchStringsTranslationTest {
    private val context = RuntimeEnvironment.getApplication()

    private fun Context.inLocale(tag: String): Context = createConfigurationContext(
        Configuration(resources.configuration).apply { setLocale(Locale.forLanguageTag(tag)) },
    )

    @Test
    fun `every launch string has its German`() {
        val launchStrings = R.string::class.java.fields.filter { it.name.startsWith("weblibre_launch_") }
        assertTrue(
            launchStrings.any { it.name == "weblibre_launch_action_open_in_browser" },
            "found only ${launchStrings.map { it.name }}",
        )

        val english = context.inLocale("en")
        val german = context.inLocale("de")
        val untranslated = launchStrings
            .filter { field ->
                val id = field.getInt(null)
                german.getString(id) == english.getString(id)
            }
            .map { it.name }

        assertEquals(emptyList(), untranslated)
    }
}

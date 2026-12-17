/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.api

import eu.weblibre.flutter_mozilla_components.Components
import eu.weblibre.flutter_mozilla_components.GlobalComponents
import eu.weblibre.flutter_mozilla_components.components.Core
import eu.weblibre.flutter_mozilla_components.components.UseCases
import eu.weblibre.flutter_mozilla_components.pigeons.BounceTrackingProtectionMode
import eu.weblibre.flutter_mozilla_components.pigeons.ContentBlocking
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoEngineSettings
import eu.weblibre.flutter_mozilla_components.pigeons.QueryParameterStripping
import kotlin.test.assertEquals
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.concept.engine.DefaultSettings
import mozilla.components.concept.engine.Engine
import mozilla.components.concept.engine.EngineSession
import mozilla.components.concept.engine.EngineSession.TrackingProtectionPolicy
import mozilla.components.feature.session.SessionUseCases
import mozilla.components.feature.session.SettingsUseCases
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.mock
import org.mockito.Mockito.`when`
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Bounce tracking protection changed in the settings, with the browser running. */
@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class BounceTrackingChangeTest {
    private val running = DefaultSettings(trackingProtectionPolicy = TrackingProtectionPolicy.strict())

    @Before
    fun setUp() {
        val store = BrowserStore()
        val engine = mock(Engine::class.java)
        `when`(engine.settings).thenReturn(running)
        val core = mock(Core::class.java)
        `when`(core.store).thenReturn(store)
        `when`(core.engine).thenReturn(engine)
        `when`(core.engineSettings)
            .thenReturn(DefaultSettings(trackingProtectionPolicy = TrackingProtectionPolicy.strict()))
        val useCases = mock(UseCases::class.java)
        `when`(useCases.settingsUseCases).thenReturn(SettingsUseCases(engine, store))
        `when`(useCases.sessionUseCases).thenReturn(SessionUseCases(store))
        val components = mock(Components::class.java)
        `when`(components.core).thenReturn(core)
        `when`(components.useCases).thenReturn(useCases)
        setComponents(components)
    }

    @After
    fun tearDown() = setComponents(null)

    private fun setComponents(components: Components?) {
        GlobalComponents::class.java.getDeclaredField("_components").apply { isAccessible = true }
            .set(GlobalComponents, components)
    }

    @Test
    fun `reaches the running engine, not only the next start`() {
        // As Dart sends it when only this setting changes.
        GeckoEngineSettingsApiImpl().updateRuntimeSettings(
            GeckoEngineSettings(
                contentBlocking = ContentBlocking(
                    queryParameterStripping = QueryParameterStripping.ENABLED,
                    queryParameterStrippingAllowList = "",
                    queryParameterStrippingStripList = "",
                    bounceTrackingProtectionMode = BounceTrackingProtectionMode.DISABLED,
                ),
            ),
        )

        assertEquals(
            EngineSession.BounceTrackingProtectionMode.DISABLED,
            running.trackingProtectionPolicy?.bounceTrackingProtectionMode,
        )
    }
}

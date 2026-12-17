/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.settings

import android.content.Context
import eu.weblibre.flutter_mozilla_components.Components
import eu.weblibre.flutter_mozilla_components.GlobalComponents
import eu.weblibre.flutter_mozilla_components.NoopBinaryMessenger
import eu.weblibre.flutter_mozilla_components.ProfileContext
import eu.weblibre.flutter_mozilla_components.components.Core
import eu.weblibre.flutter_mozilla_components.pigeons.BounceTrackingProtectionMode
import eu.weblibre.flutter_mozilla_components.pigeons.BrowserExtensionEvents
import eu.weblibre.flutter_mozilla_components.pigeons.ColorScheme
import eu.weblibre.flutter_mozilla_components.pigeons.ContentBlocking
import eu.weblibre.flutter_mozilla_components.pigeons.CustomCookiePolicy
import eu.weblibre.flutter_mozilla_components.pigeons.DohSettings
import eu.weblibre.flutter_mozilla_components.pigeons.DohSettingsMode
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoEngineSettings
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoStateEvents
import eu.weblibre.flutter_mozilla_components.pigeons.HttpsOnlyMode
import eu.weblibre.flutter_mozilla_components.pigeons.QueryParameterStripping
import eu.weblibre.flutter_mozilla_components.pigeons.TrackingProtectionPolicy
import eu.weblibre.flutter_mozilla_components.pigeons.TrackingScope
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import mozilla.components.concept.engine.Engine
import mozilla.components.concept.engine.EngineSession
import org.junit.After
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.mock
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/**
 * The engine settings a start without Flutter runs on: a Custom Tab, a web app
 * or a push creates the engine with nobody there to send them.
 */
@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class StoredEngineSettingsTest {
    private val application: Context = RuntimeEnvironment.getApplication()

    private fun profile(dirName: String) = ProfileContext(application, "profiles/$dirName")

    /** Every field set, none to what the engine would do anyway. */
    private val everything = GeckoEngineSettings(
        javascriptEnabled = false,
        trackingProtectionPolicy = TrackingProtectionPolicy.CUSTOM,
        httpsOnlyMode = HttpsOnlyMode.PRIVATE_ONLY,
        globalPrivacyControlEnabled = false,
        preferredColorScheme = ColorScheme.LIGHT,
        userAgent = "Custom/1.0",
        contentBlocking = ContentBlocking(
            queryParameterStripping = QueryParameterStripping.PRIVATE_ONLY,
            queryParameterStrippingAllowList = "kept",
            queryParameterStrippingStripList = "fbclid gclid",
            bounceTrackingProtectionMode = BounceTrackingProtectionMode.ENABLED_DRY_RUN,
        ),
        enterpriseRootsEnabled = true,
        dohSettings = DohSettings(
            dohSettingsMode = DohSettingsMode.MAX,
            dohProviderUrl = "https://doh.example/query",
            dohDefaultProviderUrl = "https://default.example/query",
            dohExceptionsList = listOf("lan.example"),
        ),
        fingerprintingProtectionOverrides = "+AllTargets",
        locales = listOf("de-DE", "en"),
        useContentBlockingDatabase = false,
        blockCookies = true,
        customCookiePolicy = CustomCookiePolicy.THIRD_PARTY,
        blockTrackingContent = false,
        trackingContentScope = TrackingScope.PRIVATE_ONLY,
        blockCryptominers = false,
        blockFingerprinters = false,
        blockRedirectTrackers = false,
        blockSuspectedFingerprinters = true,
        suspectedFingerprintersScope = TrackingScope.ALL,
        allowListBaseline = false,
        allowListConvenience = true,
        blockAdsAnalyticsSocialTrackers = false,
        webFontsEnabled = false,
        automaticFontSizeAdjustment = false,
        // A whole number: JSON has no type of its own for a double.
        fontSizeFactor = 2.0,
        fontInflationEnabled = false,
        displayDensityOverride = 2.5,
        screenWidthOverride = 1080,
        screenHeightOverride = 1920,
        inputAutoZoomEnabled = false,
        forceUserScalableContent = true,
        fissionEnabled = false,
        isolatedProcessEnabled = true,
        appZygoteProcessEnabled = true,
        extensionsWebAPIEnabled = false,
        lnaBlocking = true,
        lnaBlockTrackers = true,
        lnaEnabled = true,
    )

    @After
    fun tearDown() {
        GlobalComponents.startupSettings = null
    }

    @Test
    fun `every setting reads back`() {
        // Fails for a field added later until it is in this test, and then until
        // it is stored.
        assertFalse(everything.toList().any { it == null }, "a setting this test does not cover")
        val context = profile("stored")

        StoredEngineSettings.write(context, everything)

        assertEquals(everything, StoredEngineSettings.read(context))
    }

    @Test
    fun `one profile's settings do not reach another`() {
        StoredEngineSettings.write(profile("first"), everything)

        assertNull(StoredEngineSettings.read(profile("second")))
    }

    @Test
    fun `they go with the profile's folder`() {
        // What deletes or replaces a profile handles its folder, and of its
        // shared preferences only those on a list.
        val context = profile("deleted")
        StoredEngineSettings.write(context, everything)

        File(application.filesDir, "profiles/deleted").deleteRecursively()

        assertNull(StoredEngineSettings.read(profile("deleted")))
        val preferences = File(application.applicationInfo.dataDir, "shared_prefs").listFiles().orEmpty()
        assertEquals(emptyList(), preferences.filter { "doh.example" in it.readText() })
    }

    @Test
    fun `settings that did not change are not written again`() {
        val context = profile("unchanged")
        StoredEngineSettings.write(context, everything)
        StoredEngineSettings.file(context).setLastModified(1_000)

        StoredEngineSettings.write(context, everything)
        assertEquals(1_000, StoredEngineSettings.file(context).lastModified())

        StoredEngineSettings.write(context, everything.copy(javascriptEnabled = true))
        assertEquals(true, StoredEngineSettings.read(context)?.javascriptEnabled)
    }

    @Test
    fun `what another version stored leaves the engine's defaults where it cannot be read`() {
        val context = profile("other-version")
        StoredEngineSettings.file(context).writeText(
            """{"javascriptEnabled":false,"httpsOnlyMode":"GONE","dohSettings":{"dohSettingsMode":"MAX"},"new":1}""",
        )

        assertEquals(
            GeckoEngineSettings(javascriptEnabled = false),
            StoredEngineSettings.read(context),
        )
    }

    @Test
    fun `damaged settings count as none`() {
        val context = profile("damaged")
        StoredEngineSettings.file(context).writeText("{\"javascriptEnabled\":")

        assertNull(StoredEngineSettings.read(context))
    }

    /** The settings `Core` hands the engine it creates. */
    private fun createdWith(settings: GeckoEngineSettings?) = NoopBinaryMessenger().let { messenger ->
        GlobalComponents.startupSettings = settings
        Core(
            application,
            mock(Components::class.java),
            GeckoStateEvents(messenger),
            BrowserExtensionEvents(messenger),
        ).engineSettings
    }

    @Test
    fun `the engine is created with the user's settings`() {
        val created = createdWith(everything)

        assertEquals(Engine.DohSettingsMode.MAX, created.dohSettingsMode)
        assertEquals("https://doh.example/query", created.dohProviderUrl)
        assertEquals(listOf("lan.example"), created.dohExceptionsList)
        assertFalse(created.javascriptEnabled)
        assertEquals(Engine.HttpsOnlyMode.ENABLED_PRIVATE_ONLY, created.httpsOnlyMode)
        assertEquals("Custom/1.0", created.userAgentString)
        assertEquals(true, created.lnaBlockingEnabled)
        assertEquals("+AllTargets", created.fingerprintingProtectionOverrides)
        assertEquals(
            EngineSession.BounceTrackingProtectionMode.ENABLED_DRY_RUN,
            created.trackingProtectionPolicy?.bounceTrackingProtectionMode,
        )
    }

    @Test
    fun `without stored settings the defaults stand`() {
        val created = createdWith(null)

        assertEquals(true, created.javascriptEnabled)
        assertEquals(Engine.HttpsOnlyMode.ENABLED, created.httpsOnlyMode)
    }
}

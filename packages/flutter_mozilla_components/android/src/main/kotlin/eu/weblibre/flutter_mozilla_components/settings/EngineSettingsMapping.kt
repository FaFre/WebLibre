/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.settings

import eu.weblibre.flutter_mozilla_components.pigeons.BounceTrackingProtectionMode as PigeonBounceTrackingProtectionMode
import eu.weblibre.flutter_mozilla_components.pigeons.ColorScheme
import eu.weblibre.flutter_mozilla_components.pigeons.CustomCookiePolicy
import eu.weblibre.flutter_mozilla_components.pigeons.DohSettingsMode
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoEngineSettings
import eu.weblibre.flutter_mozilla_components.pigeons.HttpsOnlyMode
import eu.weblibre.flutter_mozilla_components.pigeons.QueryParameterStripping
import eu.weblibre.flutter_mozilla_components.pigeons.TrackingProtectionPolicy as PigeonTrackingProtectionPolicy
import eu.weblibre.flutter_mozilla_components.pigeons.TrackingScope
import mozilla.components.concept.engine.DefaultSettings
import mozilla.components.concept.engine.Engine
import mozilla.components.concept.engine.EngineSession
import mozilla.components.concept.engine.EngineSession.TrackingProtectionPolicy
import mozilla.components.concept.engine.EngineSession.TrackingProtectionPolicy.CookiePolicy
import mozilla.components.concept.engine.EngineSession.TrackingProtectionPolicy.TrackingCategory
import mozilla.components.concept.engine.mediaquery.PreferredColorScheme

internal fun PigeonBounceTrackingProtectionMode.toEngineBounceTrackingProtectionMode():
    EngineSession.BounceTrackingProtectionMode =
    when (this) {
        PigeonBounceTrackingProtectionMode.ENABLED ->
            EngineSession.BounceTrackingProtectionMode.ENABLED
        PigeonBounceTrackingProtectionMode.DISABLED ->
            EngineSession.BounceTrackingProtectionMode.DISABLED
        PigeonBounceTrackingProtectionMode.ENABLED_STANDBY ->
            EngineSession.BounceTrackingProtectionMode.ENABLED_STANDBY
        PigeonBounceTrackingProtectionMode.ENABLED_DRY_RUN ->
            EngineSession.BounceTrackingProtectionMode.ENABLED_DRY_RUN
    }

internal fun TrackingProtectionPolicy.withBounceTrackingProtectionMode(
    bounceTrackingProtectionMode: PigeonBounceTrackingProtectionMode,
): TrackingProtectionPolicy {
    val updatedPolicy = TrackingProtectionPolicy.select(
        trackingCategories = trackingCategories,
        cookiePolicy = cookiePolicy,
        cookiePolicyPrivateMode = cookiePolicyPrivateMode,
        strictSocialTrackingProtection = strictSocialTrackingProtection,
        cookiePurging = cookiePurging,
        bounceTrackingProtectionMode =
            bounceTrackingProtectionMode.toEngineBounceTrackingProtectionMode(),
        allowListBaselineTrackingProtection = allowListBaselineTrackingProtection,
        allowListConvenienceTrackingProtection = allowListConvenienceTrackingProtection,
    )

    return when {
        useForPrivateSessions && !useForRegularSessions -> updatedPolicy.forPrivateSessionsOnly()
        !useForPrivateSessions && useForRegularSessions -> updatedPolicy.forRegularSessionsOnly()
        else -> updatedPolicy
    }
}

/**
 * Updates fingerprinting protection settings based on the tracking protection policy.
 * For CUSTOM mode, uses the settings from GeckoEngineSettings to determine the behavior.
 */
private fun DefaultSettings.updateFingerprintingProtection(
    trackingProtectionPolicy: PigeonTrackingProtectionPolicy,
    settings: GeckoEngineSettings? = null
) {
    when(trackingProtectionPolicy) {
        PigeonTrackingProtectionPolicy.STRICT -> {
            fingerprintingProtection = true
            fingerprintingProtectionPrivateBrowsing = true
        }
        PigeonTrackingProtectionPolicy.RECOMMENDED -> {
            fingerprintingProtection = false
            fingerprintingProtectionPrivateBrowsing = true
        }
        PigeonTrackingProtectionPolicy.CUSTOM -> {
            // Handle suspected fingerprinters (separate from FINGERPRINTING category)
            if (settings?.blockSuspectedFingerprinters == true) {
                when (settings.suspectedFingerprintersScope) {
                    TrackingScope.ALL -> {
                        fingerprintingProtection = true
                        fingerprintingProtectionPrivateBrowsing = true
                    }
                    TrackingScope.PRIVATE_ONLY, null -> {
                        fingerprintingProtection = false
                        fingerprintingProtectionPrivateBrowsing = true
                    }
                }
            } else {
                fingerprintingProtection = false
                fingerprintingProtectionPrivateBrowsing = false
            }
        }
        PigeonTrackingProtectionPolicy.NONE -> {
            fingerprintingProtection = false
            fingerprintingProtectionPrivateBrowsing = false
        }
    }
}

/**
 * Creates a custom tracking protection policy based on user settings.
 */
private fun createCustomTrackingProtectionPolicy(settings: GeckoEngineSettings): TrackingProtectionPolicy {
    val categories = mutableListOf<TrackingCategory>()

    if (settings.blockAdsAnalyticsSocialTrackers != false) {
        categories.add(TrackingCategory.AD)
        categories.add(TrackingCategory.ANALYTICS)
        categories.add(TrackingCategory.SOCIAL)
        categories.add(TrackingCategory.MOZILLA_SOCIAL)
    }

    // Add configurable categories
    if (settings.blockTrackingContent == true) {
        categories.add(TrackingCategory.SCRIPTS_AND_SUB_RESOURCES)
    }

    if (settings.blockFingerprinters == true) {
        categories.add(TrackingCategory.FINGERPRINTING)
    }

    if (settings.blockCryptominers == true) {
        categories.add(TrackingCategory.CRYPTOMINING)
    }

    // Determine cookie policy
    val cookiePolicy = if (settings.blockCookies != true) {
        CookiePolicy.ACCEPT_ALL
    } else {
        when (settings.customCookiePolicy) {
            CustomCookiePolicy.TOTAL_PROTECTION -> CookiePolicy.ACCEPT_FIRST_PARTY_AND_ISOLATE_OTHERS
            CustomCookiePolicy.CROSS_SITE_TRACKERS -> CookiePolicy.ACCEPT_NON_TRACKERS
            CustomCookiePolicy.UNVISITED -> CookiePolicy.ACCEPT_VISITED
            CustomCookiePolicy.THIRD_PARTY -> CookiePolicy.ACCEPT_ONLY_FIRST_PARTY
            CustomCookiePolicy.ALL_COOKIES -> CookiePolicy.ACCEPT_NONE
            null -> CookiePolicy.ACCEPT_FIRST_PARTY_AND_ISOLATE_OTHERS // default
        }
    }

    // Build policy
    val policy = TrackingProtectionPolicy.select(
        trackingCategories = categories.toTypedArray(),
        cookiePolicy = cookiePolicy,
        cookiePurging = settings.blockRedirectTrackers ?: true,
        strictSocialTrackingProtection = settings.blockTrackingContent ?: true,
        allowListBaselineTrackingProtection = settings.allowListBaseline ?: true,
        allowListConvenienceTrackingProtection = settings.allowListConvenience ?: false,
    )

    // Apply scope for tracking content
    return if (settings.trackingContentScope == TrackingScope.PRIVATE_ONLY) {
        policy.forPrivateSessionsOnly()
    } else {
        policy
    }
}

/**
 * Writes the values [settings] carries into these defaults, leaving those it
 * does not (null) as they are.
 *
 * For the settings an engine is created with (`Core.engineSettings`), and for
 * every later change Dart sends (`GeckoEngineSettingsApi`), so both read a
 * setting the same way.
 */
internal fun DefaultSettings.applySettings(settings: GeckoEngineSettings) {
    if(settings.javascriptEnabled != null) {
        javascriptEnabled = settings.javascriptEnabled;
    }
    if(settings.trackingProtectionPolicy != null) {
        trackingProtectionPolicy = when(settings.trackingProtectionPolicy) {
            PigeonTrackingProtectionPolicy.NONE -> TrackingProtectionPolicy.none()
            PigeonTrackingProtectionPolicy.RECOMMENDED -> TrackingProtectionPolicy.recommended()
            PigeonTrackingProtectionPolicy.STRICT -> TrackingProtectionPolicy.strict()
            PigeonTrackingProtectionPolicy.CUSTOM -> createCustomTrackingProtectionPolicy(settings)
        }

        updateFingerprintingProtection(settings.trackingProtectionPolicy, settings)
    }
    if(settings.httpsOnlyMode != null) {
        httpsOnlyMode = when(settings.httpsOnlyMode) {
            HttpsOnlyMode.DISABLED -> Engine.HttpsOnlyMode.DISABLED
            HttpsOnlyMode.PRIVATE_ONLY -> Engine.HttpsOnlyMode.ENABLED_PRIVATE_ONLY
            HttpsOnlyMode.ENABLED -> Engine.HttpsOnlyMode.ENABLED
        }
    }
    if(settings.globalPrivacyControlEnabled != null) {
        globalPrivacyControlEnabled = settings.globalPrivacyControlEnabled;
    }
    if(settings.preferredColorScheme != null) {
        preferredColorScheme = when(settings.preferredColorScheme) {
            ColorScheme.SYSTEM -> PreferredColorScheme.System
            ColorScheme.LIGHT -> PreferredColorScheme.Light
            ColorScheme.DARK -> PreferredColorScheme.Dark
        }
    }
    if(settings.userAgent != null) {
        // A blank string must be treated the same as "unset": GeckoView's
        // userAgentOverride treats any non-null value (including "") as
        // authoritative and permanently overrides desktop-mode's UA, so an
        // empty override can never reach the engine.
        userAgentString = settings.userAgent.takeIf { it.isNotBlank() };
    }
    if(settings.contentBlocking != null) {
        queryParameterStripping = when(settings.contentBlocking.queryParameterStripping) {
            QueryParameterStripping.ENABLED -> true
            QueryParameterStripping.DISABLED -> false
            QueryParameterStripping.PRIVATE_ONLY -> false
        }
        queryParameterStrippingPrivateBrowsing = when(settings.contentBlocking.queryParameterStripping) {
            QueryParameterStripping.ENABLED -> true
            QueryParameterStripping.DISABLED -> false
            QueryParameterStripping.PRIVATE_ONLY -> true
        }
        queryParameterStrippingAllowList = settings.contentBlocking.queryParameterStrippingAllowList
        queryParameterStrippingStripList = settings.contentBlocking.queryParameterStrippingStripList
        trackingProtectionPolicy =
            (trackingProtectionPolicy
                ?: TrackingProtectionPolicy.select()).withBounceTrackingProtectionMode(
                settings.contentBlocking.bounceTrackingProtectionMode,
            )
    }
    if(settings.enterpriseRootsEnabled != null) {
        enterpriseRootsEnabled = settings.enterpriseRootsEnabled;
    }
    if(settings.dohSettings != null) {
        dohSettingsMode = when(settings.dohSettings.dohSettingsMode) {
            DohSettingsMode.GECKO_DEFAULT -> Engine.DohSettingsMode.DEFAULT
            DohSettingsMode.INCREASED -> Engine.DohSettingsMode.INCREASED
            DohSettingsMode.MAX -> Engine.DohSettingsMode.MAX
            DohSettingsMode.OFF -> Engine.DohSettingsMode.OFF
        }
        dohProviderUrl = settings.dohSettings.dohProviderUrl
        dohDefaultProviderUrl = settings.dohSettings.dohDefaultProviderUrl
        dohExceptionsList = settings.dohSettings.dohExceptionsList
    }
    if(settings.fingerprintingProtectionOverrides != null) {
        fingerprintingProtectionOverrides = settings.fingerprintingProtectionOverrides
    }

    // Web Content Settings
    if(settings.webFontsEnabled != null) {
        webFontsEnabled = settings.webFontsEnabled
    }
    if(settings.automaticFontSizeAdjustment != null) {
        automaticFontSizeAdjustment = settings.automaticFontSizeAdjustment
    }
    if(settings.fontSizeFactor != null && settings.automaticFontSizeAdjustment != true) {
        fontSizeFactor = settings.fontSizeFactor.toFloat()
    }
    if(settings.fontInflationEnabled != null && settings.automaticFontSizeAdjustment != true) {
        fontInflationEnabled = settings.fontInflationEnabled
    }
    if(settings.forceUserScalableContent != null) {
        forceUserScalableContent = settings.forceUserScalableContent
    }

    // LNA Settings
    if(settings.lnaBlocking != null) {
        lnaBlockingEnabled = settings.lnaBlocking
    }
    if(settings.lnaBlockTrackers != null) {
        lnaTrackerBlockingEnabled = settings.lnaBlockTrackers
    }
    if(settings.lnaEnabled != null) {
        lnaFeatureEnabled = settings.lnaEnabled
    }
}

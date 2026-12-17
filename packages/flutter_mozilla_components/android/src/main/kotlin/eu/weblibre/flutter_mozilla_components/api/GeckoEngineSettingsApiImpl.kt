/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.api

import android.content.Context
import eu.weblibre.flutter_mozilla_components.UploadMetadataPreference
import eu.weblibre.flutter_mozilla_components.AppLocalePreference
import eu.weblibre.flutter_mozilla_components.ColorSchemePreference
import eu.weblibre.flutter_mozilla_components.DownloadManagerPreference
import eu.weblibre.flutter_mozilla_components.GlobalComponents
import eu.weblibre.flutter_mozilla_components.feature.ReaderViewAppearanceFeature
import eu.weblibre.flutter_mozilla_components.history.HistoryExclusions
import eu.weblibre.flutter_mozilla_components.settings.StoredEngineSettings
import eu.weblibre.flutter_mozilla_components.settings.applySettings
import eu.weblibre.flutter_mozilla_components.pigeons.UploadMetadataReviewMode
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoEngineSettings
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoEngineSettingsApi
import eu.weblibre.flutter_mozilla_components.pigeons.HistoryExclusionReadOrder
import eu.weblibre.flutter_mozilla_components.pigeons.PreferredDownloadManager
import eu.weblibre.flutter_mozilla_components.pigeons.PullToRefreshSettings
import mozilla.components.browser.state.action.ContentAction
import mozilla.components.browser.state.action.DefaultDesktopModeAction

/**
 * Implementation of GeckoEngineSettingsApi that manages engine-specific settings
 */
class GeckoEngineSettingsApiImpl(
    private val applicationContext: Context? = null,
) : GeckoEngineSettingsApi {
    companion object {
        private const val TAG = "GeckoEngineSettingsApi"
    }

    private val components by lazy {
        requireNotNull(GlobalComponents.components) { "Components not initialized" }
    }

    override fun setDefaultSettings(settings: GeckoEngineSettings) {
        components.core.engineSettings.applySettings(settings)

        // The two the engine's own settings do not carry.
        if(settings.locales != null) {
            components.core.runtime.settings.locales = settings.locales.toTypedArray()
        }
        if(settings.inputAutoZoomEnabled != null) {
            components.core.runtime.settings.inputAutoZoomEnabled = settings.inputAutoZoomEnabled
        }
    }

    override fun updateRuntimeSettings(settings: GeckoEngineSettings) {
        //First parse and set default values
        setDefaultSettings(settings);

        var reloadSession = false
        var reloadAllTabs = false

        //Then copy default settings into runtime
        if(settings.javascriptEnabled != null) {
            components.core.engine.settings.javascriptEnabled = components.core.engineSettings.javascriptEnabled
            reloadSession = true
        }
        // The policy also carries the bounce tracking mode, which arrives as part
        // of contentBlocking and on its own when only that setting changes.
        if(settings.trackingProtectionPolicy != null || settings.contentBlocking != null) {
            components.useCases.settingsUseCases.updateTrackingProtection(components.core.engineSettings.trackingProtectionPolicy!!)
        }
        if(settings.trackingProtectionPolicy != null) {
            components.core.engine.settings.fingerprintingProtection = components.core.engineSettings.fingerprintingProtection
            components.core.engine.settings.fingerprintingProtectionPrivateBrowsing = components.core.engineSettings.fingerprintingProtectionPrivateBrowsing
            reloadSession = true
        }
        if(settings.httpsOnlyMode != null) {
            components.core.engine.settings.httpsOnlyMode = components.core.engineSettings.httpsOnlyMode
        }
        if(settings.globalPrivacyControlEnabled != null) {
            components.core.engine.settings.globalPrivacyControlEnabled = components.core.engineSettings.globalPrivacyControlEnabled
        }
        if(settings.preferredColorScheme != null) {
            components.core.engine.settings.preferredColorScheme = components.core.engineSettings.preferredColorScheme
            // Persist so cold-started Custom Tab / PWA sessions resolve the right
            // scheme before Flutter runs. Only the app theme sends a scheme: the
            // app's full engine settings push (also routed through here at startup)
            // always leaves it null. See issues #436, #657.
            components.core.engineSettings.preferredColorScheme?.let { scheme ->
                ColorSchemePreference.write(components.core.prefs, scheme)
            }
            // Reload every loaded tab, not just the selected one: preferredColorScheme
            // is applied to the shared GeckoRuntime, but a background tab's content
            // process won't repaint with the new prefers-color-scheme until it's
            // reloaded or renavigated. See issue #454.
            reloadAllTabs = true
        }
        if(settings.userAgent != null) {
            components.core.engine.settings.userAgentString = components.core.engineSettings.userAgentString
            reloadSession = true
        }
        if(settings.contentBlocking != null) {
            components.core.engine.settings.queryParameterStripping = components.core.engineSettings.queryParameterStripping
            components.core.engine.settings.queryParameterStrippingPrivateBrowsing = components.core.engineSettings.queryParameterStrippingPrivateBrowsing
            components.core.engine.settings.queryParameterStrippingAllowList = components.core.engineSettings.queryParameterStrippingAllowList
            components.core.engine.settings.queryParameterStrippingStripList = components.core.engineSettings.queryParameterStrippingStripList
            reloadSession = true
        }
        if(settings.enterpriseRootsEnabled != null) {
            components.core.engine.settings.enterpriseRootsEnabled = components.core.engineSettings.enterpriseRootsEnabled
            reloadSession = true
        }
        if(settings.dohSettings != null) {
            components.core.engine.settings.dohSettingsMode = components.core.engineSettings.dohSettingsMode
            components.core.engine.settings.dohProviderUrl = components.core.engineSettings.dohProviderUrl
            components.core.engine.settings.dohDefaultProviderUrl = components.core.engineSettings.dohDefaultProviderUrl
            components.core.engine.settings.dohExceptionsList = components.core.engineSettings.dohExceptionsList
        }
        if(settings.fingerprintingProtectionOverrides != null) {
            components.core.engine.settings.fingerprintingProtectionOverrides = components.core.engineSettings.fingerprintingProtectionOverrides
        }

        // Web Content runtime settings
        if(settings.webFontsEnabled != null) {
            components.core.engine.settings.webFontsEnabled = components.core.engineSettings.webFontsEnabled
            reloadSession = true
        }
        if(settings.automaticFontSizeAdjustment != null) {
            components.core.engine.settings.automaticFontSizeAdjustment = components.core.engineSettings.automaticFontSizeAdjustment
        }
        if(settings.fontSizeFactor != null) {
            components.core.engine.settings.fontSizeFactor = components.core.engineSettings.fontSizeFactor
            reloadSession = true
        }
        if(settings.fontInflationEnabled != null) {
            components.core.engine.settings.fontInflationEnabled = components.core.engineSettings.fontInflationEnabled
            reloadSession = true
        }
        if(settings.forceUserScalableContent != null) {
            components.core.engine.settings.forceUserScalableContent = components.core.engineSettings.forceUserScalableContent
        }
        // LNA settings
        if(settings.lnaEnabled != null) {
            components.core.engine.settings.lnaFeatureEnabled = components.core.engineSettings.lnaFeatureEnabled
            reloadSession = true
        }
        if(settings.lnaBlocking != null) {
            components.core.engine.settings.lnaBlockingEnabled = components.core.engineSettings.lnaBlockingEnabled
            reloadSession = true
        }
        if(settings.lnaBlockTrackers != null) {
            components.core.engine.settings.lnaTrackerBlockingEnabled = components.core.engineSettings.lnaTrackerBlockingEnabled
            reloadSession = true
        }

        if (reloadAllTabs) {
            components.core.store.state.tabs.forEach { tab ->
                if (tab.engineState.engineSession != null) {
                    components.useCases.sessionUseCases.reload(tab.id)
                }
            }
        } else if (reloadSession) {
            components.useCases.sessionUseCases.reload()
        }
    }

    override fun storeSettingsForStart(settings: GeckoEngineSettings) {
        StoredEngineSettings.write(components.profileApplicationContext, settings)
    }

    override fun setPullToRefreshSettings(settings: PullToRefreshSettings) {
        // Through GlobalComponents, which also mirrors the values to the current
        // profile's native-readable store, for the window a cold start puts on
        // screen before this call arrives (see BrowserSettingsPreferences).
        GlobalComponents.setPullToRefreshSettings(settings)
    }

    override fun setAppLocale(languageTag: String?) {
        val context = applicationContext ?: return
        AppLocalePreference.write(context, languageTag)
    }

    override fun setScreenshotProtectionEnabled(enabled: Boolean) {
        GlobalComponents.screenshotProtectionEnabled = enabled
    }

    override fun setAllowPrivateTabScreenshots(allow: Boolean) {
        GlobalComponents.allowPrivateTabScreenshots = allow
    }

    override fun setUploadMetadataReviewMode(mode: UploadMetadataReviewMode) {
        val context = applicationContext ?: return
        UploadMetadataPreference.write(context, mode)
    }

    override fun setUseExternalDownloadManager(enabled: Boolean) {
        GlobalComponents.useExternalDownloadManager = enabled
    }

    override fun getUseExternalDownloadManager(): Boolean {
        return GlobalComponents.useExternalDownloadManager
    }

    override fun getPreferredDownloadManager(): PreferredDownloadManager? {
        val context = applicationContext ?: return null
        val choice = DownloadManagerPreference.read(context) ?: return null

        return PreferredDownloadManager(
            packageName = choice.packageName,
            label = DownloadManagerPreference.label(context, choice),
            isThisApp = DownloadManagerPreference.isThisApp(context, choice),
        )
    }

    override fun clearPreferredDownloadManager() {
        val context = applicationContext ?: return
        DownloadManagerPreference.clear(context)
    }

    override fun setGlobalDesktopMode(enable: Boolean, applyToExistingTabs: Boolean) {
        val store = components.core.store

        // Updates BrowserState.desktopMode, the browser-wide default applied to
        // newly created tabs/engine sessions.
        store.dispatch(DefaultDesktopModeAction.DesktopModeUpdated(enable))

        // Only an explicit user toggle should rewrite existing tabs. Skipping this
        // on the initial replication fire (startup / service rebuild) avoids
        // clobbering per-tab desktop/mobile overrides and reloading loaded tabs.
        if (!applyToExistingTabs) {
            return
        }

        // Apply the new value to all existing regular tabs so the change takes
        // effect immediately instead of only on tabs opened afterwards.
        store.state.tabs.forEach { tab ->
            if (tab.content.desktopMode == enable) return@forEach

            if (tab.engineState.engineSession != null) {
                // Loaded tab: toggle the engine session's desktop mode and reload
                // it so the page re-renders with the new user agent / viewport.
                components.useCases.sessionUseCases.requestDesktopSite(enable, tab.id)
            } else {
                // Suspended tab (no engine session yet): only update the content
                // state so the value is applied when the tab is next loaded,
                // without force-creating a session and waking the tab now.
                store.dispatch(ContentAction.UpdateTabDesktopMode(tab.id, enable))
            }
        }
    }

    override fun setReaderViewPureBlack(enabled: Boolean) {
        // Push to every tab whose reader view is currently active so the change
        // applies live, without depending on a single tracked session.
        val activeReaderSessions = components.core.store.state.tabs
            .filter { it.readerState.active }
            .mapNotNull { it.engineState.engineSession }

        ReaderViewAppearanceFeature.setPureBlack(
            enabled,
            components.core.prefs,
            activeReaderSessions,
        )
    }

    override fun setHistoryExclusions(
        excludedTabIds: List<String>,
        knownTabIds: List<String>,
        excludedContextIds: List<String>,
        excludedContainerIds: List<String>,
        order: HistoryExclusionReadOrder,
    ) {
        HistoryExclusions.update(
            context = applicationContext,
            excludedTabIds = excludedTabIds,
            knownTabIds = knownTabIds,
            excludedContextIds = excludedContextIds,
            excludedContainerIds = excludedContainerIds,
            order = order,
        )
    }
}

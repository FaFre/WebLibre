/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.settings

import eu.weblibre.flutter_mozilla_components.pigeons.ContentBlocking
import eu.weblibre.flutter_mozilla_components.pigeons.DohSettings
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoEngineSettings
import org.json.JSONArray
import org.json.JSONObject

/**
 * [GeckoEngineSettings] as stored between starts ([StoredEngineSettings]).
 *
 * By name, not through Pigeon's own codec: that one is positional, so a field
 * added by an update would shift every value after it, in what an older version
 * stored. Here an unknown or missing value reads as null, which leaves the
 * engine's default alone.
 */
internal fun GeckoEngineSettings.toJson(): JSONObject = JSONObject()
    .putOpt("javascriptEnabled", javascriptEnabled)
    .putOpt("trackingProtectionPolicy", trackingProtectionPolicy?.name)
    .putOpt("httpsOnlyMode", httpsOnlyMode?.name)
    .putOpt("globalPrivacyControlEnabled", globalPrivacyControlEnabled)
    .putOpt("preferredColorScheme", preferredColorScheme?.name)
    .putOpt("userAgent", userAgent)
    .putOpt("contentBlocking", contentBlocking?.toJson())
    .putOpt("enterpriseRootsEnabled", enterpriseRootsEnabled)
    .putOpt("dohSettings", dohSettings?.toJson())
    .putOpt("fingerprintingProtectionOverrides", fingerprintingProtectionOverrides)
    .putOpt("locales", locales?.let(::JSONArray))
    .putOpt("useContentBlockingDatabase", useContentBlockingDatabase)
    .putOpt("blockCookies", blockCookies)
    .putOpt("customCookiePolicy", customCookiePolicy?.name)
    .putOpt("blockTrackingContent", blockTrackingContent)
    .putOpt("trackingContentScope", trackingContentScope?.name)
    .putOpt("blockCryptominers", blockCryptominers)
    .putOpt("blockFingerprinters", blockFingerprinters)
    .putOpt("blockRedirectTrackers", blockRedirectTrackers)
    .putOpt("blockSuspectedFingerprinters", blockSuspectedFingerprinters)
    .putOpt("suspectedFingerprintersScope", suspectedFingerprintersScope?.name)
    .putOpt("allowListBaseline", allowListBaseline)
    .putOpt("allowListConvenience", allowListConvenience)
    .putOpt("blockAdsAnalyticsSocialTrackers", blockAdsAnalyticsSocialTrackers)
    .putOpt("webFontsEnabled", webFontsEnabled)
    .putOpt("automaticFontSizeAdjustment", automaticFontSizeAdjustment)
    .putOpt("fontSizeFactor", fontSizeFactor)
    .putOpt("fontInflationEnabled", fontInflationEnabled)
    .putOpt("displayDensityOverride", displayDensityOverride)
    .putOpt("screenWidthOverride", screenWidthOverride)
    .putOpt("screenHeightOverride", screenHeightOverride)
    .putOpt("inputAutoZoomEnabled", inputAutoZoomEnabled)
    .putOpt("forceUserScalableContent", forceUserScalableContent)
    .putOpt("fissionEnabled", fissionEnabled)
    .putOpt("isolatedProcessEnabled", isolatedProcessEnabled)
    .putOpt("appZygoteProcessEnabled", appZygoteProcessEnabled)
    .putOpt("extensionsWebAPIEnabled", extensionsWebAPIEnabled)
    .putOpt("lnaBlocking", lnaBlocking)
    .putOpt("lnaBlockTrackers", lnaBlockTrackers)
    .putOpt("lnaEnabled", lnaEnabled)

/** Reads what [toJson] wrote. */
internal fun engineSettingsFromJson(json: JSONObject) = GeckoEngineSettings(
    javascriptEnabled = json.bool("javascriptEnabled"),
    trackingProtectionPolicy = json.enum("trackingProtectionPolicy"),
    httpsOnlyMode = json.enum("httpsOnlyMode"),
    globalPrivacyControlEnabled = json.bool("globalPrivacyControlEnabled"),
    preferredColorScheme = json.enum("preferredColorScheme"),
    userAgent = json.string("userAgent"),
    contentBlocking = json.optJSONObject("contentBlocking")?.let(::contentBlockingFromJson),
    enterpriseRootsEnabled = json.bool("enterpriseRootsEnabled"),
    dohSettings = json.optJSONObject("dohSettings")?.let(::dohSettingsFromJson),
    fingerprintingProtectionOverrides = json.string("fingerprintingProtectionOverrides"),
    locales = json.strings("locales"),
    useContentBlockingDatabase = json.bool("useContentBlockingDatabase"),
    blockCookies = json.bool("blockCookies"),
    customCookiePolicy = json.enum("customCookiePolicy"),
    blockTrackingContent = json.bool("blockTrackingContent"),
    trackingContentScope = json.enum("trackingContentScope"),
    blockCryptominers = json.bool("blockCryptominers"),
    blockFingerprinters = json.bool("blockFingerprinters"),
    blockRedirectTrackers = json.bool("blockRedirectTrackers"),
    blockSuspectedFingerprinters = json.bool("blockSuspectedFingerprinters"),
    suspectedFingerprintersScope = json.enum("suspectedFingerprintersScope"),
    allowListBaseline = json.bool("allowListBaseline"),
    allowListConvenience = json.bool("allowListConvenience"),
    blockAdsAnalyticsSocialTrackers = json.bool("blockAdsAnalyticsSocialTrackers"),
    webFontsEnabled = json.bool("webFontsEnabled"),
    automaticFontSizeAdjustment = json.bool("automaticFontSizeAdjustment"),
    fontSizeFactor = json.number("fontSizeFactor")?.toDouble(),
    fontInflationEnabled = json.bool("fontInflationEnabled"),
    displayDensityOverride = json.number("displayDensityOverride")?.toDouble(),
    screenWidthOverride = json.number("screenWidthOverride")?.toLong(),
    screenHeightOverride = json.number("screenHeightOverride")?.toLong(),
    inputAutoZoomEnabled = json.bool("inputAutoZoomEnabled"),
    forceUserScalableContent = json.bool("forceUserScalableContent"),
    fissionEnabled = json.bool("fissionEnabled"),
    isolatedProcessEnabled = json.bool("isolatedProcessEnabled"),
    appZygoteProcessEnabled = json.bool("appZygoteProcessEnabled"),
    extensionsWebAPIEnabled = json.bool("extensionsWebAPIEnabled"),
    lnaBlocking = json.bool("lnaBlocking"),
    lnaBlockTrackers = json.bool("lnaBlockTrackers"),
    lnaEnabled = json.bool("lnaEnabled"),
)

private fun ContentBlocking.toJson() = JSONObject()
    .put("queryParameterStripping", queryParameterStripping.name)
    .put("queryParameterStrippingAllowList", queryParameterStrippingAllowList)
    .put("queryParameterStrippingStripList", queryParameterStrippingStripList)
    .put("bounceTrackingProtectionMode", bounceTrackingProtectionMode.name)

/** Null when any part is missing: Pigeon's class has no "unset" for one alone. */
private fun contentBlockingFromJson(json: JSONObject): ContentBlocking? {
    return ContentBlocking(
        queryParameterStripping = json.enum("queryParameterStripping") ?: return null,
        queryParameterStrippingAllowList = json.string("queryParameterStrippingAllowList") ?: return null,
        queryParameterStrippingStripList = json.string("queryParameterStrippingStripList") ?: return null,
        bounceTrackingProtectionMode = json.enum("bounceTrackingProtectionMode") ?: return null,
    )
}

private fun DohSettings.toJson() = JSONObject()
    .put("dohSettingsMode", dohSettingsMode.name)
    .put("dohProviderUrl", dohProviderUrl)
    .put("dohDefaultProviderUrl", dohDefaultProviderUrl)
    .put("dohExceptionsList", JSONArray(dohExceptionsList))

/** As [contentBlockingFromJson]. */
private fun dohSettingsFromJson(json: JSONObject): DohSettings? {
    return DohSettings(
        dohSettingsMode = json.enum("dohSettingsMode") ?: return null,
        dohProviderUrl = json.string("dohProviderUrl") ?: return null,
        dohDefaultProviderUrl = json.string("dohDefaultProviderUrl") ?: return null,
        dohExceptionsList = json.strings("dohExceptionsList") ?: return null,
    )
}

private fun JSONObject.bool(name: String) = opt(name) as? Boolean

private fun JSONObject.number(name: String) = opt(name) as? Number

private fun JSONObject.string(name: String) = opt(name) as? String

private fun JSONObject.strings(name: String): List<String>? =
    optJSONArray(name)?.let { array -> (0 until array.length()).mapNotNull { array.opt(it) as? String } }

private inline fun <reified E : Enum<E>> JSONObject.enum(name: String): E? =
    string(name)?.let { stored -> enumValues<E>().firstOrNull { it.name == stored } }

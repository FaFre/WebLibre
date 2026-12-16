/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

package eu.weblibre.flutter_mozilla_components.feature.pageicons

import mozilla.components.browser.icons.IconRequest
import mozilla.components.concept.engine.manifest.Size
import mozilla.components.support.base.log.logger.Logger
import mozilla.components.support.ktx.android.org.json.asSequence
import mozilla.components.support.ktx.android.org.json.tryGetString
import mozilla.components.support.ktx.kotlin.sanitizeURL
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/*
 * The message the `icons@mozac.org` content script sends, parsed as Android
 * Components' `IconMessage.kt` parses it. AC's parser and its type map are
 * internal to browser-icons, so they are mirrored here: same fields (`url`;
 * `icons` with `href`, `type`, `sizes`, `mimeType`, `maskable`) and the same
 * type names (#739).
 */

private val logger = Logger("PageIconMessage")

internal val pageIconTypes: Map<String, IconRequest.Resource.Type> =
    mapOf(
        "manifest" to IconRequest.Resource.Type.MANIFEST_ICON,
        "icon" to IconRequest.Resource.Type.FAVICON,
        "shortcut icon" to IconRequest.Resource.Type.FAVICON,
        "fluid-icon" to IconRequest.Resource.Type.FLUID_ICON,
        "apple-touch-icon" to IconRequest.Resource.Type.APPLE_TOUCH_ICON,
        "image_src" to IconRequest.Resource.Type.IMAGE_SRC,
        "apple-touch-icon image_src" to IconRequest.Resource.Type.APPLE_TOUCH_ICON,
        "apple-touch-icon-precomposed" to IconRequest.Resource.Type.APPLE_TOUCH_ICON,
        "og:image" to IconRequest.Resource.Type.OPENGRAPH,
        "og:image:url" to IconRequest.Resource.Type.OPENGRAPH,
        "og:image:secure_url" to IconRequest.Resource.Type.OPENGRAPH,
        "twitter:image" to IconRequest.Resource.Type.TWITTER,
        "msapplication-TileImage" to IconRequest.Resource.Type.MICROSOFT_TILE,
    )

/** The icon request in [this] message, or null when it cannot be read. */
internal fun JSONObject.toPageIconRequest(isPrivate: Boolean): IconRequest? =
    try {
        IconRequest(
            url = getString("url"),
            isPrivate = isPrivate,
            resources = getJSONArray("icons").toPageIconResources(),
        )
    } catch (e: JSONException) {
        logger.warn("Could not parse a page icon message", e)
        null
    }

private fun JSONArray.toPageIconResources(): List<IconRequest.Resource> =
    asSequence { i -> getJSONObject(i) }.mapNotNull { it.toPageIconResource() }.toList()

private fun JSONObject.toPageIconResource(): IconRequest.Resource? =
    try {
        val type = pageIconTypes[getString("type")]
        if (type == null) {
            null
        } else {
            val mimeType = tryGetString("mimeType")
            IconRequest.Resource(
                url = getString("href").sanitizeURL(),
                type = type,
                sizes = optJSONArray("sizes").toResourceSizes(),
                mimeType = if (mimeType.isNullOrEmpty()) null else mimeType,
                maskable = optBoolean("maskable", false),
            )
        }
    } catch (e: JSONException) {
        logger.warn("Could not parse a page icon message", e)
        null
    }

private fun JSONArray?.toResourceSizes(): List<Size> {
    val array = this ?: return emptyList()

    return try {
        array.asSequence { i -> getString(i) }.mapNotNull { raw -> Size.parse(raw) }.toList()
    } catch (e: JSONException) {
        logger.warn("Could not parse a page icon message", e)
        emptyList()
    } catch (e: NumberFormatException) {
        logger.warn("Could not parse a page icon message", e)
        emptyList()
    }
}

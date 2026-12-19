/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature

import androidx.annotation.MainThread
import java.math.BigInteger
import java.util.Locale
import mozilla.components.support.base.log.logger.Logger
import org.json.JSONObject
import org.mozilla.geckoview.GeckoPreferenceController

/**
 * Gecko's copy of which session contexts route through a proxy, for WebRTC.
 *
 * A peer connection decided on its own whether to keep to the proxy
 * (`media.peerconnection.ice.proxy_only_if_behind_proxy`), from the HTTP channel
 * of the document that made it. An `about:blank`, `srcdoc` or `blob:` document
 * has none, and a page served from the HTTP cache records no proxy, so a page in
 * a proxied container sent STUN and TURN directly by making its peer connection
 * in an empty iframe, or by being reloaded from the cache (Waydroid, 2026-12-18).
 * Our engine (fennec-components `gecko-weblibre-webrtc-context-proxy.patch`)
 * keeps every peer connection of a context listed in [PROXIED] to the proxy,
 * whatever its document.
 *
 * The lists are the extension's rule (`Store.getProxiesForContainer`), taken
 * from the relations of the snapshot it is handed: a context's own relation,
 * else the general one, which private tabs never take. [PROXIED] holds the
 * contexts with proxies of their own, `general` when normal tabs without a
 * context take one; [DIRECT] the contexts whose own relation is direct, which
 * the general route does not reach.
 *
 * Gecko sends no string pref over 4096 bytes to content processes, where peer
 * connections are made, and every isolated tab has a context of its own: a
 * list goes on in "<name>.1", "<name>.2", ..., each at most [MAX_PART_BYTES],
 * and the engine joins them up to the first empty one.
 */
internal object WebRtcContextRoutes {
    const val PROXIED = "weblibre.webrtc.proxied_contexts"
    const val DIRECT = "weblibre.webrtc.direct_contexts"

    /** Below Gecko's 4096 (`MAX_ADVISABLE_PREF_LENGTH`), which content never gets past. */
    const val MAX_PART_BYTES = 4000

    private const val GENERAL = "general"
    private const val PRIVATE = "private"

    private val logger = Logger("container_proxy")

    /**
     * The prefs for [snapshot]: each list as comma-separated [keyOf] keys, in
     * as many parts as it needs.
     */
    fun prefsFor(snapshot: JSONObject): Map<String, String> {
        val relations = snapshot.optJSONObject("relations") ?: JSONObject()
        val proxied = sortedSetOf<String>()
        val direct = sortedSetOf<String>()
        for (contextId in relations.keys()) {
            val routed = (relations.optJSONArray(contextId)?.length() ?: 0) > 0
            (if (routed) proxied else direct) += keyOf(contextId)
        }
        return partsOf(PROXIED, proxied) + partsOf(DIRECT, direct)
    }

    /**
     * [keys] under [name], then "[name].1", ..., each part at most
     * [maxPartBytes] (keys are ASCII). [name] alone, empty, for no keys.
     */
    internal fun partsOf(
        name: String,
        keys: Collection<String>,
        maxPartBytes: Int = MAX_PART_BYTES,
    ): Map<String, String> {
        val parts = mutableListOf(StringBuilder())
        for (key in keys) {
            val part = parts.last()
            if (part.isNotEmpty() && part.length + 1 + key.length > maxPartBytes) {
                parts += StringBuilder(key)
            } else {
                if (part.isNotEmpty()) part.append(',')
                part.append(key)
            }
        }
        return parts.withIndex().associate { (index, part) ->
            (if (index == 0) name else "$name.$index") to part.toString()
        }
    }

    /**
     * [prefs], and an empty value for each part of [previous] that [prefs] no
     * longer has: the engine stops at the first empty part, and a stale one
     * after it must not survive the next time the list grows.
     */
    internal fun withStalePartsCleared(
        prefs: Map<String, String>,
        previous: Set<String>,
    ): Map<String, String> = prefs + (previous - prefs.keys).associateWith { "" }

    /** The pref names [write] set last; main thread. */
    private var written: Set<String> = emptySet()

    /**
     * How Gecko's origin attributes name [contextId]: the id GeckoView's
     * `StorageController.createSafeSessionContextId` makes of it, "gvctx" and
     * the hex of its bytes. That method is package-private, so it is repeated
     * here (and tested against it). `general` and `private` are no context but
     * the routes of tabs without one, which the engine names the same way.
     */
    fun keyOf(contextId: String): String = when (contextId) {
        GENERAL, PRIVATE -> contextId
        "" -> "gvctxempty"
        else -> String.format(Locale.ROOT, "gvctx%x", BigInteger(contextId.toByteArray()))
            .lowercase(Locale.ROOT)
    }

    /**
     * Sets [prefs] on Gecko's default branch: kept in memory only, so nothing
     * of a profile's routing stays in its `prefs.js`, and written again by every
     * process from the snapshot it routes by. Main thread: GeckoView's pref
     * calls answer through its looper.
     */
    @MainThread
    fun write(prefs: Map<String, String>) {
        val all = withStalePartsCleared(prefs, written)
        written = prefs.keys
        for ((name, value) in all) {
            try {
                GeckoPreferenceController.setGeckoPref(
                    name,
                    value,
                    GeckoPreferenceController.PREF_BRANCH_DEFAULT,
                ).exceptionally<Void> { e ->
                    logger.error("Could not set $name", e)
                    null
                }
            } catch (e: Throwable) {
                logger.error("Could not set $name", e)
            }
        }
    }
}

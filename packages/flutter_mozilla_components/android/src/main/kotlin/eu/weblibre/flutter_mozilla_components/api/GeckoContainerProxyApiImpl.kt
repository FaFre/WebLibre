/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.api

import eu.weblibre.flutter_mozilla_components.feature.ContainerProxyFeature
import eu.weblibre.flutter_mozilla_components.feature.RoutingDemand
import eu.weblibre.flutter_mozilla_components.feature.RoutingDemands
import eu.weblibre.flutter_mozilla_components.feature.awaitResult
import eu.weblibre.flutter_mozilla_components.pigeons.FlutterError
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoContainerProxyApi
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoProxyRoutingSnapshot
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoProxyRoutingStatus
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoProxySettings
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoRoutingDemand
import eu.weblibre.flutter_mozilla_components.split.installedRoutingCovers
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import org.json.JSONArray
import org.json.JSONObject

/** The Pigeon error code a push to a disposed instance is refused with. */
internal const val CONTAINER_PROXY_DISPOSED = "disposed"

class GeckoContainerProxyApiImpl(
    /**
     * Owns the pending routing-demand waits, so [dispose] can cancel them.
     * Main-thread in production. A supervisor job keeps one failed wait from
     * cancelling the next.
     */
    private val scope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
) : GeckoContainerProxyApi {
    /**
     * Set when the isolate this instance answered stopped: a hot restart
     * installs a new instance, and an engine's teardown detaches this one.
     */
    @Volatile
    private var disposed = false

    fun dispose() {
        disposed = true
        scope.cancel()
    }

    /**
     * Refused once [dispose]d. Pigeon runs this in a coroutine of its own on
     * the main thread, so a push the stopped isolate made just before can
     * still start after the teardown put the seed on the extension: it would
     * install the endpoints that died with that isolate, stamped as the
     * current app half's, and the extension would confirm them. Checked on
     * the main thread, where [dispose] runs, in the same step that hands the
     * snapshot over.
     */
    override suspend fun applySnapshot(snapshot: GeckoProxyRoutingSnapshot): Long {
        if (disposed) {
            throw FlutterError(CONTAINER_PROXY_DISPOSED, "The app half that pushed this has stopped")
        }
        return awaitResult({
            ContainerProxyFeature.applySnapshot(snapshot.toJson(), snapshot.generation, it)
        }) {
            snapshot.generation
        }
    }

    override suspend fun healthcheck(): Boolean =
        awaitResult({ ContainerProxyFeature.scheduleRequestWithResponse("healthcheck", Unit, it) }) { result ->
            result.getBoolean("result")
        }

    override fun routingStatus(): GeckoProxyRoutingStatus {
        val generation = ContainerProxyFeature.acknowledgedSnapshotGeneration()
        return GeckoProxyRoutingStatus(
            ready = generation != null,
            acknowledgedGeneration = generation,
        )
    }

    override fun routingCoversContexts(contextIds: List<String>): Boolean =
        contextIds.all { installedRoutingCovers(it) }

    override fun takeRoutingDemand(): GeckoRoutingDemand? =
        RoutingDemands.take()?.toPigeon()

    override suspend fun nextRoutingDemand(): GeckoRoutingDemand =
        // Never times out: a launch can arrive at any point while the isolate is
        // alive. The wait runs in [scope] rather than the caller's coroutine, so
        // disposal still fails the reply and Dart can leave its loop.
        scope.async { RoutingDemands.next().toPigeon() }.await()

    private fun RoutingDemand.toPigeon() =
        GeckoRoutingDemand(contextId = contextId, proxyIds = proxyIds)

    private fun GeckoProxyRoutingSnapshot.toJson(): JSONObject {
        return JSONObject().apply {
            put("generation", generation)
            put("proxies", JSONArray(proxies.map { it.toJson() }))
            put("relations", relations.toJsonWithListValues())
            put("directScopes", JSONObject(directScopes as Map<*, *>))
            put("siteAssignments", JSONObject(siteAssignments as Map<*, *>))
            put("strictContexts", strictContexts.toJsonWithListValues())
            // Relations naming one of these block, but only until the start
            // behind them settles — the extension holds their requests instead
            // of answering with the emergency break. Distinct from the seed's
            // `provisional`, which says the whole snapshot is about to be
            // replaced; see ContainerProxyFeature.seedAwaitsPush.
            put("awaitingProxies", JSONArray(awaitingProxyIds))
            put("knownIsolationContexts", JSONArray(knownIsolationContexts))
            // Not the extension's: what a seed filed from this snapshot leaves
            // out of the known ones (ContainerProxyFeature.toSeed).
            put("heldIsolationContexts", JSONArray(heldIsolationContexts))
        }
    }

    private fun Map<String, List<String>>.toJsonWithListValues(): JSONObject {
        return JSONObject().apply {
            forEach { (key, values) -> put(key, JSONArray(values)) }
        }
    }

    private fun GeckoProxySettings.toJson(): JSONObject {
        return JSONObject().apply {
            put("id", id)
            put("title", title)
            put("type", type)
            put("host", host)
            put("port", port)
            username?.let { put("username", it) }
            password?.let { put("password", it) }
            put("proxyDNS", proxyDNS)
            put("doNotProxyLocal", doNotProxyLocal)
        }
    }
}

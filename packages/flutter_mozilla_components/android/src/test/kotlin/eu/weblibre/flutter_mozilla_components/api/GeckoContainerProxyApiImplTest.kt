/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/. */

package eu.weblibre.flutter_mozilla_components.api

import eu.weblibre.flutter_mozilla_components.feature.ContainerProxyFeature
import eu.weblibre.flutter_mozilla_components.feature.RoutingDemands
import eu.weblibre.flutter_mozilla_components.pigeons.FlutterError
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoProxyRoutingSnapshot
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import org.json.JSONObject
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout

class GeckoContainerProxyApiImplTest {
    @BeforeTest
    fun setUp() {
        RoutingDemands.clear()
        RoutingDemands.clock = { 0L }
    }

    @AfterTest
    fun tearDown() {
        RoutingDemands.clear()
        RoutingDemands.clock = { 0L }
    }

    @Test
    fun disposeFailsPendingRoutingDemandWaiter() = runBlocking {
        val api = GeckoContainerProxyApiImpl(
            CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
        )

        val waiter = async(Dispatchers.Unconfined) {
            runCatching { api.nextRoutingDemand() }
        }
        api.dispose()

        RoutingDemands.record("general", listOf("singbox:wg"))

        val result = withTimeout(100) { waiter.await() }
        assertTrue(result.exceptionOrNull() is CancellationException)
        assertEquals("general", RoutingDemands.take()?.contextId)
    }

    /**
     * A push the stopped isolate made just before a hot restart, whose
     * coroutine starts only after the restart put the seed on the extension:
     * its endpoints died with that isolate.
     */
    @Test
    fun aDisposedApiRefusesAPushAndSendsNothing() = runBlocking {
        val sent = mutableListOf<JSONObject>()
        val originalSend = ContainerProxyFeature.sendToExtension
        ContainerProxyFeature.sendToExtension = { message -> synchronized(sent) { sent.add(message) } }
        try {
            val api = GeckoContainerProxyApiImpl(
                CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
            )
            api.dispose()

            val refused = assertFailsWith<FlutterError> {
                api.applySnapshot(
                    GeckoProxyRoutingSnapshot(
                        generation = 3L,
                        proxies = emptyList(),
                        relations = mapOf("work" to listOf("container")),
                        directScopes = emptyMap(),
                        siteAssignments = emptyMap(),
                        strictContexts = emptyMap(),
                        awaitingProxyIds = emptyList(),
                        knownIsolationContexts = emptyList(),
                        heldIsolationContexts = emptyList(),
                    )
                )
            }

            assertEquals(CONTAINER_PROXY_DISPOSED, refused.code)
            assertTrue(synchronized(sent) { sent.isEmpty() })
            assertFalse(ContainerProxyFeature.hasPushedSnapshot())
        } finally {
            ContainerProxyFeature.resetForTesting()
            ContainerProxyFeature.sendToExtension = originalSend
        }
    }
}

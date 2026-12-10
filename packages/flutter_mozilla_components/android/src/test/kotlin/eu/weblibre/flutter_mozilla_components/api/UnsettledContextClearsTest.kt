/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.api

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield

class UnsettledContextClearsTest {
    @Test
    fun `a wait ends only once Gecko answered every clear of its contexts`() = runBlocking {
        val first = UnsettledContextClears.begin("ctx-test-a")
        val second = UnsettledContextClears.begin("ctx-test-a")
        val other = UnsettledContextClears.begin("ctx-test-b")

        val wait = async { UnsettledContextClears.of(listOf("ctx-test-a")).awaitAll() }
        yield()
        UnsettledContextClears.end("ctx-test-a", first)
        yield()
        assertTrue(wait.isActive)

        UnsettledContextClears.end("ctx-test-a", second)
        wait.await()
        // Another context's clear holds nothing up.
        assertTrue(other.isActive)

        UnsettledContextClears.end("ctx-test-b", other)
        assertEquals(emptyList(), UnsettledContextClears.of(listOf("ctx-test-a", "ctx-test-b")))
    }

    @Test
    fun `nothing running is nothing to wait for`() {
        runBlocking { UnsettledContextClears.of(listOf("ctx-test-none")).awaitAll() }
    }
}

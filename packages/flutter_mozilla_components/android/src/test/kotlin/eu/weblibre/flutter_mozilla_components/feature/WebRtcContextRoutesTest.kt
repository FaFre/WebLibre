/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.mozilla.geckoview.StorageController
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class WebRtcContextRoutesTest {
    /**
     * The engine compares these keys with the context id in a document's
     * origin attributes, which GeckoView made: a key spelled any other way
     * would leave that context's peer connections unforced.
     */
    @Test
    fun `a context is named as GeckoView names it in origin attributes`() {
        val geckoView = StorageController::class.java
            .getDeclaredMethod("createSafeSessionContextId", String::class.java)
            .apply { isAccessible = true }

        for (contextId in listOf(
            "work",
            "iso1_4f2a9c",
            "6a1d2c3e-91b0-4c55-a3f2-0d4e5b6c7a8f",
            "Ünterwegs",
            "",
        )) {
            assertEquals(contextId, geckoView.invoke(null, contextId), WebRtcContextRoutes.keyOf(contextId))
        }
    }

    @Test
    fun `the routes of tabs without a context keep their names`() {
        assertEquals("general", WebRtcContextRoutes.keyOf("general"))
        assertEquals("private", WebRtcContextRoutes.keyOf("private"))
    }

    /** As the extension routes them: a relation with proxies, or a direct one. */
    @Test
    fun `contexts are listed by their own relation`() {
        val snapshot = JSONObject().put(
            "relations",
            JSONObject()
                .put("general", JSONArray().put("sp"))
                .put("work", JSONArray())
                .put("tor", JSONArray().put("tor1").put("tor2"))
                .put("private", JSONArray()),
        )

        assertEquals(
            mapOf(
                WebRtcContextRoutes.PROXIED to
                    listOf("general", WebRtcContextRoutes.keyOf("tor")).joinToString(","),
                WebRtcContextRoutes.DIRECT to
                    listOf(WebRtcContextRoutes.keyOf("work"), "private").joinToString(","),
            ),
            WebRtcContextRoutes.prefsFor(snapshot),
        )
    }

    /**
     * Gecko withholds a string pref over 4096 bytes from content processes,
     * which then had no list at all: 50 isolated tabs of a proxied container
     * are past that in one value.
     */
    @Test
    fun `a long list is split into parts content processes receive`() {
        val relations = JSONObject()
        val contexts = (1..200).map { "iso1_6a1d2c3e-91b0-4c55-a3f2-%012d".format(it) }
        contexts.forEach { relations.put(it, JSONArray().put("tor")) }

        val prefs = WebRtcContextRoutes.prefsFor(JSONObject().put("relations", relations))
        val parts = prefs.filterKeys { it.startsWith(WebRtcContextRoutes.PROXIED) }

        assertTrue(parts.size > 1)
        assertTrue(parts.values.all { it.length <= WebRtcContextRoutes.MAX_PART_BYTES })
        assertEquals(
            listOf(WebRtcContextRoutes.PROXIED) +
                (1 until parts.size).map { "${WebRtcContextRoutes.PROXIED}.$it" },
            parts.keys.toList(),
        )
        assertEquals(
            contexts.map(WebRtcContextRoutes::keyOf).sorted(),
            parts.values.joinToString(",").split(","),
        )
    }

    /** The engine reads parts up to the first empty one. */
    @Test
    fun `a shorter list empties the parts it no longer needs`() {
        val name = WebRtcContextRoutes.PROXIED
        assertEquals(
            mapOf(name to "a", "$name.1" to "", "$name.2" to ""),
            WebRtcContextRoutes.withStalePartsCleared(
                mapOf(name to "a"),
                previous = setOf(name, "$name.1", "$name.2"),
            ),
        )
    }

    @Test
    fun `routing without relations proxies nothing`() {
        assertEquals(
            mapOf(WebRtcContextRoutes.PROXIED to "", WebRtcContextRoutes.DIRECT to ""),
            WebRtcContextRoutes.prefsFor(JSONObject()),
        )
    }
}

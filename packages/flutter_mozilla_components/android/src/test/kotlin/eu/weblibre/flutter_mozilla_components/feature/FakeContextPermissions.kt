/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature

import java.util.IdentityHashMap
import kotlinx.coroutines.CompletableDeferred

/** Gecko's decisions per site and context, as `StorageController` keeps them. */
internal class FakeContextPermissions : ContextPermissions {
    private data class Site(val origin: String, val contextId: String, val private: Boolean)

    /** Storage access is kept per pair of sites, anything else has no third party. */
    private data class Kind(val type: Int, val thirdPartyOrigin: String?)

    private val decisions = mutableMapOf<Site, MutableMap<Kind, Int>>()
    private val owners = IdentityHashMap<ContextEntry, Site>()

    /** Every `set`, as (context, type, value). */
    val changes = mutableListOf<Triple<String, Int, Int>>()

    /** What Gecko keeps past the end of the app, as (context, type, value); every other decision goes with it. */
    val remembered = mutableListOf<Triple<String, Int, Int>>()

    /** The contexts asked for, in order. */
    val asked = mutableListOf<String>()

    /** The next read waits for this, as one waiting for Gecko does. */
    var holdNext: CompletableDeferred<Unit>? = null

    /** The next read fails, as one Gecko does not answer does. */
    var failNext = false

    /** Gecko's setter does not answer: when false, a write has not taken effect yet. */
    var applyWrites = true

    fun decide(
        origin: String,
        contextId: String,
        type: Int,
        value: Int,
        private: Boolean = false,
        thirdPartyOrigin: String? = null,
    ) {
        decisions.getOrPut(Site(origin, contextId, private)) { mutableMapOf() }[Kind(type, thirdPartyOrigin)] = value
    }

    fun valueOf(
        origin: String,
        contextId: String,
        type: Int,
        private: Boolean = false,
        thirdPartyOrigin: String? = null,
    ): Int? = decisions[Site(origin, contextId, private)]?.get(Kind(type, thirdPartyOrigin))

    override suspend fun of(origin: String, contextId: String, private: Boolean): List<ContextEntry> {
        asked += contextId
        holdNext?.let {
            holdNext = null
            it.await()
        }
        if (failNext) {
            failNext = false
            throw IllegalStateException("Gecko did not answer")
        }
        val site = Site(origin, contextId, private)
        return decisions[site].orEmpty().map { (kind, value) ->
            ContextEntry(kind.type, value, kind.thirdPartyOrigin).also { owners[it] = site }
        }
    }

    override fun set(entry: ContextEntry, value: Int) {
        val site = requireNotNull(owners[entry]) { "not an entry this fake returned" }
        changes += Triple(site.contextId, entry.type, value)
        if (applyWrites) decisions.getValue(site)[Kind(entry.type, entry.thirdPartyOrigin)] = value
    }

    override fun remember(origin: String, contextId: String, private: Boolean, type: Int, value: Int) {
        remembered += Triple(contextId, type, value)
        decide(origin, contextId, type, value, private)
    }
}

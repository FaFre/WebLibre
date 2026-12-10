/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/. */

package eu.weblibre.flutter_mozilla_components.applinks

import android.content.Context
import eu.weblibre.flutter_mozilla_components.startup.AppHalfEpoch
import kotlin.test.assertEquals
import org.junit.After
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/**
 * A replaced app half's write, still committing on a worker thread as its
 * replacement begins, must not land over the replacement's policy.
 */
@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class AppLinkPolicyStoreTest {
    private val context: Context get() = RuntimeEnvironment.getApplication()

    private val always = AppLinkPolicy.SAFE_DEFAULT.copy(globalMode = AppLinkMode.ALWAYS)
    private val never = AppLinkPolicy.SAFE_DEFAULT.copy(globalMode = AppLinkMode.NEVER)

    @After
    fun clear() {
        context.getSharedPreferences(AppLinkPolicyStore.PREFS_NAME, Context.MODE_PRIVATE)
            .edit().clear().commit()
    }

    @Test
    fun `a replaced app half's write is refused once a newer half has begun, in memory and on disk`() {
        val store = AppLinkPolicyStore(context)
        val replaced = AppHalfEpoch.begin()
        assertEquals(AppLinkPolicyStore.SetResult.SET, store.setPolicy(never, replaced))

        val replacement = AppHalfEpoch.begin()
        // Before the replacement pushed, and after.
        assertEquals(AppLinkPolicyStore.SetResult.STALE, store.setPolicy(always, replaced))
        assertEquals(AppLinkPolicyStore.SetResult.SET, store.setPolicy(never, replacement))
        assertEquals(AppLinkPolicyStore.SetResult.STALE, store.setPolicy(always, replaced))

        assertEquals(AppLinkMode.NEVER, store.policy.globalMode)
        // What the next start reads.
        assertEquals(AppLinkMode.NEVER, AppLinkPolicyStore(context).policy.globalMode)
    }

    /**
     * A held context's policy depends on a hold that ends with this process: the record the next
     * process reads does not list it as known. This process keeps judging it by what it holds.
     */
    @Test
    fun `the record a later process reads leaves held isolation contexts unknown`() {
        val store = AppLinkPolicyStore(context)
        val policy = never.copy(
            knownIsolationContexts = setOf("iso1_held", "iso1_row"),
            heldIsolationContexts = setOf("iso1_held"),
        )
        assertEquals(AppLinkPolicyStore.SetResult.SET, store.setPolicy(policy, AppHalfEpoch.begin()))

        assertEquals(setOf("iso1_held", "iso1_row"), store.policy.knownIsolationContexts)
        assertEquals(setOf("iso1_row"), AppLinkPolicyStore(context).policy.knownIsolationContexts)
    }

    @Test
    fun `a record written before known isolation contexts existed knows none`() {
        context.getSharedPreferences(AppLinkPolicyStore.PREFS_NAME, Context.MODE_PRIVATE).edit()
            .putString(
                "snapshot",
                """{"migrated":true,"globalMode":"ALWAYS","contextOverrides":{"iso1_old":{"mode":"NEVER"}}}""",
            )
            .commit()

        val policy = AppLinkPolicyStore(context).policy

        assertEquals(AppLinkMode.ALWAYS, policy.globalMode)
        assertEquals(emptySet(), policy.knownIsolationContexts)
        kotlin.test.assertFalse(policy.decides("iso1_old"))
    }
}

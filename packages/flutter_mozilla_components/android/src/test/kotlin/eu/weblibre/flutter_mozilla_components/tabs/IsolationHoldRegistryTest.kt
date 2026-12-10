/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/. */

package eu.weblibre.flutter_mozilla_components.tabs

import eu.weblibre.flutter_mozilla_components.api.GeckoIsolationHoldsApiImpl
import eu.weblibre.flutter_mozilla_components.api.ISOLATION_HOLDS_NO_PROFILE
import eu.weblibre.flutter_mozilla_components.api.ISOLATION_HOLDS_STALE_EPOCH
import eu.weblibre.flutter_mozilla_components.pigeons.FlutterError
import eu.weblibre.flutter_mozilla_components.pigeons.IsolationHold
import eu.weblibre.flutter_mozilla_components.pigeons.IsolationHoldLifetime
import eu.weblibre.flutter_mozilla_components.startup.AppHalfEpoch
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class IsolationHoldRegistryTest {
    private val profile = "profile-a"

    @AfterTest
    fun endProcess() = IsolationHoldRegistry.reset()

    private fun hold(
        holdId: String,
        contextId: String = "iso1_a",
        containerId: String? = "work",
        lifetime: IsolationHoldLifetime = IsolationHoldLifetime.PROCESS,
    ) = IsolationHold(
        holdId = holdId,
        contextId = contextId,
        containerId = containerId,
        lifetime = lifetime,
    )

    private fun holdIds() = IsolationHoldRegistry.read(profile).holds.map { it.holdId }

    /** A new app half binds the registry, as Dart does before its first read. */
    private fun newHalf() = IsolationHoldRegistry.bind(profile, AppHalfEpoch.begin()).snapshot

    @Test
    fun `holds outlive the app half that made them`() {
        val first = newHalf().epoch
        IsolationHoldRegistry.hold(profile, first, listOf(hold("custom-tab")))

        // A hot restart, or Android recreating Flutter while Gecko lives on.
        val replacement = newHalf()

        assertEquals(listOf("custom-tab"), replacement.holds.map { it.holdId })
        assertTrue(replacement.epoch > first)
    }

    @Test
    fun `a replaced app half can change nothing after the read that replaced it`() {
        val first = newHalf().epoch
        IsolationHoldRegistry.hold(profile, first, listOf(hold("landed")))

        val replacement = newHalf()

        // Late mutations of the old half, still on their way.
        assertFailsWith<IsolationHoldRegistry.StaleEpochException> {
            IsolationHoldRegistry.hold(profile, first, listOf(hold("late")))
        }
        assertFailsWith<IsolationHoldRegistry.StaleEpochException> {
            IsolationHoldRegistry.release(profile, first, listOf("landed"))
        }
        assertEquals(replacement, IsolationHoldRegistry.read(profile))
    }

    @Test
    fun `releasing holds without a tab keeps those a tab is recorded on`() {
        val epoch = newHalf().epoch
        IsolationHoldRegistry.hold(
            profile,
            epoch,
            listOf(
                hold("click-opened", lifetime = IsolationHoldLifetime.OPEN),
                hold("click-waiting", lifetime = IsolationHoldLifetime.OPEN),
                hold("other", lifetime = IsolationHoldLifetime.OPEN),
            ),
        )
        IsolationHoldRegistry.recordTab(profile, "click-opened", "window")

        val after = IsolationHoldRegistry.releaseWithoutTab(profile, epoch, listOf("click-opened", "click-waiting"))

        assertEquals(listOf("click-opened", "other"), after.holds.map { it.holdId })
        assertEquals("window", after.holds.first().tabId)
        assertFailsWith<IsolationHoldRegistry.StaleEpochException> {
            IsolationHoldRegistry.releaseWithoutTab(profile, epoch - 1, listOf("other"))
        }
    }

    @Test
    fun `a hold asked for again after a lost reply changes nothing`() {
        val epoch = newHalf().epoch
        val once = IsolationHoldRegistry.hold(profile, epoch, listOf(hold("open-1")))
        val again = IsolationHoldRegistry.hold(
            profile,
            epoch,
            listOf(hold("open-1", containerId = "elsewhere")),
        )

        assertEquals(once, again)
        assertEquals("work", again.holds.single().containerId)
    }

    @Test
    fun `an open's hold asked for again for the whole process keeps it, and never goes back`() {
        val epoch = newHalf().epoch
        val open = IsolationHoldRegistry.hold(
            profile,
            epoch,
            listOf(hold("open-1", lifetime = IsolationHoldLifetime.OPEN)),
        )

        // The tab's row could not be written, and the tab goes on running.
        val kept = IsolationHoldRegistry.hold(profile, epoch, listOf(hold("open-1")))
        assertEquals(IsolationHoldLifetime.PROCESS, kept.holds.single().lifetime)
        assertTrue(kept.revision > open.revision)

        val again = IsolationHoldRegistry.hold(
            profile,
            epoch,
            listOf(hold("open-1", lifetime = IsolationHoldLifetime.OPEN)),
        )
        assertEquals(kept, again)
    }

    @Test
    fun `the tab the engine creates for an open is recorded on its hold, and kept with it`() {
        val epoch = newHalf().epoch
        IsolationHoldRegistry.hold(
            profile,
            epoch,
            listOf(hold("open-1", lifetime = IsolationHoldLifetime.OPEN)),
        )

        IsolationHoldRegistry.recordTab(profile, "open-1", "tab-1")
        // A hold that is not there records nothing.
        IsolationHoldRegistry.recordTab(profile, "ended", "tab-2")

        // Its row could not be written: kept for the process, with its tab.
        val kept = IsolationHoldRegistry.hold(profile, epoch, listOf(hold("open-1")))
        assertEquals("tab-1", kept.holds.single().tabId)
        assertEquals(IsolationHoldLifetime.PROCESS, kept.holds.single().lifetime)

        // The next app half reads it.
        assertEquals("tab-1", newHalf().holds.single().tabId)
    }

    @Test
    fun `releasing one launch's hold keeps another user's of the same context`() {
        val epoch = newHalf().epoch
        IsolationHoldRegistry.hold(profile, epoch, listOf(hold("custom-tab"), hold("resume")))

        val released = IsolationHoldRegistry.release(profile, epoch, listOf("custom-tab"))

        assertEquals(listOf("resume"), released.holds.map { it.holdId })
        assertEquals(listOf("iso1_a"), released.holds.map { it.contextId })
    }

    @Test
    fun `every change raises the revision, and nothing else does`() {
        val bound = newHalf()
        val held = IsolationHoldRegistry.hold(profile, bound.epoch, listOf(hold("a")))
        val releasedNothing = IsolationHoldRegistry.release(profile, bound.epoch, listOf("b"))
        val released = IsolationHoldRegistry.release(profile, bound.epoch, listOf("a"))

        assertTrue(held.revision > bound.revision)
        assertEquals(held.revision, releasedNothing.revision)
        assertTrue(released.revision > held.revision)
        assertTrue(released.holds.isEmpty())
    }

    @Test
    fun `a hold for no container is kept like any other`() {
        val epoch = newHalf().epoch

        val held = IsolationHoldRegistry.hold(profile, epoch, listOf(hold("a", containerId = null)))

        assertEquals(null, held.holds.single().containerId)
    }

    @Test
    fun `one profile's holds are not another's`() {
        val epoch = newHalf().epoch
        IsolationHoldRegistry.hold(profile, epoch, listOf(hold("a")))

        assertTrue(IsolationHoldRegistry.read("profile-b").holds.isEmpty())
        assertEquals(listOf("a"), holdIds())
    }

    @Test
    fun `a new app half refuses the one it replaced from the moment it begins, before it binds`() {
        val first = newHalf().epoch
        IsolationHoldRegistry.hold(profile, first, listOf(hold("landed")))

        val replacement = AppHalfEpoch.begin()

        assertFailsWith<IsolationHoldRegistry.StaleEpochException> {
            IsolationHoldRegistry.hold(profile, first, listOf(hold("late")))
        }
        assertFailsWith<IsolationHoldRegistry.StaleEpochException> {
            IsolationHoldRegistry.releaseWithoutTab(profile, first, listOf("landed"))
        }
        // A replaced half that lost a reply reads under the newer epoch.
        assertEquals(replacement, IsolationHoldRegistry.read(profile).epoch)
        // The engine still records the tab of an open already under way.
        IsolationHoldRegistry.recordTab(profile, "landed", "tab-1")

        val bound = IsolationHoldRegistry.bind(profile, replacement)
        assertTrue(bound.first)
        assertEquals(listOf("landed" to "tab-1"), bound.snapshot.holds.map { it.holdId to it.tabId })
    }

    @Test
    fun `a bind again by the same app half is not its first, and a replaced half cannot bind`() {
        val epoch = AppHalfEpoch.begin()
        assertTrue(IsolationHoldRegistry.bind(profile, epoch).first)
        IsolationHoldRegistry.hold(profile, epoch, listOf(hold("a")))

        // A rebuild or a retry of the same half.
        val again = IsolationHoldRegistry.bind(profile, epoch)
        assertFalse(again.first)
        assertEquals(listOf("a"), again.snapshot.holds.map { it.holdId })

        AppHalfEpoch.begin()
        assertFailsWith<IsolationHoldRegistry.StaleEpochException> {
            IsolationHoldRegistry.bind(profile, epoch)
        }
    }

    @Test
    fun `the api refuses a replaced app half and a process with no profile`() {
        val api = GeckoIsolationHoldsApiImpl(webAppContextIds = { emptySet() }, committedProfileId = { profile })
        val first = AppHalfEpoch.begin()
        api.bindIsolationHolds(first)
        api.bindIsolationHolds(AppHalfEpoch.begin())

        val stale = assertFailsWith<FlutterError> {
            api.holdIsolationContexts(first, listOf(hold("late")))
        }
        assertEquals(ISOLATION_HOLDS_STALE_EPOCH, stale.code)
        val staleBind = assertFailsWith<FlutterError> { api.bindIsolationHolds(first) }
        assertEquals(ISOLATION_HOLDS_STALE_EPOCH, staleBind.code)

        val uncommitted = GeckoIsolationHoldsApiImpl(webAppContextIds = { emptySet() }, committedProfileId = { null })
        val noProfile = assertFailsWith<FlutterError> {
            uncommitted.bindIsolationHolds(AppHalfEpoch.current)
        }
        assertEquals(ISOLATION_HOLDS_NO_PROFILE, noProfile.code)
    }

    /**
     * The installed web apps' storage contexts native launches with no Dart call: only isolated
     * ones, a container's own storage being decided by its container. Every profile's, so they
     * need no committed profile ([InstalledWebAppsTest]).
     */
    @Test
    fun `the api names the isolated contexts of the installed web apps`() {
        val api = GeckoIsolationHoldsApiImpl(
            webAppContextIds = { setOf("iso1_app", "gvctx.work") },
            committedProfileId = { null },
        )
        assertEquals(listOf("iso1_app"), api.webAppIsolationContexts())
    }
}

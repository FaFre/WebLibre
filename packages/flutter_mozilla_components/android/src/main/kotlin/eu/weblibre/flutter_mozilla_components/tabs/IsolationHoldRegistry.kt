/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.tabs

import androidx.annotation.VisibleForTesting
import eu.weblibre.flutter_mozilla_components.ActiveProfile
import eu.weblibre.flutter_mozilla_components.pigeons.IsolationHold
import eu.weblibre.flutter_mozilla_components.pigeons.IsolationHoldLifetime
import eu.weblibre.flutter_mozilla_components.pigeons.IsolationHoldsSnapshot
import eu.weblibre.flutter_mozilla_components.startup.AppHalfEpoch

/**
 * The isolation contexts Gecko may serve while no tab row carries them, each
 * with the container whose route it keeps (`GeckoIsolationHoldsApi` in the
 * Pigeon definitions says which).
 *
 * Here rather than in Dart because it lives as long as Gecko's process does:
 * Android can recreate Flutter while Gecko keeps running, and a context a
 * Custom Tab or a web app window still uses would otherwise lose its route
 * with the Dart run that held it. Nothing clears it but the end of the
 * process: a Flutter detach, a hot restart and a components rebuild keep it.
 *
 * Kept per profile, so the holds of one never route another's contexts in the
 * same process. Every hold is one operation's, named by its id, so one launch
 * that fails releases its own hold and not that of another user of the same
 * context.
 *
 * Mutations are fenced by the app half that asks ([AppHalfEpoch]): once a
 * newer one has begun, the earlier ones' are refused, before the newer half
 * has even bound the registry ([bind]).
 */
object IsolationHoldRegistry {
    /**
     * A call from an app half the registry no longer answers to: a newer one
     * has begun since ([AppHalfEpoch]).
     */
    class StaleEpochException(epoch: Long, current: Long) :
        IllegalStateException("Isolation holds answer to app half $current, not $epoch")

    /**
     * What [bind] read, and whether it was the first bind of its app half for
     * the profile: a repeat comes from the same half (a rebuild, a retry),
     * which ended nothing of what it had.
     */
    class Bound(val snapshot: IsolationHoldsSnapshot, val first: Boolean)

    private class ProfileHolds {
        val holds = LinkedHashMap<String, IsolationHold>()
        var revision = 0L
    }

    private val lock = Any()

    /** The app half and profile [bind] bound last. */
    private var bound: Pair<Long, String>? = null

    private val byProfile = HashMap<String, ProfileHolds>()

    /**
     * Binds the registry to the app half [epoch] names and returns
     * [profileId]'s holds. The mutations of the halves before it are refused
     * from the moment it began, so none can land after this read without
     * being in it. Throws [StaleEpochException] once a newer half has begun.
     */
    fun bind(profileId: String, epoch: Long): Bound = fenced(epoch) {
        val first = bound != (epoch to profileId)
        bound = epoch to profileId
        Bound(snapshotOf(profileId, epoch), first)
    }

    /**
     * [profileId]'s holds now, binding nothing, under the newest app half's
     * epoch, which a half that lost a reply compares with its own.
     */
    fun read(profileId: String): IsolationHoldsSnapshot = synchronized(lock) {
        snapshotOf(profileId, AppHalfEpoch.current)
    }

    /** Whether [profileId] holds [holdId] now. */
    fun isHeld(profileId: String, holdId: String): Boolean = synchronized(lock) {
        byProfile[profileId]?.holds?.containsKey(holdId) == true
    }

    /**
     * Adds [holds] for [profileId], for the app half [epoch] names. A
     * hold whose id is there already stays as it is: asked again after a lost
     * reply, it changes nothing. Except its lifetime: an open's hold asked for
     * again for the whole process keeps that from then on, as when a tab
     * whose row could not be written goes on running.
     */
    fun hold(
        profileId: String,
        epoch: Long,
        holds: List<IsolationHold>,
    ): IsolationHoldsSnapshot = mutate(profileId, epoch) { profile ->
        var changed = false
        for (hold in holds) {
            val held = profile.holds[hold.holdId]
            if (held == null ||
                (held.lifetime == IsolationHoldLifetime.OPEN &&
                    hold.lifetime == IsolationHoldLifetime.PROCESS)
            ) {
                profile.holds[hold.holdId] =
                    held?.copy(lifetime = IsolationHoldLifetime.PROCESS) ?: hold
                changed = true
            }
        }
        changed
    }

    /**
     * Ends the holds [holdIds] names for [profileId], for the app half [epoch]
     * names. An id that is not there changes nothing.
     */
    fun release(
        profileId: String,
        epoch: Long,
        holdIds: List<String>,
    ): IsolationHoldsSnapshot = releaseWhere(profileId, epoch, holdIds) { true }

    /**
     * Ends those of [holdIds] for [profileId] that no tab is recorded on
     * ([recordTab]), for the app half [epoch] names, and keeps the
     * rest. In one step with the read of their tabs, so a tab recorded just
     * before keeps its hold, and none is recorded on an ended one after.
     */
    fun releaseWithoutTab(
        profileId: String,
        epoch: Long,
        holdIds: List<String>,
    ): IsolationHoldsSnapshot = releaseWhere(profileId, epoch, holdIds) { it.tabId == null }

    /**
     * Records on the open hold [holdId] the tab the engine creates for it,
     * [tabId], before the tab can load. Called by the engine's own call, so
     * not fenced: an app half that replaced the one that opened the tab judges
     * the open by it ([IsolationHold.tabId]). A hold that is not there (the
     * call carried none, or it ended) records nothing.
     */
    fun recordTab(profileId: String, holdId: String, tabId: String) {
        synchronized(lock) {
            val profile = byProfile[profileId] ?: return
            val hold = profile.holds[holdId] ?: return
            if (hold.tabId == tabId) return
            profile.holds[holdId] = hold.copy(tabId = tabId)
            profile.revision++
        }
    }

    /**
     * [recordTab] for the committed profile, for the engine's calls that
     * create a tab. Nothing when none is committed, or no hold is named.
     */
    fun recordTab(holdId: String?, tabId: String) {
        holdId ?: return
        val profileId = ActiveProfile.committedProfileId ?: return
        recordTab(profileId, holdId, tabId)
    }

    /**
     * Applies [change] to [profileId]'s holds for the app half [epoch] names,
     * raising their revision when it reports a change, and returns them after
     * it.
     */
    private fun mutate(
        profileId: String,
        epoch: Long,
        change: (ProfileHolds) -> Boolean,
    ): IsolationHoldsSnapshot = fenced(epoch) {
        val profile = profileHolds(profileId)
        if (change(profile)) profile.revision++
        snapshotOf(profileId, epoch)
    }

    /**
     * Runs [call] under [lock] for the app half [epoch] names while it is the
     * newest ([AppHalfEpoch.whileCurrent]); throws [StaleEpochException] once
     * a newer one has begun.
     */
    private fun <T : Any> fenced(epoch: Long, call: () -> T): T =
        AppHalfEpoch.whileCurrent(epoch) { synchronized(lock, call) }
            ?: throw StaleEpochException(epoch, AppHalfEpoch.current)

    /** Ends those of [holdIds] for [profileId] that [predicate] accepts. */
    private fun releaseWhere(
        profileId: String,
        epoch: Long,
        holdIds: List<String>,
        predicate: (IsolationHold) -> Boolean,
    ): IsolationHoldsSnapshot = mutate(profileId, epoch) { profile ->
        var changed = false
        for (holdId in holdIds) {
            val held = profile.holds[holdId] ?: continue
            if (predicate(held)) {
                profile.holds.remove(holdId)
                changed = true
            }
        }
        changed
    }

    /** Under [lock]. */
    private fun profileHolds(profileId: String): ProfileHolds =
        byProfile.getOrPut(profileId, ::ProfileHolds)

    /** Under [lock]. */
    private fun snapshotOf(profileId: String, epoch: Long): IsolationHoldsSnapshot {
        val profile = byProfile[profileId]
        return IsolationHoldsSnapshot(
            epoch = epoch,
            revision = profile?.revision ?: 0L,
            holds = profile?.holds?.values?.toList().orEmpty(),
        )
    }

    /** The end of the process, for tests that share it. */
    @VisibleForTesting
    internal fun reset() {
        synchronized(lock) {
            byProfile.clear()
            bound = null
        }
    }
}

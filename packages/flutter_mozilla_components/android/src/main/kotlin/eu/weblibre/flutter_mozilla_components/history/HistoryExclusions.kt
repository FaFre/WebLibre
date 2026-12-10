/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.history

import android.content.Context
import android.content.SharedPreferences
import androidx.annotation.VisibleForTesting
import androidx.core.content.edit
import eu.weblibre.flutter_mozilla_components.ProfilePrefs
import eu.weblibre.flutter_mozilla_components.pigeons.HistoryExclusionReadOrder
import eu.weblibre.flutter_mozilla_components.startup.AppHalfEpoch

private const val EXCLUDED_TAB_IDS_PREF = "browser.weblibre.excludedHistoryTabIds"
private const val EXCLUDED_CONTEXT_IDS_PREF = "browser.weblibre.excludedHistoryContextIds"

/**
 * Which sessions must not record browsing history ("Exclude from History" /
 * incognito container).
 *
 * WebLibre's container membership lives in Dart, so the decision is replicated
 * here as a snapshot of tab ids and consulted by [TabScopedHistoryDelegate] —
 * the delegate each engine session runs — at record time. Keying on the tab is
 * what makes the feature work for containers *without* cookie isolation: those
 * share the default Gecko context, so a contextId can't tell their visits apart,
 * while the session that produced the visit always can.
 *
 * Resolution, in order:
 *  1. [excludedTabIds] — the replicated answer for a tab WebLibre knows about.
 *  2. [excludedContextIds] — the container's Gecko contextual identity. Covers
 *     cookie-isolated containers before the first snapshot lands (cold start,
 *     and the headless external path where no Flutter engine ever attaches).
 *  3. A provisional mark ([markProvisional]) — a tab that exists natively before
 *     WebLibre has a row for it: one just created in an excluded container, or
 *     one an excluded session opened via `window.open`. Honored only while the
 *     tab is missing from [knownTabIds], i.e. until the snapshot that covers it
 *     arrives and answers authoritatively.
 *  4. A Custom Tab's containers ([registerCustomTab]) in
 *     [excludedContainerIds]: a Custom Tab has no row, so this is how it follows
 *     its containers in and out of history while it is open.
 *
 * Dart's reads are ordered by [HistoryExclusionReadOrder]: by epoch across
 * app halves ([AppHalfEpoch]), by generation within one. Custom Tabs outlive the
 * app half that opened them (a hot restart, or Android recreating Flutter while
 * Gecko lives on), so their launch marks are ordered against snapshots of
 * whichever half comes next.
 *
 * Ambiguity resolves to "excluded": a dropped visit is recoverable by revisiting
 * the page, a leaked one is not.
 *
 * All state is read and written under one lock. A lookup runs on Gecko's I/O
 * dispatcher while [update] runs on the platform thread, and one that saw half
 * an update could miss both protections at once: the old container snapshot,
 * and a Custom Tab's launch mark already retired by the new one.
 */
object HistoryExclusions {
    private val lock = Any()

    private var excludedTabIds: Set<String> = emptySet()

    private var knownTabIds: Set<String> = emptySet()

    private var excludedContextIds: Set<String> = emptySet()

    private val provisionalTabIds = HashSet<String>()

    /**
     * Ids of the containers excluded from history. Not persisted: they only
     * serve the Custom Tabs in [customTabContainers], which a live Dart opened
     * and which do not outlive the process.
     */
    private var excludedContainerIds: Set<String> = emptySet()

    /** The containers each open Custom Tab follows ([registerCustomTab]). */
    private val customTabContainers = HashMap<String, Set<String>>()

    /**
     * For each Custom Tab still held by the exclusion read as it opened, where
     * that read stands ([registerCustomTab]).
     */
    private val customTabLaunchOrders = HashMap<String, HistoryExclusionReadOrder>()

    /** The epoch of the last snapshot [update] applied, 0 before the first. */
    private var appliedEpoch = 0L

    /**
     * Whether anything is excluded at all. Read by [FallbackHistoryDelegate],
     * which has no session to ask about and therefore records only while this is
     * false.
     */
    val anyExclusionActive: Boolean
        get() = synchronized(lock) {
            excludedTabIds.isNotEmpty() ||
                excludedContextIds.isNotEmpty() ||
                provisionalTabIds.isNotEmpty() ||
                customTabContainers.values.any(::followsExcludedContainer)
        }

    /**
     * Whether container [containerId] is excluded from history as the last
     * snapshot says: for a window that has no row yet and runs in storage no
     * container calls its own (an isolation group's).
     */
    fun isContainerExcluded(containerId: String): Boolean =
        synchronized(lock) { containerId in excludedContainerIds }

    /** Whether one of a Custom Tab's [containers] is excluded. Under [lock]. */
    private fun followsExcludedContainer(containers: Set<String>?): Boolean =
        containers?.any { it in excludedContainerIds } == true

    /** Whether [tabId] (running under [contextId]) must skip history recording. */
    fun isExcluded(tabId: String?, contextId: String?): Boolean = synchronized(lock) {
        if (contextId != null && contextId in excludedContextIds) {
            return true
        }

        if (tabId == null) {
            return false
        }

        if (tabId in excludedTabIds) {
            return true
        }

        if (followsExcludedContainer(customTabContainers[tabId])) {
            return true
        }

        return tabId !in knownTabIds && tabId in provisionalTabIds
    }

    /**
     * What [delegate]'s session must do: what was fixed when its tab left the
     * store ([forget]), else [isExcluded] for its tab and context.
     */
    internal fun isExcluded(delegate: TabScopedHistoryDelegate): Boolean = synchronized(lock) {
        delegate.retiredExclusion ?: isExcluded(delegate.tabId, delegate.contextId)
    }

    /**
     * Whether WebLibre holds a row for [tabId], i.e. whether the replicated
     * snapshot is authoritative about it. False for a session that only exists
     * natively so far, and for one WebLibre never tracks (a custom tab).
     */
    fun isTracked(tabId: String): Boolean = synchronized(lock) { tabId in knownTabIds }

    /**
     * Exclude a tab WebLibre has no row for yet. Superseded by the next snapshot
     * that lists [tabId], which may well say the tab is not excluded after all —
     * this only has to hold the line until then. For a Custom Tab, see
     * [registerCustomTab].
     */
    fun markProvisional(tabId: String) {
        synchronized(lock) { provisionalTabIds.add(tabId) }
    }

    /**
     * Whether a snapshot read at [snapshot] began after the read at [launch]
     * ended, and so knows at least as much: a later app half, or a higher
     * generation in the same one. Dart takes a snapshot's generation before
     * its read and a Custom Tab's after.
     */
    private fun supersedes(
        snapshot: HistoryExclusionReadOrder,
        launch: HistoryExclusionReadOrder,
    ): Boolean = snapshot.epoch > launch.epoch ||
        (snapshot.epoch == launch.epoch && snapshot.generation > launch.generation)

    /**
     * A Custom Tab, before it is added, that stays out of history while any of
     * [containerIds] is excluded: the container it opens in, and the one shown
     * where it was opened. [excludedNow] is whether one of them is excluded as
     * the tab opens, read from Dart's database in the read at [order]: a
     * provisional mark, since the [excludedContainerIds] held here may predate
     * it.
     *
     * The first [update] ordered after [order] retires the mark ([supersedes]).
     * From then on the tab follows its containers in and out of history. An
     * older snapshot arriving late leaves the mark in place. A read by an app
     * half older than the one whose snapshot is in force is superseded
     * already, so it leaves no mark. Without a container or an order, nothing
     * ever answers for the tab, so the mark lasts until [forget].
     */
    fun registerCustomTab(
        tabId: String,
        containerIds: Collection<String>,
        excludedNow: Boolean,
        order: HistoryExclusionReadOrder?,
    ) {
        synchronized(lock) {
            if (containerIds.isNotEmpty()) customTabContainers[tabId] = containerIds.toSet()
            if (!excludedNow) return

            if (containerIds.isEmpty() || order == null) {
                provisionalTabIds.add(tabId)
            } else if (order.epoch >= appliedEpoch) {
                provisionalTabIds.add(tabId)
                customTabLaunchOrders[tabId] = order
            }
        }
    }

    /**
     * A Custom Tab [openerId] opens as a window, before it is added: it
     * follows the opener's containers ([registerCustomTab]) and, while the
     * opener's exclusion read at launch still holds, holds it too, retired by
     * the same snapshot. One opened under an excluded context is excluded by
     * that context already.
     */
    fun registerCustomTabOpenedBy(tabId: String, openerId: String) {
        synchronized(lock) {
            customTabContainers[openerId]?.let { customTabContainers[tabId] = it }
            if (openerId in provisionalTabIds && openerId !in knownTabIds) {
                provisionalTabIds.add(tabId)
                customTabLaunchOrders[openerId]?.let { customTabLaunchOrders[tabId] = it }
            }
        }
    }

    /**
     * Drop a closed tab's provisional mark and containers so neither can grow
     * unbounded.
     */
    private fun forget(tabId: String) {
        synchronized(lock) {
            provisionalTabIds.remove(tabId)
            customTabContainers.remove(tabId)
            customTabLaunchOrders.remove(tabId)
        }
    }

    /**
     * [forget] for a tab leaving the store whose session runs [retiring]:
     * that delegate keeps the answer it has now through the teardown that
     * follows ([TabScopedHistoryDelegate.retiredExclusion]). One step under
     * the lock, so no lookup falls between the answer being fixed and the
     * marks it came from going.
     */
    internal fun forget(tabId: String, retiring: TabScopedHistoryDelegate?) {
        synchronized(lock) {
            if (retiring != null && retiring.retiredExclusion == null) {
                retiring.retiredExclusion = isExcluded(retiring.tabId, retiring.contextId)
            }
            forget(tabId)
        }
    }

    @VisibleForTesting
    internal fun forgetAll() {
        synchronized(lock) {
            provisionalTabIds.clear()
            customTabContainers.clear()
            customTabLaunchOrders.clear()
        }
    }

    /**
     * Replace the replicated snapshot, read at [order]. Persisted (except
     * [knownTabIds] and [excludedContainerIds], which are only meaningful while
     * Dart is live) so a cold start on the headless path still knows which
     * sessions to keep out of Places.
     *
     * Ignored, persisted copy included, when [order] comes from an app half
     * older than the newest [AppHalfEpoch] named: the half that sent it has
     * been replaced, and its snapshot must not undo the newer half's, nor
     * retire a mark it never read past. What the replaced halves pushed stays
     * in force until the newer half's first snapshot.
     */
    fun update(
        context: Context?,
        excludedTabIds: Collection<String>,
        knownTabIds: Collection<String>,
        excludedContextIds: Collection<String>,
        excludedContainerIds: Collection<String>,
        order: HistoryExclusionReadOrder,
    ) {
        val excludedTabIdSet = excludedTabIds.toSet()
        val excludedContextIdSet = excludedContextIds.toSet()
        val knownTabIdSet = knownTabIds.toSet()
        val excludedContainerIdSet = excludedContainerIds.toSet()

        // The persisted copy too: an earlier half's late snapshot written
        // after the newer half's would be what a cold start reads.
        AppHalfEpoch.whileCurrent(order.epoch) {
            synchronized(lock) {
                appliedEpoch = order.epoch
                this.excludedTabIds = excludedTabIdSet
                this.knownTabIds = knownTabIdSet
                this.excludedContextIds = excludedContextIdSet
                this.excludedContainerIds = excludedContainerIdSet

                // A provisional mark the snapshot now answers for is dead weight, and
                // [anyExclusionActive] counts it — a single stale mark would keep
                // [FallbackHistoryDelegate] refusing to record long after the last
                // container was un-excluded.
                provisionalTabIds.removeAll(knownTabIdSet)
                // A Custom Tab's launch mark, once this snapshot knows at least what
                // its read did ([registerCustomTab]): its containers answer from now.
                // The first snapshot of a new app half retires every mark an
                // earlier half left, in the same step as it replaces the policy.
                customTabLaunchOrders.entries.removeIf { (tabId, launch) ->
                    supersedes(order, launch).also { newer ->
                        if (newer) provisionalTabIds.remove(tabId)
                    }
                }
            }

            val tabIdsKey = profileKey(EXCLUDED_TAB_IDS_PREF)
            val contextIdsKey = profileKey(EXCLUDED_CONTEXT_IDS_PREF)

            // No committed profile means no addressable key. Persisting under the
            // unscoped name instead would hand this profile's exclusions to whichever
            // profile starts next, via the legacy fallback in [readExclusions].
            if (context != null && tabIdsKey != null && contextIdsKey != null) {
                prefs(context).edit {
                    putStringSet(tabIdsKey, excludedTabIdSet)
                    putStringSet(contextIdsKey, excludedContextIdSet)
                    // This profile now has its own value, so the pre-scoping one is
                    // obsolete — and it is profile-independent, so leaving it would
                    // let it resurface as *another* profile's fallback below.
                    remove(EXCLUDED_TAB_IDS_PREF)
                    remove(EXCLUDED_CONTEXT_IDS_PREF)
                }
            }
        }
    }

    /**
     * Restore the last persisted snapshot, discarding whatever the process held
     * before — used on a cold headless start and when components are rebuilt for
     * another profile.
     *
     * [knownTabIds] deliberately stays empty: without Dart there is nothing
     * authoritative to say a tab is *not* excluded, so provisional marks keep
     * applying until a real snapshot arrives. That is exactly why the provisional
     * set has to be dropped here too — its ids belong to the previous profile's
     * tabs, which will never appear in the next [update]'s [knownTabIds] and so
     * could never be cleared, leaving [anyExclusionActive] pinned true (and
     * [FallbackHistoryDelegate] silent) for the rest of the process.
     */
    fun loadPersisted(context: Context) {
        val prefs = prefs(context)
        val persistedTabIds = prefs.readExclusions(EXCLUDED_TAB_IDS_PREF)
        val persistedContextIds = prefs.readExclusions(EXCLUDED_CONTEXT_IDS_PREF)
        synchronized(lock) {
            excludedTabIds = persistedTabIds
            excludedContextIds = persistedContextIds
            knownTabIds = emptySet()
            excludedContainerIds = emptySet()
            provisionalTabIds.clear()
            // The previous profile's Custom Tabs, closed with its components.
            customTabContainers.clear()
            customTabLaunchOrders.clear()
        }
    }

    /**
     * The profile-scoped value, falling back to the unscoped key that predates
     * [profileKey]. Only a device carrying a build from before the keys were
     * scoped can still hold one, and the next [update] drops it — but until then
     * ignoring it would mean a cold headless start with no exclusions at all,
     * which leaks rather than merely dropping a visit.
     */
    private fun SharedPreferences.readExclusions(base: String): Set<String> {
        profileKey(base)?.let { key ->
            getStringSet(key, null)?.let { return it.toSet() }
        }
        return getStringSet(base, emptySet()).orEmpty().toSet()
    }

    /**
     * Always the app-wide default preferences, whichever context a caller hands
     * in, and always keyed to the active profile — see [ProfilePrefs] for why
     * both are load-bearing.
     */
    private fun prefs(context: Context): SharedPreferences = ProfilePrefs.of(context)

    /**
     * Scope a pref key to the active profile, so a headless start under profile B
     * does not restore profile A's excluded ids.
     */
    private fun profileKey(base: String): String? = ProfilePrefs.key(base)
}

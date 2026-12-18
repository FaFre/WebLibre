/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.components

import android.os.Handler
import android.os.Looper
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.ProcessLifecycleOwner
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.withContext
import mozilla.components.browser.session.storage.AutoSave
import mozilla.components.browser.session.storage.RecoverableBrowserState
import mozilla.components.browser.state.selector.normalTabs
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.state.recover.toRecoverableTab
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.support.base.utils.NamedThreadFactory

/**
 * One `Core`'s session saving: its [writer], and the autosave it starts once its
 * session restore has completed. [retire] ends both for good.
 *
 * Every `Core` writes the same session file. One replaced in a living process
 * (the Flutter engine was recreated) used to keep autosaving its outgoing store
 * there, so whichever store saved last decided which tabs the next process
 * restored (F3).
 */
internal class SessionSaving(
    private val createWriter: () -> CurrentStateSessionWriter,
    /** Starts saving through the writer it is given; closing stops it for good. */
    private val createAutoSave: (CurrentStateSessionWriter) -> AutoCloseable,
) {
    private val lock = Any()

    // All guarded by [lock].
    private var writerInstance: CurrentStateSessionWriter? = null
    private var autoSave: AutoCloseable? = null
    private var retired = false

    /** Made on first use; one first asked for after [retire] is retired already. */
    val writer: CurrentStateSessionWriter
        get() = synchronized(lock) {
            writerInstance ?: createWriter().also {
                if (retired) it.retire(flushIfRestored = false)
                writerInstance = it
            }
        }

    /**
     * Starts autosaving, once the session restore has completed. Does nothing once
     * [retire]d: a restore can finish after its `Core` was replaced.
     */
    fun startAutoSave() = synchronized(lock) {
        if (retired || autoSave != null) return@synchronized
        autoSave = createAutoSave(writer)
    }

    /**
     * Stops the autosave, then retires the writer: see [CurrentStateSessionWriter.retire]
     * for [flushIfRestored] and the state returned, which the next `Core` restores
     * instead of the file ([sessionToRestore]). Makes no writer when there is none
     * yet, since nothing could have written through it, nor restored.
     *
     * Runs on the thread that replaces or tears down the `Core`, before the next
     * one restores, and blocks it for a write in progress plus the final one.
     */
    fun retire(flushIfRestored: Boolean): BrowserState? = synchronized(lock) {
        if (retired) return null
        retired = true

        autoSave?.close()
        autoSave = null
        writerInstance?.retire(flushIfRestored)
    }
}

/**
 * The session a full `Core` restores: [outgoing], the state of the restored
 * `Core` it replaces in this process ([SessionSaving.retire]), or else the
 * file, read by [readFile].
 *
 * [outgoing] is taken over from memory although it was just saved: the save can
 * fail, a file whose deletion failed can read as deleted, and a read that fails
 * gives no tabs. Restoring the file then would bring back tabs closed since, or
 * lose the open ones.
 */
internal suspend fun sessionToRestore(
    outgoing: BrowserState?,
    readFile: suspend () -> RecoverableBrowserState?,
): RecoverableBrowserState? =
    if (outgoing != null) recoverableSessionOf(outgoing) else readFile()

/**
 * [read] on [Dispatchers.IO], off the calling thread. AC's `SessionStorage.restore`
 * is a `@WorkerThread` call that reads and parses the whole session file, and a
 * full setup restores from the main thread: 111 tabs held it about 20 ms there
 * (Waydroid, 2026-12-18), more than a frame, and the cost grows with the tabs.
 *
 * The restore then no longer runs as one main-thread task, so other main-thread
 * work can come between its start and the tabs reaching the store. What has to
 * see the restored tabs waits for `restoreComplete`, as
 * `GeckoDeleteBrowsingDataControllerImpl.deletePreviousSessionTabs` and
 * `purgeHistoryOnceRestored` do.
 */
internal suspend fun readSessionFile(
    read: () -> RecoverableBrowserState?,
): RecoverableBrowserState? = withContext(Dispatchers.IO) { read() }

/**
 * [state] as the session file would give it back: AC's `BrowserStateWriter`
 * keeps the normal tabs, and its reader selects the most recently used of them
 * when the selected tab is not one. Null with no normal tab, as for the deleted
 * file an empty session is saved as.
 */
internal fun recoverableSessionOf(state: BrowserState): RecoverableBrowserState? {
    val tabs = state.normalTabs.map { it.toRecoverableTab() }
    if (tabs.isEmpty()) return null
    val selectedTabId = state.selectedTabId?.takeIf { id -> tabs.any { it.state.id == id } }
        ?: tabs.maxBy { it.state.lastAccess }.state.id
    return RecoverableBrowserState(
        tabs = tabs,
        selectedTabId = selectedTabId,
        isTranslationsEngineSupported = state.translationEngine.isEngineSupported,
    )
}

/**
 * AC's [AutoSave] with the triggers a full `Core` has always used (every 30 s in
 * the foreground, on going to the background, and when the tabs change), which
 * [close] stops for good.
 *
 * AC's own cannot be stopped: its periodic and background triggers observe the
 * process lifecycle for as long as the process lives. Here they observe a mirror
 * of it that stops following on [close], schedule on an executor [close] shuts
 * down, and launch their saves and the change monitor in a scope [close] cancels.
 * A save already writing finishes; the writer's retirement waits for it.
 *
 * Made and closed on the main thread, where lifecycles are observed.
 */
internal class SessionAutoSave(
    store: BrowserStore,
    storage: AutoSave.Storage,
    parentScope: CoroutineScope,
    private val processLifecycle: Lifecycle = ProcessLifecycleOwner.get().lifecycle,
    periodicInterval: Long = 30,
    periodicUnit: TimeUnit = TimeUnit.SECONDS,
    minimumIntervalMs: Long = AutoSave.DEFAULT_INTERVAL_MILLISECONDS,
) : AutoCloseable {
    private val job = SupervisorJob(parentScope.coroutineContext[Job])
    private val scope = CoroutineScope(parentScope.coroutineContext + job)
    private val scheduler =
        Executors.newSingleThreadScheduledExecutor(NamedThreadFactory("AutoSave"))

    private val mirror = object : LifecycleOwner {
        override val lifecycle = LifecycleRegistry(this)
    }

    @Volatile
    private var closed = false

    private val follower = LifecycleEventObserver { _, event ->
        // An event already on its way when [close] ran must not start the
        // periodic trigger on the executor it shut down.
        if (!closed) mirror.lifecycle.handleLifecycleEvent(event)
    }

    init {
        processLifecycle.addObserver(follower)
        AutoSave(store, storage, minimumIntervalMs, scope)
            .periodicallyInForeground(periodicInterval, periodicUnit, scheduler, mirror.lifecycle)
            .whenGoingToBackground(mirror.lifecycle)
            .whenSessionsChange(scope)
    }

    override fun close() {
        if (closed) return
        closed = true
        job.cancel()

        val stopFollowing: () -> Unit = {
            processLifecycle.removeObserver(follower)
            scheduler.shutdownNow()
        }
        if (Looper.myLooper() == Looper.getMainLooper()) {
            stopFollowing()
        } else {
            Handler(Looper.getMainLooper()).post(stopFollowing)
        }
    }
}

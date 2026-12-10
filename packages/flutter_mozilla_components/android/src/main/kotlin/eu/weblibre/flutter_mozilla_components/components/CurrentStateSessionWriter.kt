/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.components

import java.io.IOException
import mozilla.components.browser.session.storage.AutoSave
import mozilla.components.browser.state.selector.normalTabs
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.support.base.log.logger.Logger

/**
 * The only writer of the session file: [AutoSave] and explicit saves both go
 * through it.
 *
 * Every write is serialized and saves the store's state as it is *at write time*,
 * ignoring the snapshot it was handed. [AutoSave] reads the store and then writes,
 * and nothing orders that against a save made elsewhere — so an autosave that read
 * the tabs just before they were all removed could otherwise land after the save
 * that recorded their removal, and bring them back on the next launch. Here, a
 * later write always reads a state at least as new as the one before it, so the
 * file can never move backwards.
 *
 * That holds for one writer, and each `Core` has its own. A `Core` replaced in a
 * living process (the Flutter engine was recreated) [retire]s its writer before
 * the new one restores, so nothing that still holds the outgoing store — a queued
 * autosave, a late explicit save — can write it over the session the new store
 * restored.
 */
class CurrentStateSessionWriter(
    private val delegate: AutoSave.Storage,
    private val currentState: () -> BrowserState,
    /**
     * Whether no session is left on disk. A session with no normal tabs is saved
     * by deleting the file, and `SessionStorage.save` reports that as a success
     * without checking it happened.
     */
    private val isCleared: () -> Boolean,
) : AutoSave.Storage {
    private val lock = Any()

    /** Guarded by [lock]. See [retire]. */
    private var retired = false

    /**
     * Saves the current state; [state] is deliberately ignored. See the class docs.
     * Writes nothing once [retire]d, and returns false.
     */
    override fun save(state: BrowserState): Boolean = saveCurrentState()

    /** Writes the store's current state to disk before returning; nothing once [retire]d. */
    fun saveCurrentState(): Boolean = synchronized(lock) {
        !retired && delegate.save(currentState())
    }

    /**
     * Ends this writer: no write starts after this returns, and one in progress
     * has finished.
     *
     * With [flushIfRestored], first saves the current state once more, but only if
     * the store's session restore has completed: a store that is still restoring,
     * or an external one, which never restores, may hold no normal tab, and saving
     * that deletes a valid session file. Pass it only for a full store.
     *
     * Returns the state that final save wrote, for a `Core` replacing this one in
     * the same process to restore instead of reading the file back; null when
     * there was none to write, and the file is the session. Whether the write
     * landed cannot be known for sure: a deletion that failed reads as done when
     * the read fails too, and a read that fails gives no tabs. A failure that is
     * seen, checked as [saveCurrentStateOrThrow] checks a write, is logged.
     */
    fun retire(flushIfRestored: Boolean): BrowserState? = synchronized(lock) {
        if (retired) return null
        retired = true

        if (!flushIfRestored) return null
        val state = currentState()
        if (!state.restoreComplete) return null
        try {
            writeOrThrow(state)
        } catch (e: IOException) {
            logger.warn("Could not save the session before retiring its writer", e)
        }
        state
    }

    /**
     * Runs [block] while no write is in progress or can start: the file holds what
     * the last write saved, and any later write reads the store after [block]
     * returns.
     *
     * For reading the file next to the store as one consistent picture. The file
     * lock inside `SessionStorage` alone does not give that: a write reads the
     * store before it takes the file lock, so a read in between sees the old file
     * while the write about to land still carries a state from before.
     */
    fun <T> whileNotWriting(block: () -> T): T = synchronized(lock) { block() }

    /**
     * Like [saveCurrentState], for a deletion that must be on disk when it returns:
     * throws instead of reporting a failed write, so the caller does not count the
     * deletion as done while the old session file still holds the removed tabs.
     *
     * `SessionStorage.save` returns false on an I/O failure (a full disk, say)
     * rather than throwing, and does not check the file deletion that saving an
     * empty session is — both are checked here, under the same lock as the write.
     * Throws as well once [retire]d.
     */
    fun saveCurrentStateOrThrow() = synchronized(lock) {
        // A store nobody saves any more: the removal reached only memory.
        if (retired) throw IOException("The session writer was retired")

        writeOrThrow(currentState())
    }

    /** Writes [state], throwing when it is not what the file holds now. Under [lock]. */
    private fun writeOrThrow(state: BrowserState) {
        if (!delegate.save(state)) {
            throw IOException("Writing the session file failed")
        }
        if (state.normalTabs.isEmpty() && !isCleared()) {
            throw IOException("Removing the session file failed")
        }
    }

    private companion object {
        val logger = Logger("CurrentStateSessionWriter")
    }
}

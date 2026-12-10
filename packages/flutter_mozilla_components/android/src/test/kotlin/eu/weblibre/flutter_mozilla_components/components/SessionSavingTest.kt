/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/. */

package eu.weblibre.flutter_mozilla_components.components

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import mozilla.components.browser.session.storage.AutoSave
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.state.createTab

/**
 * A Core's session saving across its replacement (F3): the outgoing Core's
 * autosave stops, its last state is saved only if its restore completed, and
 * nothing it holds writes the session file afterwards.
 */
class SessionSavingTest {
    private val events = mutableListOf<String>()
    private var state = BrowserState(
        tabs = listOf(createTab("https://example.org")),
        restoreComplete = true,
    )
    private var writersCreated = 0
    private var autoSavesCreated = 0

    /** What every write reports, as `SessionStorage.save` does on an I/O failure. */
    private var writesSucceed = true

    private val storage = object : AutoSave.Storage {
        override fun save(state: BrowserState): Boolean {
            events += "saved ${state.tabs.size}"
            return writesSucceed
        }
    }

    private val saving = SessionSaving(
        createWriter = {
            writersCreated++
            CurrentStateSessionWriter(storage, { state }, isCleared = { true })
        },
        createAutoSave = {
            autoSavesCreated++
            AutoCloseable { events += "autosave stopped" }
        },
    )

    @Test
    fun `retiring stops the autosave before saving the restored store once more`() {
        saving.startAutoSave()

        saving.retire(flushIfRestored = true)

        assertEquals(listOf("autosave stopped", "saved 1"), events)
    }

    @Test
    fun `the restored state is handed to the next Core, saved or not`() {
        saving.startAutoSave()
        writesSucceed = false

        assertEquals(state, saving.retire(flushIfRestored = true))
    }

    @Test
    fun `a store still restoring hands nothing over`() {
        // The file is the session it was restoring, for the next Core to read.
        state = BrowserState()
        saving.startAutoSave()

        assertNull(saving.retire(flushIfRestored = true))
        assertEquals(listOf("autosave stopped"), events)
    }

    @Test
    fun `a restore that finishes after retirement starts no autosave`() {
        // The outgoing Core's restore was still running when it was replaced.
        saving.retire(flushIfRestored = true)

        saving.startAutoSave()

        assertEquals(0, autoSavesCreated)
    }

    @Test
    fun `retiring before any write creates no writer`() {
        // Creating one would build the outgoing Core's session storage, and with
        // it its engine, only to retire it.
        saving.retire(flushIfRestored = true)

        assertEquals(0, writersCreated)
        assertEquals(emptyList(), events)
    }

    @Test
    fun `a writer first asked for after retirement writes nothing`() {
        saving.retire(flushIfRestored = true)

        assertFalse(saving.writer.saveCurrentState())
        assertEquals(emptyList(), events)
    }

    @Test
    fun `retiring twice saves once`() {
        saving.writer
        saving.retire(flushIfRestored = true)
        state = BrowserState(restoreComplete = true)

        saving.retire(flushIfRestored = true)

        assertEquals(listOf("saved 1"), events)
    }

    @Test
    fun `the autosave starts once`() {
        saving.startAutoSave()
        saving.startAutoSave()

        assertEquals(1, autoSavesCreated)
    }
}

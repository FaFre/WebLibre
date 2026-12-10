/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/. */

package eu.weblibre.flutter_mozilla_components.components

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlinx.coroutines.runBlocking
import mozilla.components.browser.session.storage.RecoverableBrowserState
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.state.createTab
import mozilla.components.browser.state.state.recover.toRecoverableTab
import mozilla.components.concept.engine.EngineSessionState
import org.mockito.Mockito.mock

/**
 * What a full Core restores after its predecessor in the same process retired
 * (F3): the predecessor's restored state, taken over from memory, or else the
 * file. Reading back the file the predecessor just saved to can give an older
 * session (a failed write or deletion) or none (a failed read).
 */
class SessionToRestoreTest {
    /** The session file, as the outgoing Core saved it last. */
    private val olderFile = RecoverableBrowserState(
        tabs = listOf(createTab("https://closed.example", id = "closed").toRecoverableTab()),
        selectedTabId = "closed",
    )

    @Test
    fun `a replacement restores its predecessor's state, not the file`() = runBlocking {
        // "closed" was closed and "opened" opened since the last save that landed.
        val outgoing = BrowserState(
            tabs = listOf(createTab("https://opened.example", id = "opened")),
            selectedTabId = "opened",
            restoreComplete = true,
        )
        var fileRead = false

        val restored = sessionToRestore(outgoing) {
            fileRead = true
            olderFile
        }

        assertFalse(fileRead)
        assertEquals(listOf("opened"), restored?.tabs?.map { it.state.id })
        assertEquals("opened", restored?.selectedTabId)
    }

    @Test
    fun `a replacement with nothing handed over restores the file`() = runBlocking {
        // The predecessor was external, or still restoring that file.
        assertSame(olderFile, sessionToRestore(outgoing = null) { olderFile })
    }

    @Test
    fun `a predecessor with every tab closed hands over no tab`() = runBlocking {
        // The file may have kept the closed tabs, its deletion having failed.
        val emptied = BrowserState(restoreComplete = true)

        assertNull(sessionToRestore(emptied) { olderFile })
    }

    @Test
    fun `a handed-over session is restored as the file would give it back`() {
        val engineState = mock(EngineSessionState::class.java)
        val state = BrowserState(
            tabs = listOf(
                createTab("https://a.example", id = "a", lastAccess = 1),
                createTab("https://p.example", id = "p", private = true, lastAccess = 3),
                createTab("https://b.example", id = "b", lastAccess = 2, engineSessionState = engineState),
            ),
            // Private tabs are not saved, so the reader picks the most recently
            // used tab that was.
            selectedTabId = "p",
        )

        val session = recoverableSessionOf(state)

        assertEquals(listOf("a", "b"), session?.tabs?.map { it.state.id })
        assertEquals("b", session?.selectedTabId)
        assertSame(engineState, session?.tabs?.last()?.engineSessionState)
    }

    @Test
    fun `a selected normal tab stays selected`() {
        val state = BrowserState(
            tabs = listOf(
                createTab("https://a.example", id = "a", lastAccess = 1),
                createTab("https://b.example", id = "b", lastAccess = 2),
            ),
            selectedTabId = "a",
        )

        assertEquals("a", recoverableSessionOf(state)?.selectedTabId)
    }
}

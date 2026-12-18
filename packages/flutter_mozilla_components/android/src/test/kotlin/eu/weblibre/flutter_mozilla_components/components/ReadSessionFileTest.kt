/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.components

import java.util.concurrent.Executors
import kotlin.test.Test
import kotlin.test.assertNotNull
import kotlin.test.assertNotSame
import kotlin.test.assertSame
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.runBlocking
import mozilla.components.browser.session.storage.RecoverableBrowserState
import mozilla.components.browser.state.state.createTab
import mozilla.components.browser.state.state.recover.toRecoverableTab

/**
 * A full setup restores from the main thread, and reading the session file there
 * held it about 20 ms at 111 tabs (S9). The read runs on another thread.
 */
class ReadSessionFileTest {
    private val file = RecoverableBrowserState(
        tabs = listOf(createTab("https://example.org", id = "tab").toRecoverableTab()),
        selectedTabId = "tab",
    )

    @Test
    fun `the session file is read off the thread that restores`() {
        // Called as the restore calls it, with the dispatcher it uses in production.
        var restoringThread: Thread? = null
        val restoring = Executors.newSingleThreadExecutor { Thread(it).also { t -> restoringThread = t } }
            .asCoroutineDispatcher()
        try {
            var readOn: Thread? = null

            val restored = runBlocking(restoring) {
                readSessionFile {
                    readOn = Thread.currentThread()
                    file
                }
            }

            assertNotNull(restoringThread)
            assertNotNull(readOn)
            assertNotSame(restoringThread, readOn)
            assertSame(file, restored)
        } finally {
            restoring.close()
        }
    }
}

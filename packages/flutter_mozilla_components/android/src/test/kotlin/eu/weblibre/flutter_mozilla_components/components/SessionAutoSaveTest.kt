/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/. */

package eu.weblibre.flutter_mozilla_components.components

import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import mozilla.components.browser.session.storage.AutoSave
import mozilla.components.browser.state.action.TabListAction
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.state.createTab
import mozilla.components.browser.state.store.BrowserStore
import org.junit.After
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * AC's autosave triggers, as a Core owns them: they run until [SessionAutoSave.close]
 * and never after. AC's own [AutoSave] cannot be stopped, so a replaced Core kept
 * saving its outgoing store over the session the new one restored (F3).
 */
@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class SessionAutoSaveTest {
    /** Stands in for the process lifecycle. */
    private val process = object : LifecycleOwner {
        override val lifecycle = LifecycleRegistry(this)
    }

    private val saves = AtomicInteger()
    private val storage = object : AutoSave.Storage {
        override fun save(state: BrowserState): Boolean {
            saves.incrementAndGet()
            return true
        }
    }
    private val store = BrowserStore()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
    private var autoSave: SessionAutoSave? = null

    private fun start(periodicMs: Long = 20) = SessionAutoSave(
        store = store,
        storage = storage,
        parentScope = scope,
        processLifecycle = process.lifecycle,
        periodicInterval = periodicMs,
        periodicUnit = TimeUnit.MILLISECONDS,
        minimumIntervalMs = 0,
    ).also { autoSave = it }

    @After
    fun tearDown() {
        autoSave?.close()
    }

    private fun waitForSaves(atLeast: Int, poke: () -> Unit = {}) {
        val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5)
        while (saves.get() < atLeast && System.nanoTime() < deadline) {
            poke()
            Thread.sleep(20)
        }
        assertTrue(saves.get() >= atLeast, "expected $atLeast saves, saw ${saves.get()}")
    }

    private var tabs = 0

    private fun openTab() {
        store.dispatch(TabListAction.AddTabAction(createTab("https://example.org/${tabs++}")))
    }

    @Test
    fun `saves periodically while the process is in the foreground`() {
        process.lifecycle.currentState = Lifecycle.State.RESUMED
        start()

        waitForSaves(2)
    }

    @Test
    fun `saves when the tabs change`() {
        process.lifecycle.currentState = Lifecycle.State.CREATED
        start()

        // The change monitor subscribes on another thread and ignores the state
        // it starts with, so keep changing the tabs until one change is seen.
        waitForSaves(1, poke = ::openTab)
    }

    @Test
    fun `saves when the process goes to the background`() {
        process.lifecycle.currentState = Lifecycle.State.RESUMED
        start(periodicMs = TimeUnit.HOURS.toMillis(1))

        process.lifecycle.currentState = Lifecycle.State.CREATED

        waitForSaves(1)
    }

    @Test
    fun `closing stops every trigger`() {
        process.lifecycle.currentState = Lifecycle.State.RESUMED
        val autoSave = start()
        waitForSaves(1)

        autoSave.close()
        Thread.sleep(100)
        val before = saves.get()
        // Background, foreground again (which would schedule on the executor
        // closing shut down), and a change to the tabs.
        process.lifecycle.currentState = Lifecycle.State.CREATED
        process.lifecycle.currentState = Lifecycle.State.RESUMED
        repeat(5) { openTab() }
        Thread.sleep(300)

        assertEquals(before, saves.get())
    }
}

/*
 * Copyright (c) 2024-2026 Fabian Freund.
 *
 * This file is part of WebLibre
 * (see https://weblibre.eu).
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU Affero General Public License as
 * published by the Free Software Foundation, either version 3 of the
 * License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Affero General Public License for more details.
 *
 * You should have received a copy of the GNU Affero General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>.
 */
package eu.weblibre.flutter_mozilla_components.startup

import android.content.Context
import android.net.Uri
import androidx.core.content.FileProvider
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class QueuedLaunchFileProviderTest {
    private val context: Context = RuntimeEnvironment.getApplication()

    private val authority get() = "${context.packageName}.queued_launches"

    /**
     * `FileProvider` keeps each authority's roots for the life of the process,
     * which is fixed there, but every Robolectric test gets a cache directory of
     * its own: the roots an earlier test left point at a directory that is gone.
     */
    @Before
    fun forgetEarlierTestsRoots() {
        val cache = FileProvider::class.java.getDeclaredField("sCache")
            .apply { isAccessible = true }
            .get(null) as MutableMap<*, *>
        synchronized(cache) { cache.clear() }
    }

    /** A file at [relative] under [root], as Dart's `BrokeredPayloads` writes one. */
    private fun file(relative: String, contents: String = "%PDF-1.7", root: File = context.cacheDir) =
        File(root, relative).apply {
            parentFile!!.mkdirs()
            writeText(contents)
        }

    @Test
    fun `a queued copy opens as content from the app's own provider`() {
        // The engine refuses file: loads, so the copy is handed on as content:.
        val copy = file("brokered_launches/entry/data")

        val uri = Uri.parse(assertNotNull(QueuedLaunchFileProvider.contentUriFor(context, copy.path)))

        assertEquals("content", uri.scheme)
        assertEquals(authority, uri.authority)
        assertEquals(
            "%PDF-1.7",
            context.contentResolver.openInputStream(uri)!!.use { it.reader().readText() },
        )
    }

    @Test
    fun `nothing outside the queued copies has a URI`() {
        File(context.cacheDir, "brokered_launches").mkdirs()

        for (outside in listOf(
            file("other/data"),
            file("brokered_launches/../other/data"),
            file("brokered_launches/entry/data", root = context.filesDir),
        )) {
            assertNull(QueuedLaunchFileProvider.contentUriFor(context, outside.path), outside.path)
        }
    }

    @Test
    fun `a crafted URI cannot reach past the queued copies`() {
        // Another app can hand the browser any content: URI to open; whatever
        // this provider serves, the engine reads.
        file("secret", contents = "cookies")
        file("brokered_launches/entry/data")

        assertFailsWith<SecurityException> {
            context.contentResolver.openInputStream(
                Uri.parse("content://$authority/queued/..%2Fsecret"),
            )
        }
    }

    @Test
    fun `no other app may read it`() {
        val provider = assertNotNull(context.packageManager.resolveContentProvider(authority, 0))

        assertFalse(provider.exported)
    }
}

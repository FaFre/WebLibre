/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.services

import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.OutputStream
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import mozilla.components.browser.state.state.content.DownloadState
import mozilla.components.feature.downloads.filewriter.DownloadFileWriter
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** A download that goes on after its connection dropped, and where its parts end up. */
@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class ContinuingDownloadFileWriterTest {
    /** As AC's writer does while the first part is still being written: a new file every time. */
    private val files = mutableListOf<ByteArrayOutputStream>()
    private val writer = ContinuingDownloadFileWriter(
        object : DownloadFileWriter {
            override fun useFileStream(
                download: DownloadState,
                append: Boolean,
                shouldUseScopedStorage: Boolean,
                onUpdateState: (DownloadState) -> Unit,
                block: (OutputStream) -> Unit,
            ) {
                onUpdateState(download)
                block(ByteArrayOutputStream().also(files::add))
            }
        },
    )
    private val updates = mutableListOf<DownloadState>()

    private fun download(id: String) = DownloadState("https://site.example/$id", fileName = "file.bin", id = id)

    private fun write(id: String, append: Boolean = false, block: (OutputStream) -> Unit) =
        writer.useFileStream(download(id), append, true, updates::add, block)

    private fun contents() = files.map { it.toString() }

    @Test
    fun `the rest goes into the file the first part is in`() {
        write("a") { first ->
            first.write("first ".toByteArray())
            write("a", append = true) { it.write("rest".toByteArray()) }
        }

        assertEquals(listOf("first rest"), contents())
        // The continuation's state is still reported, as AC's writer does.
        assertEquals(listOf("a", "a"), updates.map { it.id })
    }

    @Test
    fun `a file that is finished is left to AC's writer`() {
        write("a") { it.write("paused".toByteArray()) }
        write("a", append = true) { it.write("resumed".toByteArray()) }

        assertEquals(listOf("paused", "resumed"), contents())
    }

    @Test
    fun `starting over does not go behind the part already written`() {
        // The server ignored the range and sends the whole file again.
        write("a") { first ->
            first.write("first ".toByteArray())
            write("a", append = false) { it.write("whole file".toByteArray()) }
        }

        assertEquals(listOf("first ", "whole file"), contents())
    }

    @Test
    fun `a failed download leaves no stream behind`() {
        assertFailsWith<IOException> {
            write("a") { throw IOException("offline") }
        }
        write("a", append = true) { it.write("retried".toByteArray()) }

        assertEquals(listOf("", "retried"), contents())
    }
}

/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.services

import java.io.OutputStream
import mozilla.components.browser.state.state.content.DownloadState
import mozilla.components.feature.downloads.filewriter.DownloadFileWriter

/**
 * Keeps a download whose connection dropped in one file.
 *
 * AC then fetches the rest itself, from inside the block that still writes the
 * first part (`AbstractFetchDownloadService.copyInChunks`), and asks [writer] to
 * append to the file. `DefaultDownloadFileWriter` looks for it in MediaStore,
 * which does not list a file that is still being written, so it creates a second
 * one: two broken pieces, shown as a finished download. Here the rest goes to
 * the stream that is already open.
 */
internal class ContinuingDownloadFileWriter(
    private val writer: DownloadFileWriter,
) : DownloadFileWriter {
    private class Open(val downloadId: String, val stream: OutputStream)

    /**
     * Per thread, as the continuation runs on the one writing the first part.
     * Resume after a pause runs on another, where the first part's stream may be
     * about to close; by then the file is found.
     */
    private val open = ThreadLocal<Open?>()

    override fun useFileStream(
        download: DownloadState,
        append: Boolean,
        shouldUseScopedStorage: Boolean,
        onUpdateState: (DownloadState) -> Unit,
        block: (OutputStream) -> Unit,
    ) {
        val outer = open.get()
        if (append && outer?.downloadId == download.id) {
            onUpdateState(download)
            block(outer.stream)
            return
        }

        writer.useFileStream(download, append, shouldUseScopedStorage, onUpdateState) { stream ->
            open.set(Open(download.id, stream))
            try {
                block(stream)
            } finally {
                open.set(outer)
            }
        }
    }
}

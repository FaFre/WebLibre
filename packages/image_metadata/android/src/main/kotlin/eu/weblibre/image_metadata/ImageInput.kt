/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.image_metadata

import java.io.InputStream

/**
 * A structure error: a length, offset or checksum that does not fit the file. Read errors stay [java.io.IOException]s,
 * so a file that could not be read is never taken for a malformed one.
 */
internal class MalformedImageException(message: String) : Exception(message)

/**
 * Reads a stream byte by byte and in runs, counting its position. Running out of bytes where the structure promised
 * more is a [MalformedImageException]. Not thread-safe, and unsynchronized on purpose: a JPEG's entropy-coded data
 * is walked one byte at a time.
 */
internal class ImageInput(private val stream: InputStream) {
    private val buffer = ByteArray(BUFFER_SIZE)
    private var index = 0
    private var limit = 0

    /** Bytes consumed so far. */
    var position: Long = 0
        private set

    /** The next byte (0–255), or -1 at the end of the stream. */
    fun read(): Int {
        if (index == limit && !fill()) return -1
        position++
        return buffer[index++].toInt() and 0xFF
    }

    /** The next byte; the stream ending here is a structure error. */
    fun readByte(what: String): Int {
        val value = read()
        if (value < 0) throw MalformedImageException("truncated: $what")
        return value
    }

    fun readU16(what: String): Int = (readByte(what) shl 8) or readByte(what)

    fun readU32(what: String): Long =
        (readByte(what).toLong() shl 24) or (readByte(what).toLong() shl 16) or
            (readByte(what).toLong() shl 8) or readByte(what).toLong()

    fun readFully(length: Int, what: String): ByteArray {
        val out = ByteArray(length)
        var done = 0
        while (done < length) {
            if (index == limit && !fill()) throw MalformedImageException("truncated: $what")
            val run = minOf(length - done, limit - index)
            System.arraycopy(buffer, index, out, done, run)
            index += run
            done += run
            position += run
        }
        return out
    }

    /**
     * Hands [length] bytes to [sink] in runs, without holding them all: for image data that may be large. The stream
     * ending first is a structure error.
     */
    fun stream(length: Long, what: String, sink: (ByteArray, Int, Int) -> Unit) {
        var left = length
        while (left > 0) {
            if (index == limit && !fill()) throw MalformedImageException("truncated: $what")
            val run = minOf(left, (limit - index).toLong()).toInt()
            sink(buffer, index, run)
            index += run
            position += run
            left -= run
        }
    }

    /** Counts and discards everything left. */
    fun drain(): Long {
        var count = (limit - index).toLong()
        index = limit
        while (fill()) {
            count += limit
            index = limit
        }
        position += count
        return count
    }

    private fun fill(): Boolean {
        while (true) {
            val read = stream.read(buffer, 0, buffer.size)
            if (read < 0) return false
            if (read > 0) {
                index = 0
                limit = read
                return true
            }
        }
    }

    private companion object {
        const val BUFFER_SIZE = 64 * 1024
    }
}

internal fun ByteArray.startsWith(prefix: ByteArray, at: Int = 0): Boolean {
    if (size - at < prefix.size) return false
    for (i in prefix.indices) {
        if (this[at + i] != prefix[i]) return false
    }
    return true
}

internal fun ascii(text: String): ByteArray = text.toByteArray(Charsets.ISO_8859_1)

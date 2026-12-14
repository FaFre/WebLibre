/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.image_metadata

import java.io.File
import java.nio.file.Files
import java.security.MessageDigest
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertNotNull

/** Copies of the committed fixtures (see fixtures/README.md) in a temporary folder, and helpers to read them. */
internal class Fixtures : AutoCloseable {
    val dir: File = Files.createTempDirectory("image_metadata_test").toFile()

    /** A copy of fixture [name], so a test can tell whether a call changed its input. */
    fun copy(name: String): File {
        val stream = requireNotNull(javaClass.getResourceAsStream("/fixtures/$name")) { "no fixture $name" }
        return File(dir, name).also { file -> stream.use { file.outputStream().use(it::copyTo) } }
    }

    fun output(name: String): File = File(dir, "out-$name")

    fun file(name: String, bytes: ByteArray): File = File(dir, name).apply { writeBytes(bytes) }

    override fun close() {
        dir.deleteRecursively()
    }
}

internal fun File.sha256(): ByteArray = MessageDigest.getInstance("SHA-256").digest(readBytes())

/** Decodes with the JDK's own decoder, independent of this package, and compares every pixel. */
internal fun assertSamePixels(expected: File, actual: File) {
    val a = Pixels.of(expected)
    val b = Pixels.of(actual)
    assertEquals(a.width, b.width)
    assertEquals(a.height, b.height)
    assertContentEquals(a.argb, b.argb)
}

/**
 * A decoded image, through `javax.imageio` by reflection: unit tests of an Android library compile against
 * `android.jar`, which has no `java.awt` or `javax.imageio`, but they run on a JDK that has both.
 */
private class Pixels(val width: Int, val height: Int, val argb: IntArray) {
    companion object {
        fun of(file: File): Pixels {
            val image =
                assertNotNull(
                    Class.forName("javax.imageio.ImageIO").getMethod("read", File::class.java).invoke(null, file),
                    "the JDK cannot decode ${file.name}",
                )
            val type = image.javaClass
            val width = type.getMethod("getWidth").invoke(image) as Int
            val height = type.getMethod("getHeight").invoke(image) as Int
            val int = Int::class.javaPrimitiveType
            val getRgb = type.getMethod("getRGB", int, int, int, int, IntArray::class.java, int, int)
            val argb = getRgb.invoke(image, 0, 0, width, height, null, 0, width) as IntArray
            return Pixels(width, height, argb)
        }
    }
}

/** The markers of a JPEG's segments, with their payloads, as [JpegWalker] reads them. */
internal fun jpegSegments(file: File): List<Pair<Int, ByteArray>> {
    val segments = mutableListOf<Pair<Int, ByteArray>>()
    file.inputStream().use { stream ->
        JpegWalker.walk(
            ImageInput(stream),
            object : JpegVisitor {
                override fun segment(marker: Int, payload: ByteArray) {
                    segments += marker to payload
                }
            },
        )
    }
    return segments
}

/** A PNG's chunk types and data, as [PngWalker] reads them. */
internal fun pngChunks(file: File): List<Pair<String, ByteArray>> {
    val chunks = mutableListOf<Pair<String, ByteArray>>()
    file.inputStream().use { stream ->
        PngWalker.walk(
            ImageInput(stream),
            object : PngVisitor {
                override fun begin(type: String, length: Long) = true

                override fun chunk(type: String, data: ByteArray, stored: Long) {
                    chunks += type to data
                }
            },
        )
    }
    return chunks
}

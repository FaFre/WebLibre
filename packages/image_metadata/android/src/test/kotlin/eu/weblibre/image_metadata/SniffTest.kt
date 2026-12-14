/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.image_metadata

import java.io.File
import java.io.RandomAccessFile
import kotlin.test.assertEquals
import org.junit.After
import org.junit.Test

class SniffTest {
    private val fixtures = Fixtures()

    @After
    fun tearDown() = fixtures.close()

    private fun sniff(vararg parts: Any): Sniffed {
        val bytes =
            parts.fold(ByteArray(0)) { acc, part ->
                acc +
                    when (part) {
                        is String -> part.toByteArray(Charsets.ISO_8859_1)
                        is IntArray -> ByteArray(part.size) { part[it].toByte() }
                        else -> error("part")
                    }
            }
        return ImageMetadata.sniff(bytes)
    }

    private fun ftyp(vararg brands: String): Array<Any> {
        val size = 8 + brands.size * 4 + 4
        return (listOf<Any>(intArrayOf(0, 0, 0, size), "ftyp", brands[0], intArrayOf(0, 0, 0, 0)) + brands.drop(1))
            .toTypedArray()
    }

    @Test
    fun `JPEG and PNG are supported, by their bytes`() {
        assertEquals(Sniffed.Supported(ImageFormat.JPEG), sniff(intArrayOf(0xFF, 0xD8, 0xFF, 0xE0)))
        assertEquals(
            Sniffed.Supported(ImageFormat.PNG),
            sniff(intArrayOf(0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A)),
        )
    }

    @Test
    fun `formats that carry metadata but are not handled are unsupported images`() {
        assertEquals(Sniffed.Unsupported(ImageFormat.WEBP), sniff("RIFF", intArrayOf(1, 2, 3, 4), "WEBPVP8 "))
        assertEquals(Sniffed.Unsupported(ImageFormat.HEIF), sniff(*ftyp("heic", "mif1", "heic")))
        assertEquals(Sniffed.Unsupported(ImageFormat.HEIF), sniff(*ftyp("mif1", "heic")))
        assertEquals(Sniffed.Unsupported(ImageFormat.AVIF), sniff(*ftyp("avif", "mif1", "miaf")))
        assertEquals(Sniffed.Unsupported(ImageFormat.AVIF), sniff(*ftyp("mif1", "avif")))
        assertEquals(Sniffed.Unsupported(ImageFormat.JPEG_XL), sniff(intArrayOf(0xFF, 0x0A, 0x00)))
        assertEquals(
            Sniffed.Unsupported(ImageFormat.JPEG_XL),
            sniff(intArrayOf(0, 0, 0, 0x0C), "JXL ", intArrayOf(0x0D, 0x0A, 0x87, 0x0A)),
        )
        assertEquals(Sniffed.Unsupported(ImageFormat.TIFF), sniff("II*", intArrayOf(0)))
        assertEquals(Sniffed.Unsupported(ImageFormat.TIFF), sniff("MM", intArrayOf(0), "*"))
        assertEquals(Sniffed.Unsupported(ImageFormat.GIF), sniff("GIF89a"))
        assertEquals(Sniffed.Unsupported(ImageFormat.GIF), sniff("GIF87a"))
    }

    @Test
    fun `everything else is sent unchanged`() {
        assertEquals(Sniffed.NonImage, sniff(*ftyp("isom", "iso2", "mp41")))
        assertEquals(Sniffed.NonImage, sniff("BM", intArrayOf(0, 0, 0, 0)))
        assertEquals(Sniffed.NonImage, sniff(intArrayOf(0, 0, 1, 0)))
        assertEquals(Sniffed.NonImage, sniff("<svg xmlns=\"http://www.w3.org/2000/svg\"/>"))
        assertEquals(Sniffed.NonImage, sniff("%PDF-1.7"))
        assertEquals(Sniffed.NonImage, sniff())
        // A JPEG name or MIME type means nothing without the bytes.
        assertEquals(Sniffed.NonImage, sniff(intArrayOf(0xFF, 0xD8)))
    }

    @Test
    fun `an empty file is not an image, a missing one is unreadable`() {
        assertEquals(InspectionStatus.NON_IMAGE, ImageMetadata.inspect(fixtures.file("empty.jpg", ByteArray(0))).status)
        assertEquals(InspectionStatus.UNREADABLE, ImageMetadata.inspect(File(fixtures.dir, "missing.jpg")).status)
    }

    @Test
    fun `an image above the inspection limit is not inspected`() {
        val large = fixtures.copy("exif_full.jpg")
        RandomAccessFile(large, "rw").use { it.setLength(ImageMetadata.INSPECTION_LIMIT_BYTES + 1) }

        val inspection = ImageMetadata.inspect(large)

        assertEquals(InspectionStatus.TOO_LARGE, inspection.status)
        assertEquals(ImageFormat.JPEG, inspection.format)
        assertEquals(emptyList(), inspection.findings)
    }

    @Test
    fun `an unsupported image is reported with its format`() {
        val webp = fixtures.file("photo.webp", "RIFF\u0000\u0000\u0000\u0000WEBPVP8X".toByteArray(Charsets.ISO_8859_1))

        assertEquals(Inspection(InspectionStatus.UNSUPPORTED, ImageFormat.WEBP), ImageMetadata.inspect(webp))
    }
}

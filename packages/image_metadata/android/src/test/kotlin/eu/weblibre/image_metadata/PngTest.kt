/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.image_metadata

import java.io.ByteArrayInputStream
import java.time.LocalDateTime
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import org.junit.After
import org.junit.Test

class PngTest {
    private val fixtures = Fixtures()

    @After
    fun tearDown() = fixtures.close()

    private fun inspect(name: String) = ImageMetadata.inspect(fixtures.copy(name))

    /** base.png's chunks with [extra] after IHDR. */
    private fun baseWith(vararg extra: Pair<String, ByteArray>): ByteArray {
        val chunks = pngChunks(fixtures.copy("base.png"))
        return PngWalker.SIGNATURE +
            (chunks.take(1) + extra + chunks.drop(1)).fold(ByteArray(0)) { acc, (type, data) ->
                acc + PngWalker.chunk(type, data)
            }
    }

    /** base.png's signature and IHDR, then a [type] chunk that declares [length] bytes and ends after [data]. */
    private fun truncatedAfterIhdr(type: String, length: Long, data: ByteArray): ByteArray {
        val ihdr = pngChunks(fixtures.copy("base.png")).first()
        return PngWalker.SIGNATURE + PngWalker.chunk(ihdr.first, ihdr.second) + PngWalker.u32(length) + ascii(type) +
            data
    }

    @Test
    fun `text chunks past the cap are not listed one by one, and every one is still stripped`() {
        // A crafted file can hold millions of text chunks, each with its own keyword: every row kept costs memory, and
        // the review draws a line for each.
        val repeated = List(50) { "tEXt" to "same\u0000v".toByteArray() }
        val distinct = List(100) { "tEXt" to "k%03d\u0000v".format(it).toByteArray() }
        val source = fixtures.file("many_text.png", baseWith(*(repeated + distinct).toTypedArray()))

        val inspection = ImageMetadata.inspect(source)

        assertEquals(
            listOf(Finding.PngText("same")) + (0 until Finding.MAX_PER_KIND - 1).map { Finding.PngText("k%03d".format(it)) },
            inspection.findings.filterIsInstance<Finding.PngText>(),
        )
        assertTrue(Finding.NotListed in inspection.findings)
        val target = fixtures.output("many_text.png")
        assertIs<CleanResult.Cleaned>(ImageMetadata.clean(source, target))
        assertTrue(pngChunks(target).none { it.first == "tEXt" })
    }

    @Test
    fun `a PNG with no metadata is clean`() {
        assertEquals(Inspection(InspectionStatus.CLEAN, ImageFormat.PNG), inspect("base.png"))
    }

    @Test
    fun `EXIF, text chunks before and after the image data, XMP and tIME are reported`() {
        val inspection = inspect("exif_text.png")

        assertEquals(InspectionStatus.HAS_METADATA, inspection.status)
        assertEquals(8, inspection.orientation)
        assertEquals(
            setOf(
                Finding.Text(TextField.MAKE, "PngMake"),
                Finding.Time(TimeKind.ORIGINAL, "2026:12:06 14:30:12", LocalDateTime.of(2026, 12, 6, 14, 30, 12), null),
                Finding.PngText("parameters"),
                Finding.PngText("Comment"),
                Finding.Present(PresenceKind.XMP),
                Finding.Present(PresenceKind.PNG_TIME),
            ),
            inspection.findings.toSet(),
        )
    }

    @Test
    fun `chunks outside the allowlist are reported, data after IEND too`() {
        assertEquals(listOf<Finding>(Finding.PngText("Author")), inspect("trns_text.png").findings)
        assertEquals(listOf<Finding>(Finding.Present(PresenceKind.OTHER_METADATA)), inspect("apng_idot.png").findings)
        assertEquals(listOf<Finding>(Finding.Present(PresenceKind.APPENDED_DATA)), inspect("trailing.png").findings)
    }

    @Test
    fun `a bad CRC or length is malformed, never clean`() {
        for (name in listOf("bad_crc.png", "bad_length.png")) {
            assertEquals(InspectionStatus.MALFORMED, inspect(name).status, name)
            val target = fixtures.output(name)
            assertIs<CleanResult.Failed>(ImageMetadata.clean(fixtures.copy(name), target), name)
            assertFalse(target.exists(), name)
        }
    }

    @Test
    fun `cleaning keeps every allowlisted chunk byte for byte and the orientation, and nothing else`() {
        val expectedTypes =
            mapOf(
                "base.png" to listOf("IHDR", "IDAT", "IEND"),
                "exif_text.png" to listOf("IHDR", "eXIf", "IDAT", "IEND"),
                "trns_text.png" to listOf("IHDR", "PLTE", "tRNS", "IDAT", "IEND"),
                "apng_idot.png" to listOf("IHDR", "eXIf", "acTL", "fcTL", "IDAT", "fcTL", "fdAT", "IEND"),
                "trailing.png" to listOf("IHDR", "IDAT", "IEND"),
            )
        for ((name, types) in expectedTypes) {
            val source = fixtures.copy(name)
            val before = source.sha256()
            val orientation = ImageMetadata.inspect(source).orientation
            val target = fixtures.output(name)

            assertEquals(CleanResult.Cleaned(orientation), ImageMetadata.clean(source, target), name)

            assertContentEquals(before, source.sha256(), "$name: the source changed")
            assertEquals(
                Inspection(InspectionStatus.CLEAN, ImageFormat.PNG, orientation = orientation),
                ImageMetadata.inspect(target),
                name,
            )
            assertSamePixels(source, target)
            val chunks = pngChunks(target)
            assertEquals(types, chunks.map { it.first }, name)
            val kept = pngChunks(source).filter { it.first in PngWalker.KEPT }
            assertEquals(
                kept.map { it.first to it.second.toList() },
                chunks.filter { it.first != "eXIf" }.map { it.first to it.second.toList() },
                name,
            )
            chunks.firstOrNull { it.first == "eXIf" }?.let { assertContentEquals(Exif.orientationTiff(orientation), it.second) }
        }
    }

    @Test
    fun `HDR chunks under their standard names are image data, kept by a clean copy`() {
        // The colour space, the mastering display and the content light level, as the PNG Third Edition names them.
        val hdr =
            listOf(
                "cICP" to byteArrayOf(9, 16, 0, 1),
                "mDCV" to ByteArray(24) { (it + 1).toByte() },
                "cLLI" to ByteArray(8) { (it + 40).toByte() },
            )
        val plain = fixtures.file("hdr.png", baseWith(*hdr.toTypedArray()))
        assertEquals(Inspection(InspectionStatus.CLEAN, ImageFormat.PNG), ImageMetadata.inspect(plain))

        val source = fixtures.file("hdr_text.png", baseWith(*hdr.toTypedArray(), "tEXt" to "Comment\u0000hi".toByteArray()))
        val target = fixtures.output("hdr_text.png")
        assertEquals(CleanResult.Cleaned(ImageMetadata.inspect(source).orientation), ImageMetadata.clean(source, target))

        val chunks = pngChunks(target)
        assertEquals(listOf("IHDR", "cICP", "mDCV", "cLLI", "IDAT", "IEND"), chunks.map { it.first })
        assertEquals(
            hdr.map { it.first to it.second.toList() },
            chunks.filter { it.first in hdr.map { (type, _) -> type } }.map { it.first to it.second.toList() },
        )
    }

    @Test
    fun `verification rejects changed image data and any EXIF besides the Orientation chunk`() {
        val source = fixtures.copy("exif_text.png")
        val target = fixtures.output("exif_text.png")
        ImageMetadata.clean(source, target)
        assertNull(ImageMetadata.verify(ImageFormat.PNG, source, target, 8))
        val chunks = pngChunks(target)

        fun write(list: List<Pair<String, ByteArray>>) {
            target.writeBytes(PngWalker.SIGNATURE + list.fold(ByteArray(0)) { acc, (type, data) -> acc + PngWalker.chunk(type, data) })
        }

        // IDAT changed, with a valid CRC.
        write(chunks.map { (type, data) -> type to if (type == "IDAT") data.copyOf().also { it[it.size - 1] = (it[it.size - 1] + 1).toByte() } else data })
        assertNotNull(ImageMetadata.verify(ImageFormat.PNG, source, target, 8))

        // An EXIF chunk with more than the orientation.
        val exif = pngChunks(source).first { it.first == "eXIf" }.second
        write(chunks.map { (type, data) -> type to if (type == "eXIf") exif else data })
        assertNotNull(ImageMetadata.verify(ImageFormat.PNG, source, target, 8))

        // A text chunk.
        write(chunks.take(1) + listOf("tEXt" to "Author\u0000x".toByteArray()) + chunks.drop(1))
        assertNotNull(ImageMetadata.verify(ImageFormat.PNG, source, target, 8))

        // Data after IEND.
        write(chunks)
        target.appendBytes(byteArrayOf(1, 2, 3))
        assertNotNull(ImageMetadata.verify(ImageFormat.PNG, source, target, 8))

        // A bad CRC.
        write(chunks)
        val bytes = target.readBytes()
        bytes[bytes.size - 1] = (bytes[bytes.size - 1] + 1).toByte()
        target.writeBytes(bytes)
        assertNotNull(ImageMetadata.verify(ImageFormat.PNG, source, target, 8))
    }

    @Test
    fun `a text chunk is never read whole, whatever length it declares`() {
        val inspector = PngInspector()
        for (type in listOf("tEXt", "zTXt", "iTXt")) {
            assertFalse(inspector.begin(type, 0x7FFFFFFFL), type)
        }
    }

    @Test
    fun `a text chunk longer than any chunk read whole is reported by its keyword`() {
        val text = "Comment\u0000".toByteArray() + ByteArray(2 * PngWalker.MAX_WHOLE_LENGTH) { 'x'.code.toByte() }

        val inspection = ImageMetadata.inspect(fixtures.file("long_text.png", baseWith("tEXt" to text)))

        assertEquals(InspectionStatus.HAS_METADATA, inspection.status)
        assertEquals(listOf<Finding>(Finding.PngText("Comment")), inspection.findings)
    }

    @Test
    fun `the walk refuses to read a chunk whole past its limit`() {
        val text = ByteArray(PngWalker.MAX_WHOLE_LENGTH + 1)
        val bytes = baseWith("tEXt" to text)
        val wantsEverything = object : PngVisitor {
            override fun begin(type: String, length: Long) = true
        }

        assertFailsWith<MalformedImageException> {
            PngWalker.walk(ImageInput(ByteArrayInputStream(bytes)), wantsEverything)
        }
    }

    @Test
    fun `a chunk declaring more data than the file holds is malformed, never clean`() {
        for (type in listOf("tEXt", "eXIf", "IDAT")) {
            val bytes = truncatedAfterIhdr(type, 4L * PngWalker.MAX_WHOLE_LENGTH, "Comment\u0000abc".toByteArray())
            val source = fixtures.file("truncated_$type.png", bytes)

            assertEquals(InspectionStatus.MALFORMED, ImageMetadata.inspect(source).status, type)
            assertIs<CleanResult.Failed>(ImageMetadata.clean(source, fixtures.output("truncated_$type.png")), type)
        }
    }

    /** base.png with [chunks] after IHDR, each written with its data intact but its CRC off by one bit. */
    private fun baseWithStale(vararg chunks: Pair<String, ByteArray>): ByteArray {
        val base = pngChunks(fixtures.copy("base.png"))
        fun stale(type: String, data: ByteArray) =
            PngWalker.chunk(type, data).also { it[it.size - 1] = (it[it.size - 1].toInt() xor 1).toByte() }
        return PngWalker.SIGNATURE + PngWalker.chunk(base[0].first, base[0].second) +
            chunks.fold(ByteArray(0)) { acc, (type, data) -> acc + stale(type, data) } +
            base.drop(1).fold(ByteArray(0)) { acc, (type, data) -> acc + PngWalker.chunk(type, data) }
    }

    /** A big-endian TIFF whose IFD0 holds one Orientation entry of [type] and [count] with [value] inline. */
    private fun orientationTiff(type: Int, count: Int, value: ByteArray) =
        byteArrayOf(0x4D, 0x4D, 0x00, 0x2A, 0, 0, 0, 8, 0, 1, 0x01, 0x12, 0, type.toByte(), 0, 0, 0, count.toByte()) +
            value.copyOf(4) + ByteArray(4)

    @Test
    fun `an eXIf chunk as Android's location redaction leaves it is inspected and cleaned`() {
        // exif_gps_redacted.png is byte for byte what Waydroid's MediaProvider served for exif_gps.png
        // (device test plan, run 6): the GPS values zeroed, the chunk's CRC unchanged.
        val original = inspect("exif_gps.png")
        val source = fixtures.copy("exif_gps_redacted.png")
        val inspection = ImageMetadata.inspect(source)

        assertEquals(InspectionStatus.HAS_METADATA, inspection.status)
        assertTrue(original.findings.any { it is Finding.Location }, "the original has a location")
        assertTrue(inspection.findings.none { it is Finding.Location }, "the redacted copy has none left")
        assertTrue(Finding.LocationBlanked in inspection.findings, "it says the location was blanked")
        assertTrue(
            inspection.findings.filterIsInstance<Finding.OtherExif>().flatMap { it.fields }.none {
                it.name.orEmpty().startsWith("GPS")
            },
            "the blanked GPS tags are not listed as other fields",
        )
        assertTrue(Finding.Text(TextField.MAKE, "GpsPngMake") in inspection.findings)
        assertTrue(Finding.PngText("Comment") in inspection.findings)
        assertEquals(1, inspection.orientation)

        val target = fixtures.output("exif_gps_redacted.png")
        assertEquals(CleanResult.Cleaned(1), ImageMetadata.clean(source, target))
        // pngChunks walks strictly: every CRC of the copy matches.
        assertEquals(listOf("IHDR", "IDAT", "IEND"), pngChunks(target).map { it.first })
        assertEquals(Inspection(InspectionStatus.CLEAN, ImageFormat.PNG), ImageMetadata.inspect(target))
        assertSamePixels(fixtures.copy("exif_gps.png"), target)
        assertNull(ImageMetadata.verify(ImageFormat.PNG, source, target, 1))
    }

    @Test
    fun `a redacted eXIf chunk's Orientation is kept`() {
        val source = fixtures.copy("exif_gps_rotated_redacted.png")
        assertEquals(6, ImageMetadata.inspect(source).orientation)
        val target = fixtures.output("exif_gps_rotated_redacted.png")

        assertEquals(CleanResult.Cleaned(6), ImageMetadata.clean(source, target))

        val chunks = pngChunks(target)
        assertEquals(listOf("IHDR", "eXIf", "IDAT", "IEND"), chunks.map { it.first })
        assertContentEquals(Exif.orientationTiff(6), chunks[1].second)
    }

    @Test
    fun `a stale eXIf chunk holding only an Orientation is never clean, so it is rewritten`() {
        val source = fixtures.file("stale_orientation.png", baseWithStale("eXIf" to Exif.orientationTiff(6)))

        val inspection = ImageMetadata.inspect(source)

        assertEquals(InspectionStatus.HAS_METADATA, inspection.status)
        assertEquals(listOf<Finding>(Finding.Present(PresenceKind.OTHER_METADATA)), inspection.findings)
        val target = fixtures.output("stale_orientation.png")
        assertEquals(CleanResult.Cleaned(6), ImageMetadata.clean(source, target))
        assertContentEquals(Exif.orientationTiff(6), pngChunks(target).first { it.first == "eXIf" }.second)
    }

    @Test
    fun `a stale eXIf chunk with a malformed TIFF or Orientation is malformed`() {
        val cases =
            mapOf(
                "LONG" to orientationTiff(type = 4, count = 1, value = byteArrayOf(0, 0, 0, 6)),
                "count 2" to orientationTiff(type = 3, count = 2, value = byteArrayOf(0, 6, 0, 6)),
                "value 9" to orientationTiff(type = 3, count = 1, value = byteArrayOf(0, 9)),
                "IFD0 past the end" to byteArrayOf(0x4D, 0x4D, 0x00, 0x2A, 0, 0, 0x7F, 0),
            )
        for ((name, tiff) in cases) {
            val source = fixtures.file("stale_$name.png", baseWithStale("eXIf" to tiff))

            assertEquals(InspectionStatus.MALFORMED, ImageMetadata.inspect(source).status, name)
            assertIs<CleanResult.Failed>(ImageMetadata.clean(source, fixtures.output("stale_$name.png")), name)
        }
        // The same TIFFs with a valid CRC are not malformed: only the stale chunk is held to the stricter shape.
        val longOrientation = fixtures.file("long.png", baseWith("eXIf" to cases.getValue("LONG")))
        assertEquals(InspectionStatus.HAS_METADATA, ImageMetadata.inspect(longOrientation).status)
    }

    @Test
    fun `a bad CRC on any chunk but eXIf stays malformed`() {
        for ((type, data) in listOf(
            "gAMA" to PngWalker.u32(45455),
            "tEXt" to "Comment\u0000x".toByteArray(),
            // Text chunks stream: only the keyword is read, so the compressed text needs no valid stream here.
            "zTXt" to "Comment\u0000\u0000xyz".toByteArray(),
            "iTXt" to "XML:com.adobe.xmp\u0000\u0000\u0000\u0000\u0000<x/>".toByteArray(),
        )) {
            val source = fixtures.file("stale_$type.png", baseWithStale(type to data))
            assertEquals(InspectionStatus.MALFORMED, ImageMetadata.inspect(source).status, type)
        }
        // IHDR and IDAT: bad_crc.png breaks an IDAT CRC; here IHDR's.
        val bytes = fixtures.copy("base.png").readBytes()
        val ihdrCrc = PngWalker.SIGNATURE.size + 8 + 13
        bytes[ihdrCrc] = (bytes[ihdrCrc].toInt() xor 1).toByte()
        assertEquals(InspectionStatus.MALFORMED, ImageMetadata.inspect(fixtures.file("stale_IHDR.png", bytes)).status)
        assertEquals(InspectionStatus.MALFORMED, inspect("bad_crc.png").status)
    }

    @Test
    fun `verification stays strict about the CRC of WebLibre's own eXIf chunk`() {
        val source = fixtures.copy("exif_gps_rotated_redacted.png")
        val target = fixtures.output("exif_gps_rotated_redacted.png")
        assertEquals(CleanResult.Cleaned(6), ImageMetadata.clean(source, target))
        assertNull(ImageMetadata.verify(ImageFormat.PNG, source, target, 6))

        // Break the CRC of the generated Orientation chunk, data unchanged.
        val bytes = target.readBytes()
        val exif = bytes.indexOfSequence("eXIf".toByteArray())
        val crcAt = exif + 4 + Exif.orientationTiff(6).size
        bytes[crcAt] = (bytes[crcAt].toInt() xor 1).toByte()
        target.writeBytes(bytes)

        assertEquals("PNG: CRC", ImageMetadata.verify(ImageFormat.PNG, source, target, 6))
    }

    private fun ByteArray.indexOfSequence(needle: ByteArray): Int =
        (0..size - needle.size).first { start -> needle.indices.all { this[start + it] == needle[it] } }

    @Test
    fun `the output check reads an EXIF chunk only at the size of the Orientation block`() {
        val size = Exif.orientationTiff(6).size.toLong()
        assertTrue(PngOutputCheck(6).begin("eXIf", size))
        assertFalse(PngOutputCheck(6).begin("eXIf", 0x7FFFFFFFL))
        assertFalse(PngOutputCheck(6).begin("eXIf", size + 1))
        assertFalse(PngOutputCheck(1).begin("eXIf", size))

        // A copy whose EXIF chunk declares more than the file holds fails verification.
        val source = fixtures.copy("base.png")
        val copy = fixtures.file("copy.png", truncatedAfterIhdr("eXIf", 4L * PngWalker.MAX_WHOLE_LENGTH, ByteArray(26)))
        assertNotNull(ImageMetadata.verify(ImageFormat.PNG, source, copy, 6))
    }
}

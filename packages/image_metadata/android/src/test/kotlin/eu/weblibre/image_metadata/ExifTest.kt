/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.image_metadata

import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import org.junit.Test

class ExifTest {
    private fun be16(value: Int) = byteArrayOf((value shr 8).toByte(), value.toByte())

    private fun be32(value: Long) =
        byteArrayOf((value shr 24).toByte(), (value shr 16).toByte(), (value shr 8).toByte(), value.toByte())

    private fun entry(tag: Int, type: Int, count: Long, value: ByteArray) =
        be16(tag) + be16(type) + be32(count) + value.copyOf(4)

    /** A big-endian TIFF with one IFD0 at offset 8 holding [entries], then [data]. */
    private fun tiff(vararg entries: ByteArray, data: ByteArray = ByteArray(0), next: Long = 0) =
        "MM".toByteArray() + be16(42) + be32(8) + be16(entries.size) +
            entries.fold(ByteArray(0), ByteArray::plus) + be32(next) + data

    /** Where data after an IFD0 of [count] entries starts. */
    private fun dataOffset(count: Int) = 8L + 2 + 12 * count + 4

    @Test
    fun `WebLibre's Orientation block reads back as that orientation and nothing else`() {
        for (orientation in 2..8) {
            val block = Exif.read(Exif.orientationTiff(orientation), effective = true)
            assertEquals(orientation, block.orientation)
            assertEquals(emptyList(), block.findings)
            assertNull(block.error)
        }
    }

    @Test
    fun `a wrong byte order fails safely`() {
        val bytes = tiff(entry(0x010F, 2, 3, "Ab\u0000".toByteArray()))
        bytes[0] = 'X'.code.toByte()

        val block = Exif.read(bytes, effective = true)

        assertNotNull(block.error)
        assertEquals(emptyList(), block.findings)
    }

    @Test
    fun `an IFD offset past the end fails safely`() {
        val block = Exif.read("MM".toByteArray() + be16(42) + be32(1000), effective = true)

        assertNotNull(block.error)
    }

    @Test
    fun `an entry count running past the block fails safely`() {
        val bytes = "MM".toByteArray() + be16(42) + be32(8) + be16(100) + ByteArray(16)

        assertNotNull(Exif.read(bytes, effective = true).error)
    }

    @Test
    fun `a value count that overflows fails safely, keeping what was read before it`() {
        val bytes =
            tiff(
                entry(0x010F, 2, 3, "Ab\u0000".toByteArray()),
                entry(0x0110, 5, 0xFFFFFFFFL, be32(dataOffset(2))),
            )

        val block = Exif.read(bytes, effective = true)

        assertNotNull(block.error)
        assertEquals(listOf<Finding>(Finding.Text(TextField.MAKE, "Ab")), block.findings)
    }

    @Test
    fun `an IFD loop fails safely`() {
        // The EXIF IFD pointer leads back to IFD0.
        val bytes = tiff(entry(0x8769, 4, 1, be32(8)))

        assertNotNull(Exif.read(bytes, effective = true).error)
    }

    @Test
    fun `IFD1 pointing back at IFD0 fails safely`() {
        // IFD1 sits after IFD0's single entry; its own next offset is 8 again.
        val ifd1 = dataOffset(1)
        val bytes = tiff(entry(0x010F, 2, 3, "Ab\u0000".toByteArray()), next = ifd1) + be16(0) + be32(ifd1)

        assertNotNull(Exif.read(bytes, effective = true).error)
    }

    @Test
    fun `IFDs overlapping to read each other's entries fail safely`() {
        // A chain of 20 IFDs, each 12 bytes on from the last and 20 entries long, over one grid of 40 entries: each
        // reads the entries of the one before it, shifted by one. 400 entries out of a block with room for 40; at
        // 1 MiB the same layout gives billions. Entry j holds the next-IFD offset of IFD j - 20 in its tag and type
        // (an unknown type, so nothing else is checked) and, in its last two bytes, the count of the IFD starting there.
        val perIfd = 20
        val ifds = 20
        val grid =
            (0 until ifds + perIfd).map { j ->
                val nextIfd = j - perIfd + 1
                val pointer = if (j >= perIfd && nextIfd < ifds) 8L + 12 * nextIfd else 0L
                be32(pointer) + be32(0) + be16(0) + be16(perIfd)
            }
        val bytes = "MM".toByteArray() + be16(42) + be32(8) + be16(perIfd) + grid.fold(ByteArray(0), ByteArray::plus)

        assertNotNull(Exif.read(bytes, effective = true).error)
    }

    @Test
    fun `an IFD after IFD1 is walked too, so nothing hides behind it`() {
        // IFD0 (no entries) -> IFD1 (no entries) -> IFD2 holding an Artist.
        val ifd1 = 8L + 2 + 4
        val ifd2 = ifd1 + 2 + 4
        val bytes =
            "MM".toByteArray() + be16(42) + be32(8) +
                be16(0) + be32(ifd1) +
                be16(0) + be32(ifd2) +
                be16(1) + entry(0x013B, 2, 3, "Ab\u0000".toByteArray()) + be32(0)

        assertEquals(
            listOf<Finding>(Finding.OtherExif(listOf(ExifField("Artist", 0x013B, ExifValue.Text("Ab"))))),
            Exif.read(bytes, effective = true).findings,
        )
    }

    @Test
    fun `data no tag points to counts as metadata, zero padding does not`() {
        val orientation = tiff(entry(0x0112, 3, 1, be16(6)))

        assertEquals(emptyList(), Exif.read(orientation + ByteArray(64), effective = true).findings)
        assertEquals(
            listOf<Finding>(Finding.OtherExif(emptyList(), unreferencedData = true)),
            Exif.read(orientation + "hidden text".toByteArray(), effective = true).findings,
        )
    }

    @Test
    fun `a coordinate without a valid reference is not shown but still counted`() {
        val rationals = be32(10) + be32(1) + be32(20) + be32(1) + be32(30) + be32(1)
        val gps = dataOffset(1)
        val bytes =
            tiff(entry(0x8825, 4, 1, be32(gps))) +
                be16(2) +
                entry(0x0001, 2, 2, "X\u0000".toByteArray()) +
                entry(0x0002, 5, 3, be32(gps + 2 + 24 + 4)) +
                be32(0) +
                rationals

        val block = Exif.read(bytes, effective = true)

        assertNull(block.error)
        val degrees = listOf(ExifNumber.Fraction(10, 1), ExifNumber.Fraction(20, 1), ExifNumber.Fraction(30, 1))
        assertEquals(
            listOf<Finding>(
                Finding.OtherExif(
                    listOf(
                        ExifField("GPSLatitudeRef", 0x0001, ExifValue.Text("X")),
                        ExifField("GPSLatitude", 0x0002, ExifValue.Numbers(degrees, 3)),
                    ),
                ),
            ),
            block.findings,
        )
    }

    @Test
    fun `GPS tags Android blanked are one blanked location, not empty fields`() {
        // As MediaProvider serves a photo to an app without location access: the 31 standard GPS tags stay, every
        // byte of their values reads zero. A tag past them is not blanked and is listed as before.
        val gps = dataOffset(1)
        val data = gps + 2 + 12 * 4 + 4
        fun block(latitudeRef: ByteArray) =
            tiff(entry(0x8825, 4, 1, be32(gps))) +
                be16(4) +
                entry(0x0000, 1, 4, ByteArray(4)) +
                entry(0x0001, 2, 2, latitudeRef) +
                entry(0x0002, 5, 3, be32(data)) +
                entry(0x001F, 5, 1, be32(data + 24)) +
                be32(0) +
                ByteArray(24) + be32(5) + be32(1)

        val blanked = Exif.read(block(ByteArray(2)), effective = true)

        assertNull(blanked.error)
        val error = ExifField("GPSHPositioningError", 0x001F, ExifValue.Numbers(listOf(ExifNumber.Fraction(5, 1)), 1))
        assertEquals(listOf(Finding.LocationBlanked, Finding.OtherExif(listOf(error))), blanked.findings)

        // One standard tag holding something: not Android's blanking, so the fields are listed.
        val partly = Exif.read(block("N\u0000".toByteArray()), effective = true)
        assertEquals(
            listOf("GPSVersionID", "GPSLatitudeRef", "GPSLatitude", "GPSHPositioningError"),
            partly.findings.filterIsInstance<Finding.OtherExif>().single().fields.map { it.name },
        )
        assertFalse(Finding.LocationBlanked in partly.findings)
    }

    @Test
    fun `rendering tags are not metadata in the effective block, and are in any other`() {
        val bytes = tiff(entry(0x0112, 3, 1, be16(6)), entry(0x011A, 5, 1, be32(dataOffset(2)))) + be32(72) + be32(1)

        assertEquals(emptyList(), Exif.read(bytes, effective = true).findings)
        assertEquals(6, Exif.read(bytes, effective = true).orientation)
        assertEquals(
            listOf<Finding>(
                Finding.OtherExif(
                    listOf(
                        ExifField("Orientation", 0x0112, ExifValue.Numbers(listOf(ExifNumber.Whole(6)), 1)),
                        ExifField("XResolution", 0x011A, ExifValue.Numbers(listOf(ExifNumber.Fraction(72, 1)), 1)),
                    ),
                ),
            ),
            Exif.read(bytes, effective = false).findings,
        )
    }

    @Test
    fun `a rendering tag stored with another type or count is metadata, so the block is never clean`() {
        val text = "tracking-id-0123456789\u0000".toByteArray()
        val blocks =
            listOf(
                // XResolution holding text.
                tiff(entry(0x011A, 2, text.size.toLong(), be32(dataOffset(1))), data = text),
                // Orientation with a second value.
                tiff(entry(0x0112, 3, 2, be16(6) + be16(1))),
                // ResolutionUnit as a LONG.
                tiff(entry(0x0128, 4, 1, be32(2))),
            )
        for (bytes in blocks) {
            val block = Exif.read(bytes, effective = true)
            assertNull(block.error)
            assertEquals(1, (block.findings.single() as Finding.OtherExif).count)
        }
    }

    @Test
    fun `an EXIF IFD rendering tag counts only with its expected type and count`() {
        // IFD0 points to an EXIF IFD of one entry right after it; that IFD's value data follows it.
        val exifIfd = dataOffset(1)
        val exifData = exifIfd + 2 + 12 + 4
        fun block(type: Int, count: Long, value: ByteArray, data: ByteArray = ByteArray(0)) =
            tiff(
                entry(0x8769, 4, 1, be32(exifIfd)),
                data = be16(1) + entry(0x9000, type, count, value) + be32(0) + data,
            )

        val version = "0232".toByteArray()
        assertEquals(emptyList(), Exif.read(block(7, 4, version), effective = true).findings)

        val longVersion = "0232 and more bytes".toByteArray()
        val tooLong = block(7, longVersion.size.toLong(), be32(exifData), longVersion)
        assertEquals(
            listOf<Finding>(Finding.OtherExif(listOf(ExifField("ExifVersion", 0x9000, ExifValue.Bytes(19))))),
            Exif.read(tooLong, effective = true).findings,
        )
        val asText = block(2, 4, version)
        assertEquals(
            listOf<Finding>(Finding.OtherExif(listOf(ExifField("ExifVersion", 0x9000, ExifValue.Text("0232"))))),
            Exif.read(asText, effective = true).findings,
        )
    }

    @Test
    fun `a pointer holding more than its one offset is metadata`() {
        // The EXIF pointer's two LONGs sit after IFD0: the EXIF IFD's offset, then a value no walk reads.
        val values = dataOffset(1)
        val exifIfd = values + 8
        val bytes =
            tiff(
                entry(0x8769, 4, 2, be32(values)),
                data = be32(exifIfd) + be32(0x12345678) + be16(0) + be32(0),
            )

        val block = Exif.read(bytes, effective = true)

        assertNull(block.error)
        val longs = listOf(ExifNumber.Whole(exifIfd), ExifNumber.Whole(0x12345678))
        assertEquals(
            listOf<Finding>(Finding.OtherExif(listOf(ExifField("ExifIFDPointer", 0x8769, ExifValue.Numbers(longs, 2))))),
            block.findings,
        )
    }

    @Test
    fun `other tags are listed by name, with text, the first numbers, or the size of their data`() {
        val xp = "Hi there\u0000".toByteArray(Charsets.UTF_16LE)
        val bits = (1..10).fold(ByteArray(0)) { all, it -> all + be16(it) }
        val bias = be32(-1L and 0xFFFFFFFFL) + be32(3)
        val icc = ByteArray(40) { 1 }
        val vendor = ByteArray(12) { 2 }
        var at = dataOffset(5)
        fun next(size: Int) = be32(at).also { at += size }
        val bytes =
            tiff(
                entry(0x0102, 3, 10, next(bits.size)),
                entry(0x8773, 7, 40, next(icc.size)),
                entry(0x9204, 10, 1, next(bias.size)),
                entry(0x9C9C, 1, xp.size.toLong(), next(xp.size)),
                entry(0xABCD, 1, 12, next(vendor.size)),
                data = bits + icc + bias + xp + vendor,
            )

        val block = Exif.read(bytes, effective = true)

        assertNull(block.error)
        assertEquals(
            listOf<Finding>(
                Finding.OtherExif(
                    listOf(
                        ExifField("BitsPerSample", 0x0102, ExifValue.Numbers((1L..8L).map(ExifNumber::Whole), 10)),
                        ExifField("InterColorProfile", 0x8773, ExifValue.Bytes(40)),
                        ExifField("ExposureBiasValue", 0x9204, ExifValue.Numbers(listOf(ExifNumber.Fraction(-1, 3)), 1)),
                        ExifField("XPComment", 0x9C9C, ExifValue.Text("Hi there")),
                        ExifField(null, 0xABCD, ExifValue.Bytes(12)),
                    ),
                ),
            ),
            block.findings,
        )
    }

    @Test
    fun `a UserComment in UCS-2 is read in the block's byte order, and one of blanks has no value`() {
        val exifIfd = dataOffset(1)
        val exifData = exifIfd + 2 + 12 + 4
        fun block(comment: ByteArray) =
            tiff(
                entry(0x8769, 4, 1, be32(exifIfd)),
                data = be16(1) + entry(0x9286, 7, comment.size.toLong(), be32(exifData)) + be32(0) + comment,
            )

        val unicode = "UNICODE\u0000".toByteArray() + "Grüße".toByteArray(Charsets.UTF_16BE)
        assertEquals(
            listOf<Finding>(Finding.OtherExif(listOf(ExifField("UserComment", 0x9286, ExifValue.Text("Grüße"))))),
            Exif.read(block(unicode), effective = true).findings,
        )
        val blank = "ASCII\u0000\u0000\u0000".toByteArray() + "        ".toByteArray()
        assertEquals(
            listOf<Finding>(Finding.OtherExif(listOf(ExifField("UserComment", 0x9286, null)))),
            Exif.read(block(blank), effective = true).findings,
        )
    }

    @Test
    fun `text is shown as stored, without control characters`() {
        val bytes = tiff(entry(0x010F, 2, 4, "A\u0007b\u0000".toByteArray()))

        assertEquals(listOf<Finding>(Finding.Text(TextField.MAKE, "Ab")), Exif.read(bytes, effective = true).findings)
    }

    @Test
    fun `past the file's room, other fields are counted, not read`() {
        val bytes = tiff(entry(0xC001, 3, 1, be16(1)), entry(0xC002, 3, 1, be16(2)), entry(0xC003, 3, 1, be16(3)))

        val other = Exif.read(bytes, effective = true, fieldRoom = 1).findings.single() as Finding.OtherExif

        assertEquals(listOf(ExifField(null, 0xC001, ExifValue.Numbers(listOf(ExifNumber.Whole(1)), 1))), other.fields)
        assertEquals(2, other.unlisted)
        assertEquals(3, other.count)
    }

    @Test
    fun `a value is read from its first kilobyte only, for its text and for Android's blanking`() {
        // Thousands of tags can point at one large value: reading each in full was quadratic in the block's size.
        val hidden = ByteArray(1500) + "Hidden\u0000".toByteArray()
        val make = tiff(entry(0x010F, 2, hidden.size.toLong(), be32(dataOffset(1))), data = hidden)
        assertEquals(
            listOf<Finding>(Finding.OtherExif(listOf(ExifField("Make", 0x010F, null)))),
            Exif.read(make, effective = true).findings,
        )

        // A GPS value of 2000 zeros is no value Android blanked: its standard ones are a few bytes each.
        val gps = dataOffset(1)
        val area =
            tiff(entry(0x8825, 4, 1, be32(gps))) +
                be16(1) + entry(0x001C, 7, 2000, be32(gps + 2 + 12 + 4)) + be32(0) + ByteArray(2000)
        assertEquals(
            listOf<Finding>(Finding.OtherExif(listOf(ExifField("GPSAreaInformation", 0x001C, ExifValue.Bytes(2000))))),
            Exif.read(area, effective = true).findings,
        )
    }

    @Test
    fun `an empty text tag is still metadata`() {
        val bytes = tiff(entry(0x013B, 2, 2, " \u0000".toByteArray()))

        val findings = Exif.read(bytes, effective = true).findings

        assertEquals(listOf<Finding>(Finding.OtherExif(listOf(ExifField("Artist", 0x013B, null)))), findings)
    }
}

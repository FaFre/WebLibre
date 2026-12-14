/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.image_metadata

import java.time.LocalDateTime
import kotlin.math.abs
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import org.junit.After
import org.junit.Test

class JpegTest {
    private val fixtures = Fixtures()

    @After
    fun tearDown() = fixtures.close()

    private fun inspect(name: String) = ImageMetadata.inspect(fixtures.copy(name))

    private fun location(inspection: Inspection) = inspection.findings.filterIsInstance<Finding.Location>().single()

    private fun assertNear(expected: Double, actual: Double?) =
        assertTrue(actual != null && abs(expected - actual) < 0.0001, "expected $expected, got $actual")

    @Test
    fun `a JPEG with no metadata is clean`() {
        assertEquals(Inspection(InspectionStatus.CLEAN, ImageFormat.JPEG), inspect("base.jpg"))
    }

    @Test
    fun `everything the review shows is decoded from the EXIF IFDs`() {
        val inspection = inspect("exif_full.jpg")

        assertEquals(InspectionStatus.HAS_METADATA, inspection.status)
        assertEquals(6, inspection.orientation)
        val location = location(inspection)
        assertNear(52.52, location.latitude)
        assertNear(13.405, location.longitude)
        assertNear(34.5, location.altitudeMeters)
        assertEquals(
            listOf(
                Finding.Time(TimeKind.ORIGINAL, "2026:12:06 14:30:12", LocalDateTime.of(2026, 12, 6, 14, 30, 12), "+01:00"),
                Finding.Time(TimeKind.DIGITIZED, "2026:12:06 14:30:13", LocalDateTime.of(2026, 12, 6, 14, 30, 13), null),
                Finding.Time(TimeKind.MODIFIED, "2026:12:06 15:00:00", LocalDateTime.of(2026, 12, 6, 15, 0, 0), null),
                Finding.Time(TimeKind.GPS, "2026:12:06 13:30:12", LocalDateTime.of(2026, 12, 6, 13, 30, 12), null),
            ),
            inspection.findings.filterIsInstance<Finding.Time>(),
        )
        assertEquals(
            mapOf(
                TextField.MAKE to "ExampleMake",
                TextField.MODEL to "Example Model 1",
                TextField.LENS_MAKE to "LensMakeExample",
                TextField.LENS_MODEL to "Lens 35mm",
                TextField.SOFTWARE to "ExampleSoft 2.0",
                TextField.BODY_SERIAL_NUMBER to "BODY-SN-123",
                TextField.LENS_SERIAL_NUMBER to "LENS-SN-456",
                TextField.IMAGE_UNIQUE_ID to "UNIQUE-ID-0001",
                TextField.OWNER_NAME to "Owner Example",
                TextField.ARTIST to "Jane Example",
                TextField.COPYRIGHT to "Example Copyright",
            ),
            inspection.findings.filterIsInstance<Finding.Text>().associate { it.field to it.value },
        )
        // Every tag was shown or is a rendering tag.
        assertTrue(inspection.findings.none { it is Finding.OtherExif })
    }

    @Test
    fun `an altitude below sea level is negative, and tags that cannot be shown still count`() {
        val inspection = inspect("gps_below_sea.jpg")

        assertEquals(InspectionStatus.HAS_METADATA, inspection.status)
        val location = location(inspection)
        assertNear(-33.8688, location.latitude)
        assertNear(-70.6693, location.longitude)
        assertNear(-420.0, location.altitudeMeters)
        // Make stored as a SHORT, PrintIM, a tag of unknown type, UserComment and MakerNote: listed with what can be
        // shown of their values.
        val other = inspection.findings.filterIsInstance<Finding.OtherExif>().single()
        assertEquals(
            setOf(
                ExifField("Make", 0x010F, ExifValue.Numbers(listOf(ExifNumber.Whole(7)), 1)),
                ExifField("PrintImageMatching", 0xC4A5, ExifValue.Bytes(16)),
                ExifField(null, 0xFFF0, null),
                ExifField("UserComment", 0x9286, ExifValue.Text("a private comment")),
                ExifField("MakerNote", 0x927C, ExifValue.Bytes(23)),
            ),
            other.fields.toSet(),
        )
        assertEquals(5, other.count)
        assertTrue(inspection.findings.none { it is Finding.Text })
    }

    @Test
    fun `only tags on disk are shown`() {
        val inspection = inspect("original_time_only.jpg")

        // No DateTime derived from DateTimeOriginal, no size or default filled in.
        assertEquals(
            listOf<Finding>(Finding.Time(TimeKind.ORIGINAL, "2026:12:06 14:30:12", LocalDateTime.of(2026, 12, 6, 14, 30, 12), null)),
            inspection.findings,
        )
    }

    @Test
    fun `Orientation and rendering tags alone are clean`() {
        assertEquals(Inspection(InspectionStatus.CLEAN, ImageFormat.JPEG, orientation = 6), inspect("orientation_only.jpg"))
    }

    @Test
    fun `embedded previews and presence-only metadata are reported`() {
        val inspection = inspect("previews_presence.jpg")

        assertEquals(InspectionStatus.HAS_METADATA, inspection.status)
        assertEquals(
            setOf(
                Finding.EmbeddedPreview(PreviewKind.EXIF_THUMBNAIL),
                Finding.EmbeddedPreview(PreviewKind.JFIF_THUMBNAIL),
                Finding.EmbeddedPreview(PreviewKind.JFXX_THUMBNAIL),
                Finding.Present(PresenceKind.XMP),
                Finding.Present(PresenceKind.EXTENDED_XMP),
                Finding.Present(PresenceKind.IPTC),
                Finding.Present(PresenceKind.COMMENT),
            ),
            inspection.findings.toSet(),
        )
    }

    @Test
    fun `a JPEG repeating its EXIF segment lists a bounded number of rows, and is still cleaned whole`() {
        // A crafted file can repeat the segment thousands of times within the inspection limit: every row kept costs
        // memory, and the review draws a line for each.
        fun be16(value: Int) = byteArrayOf((value shr 8).toByte(), value.toByte())
        fun segment(index: Int): ByteArray {
            val make = be16(0x010F) + be16(2) + byteArrayOf(0, 0, 0, 4) + "M%02d".format(index).toByteArray() + byteArrayOf(0)
            val unknown = (0 until 10).map { be16(0xC000 + it) + be16(3) + byteArrayOf(0, 0, 0, 1) + be16(it) + be16(0) }
            val entries = listOf(make) + unknown
            val tiff = "MM".toByteArray() + be16(42) + byteArrayOf(0, 0, 0, 8) + be16(entries.size) +
                entries.fold(ByteArray(0), ByteArray::plus) + ByteArray(4)
            val payload = JpegSegments.EXIF + tiff
            return byteArrayOf(0xFF.toByte(), JpegWalker.MARKER_APP1.toByte()) + be16(payload.size + 2) + payload
        }
        val base = fixtures.copy("base.jpg").readBytes()
        val segments = (0 until 40).fold(ByteArray(0)) { bytes, index -> bytes + segment(index) }
        val source = fixtures.file("repeated_exif.jpg", base.copyOfRange(0, 2) + segments + base.copyOfRange(2, base.size))

        val inspection = ImageMetadata.inspect(source)

        assertEquals(InspectionStatus.HAS_METADATA, inspection.status)
        assertEquals(
            (0 until Finding.MAX_PER_KIND).map { Finding.Text(TextField.MAKE, "M%02d".format(it)) },
            inspection.findings.filterIsInstance<Finding.Text>(),
        )
        assertTrue(Finding.NotListed in inspection.findings)
        val other = inspection.findings.filterIsInstance<Finding.OtherExif>().single()
        assertEquals(Finding.MAX_OTHER_FIELDS, other.fields.size)
        assertEquals(400, other.count)

        val target = fixtures.output("repeated_exif.jpg")
        assertIs<CleanResult.Cleaned>(ImageMetadata.clean(source, target))
        assertTrue(jpegSegments(target).none { (marker, payload) -> JpegSegments.isExif(marker, payload) })
    }

    @Test
    fun `the first EXIF block sets the orientation, a second one is all metadata`() {
        val inspection = inspect("duplicate_exif_c2pa.jpg")

        assertEquals(6, inspection.orientation)
        assertEquals(
            setOf(
                Finding.Text(TextField.MAKE, "SecondBlock"),
                // The second block's Orientation is not the one the image is shown with.
                Finding.OtherExif(listOf(ExifField("Orientation", 0x0112, ExifValue.Numbers(listOf(ExifNumber.Whole(3)), 1)))),
                Finding.Present(PresenceKind.CONTENT_CREDENTIALS),
            ),
            inspection.findings.toSet(),
        )
    }

    @Test
    fun `an Ultra HDR gain map and a motion photo's video are reported`() {
        assertEquals(
            setOf(Finding.Present(PresenceKind.XMP), Finding.Present(PresenceKind.GAIN_MAP)),
            inspect("ultra_hdr.jpg").findings.toSet(),
        )
        assertEquals(
            setOf(Finding.Present(PresenceKind.XMP), Finding.Present(PresenceKind.APPENDED_DATA)),
            inspect("motion_photo.jpg").findings.toSet(),
        )
    }

    @Test
    fun `malformed input is never reported clean, and keeps what was found before the error`() {
        for (name in listOf("truncated.jpg", "bad_length.jpg", "exif_loop.jpg")) {
            val inspection = inspect(name)
            assertEquals(InspectionStatus.MALFORMED, inspection.status, name)
            assertTrue(inspection.incomplete, name)
        }
        assertTrue(Finding.Text(TextField.MAKE, "LoopMake") in inspect("exif_loop.jpg").findings)
    }

    @Test
    fun `cleaning keeps the image data and the orientation, and nothing else`() {
        val names =
            listOf(
                "exif_full.jpg", "gps_below_sea.jpg", "previews_presence.jpg", "duplicate_exif_c2pa.jpg",
                "ultra_hdr.jpg", "motion_photo.jpg", "orientation_only.jpg", "base.jpg", "restart_markers.jpg",
                "grayscale.jpg",
            )
        for (name in names) {
            val source = fixtures.copy(name)
            val before = source.sha256()
            val expected = ImageMetadata.inspect(source).orientation
            val target = fixtures.output(name)

            val result = ImageMetadata.clean(source, target)

            assertEquals(CleanResult.Cleaned(expected), result, name)
            assertContentEquals(before, source.sha256(), "$name: the source changed")
            assertEquals(Inspection(InspectionStatus.CLEAN, ImageFormat.JPEG, orientation = expected), ImageMetadata.inspect(target), name)
            assertSamePixels(source, target)

            val segments = jpegSegments(target)
            val metadata = segments.filter { (marker, _) -> marker in 0xE0..0xEF || marker == 0xFE }
            for ((marker, payload) in metadata) {
                assertTrue(
                    JpegSegments.isJfif(marker, payload) || JpegSegments.isExif(marker, payload),
                    "$name: segment ${marker.toString(16)} left in",
                )
            }
            val exif = metadata.filter { (marker, payload) -> JpegSegments.isExif(marker, payload) }
            if (expected == 1) {
                assertTrue(exif.isEmpty(), name)
            } else {
                assertContentEquals(JpegSegments.EXIF + Exif.orientationTiff(expected), exif.single().second, name)
            }
        }
    }

    @Test
    fun `a CMYK image keeps its Adobe segment`() {
        val source = fixtures.copy("cmyk_adobe.jpg")
        val target = fixtures.output("cmyk_adobe.jpg")

        assertEquals(CleanResult.Cleaned(3), ImageMetadata.clean(source, target))

        val adobe = { file: java.io.File -> jpegSegments(file).filter { JpegSegments.isAdobe(it.first, it.second) }.map { it.second.toList() } }
        assertEquals(adobe(source), adobe(target))
        assertEquals(1, adobe(target).size)
    }

    @Test
    fun `malformed input is not cleaned and leaves no file`() {
        for (name in listOf("truncated.jpg", "bad_length.jpg", "exif_loop.jpg")) {
            val target = fixtures.output(name)
            assertIs<CleanResult.Failed>(ImageMetadata.clean(fixtures.copy(name), target), name)
            assertFalse(target.exists(), name)
        }
    }

    @Test
    fun `verification rejects a copy whose image data changed`() {
        val source = fixtures.copy("exif_full.jpg")
        val target = fixtures.output("exif_full.jpg")
        ImageMetadata.clean(source, target)
        assertNull(ImageMetadata.verify(ImageFormat.JPEG, source, target, 6))

        val bytes = target.readBytes()
        // A byte of entropy-coded data, just before the EOI, that is no marker or stuffing.
        val at = (bytes.size - 3 downTo 0).first { bytes[it] != 0xFF.toByte() && bytes[it - 1] != 0xFF.toByte() }
        bytes[at] = (bytes[at] + 1).toByte().let { if (it == 0xFF.toByte()) 0x01 else it }
        target.writeBytes(bytes)

        assertNotNull(ImageMetadata.verify(ImageFormat.JPEG, source, target, 6))
    }

    @Test
    fun `verification rejects any EXIF besides WebLibre's Orientation block`() {
        val source = fixtures.copy("exif_full.jpg")
        val target = fixtures.output("exif_full.jpg")
        ImageMetadata.clean(source, target)
        val clean = target.readBytes()
        val jfifEnd = 2 + 2 + 16

        fun withSegment(segment: ByteArray) = clean.copyOfRange(0, jfifEnd) + segment + clean.copyOfRange(jfifEnd, clean.size)

        // A second EXIF block carrying a make.
        val make = byteArrayOf(0x01, 0x0F, 0x00, 0x02, 0x00, 0x00, 0x00, 0x02, 0x41, 0x00, 0x00, 0x00)
        val tiff = byteArrayOf(0x4D, 0x4D, 0x00, 0x2A, 0x00, 0x00, 0x00, 0x08, 0x00, 0x01) + make + ByteArray(4)
        val payload = JpegSegments.EXIF + tiff
        target.writeBytes(withSegment(byteArrayOf(0xFF.toByte(), 0xE1.toByte(), 0x00, (payload.size + 2).toByte()) + payload))
        assertNotNull(ImageMetadata.verify(ImageFormat.JPEG, source, target, 6))

        // The template for another orientation.
        target.writeBytes(clean.copyOfRange(0, jfifEnd) + JpegSegments.orientationSegment(3) + clean.copyOfRange(jfifEnd + 36, clean.size))
        assertNotNull(ImageMetadata.verify(ImageFormat.JPEG, source, target, 6))

        // A comment.
        target.writeBytes(withSegment(byteArrayOf(0xFF.toByte(), 0xFE.toByte(), 0x00, 0x04, 0x68, 0x69)))
        assertNotNull(ImageMetadata.verify(ImageFormat.JPEG, source, target, 6))

        // Data after the EOI.
        target.writeBytes(clean + byteArrayOf(1, 2, 3))
        assertNotNull(ImageMetadata.verify(ImageFormat.JPEG, source, target, 6))
    }
}

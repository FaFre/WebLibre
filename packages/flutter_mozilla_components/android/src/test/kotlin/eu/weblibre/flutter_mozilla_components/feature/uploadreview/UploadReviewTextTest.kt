/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature.uploadreview

import android.content.Context
import android.text.Spanned
import eu.weblibre.image_metadata.ExifField
import eu.weblibre.image_metadata.ExifNumber
import eu.weblibre.image_metadata.ExifValue
import eu.weblibre.image_metadata.Finding
import eu.weblibre.image_metadata.ImageMetadata
import eu.weblibre.image_metadata.Inspection
import eu.weblibre.image_metadata.InspectionStatus
import eu.weblibre.image_metadata.PresenceKind
import eu.weblibre.image_metadata.TextField
import eu.weblibre.image_metadata.TimeKind
import java.io.File
import java.nio.file.Files
import java.time.LocalDateTime
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class UploadReviewTextTest {
    private val context: Context = RuntimeEnvironment.getApplication()
    private val text = UploadReviewText(context)

    private fun groups(vararg findings: Finding) = text.groups(findings.toList()).map { it.title to it.rows.strings() }

    private fun List<CharSequence>.strings() = map(CharSequence::toString)

    @Test
    fun `a photo's findings are grouped as location, time, device, identifiers`() {
        val photo = File(Files.createTempDirectory("upload_review_text").toFile(), "photo.jpg")
        photo.writeBytes(javaClass.getResourceAsStream("/uploadreview/exif_full.jpg")!!.use { it.readBytes() })

        val groups = text.groups(ImageMetadata.inspect(photo).findings)

        assertEquals(listOf("Location", "Time", "Device", "Identifiers"), groups.map { it.title })
        assertTrue(groups[0].rows.first().startsWith("Coordinates: "), groups[0].rows.toString())
        assertTrue(groups[0].rows.any { it.startsWith("Altitude: ") && it.endsWith(" m") })
        assertTrue(groups[1].rows.any { it.startsWith("Taken: ") && "(UTC" in it }, groups[1].rows.toString())
        assertTrue(groups[2].rows.any { it.startsWith("Camera maker: ") })
        assertTrue(groups[3].rows.any { it.startsWith("Camera serial number: ") })
    }

    @Test
    fun `only what is stored is shown, below sea level as a negative altitude`() {
        assertEquals(
            listOf("Location" to listOf("Latitude: -33.5", "Altitude: -12.5 m")),
            groups(Finding.Location(latitude = -33.5, longitude = null, altitudeMeters = -12.5)),
        )
    }

    @Test
    fun `what was found is marked apart from its label, wherever the translation puts it`() {
        val rows = text.groups(
            listOf(
                Finding.Location(48.5, 11.25, null),
                Finding.Text(TextField.MAKE, "TestCam"),
                Finding.Present(PresenceKind.XMP),
            ),
        ).flatMap { it.rows }
        fun values(line: CharSequence) = (line as? Spanned)
            ?.let { spanned ->
                spanned.getSpans(0, spanned.length, UploadReviewText.Value::class.java)
                    .sortedBy(spanned::getSpanStart)
                    .map { spanned.subSequence(spanned.getSpanStart(it), spanned.getSpanEnd(it)).toString() }
            }
            .orEmpty()

        assertEquals(listOf("Coordinates: 48.5, 11.25", "Camera maker: TestCam", "XMP metadata"), rows.strings())
        assertEquals(listOf("48.5", "11.25"), values(rows[0]))
        assertEquals(listOf("TestCam"), values(rows[1]))
        assertEquals(emptyList(), values(rows[2]), "a line without a value is no label")
    }

    @Test
    fun `a location Android blanked is said so under Location`() {
        assertEquals(
            listOf("Location" to listOf("Blanked by Android: the file holds no coordinates")),
            groups(Finding.LocationBlanked),
        )
    }

    @Test
    fun `a date that does not parse is shown as stored, and its offset next to it`() {
        assertEquals(
            listOf(
                "Time" to listOf(
                    "Modified: 2026:13:45 99:00:00",
                    "Taken: Dec 6, 2026, 2:30:12 PM (UTC+01:00)",
                ),
            ),
            groups(
                Finding.Time(TimeKind.MODIFIED, "2026:13:45 99:00:00", null, null),
                Finding.Time(TimeKind.ORIGINAL, "2026:12:06 14:30:12", LocalDateTime.of(2026, 12, 6, 14, 30, 12), "+01:00"),
            ),
        )
    }

    @Test
    fun `presence rows and text fields go under Other, and the other EXIF fields behind their count`() {
        val groups = text.groups(
            listOf(
                Finding.Present(PresenceKind.XMP),
                Finding.Text(TextField.OWNER_NAME, "Jane"),
                Finding.PngText("parameters"),
                Finding.OtherExif(
                    listOf(
                        ExifField("ExposureTime", 0x829A, ExifValue.Numbers(listOf(ExifNumber.Fraction(1, 125)), 1)),
                        ExifField("FNumber", 0x829D, ExifValue.Numbers(listOf(ExifNumber.Fraction(28, 10)), 1)),
                    ),
                ),
            ),
        )

        assertEquals(
            listOf(
                "Identifiers" to listOf("Owner: Jane"),
                "Other" to listOf("XMP metadata", "Text field “parameters”"),
            ),
            groups.map { it.title to it.rows.strings() },
        )
        assertEquals(
            listOf(UploadReviewText.GroupKind.IDENTIFIERS, UploadReviewText.GroupKind.OTHER),
            groups.map { it.kind },
        )
        val more = groups.last().more!!
        assertEquals("2 other EXIF fields", more.summary)
        assertEquals(listOf("ExposureTime" to "1/125", "FNumber" to "2.8"), more.fields.map { it.name to it.value })
        assertEquals(listOf("ExposureTime: 1/125", "FNumber: 2.8"), more.fields.map { it.spoken })
        assertNull(more.unreferenced)
    }

    @Test
    fun `each other EXIF field shows its value as stored, and an unknown one its number`() {
        val more = text.groups(
            listOf(
                Finding.OtherExif(
                    listOf(
                        ExifField("UserComment", 0x9286, ExifValue.Text("a private comment")),
                        ExifField("MakerNote", 0x927C, ExifValue.Bytes(2345)),
                        ExifField("PrintImageMatching", 0xC4A5, ExifValue.Bytes(1)),
                        ExifField("BitsPerSample", 0x0102, ExifValue.Numbers((1L..8L).map(ExifNumber::Whole), 10)),
                        ExifField("Gamma", 0xA500, ExifValue.Numbers(listOf(ExifNumber.Fraction(22, 0)), 1)),
                        ExifField("Artist", 0x013B, null),
                        ExifField(null, 0xABCD, ExifValue.Bytes(12)),
                    ),
                    unreferencedData = true,
                ),
            ),
        ).single().more!!

        // Seven fields and the data no field points to.
        assertEquals("8 other EXIF fields", more.summary)
        assertEquals(
            listOf(
                "UserComment" to "a private comment",
                "MakerNote" to "2,345 bytes",
                "PrintImageMatching" to "1 byte",
                "BitsPerSample" to "1, 2, 3, 4, 5, 6, 7, 8, …",
                "Gamma" to "22/0",
                "Artist" to null,
                "Unknown tag 0xABCD" to "12 bytes",
            ),
            more.fields.map { it.name to it.value },
        )
        assertEquals("Artist", more.fields[5].spoken, "a field holding nothing is read by its name")
        assertEquals("Data no field points to", more.unreferenced)
    }

    @Test
    fun `findings past a kind's cap end the Other group with one line, and unlisted fields end their list`() {
        val exposure = ExifField("ExposureTime", 0x829A, ExifValue.Numbers(listOf(ExifNumber.Fraction(1, 125)), 1))
        val groups = text.groups(
            listOf(
                Finding.PngText("parameters"),
                Finding.NotListed,
                Finding.OtherExif(listOf(exposure), unlisted = 300),
            ),
        )

        assertEquals(
            listOf("Other" to listOf("Text field “parameters”", "More not listed")),
            groups.map { it.title to it.rows.strings() },
        )
        val more = groups.single().more!!
        assertEquals("301 other EXIF fields", more.summary)
        assertEquals(listOf("ExposureTime"), more.fields.map { it.name })
        assertEquals("More not listed", more.notListed)
    }

    @Test
    fun `an Other group holds just the other EXIF fields when nothing else was found`() {
        val groups = text.groups(listOf(Finding.OtherExif(emptyList(), unreferencedData = true)))

        assertEquals(listOf("Other" to emptyList<String>()), groups.map { it.title to it.rows.strings() })
        assertEquals("1 other EXIF field", groups.single().more!!.summary)
        assertEquals(emptyList(), groups.single().more!!.fields)
    }

    @Test
    fun `each state but metadata says what happens to the file`() {
        fun file(state: UploadFileState, status: InspectionStatus) =
            UploadReviewFile("a.jpg", state, Inspection(status, null), "a.jpg", "a.jpg", staged = null)

        assertEquals("Not an image: sent unchanged", text.state(file(UploadFileState.NON_IMAGE, InspectionStatus.NON_IMAGE)))
        assertNull(text.state(file(UploadFileState.HAS_METADATA, InspectionStatus.HAS_METADATA)))
        assertEquals(
            "The hidden details could not be removed safely.",
            text.state(file(UploadFileState.CLEAN_FAILED, InspectionStatus.HAS_METADATA)),
        )
        assertEquals("Too large to check (0 B).", text.state(file(UploadFileState.TOO_LARGE, InspectionStatus.TOO_LARGE)))
    }

    @Test
    @Config(qualifiers = "de")
    fun `in German, with German numbers`() {
        val german = UploadReviewText(RuntimeEnvironment.getApplication())
        assertEquals(
            listOf("Ort" to listOf("Koordinaten: 48,13743, 11,57549")),
            german.groups(listOf(Finding.Location(48.137431, 11.575492, null))).map { it.title to it.rows.strings() },
        )
    }
}

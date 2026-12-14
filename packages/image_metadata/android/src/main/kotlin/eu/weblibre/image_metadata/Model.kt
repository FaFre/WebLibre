/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.image_metadata

import java.time.LocalDateTime

/** An image format told apart by its first bytes. */
enum class ImageFormat {
    JPEG,
    PNG,
    WEBP,
    HEIF,
    AVIF,
    JPEG_XL,
    TIFF,
    GIF,
}

/** What a file is, from its first bytes alone. */
sealed interface Sniffed {
    /** Not an image format this review looks at: sent unchanged. */
    data object NonImage : Sniffed

    /** A format whose metadata this package can read and remove. */
    data class Supported(val format: ImageFormat) : Sniffed

    /** An image format that can carry metadata, but that this package does not handle yet. */
    data class Unsupported(val format: ImageFormat) : Sniffed
}

/** The state of one file after [ImageMetadata.inspect]. */
enum class InspectionStatus {
    /** Not an image format the review looks at. */
    NON_IMAGE,

    /** Nothing private was found. */
    CLEAN,

    /** Private metadata was found, and [ImageMetadata.clean] can remove it. */
    HAS_METADATA,

    /** An image format that can carry metadata but is not handled yet. */
    UNSUPPORTED,

    /** Reading the file failed. */
    UNREADABLE,

    /** A structure or checksum error: [Inspection.findings] are what was read before it, and incomplete. */
    MALFORMED,

    /** Above [ImageMetadata.INSPECTION_LIMIT_BYTES]: not inspected. */
    TOO_LARGE,
}

/** The result of [ImageMetadata.inspect]. */
data class Inspection(
    val status: InspectionStatus,
    /** The format from the file's bytes, or null for a non-image or an unreadable file. */
    val format: ImageFormat?,
    val findings: List<Finding> = emptyList(),
    /**
     * The orientation the image is displayed with: the Orientation tag of its first EXIF block, 1 when there is
     * none or it is out of range.
     */
    val orientation: Int = 1,
) {
    /** Whether [findings] stop at a structure error, so the file may hold more than they say. */
    val incomplete: Boolean
        get() = status == InspectionStatus.MALFORMED
}

/** Something private found in a file. Values are as stored, trimmed of padding; nothing is derived. */
sealed interface Finding {
    /**
     * GPS position. A coordinate is set only when its value and its reference (N/S, E/W) are both on disk;
     * [altitudeMeters] is negative below sea level (`GPSAltitudeRef` = 1).
     */
    data class Location(
        val latitude: Double?,
        val longitude: Double?,
        val altitudeMeters: Double?,
    ) : Finding

    /**
     * GPS tags whose values hold only zeros, as Android leaves them when it hands a photo to an app without location
     * access: the tags are there, the position is not.
     */
    data object LocationBlanked : Finding

    /** A capture or modification time. */
    data class Time(
        val kind: TimeKind,
        /** As stored, for example `2026:12:06 14:30:12`. */
        val raw: String,
        /** [raw] parsed, or null when it is not a valid EXIF date and time. */
        val dateTime: LocalDateTime?,
        /** The matching `OffsetTime*` as stored (`+01:00`), when there is one. */
        val offset: String?,
    ) : Finding

    /** A text field identifying the device, the software or a person. */
    data class Text(val field: TextField, val value: String) : Finding

    /** An embedded image, which may show the photo before it was cropped or edited. */
    data class EmbeddedPreview(val kind: PreviewKind) : Finding

    /** Metadata whose content is not shown, only its presence. */
    data class Present(val kind: PresenceKind) : Finding

    /** A PNG text chunk, by its keyword (image generators store their prompts under `parameters`). */
    data class PngText(val keyword: String) : Finding

    /**
     * EXIF tags without a row of their own, private or unknown, in the order they are stored; and whether a block
     * holds [unreferencedData], bytes no tag points to, which count as one more item. Past [MAX_OTHER_FIELDS] a file's
     * fields are only counted, in [unlisted]: a crafted file can hold hundreds of thousands.
     */
    data class OtherExif(
        val fields: List<ExifField>,
        val unreferencedData: Boolean = false,
        val unlisted: Int = 0,
    ) : Finding {
        /** What the row counts: every field, listed or not, and unreferenced data as one more. */
        val count: Int
            get() = fields.size + unlisted + if (unreferencedData) 1 else 0
    }

    /**
     * More findings of kinds already listed than a file lists: past [MAX_PER_KIND] of a kind, findings are dropped
     * unread. Real files stay far below; a crafted file can repeat a block or chunk without end.
     */
    data object NotListed : Finding

    companion object {
        /** The most findings of one kind (one class) a file lists. */
        const val MAX_PER_KIND = 32

        /** The most [OtherExif] fields a file lists. */
        const val MAX_OTHER_FIELDS = 256
    }
}

/** One EXIF tag without a row of its own. */
data class ExifField(
    /** Its name in the TIFF, EXIF or GPS specification (`ExposureTime`), or null for a tag none of them defines. */
    val name: String?,
    /** The tag number, which names a tag that has no name. */
    val tag: Int,
    /** The value as stored, or null when it is empty or of a type that is walked but not read. */
    val value: ExifValue?,
)

/** An [ExifField]'s value as stored. Nothing is converted or looked up. */
sealed interface ExifValue {
    /** Text, displayable: ASCII, or text a tag stores in another type (`UserComment`, Windows' `XPComment`). */
    data class Text(val text: String) : ExifValue

    /** Whole numbers or fractions: the first values, and how many the tag holds in [total]. */
    data class Numbers(val values: List<ExifNumber>, val total: Long) : ExifValue

    /** Data that is neither text nor a few numbers, such as a maker note: only its size in bytes. */
    data class Bytes(val size: Long) : ExifValue
}

sealed interface ExifNumber {
    data class Whole(val value: Long) : ExifNumber

    /** A RATIONAL or SRATIONAL as stored, for example 1/125; [denominator] may be 0. */
    data class Fraction(val numerator: Long, val denominator: Long) : ExifNumber
}

enum class TimeKind {
    /** `DateTimeOriginal`: when the photo was taken. */
    ORIGINAL,

    /** `DateTimeDigitized`. */
    DIGITIZED,

    /** `DateTime`: when the file was last changed. */
    MODIFIED,

    /** `GPSDateStamp` with `GPSTimeStamp`, in UTC. */
    GPS,
}

enum class TextField {
    MAKE,
    MODEL,
    LENS_MAKE,
    LENS_MODEL,
    SOFTWARE,
    BODY_SERIAL_NUMBER,
    LENS_SERIAL_NUMBER,
    IMAGE_UNIQUE_ID,
    OWNER_NAME,
    ARTIST,
    COPYRIGHT,
}

enum class PreviewKind {
    /** The EXIF thumbnail (IFD1). */
    EXIF_THUMBNAIL,

    /** A thumbnail inside the JFIF header. */
    JFIF_THUMBNAIL,

    /** A JFIF extension (JFXX) thumbnail. */
    JFXX_THUMBNAIL,

    /** Further images described by a Multi-Picture Format index, appended after the photo. */
    MPF_IMAGES,
}

enum class PresenceKind {
    XMP,
    EXTENDED_XMP,

    /** IPTC or other Photoshop data (APP13). */
    IPTC,

    /** A JPEG comment. */
    COMMENT,

    /** C2PA Content Credentials (JPEG APP11 JUMBF, PNG `caBX`). */
    CONTENT_CREDENTIALS,

    /** An Ultra HDR gain map: removing it keeps the photo but loses its HDR boost. */
    GAIN_MAP,

    /** Data after the end of the image, such as a motion photo's video. */
    APPENDED_DATA,

    /** The PNG `tIME` chunk. */
    PNG_TIME,

    /** Other metadata segments or chunks, such as vendor data. */
    OTHER_METADATA,
}

/** The result of [ImageMetadata.clean]. */
sealed interface CleanResult {
    /** The target holds the verified copy; [orientation] is the Orientation it keeps (1: no EXIF at all). */
    data class Cleaned(val orientation: Int) : CleanResult

    /** Nothing usable was written: the target does not exist. [reason] names no file or value, for logs. */
    data class Failed(val reason: String) : CleanResult
}

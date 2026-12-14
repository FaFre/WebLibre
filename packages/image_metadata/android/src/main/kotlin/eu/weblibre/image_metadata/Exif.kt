/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.image_metadata

import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException

/** What one EXIF block (a TIFF structure) holds. */
internal class ExifBlock(
    /** The block's IFD0 Orientation as stored, or null when it has none that decodes. */
    val orientation: Int?,
    val findings: List<Finding>,
    /** A structure error, after which [findings] are incomplete; null when the whole block was walked. */
    val error: String?,
    /** True when IFD0 has no Orientation, or one stored as the spec says: a single SHORT from 1 to 8. */
    val orientationWellFormed: Boolean = true,
)

/**
 * Walks the IFDs of an EXIF block by tag id: IFD0, the EXIF, GPS and interoperability IFDs it points to, and IFD1
 * (the thumbnail). Every offset and count is checked against the block. Only what is stored is reported: no default
 * is filled in and no tag is derived from another (unlike `androidx.exifinterface`).
 *
 * A tag counts as metadata unless it is a structural pointer holding one offset or, in the block that sets the image's
 * orientation, one of [RENDERING_TAGS] stored with its expected type and count. Metadata that can be shown becomes a
 * finding of its own; the rest is listed in [Finding.OtherExif], whatever its type, so a file is never clean because a
 * value could not be decoded or a known tag held more than it should.
 */
internal object Exif {
    /**
     * Reads [tiff], a TIFF header and its IFDs. [effective] is true for the block whose Orientation the image is
     * displayed with (the first): its rendering tags are not metadata. In any other block every tag is. [fieldRoom] is
     * how many other fields the file still lists ([FindingCollector.otherFieldRoom]): values are read for those only,
     * the rest are counted.
     */
    fun read(tiff: ByteArray, effective: Boolean, fieldRoom: Int = Finding.MAX_OTHER_FIELDS): ExifBlock {
        val walk = Walk(tiff)
        walk.run()
        return classify(walk, effective, fieldRoom)
    }

    /** WebLibre's fixed EXIF block: a big-endian TIFF header and an IFD0 holding only [orientation]. */
    fun orientationTiff(orientation: Int): ByteArray {
        require(orientation in 2..8) { "orientation $orientation needs no EXIF" }
        return byteArrayOf(
            0x4D, 0x4D, 0x00, 0x2A, // "MM", 42
            0x00, 0x00, 0x00, 0x08, // IFD0 at 8
            0x00, 0x01, // one entry
            0x01, 0x12, 0x00, 0x03, 0x00, 0x00, 0x00, 0x01, // Orientation, SHORT, count 1
            0x00, orientation.toByte(), 0x00, 0x00, // its value
            0x00, 0x00, 0x00, 0x00, // no IFD1
        )
    }

    private enum class Ifd { IFD0, EXIF, GPS, INTEROP, IFD1 }

    private class Entry(
        val ifd: Ifd,
        val tag: Int,
        val type: Int,
        val count: Long,
        /** Where the value starts in the block; meaningful only when [length] is known. */
        val offset: Int,
        /** The value's size in bytes, or null for a type this walk does not know. */
        val length: Int?,
    )

    private class Walk(val bytes: ByteArray) {
        val entries = mutableListOf<Entry>()
        var error: String? = null
        var bigEndian = true

        /** Byte ranges the header, the IFDs, their values and the thumbnail take up. */
        private val referenced = mutableListOf<LongRange>()

        fun u16(at: Long): Int {
            val a = bytes[at.toInt()].toInt() and 0xFF
            val b = bytes[at.toInt() + 1].toInt() and 0xFF
            return if (bigEndian) (a shl 8) or b else (b shl 8) or a
        }

        fun u32(at: Long): Long {
            val high = u16(if (bigEndian) at else at + 2).toLong()
            val low = u16(if (bigEndian) at + 2 else at).toLong()
            return (high shl 16) or low
        }

        fun run() {
            try {
                walk()
            } catch (e: MalformedImageException) {
                error = e.message
            }
        }

        private fun walk() {
            if (bytes.size < 8) throw MalformedImageException("EXIF header truncated")
            bigEndian =
                when {
                    bytes[0] == 'M'.code.toByte() && bytes[1] == 'M'.code.toByte() -> true
                    bytes[0] == 'I'.code.toByte() && bytes[1] == 'I'.code.toByte() -> false
                    else -> throw MalformedImageException("EXIF byte order")
                }
            if (u16(2) != TIFF_MAGIC) throw MalformedImageException("EXIF magic number")
            referenced += 0L until 8L

            val pending = ArrayDeque<Pair<Ifd, Long>>()
            pending += Ifd.IFD0 to u32(4)
            val visited = mutableSetOf<Long>()
            while (pending.isNotEmpty()) {
                val (ifd, offset) = pending.removeFirst()
                if (!visited.add(offset)) throw MalformedImageException("EXIF IFD loop")
                if (offset < 8 || offset + 2 > bytes.size) throw MalformedImageException("EXIF IFD offset past end")
                val count = u16(offset)
                val entriesEnd = offset + 2 + ENTRY_SIZE * count
                if (entriesEnd > bytes.size) throw MalformedImageException("EXIF IFD past end")
                // IFDs do not share entries, so all of them fit the block's 12-byte slots. Overlapping IFDs, each a few
                // bytes on from the last, would read the same bytes again and again: entries quadratic in the block's
                // size, enough to run out of memory.
                if ((entries.size + count).toLong() > bytes.size / ENTRY_SIZE) {
                    throw MalformedImageException("EXIF IFDs overlap")
                }
                referenced += offset until minOf(entriesEnd + 4, bytes.size.toLong())

                for (i in 0 until count) {
                    val entry = readEntry(ifd, offset + 2 + ENTRY_SIZE * i)
                    entries += entry
                    val child = childIfd(ifd, entry.tag) ?: continue
                    val target = pointer(entry) ?: throw MalformedImageException("EXIF IFD pointer")
                    pending += child to target
                }

                // Each IFD of the main chain ends with the offset of the next: IFD0 leads to IFD1, the thumbnail. Any
                // further one is walked like IFD1, so nothing can hide behind it.
                if ((ifd == Ifd.IFD0 || ifd == Ifd.IFD1) && entriesEnd + 4 <= bytes.size) {
                    val next = u32(entriesEnd)
                    if (next != 0L) pending += Ifd.IFD1 to next
                }
            }
        }

        private fun readEntry(ifd: Ifd, at: Long): Entry {
            val tag = u16(at)
            val type = u16(at + 2)
            val count = u32(at + 4)
            val unit = TYPE_SIZES[type] ?: return Entry(ifd, tag, type, count, (at + 8).toInt(), null)
            val length = count * unit
            if (length <= 4) return Entry(ifd, tag, type, count, (at + 8).toInt(), length.toInt())
            val valueOffset = u32(at + 8)
            if (valueOffset + length > bytes.size) throw MalformedImageException("EXIF value past end")
            referenced += valueOffset until valueOffset + length
            return Entry(ifd, tag, type, count, valueOffset.toInt(), length.toInt())
        }

        /**
         * Whether the block holds data no IFD, value or thumbnail takes up: bytes a tag walk would never see. Zeros
         * are padding (writers align values, some pad the block to a fixed size) and do not count.
         */
        fun hasUnreferencedData(): Boolean {
            val ranges = referenced.toMutableList()
            fun ifd1Value(tag: Int) =
                entries.firstOrNull { it.ifd == Ifd.IFD1 && it.tag == tag }?.let(::ints)?.firstOrNull()
            val start = ifd1Value(TAG_JPEG_OFFSET)
            val length = ifd1Value(TAG_JPEG_LENGTH)
            if (start != null && length != null && start + length <= bytes.size) ranges += start until start + length

            var end = 0L
            for (range in ranges.sortedBy { it.first } + listOf(bytes.size.toLong() until bytes.size.toLong() + 1)) {
                for (at in end until minOf(range.first, bytes.size.toLong())) {
                    if (bytes[at.toInt()] != 0.toByte()) return true
                }
                end = maxOf(end, range.last + 1)
            }
            return false
        }

        private fun pointer(entry: Entry): Long? =
            if ((entry.type == TYPE_LONG || entry.type == TYPE_IFD) && entry.count >= 1) {
                u32(entry.offset.toLong())
            } else {
                null
            }

        // Decoding. Each returns null when the entry's type or count does not fit.

        /** The first [limit] values of an integer-typed entry (IFD offsets included). */
        fun ints(entry: Entry, limit: Long = entry.count): List<Long>? {
            val unit = TYPE_SIZES[entry.type] ?: return null
            val at = entry.offset.toLong()
            val count = minOf(entry.count, limit).toInt()
            return when (entry.type) {
                TYPE_BYTE -> List(count) { (bytes[(at + it).toInt()].toLong() and 0xFF) }
                TYPE_SBYTE -> List(count) { bytes[(at + it).toInt()].toLong() }
                TYPE_SHORT -> List(count) { u16(at + it * unit).toLong() }
                TYPE_SSHORT -> List(count) { u16(at + it * unit).toShort().toLong() }
                TYPE_LONG, TYPE_IFD -> List(count) { u32(at + it * unit) }
                TYPE_SLONG -> List(count) { u32(at + it * unit).toInt().toLong() }
                else -> null
            }
        }

        /** The first [limit] values of a RATIONAL or SRATIONAL entry, as numerator and denominator. */
        fun rationals(entry: Entry, limit: Long = entry.count): List<Pair<Long, Long>>? {
            val signed =
                when (entry.type) {
                    TYPE_RATIONAL -> false
                    TYPE_SRATIONAL -> true
                    else -> return null
                }
            return List(minOf(entry.count, limit).toInt()) {
                val at = entry.offset.toLong() + it * 8L
                val numerator = u32(at)
                val denominator = u32(at + 4)
                if (signed) numerator.toInt().toLong() to denominator.toInt().toLong() else numerator to denominator
            }
        }

        /**
         * Whether every byte of [entry]'s value is zero; false when its size is unknown or past [MAX_DECODED_BYTES].
         * Android zeroes the standard GPS values in place, and those are a few bytes each.
         */
        fun isZero(entry: Entry): Boolean {
            val length = entry.length ?: return false
            if (length > MAX_DECODED_BYTES) return false
            return (entry.offset until entry.offset + length).all { bytes[it] == 0.toByte() }
        }

        /** ASCII as stored: parts between NULs, trimmed, joined; null when empty or not ASCII-typed. */
        fun text(entry: Entry): String? {
            if (entry.type != TYPE_ASCII || entry.length == null) return null
            val raw = String(bytes, entry.offset, minOf(entry.length, MAX_DECODED_BYTES), Charsets.UTF_8)
            return raw.split('\u0000')
                .map { it.displayable() }
                .filter { it.isNotEmpty() }
                .joinToString(" / ")
                .ifEmpty { null }
        }

        /**
         * [entry]'s value for the list of other tags: text, a few numbers, or the size of anything else. Text in
         * another type is read for the tags that define it (`UserComment` and the GPS text tags with their character
         * code, Windows' `XP*` tags in UTF-16) and for a short run of printable ASCII (`ExifVersion` is `0232`).
         * Null when the value is empty, or its type is walked but not read.
         */
        fun value(entry: Entry): ExifValue? {
            val length = entry.length ?: return null
            if (length == 0) return null
            val text =
                when {
                    (entry.ifd to entry.tag) in CHARACTER_CODE_TAGS -> characterCodeText(entry)
                    entry.ifd == Ifd.IFD0 && entry.tag in XP_TAGS && entry.type == TYPE_BYTE ->
                        String(bytes, entry.offset, minOf(length, MAX_DECODED_BYTES), Charsets.UTF_16LE)
                    entry.type == TYPE_UNDEFINED && length <= MAX_SHORT_TEXT &&
                        (0 until length).all { bytes[entry.offset + it].toInt() in PRINTABLE_ASCII } ->
                        String(bytes, entry.offset, length, Charsets.US_ASCII)
                    else -> null
                }
            if (text != null) {
                return text.split('\u0000').map { it.displayable() }.filter { it.isNotEmpty() }.joinToString(" / ")
                    .ifEmpty { null }
                    ?.let(ExifValue::Text)
            }
            return when (entry.type) {
                TYPE_ASCII -> text(entry)?.let(ExifValue::Text)
                // Byte arrays past a few values are data, not numbers.
                TYPE_BYTE, TYPE_SBYTE ->
                    if (entry.count <= MAX_SHOWN_VALUES) numbers(entry) else ExifValue.Bytes(length.toLong())
                TYPE_SHORT, TYPE_SSHORT, TYPE_LONG, TYPE_SLONG, TYPE_IFD, TYPE_RATIONAL, TYPE_SRATIONAL -> numbers(entry)
                else -> ExifValue.Bytes(length.toLong())
            }
        }

        private fun numbers(entry: Entry): ExifValue.Numbers? {
            val values =
                ints(entry, MAX_SHOWN_VALUES)?.map(ExifNumber::Whole)
                    ?: rationals(entry, MAX_SHOWN_VALUES)?.map { ExifNumber.Fraction(it.first, it.second) }
                    ?: return null
            return ExifValue.Numbers(values, entry.count)
        }

        /** Text after an 8-byte character code (EXIF 2.32, `UserComment`): ASCII, or UCS-2 in the block's byte order. */
        private fun characterCodeText(entry: Entry): String? {
            val length = entry.length ?: return null
            if (entry.type != TYPE_UNDEFINED || length < CHARACTER_CODE_SIZE) return null
            val code = String(bytes, entry.offset, CHARACTER_CODE_SIZE, Charsets.US_ASCII)
            val charset =
                when (code) {
                    "ASCII\u0000\u0000\u0000" -> Charsets.US_ASCII
                    "UNICODE\u0000" -> if (bigEndian) Charsets.UTF_16BE else Charsets.UTF_16LE
                    else -> return null
                }
            return String(
                bytes,
                entry.offset + CHARACTER_CODE_SIZE,
                minOf(length - CHARACTER_CODE_SIZE, MAX_DECODED_BYTES),
                charset,
            )
        }
    }

    private fun childIfd(ifd: Ifd, tag: Int): Ifd? =
        when {
            ifd == Ifd.IFD0 && tag == TAG_EXIF_IFD -> Ifd.EXIF
            ifd == Ifd.IFD0 && tag == TAG_GPS_IFD -> Ifd.GPS
            ifd == Ifd.EXIF && tag == TAG_INTEROP_IFD -> Ifd.INTEROP
            else -> null
        }

    private fun classify(walk: Walk, effective: Boolean, fieldRoom: Int): ExifBlock {
        val entries = walk.entries
        // Shown or structural: not counted as "other". Identity, as one IFD may repeat a tag.
        val accounted = HashSet<Entry>()
        fun find(ifd: Ifd, tag: Int) = entries.firstOrNull { it.ifd == ifd && it.tag == tag }

        // A pointer with more values than its one offset holds data no walk reads.
        entries.filterTo(accounted) { childIfd(it.ifd, it.tag) != null && it.count == 1L }
        if (effective) {
            entries.filterTo(accounted) { RENDERING_TAGS[it.ifd]?.get(it.tag)?.fits(it) == true }
        }
        val orientationEntry = find(Ifd.IFD0, TAG_ORIENTATION)
        val orientation = orientationEntry?.let { walk.ints(it)?.firstOrNull() }?.toInt()
        val orientationWellFormed =
            orientationEntry == null ||
                (orientationEntry.type == TYPE_SHORT && orientationEntry.count == 1L && orientation in 1..8)

        val findings = mutableListOf<Finding>()
        // Android hands a photo to an app without location access with the values of the standard GPS tags zeroed:
        // the tags stay, the position is gone. That is said once, not listed as empty fields.
        val standardGps = entries.filter { it.ifd == Ifd.GPS && it.tag <= LAST_BLANKED_GPS_TAG }
        if (standardGps.isNotEmpty() && standardGps.all(walk::isZero)) {
            findings += Finding.LocationBlanked
            accounted += standardGps
        }
        location(walk, ::find, accounted)?.let(findings::add)
        findings += times(walk, ::find, accounted)

        for ((key, field) in TEXT_TAGS) {
            val entry = find(key.first, key.second) ?: continue
            val value = walk.text(entry) ?: continue
            findings += Finding.Text(field, value)
            accounted += entry
        }

        val ifd1 = entries.filter { it.ifd == Ifd.IFD1 }
        if (ifd1.any { it.tag == TAG_JPEG_OFFSET || it.tag == TAG_STRIP_OFFSETS }) {
            findings += Finding.EmbeddedPreview(PreviewKind.EXIF_THUMBNAIL)
            ifd1.filterTo(accounted) { it.tag in THUMBNAIL_TAGS }
        }

        // Data no tag points to is counted as one more item: it is there, and nothing here can say what it is.
        val unreferenced = walk.error == null && walk.hasUnreferencedData()
        val unaccounted = entries.filter { it !in accounted }
        // Values are read only for the fields the file still lists; the rest are counted.
        val other = unaccounted.take(fieldRoom.coerceAtLeast(0)).map {
            ExifField(tagName(it.ifd, it.tag), it.tag, walk.value(it))
        }
        val unlisted = unaccounted.size - other.size
        if (other.isNotEmpty() || unlisted > 0 || unreferenced) {
            findings += Finding.OtherExif(other, unreferenced, unlisted)
        }

        return ExifBlock(orientation, findings, walk.error, orientationWellFormed)
    }

    private fun location(
        walk: Walk,
        find: (Ifd, Int) -> Entry?,
        accounted: MutableSet<Entry>,
    ): Finding.Location? {
        fun coordinate(valueTag: Int, refTag: Int, positive: String, negative: String, max: Double): Double? {
            val value = find(Ifd.GPS, valueTag) ?: return null
            val ref = find(Ifd.GPS, refTag) ?: return null
            val sign =
                when (walk.text(ref)) {
                    positive -> 1
                    negative -> -1
                    else -> return null
                }
            val parts = walk.rationals(value)?.takeIf { it.size >= 3 } ?: return null
            if (parts.any { it.second == 0L || it.first < 0 }) return null
            val degrees =
                parts[0].first.toDouble() / parts[0].second +
                    parts[1].first.toDouble() / parts[1].second / 60 +
                    parts[2].first.toDouble() / parts[2].second / 3600
            if (degrees > max) return null
            accounted += value
            accounted += ref
            return sign * degrees
        }

        val latitude = coordinate(TAG_GPS_LATITUDE, TAG_GPS_LATITUDE_REF, "N", "S", 90.0)
        val longitude = coordinate(TAG_GPS_LONGITUDE, TAG_GPS_LONGITUDE_REF, "E", "W", 180.0)

        val altitude =
            find(Ifd.GPS, TAG_GPS_ALTITUDE)?.let { entry ->
                val value = walk.rationals(entry)?.firstOrNull()?.takeIf { it.second != 0L } ?: return@let null
                val refEntry = find(Ifd.GPS, TAG_GPS_ALTITUDE_REF)
                // The reference's default is 0, above sea level (EXIF 2.3, GPSAltitudeRef).
                val ref = if (refEntry == null) 0L else walk.ints(refEntry)?.firstOrNull() ?: return@let null
                val sign =
                    when (ref) {
                        0L -> 1
                        1L -> -1
                        else -> return@let null
                    }
                accounted += entry
                refEntry?.let(accounted::add)
                sign * value.first.toDouble() / value.second
            }

        if (latitude == null && longitude == null && altitude == null) return null
        find(Ifd.GPS, TAG_GPS_VERSION)?.let(accounted::add)
        return Finding.Location(latitude, longitude, altitude)
    }

    private fun times(walk: Walk, find: (Ifd, Int) -> Entry?, accounted: MutableSet<Entry>): List<Finding.Time> {
        val times = mutableListOf<Finding.Time>()
        for ((kind, tags) in TIME_TAGS) {
            val entry = find(tags.first.first, tags.first.second) ?: continue
            val raw = walk.text(entry) ?: continue
            accounted += entry
            val offsetEntry = find(Ifd.EXIF, tags.second)
            val offset = offsetEntry?.let(walk::text)
            if (offset != null) accounted += offsetEntry
            times += Finding.Time(kind, raw, parseDateTime(raw), offset)
        }

        val dateEntry = find(Ifd.GPS, TAG_GPS_DATE)
        val date = dateEntry?.let(walk::text)
        if (date != null) {
            accounted += dateEntry
            val timeEntry = find(Ifd.GPS, TAG_GPS_TIME)
            val time =
                timeEntry?.let(walk::rationals)
                    ?.takeIf { parts -> parts.size >= 3 && parts.all { it.second != 0L && it.first >= 0 } }
                    ?.let { parts ->
                        val (hours, minutes, seconds) = parts.take(3).map { (it.first / it.second).toInt() }
                        "%02d:%02d:%02d".format(hours, minutes, seconds)
                    }
            if (time != null) accounted += timeEntry
            val raw = if (time != null) "$date $time" else date
            times += Finding.Time(TimeKind.GPS, raw, parseDateTime(raw), null)
        }
        return times
    }

    private fun parseDateTime(raw: String): LocalDateTime? =
        try {
            LocalDateTime.parse(raw, EXIF_DATE_TIME)
        } catch (e: DateTimeParseException) {
            null
        }

    private val EXIF_DATE_TIME = DateTimeFormatter.ofPattern("uuuu:MM:dd HH:mm:ss")

    const val TIFF_MAGIC = 42
    private const val ENTRY_SIZE = 12L

    private const val TYPE_BYTE = 1
    private const val TYPE_ASCII = 2
    private const val TYPE_SHORT = 3
    private const val TYPE_LONG = 4
    private const val TYPE_RATIONAL = 5
    private const val TYPE_SBYTE = 6
    private const val TYPE_UNDEFINED = 7
    private const val TYPE_SSHORT = 8
    private const val TYPE_SLONG = 9
    private const val TYPE_SRATIONAL = 10
    private const val TYPE_IFD = 13

    /** Bytes per value of each TIFF type; UNDEFINED (7), FLOAT (11) and DOUBLE (12) are walked, not decoded. */
    private val TYPE_SIZES =
        mapOf(
            1 to 1, 2 to 1, 3 to 2, 4 to 4, 5 to 8, 6 to 1, 7 to 1,
            8 to 2, 9 to 4, 10 to 8, 11 to 4, 12 to 8, 13 to 4,
        )

    const val TAG_ORIENTATION = 0x0112
    private const val TAG_EXIF_IFD = 0x8769
    private const val TAG_GPS_IFD = 0x8825
    private const val TAG_INTEROP_IFD = 0xA005
    private const val TAG_STRIP_OFFSETS = 0x0111
    private const val TAG_JPEG_OFFSET = 0x0201
    private const val TAG_JPEG_LENGTH = 0x0202

    private const val TAG_GPS_VERSION = 0x0000
    private const val TAG_GPS_LATITUDE_REF = 0x0001
    private const val TAG_GPS_LATITUDE = 0x0002
    private const val TAG_GPS_LONGITUDE_REF = 0x0003
    private const val TAG_GPS_LONGITUDE = 0x0004
    private const val TAG_GPS_ALTITUDE_REF = 0x0005
    private const val TAG_GPS_ALTITUDE = 0x0006
    private const val TAG_GPS_TIME = 0x0007
    private const val TAG_GPS_DATE = 0x001D

    /**
     * The GPS tags Android blanks run from `GPSVersionID` (0x0000) to `GPSDifferential` (0x001E), all 31 of EXIF 2.2
     * (MediaProvider's redacted EXIF tags).
     */
    private const val LAST_BLANKED_GPS_TAG = 0x001E

    /** The type and count a rendering tag is stored with. Stored any other way, it can carry anything. */
    private class Shape(val types: Set<Int>, val count: Long) {
        fun fits(entry: Entry) = entry.type in types && entry.count == count
    }

    /** Tags that only say how to render the image: Orientation, resolution, colour space, size, EXIF version. */
    private val RENDERING_TAGS =
        mapOf(
            Ifd.IFD0 to
                mapOf(
                    0x0112 to Shape(setOf(TYPE_SHORT), 1), // Orientation
                    0x011A to Shape(setOf(TYPE_RATIONAL), 1), // XResolution
                    0x011B to Shape(setOf(TYPE_RATIONAL), 1), // YResolution
                    0x0128 to Shape(setOf(TYPE_SHORT), 1), // ResolutionUnit
                    0x0213 to Shape(setOf(TYPE_SHORT), 1), // YCbCrPositioning
                ),
            Ifd.EXIF to
                mapOf(
                    0x9000 to Shape(setOf(TYPE_UNDEFINED), 4), // ExifVersion
                    0xA001 to Shape(setOf(TYPE_SHORT), 1), // ColorSpace
                    0xA002 to Shape(setOf(TYPE_SHORT, TYPE_LONG), 1), // PixelXDimension
                    0xA003 to Shape(setOf(TYPE_SHORT, TYPE_LONG), 1), // PixelYDimension
                ),
        )

    /** The structure of an IFD1 thumbnail, covered by its [PreviewKind.EXIF_THUMBNAIL] finding. */
    private val THUMBNAIL_TAGS =
        setOf(
            0x0100, 0x0101, 0x0102, 0x0103, 0x0106, 0x0111, 0x0112, 0x0115, 0x0116, 0x0117, 0x011A, 0x011B, 0x011C,
            0x0128, 0x0201, 0x0202, 0x0211, 0x0212, 0x0213, 0x0214,
        )

    private val TEXT_TAGS =
        listOf(
            (Ifd.IFD0 to 0x010F) to TextField.MAKE,
            (Ifd.IFD0 to 0x0110) to TextField.MODEL,
            (Ifd.EXIF to 0xA433) to TextField.LENS_MAKE,
            (Ifd.EXIF to 0xA434) to TextField.LENS_MODEL,
            (Ifd.IFD0 to 0x0131) to TextField.SOFTWARE,
            (Ifd.EXIF to 0xA431) to TextField.BODY_SERIAL_NUMBER,
            (Ifd.EXIF to 0xA435) to TextField.LENS_SERIAL_NUMBER,
            (Ifd.EXIF to 0xA420) to TextField.IMAGE_UNIQUE_ID,
            (Ifd.EXIF to 0xA430) to TextField.OWNER_NAME,
            (Ifd.IFD0 to 0x013B) to TextField.ARTIST,
            (Ifd.IFD0 to 0x8298) to TextField.COPYRIGHT,
        )

    /** Each time tag with the `OffsetTime*` tag (in the EXIF IFD) that belongs to it. */
    private val TIME_TAGS =
        listOf(
            TimeKind.ORIGINAL to ((Ifd.EXIF to 0x9003) to 0x9011),
            TimeKind.DIGITIZED to ((Ifd.EXIF to 0x9004) to 0x9012),
            TimeKind.MODIFIED to ((Ifd.IFD0 to 0x0132) to 0x9010),
        )

    /**
     * The most bytes of one value read as text: more than a row shows ([displayable] keeps 200 characters). Thousands
     * of tags can point at one large value, and reading each in full made a block's cost quadratic in its size.
     */
    private const val MAX_DECODED_BYTES = 1024

    /** How many values of a numeric tag the list of other tags shows; a byte array with more is shown as data. */
    private const val MAX_SHOWN_VALUES = 8L

    /** The longest UNDEFINED value read as text when it is all printable ASCII. */
    private const val MAX_SHORT_TEXT = 16
    private val PRINTABLE_ASCII = 0x20..0x7E
    private const val CHARACTER_CODE_SIZE = 8

    /** Text after a character code: `UserComment`, `GPSProcessingMethod`, `GPSAreaInformation`. */
    private val CHARACTER_CODE_TAGS = setOf(Ifd.EXIF to 0x9286, Ifd.GPS to 0x001B, Ifd.GPS to 0x001C)

    /** Windows' `XPTitle`, `XPComment`, `XPAuthor`, `XPKeywords` and `XPSubject`: UTF-16LE in a BYTE array. */
    private val XP_TAGS = 0x9C9B..0x9C9F

    /**
     * A tag's name. Tag numbers have one meaning in IFD0, IFD1 and the EXIF IFD, and their own in the GPS and
     * interoperability IFDs. `androidx.exifinterface` holds the same names, in tables it keeps private.
     */
    private fun tagName(ifd: Ifd, tag: Int): String? =
        when (ifd) {
            Ifd.GPS -> GPS_TAG_NAMES[tag]
            Ifd.INTEROP -> INTEROP_TAG_NAMES[tag]
            Ifd.IFD0, Ifd.EXIF, Ifd.IFD1 -> TAG_NAMES[tag]
        }

    /** TIFF 6.0 and EXIF 2.32 tags, and those Adobe, Microsoft and printers add to EXIF blocks. */
    private val TAG_NAMES =
        mapOf(
            0x000B to "ProcessingSoftware",
            0x00FE to "NewSubfileType",
            0x00FF to "SubfileType",
            0x0100 to "ImageWidth",
            0x0101 to "ImageLength",
            0x0102 to "BitsPerSample",
            0x0103 to "Compression",
            0x0106 to "PhotometricInterpretation",
            0x0107 to "Thresholding",
            0x010A to "FillOrder",
            0x010D to "DocumentName",
            0x010E to "ImageDescription",
            0x010F to "Make",
            0x0110 to "Model",
            0x0111 to "StripOffsets",
            0x0112 to "Orientation",
            0x0115 to "SamplesPerPixel",
            0x0116 to "RowsPerStrip",
            0x0117 to "StripByteCounts",
            0x011A to "XResolution",
            0x011B to "YResolution",
            0x011C to "PlanarConfiguration",
            0x011D to "PageName",
            0x011E to "XPosition",
            0x011F to "YPosition",
            0x0128 to "ResolutionUnit",
            0x0129 to "PageNumber",
            0x012D to "TransferFunction",
            0x0131 to "Software",
            0x0132 to "DateTime",
            0x013B to "Artist",
            0x013C to "HostComputer",
            0x013D to "Predictor",
            0x013E to "WhitePoint",
            0x013F to "PrimaryChromaticities",
            0x0140 to "ColorMap",
            0x0141 to "HalftoneHints",
            0x0142 to "TileWidth",
            0x0143 to "TileLength",
            0x0144 to "TileOffsets",
            0x0145 to "TileByteCounts",
            0x014A to "SubIFDs",
            0x0151 to "TargetPrinter",
            0x0152 to "ExtraSamples",
            0x0153 to "SampleFormat",
            0x0201 to "JPEGInterchangeFormat",
            0x0202 to "JPEGInterchangeFormatLength",
            0x0211 to "YCbCrCoefficients",
            0x0212 to "YCbCrSubSampling",
            0x0213 to "YCbCrPositioning",
            0x0214 to "ReferenceBlackWhite",
            0x02BC to "XMLPacket",
            0x4746 to "Rating",
            0x4749 to "RatingPercent",
            0x800D to "ImageID",
            0x828D to "CFARepeatPatternDim",
            0x828E to "CFAPattern",
            0x8298 to "Copyright",
            0x829A to "ExposureTime",
            0x829D to "FNumber",
            0x83BB to "IPTC-NAA",
            0x8649 to "ImageResources",
            0x8769 to "ExifIFDPointer",
            0x8773 to "InterColorProfile",
            0x8822 to "ExposureProgram",
            0x8824 to "SpectralSensitivity",
            0x8825 to "GPSInfoIFDPointer",
            0x8827 to "PhotographicSensitivity",
            0x8828 to "OECF",
            0x8830 to "SensitivityType",
            0x8831 to "StandardOutputSensitivity",
            0x8832 to "RecommendedExposureIndex",
            0x8833 to "ISOSpeed",
            0x8834 to "ISOSpeedLatitudeyyy",
            0x8835 to "ISOSpeedLatitudezzz",
            0x9000 to "ExifVersion",
            0x9003 to "DateTimeOriginal",
            0x9004 to "DateTimeDigitized",
            0x9010 to "OffsetTime",
            0x9011 to "OffsetTimeOriginal",
            0x9012 to "OffsetTimeDigitized",
            0x9101 to "ComponentsConfiguration",
            0x9102 to "CompressedBitsPerPixel",
            0x9201 to "ShutterSpeedValue",
            0x9202 to "ApertureValue",
            0x9203 to "BrightnessValue",
            0x9204 to "ExposureBiasValue",
            0x9205 to "MaxApertureValue",
            0x9206 to "SubjectDistance",
            0x9207 to "MeteringMode",
            0x9208 to "LightSource",
            0x9209 to "Flash",
            0x920A to "FocalLength",
            0x9214 to "SubjectArea",
            0x927C to "MakerNote",
            0x9286 to "UserComment",
            0x9290 to "SubSecTime",
            0x9291 to "SubSecTimeOriginal",
            0x9292 to "SubSecTimeDigitized",
            0x9400 to "Temperature",
            0x9401 to "Humidity",
            0x9402 to "Pressure",
            0x9403 to "WaterDepth",
            0x9404 to "Acceleration",
            0x9405 to "CameraElevationAngle",
            0x9C9B to "XPTitle",
            0x9C9C to "XPComment",
            0x9C9D to "XPAuthor",
            0x9C9E to "XPKeywords",
            0x9C9F to "XPSubject",
            0xA000 to "FlashpixVersion",
            0xA001 to "ColorSpace",
            0xA002 to "PixelXDimension",
            0xA003 to "PixelYDimension",
            0xA004 to "RelatedSoundFile",
            0xA005 to "InteroperabilityIFDPointer",
            0xA20B to "FlashEnergy",
            0xA20C to "SpatialFrequencyResponse",
            0xA20E to "FocalPlaneXResolution",
            0xA20F to "FocalPlaneYResolution",
            0xA210 to "FocalPlaneResolutionUnit",
            0xA214 to "SubjectLocation",
            0xA215 to "ExposureIndex",
            0xA217 to "SensingMethod",
            0xA300 to "FileSource",
            0xA301 to "SceneType",
            0xA302 to "CFAPattern",
            0xA401 to "CustomRendered",
            0xA402 to "ExposureMode",
            0xA403 to "WhiteBalance",
            0xA404 to "DigitalZoomRatio",
            0xA405 to "FocalLengthIn35mmFilm",
            0xA406 to "SceneCaptureType",
            0xA407 to "GainControl",
            0xA408 to "Contrast",
            0xA409 to "Saturation",
            0xA40A to "Sharpness",
            0xA40B to "DeviceSettingDescription",
            0xA40C to "SubjectDistanceRange",
            0xA420 to "ImageUniqueID",
            0xA430 to "CameraOwnerName",
            0xA431 to "BodySerialNumber",
            0xA432 to "LensSpecification",
            0xA433 to "LensMake",
            0xA434 to "LensModel",
            0xA435 to "LensSerialNumber",
            0xA460 to "CompositeImage",
            0xA461 to "SourceImageNumberOfCompositeImage",
            0xA462 to "SourceExposureTimesOfCompositeImage",
            0xA500 to "Gamma",
            0xC4A5 to "PrintImageMatching",
            0xEA1C to "Padding",
            0xEA1D to "OffsetSchema",
        )

    private val GPS_TAG_NAMES =
        mapOf(
            0x0000 to "GPSVersionID",
            0x0001 to "GPSLatitudeRef",
            0x0002 to "GPSLatitude",
            0x0003 to "GPSLongitudeRef",
            0x0004 to "GPSLongitude",
            0x0005 to "GPSAltitudeRef",
            0x0006 to "GPSAltitude",
            0x0007 to "GPSTimeStamp",
            0x0008 to "GPSSatellites",
            0x0009 to "GPSStatus",
            0x000A to "GPSMeasureMode",
            0x000B to "GPSDOP",
            0x000C to "GPSSpeedRef",
            0x000D to "GPSSpeed",
            0x000E to "GPSTrackRef",
            0x000F to "GPSTrack",
            0x0010 to "GPSImgDirectionRef",
            0x0011 to "GPSImgDirection",
            0x0012 to "GPSMapDatum",
            0x0013 to "GPSDestLatitudeRef",
            0x0014 to "GPSDestLatitude",
            0x0015 to "GPSDestLongitudeRef",
            0x0016 to "GPSDestLongitude",
            0x0017 to "GPSDestBearingRef",
            0x0018 to "GPSDestBearing",
            0x0019 to "GPSDestDistanceRef",
            0x001A to "GPSDestDistance",
            0x001B to "GPSProcessingMethod",
            0x001C to "GPSAreaInformation",
            0x001D to "GPSDateStamp",
            0x001E to "GPSDifferential",
            0x001F to "GPSHPositioningError",
        )

    private val INTEROP_TAG_NAMES =
        mapOf(
            0x0001 to "InteroperabilityIndex",
            0x0002 to "InteroperabilityVersion",
            0x1000 to "RelatedImageFileFormat",
            0x1001 to "RelatedImageWidth",
            0x1002 to "RelatedImageLength",
        )
}

/**
 * One file's findings, gathered as its blocks and chunks arrive. A file within the inspection limit can repeat an EXIF
 * block or a text chunk millions of times, and every finding kept costs memory and a row in the sheet; so each finding
 * is kept once, at most [Finding.MAX_PER_KIND] of a kind, and the other EXIF fields of every block go in one row with
 * at most [Finding.MAX_OTHER_FIELDS] listed. Past a cap, findings are only noted ([cut]) or counted
 * ([Finding.OtherExif.unlisted]).
 */
internal class FindingCollector {
    private val kept = LinkedHashSet<Finding>()
    private val perKind = HashMap<Class<out Finding>, Int>()
    private val otherFields = mutableListOf<ExifField>()
    private var otherUnlisted = 0
    private var unreferencedData = false
    private var sawOther = false

    /** Whether a finding was dropped because its kind had reached the cap. */
    var cut = false
        private set

    /** How many more other EXIF fields the file lists. */
    val otherFieldRoom: Int
        get() = Finding.MAX_OTHER_FIELDS - otherFields.size

    fun add(finding: Finding) {
        if (finding is Finding.OtherExif) {
            val listed = finding.fields.take(otherFieldRoom)
            otherFields += listed
            otherUnlisted += finding.unlisted + finding.fields.size - listed.size
            unreferencedData = unreferencedData || finding.unreferencedData
            sawOther = true
            return
        }
        if (finding in kept) return
        val count = perKind[finding.javaClass] ?: 0
        if (count >= Finding.MAX_PER_KIND) {
            cut = true
            return
        }
        kept += finding
        perKind[finding.javaClass] = count + 1
    }

    /** The findings kept, other EXIF fields aside, in the order they came. */
    val listed: List<Finding>
        get() = kept.toList()

    /** The other EXIF fields of every block in one row, or null when no block had any. */
    val other: Finding.OtherExif?
        get() = if (sawOther) Finding.OtherExif(otherFields.toList(), unreferencedData, otherUnlisted) else null
}

/** Text fit to show: control characters removed, padding trimmed, length bounded. */
internal fun String.displayable(): String {
    val printable = filter { !it.isISOControl() }.trim()
    return if (printable.length > MAX_TEXT_LENGTH) printable.take(MAX_TEXT_LENGTH).trimEnd() + "…" else printable
}

private const val MAX_TEXT_LENGTH = 200

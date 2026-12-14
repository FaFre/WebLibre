/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature.uploadreview

import android.content.Context
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.format.Formatter
import androidx.core.os.ConfigurationCompat
import eu.weblibre.flutter_mozilla_components.R
import eu.weblibre.image_metadata.ExifField
import eu.weblibre.image_metadata.ExifNumber
import eu.weblibre.image_metadata.ExifValue
import eu.weblibre.image_metadata.Finding
import eu.weblibre.image_metadata.PresenceKind
import eu.weblibre.image_metadata.PreviewKind
import eu.weblibre.image_metadata.TextField
import eu.weblibre.image_metadata.TimeKind
import java.text.NumberFormat
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.util.Locale

/**
 * The review's words for a file, in [context]'s language: its state, and what
 * was found in it grouped as the dialog shows it. Values are shown as stored;
 * numbers and dates are formatted for the window's locale, and nothing is
 * derived or filled in.
 */
internal class UploadReviewText(private val context: Context) {
    enum class GroupKind { LOCATION, TIME, DEVICE, IDENTIFIERS, OTHER }

    /**
     * One group: a line per finding, and under Other the EXIF fields without a row of their own ([more]). In a
     * line, what was found is marked as a [Value], apart from its label ("Taken: ").
     */
    class Group(val kind: GroupKind, val title: String, val rows: List<CharSequence>, val more: MoreFields? = null)

    /** Marks a value within a line, so the sheet can set it apart from the label around it. */
    class Value

    /**
     * "N other EXIF fields", which the user opens to read [fields]; [notListed]
     * when the file has more than it lists, and [unreferenced] when data no
     * field points to was found too.
     */
    class MoreFields(
        val summary: String,
        val fields: List<Field>,
        val unreferenced: String? = null,
        val notListed: String? = null,
    )

    /**
     * One EXIF field: its name, as the standard spells it, and its value as
     * stored, or null when it holds nothing. [spoken] says both in one line,
     * for screen readers.
     */
    class Field(val name: String, val value: String?, val spoken: String)

    private val locale: Locale = ConfigurationCompat.getLocales(context.resources.configuration)[0] ?: Locale.getDefault()
    private val degrees = NumberFormat.getNumberInstance(locale).apply { maximumFractionDigits = 5 }
    private val meters = NumberFormat.getNumberInstance(locale).apply { maximumFractionDigits = 1 }
    private val integers = NumberFormat.getIntegerInstance(locale)
    private val decimals = NumberFormat.getNumberInstance(locale).apply { maximumFractionDigits = 4 }
    private val dateTime = DateTimeFormatter.ofLocalizedDateTime(FormatStyle.MEDIUM).withLocale(locale)

    /** The line under a file, or null when its findings say it all. */
    fun state(file: UploadReviewFile): String? = when (file.state) {
        UploadFileState.NON_IMAGE -> string(R.string.weblibre_upload_review_state_non_image)
        UploadFileState.CLEAN -> string(R.string.weblibre_upload_review_state_clean)
        UploadFileState.HAS_METADATA -> null
        UploadFileState.UNSUPPORTED -> string(R.string.weblibre_upload_review_state_unsupported)
        UploadFileState.UNREADABLE -> string(R.string.weblibre_upload_review_state_unreadable)
        UploadFileState.MALFORMED -> string(R.string.weblibre_upload_review_state_malformed)
        UploadFileState.TOO_LARGE -> string(
            R.string.weblibre_upload_review_state_too_large,
            Formatter.formatShortFileSize(context, file.staged?.length() ?: 0),
        )
        UploadFileState.CLEAN_FAILED -> string(R.string.weblibre_upload_review_state_clean_failed)
    }

    /** What was found, grouped: location, time, device, identifiers, other. Empty groups are left out. */
    fun groups(findings: List<Finding>): List<Group> {
        val location = mutableListOf<CharSequence>()
        val time = mutableListOf<CharSequence>()
        val device = mutableListOf<CharSequence>()
        val identifiers = mutableListOf<CharSequence>()
        val other = mutableListOf<CharSequence>()
        var more: MoreFields? = null
        for (finding in findings) {
            when (finding) {
                is Finding.Location -> location += location(finding)
                Finding.LocationBlanked -> location += string(R.string.weblibre_upload_review_location_blanked)
                is Finding.Time -> time += time(finding)
                is Finding.Text -> when (finding.field) {
                    TextField.MAKE, TextField.MODEL, TextField.LENS_MAKE, TextField.LENS_MODEL, TextField.SOFTWARE ->
                        device += text(finding)
                    else -> identifiers += text(finding)
                }
                is Finding.EmbeddedPreview -> other += preview(finding.kind)
                is Finding.Present -> other += presence(finding.kind)
                is Finding.PngText -> other += line(R.string.weblibre_upload_review_png_text, finding.keyword)
                Finding.NotListed -> other += string(R.string.weblibre_upload_review_not_listed)
                is Finding.OtherExif -> more = MoreFields(
                    context.resources.getQuantityString(R.plurals.weblibre_upload_review_other_exif, finding.count, finding.count),
                    finding.fields.map(::field),
                    if (finding.unreferencedData) string(R.string.weblibre_upload_review_exif_unreferenced) else null,
                    if (finding.unlisted > 0) string(R.string.weblibre_upload_review_not_listed) else null,
                )
            }
        }
        return listOfNotNull(
            group(GroupKind.LOCATION, R.string.weblibre_upload_review_group_location, location),
            group(GroupKind.TIME, R.string.weblibre_upload_review_group_time, time),
            group(GroupKind.DEVICE, R.string.weblibre_upload_review_group_device, device),
            group(GroupKind.IDENTIFIERS, R.string.weblibre_upload_review_group_identifiers, identifiers),
            group(GroupKind.OTHER, R.string.weblibre_upload_review_group_other, other, more),
        )
    }

    private fun group(kind: GroupKind, title: Int, rows: List<CharSequence>, more: MoreFields? = null): Group? =
        if (rows.isEmpty() && more == null) null else Group(kind, string(title), rows, more)

    private fun field(field: ExifField): Field {
        val name = field.name
            ?: string(R.string.weblibre_upload_review_exif_unknown_tag, "0x%04X".format(Locale.ROOT, field.tag))
        val value = field.value?.let(::value)
        return Field(name, value, if (value == null) name else string(R.string.weblibre_upload_review_exif_field, name, value))
    }

    private fun value(value: ExifValue): String = when (value) {
        is ExifValue.Text -> value.text
        is ExifValue.Numbers ->
            (value.values.map(::number) + if (value.total > value.values.size) listOf("…") else emptyList())
                .joinToString(", ")
        is ExifValue.Bytes -> context.resources.getQuantityString(
            R.plurals.weblibre_upload_review_exif_bytes,
            value.size.coerceAtMost(Int.MAX_VALUE.toLong()).toInt(),
            integers.format(value.size),
        )
    }

    /** A fraction as stored when it reads best that way (1/125, x/0), else in decimals (28/10 is 2.8). */
    private fun number(number: ExifNumber): String = when (number) {
        is ExifNumber.Whole -> integers.format(number.value)
        is ExifNumber.Fraction -> when {
            number.denominator == 1L -> integers.format(number.numerator)
            number.denominator == 0L || number.numerator == 1L || number.numerator == -1L ->
                "${integers.format(number.numerator)}/${integers.format(number.denominator)}"
            else -> decimals.format(number.numerator.toDouble() / number.denominator)
        }
    }

    private fun location(finding: Finding.Location): List<CharSequence> = buildList {
        val (latitude, longitude) = finding.latitude to finding.longitude
        when {
            latitude != null && longitude != null ->
                add(line(R.string.weblibre_upload_review_coordinates, degrees.format(latitude), degrees.format(longitude)))
            latitude != null -> add(line(R.string.weblibre_upload_review_latitude, degrees.format(latitude)))
            longitude != null -> add(line(R.string.weblibre_upload_review_longitude, degrees.format(longitude)))
        }
        finding.altitudeMeters?.let { add(line(R.string.weblibre_upload_review_altitude, meters.format(it))) }
    }

    private fun time(finding: Finding.Time): CharSequence {
        val value = finding.dateTime?.let(dateTime::format) ?: finding.raw
        val shown = finding.offset?.let { string(R.string.weblibre_upload_review_time_with_offset, value, it) } ?: value
        return line(
            when (finding.kind) {
                TimeKind.ORIGINAL -> R.string.weblibre_upload_review_time_original
                TimeKind.DIGITIZED -> R.string.weblibre_upload_review_time_digitized
                TimeKind.MODIFIED -> R.string.weblibre_upload_review_time_modified
                TimeKind.GPS -> R.string.weblibre_upload_review_time_gps
            },
            shown,
        )
    }

    private fun text(finding: Finding.Text): CharSequence = line(
        when (finding.field) {
            TextField.MAKE -> R.string.weblibre_upload_review_make
            TextField.MODEL -> R.string.weblibre_upload_review_model
            TextField.LENS_MAKE -> R.string.weblibre_upload_review_lens_make
            TextField.LENS_MODEL -> R.string.weblibre_upload_review_lens_model
            TextField.SOFTWARE -> R.string.weblibre_upload_review_software
            TextField.BODY_SERIAL_NUMBER -> R.string.weblibre_upload_review_body_serial
            TextField.LENS_SERIAL_NUMBER -> R.string.weblibre_upload_review_lens_serial
            TextField.IMAGE_UNIQUE_ID -> R.string.weblibre_upload_review_image_id
            TextField.OWNER_NAME -> R.string.weblibre_upload_review_owner
            TextField.ARTIST -> R.string.weblibre_upload_review_artist
            TextField.COPYRIGHT -> R.string.weblibre_upload_review_copyright
        },
        finding.value,
    )

    private fun preview(kind: PreviewKind): String = string(
        when (kind) {
            PreviewKind.EXIF_THUMBNAIL -> R.string.weblibre_upload_review_preview_exif
            PreviewKind.JFIF_THUMBNAIL -> R.string.weblibre_upload_review_preview_jfif
            PreviewKind.JFXX_THUMBNAIL -> R.string.weblibre_upload_review_preview_jfxx
            PreviewKind.MPF_IMAGES -> R.string.weblibre_upload_review_preview_mpf
        },
    )

    private fun presence(kind: PresenceKind): String = string(
        when (kind) {
            PresenceKind.XMP -> R.string.weblibre_upload_review_xmp
            PresenceKind.EXTENDED_XMP -> R.string.weblibre_upload_review_extended_xmp
            PresenceKind.IPTC -> R.string.weblibre_upload_review_iptc
            PresenceKind.COMMENT -> R.string.weblibre_upload_review_comment
            PresenceKind.CONTENT_CREDENTIALS -> R.string.weblibre_upload_review_content_credentials
            PresenceKind.GAIN_MAP -> R.string.weblibre_upload_review_gain_map
            PresenceKind.APPENDED_DATA -> R.string.weblibre_upload_review_appended_data
            PresenceKind.PNG_TIME -> R.string.weblibre_upload_review_png_time
            PresenceKind.OTHER_METADATA -> R.string.weblibre_upload_review_other_metadata
        },
    )

    private fun string(id: Int, vararg args: Any): String = context.getString(id, *args)

    /** [id]'s text with [values] put in, each marked as a [Value]; wherever the translation puts them. */
    private fun line(id: Int, vararg values: String): CharSequence {
        val text = context.getString(id, *values.indices.map { "$MARK_START$it$MARK_END" }.toTypedArray())
        val line = SpannableStringBuilder()
        var at = 0
        for (mark in MARK.findAll(text)) {
            line.append(text, at, mark.range.first)
            val start = line.length
            line.append(values[mark.groupValues[1].toInt()])
            line.setSpan(Value(), start, line.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            at = mark.range.last + 1
        }
        return line.append(text, at, text.length)
    }

    private companion object {
        // Private-use characters, which no translation holds, around a value's index.
        const val MARK_START = '\uE000'
        const val MARK_END = '\uE001'
        val MARK = Regex("$MARK_START(\\d+)$MARK_END")
    }
}

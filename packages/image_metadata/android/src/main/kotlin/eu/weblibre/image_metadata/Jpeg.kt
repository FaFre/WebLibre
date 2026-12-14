/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.image_metadata

import java.io.OutputStream
import java.security.MessageDigest

/** What a JPEG walk reports, in file order. */
internal interface JpegVisitor {
    /** A marker segment: [payload] is what follows its length field. */
    fun segment(marker: Int, payload: ByteArray) = Unit

    /** Entropy-coded bytes of a scan, verbatim: byte stuffing, restart markers and their fill bytes included. */
    fun entropy(bytes: ByteArray, offset: Int, length: Int) = Unit

    /** The EOI that ends the primary image, then the number of bytes after it. */
    fun end(trailing: Long) = Unit
}

/**
 * Walks a JPEG's markers up to the EOI that ends its primary image: segment lengths are checked against the data
 * that follows, and entropy-coded data is walked byte by byte (`FF 00` stuffing, `FF D0`–`D7` restarts, `FF FF`
 * fill). Anything that does not fit, including a marker this walk does not know, is a [MalformedImageException].
 */
internal object JpegWalker {
    fun walk(input: ImageInput, visitor: JpegVisitor) {
        if (input.read() != 0xFF || input.read() != MARKER_SOI) throw MalformedImageException("JPEG: no SOI")
        var sawFrame = false
        var sawScan = false
        var marker = nextMarker(input)
        while (true) {
            when (marker) {
                MARKER_EOI -> {
                    if (!sawScan) throw MalformedImageException("JPEG: EOI before any scan")
                    visitor.end(input.drain())
                    return
                }
                MARKER_SOI, in MARKER_RST0..MARKER_RST7, MARKER_TEM ->
                    throw MalformedImageException("JPEG: unexpected standalone marker")
                else -> {
                    if (!isKnownSegment(marker)) throw MalformedImageException("JPEG: unknown marker")
                    val length = input.readU16("JPEG segment length")
                    if (length < 2) throw MalformedImageException("JPEG: segment length")
                    val payload = input.readFully(length - 2, "JPEG segment")
                    if (isFrame(marker)) sawFrame = true
                    visitor.segment(marker, payload)
                    marker =
                        if (marker == MARKER_SOS) {
                            if (!sawFrame) throw MalformedImageException("JPEG: scan before frame")
                            sawScan = true
                            entropy(input, visitor)
                        } else {
                            nextMarker(input)
                        }
                }
            }
        }
    }

    /** Reads a marker: `FF`, optional fill `FF`s, then its code. */
    private fun nextMarker(input: ImageInput): Int {
        if (input.readByte("JPEG marker") != 0xFF) throw MalformedImageException("JPEG: data where a marker belongs")
        var code = input.readByte("JPEG marker")
        while (code == 0xFF) code = input.readByte("JPEG marker")
        if (code == 0x00) throw MalformedImageException("JPEG: stuffed byte outside a scan")
        return code
    }

    /** Hands a scan's entropy-coded data to [visitor]; returns the marker that ends it. */
    private fun entropy(input: ImageInput, visitor: JpegVisitor): Int {
        val run = ByteArray(RUN_SIZE)
        var length = 0
        fun put(byte: Int) {
            if (length == run.size) {
                visitor.entropy(run, 0, length)
                length = 0
            }
            run[length++] = byte.toByte()
        }

        while (true) {
            val byte = input.readByte("JPEG entropy-coded data")
            if (byte != 0xFF) {
                put(byte)
                continue
            }
            var fill = 0
            var code = input.readByte("JPEG entropy-coded data")
            while (code == 0xFF) {
                fill++
                code = input.readByte("JPEG entropy-coded data")
            }
            if (code == 0x00 || code in MARKER_RST0..MARKER_RST7) {
                repeat(fill + 1) { put(0xFF) }
                put(code)
            } else {
                // Fill bytes before the marker that ends the scan are padding, not data.
                if (length > 0) visitor.entropy(run, 0, length)
                return code
            }
        }
    }

    fun isFrame(marker: Int): Boolean = marker in FRAME_MARKERS

    /** Segments that carry image data, as opposed to metadata: tables, frame, scan headers. */
    fun isImageData(marker: Int): Boolean =
        isFrame(marker) || marker == MARKER_DQT || marker == MARKER_DHT || marker == MARKER_DAC ||
            marker == MARKER_DRI || marker == MARKER_DNL || marker == MARKER_SOS

    private fun isKnownSegment(marker: Int): Boolean =
        isImageData(marker) || marker in MARKER_APP0..MARKER_APP15 || marker == MARKER_COM

    const val MARKER_SOI = 0xD8
    const val MARKER_EOI = 0xD9
    const val MARKER_SOS = 0xDA
    const val MARKER_DQT = 0xDB
    const val MARKER_DNL = 0xDC
    const val MARKER_DRI = 0xDD
    const val MARKER_DHT = 0xC4
    const val MARKER_DAC = 0xCC
    const val MARKER_RST0 = 0xD0
    const val MARKER_RST7 = 0xD7
    const val MARKER_TEM = 0x01
    const val MARKER_APP0 = 0xE0
    const val MARKER_APP1 = 0xE1
    const val MARKER_APP2 = 0xE2
    const val MARKER_APP11 = 0xEB
    const val MARKER_APP13 = 0xED
    const val MARKER_APP14 = 0xEE
    const val MARKER_APP15 = 0xEF
    const val MARKER_COM = 0xFE

    /** SOF0–SOF15 without DHT (C4), JPG (C8) and DAC (CC). */
    private val FRAME_MARKERS = setOf(0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF)

    private const val RUN_SIZE = 64 * 1024
}

/** How a JPEG segment is treated: kept as is, kept rewritten, or dropped with what it is reported as. */
internal object JpegSegments {
    val JFIF = ascii("JFIF\u0000")
    val JFXX = ascii("JFXX\u0000")
    val EXIF = ascii("Exif\u0000\u0000")
    val XMP = ascii("http://ns.adobe.com/xap/1.0/\u0000")
    val EXTENDED_XMP = ascii("http://ns.adobe.com/xmp/extension/\u0000")
    val ICC_PROFILE = ascii("ICC_PROFILE\u0000")
    val MPF = ascii("MPF\u0000")
    val ADOBE = ascii("Adobe")
    val JUMBF = ascii("JP")

    /** The JFIF header's size without a thumbnail. */
    const val JFIF_LENGTH = 14

    fun isJfif(marker: Int, payload: ByteArray) =
        marker == JpegWalker.MARKER_APP0 && payload.size >= JFIF_LENGTH && payload.startsWith(JFIF)

    fun isExif(marker: Int, payload: ByteArray) = marker == JpegWalker.MARKER_APP1 && payload.startsWith(EXIF)

    fun isIcc(marker: Int, payload: ByteArray) = marker == JpegWalker.MARKER_APP2 && payload.startsWith(ICC_PROFILE)

    fun isAdobe(marker: Int, payload: ByteArray) = marker == JpegWalker.MARKER_APP14 && payload.startsWith(ADOBE)

    /** A JFIF header kept without its thumbnail: everything up to the thumbnail size, which becomes 0×0. */
    fun jfifWithoutThumbnail(payload: ByteArray): ByteArray =
        payload.copyOf(JFIF_LENGTH).also {
            it[JFIF_LENGTH - 2] = 0
            it[JFIF_LENGTH - 1] = 0
        }

    /** WebLibre's APP1 segment holding only [orientation], marker included. */
    fun orientationSegment(orientation: Int): ByteArray {
        val payload = EXIF + Exif.orientationTiff(orientation)
        val length = payload.size + 2
        return byteArrayOf(0xFF.toByte(), JpegWalker.MARKER_APP1.toByte(), (length shr 8).toByte(), length.toByte()) +
            payload
    }
}

/** Reports what a JPEG holds. */
internal class JpegInspector : JpegVisitor {
    private val findings = LinkedHashSet<Finding>()

    /** Every EXIF block's findings, bounded: a JPEG can repeat its EXIF segment thousands of times. */
    private val exifFindings = FindingCollector()
    private var exifBlocks = 0
    private var firstOrientation: Int? = null
    private var sawJfif = false
    private var sawMpf = false
    private var sawGainMap = false
    private var sawMotionPhoto = false
    private var trailing = 0L

    /** The first structure error inside an EXIF block. */
    var exifError: String? = null
        private set

    val orientation: Int
        get() = firstOrientation?.takeIf { it in 1..8 } ?: 1

    override fun segment(marker: Int, payload: ByteArray) {
        when (marker) {
            JpegWalker.MARKER_APP0 ->
                when {
                    JpegSegments.isJfif(marker, payload) && !sawJfif -> {
                        sawJfif = true
                        val width = payload[JpegSegments.JFIF_LENGTH - 2].toInt() and 0xFF
                        val height = payload[JpegSegments.JFIF_LENGTH - 1].toInt() and 0xFF
                        if (width > 0 && height > 0 || payload.size > JpegSegments.JFIF_LENGTH) {
                            findings += Finding.EmbeddedPreview(PreviewKind.JFIF_THUMBNAIL)
                        }
                    }
                    payload.startsWith(JpegSegments.JFXX) ->
                        findings += Finding.EmbeddedPreview(PreviewKind.JFXX_THUMBNAIL)
                    else -> findings += Finding.Present(PresenceKind.OTHER_METADATA)
                }
            JpegWalker.MARKER_APP1 ->
                when {
                    payload.startsWith(JpegSegments.EXIF) -> exif(payload)
                    payload.startsWith(JpegSegments.XMP) -> {
                        findings += Finding.Present(PresenceKind.XMP)
                        xmpHints(payload)
                    }
                    payload.startsWith(JpegSegments.EXTENDED_XMP) -> {
                        findings += Finding.Present(PresenceKind.EXTENDED_XMP)
                        xmpHints(payload)
                    }
                    else -> findings += Finding.Present(PresenceKind.OTHER_METADATA)
                }
            JpegWalker.MARKER_APP2 ->
                when {
                    payload.startsWith(JpegSegments.ICC_PROFILE) -> Unit
                    payload.startsWith(JpegSegments.MPF) -> sawMpf = true
                    else -> findings += Finding.Present(PresenceKind.OTHER_METADATA)
                }
            JpegWalker.MARKER_APP11 ->
                findings +=
                    Finding.Present(
                        if (payload.startsWith(JpegSegments.JUMBF)) {
                            PresenceKind.CONTENT_CREDENTIALS
                        } else {
                            PresenceKind.OTHER_METADATA
                        },
                    )
            JpegWalker.MARKER_APP13 -> findings += Finding.Present(PresenceKind.IPTC)
            JpegWalker.MARKER_APP14 ->
                if (!payload.startsWith(JpegSegments.ADOBE)) {
                    findings += Finding.Present(PresenceKind.OTHER_METADATA)
                }
            JpegWalker.MARKER_COM -> findings += Finding.Present(PresenceKind.COMMENT)
            in JpegWalker.MARKER_APP0..JpegWalker.MARKER_APP15 ->
                findings += Finding.Present(PresenceKind.OTHER_METADATA)
            else -> Unit
        }
    }

    override fun end(trailing: Long) {
        this.trailing = trailing
    }

    private fun exif(payload: ByteArray) {
        val tiff = payload.copyOfRange(JpegSegments.EXIF.size, payload.size)
        val block = Exif.read(tiff, effective = exifBlocks == 0, fieldRoom = exifFindings.otherFieldRoom)
        if (exifBlocks++ == 0) firstOrientation = block.orientation
        block.findings.forEach(exifFindings::add)
        if (exifError == null) exifError = block.error
    }

    private fun xmpHints(payload: ByteArray) {
        val text = String(payload, Charsets.UTF_8)
        if (text.contains("hdrgm:") || text.contains("http://ns.adobe.com/hdr-gain-map/")) sawGainMap = true
        if (text.contains("MotionPhoto") || text.contains("MicroVideo")) sawMotionPhoto = true
    }

    /** Everything found, in a stable order: EXIF first, then embedded images, then presence rows. */
    fun findings(): List<Finding> {
        val all = mutableListOf<Finding>()
        all += exifFindings.listed
        if (sawMpf && !sawGainMap) all += Finding.EmbeddedPreview(PreviewKind.MPF_IMAGES)
        all += findings.filterIsInstance<Finding.EmbeddedPreview>()
        if (sawGainMap && (sawMpf || trailing > 0)) all += Finding.Present(PresenceKind.GAIN_MAP)
        if (trailing > 0 && (!sawMpf || sawMotionPhoto)) all += Finding.Present(PresenceKind.APPENDED_DATA)
        all += findings.filter { it !is Finding.EmbeddedPreview }
        if (exifFindings.cut) all += Finding.NotListed
        // Several blocks may each have other tags: one row lists them all.
        exifFindings.other?.let(all::add)
        return all.distinct()
    }
}

/**
 * Hashes the segments a clean copy keeps verbatim, in order: tables, frame, scans with their entropy-coded data, ICC
 * profile chunks and the Adobe segment. A source and its clean copy must give the same digest.
 */
internal class JpegImageDigest : JpegVisitor {
    private val digest = MessageDigest.getInstance("SHA-256")

    override fun segment(marker: Int, payload: ByteArray) {
        if (JpegWalker.isImageData(marker) || JpegSegments.isIcc(marker, payload) ||
            JpegSegments.isAdobe(marker, payload)
        ) {
            digest.update(marker.toByte())
            digest.update((payload.size shr 8).toByte())
            digest.update(payload.size.toByte())
            digest.update(payload)
        }
    }

    override fun entropy(bytes: ByteArray, offset: Int, length: Int) {
        digest.update(bytes, offset, length)
    }

    fun value(): ByteArray = digest.digest()
}

/**
 * Writes a JPEG's clean copy as the walk goes: SOI, the JFIF header without its thumbnail, WebLibre's Orientation
 * block when [orientation] is not 1, ICC profile chunks, the Adobe segment, every table, frame and scan with its
 * entropy-coded data, and the EOI. Everything else, and everything after the EOI, is left out.
 */
internal class JpegWriter(private val out: OutputStream, private val orientation: Int) : JpegVisitor {
    private var wroteHead = false

    init {
        out.write(0xFF)
        out.write(JpegWalker.MARKER_SOI)
    }

    override fun segment(marker: Int, payload: ByteArray) {
        if (!wroteHead && JpegSegments.isJfif(marker, payload)) {
            write(marker, JpegSegments.jfifWithoutThumbnail(payload))
            writeHead()
            return
        }
        writeHead()
        val keep =
            JpegWalker.isImageData(marker) || JpegSegments.isIcc(marker, payload) ||
                JpegSegments.isAdobe(marker, payload)
        if (keep) write(marker, payload)
    }

    override fun entropy(bytes: ByteArray, offset: Int, length: Int) {
        out.write(bytes, offset, length)
    }

    override fun end(trailing: Long) {
        out.write(0xFF)
        out.write(JpegWalker.MARKER_EOI)
    }

    private fun writeHead() {
        if (wroteHead) return
        wroteHead = true
        if (orientation != 1) out.write(JpegSegments.orientationSegment(orientation))
    }

    private fun write(marker: Int, payload: ByteArray) {
        val length = payload.size + 2
        out.write(0xFF)
        out.write(marker)
        out.write(length shr 8)
        out.write(length and 0xFF)
        out.write(payload)
    }
}

/**
 * Checks a written copy by walking it again: only the segments [JpegWriter] keeps, the EXIF exactly WebLibre's block
 * for [orientation] or none at all, a JFIF header without a thumbnail, and nothing after the EOI.
 */
internal class JpegOutputCheck(private val orientation: Int) : JpegVisitor {
    private val digest = JpegImageDigest()
    private var exifBlocks = 0
    private var segments = 0
    var problem: String? = null
        private set
    var ended = false
        private set

    override fun segment(marker: Int, payload: ByteArray) {
        digest.segment(marker, payload)
        val index = segments++
        when {
            JpegWalker.isImageData(marker) -> Unit
            JpegSegments.isIcc(marker, payload) || JpegSegments.isAdobe(marker, payload) -> Unit
            JpegSegments.isJfif(marker, payload) -> {
                if (index != 0 || payload.size != JpegSegments.JFIF_LENGTH ||
                    payload[JpegSegments.JFIF_LENGTH - 2].toInt() != 0 ||
                    payload[JpegSegments.JFIF_LENGTH - 1].toInt() != 0
                ) {
                    fail("JFIF header")
                }
            }
            JpegSegments.isExif(marker, payload) -> {
                exifBlocks++
                val expected = JpegSegments.EXIF + Exif.orientationTiff(orientation.coerceIn(2, 8))
                if (orientation == 1 || !payload.contentEquals(expected)) fail("EXIF block")
            }
            else -> fail("segment left in")
        }
    }

    override fun entropy(bytes: ByteArray, offset: Int, length: Int) = digest.entropy(bytes, offset, length)

    override fun end(trailing: Long) {
        ended = true
        if (trailing != 0L) fail("data after EOI")
        if (orientation != 1 && exifBlocks != 1) fail("Orientation block missing")
    }

    fun digest(): ByteArray = digest.value()

    private fun fail(what: String) {
        if (problem == null) problem = "JPEG output: $what"
    }
}

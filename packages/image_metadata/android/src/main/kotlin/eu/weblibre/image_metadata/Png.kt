/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.image_metadata

import java.io.ByteArrayOutputStream
import java.io.OutputStream
import java.security.MessageDigest
import java.util.zip.CRC32

/** What a PNG walk reports, in file order. */
internal interface PngVisitor {
    /**
     * A chunk begins. Return true to receive its data whole in [chunk], for a chunk of at most
     * [PngWalker.MAX_WHOLE_LENGTH] bytes (a longer one is malformed); otherwise it streams through [data] and [chunk]
     * gets an empty array.
     */
    fun begin(type: String, length: Long): Boolean = false

    fun data(bytes: ByteArray, offset: Int, length: Int) = Unit

    /** A chunk whose CRC matched. [stored] is its CRC as on disk. */
    fun chunk(type: String, data: ByteArray, stored: Long) = Unit

    /**
     * An `eXIf` chunk whose CRC does not match, with [data] as [begin] asked for it. Android's media location
     * redaction leaves exactly that: it zeroes the GPS values in place and fixes no checksum. A visitor that reads a
     * source and drops its EXIF anyway opts in; any other walk, such as the check of a written copy, stays strict.
     */
    fun staleExif(data: ByteArray) {
        throw MalformedImageException("PNG: CRC")
    }

    /** IEND, then the number of bytes after it. */
    fun end(trailing: Long) = Unit
}

/**
 * Walks a PNG's chunks: the signature, every length and CRC, IHDR first and IEND last. Anything that does not fit is
 * a [MalformedImageException].
 */
internal object PngWalker {
    val SIGNATURE = byteArrayOf(0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A)

    fun walk(input: ImageInput, visitor: PngVisitor) {
        if (!input.readFully(SIGNATURE.size, "PNG signature").contentEquals(SIGNATURE)) {
            throw MalformedImageException("PNG: signature")
        }
        var first = true
        var sawImageData = false
        while (true) {
            val length = input.readU32("PNG chunk length")
            if (length > MAX_CHUNK_LENGTH) throw MalformedImageException("PNG: chunk length")
            val typeBytes = input.readFully(4, "PNG chunk type")
            if (typeBytes.any { !it.toInt().toChar().isAsciiLetter() }) throw MalformedImageException("PNG: chunk type")
            val type = String(typeBytes, Charsets.ISO_8859_1)
            if (first != (type == IHDR)) throw MalformedImageException("PNG: IHDR not first")
            first = false

            val crc = CRC32()
            crc.update(typeBytes)
            val whole = visitor.begin(type, length)
            // The length is only declared: the data may not be there. Never buffer more than a bounded amount.
            if (whole && length > MAX_WHOLE_LENGTH) throw MalformedImageException("PNG: $type chunk too large")
            val buffer = if (whole) ByteArrayOutputStream(length.toInt()) else null
            input.stream(length, "PNG chunk data") { bytes, offset, count ->
                crc.update(bytes, offset, count)
                if (buffer != null) buffer.write(bytes, offset, count) else visitor.data(bytes, offset, count)
            }
            val stored = input.readU32("PNG chunk CRC")
            val data = buffer?.toByteArray() ?: EMPTY
            when {
                stored == crc.value -> visitor.chunk(type, data, stored)
                type == EXIF -> visitor.staleExif(data)
                else -> throw MalformedImageException("PNG: CRC")
            }

            if (type == IDAT) sawImageData = true
            if (type == IEND) {
                if (length != 0L) throw MalformedImageException("PNG: IEND length")
                if (!sawImageData) throw MalformedImageException("PNG: no IDAT")
                visitor.end(input.drain())
                return
            }
        }
    }

    /** A chunk with [data], its length and CRC included. */
    fun chunk(type: String, data: ByteArray): ByteArray {
        val typeBytes = ascii(type)
        val crc = CRC32().apply {
            update(typeBytes)
            update(data)
        }.value
        return u32(data.size.toLong()) + typeBytes + data + u32(crc)
    }

    fun u32(value: Long) =
        byteArrayOf((value shr 24).toByte(), (value shr 16).toByte(), (value shr 8).toByte(), value.toByte())

    /**
     * Chunks a clean copy keeps verbatim: image data, colour and transparency, physical size, animation. HDR's
     * mastering display and content light level are `mDCV` and `cLLI` in the PNG Third Edition (libpng 1.6.45);
     * `mDCv` and `cLLi` are their names in its drafts, which some encoders wrote. Either holds brightness figures only.
     */
    val KEPT =
        setOf(
            "IHDR", "PLTE", "IDAT", "IEND", "tRNS", "gAMA", "cHRM", "sRGB", "iCCP", "sBIT", "bKGD", "pHYs", "cICP",
            "mDCV", "cLLI", "mDCv", "cLLi", "acTL", "fcTL", "fdAT",
        )

    const val IHDR = "IHDR"
    const val IDAT = "IDAT"
    const val IEND = "IEND"
    const val EXIF = "eXIf"

    /** The longest chunk a visitor can receive whole, such as an EXIF chunk read for its values. */
    const val MAX_WHOLE_LENGTH = 1024 * 1024

    private const val MAX_CHUNK_LENGTH = 0x7FFFFFFFL
    private val EMPTY = ByteArray(0)
}

/** Reports what a PNG holds. */
internal class PngInspector : PngVisitor {
    /** The chunks' findings, bounded: a PNG can hold millions of text chunks, each with its own keyword. */
    private val findings = FindingCollector()

    /** Every EXIF chunk's findings, bounded like [findings]. */
    private val exifFindings = FindingCollector()
    private var exifBlocks = 0
    private var firstOrientation: Int? = null

    /** The first structure error inside an EXIF chunk. */
    var exifError: String? = null
        private set

    val orientation: Int
        get() = firstOrientation?.takeIf { it in 1..8 } ?: 1

    /** Whether an `eXIf` chunk failed its CRC; such a file is never clean, so it never goes out as it is. */
    private var sawStaleExif = false

    /** The start of the text chunk being walked, where its keyword is; null in any other chunk. */
    private var textStart: ByteArrayOutputStream? = null

    override fun begin(type: String, length: Long): Boolean {
        // A text chunk streams, whatever its length: only the keyword is kept, and the rest only passes the CRC.
        textStart = if (type in TEXT_CHUNKS) ByteArrayOutputStream(KEYWORD_PREFIX) else null
        return type == PngWalker.EXIF
    }

    override fun data(bytes: ByteArray, offset: Int, length: Int) {
        val start = textStart ?: return
        start.write(bytes, offset, minOf(length, KEYWORD_PREFIX - start.size()))
    }

    override fun chunk(type: String, data: ByteArray, stored: Long) {
        when (type) {
            in PngWalker.KEPT -> Unit
            in TEXT_CHUNKS -> {
                val start = textStart?.toByteArray() ?: ByteArray(0)
                val keyword = String(start, 0, start.indexOf(0).takeIf { it >= 0 } ?: start.size, Charsets.ISO_8859_1)
                findings.add(
                    if (type == "iTXt" && keyword == XMP_KEYWORD) {
                        Finding.Present(PresenceKind.XMP)
                    } else {
                        Finding.PngText(keyword.displayable())
                    },
                )
            }
            "tIME" -> findings.add(Finding.Present(PresenceKind.PNG_TIME))
            "caBX" -> findings.add(Finding.Present(PresenceKind.CONTENT_CREDENTIALS))
            PngWalker.EXIF -> {
                val block = readExif(data)
                take(block)
                if (exifError == null) exifError = block.error
            }
            else -> {
                // An unknown critical chunk changes how the image is drawn: it can't be left out.
                if (type[0].isUpperCase()) throw MalformedImageException("PNG: unknown critical chunk")
                findings.add(Finding.Present(PresenceKind.OTHER_METADATA))
            }
        }
    }

    /**
     * Tolerated only as Android's redaction leaves it: the TIFF still walks, and an Orientation, if there is one, is
     * stored as the spec says, so the clean copy can keep it. Anything else is as malformed as any other bad CRC.
     */
    override fun staleExif(data: ByteArray) {
        val block = readExif(data)
        if (block.error != null || !block.orientationWellFormed) throw MalformedImageException("PNG: CRC")
        take(block)
        sawStaleExif = true
    }

    override fun end(trailing: Long) {
        if (trailing > 0) findings.add(Finding.Present(PresenceKind.APPENDED_DATA))
    }

    private fun readExif(data: ByteArray) =
        Exif.read(data, effective = exifBlocks == 0, fieldRoom = exifFindings.otherFieldRoom)

    private fun take(block: ExifBlock) {
        if (exifBlocks++ == 0) firstOrientation = block.orientation
        block.findings.forEach(exifFindings::add)
    }

    fun findings(): List<Finding> {
        val all = mutableListOf<Finding>()
        all += exifFindings.listed
        all += findings.listed
        if (exifFindings.cut || findings.cut) all += Finding.NotListed
        // Several chunks may each have other tags: one row lists them all.
        exifFindings.other?.let(all::add)
        // A stale chunk holding nothing to show (only an Orientation) still has to be rewritten with a valid CRC.
        if (sawStaleExif && all.isEmpty()) all += Finding.Present(PresenceKind.OTHER_METADATA)
        return all.distinct()
    }

    private companion object {
        val TEXT_CHUNKS = setOf("tEXt", "zTXt", "iTXt")
        const val XMP_KEYWORD = "XML:com.adobe.xmp"

        /** A keyword is 1 to 79 bytes, then a NUL. */
        const val KEYWORD_PREFIX = 80
    }
}

/** Hashes the type and data of every chunk a clean copy keeps, in order. A source and its copy must agree. */
internal class PngImageDigest : PngVisitor {
    private val digest = MessageDigest.getInstance("SHA-256")
    private var hashing = false

    override fun begin(type: String, length: Long): Boolean {
        hashing = type in PngWalker.KEPT
        if (hashing) {
            digest.update(PngWalker.u32(length))
            digest.update(ascii(type))
        }
        return false
    }

    override fun data(bytes: ByteArray, offset: Int, length: Int) {
        if (hashing) digest.update(bytes, offset, length)
    }

    /** `eXIf` is never hashed: a source whose EXIF failed its CRC has the same image data. */
    override fun staleExif(data: ByteArray) = Unit

    fun value(): ByteArray = digest.digest()
}

/**
 * Writes a PNG's clean copy as the walk goes: every [PngWalker.KEPT] chunk verbatim, WebLibre's EXIF chunk holding
 * only [orientation] before the image data when it is not 1, and nothing after IEND.
 */
internal class PngWriter(private val out: OutputStream, private val orientation: Int) : PngVisitor {
    private var keeping = false
    private var wroteExif = false

    init {
        out.write(PngWalker.SIGNATURE)
    }

    override fun begin(type: String, length: Long): Boolean {
        keeping = type in PngWalker.KEPT
        if (keeping) {
            // Before the image data, and for an animation before its control chunks too.
            if (type in IMAGE_START && !wroteExif) {
                wroteExif = true
                if (orientation != 1) out.write(PngWalker.chunk(PngWalker.EXIF, Exif.orientationTiff(orientation)))
            }
            out.write(PngWalker.u32(length))
            out.write(ascii(type))
        }
        return false
    }

    override fun data(bytes: ByteArray, offset: Int, length: Int) {
        if (keeping) out.write(bytes, offset, length)
    }

    override fun chunk(type: String, data: ByteArray, stored: Long) {
        if (keeping) out.write(PngWalker.u32(stored))
    }

    /** The source's `eXIf` is never copied (it is not in [PngWalker.KEPT]); the copy gets WebLibre's own. */
    override fun staleExif(data: ByteArray) {
        check(!keeping) { "a stale eXIf chunk must never be copied" }
    }

    private companion object {
        val IMAGE_START = setOf(PngWalker.IDAT, "acTL", "fcTL")
    }
}

/**
 * Checks a written copy by walking it again: only [PngWalker.KEPT] chunks, the EXIF chunk exactly WebLibre's for
 * [orientation] (before the first IDAT) or none at all, and nothing after IEND. The walk itself checks every CRC,
 * WebLibre's own `eXIf` included: this visitor keeps [PngVisitor.staleExif] strict.
 */
internal class PngOutputCheck(orientation: Int) : PngVisitor {
    private val digest = PngImageDigest()
    private val expectedExif = if (orientation in 2..8) Exif.orientationTiff(orientation) else null
    private var exifChunks = 0
    private var sawImageData = false
    var problem: String? = null
        private set
    var ended = false
        private set

    override fun begin(type: String, length: Long): Boolean {
        digest.begin(type, length)
        // Only an EXIF chunk of the expected size is read; any other one fails in [chunk] without being buffered.
        return type == PngWalker.EXIF && length == expectedExif?.size?.toLong()
    }

    override fun data(bytes: ByteArray, offset: Int, length: Int) = digest.data(bytes, offset, length)

    override fun chunk(type: String, data: ByteArray, stored: Long) {
        when {
            type == PngWalker.IDAT -> sawImageData = true
            type == PngWalker.EXIF -> {
                exifChunks++
                if (expectedExif == null || sawImageData || !data.contentEquals(expectedExif)) fail("EXIF chunk")
            }
            type !in PngWalker.KEPT -> fail("chunk left in")
        }
    }

    override fun end(trailing: Long) {
        ended = true
        if (trailing != 0L) fail("data after IEND")
        if (expectedExif != null && exifChunks != 1) fail("Orientation chunk missing")
    }

    fun digest(): ByteArray = digest.value()

    private fun fail(what: String) {
        if (problem == null) problem = "PNG output: $what"
    }
}

private fun Char.isAsciiLetter() = this in 'A'..'Z' || this in 'a'..'z'

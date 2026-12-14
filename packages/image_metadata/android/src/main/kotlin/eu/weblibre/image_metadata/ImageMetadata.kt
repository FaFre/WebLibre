/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.image_metadata

import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException

/**
 * Finds and removes private metadata in JPEG and PNG files. Plain functions over files: no Android API, no state,
 * safe to call from any thread. Files are only read, except the target of [clean].
 */
object ImageMetadata {
    /** Images above this size are copied as they are but not inspected. */
    const val INSPECTION_LIMIT_BYTES: Long = 200L * 1024 * 1024

    /** How many leading bytes [sniff] needs. */
    const val SNIFF_LENGTH = 128

    /** Tells a file's format from its first [length] bytes; a provider's MIME type and name are only hints. */
    fun sniff(head: ByteArray, length: Int = head.size): Sniffed {
        val size = minOf(length, head.size)
        fun at(index: Int, vararg bytes: Int) =
            size >= index + bytes.size && bytes.indices.all { (head[index + it].toInt() and 0xFF) == bytes[it] }
        fun text(index: Int, value: String) = at(index, *value.map { it.code }.toIntArray())

        return when {
            at(0, 0xFF, 0xD8, 0xFF) -> Sniffed.Supported(ImageFormat.JPEG)
            at(0, *PngWalker.SIGNATURE.map { it.toInt() and 0xFF }.toIntArray()) -> Sniffed.Supported(ImageFormat.PNG)
            text(0, "RIFF") && text(8, "WEBP") -> Sniffed.Unsupported(ImageFormat.WEBP)
            text(4, "ftyp") -> isoImageFormat(head, size)?.let(Sniffed::Unsupported) ?: Sniffed.NonImage
            at(0, 0xFF, 0x0A) || at(0, 0, 0, 0, 0x0C, 0x4A, 0x58, 0x4C, 0x20, 0x0D, 0x0A, 0x87, 0x0A) ->
                Sniffed.Unsupported(ImageFormat.JPEG_XL)
            text(0, "II*\u0000") || text(0, "MM\u0000*") || text(0, "II+\u0000") || text(0, "MM\u0000+") ->
                Sniffed.Unsupported(ImageFormat.TIFF)
            text(0, "GIF87a") || text(0, "GIF89a") -> Sniffed.Unsupported(ImageFormat.GIF)
            else -> Sniffed.NonImage
        }
    }

    /**
     * Inspects [file]: sniffs it, then walks a JPEG's segments or a PNG's chunks and their EXIF. A file whose
     * structure does not fit is [InspectionStatus.MALFORMED], with what was found before the error.
     */
    fun inspect(file: File): Inspection {
        val head =
            try {
                readHead(file)
            } catch (e: IOException) {
                return Inspection(InspectionStatus.UNREADABLE, null)
            }
        val format =
            when (val sniffed = sniff(head)) {
                Sniffed.NonImage -> return Inspection(InspectionStatus.NON_IMAGE, null)
                is Sniffed.Unsupported -> return Inspection(InspectionStatus.UNSUPPORTED, sniffed.format)
                is Sniffed.Supported -> sniffed.format
            }
        if (file.length() > INSPECTION_LIMIT_BYTES) return Inspection(InspectionStatus.TOO_LARGE, format)

        return when (format) {
            ImageFormat.JPEG -> {
                val inspector = JpegInspector()
                val error = walk(file, inspector, JpegWalker::walk) ?: inspector.exifError
                result(format, inspector.findings(), inspector.orientation, error)
            }
            ImageFormat.PNG -> {
                val inspector = PngInspector()
                val error = walk(file, inspector, PngWalker::walk) ?: inspector.exifError
                result(format, inspector.findings(), inspector.orientation, error)
            }
            else -> Inspection(InspectionStatus.UNSUPPORTED, format)
        }
    }

    /**
     * Writes a copy of [source] without its metadata to [target], then verifies the copy's bytes: only the segments
     * or chunks the copy may keep, the compressed image data identical to the source's, and no EXIF but an
     * Orientation-only block when the source is rotated. On any failure the target is deleted.
     *
     * Only a [InspectionStatus.CLEAN] or [InspectionStatus.HAS_METADATA] file can be cleaned. [source] is never
     * changed.
     */
    fun clean(source: File, target: File): CleanResult {
        val inspection = inspect(source)
        val format = inspection.format
        if (format == null ||
            (inspection.status != InspectionStatus.HAS_METADATA && inspection.status != InspectionStatus.CLEAN)
        ) {
            return CleanResult.Failed("cannot clean: ${inspection.status}")
        }
        val orientation = inspection.orientation
        val failure =
            try {
                write(format, source, target, orientation)
                verify(format, source, target, orientation)
            } catch (e: MalformedImageException) {
                e.message ?: "malformed"
            } catch (e: IOException) {
                "I/O error: ${e.javaClass.simpleName}"
            } catch (e: RuntimeException) {
                "unexpected: ${e.javaClass.simpleName}"
            }
        if (failure != null) {
            target.delete()
            return CleanResult.Failed(failure)
        }
        return CleanResult.Cleaned(orientation)
    }

    private fun write(format: ImageFormat, source: File, target: File, orientation: Int) {
        FileOutputStream(target).buffered().use { out ->
            FileInputStream(source).use { input ->
                when (format) {
                    ImageFormat.JPEG -> JpegWalker.walk(ImageInput(input), JpegWriter(out, orientation))
                    ImageFormat.PNG -> PngWalker.walk(ImageInput(input), PngWriter(out, orientation))
                    else -> throw MalformedImageException("cannot clean: format")
                }
            }
        }
    }

    /**
     * Why [copy] is not a verified clean copy of [source] for [orientation], or null when it is. Walks the copy again
     * (only segments or chunks a clean copy may keep, EXIF exactly WebLibre's Orientation block or none, nothing after
     * the end) and compares the digest of the image data it keeps with the source's.
     */
    internal fun verify(format: ImageFormat, source: File, copy: File, orientation: Int): String? =
        try {
            when (format) {
                ImageFormat.JPEG -> {
                    val sourceDigest = JpegImageDigest().also { read(source, it, JpegWalker::walk) }.value()
                    val check = JpegOutputCheck(orientation).also { read(copy, it, JpegWalker::walk) }
                    when {
                        check.problem != null -> check.problem
                        !check.ended -> "JPEG output: no EOI"
                        !sourceDigest.contentEquals(check.digest()) -> "JPEG output: image data differs"
                        else -> null
                    }
                }
                ImageFormat.PNG -> {
                    val sourceDigest = PngImageDigest().also { read(source, it, PngWalker::walk) }.value()
                    val check = PngOutputCheck(orientation).also { read(copy, it, PngWalker::walk) }
                    when {
                        check.problem != null -> check.problem
                        !check.ended -> "PNG output: no IEND"
                        !sourceDigest.contentEquals(check.digest()) -> "PNG output: image data differs"
                        else -> null
                    }
                }
                else -> "cannot verify: format"
            }
        } catch (e: MalformedImageException) {
            e.message ?: "malformed"
        }

    private fun <V> read(file: File, visitor: V, walker: (ImageInput, V) -> Unit) {
        FileInputStream(file).use { walker(ImageInput(it), visitor) }
    }

    /** Walks [file] with [visitor]; returns the structure error that stopped it, or null. */
    private fun <V> walk(file: File, visitor: V, walker: (ImageInput, V) -> Unit): String? =
        try {
            FileInputStream(file).use { walker(ImageInput(it), visitor) }
            null
        } catch (e: MalformedImageException) {
            e.message ?: "malformed"
        } catch (e: IOException) {
            // Read errors past the head: the walk cannot say what the rest holds.
            "I/O error: ${e.javaClass.simpleName}"
        } catch (e: RuntimeException) {
            // Hostile input must never be taken for a clean file, whatever it trips over.
            "unexpected: ${e.javaClass.simpleName}"
        }

    private fun result(format: ImageFormat, findings: List<Finding>, orientation: Int, error: String?): Inspection {
        val status =
            when {
                error != null -> InspectionStatus.MALFORMED
                findings.isEmpty() -> InspectionStatus.CLEAN
                else -> InspectionStatus.HAS_METADATA
            }
        return Inspection(status, format, findings, orientation)
    }

    private fun readHead(file: File): ByteArray =
        FileInputStream(file).use { stream ->
            val head = ByteArray(SNIFF_LENGTH)
            var read = 0
            while (read < head.size) {
                val count = stream.read(head, read, head.size - read)
                if (count < 0) break
                read += count
            }
            head.copyOf(read)
        }

    /** HEIF and AVIF are ISO base media files: their `ftyp` box names an image brand. Videos name none. */
    private fun isoImageFormat(head: ByteArray, size: Int): ImageFormat? {
        if (size < 12) return null
        val boxSize =
            ((head[0].toLong() and 0xFF) shl 24) or ((head[1].toLong() and 0xFF) shl 16) or
                ((head[2].toLong() and 0xFF) shl 8) or (head[3].toLong() and 0xFF)
        val end = minOf(boxSize, size.toLong()).toInt()
        val brands = mutableListOf(String(head, 8, 4, Charsets.ISO_8859_1))
        var at = 16
        while (at + 4 <= end) {
            brands += String(head, at, 4, Charsets.ISO_8859_1)
            at += 4
        }
        return when {
            brands.any { it in AVIF_BRANDS } -> ImageFormat.AVIF
            brands.any { it in HEIF_BRANDS } -> ImageFormat.HEIF
            else -> null
        }
    }

    private val AVIF_BRANDS = setOf("avif", "avis")
    private val HEIF_BRANDS =
        setOf("heic", "heix", "hevc", "hevx", "heim", "heis", "hevm", "hevs", "mif1", "msf1", "mif2", "miaf")
}

/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature.uploadreview

import eu.weblibre.image_metadata.ImageFormat

/**
 * The names a site receives when the review is on (Ask or Remove
 * automatically), whether or not a dialog showed. Off keeps AC's names.
 *
 * - A cleaned image gets a neutral name in selection order: `image.<ext>`,
 *   `image-2.<ext>`, … `<ext>` is the source's own extension when it matches
 *   the detected format, else the format's usual one.
 * - Originals and non-images keep their names; a name with no extension gets
 *   the detected format's.
 * - All files land in one folder, so a name taken earlier in the batch gets
 *   ` (2)`, ` (3)`, … before its extension.
 */
internal object UploadNames {
    class Entry(
        /** The sanitized name the provider gave. */
        val originalName: String,
        /** From the file's bytes; null for a non-image. */
        val format: ImageFormat?,
        val cleaned: Boolean,
    )

    fun of(entries: List<Entry>): List<String> {
        var cleanedSoFar = 0
        val taken = mutableSetOf<String>()
        return entries.map { entry ->
            val wanted =
                if (entry.cleaned) {
                    cleanedSoFar++
                    val base = if (cleanedSoFar == 1) "image" else "image-$cleanedSoFar"
                    "$base.${extensionFor(entry.originalName, entry.format)}"
                } else {
                    withExtension(entry.originalName, entry.format)
                }
            unique(wanted, taken).also { taken += it }
        }
    }

    private fun extensionFor(name: String, format: ImageFormat?): String {
        val own = extension(name)
        return if (own != null && format != null && own.lowercase() in extensions(format)) own else canonical(format)
    }

    private fun withExtension(name: String, format: ImageFormat?): String =
        if (extension(name) == null && format != null) "$name.${canonical(format)}" else name

    private fun unique(name: String, taken: Set<String>): String {
        if (name !in taken) return name
        val ext = extension(name)
        val stem = if (ext == null) name else name.dropLast(ext.length + 1)
        return generateSequence(2) { it + 1 }
            .map { n -> if (ext == null) "$stem ($n)" else "$stem ($n).$ext" }
            .first { it !in taken }
    }

    /** The part after the last dot, when there is a non-empty one and something before it. */
    private fun extension(name: String): String? {
        val dot = name.lastIndexOf('.')
        return if (dot > 0 && dot < name.length - 1) name.substring(dot + 1) else null
    }

    private fun extensions(format: ImageFormat): Set<String> = when (format) {
        ImageFormat.JPEG -> setOf("jpg", "jpeg", "jpe", "jfif")
        else -> setOf(canonical(format))
    }

    private fun canonical(format: ImageFormat?): String = when (format) {
        ImageFormat.JPEG -> "jpg"
        ImageFormat.PNG -> "png"
        ImageFormat.WEBP -> "webp"
        ImageFormat.HEIF -> "heic"
        ImageFormat.AVIF -> "avif"
        ImageFormat.JPEG_XL -> "jxl"
        ImageFormat.TIFF -> "tif"
        ImageFormat.GIF -> "gif"
        null -> "bin"
    }
}

/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature.uploadreview

import eu.weblibre.image_metadata.ImageFormat
import kotlin.test.assertEquals
import org.junit.Test

class UploadNamesTest {
    private fun cleaned(name: String, format: ImageFormat = ImageFormat.JPEG) = UploadNames.Entry(name, format, true)

    private fun kept(name: String, format: ImageFormat? = null) = UploadNames.Entry(name, format, false)

    @Test
    fun `cleaned images get neutral names in selection order, with their own extension when it fits`() {
        assertEquals(
            listOf("image.jpeg", "notes.txt", "image-2.png", "image-3.jpg"),
            UploadNames.of(
                listOf(
                    cleaned("IMG_2026-holiday.jpeg"),
                    kept("notes.txt"),
                    cleaned("screenshot.png", ImageFormat.PNG),
                    // A JPEG named .png gets the format's own extension.
                    cleaned("disguised.png"),
                ),
            ),
        )
    }

    @Test
    fun `originals keep their names, and an image without an extension gets its format's`() {
        assertEquals(
            listOf("IMG_1.jpg", "scan", "photo.jpg", "README"),
            UploadNames.of(
                listOf(
                    kept("IMG_1.jpg", ImageFormat.JPEG),
                    // A non-image has no detected format: unchanged.
                    kept("scan"),
                    kept("photo", ImageFormat.JPEG),
                    kept("README"),
                ),
            ),
        )
    }

    @Test
    fun `duplicates across the batch are told apart before the extension`() {
        assertEquals(
            listOf("image.jpg", "image (2).jpg", "a.pdf", "a (2).pdf", "a (3).pdf", "notes", "notes (2)"),
            UploadNames.of(
                listOf(
                    cleaned("x.jpg"),
                    kept("image.jpg", ImageFormat.JPEG),
                    kept("a.pdf"),
                    kept("a.pdf"),
                    kept("a.pdf"),
                    kept("notes"),
                    kept("notes"),
                ),
            ),
        )
    }
}

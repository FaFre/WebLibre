/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature.uploadreview

import android.content.ContentResolver
import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import mozilla.components.support.ktx.android.net.getFileName
import java.io.File
import java.io.IOException
import java.io.InputStream

/** Reads the files a picker returned. A seam for tests; [ContentResolverUploadSource] in the app. */
interface UploadSource {
    /** The sanitized name a site would receive, as AC's own copy names it. */
    fun name(uri: Uri): String

    /** The size the provider states, or null when it states none. It may be wrong. */
    fun size(uri: Uri): Long?

    /** @throws IOException when the file can't be opened. */
    fun open(uri: Uri): InputStream
}

/**
 * Through the application context's resolver: the picker's read grant belongs
 * to the app, not to the activity that launched it, and the review must not
 * hold that activity across the wait.
 */
class ContentResolverUploadSource(context: Context) : UploadSource {
    private val resolver = context.applicationContext.contentResolver

    override fun name(uri: Uri): String = uri.getFileName(resolver)

    override fun size(uri: Uri): Long? = when (uri.scheme) {
        ContentResolver.SCHEME_FILE -> uri.path?.let(::File)?.takeIf { it.isFile }?.length()
        ContentResolver.SCHEME_CONTENT ->
            runCatching {
                resolver.query(uri, arrayOf(OpenableColumns.SIZE), null, null, null)?.use { cursor ->
                    val column = cursor.getColumnIndex(OpenableColumns.SIZE)
                    if (column >= 0 && cursor.moveToFirst() && !cursor.isNull(column)) cursor.getLong(column) else null
                }
            }.getOrNull()?.takeIf { it >= 0 }
        else -> null
    }

    override fun open(uri: Uri): InputStream =
        try {
            resolver.openInputStream(uri) ?: throw IOException("no stream")
        } catch (e: SecurityException) {
            throw IOException("no access", e)
        } catch (e: IllegalArgumentException) {
            throw IOException("bad uri", e)
        }
}

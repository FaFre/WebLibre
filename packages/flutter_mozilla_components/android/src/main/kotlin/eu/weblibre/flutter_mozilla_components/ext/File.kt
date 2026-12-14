/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.ext

import android.os.StatFs
import java.io.File

/**
 * Free bytes an app may use on the filesystem this file or directory lives on,
 * or null when that can't be read (the path does not exist, for one).
 */
fun File.availableBytes(): Long? = runCatching {
    val stat = StatFs(path)
    stat.availableBlocksLong * stat.blockSizeLong
}.getOrNull()

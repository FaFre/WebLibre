/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components

import android.content.ComponentCallbacks
import android.content.Context
import android.content.res.Configuration

/** Calls [listener] with every configuration change of the process, for as long as it lives. */
internal fun Context.onEveryConfigurationChange(listener: (Configuration) -> Unit) {
    applicationContext.registerComponentCallbacks(
        object : ComponentCallbacks {
            override fun onConfigurationChanged(newConfig: Configuration) = listener(newConfig)

            @Deprecated("Deprecated in Java")
            override fun onLowMemory() = Unit
        },
    )
}

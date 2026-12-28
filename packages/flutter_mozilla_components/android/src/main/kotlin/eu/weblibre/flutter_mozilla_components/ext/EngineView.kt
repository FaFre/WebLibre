/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.ext

import android.view.ViewGroup
import androidx.core.view.children
import mozilla.components.concept.engine.EngineView
import org.mozilla.geckoview.GeckoView

/**
 * Whether the page reports one of its carets as held by a finger: a selection
 * handle, or the cursor handle of a text field.
 *
 * Gecko's own signal for "do not move the page now", sent when a caret is
 * pressed and again when it is released. It arrives over IPC, a few frames
 * after the `ACTION_DOWN` that grabbed the caret, and stays true when the
 * release never comes: Gecko ignores a cancelled touch, and a page that goes
 * away during the hold sends nothing.
 */
internal fun EngineView.isCaretHeld(): Boolean =
    (asView() as? ViewGroup)?.children
        ?.any { it is GeckoView && it.shouldPinOnScreen() } == true

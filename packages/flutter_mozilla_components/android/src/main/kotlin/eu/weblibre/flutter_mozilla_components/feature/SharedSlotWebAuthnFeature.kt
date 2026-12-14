/*
 * Copyright (c) 2024-2026 Fabian Freund.
 *
 * This file is part of WebLibre
 * (see https://weblibre.eu).
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU Affero General Public License as
 * published by the Free Software Foundation, either version 3 of the
 * License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Affero General Public License for more details.
 *
 * You should have received a copy of the GNU Affero General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>.
 */
package eu.weblibre.flutter_mozilla_components.feature

import mozilla.components.feature.webauthn.WebAuthnFeature
import mozilla.components.support.base.feature.ActivityResultHandler
import mozilla.components.support.base.feature.LifecycleAwareFeature

/**
 * A window's [WebAuthnFeature], sharing the engine's single activity delegate
 * with the other windows.
 *
 * AC's feature takes the delegate on start and clears it on stop. Android starts
 * the window coming to the front before it stops the one going away, so the
 * closing window cleared what the new one had just registered, and the page's
 * request failed until that window was stopped and started again.
 *
 * Here the delegate goes to the window started last among those still started,
 * and is cleared only when none is left.
 */
class SharedSlotWebAuthnFeature(private val feature: WebAuthnFeature) :
    LifecycleAwareFeature,
    ActivityResultHandler by feature {
    override fun start() {
        started.remove(this)
        started.add(this)
        feature.start()
    }

    override fun stop() {
        if (!started.remove(this)) return

        val remaining = started.lastOrNull()
        if (remaining != null) {
            remaining.feature.start()
        } else {
            feature.stop()
        }
    }

    private companion object {
        /** Main thread only, as feature lifecycle callbacks are. */
        val started = mutableListOf<SharedSlotWebAuthnFeature>()
    }
}

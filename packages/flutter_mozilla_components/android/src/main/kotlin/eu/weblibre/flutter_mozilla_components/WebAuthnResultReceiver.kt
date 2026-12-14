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
package eu.weblibre.flutter_mozilla_components

import android.content.Intent
import androidx.fragment.app.FragmentManager

/** A fragment that waits for the result of a WebAuthn screen. */
interface WebAuthnResultReceiver {
    /** Whether the result was the one this fragment was waiting for. */
    fun onWebAuthnResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean
}

/**
 * Hands an activity result to the fragment waiting for it, from the activity's
 * `onActivityResult`.
 *
 * AC's `WebAuthnFeature` starts the security key or passkey screen on the
 * activity, so the result never reaches a fragment's own `onActivityResult`.
 * Without this the page's request never completes.
 */
fun FragmentManager.dispatchWebAuthnResult(
    requestCode: Int,
    resultCode: Int,
    data: Intent?,
): Boolean = fragments
    .filterIsInstance<WebAuthnResultReceiver>()
    .any { it.onWebAuthnResult(requestCode, resultCode, data) }

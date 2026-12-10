/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.api

import eu.weblibre.flutter_mozilla_components.ActiveProfile
import eu.weblibre.flutter_mozilla_components.middleware.isIsolatedContextId
import eu.weblibre.flutter_mozilla_components.notifications.PendingNotificationClicks
import eu.weblibre.flutter_mozilla_components.pigeons.FlutterError
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoIsolationHoldsApi
import eu.weblibre.flutter_mozilla_components.pigeons.IsolationHold
import eu.weblibre.flutter_mozilla_components.pigeons.IsolationHoldsSnapshot
import eu.weblibre.flutter_mozilla_components.startup.AppHalfEpoch
import eu.weblibre.flutter_mozilla_components.tabs.IsolationHoldRegistry

/** Refusal codes Dart tells apart from a lost reply. */
internal const val ISOLATION_HOLDS_STALE_EPOCH = AppHalfEpoch.STALE_CODE
internal const val ISOLATION_HOLDS_NO_PROFILE = "no-profile"

/**
 * Dart's side of [IsolationHoldRegistry], for the committed profile.
 * Registered when the plugin attaches, so both routing producers can read the
 * holds before the engine starts; the registry itself needs no components.
 */
internal class GeckoIsolationHoldsApiImpl(
    private val webAppContextIds: () -> Set<String>,
    private val committedProfileId: () -> String? = { ActiveProfile.committedProfileId },
) : GeckoIsolationHoldsApi {
    /**
     * The first bind of an app half also ends the windows of the notification
     * clicks delivered with a hold ([PendingNotificationClicks.revokeHeldWindows]):
     * they are the replaced halves', as this one delivers none before it has
     * bound, and it ends their holds by what it reads now, so a window
     * recorded on one later would go with it. Both on the main thread, where
     * Gecko asks for such a window, so none is recorded between them. A bind
     * again by the same half ends nothing: the windows are its own by then.
     */
    override fun bindIsolationHolds(epoch: Long): IsolationHoldsSnapshot = refusingStale {
        val bound = IsolationHoldRegistry.bind(profileId(), epoch)
        if (bound.first) PendingNotificationClicks.revokeHeldWindows()
        bound.snapshot
    }

    override fun readIsolationHolds(): IsolationHoldsSnapshot =
        IsolationHoldRegistry.read(profileId())

    override fun holdIsolationContexts(
        epoch: Long,
        holds: List<IsolationHold>,
    ): IsolationHoldsSnapshot = refusingStale {
        IsolationHoldRegistry.hold(profileId(), epoch, holds)
    }

    override fun releaseIsolationHolds(
        epoch: Long,
        holdIds: List<String>,
    ): IsolationHoldsSnapshot = refusingStale {
        IsolationHoldRegistry.release(profileId(), epoch, holdIds)
    }

    override fun releaseIsolationHoldsWithoutTab(
        epoch: Long,
        holdIds: List<String>,
    ): IsolationHoldsSnapshot = refusingStale {
        IsolationHoldRegistry.releaseWithoutTab(profileId(), epoch, holdIds)
    }

    override fun webAppIsolationContexts(): List<String> =
        webAppContextIds().filter(::isIsolatedContextId)

    private fun profileId(): String = committedProfileId()
        ?: throw FlutterError(ISOLATION_HOLDS_NO_PROFILE, "No profile is committed yet")

    private inline fun refusingStale(
        mutation: () -> IsolationHoldsSnapshot,
    ): IsolationHoldsSnapshot = try {
        mutation()
    } catch (e: IsolationHoldRegistry.StaleEpochException) {
        throw FlutterError(ISOLATION_HOLDS_STALE_EPOCH, e.message)
    }
}

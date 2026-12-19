/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.api

import eu.weblibre.flutter_mozilla_components.GlobalComponents
import eu.weblibre.flutter_mozilla_components.PermissionStorage
import eu.weblibre.flutter_mozilla_components.pigeons.AutoplayStatus
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoSitePermissionsApi
import eu.weblibre.flutter_mozilla_components.pigeons.SitePermissionStatus
import eu.weblibre.flutter_mozilla_components.pigeons.SitePermissions as PigeonSitePermissions
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import mozilla.components.concept.engine.permission.SitePermissions as MozillaSitePermissions
import mozilla.components.concept.engine.permission.SitePermissions.Status as MozillaStatus
import mozilla.components.concept.engine.permission.SitePermissions.AutoplayStatus as MozillaAutoplayStatus
import mozilla.components.support.ktx.kotlin.getOrigin

class GeckoSitePermissionsApiImpl(
    private val storage: () -> PermissionStorage = {
        requireNotNull(GlobalComponents.components) { "Components not initialized" }.core.permissionStorage
    },
) : GeckoSitePermissionsApi {
    override suspend fun getSitePermissions(
        origin: String,
        private: Boolean
    ): PigeonSitePermissions? {
        val permissions = withContext(Dispatchers.IO) {
            storage().findSitePermissionsBy(storageKeyOf(origin), private)
        }
        // Under the name the app asked with: its repository refuses to write a
        // site's permissions under any other.
        return permissions?.toPigeonSitePermissions()?.copy(origin = origin)
    }

    override suspend fun setSitePermissions(
        permissions: PigeonSitePermissions,
        private: Boolean
    ) {
        val key = storageKeyOf(permissions.origin)
        val existingPermissions = withContext(Dispatchers.IO) {
            storage().findSitePermissionsBy(key, private)
        }

        val mozillaPermissions = permissions.toMozillaSitePermissions(existingPermissions).copy(origin = key)

        withContext(Dispatchers.IO) {
            if (existingPermissions != null) {
                storage().updateSitePermissions(mozillaPermissions, private)
            } else {
                storage().add(mozillaPermissions, private)
            }
        }
    }

    override suspend fun deleteSitePermissions(
        origin: String,
        private: Boolean
    ) {
        val permissions = withContext(Dispatchers.IO) {
            storage().findSitePermissionsBy(storageKeyOf(origin), private)
        }
        if (permissions != null) {
            withContext(Dispatchers.IO) {
                storage().deleteSitePermissions(permissions, private)
            }
        }
    }
}

/**
 * The name AC keeps a site's permissions under: its prompts save them by
 * `String.getOrigin()`, which spells out the default port (`https://site:443`),
 * and its database matches the name exactly. The app names a site by Dart's
 * `Uri.origin`, which leaves a default port out, so the sheet found no
 * remembered answer at all.
 *
 * A row an older sheet saved under the app's spelling is left where it is: no
 * prompt ever read it, so reading it now would put in force an Allow that never
 * was. Clear Data's site permissions removes it with the rest.
 */
internal fun storageKeyOf(origin: String): String = origin.getOrigin() ?: origin

// Extension function to convert Mozilla SitePermissions to Pigeon format
internal fun MozillaSitePermissions.toPigeonSitePermissions(): PigeonSitePermissions {
    return PigeonSitePermissions(
        origin = this.origin,
        camera = this.camera.toSitePermissionStatus(),
        microphone = this.microphone.toSitePermissionStatus(),
        location = this.location.toSitePermissionStatus(),
        notification = this.notification.toSitePermissionStatus(),
        persistentStorage = this.localStorage.toSitePermissionStatus(),
        crossOriginStorageAccess = this.crossOriginStorageAccess.toSitePermissionStatus(),
        mediaKeySystemAccess = this.mediaKeySystemAccess.toSitePermissionStatus(),
        localDeviceAccess = this.localDeviceAccess.toSitePermissionStatus(),
        localNetworkAccess = this.localNetworkAccess.toSitePermissionStatus(),
        autoplayAudible = this.autoplayAudible.toAutoplayStatus(),
        autoplayInaudible = this.autoplayInaudible.toAutoplayStatus(),
        savedAt = this.savedAt,
    )
}

// Extension function to convert Pigeon to Mozilla format. Every field AC keeps
// is carried over: one left out takes the constructor's default, so saving any
// other permission would reset it (a remembered local network answer did).
internal fun PigeonSitePermissions.toMozillaSitePermissions(
    existing: MozillaSitePermissions?
): MozillaSitePermissions {
    val now = System.currentTimeMillis()
    return MozillaSitePermissions(
        origin = this.origin,
        camera = this.camera?.toMozillaStatus() ?: existing?.camera ?: MozillaStatus.NO_DECISION,
        microphone = this.microphone?.toMozillaStatus() ?: existing?.microphone ?: MozillaStatus.NO_DECISION,
        location = this.location?.toMozillaStatus() ?: existing?.location ?: MozillaStatus.NO_DECISION,
        notification = this.notification?.toMozillaStatus() ?: existing?.notification ?: MozillaStatus.NO_DECISION,
        localStorage = this.persistentStorage?.toMozillaStatus() ?: existing?.localStorage ?: MozillaStatus.NO_DECISION,
        crossOriginStorageAccess = this.crossOriginStorageAccess?.toMozillaStatus() ?: existing?.crossOriginStorageAccess ?: MozillaStatus.NO_DECISION,
        mediaKeySystemAccess = this.mediaKeySystemAccess?.toMozillaStatus() ?: existing?.mediaKeySystemAccess ?: MozillaStatus.NO_DECISION,
        localDeviceAccess = this.localDeviceAccess?.toMozillaStatus() ?: existing?.localDeviceAccess ?: MozillaStatus.NO_DECISION,
        localNetworkAccess = this.localNetworkAccess?.toMozillaStatus() ?: existing?.localNetworkAccess ?: MozillaStatus.NO_DECISION,
        // Not in the app's model: Android has no Web Bluetooth, but a stored value stays.
        bluetooth = existing?.bluetooth ?: MozillaStatus.NO_DECISION,
        autoplayAudible = this.autoplayAudible?.toMozillaAutoplayStatus() ?: existing?.autoplayAudible ?: MozillaAutoplayStatus.BLOCKED,
        autoplayInaudible = this.autoplayInaudible?.toMozillaAutoplayStatus() ?: existing?.autoplayInaudible ?: MozillaAutoplayStatus.ALLOWED,
        savedAt = if (existing != null) existing.savedAt else now,
    )
}

// Helper conversion functions
private fun MozillaStatus.toSitePermissionStatus(): SitePermissionStatus {
    return when (this) {
        MozillaStatus.ALLOWED -> SitePermissionStatus.ALLOWED
        MozillaStatus.BLOCKED -> SitePermissionStatus.BLOCKED
        MozillaStatus.NO_DECISION -> SitePermissionStatus.NO_DECISION
    }
}

private fun SitePermissionStatus.toMozillaStatus(): MozillaStatus {
    return when (this) {
        SitePermissionStatus.ALLOWED -> MozillaStatus.ALLOWED
        SitePermissionStatus.BLOCKED -> MozillaStatus.BLOCKED
        SitePermissionStatus.NO_DECISION -> MozillaStatus.NO_DECISION
    }
}

private fun MozillaAutoplayStatus.toAutoplayStatus(): AutoplayStatus {
    return when (this) {
        MozillaAutoplayStatus.ALLOWED -> AutoplayStatus.ALLOWED
        MozillaAutoplayStatus.BLOCKED -> AutoplayStatus.BLOCKED
    }
}

private fun AutoplayStatus.toMozillaAutoplayStatus(): MozillaAutoplayStatus {
    return when (this) {
        AutoplayStatus.ALLOWED -> MozillaAutoplayStatus.ALLOWED
        AutoplayStatus.BLOCKED -> MozillaAutoplayStatus.BLOCKED
        AutoplayStatus.BLOCK_AUDIBLE -> MozillaAutoplayStatus.BLOCKED
        AutoplayStatus.ALLOW_ON_WIFI -> MozillaAutoplayStatus.ALLOWED
    }
}

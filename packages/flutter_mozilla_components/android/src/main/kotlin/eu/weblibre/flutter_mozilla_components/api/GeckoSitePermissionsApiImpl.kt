/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.api

import eu.weblibre.flutter_mozilla_components.GlobalComponents
import eu.weblibre.flutter_mozilla_components.PermissionStorage
import eu.weblibre.flutter_mozilla_components.feature.AUTOPLAY_AUDIBLE_RULE
import eu.weblibre.flutter_mozilla_components.feature.AUTOPLAY_INAUDIBLE_RULE
import eu.weblibre.flutter_mozilla_components.feature.ContextEntry
import eu.weblibre.flutter_mozilla_components.feature.ContextPermissions
import eu.weblibre.flutter_mozilla_components.feature.ContextTemporaryPermissions
import eu.weblibre.flutter_mozilla_components.feature.toAutoplayStatus
import eu.weblibre.flutter_mozilla_components.feature.toStatus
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
import org.mozilla.geckoview.GeckoSession.PermissionDelegate
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.ContentPermission

class GeckoSitePermissionsApiImpl internal constructor(
    private val storage: () -> PermissionStorage = { core().permissionStorage },
    private val contexts: () -> ContextPermissions = { core().contextPermissions },
    private val temporaries: () -> ContextTemporaryPermissions = { core().contextTemporaryPermissions },
) : GeckoSitePermissionsApi {
    override suspend fun getSitePermissions(
        origin: String,
        private: Boolean,
        contextId: String?,
    ): PigeonSitePermissions? {
        if (contextId != null) {
            return editableEntries(origin, contextId, private).toPigeonSitePermissions(origin)
        }
        val permissions = withContext(Dispatchers.IO) {
            storage().findSitePermissionsBy(storageKeyOf(origin), private)
        }
        // Under the name the app asked with: its repository refuses to write a
        // site's permissions under any other.
        return permissions?.toPigeonSitePermissions()?.copy(origin = origin)
    }

    override suspend fun setSitePermissions(
        permissions: PigeonSitePermissions,
        private: Boolean,
        contextId: String?,
    ) {
        if (contextId != null) {
            setContextPermissions(permissions, contextId, private)
            return
        }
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

    /**
     * The decisions the sheet may change in a context: those Gecko holds there,
     * minus answers given without "Remember" (reset on the next load, which the
     * sheet's own reload after an edit is) and storage access (kept per pair of
     * sites; GeckoView's setter rewrites it as another type, so not every entry
     * the getter returns could be changed). Camera and microphone are never stored
     * for a context.
     */
    private suspend fun editableEntries(
        origin: String,
        contextId: String,
        private: Boolean,
    ): List<ContextEntry> {
        val key = storageKeyOf(origin)
        return contexts().of(key, contextId, private).filter {
            it.type in EDITABLE_IN_CONTEXT && it.value != ContentPermission.VALUE_PROMPT &&
                !temporaries().holds(ContextTemporaryPermissions.Key(key, contextId, private, it.type))
        }
    }

    /** Changes only the decisions the context already holds; the sheet offers no others there. */
    private suspend fun setContextPermissions(
        permissions: PigeonSitePermissions,
        contextId: String,
        private: Boolean,
    ) {
        val entries = editableEntries(permissions.origin, contextId, private)
        fun change(type: Int, wanted: Int?) {
            val entry = entries.firstOrNull { it.type == type } ?: return
            if (wanted != null && wanted != entry.value) contexts().set(entry, wanted)
        }
        change(PermissionDelegate.PERMISSION_GEOLOCATION, permissions.location?.toGeckoValue())
        change(PermissionDelegate.PERMISSION_DESKTOP_NOTIFICATION, permissions.notification?.toGeckoValue())
        change(PermissionDelegate.PERMISSION_PERSISTENT_STORAGE, permissions.persistentStorage?.toGeckoValue())
        change(PermissionDelegate.PERMISSION_MEDIA_KEY_SYSTEM_ACCESS, permissions.mediaKeySystemAccess?.toGeckoValue())
        change(PermissionDelegate.PERMISSION_LOCAL_DEVICE_ACCESS, permissions.localDeviceAccess?.toGeckoValue())
        change(PermissionDelegate.PERMISSION_LOCAL_NETWORK_ACCESS, permissions.localNetworkAccess?.toGeckoValue())
        change(PermissionDelegate.PERMISSION_AUTOPLAY_AUDIBLE, permissions.autoplayAudible?.toGeckoValue())
        change(PermissionDelegate.PERMISSION_AUTOPLAY_INAUDIBLE, permissions.autoplayInaudible?.toGeckoValue())
    }
}

private val EDITABLE_IN_CONTEXT = setOf(
    PermissionDelegate.PERMISSION_GEOLOCATION,
    PermissionDelegate.PERMISSION_DESKTOP_NOTIFICATION,
    PermissionDelegate.PERMISSION_PERSISTENT_STORAGE,
    PermissionDelegate.PERMISSION_MEDIA_KEY_SYSTEM_ACCESS,
    PermissionDelegate.PERMISSION_LOCAL_DEVICE_ACCESS,
    PermissionDelegate.PERMISSION_LOCAL_NETWORK_ACCESS,
    PermissionDelegate.PERMISSION_AUTOPLAY_AUDIBLE,
    PermissionDelegate.PERMISSION_AUTOPLAY_INAUDIBLE,
)

/** Only what the context decided; nothing at all when it decided nothing. */
private fun List<ContextEntry>.toPigeonSitePermissions(origin: String): PigeonSitePermissions? {
    if (isEmpty()) return null
    fun status(type: Int) = firstOrNull { it.type == type }?.value.toStatus().toSitePermissionStatus()
        .takeIf { it != SitePermissionStatus.NO_DECISION }
    fun autoplay(type: Int) = firstOrNull { it.type == type }?.value?.toAutoplayStatus()?.toAutoplayStatus()
    return PigeonSitePermissions(
        origin = origin,
        location = status(PermissionDelegate.PERMISSION_GEOLOCATION),
        notification = status(PermissionDelegate.PERMISSION_DESKTOP_NOTIFICATION),
        persistentStorage = status(PermissionDelegate.PERMISSION_PERSISTENT_STORAGE),
        mediaKeySystemAccess = status(PermissionDelegate.PERMISSION_MEDIA_KEY_SYSTEM_ACCESS),
        localDeviceAccess = status(PermissionDelegate.PERMISSION_LOCAL_DEVICE_ACCESS),
        localNetworkAccess = status(PermissionDelegate.PERMISSION_LOCAL_NETWORK_ACCESS),
        autoplayAudible = autoplay(PermissionDelegate.PERMISSION_AUTOPLAY_AUDIBLE),
        autoplayInaudible = autoplay(PermissionDelegate.PERMISSION_AUTOPLAY_INAUDIBLE),
        autoplayAudibleDefault = AUTOPLAY_AUDIBLE_RULE.toAutoplayStatus().toAutoplayStatus(),
        autoplayInaudibleDefault = AUTOPLAY_INAUDIBLE_RULE.toAutoplayStatus().toAutoplayStatus(),
        savedAt = 0L,
    )
}

private fun SitePermissionStatus.toGeckoValue(): Int = when (this) {
    SitePermissionStatus.ALLOWED -> ContentPermission.VALUE_ALLOW
    SitePermissionStatus.BLOCKED -> ContentPermission.VALUE_DENY
    SitePermissionStatus.NO_DECISION -> ContentPermission.VALUE_PROMPT
}

private fun AutoplayStatus.toGeckoValue(): Int = when (this) {
    AutoplayStatus.ALLOWED, AutoplayStatus.ALLOW_ON_WIFI -> ContentPermission.VALUE_ALLOW
    AutoplayStatus.BLOCKED, AutoplayStatus.BLOCK_AUDIBLE -> ContentPermission.VALUE_DENY
}

private fun core() = requireNotNull(GlobalComponents.components) { "Components not initialized" }.core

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

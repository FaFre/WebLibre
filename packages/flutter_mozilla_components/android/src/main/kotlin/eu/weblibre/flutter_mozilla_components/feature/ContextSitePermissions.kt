/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature

import android.content.SharedPreferences
import androidx.core.content.edit
import androidx.paging.DataSource
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import mozilla.components.browser.engine.gecko.await
import mozilla.components.browser.state.state.SessionState
import mozilla.components.concept.engine.permission.Permission
import mozilla.components.concept.engine.permission.PermissionRequest
import mozilla.components.concept.engine.permission.SitePermissions
import mozilla.components.concept.engine.permission.SitePermissions.AutoplayStatus
import mozilla.components.concept.engine.permission.SitePermissions.Status
import mozilla.components.concept.engine.permission.SitePermissionsStorage
import mozilla.components.feature.sitepermissions.SitePermissionsRules.AutoplayAction
import mozilla.components.support.base.log.logger.Logger
import mozilla.components.support.ktx.kotlin.getOrigin
import mozilla.components.support.ktx.kotlin.stripDefaultPort
import org.mozilla.geckoview.GeckoRuntime
import org.mozilla.geckoview.GeckoSession.PermissionDelegate
import org.mozilla.geckoview.GeckoSession.PermissionDelegate.ContentPermission

/*
 * Site permissions of a session context: a container's, or an isolated tab's.
 *
 * Gecko keeps a site's decisions per session context (the permission manager
 * never strips `geckoViewSessionContextId`) and stores every answer a prompt
 * or AC gives it under the asking context, until the app ends: our engine keeps
 * only what the app stores as remembered ([ContextPermissions.remember]), so an
 * answer without "Remember" cannot outlive a crash or a force-stop. AC's own storage reads and writes
 * Gecko without a context, so it sees only the normal tabs' decisions, and
 * keeps camera and microphone in its database by site alone. A tab with a
 * context therefore gets [ContextSitePermissionsStorage]: the context's own
 * decisions from Gecko, nothing of the normal tabs', and camera and microphone
 * asked on every request ([mayRemember]).
 */

/*
 * The prompt feature's answer to autoplay a site has no decision on. In a
 * context Gecko keeps that answer like one the user gave, so the sheet API
 * returns these along with a context's decisions.
 */
internal val AUTOPLAY_AUDIBLE_RULE = AutoplayAction.BLOCKED
internal val AUTOPLAY_INAUDIBLE_RULE = AutoplayAction.BLOCKED

/** A decision Gecko holds for a site in one context. */
internal class ContextEntry(
    val type: Int,
    val value: Int,
    val thirdPartyOrigin: String?,
    internal val gecko: ContentPermission? = null,
)

/** Gecko's decisions per context; [GeckoContextPermissions] in the app. */
internal interface ContextPermissions {
    suspend fun of(origin: String, contextId: String, private: Boolean): List<ContextEntry>

    fun set(entry: ContextEntry, value: Int)

    /** Keeps an answer past the end of the app, whether or not Gecko has stored it yet. */
    fun remember(origin: String, contextId: String, private: Boolean, type: Int, value: Int)
}

internal class GeckoContextPermissions(
    private val prefs: SharedPreferences,
    private val runtime: () -> GeckoRuntime,
) : ContextPermissions {
    private val oldLocationsMutex = Mutex()

    override suspend fun of(origin: String, contextId: String, private: Boolean): List<ContextEntry> =
        withContext(Dispatchers.Main) {
            askAgainForOldLocations()
            runtime().storageController.getPermissions(origin, contextId, private).await()
        }.orEmpty().map { ContextEntry(it.permission, it.value, it.thirdPartyOrigin, it) }

    /**
     * Up to 0.50.0-alpha-7 a context asked for location every time, while Gecko
     * kept each answer for good. Read now, one given once would count as
     * remembered, and nothing tells the two apart: each asks again, once. The
     * other types were decided by what Gecko kept back then too.
     */
    private suspend fun askAgainForOldLocations() = oldLocationsMutex.withLock {
        if (prefs.getBoolean(OLD_LOCATIONS_RESET_KEY, false)) return@withLock
        val controller = runtime().storageController
        controller.allPermissions.await().orEmpty()
            .filter { it.contextId != null && it.permission == PermissionDelegate.PERMISSION_GEOLOCATION }
            .filter { it.value != ContentPermission.VALUE_PROMPT }
            .forEach { controller.setPermission(it, ContentPermission.VALUE_PROMPT) }
        prefs.edit { putBoolean(OLD_LOCATIONS_RESET_KEY, true) }
    }

    override fun set(entry: ContextEntry, value: Int) {
        runtime().storageController.setPermission(requireNotNull(entry.gecko), value)
    }

    override fun remember(origin: String, contextId: String, private: Boolean, type: Int, value: Int) {
        runtime().storageController.setPermission(origin, contextId, private, type, value)
    }
}

private const val OLD_LOCATIONS_RESET_KEY = "eu.weblibre.context_locations_before_alpha_8_reset"

/**
 * The answers given without "Remember" in a context, reset to "ask" whenever
 * AC resets its own ([TemporaryResettingSitePermissionsStorage]): on a load of
 * the shown tab and when the prompt feature stops. AC's list of temporary
 * answers is internal to its module and holds only what it saved itself, and
 * the request's own `ContentPermission` is internal to AC too, so the context
 * storage keeps these as keys. Gecko stores the answer before either list sees
 * it, which is why it has to be reset.
 *
 * An answer stays marked until a reset changed it to "ask" and read that back,
 * as Gecko's setter does not answer. One that fails or is not yet in effect
 * keeps the mark, so the answer stays excluded and the next reset tries again.
 * So does one that finds nothing to change: Gecko stores a location answer only
 * once Android's own permission prompt is done, so a missing decision, or an
 * "ask" from an earlier reset, can be older than the answer. For the same
 * reason an answer given while an earlier one was still marked stays marked
 * until it is remembered: the decision a reset finds may be the earlier one's.
 * Each answer has its own mark: one given while a reset runs is neither
 * overwritten by it nor unmarked.
 */
internal class ContextTemporaryPermissions(
    private val permissions: ContextPermissions,
    private val scope: CoroutineScope,
) {
    internal data class Key(val origin: String, val contextId: String, val private: Boolean, val type: Int)

    private val logger = Logger("ContextTemporaryPermissions")
    private val marks = mutableMapOf<Key, Mark>()

    /** One answer, told from a later one for the same key by identity. */
    private class Mark(val followsAnother: Boolean)

    @Synchronized
    fun add(key: Key) {
        marks[key] = Mark(followsAnother = key in marks)
    }

    /** Remembered now: no longer reset with the temporary ones. */
    @Synchronized
    fun forget(key: Key) {
        marks -= key
    }

    @Synchronized
    fun holds(key: Key): Boolean = key in marks

    @Synchronized
    private fun isCurrent(key: Key, mark: Mark) = marks[key] === mark

    @Synchronized
    private fun unmarkIfCurrent(key: Key, mark: Mark) {
        if (marks[key] === mark) marks -= key
    }

    /** Returns the running reset, or null when there is nothing to reset. */
    fun reset(): Job? {
        val held = synchronized(this) { marks.toMap() }
        if (held.isEmpty()) return null
        return scope.launch {
            held.entries.groupBy { Triple(it.key.origin, it.key.contextId, it.key.private) }.forEach { (site, siteMarks) ->
                val (origin, contextId, private) = site
                try {
                    val decided = permissions.of(origin, contextId, private)
                        .filter { it.value != ContentPermission.VALUE_PROMPT }
                    // No suspension between the check and the write, so an answer
                    // recorded on this thread meanwhile is seen here.
                    val changed = siteMarks.filter { (key, mark) ->
                        val entry = decided.firstOrNull { it.type == key.type }
                        if (entry == null || !isCurrent(key, mark)) return@filter false
                        permissions.set(entry, ContentPermission.VALUE_PROMPT)
                        true
                    }
                    if (changed.isEmpty()) return@forEach
                    val now = permissions.of(origin, contextId, private)
                    changed.forEach { (key, mark) ->
                        if (!mark.followsAnother &&
                            now.any { it.type == key.type && it.value == ContentPermission.VALUE_PROMPT }
                        ) {
                            unmarkIfCurrent(key, mark)
                        }
                    }
                } catch (error: Exception) {
                    logger.warn("Could not reset a context's temporary site permissions; trying again on the next reset", error)
                }
            }
        }
    }

    /**
     * Resets before Gecko is shut down: the marks end here, and whatever still
     * runs until the process goes would take an answer left in Gecko for a
     * remembered one. The prompt feature's own reset on stop comes too
     * late, it is only queued when the shutdown goes on. Bounded, so a Gecko
     * that does not answer cannot hold up the Quit.
     */
    suspend fun resetBeforeShutdown(timeoutMillis: Long = SHUTDOWN_RESET_TIMEOUT_MILLIS) {
        val reset = reset() ?: return
        if (withTimeoutOrNull(timeoutMillis) { reset.join() } == null) {
            logger.warn("Gecko did not reset the temporary site permissions before the shutdown")
        }
    }
}

private const val SHUTDOWN_RESET_TIMEOUT_MILLIS = 3_000L

/**
 * What the prompt feature gets as its storage for normal tabs: AC's, and
 * resetting a context's temporary answers along with AC's own.
 */
internal class TemporaryResettingSitePermissionsStorage(
    private val storage: SitePermissionsStorage,
    private val temporaries: ContextTemporaryPermissions,
) : SitePermissionsStorage by storage {
    override fun clearTemporaryPermissions() {
        storage.clearTemporaryPermissions()
        temporaries.reset()
    }
}

/**
 * A context's decisions for the prompt feature. The lookup returns the
 * context's own decisions from Gecko; storing makes Gecko keep the answer,
 * which it holds under the context only until the app ends otherwise.
 */
internal class ContextSitePermissionsStorage(
    private val contextId: String,
    private val private: Boolean,
    private val permissions: ContextPermissions,
    private val temporaries: ContextTemporaryPermissions,
    private val autoplayAudible: AutoplayStatus,
    private val autoplayInaudible: AutoplayStatus,
) : SitePermissionsStorage {
    override suspend fun findSitePermissionsBy(
        origin: String,
        includeTemporary: Boolean,
        private: Boolean,
    ): SitePermissions? {
        val decided = permissions.of(origin, contextId, private).filter {
            it.value != ContentPermission.VALUE_PROMPT &&
                (includeTemporary || !temporaries.holds(ContextTemporaryPermissions.Key(origin, contextId, private, it.type)))
        }
        // Nothing decided: the feature's rules apply, as for a site AC has no row for.
        if (decided.isEmpty()) return null
        fun status(type: Int) = decided.firstOrNull { it.type == type }?.value.toStatus()
        fun autoplay(type: Int, default: AutoplayStatus) =
            decided.firstOrNull { it.type == type }?.value?.toAutoplayStatus() ?: default
        return SitePermissions(
            origin = origin,
            location = status(PermissionDelegate.PERMISSION_GEOLOCATION),
            notification = status(PermissionDelegate.PERMISSION_DESKTOP_NOTIFICATION),
            localStorage = status(PermissionDelegate.PERMISSION_PERSISTENT_STORAGE),
            // As AC reads it: Gecko reports the decision for every frame of the page.
            crossOriginStorageAccess = decided.firstOrNull {
                it.type == PermissionDelegate.PERMISSION_STORAGE_ACCESS && it.thirdPartyOrigin == origin.stripDefaultPort()
            }?.value.toStatus(),
            mediaKeySystemAccess = status(PermissionDelegate.PERMISSION_MEDIA_KEY_SYSTEM_ACCESS),
            localDeviceAccess = status(PermissionDelegate.PERMISSION_LOCAL_DEVICE_ACCESS),
            localNetworkAccess = status(PermissionDelegate.PERMISSION_LOCAL_NETWORK_ACCESS),
            // The SitePermissions defaults would allow inaudible autoplay: a
            // site that decided something else still goes by the rules here.
            autoplayAudible = autoplay(PermissionDelegate.PERMISSION_AUTOPLAY_AUDIBLE, autoplayAudible),
            autoplayInaudible = autoplay(PermissionDelegate.PERMISSION_AUTOPLAY_INAUDIBLE, autoplayInaudible),
            savedAt = 0L,
        )
    }

    override suspend fun save(sitePermissions: SitePermissions, request: PermissionRequest?, private: Boolean) {
        remember(sitePermissions, private)
    }

    /** Reached when the context already decided something for the site; the answer is among [sitePermissions]. */
    override suspend fun update(sitePermissions: SitePermissions, private: Boolean) {
        remember(sitePermissions, private)
    }

    private fun remember(decided: SitePermissions, private: Boolean) {
        decisions(decided).forEach { (type, value) ->
            temporaries.forget(ContextTemporaryPermissions.Key(decided.origin, contextId, private, type))
            permissions.remember(decided.origin, contextId, private, type, value)
        }
    }

    override fun saveTemporary(request: PermissionRequest?) {
        keyOf(request)?.let(temporaries::add)
    }

    override fun clearTemporaryPermissions() {
        temporaries.reset()
    }

    // Not used by the prompt feature, the only user of this storage.
    override suspend fun remove(sitePermissions: SitePermissions, private: Boolean) = Unit

    override suspend fun removeAll() = Unit

    override suspend fun all(): List<SitePermissions> = emptyList()

    override suspend fun getSitePermissionsPaged(): DataSource.Factory<Int, SitePermissions> =
        throw UnsupportedOperationException("A context's site permissions are not listed")

    private fun keyOf(request: PermissionRequest?): ContextTemporaryPermissions.Key? {
        val origin = request?.uri?.getOrigin() ?: return null
        val type = request.permissions.firstOrNull()?.temporaryType() ?: return null
        return ContextTemporaryPermissions.Key(origin, contextId, private, type)
    }
}

/** Camera and microphone are not stored for a context: Gecko keeps no decision on them, so each request asks. */
internal fun mayRemember(tab: SessionState, request: PermissionRequest): Boolean =
    tab.contextId == null || request.permissions.none { it.isMedia() }

private fun Permission.isMedia() =
    this is Permission.ContentVideoCamera || this is Permission.ContentVideoCapture ||
        this is Permission.ContentAudioMicrophone || this is Permission.ContentAudioCapture

/**
 * The type a temporary answer is kept under. Storage access has none: Gecko
 * keeps it per pair of sites, which a key does not name, and AC saves it
 * temporarily only when its prompt is dismissed, which Gecko does not store.
 */
private fun Permission.temporaryType(): Int? = when (this) {
    is Permission.ContentGeoLocation -> PermissionDelegate.PERMISSION_GEOLOCATION
    is Permission.ContentNotification -> PermissionDelegate.PERMISSION_DESKTOP_NOTIFICATION
    is Permission.ContentPersistentStorage -> PermissionDelegate.PERMISSION_PERSISTENT_STORAGE
    is Permission.ContentMediaKeySystemAccess -> PermissionDelegate.PERMISSION_MEDIA_KEY_SYSTEM_ACCESS
    is Permission.ContentAutoPlayAudible -> PermissionDelegate.PERMISSION_AUTOPLAY_AUDIBLE
    is Permission.ContentAutoPlayInaudible -> PermissionDelegate.PERMISSION_AUTOPLAY_INAUDIBLE
    is Permission.ContentLocalDeviceAccess -> PermissionDelegate.PERMISSION_LOCAL_DEVICE_ACCESS
    is Permission.ContentLocalNetworkAccess -> PermissionDelegate.PERMISSION_LOCAL_NETWORK_ACCESS
    else -> null
}

/** What a prompt can have decided, as Gecko's value per type. */
private fun decisions(permissions: SitePermissions): List<Pair<Int, Int>> = listOf(
    PermissionDelegate.PERMISSION_GEOLOCATION to permissions.location,
    PermissionDelegate.PERMISSION_DESKTOP_NOTIFICATION to permissions.notification,
    PermissionDelegate.PERMISSION_PERSISTENT_STORAGE to permissions.localStorage,
    PermissionDelegate.PERMISSION_MEDIA_KEY_SYSTEM_ACCESS to permissions.mediaKeySystemAccess,
    PermissionDelegate.PERMISSION_LOCAL_DEVICE_ACCESS to permissions.localDeviceAccess,
    PermissionDelegate.PERMISSION_LOCAL_NETWORK_ACCESS to permissions.localNetworkAccess,
).mapNotNull { (type, status) ->
    when (status) {
        Status.ALLOWED -> type to ContentPermission.VALUE_ALLOW
        Status.BLOCKED -> type to ContentPermission.VALUE_DENY
        Status.NO_DECISION -> null
    }
}

internal fun Int?.toStatus(): Status = when (this) {
    ContentPermission.VALUE_ALLOW -> Status.ALLOWED
    ContentPermission.VALUE_DENY -> Status.BLOCKED
    else -> Status.NO_DECISION
}

internal fun Int.toAutoplayStatus(): AutoplayStatus? = when (this) {
    ContentPermission.VALUE_ALLOW -> AutoplayStatus.ALLOWED
    ContentPermission.VALUE_DENY -> AutoplayStatus.BLOCKED
    else -> null
}

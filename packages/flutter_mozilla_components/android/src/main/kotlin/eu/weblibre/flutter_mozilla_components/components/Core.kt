/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.components

import eu.weblibre.flutter_mozilla_components.UploadMetadataPreference
import android.content.Context
import android.content.pm.ApplicationInfo
import android.content.SharedPreferences
import androidx.core.content.ContextCompat
import androidx.preference.PreferenceManager
import eu.weblibre.flutter_mozilla_components.DownloadLocationPreference
import eu.weblibre.flutter_mozilla_components.ColorSchemePreference
import eu.weblibre.flutter_mozilla_components.Components
import eu.weblibre.flutter_mozilla_components.interceptor.AppRequestInterceptor
import eu.weblibre.flutter_mozilla_components.addons.ProfileAddonUpdater
import eu.weblibre.flutter_mozilla_components.services.DownloadService
import eu.weblibre.flutter_mozilla_components.EngineProvider
import eu.weblibre.flutter_mozilla_components.EngineProvider.getOrCreateRuntime
import eu.weblibre.flutter_mozilla_components.GlobalComponents
import eu.weblibre.flutter_mozilla_components.history.FallbackHistoryDelegate
import eu.weblibre.flutter_mozilla_components.middleware.HistoryDelegateBindingMiddleware
import eu.weblibre.flutter_mozilla_components.PermissionStorage
import eu.weblibre.flutter_mozilla_components.services.MediaSessionService
import eu.weblibre.flutter_mozilla_components.notifications.ProfileWebNotifications
import eu.weblibre.flutter_mozilla_components.notifications.WebLibreServiceWorkerDelegate
import eu.weblibre.flutter_mozilla_components.R
import eu.weblibre.flutter_mozilla_components.ext.getPreferenceKey
import eu.weblibre.flutter_mozilla_components.applinks.PendingAppLinkStores
import eu.weblibre.flutter_mozilla_components.middleware.AppLinkNavigationMiddleware
import eu.weblibre.flutter_mozilla_components.middleware.ContainerMediaArtworkMiddleware
import eu.weblibre.flutter_mozilla_components.middleware.CrashRecoveryMiddleware
import eu.weblibre.flutter_mozilla_components.middleware.FlutterEventMiddleware
import eu.weblibre.flutter_mozilla_components.middleware.HistoryMetadataMiddleware
import eu.weblibre.flutter_mozilla_components.middleware.PresentedPanePriorityMiddleware
import eu.weblibre.flutter_mozilla_components.middleware.OrderedRecentlyClosedStorage
import eu.weblibre.flutter_mozilla_components.middleware.RecentlyClosedFilterMiddleware
import eu.weblibre.flutter_mozilla_components.middleware.HistoryMetadataService
import eu.weblibre.flutter_mozilla_components.middleware.SandboxCaptureMiddleware
import eu.weblibre.flutter_mozilla_components.middleware.SaveToPDFMiddleware
import eu.weblibre.flutter_mozilla_components.middleware.SplitSurvivorMiddleware
import eu.weblibre.flutter_mozilla_components.middleware.TabCloseGuardMiddleware
import eu.weblibre.flutter_mozilla_components.middleware.TabUploadsMiddleware
import eu.weblibre.flutter_mozilla_components.feature.uploadreview.UploadReviewCoordinator
import eu.weblibre.flutter_mozilla_components.feature.ContextPermissions
import eu.weblibre.flutter_mozilla_components.feature.ContextSitePermissionsStorage
import eu.weblibre.flutter_mozilla_components.feature.ContextTemporaryPermissions
import eu.weblibre.flutter_mozilla_components.feature.GeckoContextPermissions
import eu.weblibre.flutter_mozilla_components.feature.TemporaryResettingSitePermissionsStorage
import eu.weblibre.flutter_mozilla_components.middleware.WebExtensionActiveTabMiddleware
import eu.weblibre.flutter_mozilla_components.ext.EventSequence
import eu.weblibre.flutter_mozilla_components.lifecycle.ContainerFreeze
import eu.weblibre.flutter_mozilla_components.lifecycle.ContainerFreezeScheduler
import eu.weblibre.flutter_mozilla_components.lifecycle.ContextFreezeEvents
import eu.weblibre.flutter_mozilla_components.lifecycle.DownloadAttributionMiddleware
import eu.weblibre.flutter_mozilla_components.lifecycle.FreezePigeonMappers
import eu.weblibre.flutter_mozilla_components.lifecycle.GeckoSessionContextEngine
import eu.weblibre.flutter_mozilla_components.lifecycle.PageOutputTracker
import eu.weblibre.flutter_mozilla_components.lifecycle.PresentationMemory
import eu.weblibre.flutter_mozilla_components.lifecycle.SleepBlockerProbe
import eu.weblibre.flutter_mozilla_components.lifecycle.TabLifecycle
import eu.weblibre.flutter_mozilla_components.lifecycle.TabLifecycleGuardMiddleware
import eu.weblibre.flutter_mozilla_components.lifecycle.TabLifecycleRegistry
import eu.weblibre.flutter_mozilla_components.lifecycle.TabSleepScheduler
import eu.weblibre.flutter_mozilla_components.pigeons.BrowserExtensionEvents
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoStateEvents
import eu.weblibre.flutter_mozilla_components.push.WebNotificationDrainCoordinator
import eu.weblibre.flutter_mozilla_components.settings.applySettings
import kotlinx.coroutines.FlowPreview
import mozilla.components.browser.engine.gecko.await
import mozilla.components.browser.engine.gecko.permission.GeckoSitePermissionsStorage
import mozilla.components.browser.engine.gecko.util.EngineDownloadDelegate
import eu.weblibre.flutter_mozilla_components.feature.pageicons.PageIconFeature
import mozilla.components.browser.session.storage.RecoverableBrowserState
import mozilla.components.browser.session.storage.SessionStorage
import mozilla.components.browser.state.engine.EngineMiddleware
import mozilla.components.browser.state.engine.middleware.SessionPrioritizationMiddleware
import mozilla.components.browser.state.engine.middleware.TranslationsMiddleware
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.state.SessionState
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.browser.storage.sync.PlacesBookmarksStorage
import mozilla.components.browser.storage.sync.PlacesHistoryStorage
import mozilla.components.browser.storage.sync.RemoteTabsStorage
import mozilla.components.browser.thumbnails.ThumbnailsMiddleware
import mozilla.components.browser.thumbnails.storage.ThumbnailStorage
import mozilla.components.concept.engine.DefaultSettings
import mozilla.components.concept.engine.Engine
import mozilla.components.concept.engine.EngineSession
import mozilla.components.concept.engine.EngineSession.TrackingProtectionPolicy
import mozilla.components.concept.fetch.Client
import mozilla.components.feature.addons.AddonManager
import mozilla.components.feature.addons.amo.AMOAddonsProvider
import mozilla.components.feature.addons.migration.DefaultSupportedAddonsChecker
import mozilla.components.feature.addons.update.DefaultAddonUpdater
import mozilla.components.feature.customtabs.store.CustomTabsServiceStore
import mozilla.components.feature.pwa.ManifestStorage
import mozilla.components.feature.downloads.DownloadMiddleware
import mozilla.components.feature.downloads.DownloadStorage
import mozilla.components.feature.media.MediaSessionFeature
import mozilla.components.feature.media.middleware.LastMediaAccessMiddleware
import mozilla.components.feature.media.middleware.RecordingDevicesMiddleware
import mozilla.components.feature.prompts.PromptMiddleware
import mozilla.components.feature.prompts.file.FileUploadsDirCleaner
import mozilla.components.feature.readerview.ReaderViewMiddleware
import mozilla.components.feature.recentlyclosed.RecentlyClosedMiddleware
import mozilla.components.feature.recentlyclosed.RecentlyClosedTabsStorage
import mozilla.components.concept.engine.history.HistoryTrackingDelegate
import mozilla.components.feature.session.HistoryDelegate
import mozilla.components.feature.session.middleware.LastAccessMiddleware
import mozilla.components.feature.session.middleware.undo.UndoMiddleware
import mozilla.components.feature.sitepermissions.OnDiskSitePermissionsStorage
import mozilla.components.feature.sitepermissions.SitePermissionsRules
import mozilla.components.concept.engine.permission.SitePermissionsStorage
import mozilla.components.concept.base.crash.Breadcrumb
import mozilla.components.concept.base.crash.CrashReporting
import mozilla.components.support.base.worker.Frequency
import org.mozilla.geckoview.GeckoRuntime
import org.mozilla.geckoview.GeckoSession.PermissionDelegate
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.withContext
import mozilla.components.support.utils.DefaultDownloadFileUtils
import java.util.concurrent.TimeUnit

private const val AMO_COLLECTION_MAX_CACHE_AGE = 24 * 60L

/** As in Fenix. */
private const val RECENTLY_CLOSED_MAX = 10

class Core(
    private val context: Context,
    private val components: Components,
    private val flutterEvents: GeckoStateEvents,
    private val extensionEvents: BrowserExtensionEvents,
    /**
     * The store of the components in use now, where Dart sets the
     * browser-wide desktop default; null before there are any. See
     * [engineSettings].
     */
    private val activeStore: () -> BrowserStore? = { GlobalComponents.components?.existingCore?.store },
) {
    /**
     * The scope AC's session saving and upload cleanup run in. Never cancelled:
     * these components live until the process exits. AC used `GlobalScope` for
     * the same work before 157. The autosave runs in a child scope that
     * [retireSessionSaving] cancels after a last save.
     */
    val applicationScope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    private val noOpCrashReporter = object : CrashReporting {
        override fun submitCaughtException(throwable: Throwable): Job = Job()

        override fun recordCrashBreadcrumb(breadcrumb: Breadcrumb) = Unit
    }

    val prefs by lazy {
        PreferenceManager.getDefaultSharedPreferences(context)
    }

    // Typed: the service worker delegate in [store] reads it, and inferring its
    // type from the initializer there is a cycle.
    val engineSettings: DefaultSettings by lazy {
        DefaultSettings(
            requestInterceptor = requestInterceptor,
            // Engine-wide fallback only. Every session in the store is given its
            // own TabScopedHistoryDelegate by HistoryDelegateBindingMiddleware,
            // which is what enforces exclude-from-history and tags visits with
            // their container. The fallback covers sessions that have no binding
            // (yet) and, unable to identify them, refuses to record while any
            // exclusion is active — see FallbackHistoryDelegate.
            historyTrackingDelegate = FallbackHistoryDelegate(historyStorageDelegate),
            testingModeEnabled = false,
            remoteDebuggingEnabled = false,
            automaticFontSizeAdjustment = true,
            fontInflationEnabled = true,
            suspendMediaWhenInactive = false,
            // Read when a page opens a window, which starts on it (AC's
            // `onNewSession`). From the store in use now rather than this
            // Core's: a Custom Tab handed over to a new set keeps its session,
            // and with it these settings, while this store no longer hears the
            // default change (handOverCustomTabs).
            getDesktopMode = {
                (activeStore() ?: store).state.desktopMode
            },
            enterpriseRootsEnabled = false,
            emailTrackerBlockingPrivateBrowsing = true,
//            clearColor = ContextCompat.getColor(
//                context,
//                R.color.fx_mobile_layer_color_1,
//            ),

            trackingProtectionPolicy = createTrackingProtectionPolicy(TrackingProtectionPolicy.strict()),
            //FP Protection is handled by trackingPolicy
            //fingerprintingProtection
            //fingerprintingProtectionPrivateBrowsing
            httpsOnlyMode = Engine.HttpsOnlyMode.ENABLED,
            globalPrivacyControlEnabled = true,
            // Resolve the last persisted choice so cold-started Custom Tab / PWA
            // sessions report the correct `prefers-color-scheme` before Flutter
            // (the source of truth) runs. Defaults to System. See issue #436.
            preferredColorScheme = ColorSchemePreference.read(prefs),
            downloadDelegate = EngineDownloadDelegate(
                context = context,
                downloadLocation = {
                    DownloadLocationPreference.read(context)
                },
            ),
            useContentBlockingDatabase =
                GlobalComponents.startupSettings?.useContentBlockingDatabase ?: true
        ).apply {
            // The user's settings over the defaults above, from the engine's first
            // request on: it is created before Dart sends them, and on a start
            // without Flutter nobody sends them at all.
            GlobalComponents.startupSettings?.let { applySettings(it) }
        }
    }

    val runtime: GeckoRuntime by lazy {
        getOrCreateRuntime(context)
    }

    val engine: Engine by lazy {
        EngineProvider.createEngine(context, engineSettings, extensionEvents, flutterEvents)
    }

    /**
     * The [Client] implementation (`concept-fetch`) used for HTTP requests.
     */
    val client: Client by lazy {
        EngineProvider.createClient(context)
    }

    val thumbnailStorage by lazy { ThumbnailStorage(context) }

    /** Icons for shortcuts, drawn without a request: one made through this names no tab. */
    val icons by lazy { appBrowserIcons(context, client) }

    /**
     * A storage component for site permissions.
     */
    val geckoSitePermissionsStorage by lazy {
        val geckoRuntime = EngineProvider.getOrCreateRuntime(context)
        GeckoSitePermissionsStorage(
            geckoRuntime,
            OnDiskSitePermissionsStorage(context, coroutineScope = applicationScope),
        )
    }

    /** A session context's site permissions, which Gecko keeps per context (see ContextSitePermissions.kt). */
    internal val contextPermissions: ContextPermissions by lazy {
        // The runtime in use, not asked for anew: once a restart is on its way,
        // EngineProvider hands out none, and the last reset comes after that.
        GeckoContextPermissions(PreferenceManager.getDefaultSharedPreferences(context)) { runtime }
    }

    internal val contextTemporaryPermissions by lazy { ContextTemporaryPermissions(contextPermissions, applicationScope) }

    private val promptSitePermissionsStorage by lazy {
        TemporaryResettingSitePermissionsStorage(geckoSitePermissionsStorage, contextTemporaryPermissions)
    }

    /** The prompt feature's storage. */
    fun promptSitePermissionsStorage(): SitePermissionsStorage = promptSitePermissionsStorage

    /**
     * The storage for [tab]'s site permission requests: a container's or an
     * isolated tab's own decisions, AC's for a normal tab.
     */
    fun promptSitePermissionsStorageFor(tab: SessionState, rules: SitePermissionsRules): SitePermissionsStorage =
        tab.contextId?.let { contextId ->
            ContextSitePermissionsStorage(
                contextId = contextId,
                private = tab.content.private,
                permissions = contextPermissions,
                temporaries = contextTemporaryPermissions,
                autoplayAudible = rules.autoplayAudible.toAutoplayStatus(),
                autoplayInaudible = rules.autoplayInaudible.toAutoplayStatus(),
            )
        } ?: promptSitePermissionsStorage

    // Addons
    val addonManager: AddonManager by lazy {
        AddonManager(store, engine, addonsProvider, addonUpdater)
    }

    val addonUpdater by lazy {
        val frequency = Frequency(12, TimeUnit.HOURS)
        ProfileAddonUpdater(
            profileContext = components.profileApplicationContext,
            updater = DefaultAddonUpdater(
                // The application context, the only one AC's update worker
                // has, so every opener of the update-attempts database goes
                // through the app's routing to this profile. See
                // ActiveProfile.PROFILE_DATABASE_NAMES.
                components.profileApplicationContext.rootApplicationContext,
                frequency,
                store,
            ),
            updateAddon = { addonId, onFinish -> addonManager.updateAddon(addonId, onFinish) },
            notificationsDelegate = components.notificationsDelegate,
            frequency = frequency,
        )
    }

    val addonsProvider by lazy {
        if (components.addonCollection != null)
            AMOAddonsProvider(
                context,
                client,
                serverURL = components.addonCollection.serverURL,
                collectionUser = components.addonCollection.collectionUser,
                collectionName = components.addonCollection.collectionName,
                maxCacheAgeInMinutes = AMO_COLLECTION_MAX_CACHE_AGE
            ) else
            AMOAddonsProvider(
                context,
                client,
                maxCacheAgeInMinutes = AMO_COLLECTION_MAX_CACHE_AGE
            )
    }

    val supportedAddonsChecker by lazy {
        DefaultSupportedAddonsChecker(
            context,
            Frequency(12, TimeUnit.HOURS)
        )
    }

    /**
     * Only because PromptFeature needs one to list chosen files in. Nothing asks
     * it to delete them: one list for every tab is how a host change in one tab
     * deleted another tab's pending upload. TabUploadsMiddleware deletes per tab
     * instead. One for each feature, since its list only grows: it goes with the
     * feature.
     */
    fun newFileUploadsDirCleaner() = FileUploadsDirCleaner(scope = applicationScope) {
        components.profileApplicationContext.rootApplicationContext.cacheDir
    }

    val historyMetadataService by lazy {
        HistoryMetadataService(storage = historyStorage)
    }

    // Wraps the WebNotificationFeature delegate so headless push deliveries can
    // wait for the service worker to actually post its notification before the
    // process loses foreground priority. Installed when [store] is created.
    val webNotificationDrainCoordinator = WebNotificationDrainCoordinator()

    // Held rather than constructed inline in the middleware list below so
    // `GlobalComponents.tearDown` can cancel its in-flight thumbnail/icon
    // encodes; see [FlutterEventMiddleware.close].
    val flutterEventMiddleware = FlutterEventMiddleware(flutterEvents)

    /** Closed tabs with their engine state, so a reopened tab keeps its back history. */
    val recentlyClosedTabsStorage = lazy {
        RecentlyClosedTabsStorage(context, engine, noOpCrashReporter)
    }

    /**
     * [recentlyClosedTabsStorage] as the middleware writes it, in order, so
     * clearing the list can wait for the saves before it.
     */
    val orderedRecentlyClosedStorage = OrderedRecentlyClosedStorage(recentlyClosedTabsStorage)

    /** Held so tabs WebLibre removes itself can be kept off the list. */
    val recentlyClosedFilterMiddleware = RecentlyClosedFilterMiddleware()

    /** Running PDF saves and prints, which keep a tab from being put to sleep. */
    val pageOutputTracker = PageOutputTracker()

    /** Created with [store], and started there; see [tabLifecycle]. */
    @Volatile
    private var tabLifecycleInstance: TabLifecycle? = null

    /** Automatic tab sleep (5.9), created and started with [store]. */
    @Volatile
    private var tabSleepSchedulerInstance: TabSleepScheduler? = null

    /** Container freeze (5.3–5.6), created with [store]; see [containerFreeze]. */
    @Volatile
    private var containerFreezeInstance: ContainerFreeze? = null

    /** Automatic container freeze's due detection (C2), created and started with [store]. */
    @Volatile
    private var containerFreezeSchedulerInstance: ContainerFreezeScheduler? = null

    /**
     * Container freeze for this `Core`; the records are process-wide. Made
     * when [store] is, like [tabLifecycle].
     */
    val containerFreeze: ContainerFreeze
        get() {
            store
            return checkNotNull(containerFreezeInstance)
        }

    /**
     * Tab sleep for this `Core`; the holds themselves are process-wide. Made
     * when [store] is, so reading it creates the store, never the other way
     * round, and nothing forces the engine earlier than the store would.
     */
    val tabLifecycle: TabLifecycle
        get() {
            store
            return checkNotNull(tabLifecycleInstance)
        }

    /**
     * Stops this `Core`'s lifecycle work for good (3.5). Called on the outgoing
     * components by both `GlobalComponents.tearDown` and `setUp`, which replaces
     * components without tearing them down. Creates nothing.
     */
    fun retireLifecycle() {
        // A review belongs to this store's tabs; the next store has its own.
        if (uploadReviewsLazy.isInitialized()) uploadReviews.retire()
        tabSleepSchedulerInstance?.retire()
        containerFreezeSchedulerInstance?.retire()
        // Before the tab lifecycle: a freeze writes `failed` while its teardown
        // stops, and keeps the restriction (3.5).
        containerFreezeInstance?.retire()
        tabLifecycleInstance?.retire()
    }

    private val uploadReviewsLazy = lazy {
        UploadReviewCoordinator(
            components.profileApplicationContext.rootApplicationContext,
            // Where TabUploadsMiddleware keeps each tab's chosen files.
            cacheDir = { components.profileApplicationContext.rootApplicationContext.cacheDir },
        )
    }

    /** Reviews of chosen images before a page receives them, one per tab of [store]. */
    val uploadReviews: UploadReviewCoordinator by uploadReviewsLazy

    @OptIn(FlowPreview::class)
    val store by lazy {
        BrowserStore(
            middleware = listOf(
                // First: no other middleware may see the removal of a locked tab,
                // so the undo and recently closed middleware, and WebLibre's own
                // removal reactions, only ever see what actually happens.
                TabCloseGuardMiddleware(
                    beforeNonRecoverableRemoval = recentlyClosedFilterMiddleware::discard,
                ),
                // Keeps tabs held asleep without a session (B1). Only drops and
                // records, so it can sit ahead of everything that reacts to a
                // session being created.
                TabLifecycleGuardMiddleware(
                    assertInvariants =
                        (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0,
                ),
                // Records each download's context before DownloadMiddleware
                // starts it, for the download gate (5.11). Only records.
                DownloadAttributionMiddleware(),
                // Must run before any engine middleware so we can rewrite
                // sandbox new-tab URLs before Gecko issues a request.
                SandboxCaptureMiddleware,
                // WebLibre-owned app-link pending-request invalidation + suppression clearing.
                AppLinkNavigationMiddleware(
                    PendingAppLinkStores.forProfile(
                        components.profileApplicationContext.relativePath,
                    ),
                ),
                HistoryMetadataMiddleware(historyMetadataService),
                // Must run before the engine middleware: it swaps each session's
                // history delegate for a tab-scoped one before that session is
                // linked and starts loading.
                HistoryDelegateBindingMiddleware(historyStorageDelegate),
                // Android Components deliberately parks a crashed tab until the
                // app asks for it back; nothing else here ever would.
                CrashRecoveryMiddleware(),
                // Keeps the other page of a split pair on screen when the
                // selected one is closed by something other than Dart.
                SplitSurvivorMiddleware(),
                flutterEventMiddleware,
                DownloadMiddleware(
                    applicationContext = context,
                    downloadServiceClass = DownloadService::class.java,
                    deleteFileFromStorage = { false },
                    downloadFileUtils = DefaultDownloadFileUtils(
                        context = context,
                        downloadLocation = {
                            DownloadLocationPreference.read(context)
                        },
                    ),
                ),
                ThumbnailsMiddleware(thumbnailStorage),
                ReaderViewMiddleware(),
                // Before the recently closed middleware, whose additions it filters.
                recentlyClosedFilterMiddleware,
                RecentlyClosedMiddleware(
                    lazyOf(orderedRecentlyClosedStorage),
                    RECENTLY_CLOSED_MAX,
                    orderedRecentlyClosedStorage.scope,
                ),
                UndoMiddleware(),
                LastAccessMiddleware(),
                // Before AC's prioritization, which lowers a split page that
                // is still on screen; see the middleware.
                PresentedPanePriorityMiddleware(),
                SessionPrioritizationMiddleware(),
                RecordingDevicesMiddleware(context, components.notificationsDelegate, applicationScope),
                PromptMiddleware(applicationScope),
                SaveToPDFMiddleware(pageOutputTracker),
                // Uploads are copied into the activity's cache, never a profile's.
                TabUploadsMiddleware(
                    cacheDir = { components.profileApplicationContext.rootApplicationContext.cacheDir },
                    reviews = uploadReviews,
                    // The user's choice, replicated from Dart; Ask until set.
                    mode = { UploadMetadataPreference.read(components.profileApplicationContext) },
                ),
                ContainerMediaArtworkMiddleware,
                LastMediaAccessMiddleware(),
                // Keep parity with Fenix: do not initialize translations on store init.
                // EngineObserver will dispatch InitTranslationsBrowserState after first completed page load.
                TranslationsMiddleware(
                    engine,
                    MainScope(),
                    false,
                    isTranslationsEnabled = { true }),
                // Before the engine middleware; see its KDoc (issue #542).
                WebExtensionActiveTabMiddleware,
            ) + EngineMiddleware.create(
                engine,
                // We are disabling automatic suspending of engine sessions under memory pressure.
                // Instead we solely rely on GeckoView and the Android system to reclaim memory
                // when needed. For details, see:
                // https://bugzilla.mozilla.org/show_bug.cgi?id=1752594
                // https://github.com/mozilla-mobile/fenix/issues/12731
                // https://github.com/mozilla-mobile/android-components/issues/11300
                // https://github.com/mozilla-mobile/android-components/issues/11653
                trimMemoryAutomatically = false,
                // B2: a creation accepted before a sleep hold was placed still
                // creates nothing (AC hunk A3, a-c-weblibre-tab-lifecycle.patch).
                sessionCreationGate = { tab ->
                    TabLifecycleRegistry.maySessionBeCreated(tab.id, tab.contextId)
                },
            )
        ).apply {
            components.events.registerFlowEvents(this)

            val sleepBlockers = SleepBlockerProbe(pageOutputTracker) {
                // Where TabUploadsMiddleware keeps each tab's chosen files.
                components.profileApplicationContext.rootApplicationContext.cacheDir
            }
            val lifecycle = TabLifecycle(
                store = this,
                probe = sleepBlockers,
                panes = { components.browserPanes },
                events = { state ->
                    flutterEvents.onTabLifecycleChange(EventSequence.next(), state) { }
                },
            ).also { it.start() }
            tabLifecycleInstance = lifecycle
            containerFreezeInstance = ContainerFreeze(
                store = this,
                lifecycle = lifecycle,
                probe = sleepBlockers,
                engine = GeckoSessionContextEngine { runtime },
                push = { components.existingPush?.takeUnless { it.isClosed } },
                panes = { components.browserPanes },
                events = object : ContextFreezeEvents {
                    override fun onChange() {
                        flutterEvents.onContextFreezeChange(
                            EventSequence.next(),
                            FreezePigeonMappers.snapshot(),
                        ) { }
                    }

                    override fun onProgress(ownerId: String, done: Int, total: Int) {
                        flutterEvents.onContextFreezeProgress(
                            EventSequence.next(),
                            ownerId,
                            done.toLong(),
                            total.toLong(),
                        ) { }
                    }
                },
                stillDue = { request ->
                    containerFreezeSchedulerInstance?.isStillDue(
                        request.ownerId,
                        request.contextIds,
                        request.memberTabIds,
                    ) == true
                },
                typedTextMayGo = { request ->
                    containerFreezeSchedulerInstance?.isUnusedFor(
                        request.ownerId,
                        TabSleepScheduler.TYPED_TEXT_GRACE_MILLIS,
                    ) == true
                },
            )
            containerFreezeSchedulerInstance = ContainerFreezeScheduler(
                store = this,
                probe = sleepBlockers,
                presented = PresentationMemory.process.changes,
                onDue = { ownerId ->
                    flutterEvents.onContainerFreezeDue(EventSequence.next(), ownerId) { }
                },
            ).also { it.start() }
            tabSleepSchedulerInstance = TabSleepScheduler(
                store = this,
                lifecycle = lifecycle,
                probe = sleepBlockers,
                presented = PresentationMemory.process.changes,
                context = context.applicationContext,
            ).also { it.start() }

            // Not AC's icons.install: its download ignores the tab's route
            // and cookie jar (#739). The page fetches its own icon.
            PageIconFeature(
                store = this,
                decoder = PageIconFeature.decoder(context, client),
            ).install(engine)

            // The drain coordinator is the engine's notification delegate, so
            // headless deliveries observe onShowNotification while notifications
            // display as AC's WebNotificationFeature showed them, with a tap
            // that names its profile (see ProfileWebNotifications).
            webNotificationDrainCoordinator.delegate = ProfileWebNotifications(
                context = components.profileApplicationContext.rootApplicationContext,
                profileId = components.profileApplicationContext.profileId,
                // A normal tab's route. AC's loader leaves out cookies only for
                // a private request, which would take the private tabs' route.
                browserIcons = appBrowserIcons(context, TabContextClient(client) { TabContext.NORMAL }),
                smallIcon = R.drawable.ic_launcher_foreground,
                sitePermissionsStorage = geckoSitePermissionsStorage,
                contextAllowsNotifications = { origin, contextId ->
                    withContext(Dispatchers.Main) {
                        EngineProvider.getOrCreateRuntime(context).storageController
                            .getPermissions(origin, contextId, false).await()
                    }.orEmpty().any {
                        it.permission == PermissionDelegate.PERMISSION_DESKTOP_NOTIFICATION &&
                            it.value == PermissionDelegate.ContentPermission.VALUE_ALLOW
                    }
                },
                notificationsDelegate = components.notificationsDelegate,
            )
            engine.registerWebNotificationDelegate(webNotificationDrainCoordinator)

            // clients.openWindow() from a notificationclick handler, in the
            // storage of the click that woke the worker. See
            // WebLibreServiceWorkerDelegate for why not AC's.
            val geckoRuntime = EngineProvider.getOrCreateRuntime(context)
            geckoRuntime.serviceWorkerDelegate = WebLibreServiceWorkerDelegate(
                runtime = geckoRuntime,
                engineSettings = engineSettings,
                store = { this@apply },
            )

            MediaSessionFeature(context, MediaSessionService::class.java, this).start()
        }
    }

    /**
     * The [CustomTabsServiceStore] holds global custom tabs related data.
     */
    val customTabsStore by lazy { CustomTabsServiceStore() }

    val webAppManifestStorage by lazy { ManifestStorage(context) }

    val webAppShortcutManager by lazy {
        webAppShortcutManager(context, webAppManifestStorage)
    }

    /**
     * The storage component for persisting browser tab sessions.
     */
    val sessionStorage: SessionStorage by lazy {
        SessionStorage(context, engine, applicationScope = applicationScope)
    }

    private val sessionSaving = SessionSaving(
        createWriter = {
            CurrentStateSessionWriter(
                delegate = sessionStorage,
                currentState = { store.state },
                isCleared = { sessionStorage.restore() == null },
            )
        },
        createAutoSave = { writer -> SessionAutoSave(store, writer, applicationScope) },
    )

    /**
     * Every write of the session file goes through this, never through
     * [sessionStorage] directly. See [CurrentStateSessionWriter].
     */
    val sessionWriter: CurrentStateSessionWriter
        get() = sessionSaving.writer

    /**
     * Starts autosaving [store], once its session restore has completed. Not
     * after [retireSessionSaving]: a restore can finish after this `Core` was
     * replaced.
     */
    fun startSessionAutoSave() = sessionSaving.startAutoSave()

    /**
     * Stops this `Core` writing the session file for good, before another `Core`
     * restores it or when the components are torn down: see [SessionSaving.retire].
     * [flushIfRestored] is for a full `Core` only. Creates nothing. Returns the
     * restored state its final save wrote, which a `Core` replacing this one
     * restores instead of the file.
     */
    fun retireSessionSaving(flushIfRestored: Boolean): BrowserState? =
        sessionSaving.retire(flushIfRestored)

    /**
     * The ids of the tabs the session restore brought back: the previous session's
     * tabs, as opposed to any opened since the engine started. Recorded before the
     * restore reaches the store, so it is complete once `restoreComplete` is set.
     */
    @Volatile
    var previousSessionTabIds: Set<String> = emptySet()
        private set

    fun recordPreviousSessionTabs(restored: RecoverableBrowserState) {
        previousSessionTabIds = restored.tabs.map { it.state.id }.toSet()
    }

    /**
     * Direct access to the downloads database, for removals that must be durable
     * when they return. [DownloadMiddleware] keeps its own instance; both resolve to
     * the same Room singleton.
     */
    val downloadStorage: DownloadStorage by lazy {
        DownloadStorage(context)
    }

    /**
     * The storage component to persist browsing history (with the exception of
     * private sessions).
     */
    val lazyHistoryStorage = lazy { PlacesHistoryStorage(context) }

    /**
     * Writes visits to Places. Wrapped per session by [TabScopedHistoryDelegate]
     * so exclude-from-history and container tagging can be decided from the tab
     * that produced the visit.
     */
    val historyStorageDelegate: HistoryTrackingDelegate by lazy {
        HistoryDelegate(lazyHistoryStorage)
    }

    val lazyBookmarksStorage = lazy { PlacesBookmarksStorage(context) }
    val lazyRemoteTabsStorage = lazy { RemoteTabsStorage(context, noOpCrashReporter) }

    /**
     * A convenience accessor to the [PlacesHistoryStorage].
     */
    val historyStorage by lazy { lazyHistoryStorage.value }
    val bookmarksStorage by lazy { lazyBookmarksStorage.value }
    val remoteTabsStorage by lazy { lazyRemoteTabsStorage.value }

    val permissionStorage by lazy { PermissionStorage(geckoSitePermissionsStorage) }

    val requestInterceptor = AppRequestInterceptor(context)

    /**
     * Constructs a [TrackingProtectionPolicy] based on current preferences.
     *
     * @param prefs the shared preferences to use when reading tracking
     * protection settings.
     * @param normalMode whether or not tracking protection should be enabled
     * in normal browsing mode, defaults to the current preference value.
     * @param privateMode whether or not tracking protection should be enabled
     * in private browsing mode, default to the current preference value.
     * @return the constructed tracking protection policy based on preferences.
     */
    private fun createTrackingProtectionPolicy(
        trackingPolicy: EngineSession.TrackingProtectionPolicyForSessionTypes,
        normalMode: Boolean = true,
        privateMode: Boolean = true,
    ): TrackingProtectionPolicy {
        return when {
            normalMode && privateMode -> trackingPolicy
            normalMode && !privateMode -> trackingPolicy.forRegularSessionsOnly()
            !normalMode && privateMode -> trackingPolicy.forPrivateSessionsOnly()
            else -> TrackingProtectionPolicy.none()
        }
    }

}

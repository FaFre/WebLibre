/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.api

import android.content.Context
import eu.weblibre.flutter_mozilla_components.Components
import eu.weblibre.flutter_mozilla_components.GlobalComponents
import eu.weblibre.flutter_mozilla_components.applinks.AppLinkLaunchMode
import eu.weblibre.flutter_mozilla_components.applinks.AppLinkLaunchResult
import eu.weblibre.flutter_mozilla_components.applinks.AppLinkPolicyStore
import eu.weblibre.flutter_mozilla_components.applinks.AppLinkPolicyStores
import eu.weblibre.flutter_mozilla_components.applinks.AppLinkRuntime
import eu.weblibre.flutter_mozilla_components.applinks.ComponentsNewTabHost
import eu.weblibre.flutter_mozilla_components.applinks.FALLBACK_LOAD_FLAGS
import eu.weblibre.flutter_mozilla_components.applinks.NewTabFocus
import eu.weblibre.flutter_mozilla_components.applinks.NewTabLoad
import eu.weblibre.flutter_mozilla_components.applinks.PendingAppLinkRequest
import eu.weblibre.flutter_mozilla_components.applinks.PendingAppLinkStore
import eu.weblibre.flutter_mozilla_components.applinks.PendingAppLinkStores
import eu.weblibre.flutter_mozilla_components.applinks.openInNewTab
import eu.weblibre.flutter_mozilla_components.applinks.releaseHeldNavigation
import eu.weblibre.flutter_mozilla_components.applinks.toAppLinkPolicy
import eu.weblibre.flutter_mozilla_components.pigeons.AppLinkDecision
import eu.weblibre.flutter_mozilla_components.pigeons.AppLinkPolicySnapshot
import eu.weblibre.flutter_mozilla_components.pigeons.AppLinkPromptOwner
import eu.weblibre.flutter_mozilla_components.pigeons.AppLinkPromptRequest
import eu.weblibre.flutter_mozilla_components.pigeons.AppLinkResolutionResult
import eu.weblibre.flutter_mozilla_components.pigeons.AppLinkTarget
import eu.weblibre.flutter_mozilla_components.pigeons.FlutterError
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoAppLinksApi
import eu.weblibre.flutter_mozilla_components.startup.AppHalfEpoch
import mozilla.components.browser.state.selector.findTabOrCustomTab
import mozilla.components.support.base.log.logger.Logger
import kotlinx.coroutines.Dispatchers
import androidx.annotation.MainThread
import kotlinx.coroutines.withContext

/**
 * WebLibre-owned implementation of [GeckoAppLinksApi] backed by [ExternalAppResolver] and
 * [AppLinkLauncher] (APP_LINKS_OWN_IMPLEMENTATION_PLAN.md Phase 1). Policy lives in Dart; this
 * surface owns PackageManager resolution and Intent launch for the manual entry points.
 */
class GeckoAppLinksApiImpl(
    private val context: Context,
) : GeckoAppLinksApi {
    companion object {
        private val logger = Logger("GeckoAppLinksApi")
    }

    // Shared process-level resolver/launcher (§2.7): the 2 s auto-launch cooldown and 30 s
    // resolution cache are observed across the interceptor tail, the manual entry points, and
    // prompt resolution alike.
    private val resolver get() = AppLinkRuntime.get(context).resolver
    private val launcher get() = AppLinkRuntime.get(context).launcher

    override suspend fun setAppLinkPolicy(epoch: Long, snapshot: AppLinkPolicySnapshot) {
        withContext(Dispatchers.Default) {
            // A profile must be bound before policy can be applied. The Dart
            // replicator retries after initialisation (§2.8, §2.10).
            val profileContext = GlobalComponents.components?.profileApplicationContext
                ?: throw IllegalStateException("No profile bound for app-link policy")
            val store = AppLinkPolicyStores.forProfile(profileContext)
            when (store.setPolicy(snapshot.toAppLinkPolicy(), epoch)) {
                AppLinkPolicyStore.SetResult.SET -> Unit
                AppLinkPolicyStore.SetResult.STALE ->
                    throw FlutterError(AppHalfEpoch.STALE_CODE, "A newer app half has been named")
                AppLinkPolicyStore.SetResult.NOT_PERSISTED ->
                    throw IllegalStateException("Failed to persist app-link policy")
            }
        }
    }

    override suspend fun resolveAppLink(
        url: String,
        includeHttpAppLinks: Boolean,
    ): AppLinkTarget? = withContext(Dispatchers.Default) {
        try {
            val resolved = resolver.resolve(url, includeHttpAppLinks = includeHttpAppLinks)
            if (!resolved.hasExternalApp) {
                return@withContext null
            }
            AppLinkTarget(
                url = url,
                appName = resolved.appName,
                packageName = resolved.packageName,
                fallbackUrl = resolved.fallbackUrl,
                isMarketplace = false,
                isAmbiguous = resolved.isAmbiguous,
                engineSupportsScheme = resolved.engineSupportsScheme,
                scopeKey = resolved.scopeKey,
            )
        } catch (e: Exception) {
            // Uniform failure semantics (§2.8): callers cannot distinguish "nothing installed"
            // from "resolution failed".
            null
        }
    }

    override suspend fun launchAppLink(url: String): Boolean = withContext(Dispatchers.Default) {
        try {
            val result = launcher.launch(url, mode = AppLinkLaunchMode.MANUAL)
            logger.info("launchAppLink($url) -> $result")
            result == AppLinkLaunchResult.LAUNCHED
        } catch (e: Exception) {
            logger.error("launchAppLink($url) failed", e)
            false
        }
    }

    private fun pendingStoreFor(components: Components): PendingAppLinkStore {
        return PendingAppLinkStores.forProfile(
            components.profileApplicationContext.relativePath,
        )
    }

    override suspend fun getPendingAppLinkPrompts(
        owner: AppLinkPromptOwner,
    ): List<AppLinkPromptRequest> = withContext(Dispatchers.Default) {
        try {
            val components = GlobalComponents.components
            components
                ?.let {
                    val store = pendingStoreFor(it)
                    val pending = store.getPending(owner).map { request ->
                        request.toPigeon(store.expiresInMs(request))
                    }
                    pending
                }
                ?: emptyList()
        } catch (e: Exception) {
            emptyList()
        }
    }

    override suspend fun resolvePendingAppLink(
        requestId: Long,
        decision: AppLinkDecision,
    ): AppLinkResolutionResult = withContext(Dispatchers.Default) resolve@{
        try {
            val components = GlobalComponents.components
                ?: return@resolve stale()
            val store = pendingStoreFor(components)

            // Consume atomically; the store lock is released before any side effect.
            val request = store.consume(requestId)
            if (request == null) {
                // The request was invalidated (navigation/tab close/expiry) before the user
                // resolved it — the prompt shown was stale. No launch, no page change.
                logger.info("resolvePendingAppLink($requestId, $decision) -> stale (no pending request)")
                return@resolve stale()
            }

            // This runs on `Dispatchers.Default`, and everything below reaches the engine:
            // launching, loading a fallback, and claiming a held navigation. Navigation itself
            // runs on the UI thread, so claiming from here would race it — and would hand the
            // engine session a load from the wrong thread besides.
            val result = withContext(Dispatchers.Main) {
                // Never launch into a session that no longer exists — checked here rather than
                // before the thread handoff, because the tab can close during the handoff and a
                // check that stale would let an external app open for a tab that is gone.
                val tabAlive = components.core.store.state
                    .findTabOrCustomTab(request.tabId) != null
                if (!tabAlive) {
                    logger.info(
                        "resolvePendingAppLink($requestId) -> dead_session (${request.tabId})",
                    )
                    return@withContext AppLinkResolutionResult(false, false, "dead_session")
                }

                when (decision) {
                    AppLinkDecision.OPEN -> handleOpen(components, request)
                    AppLinkDecision.CANCEL -> {
                        store.recordSuppression(request.tabId, request.suppressionKey)
                        // Under `blockWhilePrompting` the page never loaded; declining is the
                        // user asking for it in the browser, so it is owed to them now. A no-op
                        // on the non-blocking path, where the page is already on screen.
                        releaseHeldNavigation(
                            store,
                            components.core.store,
                            components.useCases.sessionUseCases,
                            request,
                            reason = "cancel",
                            newTabHost = ComponentsNewTabHost(components),
                            suppressionKey = request.suppressionKey,
                        )
                        AppLinkResolutionResult(false, false, null)
                    }
                    // Closing the prompt is not a choice between the app and browser. Consume
                    // the request, but otherwise leave both the current page and future prompts
                    // untouched.
                    AppLinkDecision.DISMISS -> AppLinkResolutionResult(false, false, null)
                }
            }
            logger.info("resolvePendingAppLink id=$requestId -> $result")
            result
        } catch (e: Exception) {
            AppLinkResolutionResult(false, false, "launch_failed")
        }
    }

    @MainThread
    private fun handleOpen(
        components: Components,
        request: PendingAppLinkRequest,
    ): AppLinkResolutionResult {
        val mode = if (request.isMarketplace) {
            AppLinkLaunchMode.MARKETPLACE
        } else {
            // Prompt-resolved opens are user gestures (bypass the cooldown).
            AppLinkLaunchMode.MANUAL
        }
        // Honour the package captured when the prompt was created for a *named*
        // (non-ambiguous) target, so a change in handlers before the user taps Open
        // can't launch a different app (§2.5/§2.7). Ambiguous/chooser prompts store a
        // null expectedPackage, so this stays null and the chooser still opens.
        val result = launcher.launch(request.url, mode, expectedPackage = request.expectedPackage)
        logger.info("resolvePendingAppLink open: launch(${request.url}, $mode) -> $result")
        if (result == AppLinkLaunchResult.LAUNCHED) {
            return AppLinkResolutionResult(true, false, null)
        }

        // Launch failed: load a validated fallback if present, else leave the page.
        val fallback = request.fallbackUrl
        if (fallback != null && request.opensNewWindow) {
            // The link asked for a new tab, so its fallback opens in one rather than replacing the
            // opener's page. The user just tapped "Open", so it takes focus.
            openInNewTab(
                ComponentsNewTabHost(components),
                openerId = request.tabId,
                url = fallback,
                load = NewTabLoad.FALLBACK,
                focus = NewTabFocus.ALWAYS,
                reason = "launch_failed",
            )
            return AppLinkResolutionResult(false, true, "launch_failed")
        }
        if (fallback != null) {
            // Guard the fallback load against immediately bouncing back out to an app (§2.7): a
            // validated http(s) fallback can itself resolve to an external handler, which would
            // re-prompt or auto-launch. The re-entry map is the right instrument for that, rather
            // than a load that skips the navigation delegate: the fallback is a page-supplied URL
            // and still has to pass `AppRequestInterceptor`'s structural guards, sandbox capture
            // above all. See [FALLBACK_LOAD_FLAGS].
            pendingStoreFor(components).recordFallbackReentry(request.tabId, fallback)
            components.useCases.sessionUseCases.loadUrl(
                url = fallback,
                sessionId = request.tabId,
                flags = FALLBACK_LOAD_FLAGS,
            )
            return AppLinkResolutionResult(false, true, "launch_failed")
        }
        // No fallback to fall back to. Under `blockWhilePrompting` the tab is showing nothing at
        // all, so "the app wouldn't open" must not also mean "and the page never arrives".
        releaseHeldNavigation(
            pendingStoreFor(components),
            components.core.store,
            components.useCases.sessionUseCases,
            request,
            reason = "launch_failed",
            newTabHost = ComponentsNewTabHost(components),
        )
        return AppLinkResolutionResult(false, false, "launch_failed")
    }

    private fun stale() = AppLinkResolutionResult(false, false, "stale")
}

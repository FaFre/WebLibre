/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.applinks

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import androidx.core.net.toUri
import eu.weblibre.flutter_mozilla_components.Components
import eu.weblibre.flutter_mozilla_components.GlobalComponents
import eu.weblibre.flutter_mozilla_components.ext.EventSequence
import eu.weblibre.flutter_mozilla_components.pigeons.AppLinkPromptOwner
import mozilla.components.browser.state.selector.findTabOrCustomTab
import mozilla.components.browser.state.state.CustomTabSessionState
import mozilla.components.browser.state.state.SessionState
import mozilla.components.browser.state.state.TabSessionState
import mozilla.components.concept.engine.EngineSession
import mozilla.components.concept.engine.request.RequestInterceptor
import mozilla.components.support.base.log.logger.Logger

/**
 * The WebLibre-owned §2.4 interception tail (APP_LINKS_OWN_IMPLEMENTATION_PLAN.md Phase 5). Replaces
 * Mozilla AC's `AppLinksInterceptor` + `AppLinksFeature` + `AppLinksCancelRetryMiddleware` on the
 * synchronous `RequestInterceptor.onLoadRequest` path.
 *
 * Structural guards (PWA/TWA, sandbox capture, `weblibre://`, FxA) already ran in
 * [eu.weblibre.flutter_mozilla_components.interceptor.AppRequestInterceptor] before this is called;
 * this tail owns steps 2–8: navigation eligibility, resolution/sanitisation ([ExternalAppResolver]),
 * the pure [AppLinkClassifier] decision, and its execution (auto-launch, validated fallback, or a
 * pending prompt). Policy comes from the profile-scoped [AppLinkPolicyStore]; prompts land in the
 * profile-scoped [PendingAppLinkStore]. It never denies a load and re-issues the same load.
 */
class WebLibreAppLinksInterceptor(
    private val context: Context,
) {
    private val logger = Logger("WebLibreAppLinks")
    private val runtime get() = AppLinkRuntime.get(context)
    private val mainHandler = Handler(Looper.getMainLooper())

    /**
     * @return the interception response, or `null` to let the engine proceed. Creating a pending
     * prompt is a side effect performed here; the return value only controls the current load.
     */
    @Suppress("LongParameterList")
    fun onLoadRequest(
        engineSession: EngineSession,
        uri: String,
        lastUri: String?,
        hasUserGesture: Boolean,
        isRedirect: Boolean,
        isDirectNavigation: Boolean,
        isSubframeRequest: Boolean,
        isNewWindowRequest: Boolean = false,
    ): RequestInterceptor.InterceptionResponse? {
        val components = GlobalComponents.components ?: return null
        val opensNewWindow = opensNewTab(
            isNewWindowRequest,
            isSubframeRequest,
            components.core.store.state.findTabOrCustomTab(engineSession),
        )
        val response = decide(
            components, engineSession, uri, lastUri,
            hasUserGesture, isRedirect, isDirectNavigation, isSubframeRequest, opensNewWindow,
        )

        // Advance the tab's navigation generation only for a navigation that is actually going to
        // happen. An *attempt* is not a move: a load we deny leaves the tab exactly where it was, and
        // counting it would make a pending hold answer for a navigation that never occurred — the
        // release would then be refused and the user's "stay in the browser" would silently do
        // nothing. `Deny` therefore never bumps, which is also what makes the hold this very call may
        // have just created self-consistent: it denies, so the generation it stamped is still current.
        //
        // `null` (the engine proceeds) and `Url` (we hand over a fallback to load) both move the tab,
        // and both must invalidate any older hold. Subframes are excluded throughout: an iframe
        // loading does not mean the tab left the page. So is a load for a new tab: it is asked
        // about on its opener, which stays where it is.
        val tabId = components.core.store.state.findTabOrCustomTab(engineSession)?.id
        val outcome = when (response) {
            null -> "proceed"
            is RequestInterceptor.InterceptionResponse.Deny -> "deny"
            is RequestInterceptor.InterceptionResponse.Url -> "fallback"
            else -> response::class.java.simpleName
        }
        logger.info(
            "onLoadRequest tab=$tabId subframe=$isSubframeRequest gesture=$hasUserGesture " +
                "redirect=$isRedirect direct=$isDirectNavigation uri=$uri last=$lastUri -> $outcome",
        )
        if (movesTab(isSubframeRequest, opensNewWindow, response)) {
            tabId?.let { pendingStoreFor(components).beginNavigation(it, reason = "intercept:$outcome") }
        }
        return response
    }

    @Suppress("LongParameterList")
    private fun decide(
        components: Components,
        engineSession: EngineSession,
        uri: String,
        lastUri: String?,
        hasUserGesture: Boolean,
        isRedirect: Boolean,
        isDirectNavigation: Boolean,
        isSubframeRequest: Boolean,
        opensNewWindow: Boolean,
    ): RequestInterceptor.InterceptionResponse? {

        val uriScheme = runCatching { uri.toUri().scheme }.getOrNull()
        val engineSupportsScheme = AppLinkSchemes.isEngineSupported(uriScheme)
        val session = components.core.store.state.findTabOrCustomTab(engineSession)
        val policy = AppLinkPolicyStores.forProfile(components.profileApplicationContext).policy

        // A tab an external app opened for us (Custom Tab / ActionView) may be hosting a sign-in
        // round trip. Gated on the policy so turning the carve-out off restores the plain §2.4
        // eligibility rules rather than only skipping the launch below.
        val authExceptionsAllowed = policy.authExceptionsEnabled && isPossibleAuthentication(session)
        val isSameDomainNavigation = AppLinkEligibility.isSameDomain(lastUri, uri)

        // The generation a hold raised here answers for. Read, not advanced: the bump belongs to
        // [onLoadRequest], after the outcome is known, so that only navigations which actually
        // proceed count. A hold denies this load, so it keeps this value and stays releasable.
        val currentGeneration = session?.id
            ?.let { pendingStoreFor(components).currentNavGeneration(it) } ?: 0L

        // Step 2 — navigation eligibility. Any hit lets the engine proceed normally.
        if (!AppLinkEligibility.isEligible(
                uriScheme,
                engineSupportsScheme,
                hasUserGesture,
                isRedirect,
                isDirectNavigation,
                isSubframeRequest,
                isSameDomainNavigation,
                authExceptionsAllowed,
            )
        ) {
            return null
        }

        val pendingStore = pendingStoreFor(components)
        // Where an in-browser answer to a load for a new tab goes: a new tab of the opener, never
        // the opener itself. Null for every other load.
        val newTabHost = if (opensNewWindow) ComponentsNewTabHost(components) else null

        // Fallback re-entry guard (§2.7): a fallback we issued has come back around. Keep it in the
        // browser — never let it bounce out to an app. Consulted before resolution/classification.
        //
        // A fallback is deliberately loaded as an *ordinary* navigation rather than one that skips
        // the navigation delegate, because it is a page-supplied URL that no structural guard has
        // vetted yet: skipping the delegate would take `AppRequestInterceptor`'s sandbox-capture,
        // PWA/TWA and `weblibre://` checks out of its path along with this one. So it does come back
        // through here, and this is what keeps it from being classified as a fresh app link.
        if (pendingStore.isFallbackReentry(session?.id, canonicalReentryKey(uri))) {
            return null
        }

        val resolved = runtime.resolver.resolve(uri, includeHttpAppLinks = true, useCache = true)

        // Container isolation (replace semantics): a container with "isolated app link settings"
        // enabled contributes an entry keyed by its contextId. When the source tab's contextId has
        // one, its mode + rules fully replace the global ones for this navigation.
        val override = session?.contextId?.let { policy.contextOverrides[it] }
        val effectiveMode = override?.globalMode ?: policy.globalMode
        val effectiveRules = override?.rules ?: policy.rules

        // A tab in an isolated context the policy has not decided yet: a new isolated tab whose first
        // navigation runs before the app half's push names its context. Its container may protect
        // it or override the mode, so nothing leaves the browser on the global answer: no launch,
        // no prompt that could launch, and no replay once the policy arrives (the load stays in
        // Gecko, or an external target is refused). A load with no session at all is answered the
        // same way by the classifier ([ClassifierInput.missingSession]).
        val undecidedContext = session != null && !policy.decides(session.contextId)

        val isProtectedNavigation = AppLinkProtectionMatcher.isProtected(
            policy,
            session?.contextId,
            uri,
            resolved.intentDataUrl,
        )
        val isPrivateNavigation = session?.content?.private ?: false
        val isWalletNavigation = AppLinkSchemes.isWallet(resolved.originalScheme) ||
            AppLinkSchemes.isWallet(resolved.intentDataScheme)

        // An ambiguous resolution is never treated as a callback: with several handlers we cannot
        // show the caller *is* the target, and the launch would raise a chooser rather than return
        // to the app. AC declines here too — its package comes from the bound component, which is
        // only set for an unambiguous handler.
        val authTargetPackage = if (resolved.isAmbiguous) null else resolved.packageName
        val isAuthCallback = isAuthenticationCallback(session, authTargetPackage)

        // Nothing has loaded in this tab yet (`lastUri` is null only for a session's first load)
        // and the target resolves back to the very app that opened it. Handing it back would bounce
        // in place, and the `Deny` that goes with a launch would leave the tab blank — so the tab an
        // app just opened for us would show nothing at all. Keep it here instead. AC declines for
        // the same reason, and deliberately without regard to the user's mode: an auto-launch under
        // `always` produces the identical empty tab.
        //
        // Only an engine-supported target is waved through. An unsupported scheme has no page to
        // show either way, so it keeps its prompt rather than becoming an error page.
        if (lastUri == null && isAuthCallback && resolved.engineSupportsScheme) {
            logger.info(
                "initial load resolves back to caller ${callerPackage(session)}; " +
                    "keeping it in the browser rather than bouncing to a blank tab",
            )
            return null
        }

        // Re-apply the same-domain guard now that the target is known (AC parity: `AppLinksInterceptor`
        // re-checks after resolution for exactly this reason). Eligibility waived it on the mere
        // possibility of a sign-in round trip — the tab was opened by *some* app — which would
        // otherwise re-classify every ordinary in-site navigation for the whole life of a Custom Tab
        // and, under the default `ask` mode, prompt on each one. Only a navigation that really does
        // target the calling app keeps the waiver.
        if (engineSupportsScheme && isSameDomainNavigation && authExceptionsAllowed && !isAuthCallback) {
            return null
        }

        val matchingRule = effectiveRules[resolved.scopeKey]
        val fingerprint = targetFingerprint(uri, resolved)
        // Suppression is answered per site, dedupe per exact target — see [appLinkSuppressionKey].
        val suppressionHit = session != null &&
            pendingStore.isSuppressed(
                session.id,
                appLinkSuppressionKey(resolved.scopeKey, fingerprint),
            )

        // §2.4 authentication carve-out (AC parity): a tab opened *by* the app the navigation
        // targets is a sign-in round trip rather than a general app link, so it returns to its
        // caller even under `never`. The forced-prompt contexts still win — a protected container,
        // a private tab or a wallet scheme must not leak out silently, so those fall through to the
        // classifier, which asks instead of launching, under `never` too (§2.4 step 4). An explicit
        // `neverOpen` rule for this scope and a live suppression are the user having answered this
        // exact question already (classifier steps 5–6); the carve-out is about a mode the user set
        // for links in general, not a licence to override a specific "no".
        if (authExceptionsAllowed &&
            isAuthCallback &&
            !undecidedContext &&
            !isProtectedNavigation && !isPrivateNavigation && !isWalletNavigation &&
            matchingRule?.decision != AppLinkRuleDecision.NEVER_OPEN &&
            !suppressionHit
        ) {
            val result = runtime.launcher.launch(
                uri,
                AppLinkLaunchMode.AUTHENTICATION,
                expectedPackage = authTargetPackage,
            )
            logger.info(
                "auth app-link callback uri=$uri tab=${session?.id} " +
                    "caller=${callerPackage(session)} package=$authTargetPackage -> $result",
            )
            return if (result == AppLinkLaunchResult.LAUNCHED) {
                RequestInterceptor.InterceptionResponse.Deny
            } else {
                safeNonLaunchResponse(pendingStore, session?.id, resolved, newTabHost)
            }
        }

        val input = ClassifierInput(
            resolved = resolved,
            isProtected = isProtectedNavigation,
            isPrivate = isPrivateNavigation,
            isWallet = isWalletNavigation,
            missingSession = session == null,
            undecidedContext = undecidedContext,
            suppressionHit = suppressionHit,
            matchingRule = matchingRule,
            globalMode = effectiveMode,
            marketplaceFallbackEnabled = policy.marketplaceFallbackEnabled,
            isAuthenticationCallback = authExceptionsAllowed && isAuthCallback,
        )

        val decision = AppLinkClassifier.classify(input)
        logger.info(
            "classify uri=$uri tab=${session?.id} ctx=${session?.contextId} " +
                "isolated=${override != null} undecided=$undecidedContext " +
                "hasApp=${resolved.hasExternalApp} " +
                "engineScheme=${resolved.engineSupportsScheme} mode=${input.globalMode} " +
                "protected=${input.isProtected} private=${input.isPrivate} wallet=${input.isWallet} " +
                "suppressed=${input.suppressionHit} rule=${input.matchingRule?.decision} " +
                "auth=${input.isAuthenticationCallback} -> $decision",
        )
        return execute(
            decision, components, pendingStore, session, uri, lastUri, input, hasUserGesture,
            navGeneration = currentGeneration,
            // A subframe navigation may be prompted, but it may never be *held*: the release path
            // loads into the tab, and replaying an iframe's target as a top-level load would replace
            // the whole page the user was reading. Let those load in their frame as before.
            blockWhilePrompting = policy.blockWhilePrompting && !isSubframeRequest,
            newTabHost = newTabHost,
        )
    }

    private fun execute(
        decision: AppLinkDecision,
        components: Components,
        pendingStore: PendingAppLinkStore,
        session: SessionState?,
        uri: String,
        lastUri: String?,
        input: ClassifierInput,
        hasUserGesture: Boolean,
        navGeneration: Long,
        blockWhilePrompting: Boolean,
        newTabHost: NewTabHost?,
    ): RequestInterceptor.InterceptionResponse? {
        val resolved = input.resolved
        return when (decision) {
            is AppLinkDecision.AllowEngine -> null

            is AppLinkDecision.DenyKeepPage -> RequestInterceptor.InterceptionResponse.Deny

            is AppLinkDecision.LoadFallback ->
                fallbackResponse(pendingStore, session?.id, decision.url, newTabHost)

            is AppLinkDecision.AutoLaunch -> {
                val result = runtime.launcher.launch(
                    uri,
                    AppLinkLaunchMode.AUTOMATIC,
                    decision.expectedPackage,
                )
                when (result) {
                    AppLinkLaunchResult.LAUNCHED -> RequestInterceptor.InterceptionResponse.Deny

                    // A remembered `alwaysOpen` rule whose package no longer resolves — or which
                    // now shares the link with another handler — must not silently launch a
                    // different app. Reclassify once with the rule dropped *and* the substitution
                    // flagged, so the retry asks the user rather than letting the global mode
                    // answer: under `always`, simply dropping the rule would auto-launch whatever
                    // resolves now, which is exactly what the rule's package binding prevents.
                    AppLinkLaunchResult.PACKAGE_MISMATCH -> {
                        val withoutRule =
                            input.copy(matchingRule = null, rememberedTargetChanged = true)
                        execute(
                            AppLinkClassifier.classify(withoutRule),
                            components, pendingStore, session, uri, lastUri, withoutRule, hasUserGesture,
                            navGeneration, blockWhilePrompting, newTabHost,
                        )
                    }

                    // Launch failed/cooldown: answer in the original callback (§2.7). Never deny an
                    // engine-supported original and reload it — return null so it loads once.
                    else -> when {
                        resolved.engineSupportsScheme -> null
                        resolved.fallbackUrl != null ->
                            fallbackResponse(pendingStore, session?.id, resolved.fallbackUrl, newTabHost)
                        else -> RequestInterceptor.InterceptionResponse.Deny
                    }
                }
            }

            is AppLinkDecision.Prompt -> {
                // A missing session cannot host a prompt; the classifier never reaches Prompt in that
                // case, so `session` is non-null here.
                val tab = session ?: return safeNonLaunchResponse(pendingStore, null, resolved)
                // A banner-class prompt is engine-supported, so the page *can* load behind it. Whether
                // it does is the user's choice: by default it loads (the site sees one request even if
                // the app is chosen), and under `blockWhilePrompting` the navigation is held until the
                // prompt is answered. Holding it makes this the only branch that owes the tab a load
                // later, which is what `heldNavigation` records — see [releaseHeldNavigation].
                val holdNavigation = decision.kind == AppLinkPromptKind.BANNER && blockWhilePrompting
                createPrompt(
                    pendingStore, tab, uri, lastUri, input, decision, hasUserGesture,
                    heldNavigation = holdNavigation,
                    navGeneration = navGeneration,
                    opensNewWindow = newTabHost != null,
                )
                if (decision.kind == AppLinkPromptKind.BANNER && !holdNavigation) {
                    // Engine-supported: allow the page to load while the non-modal banner is up.
                    null
                } else {
                    // Unsupported scheme (or marketplace): the navigation is stalled, no page to show.
                    // Under `blockWhilePrompting` a banner stalls its navigation the same way, and the
                    // page arrives only if the user explicitly chooses to stay in the browser.
                    RequestInterceptor.InterceptionResponse.Deny
                }
            }
        }
    }

    private fun createPrompt(
        pendingStore: PendingAppLinkStore,
        tab: SessionState,
        uri: String,
        lastUri: String?,
        input: ClassifierInput,
        decision: AppLinkDecision.Prompt,
        hasUserGesture: Boolean,
        heldNavigation: Boolean,
        navGeneration: Long,
        opensNewWindow: Boolean,
    ) {
        val resolved = input.resolved
        val owner = if (tab is CustomTabSessionState) {
            AppLinkPromptOwner.NATIVE_EXTERNAL
        } else {
            AppLinkPromptOwner.FLUTTER_BROWSER
        }
        val urlClass = when {
            decision.isMarketplace -> AppLinkUrlClass.MARKETPLACE
            decision.kind == AppLinkPromptKind.MODAL -> AppLinkUrlClass.MODAL
            else -> AppLinkUrlClass.BANNER
        }

        val created = pendingStore.createRequest(
            NewAppLinkRequest(
                owner = owner,
                tabId = tab.id,
                contextId = tab.contextId,
                sourceUrl = lastUri,
                isPrivate = input.isPrivate,
                isWallet = input.isWallet,
                isProtectedContext = input.isProtected,
                canRemember = decision.canRemember,
                isModal = decision.kind == AppLinkPromptKind.MODAL,
                urlClass = urlClass,
                url = uri,
                // The package to enforce at launch: only meaningful for a single,
                // non-ambiguous handler. Null for an ambiguous/chooser target so the
                // open path shows the chooser instead of refusing (§2.5/§2.7).
                expectedPackage = if (resolved.isAmbiguous) null else resolved.packageName,
                fallbackUrl = resolved.fallbackUrl,
                engineSupportsScheme = resolved.engineSupportsScheme,
                isMarketplace = decision.isMarketplace,
                targetFingerprint = targetFingerprint(uri, resolved),
                appName = resolved.appName,
                packageName = resolved.packageName,
                scopeKey = resolved.scopeKey,
                heldNavigation = heldNavigation,
                // Where the tab is left standing while the prompt is up. Read from the store rather
                // than `lastUri`, which is the previous load *request* and need not be what actually
                // committed. None for a load meant for a new tab: that page is owed to a new tab,
                // so where the opener stands does not decide whether it may still be opened.
                heldAnchorUrl = if (heldNavigation && !opensNewWindow) tab.content.url else null,
                navGeneration = navGeneration,
                isUserGesture = hasUserGesture,
                opensNewWindow = opensNewWindow,
            ),
        )

        logger.info(
            "createPrompt owner=$owner tab=${tab.id} class=$urlClass id=${created.requestId} " +
                "canRemember=${decision.canRemember} held=$heldNavigation " +
                "gen=$navGeneration anchor=${tab.content.url} url=$uri",
        )

        when (owner) {
            // The Custom Tab prompt feature only queries the store at lifecycle start, so a request
            // created afterwards (this navigation, on an engine thread) needs an explicit nudge or it
            // would sit unshown until a restart. The notifier re-queries on the main thread.
            AppLinkPromptOwner.NATIVE_EXTERNAL ->
                NativeAppLinkPromptNotifier.notifyPromptAvailable(tab.id)

            // Best-effort availability nudge for the Flutter surface; the pending store + query is the
            // contract (§2.8), so a lost event (Flutter detached) is harmless — it re-queries on resume.
            AppLinkPromptOwner.FLUTTER_BROWSER ->
                GlobalComponents.appLinkEvents?.onAppLinkPromptAvailable(EventSequence.next(), owner) { _ -> }
        }
    }

    private fun safeNonLaunchResponse(
        pendingStore: PendingAppLinkStore,
        tabId: String?,
        resolved: ResolvedAppLink,
        newTabHost: NewTabHost? = null,
    ): RequestInterceptor.InterceptionResponse? {
        return if (resolved.engineSupportsScheme) {
            null
        } else {
            resolved.fallbackUrl?.let { fallbackResponse(pendingStore, tabId, it, newTabHost) }
                ?: RequestInterceptor.InterceptionResponse.Deny
        }
    }

    /**
     * Issue [fallbackUrl] as the replacement load, or keep the current page when this tab has
     * already been sent to the same fallback inside the window (§2.7,
     * [PendingAppLinkStore.claimFallbackIssue]).
     *
     * Without the claim this is an unbounded reload loop on any page that re-fires its `intent:`
     * URL every time its own `browser_fallback_url` page loads — Google Maps place links do, so
     * under `never` (or with the target app absent) the tab reloaded roughly once a second for as
     * long as it stayed open. Nothing on the *fallback's* own load can catch that: the load that
     * regenerates the loop arrives under the `intent:` URL, not the fallback URL.
     *
     * The claim is keyed on the URL native hands out rather than the one that comes back, so a
     * fallback rewritten in flight (a redirect dropping a campaign parameter) is still recognised —
     * and on origin + path rather than the whole URL, because the same page grows a query parameter
     * on every bounce. See [PendingAppLinkStore.claimFallbackIssue] for both bounds.
     *
     * The flags are explicit, and both differences from the AC default are deliberate:
     * - no `EXTERNAL`, which would push Gecko through a content-process switch and surface a
     *   transient `about:blank` for a page that is not arriving from another app;
     * - no `LOAD_FLAGS_BYPASS_LOAD_URI_DELEGATE`, which the AC default *does* set. A fallback is a
     *   page-supplied URL that has passed no structural check yet, and skipping the delegate would
     *   take `AppRequestInterceptor`'s sandbox-capture, PWA/TWA and `weblibre://` guards out of its
     *   path — a sandbox tab could reach the live web through an `intent:` link's fallback. The
     *   re-entry map is what keeps the returning load from being re-classified as an app link.
     *
     * With [newTabHost] the load targeted a new tab and [tabId] is its opener, so the fallback is
     * opened in a new tab of it instead ([openInNewTab]) and the opener's own load is denied. That
     * happens from a posted task, never inside the engine's delegate callback this runs in, and only
     * takes focus when the opener is the tab in view: nobody chose this, the page asked for it.
     */
    private fun fallbackResponse(
        pendingStore: PendingAppLinkStore,
        tabId: String?,
        fallbackUrl: String,
        newTabHost: NewTabHost? = null,
    ): RequestInterceptor.InterceptionResponse {
        if (!pendingStore.claimFallbackIssue(tabId, fallbackUrl)) {
            logger.info("fallback re-issue refused tab=$tabId url=$fallbackUrl")
            // A fallback is only ever extracted for a non-engine-supported original
            // (ExternalAppResolver.validateFallback), so there is no original load to allow
            // instead: deny and leave the fallback page already on screen standing.
            return RequestInterceptor.InterceptionResponse.Deny
        }
        if (newTabHost != null && tabId != null) {
            mainHandler.post {
                openInNewTab(
                    newTabHost,
                    openerId = tabId,
                    url = fallbackUrl,
                    load = NewTabLoad.FALLBACK,
                    focus = NewTabFocus.IF_OPENER_SELECTED,
                    reason = "fallback",
                )
            }
            return RequestInterceptor.InterceptionResponse.Deny
        }
        pendingStore.recordFallbackReentry(tabId, canonicalReentryKey(fallbackUrl))
        return RequestInterceptor.InterceptionResponse.Url(
            fallbackUrl,
            flags = FALLBACK_LOAD_FLAGS,
        )
    }

    /**
     * True when [targetPackage] is the very app that opened this tab — the shape of a sign-in
     * callback. [targetPackage] must be an unambiguous resolution; pass `null` otherwise.
     */
    private fun isAuthenticationCallback(session: SessionState?, targetPackage: String?): Boolean {
        if (targetPackage.isNullOrEmpty()) return false
        return callerPackage(session) == targetPackage
    }

    /**
     * The package that launched this session, as recorded by
     * [eu.weblibre.flutter_mozilla_components.activities.addExternalCallerInformation]. Note the
     * underlying referrer is caller-supplied and can be spoofed, so this may only gate actions the
     * caller could already perform itself (here: launching its own intent).
     */
    private fun callerPackage(session: SessionState?): String? {
        return when (val source = session?.source) {
            is SessionState.Source.External.CustomTab -> source.caller?.packageId
            is SessionState.Source.External.ActionView -> source.caller?.packageId
            else -> null
        }
    }

    private fun isPossibleAuthentication(session: SessionState?): Boolean {
        return when (session?.source) {
            is SessionState.Source.External.CustomTab,
            is SessionState.Source.External.ActionView,
            -> true
            else -> false
        }
    }

    // ---- Helpers ----

    /**
     * The dedupe/invalidation/suppression key: the full sanitised target, not just the rule scope,
     * so different paths sharing one policy scope never collapse into one request (§2.6).
     */
    private fun targetFingerprint(uri: String, resolved: ResolvedAppLink): String {
        val intentPayload = resolved.appIntent?.let {
            runCatching { it.toUri(Intent.URI_INTENT_SCHEME) }.getOrNull()
        }.orEmpty()
        return buildString {
            append(uri)
            append('\u0000')
            append(resolved.packageName.orEmpty())
            append('\u0000')
            append(intentPayload)
            append('\u0000')
            append(resolved.fallbackUrl.orEmpty())
        }
    }

    /** Canonical key for the fallback re-entry map — the raw URL, matched on identity round-trip. */
    private fun canonicalReentryKey(url: String): String = url

    private fun pendingStoreFor(components: Components): PendingAppLinkStore {
        return PendingAppLinkStores.forProfile(components.profileApplicationContext.relativePath)
    }
}

/**
 * Whether a load is meant for a new tab, which the engine asks about on [session], its opener.
 *
 * Only the browser's own tabs open one: a Custom Tab has no tab strip, so its loads — and anything
 * the user keeps in the browser from a prompt there — stay in place. A subframe never opens a tab.
 */
internal fun opensNewTab(
    isNewWindowRequest: Boolean,
    isSubframeRequest: Boolean,
    session: SessionState?,
): Boolean = isNewWindowRequest && !isSubframeRequest && session is TabSessionState

/**
 * Whether the tab the interceptor was asked about is actually going somewhere, which advances its
 * navigation generation and so invalidates the holds taken on it. A denied load leaves it where it
 * was; so does a subframe load, and a load for a new tab, which never touches its opener.
 */
internal fun movesTab(
    isSubframeRequest: Boolean,
    opensNewWindow: Boolean,
    response: RequestInterceptor.InterceptionResponse?,
): Boolean = !isSubframeRequest && !opensNewWindow &&
    response !is RequestInterceptor.InterceptionResponse.Deny

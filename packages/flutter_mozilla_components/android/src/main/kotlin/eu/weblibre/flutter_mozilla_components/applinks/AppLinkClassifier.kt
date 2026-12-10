/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.applinks

import eu.weblibre.flutter_mozilla_components.middleware.isIsolatedContextId

/**
 * Global app-links behaviour, Kotlin-native mirror of the Pigeon `AppLinksMode` transport enum.
 */
enum class AppLinkMode {
    ALWAYS,
    ASK,
    NEVER,
}

enum class AppLinkRuleDecision {
    ALWAYS_OPEN,
    NEVER_OPEN,
}

/** A remembered per-scope rule (Kotlin-native mirror of the persisted/Pigeon rule model). */
data class AppLinkRule(
    val decision: AppLinkRuleDecision,
    val scope: String,
    val packageName: String?,
)

/** Non-source-tab protection pattern (§2.3), matched against the navigation target. */
data class ProtectedTargetPattern(
    val scheme: String,
    val hostOrSuffix: String,
    val includeSubdomains: Boolean,
    val port: Int?,
)

/**
 * A container's self-contained app-link policy (§ container isolation). Present only for containers
 * with "isolated app link settings" enabled; when a navigation's source contextId has an entry, its
 * [globalMode] + [rules] fully *replace* the global ones for that navigation (no layering).
 */
data class ContextAppLinkPolicy(
    val globalMode: AppLinkMode,
    val rules: Map<String, AppLinkRule>,
)

/**
 * The complete policy the classifier reads. Populated from the replicated snapshot (§2.8); the
 * classifier itself holds no Android types and no I/O.
 */
data class AppLinkPolicy(
    val globalMode: AppLinkMode,
    val rules: Map<String, AppLinkRule>,
    val marketplaceFallbackEnabled: Boolean,
    val protectGeneralContext: Boolean,
    val protectedContextIds: Set<String>,
    val strictContextIds: Set<String>,
    val protectedTargetPatterns: List<ProtectedTargetPattern>,
    val authExceptionsEnabled: Boolean,
    /**
     * When true, an engine-supported (http(s)) navigation that raises a prompt is **denied** while
     * the prompt is up, instead of being allowed to load behind it (§2.2). Declining then re-issues
     * the load; see [WebLibreAppLinksInterceptor] and `AppLinkNavigationRelease`.
     *
     * Opt-in, and the seed default is deliberately `false`: this flag decides whether a navigation
     * is *stalled*, and the surface that would un-stall it (a prompt UI) is not guaranteed to exist
     * before the first replicated snapshot arrives — a cold Custom Tab under `EXTERNAL` would dead-end.
     * Not blocking is the fail-safe direction here, unlike [globalMode], where `ASK` is safe because
     * it refuses to *launch*.
     */
    val blockWhilePrompting: Boolean = false,
    /**
     * Per-container overrides keyed by contextId; only isolated containers appear. A navigation whose
     * source contextId is a key uses the entry's mode + rules instead of the global ones (replace).
     */
    val contextOverrides: Map<String, ContextAppLinkPolicy> = emptyMap(),
    /**
     * The `iso1_` isolation contexts whose policy this one decided: their protection, strict rule
     * and override are in it. A navigation in an isolated context it does not list hands nothing
     * off on its own ([decides]). Empty in the seed and in a record persisted before the list
     * existed: neither decided any context the app half has since.
     */
    val knownIsolationContexts: Set<String> = emptySet(),
    /**
     * Those of [knownIsolationContexts] whose policy depends on what only this process holds (an
     * isolation hold, an open in flight). In force here, but not persisted as known: a later
     * process has none of their holds.
     */
    val heldIsolationContexts: Set<String> = emptySet(),
) {
    /**
     * Whether this policy decided [contextId]'s: every context but an isolated one, and an isolated
     * one it lists ([knownIsolationContexts]). An isolated context it does not list has no decided
     * policy at all, which is not the global one: its container may protect it, or override the
     * mode, and nothing says yet.
     */
    fun decides(contextId: String?): Boolean =
        !isIsolatedContextId(contextId) || contextId in knownIsolationContexts

    companion object {
        val SAFE_DEFAULT = AppLinkPolicy(
            globalMode = AppLinkMode.ASK,
            rules = emptyMap(),
            marketplaceFallbackEnabled = false,
            protectGeneralContext = false,
            protectedContextIds = emptySet(),
            strictContextIds = emptySet(),
            protectedTargetPatterns = emptyList(),
            authExceptionsEnabled = true,
            blockWhilePrompting = false,
            contextOverrides = emptyMap(),
        )
    }
}

/** The prompt classes of §2.2. */
enum class AppLinkPromptKind {
    /** http(s), non-modal — the page is allowed to load while the banner is up. */
    BANNER,

    /** Unsupported scheme, modal — the navigation is genuinely stalled and there is no page. */
    MODAL,
}

/**
 * A pure decision the interceptor executes. The classifier never performs side effects.
 */
sealed interface AppLinkDecision {
    /** Return `null` from the interceptor — the engine proceeds normally. */
    data object AllowEngine : AppLinkDecision

    /** Deny the load and leave the current page unchanged. */
    data object DenyKeepPage : AppLinkDecision

    /** Return `InterceptionResponse.Url(url)` — a validated http(s) fallback. */
    data class LoadFallback(val url: String) : AppLinkDecision

    /**
     * Automatic launch (global-`always` or a remembered `alwaysOpen` rule). The interceptor calls
     * the launcher and maps its outcome per §2.7's launch-failure branches.
     */
    data class AutoLaunch(val expectedPackage: String?) : AppLinkDecision

    /**
     * Create a pending prompt request. [kind] chooses banner vs modal; the page is allowed to load
     * for a banner and denied (stalled) for a modal.
     */
    data class Prompt(
        val kind: AppLinkPromptKind,
        val canRemember: Boolean,
        val isMarketplace: Boolean,
    ) : AppLinkDecision
}

/** Everything the classifier needs, all computed by the caller so the classifier stays pure. */
data class ClassifierInput(
    val resolved: ResolvedAppLink,
    val isProtected: Boolean,
    val isPrivate: Boolean,
    val isWallet: Boolean,
    val missingSession: Boolean,
    /**
     * The navigation's isolated context has no decided policy yet ([AppLinkPolicy.decides]). Answered
     * like a missing session: nothing is launched or asked, an engine-supported URL stays in Gecko,
     * and nothing is replayed once the policy arrives.
     */
    val undecidedContext: Boolean = false,
    val suppressionHit: Boolean,
    val matchingRule: AppLinkRule?,
    val globalMode: AppLinkMode,
    val marketplaceFallbackEnabled: Boolean,
    /**
     * A remembered `alwaysOpen` rule named an app the fresh resolution no longer agrees on — it is
     * gone, or it is now one of several handlers. The rule cannot be honoured, and the user has to
     * be asked again rather than have the decision made for them (§2.5).
     */
    val rememberedTargetChanged: Boolean = false,
    /**
     * The navigation returns a sign-in round trip to the app that opened this tab (the §2.4 auth
     * carve-out). The interceptor launches those itself, even under `never`; it hands one to the
     * classifier only when a forced-prompt context, a `neverOpen` rule or a suppression stands in
     * the way. Only the first of those still lets it through, as a question.
     */
    val isAuthenticationCallback: Boolean = false,
)

/**
 * Pure §2.4 policy precedence over the §2.2 URL-class table. Structural guards (§2.4 step 1) and
 * navigation eligibility (step 2) are handled by the interceptor before this is consulted.
 */
object AppLinkClassifier {
    fun classify(input: ClassifierInput): AppLinkDecision {
        val resolved = input.resolved

        // Step 4's guard, which the marketplace prompt answers to as well: a missing session cannot
        // host a prompt, and a context whose policy is not decided yet may have a container that
        // protects it or overrides the mode, so the global answer must not ask on its behalf.
        val cannotAsk = input.missingSession || input.undecidedContext

        // Step 3 — no external app resolves.
        if (!resolved.hasExternalApp) {
            resolved.fallbackUrl?.let { return AppLinkDecision.LoadFallback(it) }
            // Step 8 — marketplace, only when enabled, mode != never, and no validated fallback;
            // and only where a prompt may be shown at all.
            if (!cannotAsk &&
                input.marketplaceFallbackEnabled &&
                input.globalMode != AppLinkMode.NEVER &&
                resolved.marketplaceIntent != null
            ) {
                return AppLinkDecision.Prompt(
                    kind = AppLinkPromptKind.MODAL,
                    canRemember = false,
                    isMarketplace = true,
                )
            }
            return if (resolved.engineSupportsScheme) {
                AppLinkDecision.AllowEngine
            } else {
                AppLinkDecision.DenyKeepPage
            }
        }

        // Step 4 — missing session cannot host a prompt: fall back to the safe non-launch behaviour.
        // Nor can a context whose policy is not decided yet: its container may protect it, or
        // override the mode, and the global answer would launch where that one asks or refuses.
        if (cannotAsk) {
            return safeNonLaunch(resolved)
        }

        // Step 5 — suppression hit: never launch, never prompt. Checked ahead of the forced-prompt
        // contexts: the user has just declined this target in this tab, and asking again would
        // guard nothing.
        if (input.suppressionHit) {
            return safeNonLaunch(resolved)
        }

        // Step 4 — forced-prompt contexts (protected/private/wallet). They exist so that nothing
        // leaves them without the user being asked, which is why they turn an automatic answer —
        // `always`, or a remembered `alwaysOpen` rule — into a prompt. They must not turn a "no"
        // into one: under `never`, or a `neverOpen` rule for this scope, nothing leaves the browser
        // and there is nothing to ask about (#656). A rule answers before the mode here exactly as
        // it does below, so an `alwaysOpen` exception under `never` is still asked about rather
        // than refused. A sign-in returning to the app that opened the tab is exempt from the mode,
        // so under `never` it is asked about too.
        if (input.isProtected || input.isPrivate || input.isWallet) {
            val declined = when (input.matchingRule?.decision) {
                AppLinkRuleDecision.NEVER_OPEN -> true
                AppLinkRuleDecision.ALWAYS_OPEN -> false
                null -> input.globalMode == AppLinkMode.NEVER && !input.isAuthenticationCallback
            }
            return if (declined) {
                neverBehaviour(resolved)
            } else {
                promptFor(resolved, canRemember = false)
            }
        }

        // Step 5b — the remembered app is not the app this would open any more. The user agreed to
        // one specific target, so this is not a question the global mode may answer on their
        // behalf: under `always` it would launch whatever now resolves, which is the substitution
        // the rule's package binding exists to prevent. Ask again instead.
        if (input.rememberedTargetChanged) {
            return promptFor(resolved, canRemember = canRemember(resolved))
        }

        // Step 6 — a matching remembered rule for this scope.
        input.matchingRule?.let { rule ->
            when (rule.decision) {
                AppLinkRuleDecision.ALWAYS_OPEN ->
                    return AppLinkDecision.AutoLaunch(expectedPackage = rule.packageName)
                AppLinkRuleDecision.NEVER_OPEN ->
                    return neverBehaviour(resolved)
            }
        }

        // Step 7 — global mode, applied uniformly (including Custom Tabs).
        return when (input.globalMode) {
            AppLinkMode.ALWAYS -> AppLinkDecision.AutoLaunch(expectedPackage = null)
            AppLinkMode.ASK -> promptFor(resolved, canRemember = canRemember(resolved))
            AppLinkMode.NEVER -> neverBehaviour(resolved)
        }
    }

    /** The `never` row of §2.2: allow an engine-supported page; otherwise deny (+ validated fallback). */
    private fun neverBehaviour(resolved: ResolvedAppLink): AppLinkDecision {
        return if (resolved.engineSupportsScheme) {
            AppLinkDecision.AllowEngine
        } else {
            resolved.fallbackUrl?.let { AppLinkDecision.LoadFallback(it) }
                ?: AppLinkDecision.DenyKeepPage
        }
    }

    /** Suppression/missing-session: allow an engine-supported URL; else deny, using only a fallback. */
    private fun safeNonLaunch(resolved: ResolvedAppLink): AppLinkDecision {
        return if (resolved.engineSupportsScheme) {
            AppLinkDecision.AllowEngine
        } else {
            resolved.fallbackUrl?.let { AppLinkDecision.LoadFallback(it) }
                ?: AppLinkDecision.DenyKeepPage
        }
    }

    private fun promptFor(resolved: ResolvedAppLink, canRemember: Boolean): AppLinkDecision {
        val kind = if (resolved.engineSupportsScheme) {
            AppLinkPromptKind.BANNER
        } else {
            AppLinkPromptKind.MODAL
        }
        return AppLinkDecision.Prompt(kind = kind, canRemember = canRemember, isMarketplace = false)
    }

    /** Ambiguous resolution can never be remembered (§2.5). */
    private fun canRemember(resolved: ResolvedAppLink): Boolean = !resolved.isAmbiguous
}

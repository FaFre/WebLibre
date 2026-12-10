/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.applinks

import android.content.Intent
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.mockito.Mockito.mock

class AppLinkClassifierTest {
    private fun resolved(
        hasExternalApp: Boolean = true,
        engineSupportsScheme: Boolean = false,
        fallbackUrl: String? = null,
        marketplace: Boolean = false,
        isAmbiguous: Boolean = false,
        packageName: String? = "com.example.app",
    ) = ResolvedAppLink(
        hasExternalApp = hasExternalApp,
        appIntent = null,
        packageName = if (hasExternalApp) packageName else null,
        appName = "Example",
        fallbackUrl = fallbackUrl,
        marketplaceIntent = if (marketplace) mock(Intent::class.java) else null,
        isAmbiguous = isAmbiguous,
        engineSupportsScheme = engineSupportsScheme,
        scopeKey = "host:example.com",
        originalScheme = if (engineSupportsScheme) "https" else "zoommtg",
        intentDataScheme = if (engineSupportsScheme) "https" else "zoommtg",
        intentDataUrl = if (engineSupportsScheme) "https://example.com/" else "zoommtg://example.com/",
        excludedComponents = emptyList(),
    )

    private fun input(
        resolved: ResolvedAppLink,
        isProtected: Boolean = false,
        isPrivate: Boolean = false,
        isWallet: Boolean = false,
        missingSession: Boolean = false,
        suppressionHit: Boolean = false,
        matchingRule: AppLinkRule? = null,
        globalMode: AppLinkMode = AppLinkMode.ASK,
        marketplaceFallbackEnabled: Boolean = false,
        rememberedTargetChanged: Boolean = false,
        isAuthenticationCallback: Boolean = false,
    ) = ClassifierInput(
        resolved = resolved,
        isProtected = isProtected,
        isPrivate = isPrivate,
        isWallet = isWallet,
        missingSession = missingSession,
        suppressionHit = suppressionHit,
        matchingRule = matchingRule,
        globalMode = globalMode,
        marketplaceFallbackEnabled = marketplaceFallbackEnabled,
        rememberedTargetChanged = rememberedTargetChanged,
        isAuthenticationCallback = isAuthenticationCallback,
    )

    /** [base] in each forced-prompt context, so every case below is checked against all three. */
    private fun forcedContexts(base: ClassifierInput) = listOf(
        base.copy(isProtected = true),
        base.copy(isPrivate = true),
        base.copy(isWallet = true),
    )

    /**
     * A navigation in an isolated context the policy has not decided: its container may protect it
     * or override the mode, so nothing leaves the browser on the global answer. No launch, no
     * prompt (which could launch), whatever the mode or a remembered rule says.
     */
    @Test
    fun `an undecided context hands nothing off`() {
        val undecided = input(resolved(engineSupportsScheme = true), globalMode = AppLinkMode.ALWAYS)
            .copy(undecidedContext = true)
        assertEquals(AppLinkDecision.AllowEngine, AppLinkClassifier.classify(undecided))
        assertEquals(
            AppLinkDecision.AllowEngine,
            AppLinkClassifier.classify(
                undecided.copy(
                    matchingRule = AppLinkRule(AppLinkRuleDecision.ALWAYS_OPEN, "host:example.com", null),
                ),
            ),
        )
        assertEquals(
            AppLinkDecision.AllowEngine,
            AppLinkClassifier.classify(undecided.copy(globalMode = AppLinkMode.ASK)),
        )
        // An external target is refused, keeping the page; a validated fallback still loads here.
        assertEquals(
            AppLinkDecision.DenyKeepPage,
            AppLinkClassifier.classify(undecided.copy(resolved = resolved(engineSupportsScheme = false))),
        )
        assertEquals(
            AppLinkDecision.LoadFallback("https://example.com/fallback"),
            AppLinkClassifier.classify(
                undecided.copy(
                    resolved = resolved(
                        engineSupportsScheme = false,
                        fallbackUrl = "https://example.com/fallback",
                    ),
                ),
            ),
        )
    }

    /**
     * With no app to open, an undecided context is not offered the store either: its container may
     * override the mode to `never`. A validated browser fallback still loads.
     */
    @Test
    fun `an undecided context is offered no marketplace`() {
        val undecided = input(
            resolved(hasExternalApp = false, marketplace = true, engineSupportsScheme = false),
            globalMode = AppLinkMode.ASK,
            marketplaceFallbackEnabled = true,
        ).copy(undecidedContext = true)

        assertEquals(AppLinkDecision.DenyKeepPage, AppLinkClassifier.classify(undecided))
        assertEquals(
            AppLinkDecision.AllowEngine,
            AppLinkClassifier.classify(
                undecided.copy(
                    resolved = resolved(hasExternalApp = false, marketplace = true, engineSupportsScheme = true),
                ),
            ),
        )
        assertEquals(
            AppLinkDecision.LoadFallback("https://example.com/fallback"),
            AppLinkClassifier.classify(
                undecided.copy(
                    resolved = resolved(
                        hasExternalApp = false,
                        marketplace = true,
                        fallbackUrl = "https://example.com/fallback",
                    ),
                ),
            ),
        )
        // Nor is a load with no session to host the prompt.
        assertEquals(
            AppLinkDecision.DenyKeepPage,
            AppLinkClassifier.classify(undecided.copy(undecidedContext = false, missingSession = true)),
        )
    }

    @Test
    fun `a policy decides every context but an isolated one it does not know`() {
        val policy = AppLinkPolicy.SAFE_DEFAULT.copy(knownIsolationContexts = setOf("iso1_known"))

        assertTrue(policy.decides(null))
        assertTrue(policy.decides("general"))
        assertTrue(policy.decides("gvctx.work"))
        assertTrue(policy.decides("iso1_known"))
        kotlin.test.assertFalse(policy.decides("iso1_new"))
        kotlin.test.assertFalse(AppLinkPolicy.SAFE_DEFAULT.decides("iso1_known"))
    }

    @Test
    fun `a changed remembered target asks again even under always`() {
        // The user agreed to one app. When the fresh resolution no longer names it — gone, or now
        // sharing the link with another handler — `always` must not answer on their behalf and
        // launch whatever resolves instead; that substitution is what the rule's package binding
        // exists to prevent.
        val decision = AppLinkClassifier.classify(
            input(
                resolved(engineSupportsScheme = true),
                globalMode = AppLinkMode.ALWAYS,
                rememberedTargetChanged = true,
            ),
        )
        assertTrue(decision is AppLinkDecision.Prompt)
    }

    @Test
    fun `a changed remembered target still yields to suppression`() {
        val decision = AppLinkClassifier.classify(
            input(
                resolved(engineSupportsScheme = true),
                globalMode = AppLinkMode.ALWAYS,
                rememberedTargetChanged = true,
                suppressionHit = true,
            ),
        )
        assertEquals(AppLinkDecision.AllowEngine, decision)
    }

    @Test
    fun `an ambiguous changed target cannot be remembered again`() {
        val decision = AppLinkClassifier.classify(
            input(
                resolved(engineSupportsScheme = true, isAmbiguous = true),
                globalMode = AppLinkMode.ALWAYS,
                rememberedTargetChanged = true,
            ),
        )
        assertEquals(false, (decision as AppLinkDecision.Prompt).canRemember)
    }

    // ---- §2.2 table: engine-supported (http) scheme, app resolves ----

    @Test
    fun safeDefaultAllowsAuthExceptions() {
        assertEquals(true, AppLinkPolicy.SAFE_DEFAULT.authExceptionsEnabled)
    }

    @Test
    fun engineSupportedAlwaysAutoLaunches() {
        val d = AppLinkClassifier.classify(
            input(resolved(engineSupportsScheme = true), globalMode = AppLinkMode.ALWAYS),
        )
        assertEquals(AppLinkDecision.AutoLaunch(expectedPackage = null), d)
    }

    @Test
    fun engineSupportedAskShowsBanner() {
        val d = AppLinkClassifier.classify(
            input(resolved(engineSupportsScheme = true), globalMode = AppLinkMode.ASK),
        )
        assertEquals(
            AppLinkDecision.Prompt(AppLinkPromptKind.BANNER, canRemember = true, isMarketplace = false),
            d,
        )
    }

    @Test
    fun engineSupportedNeverAllowsPage() {
        val d = AppLinkClassifier.classify(
            input(resolved(engineSupportsScheme = true), globalMode = AppLinkMode.NEVER),
        )
        assertEquals(AppLinkDecision.AllowEngine, d)
    }

    // ---- §2.2 table: unsupported scheme, app resolves ----

    @Test
    fun unsupportedAskShowsModal() {
        val d = AppLinkClassifier.classify(
            input(resolved(engineSupportsScheme = false), globalMode = AppLinkMode.ASK),
        )
        assertEquals(
            AppLinkDecision.Prompt(AppLinkPromptKind.MODAL, canRemember = true, isMarketplace = false),
            d,
        )
    }

    @Test
    fun unsupportedNeverWithFallbackLoadsFallback() {
        val d = AppLinkClassifier.classify(
            input(
                resolved(engineSupportsScheme = false, fallbackUrl = "https://fallback.example"),
                globalMode = AppLinkMode.NEVER,
            ),
        )
        assertEquals(AppLinkDecision.LoadFallback("https://fallback.example"), d)
    }

    @Test
    fun unsupportedNeverWithoutFallbackKeepsPage() {
        val d = AppLinkClassifier.classify(
            input(resolved(engineSupportsScheme = false), globalMode = AppLinkMode.NEVER),
        )
        assertEquals(AppLinkDecision.DenyKeepPage, d)
    }

    // ---- §2.2 table: no app ----

    @Test
    fun noAppWithFallbackLoadsFallback() {
        val d = AppLinkClassifier.classify(
            input(resolved(hasExternalApp = false, fallbackUrl = "https://fb.example")),
        )
        assertEquals(AppLinkDecision.LoadFallback("https://fb.example"), d)
    }

    @Test
    fun noAppNoFallbackEngineSupportedAllows() {
        val d = AppLinkClassifier.classify(
            input(resolved(hasExternalApp = false, engineSupportsScheme = true)),
        )
        assertEquals(AppLinkDecision.AllowEngine, d)
    }

    @Test
    fun noAppNoFallbackUnsupportedDenies() {
        val d = AppLinkClassifier.classify(
            input(resolved(hasExternalApp = false, engineSupportsScheme = false)),
        )
        assertEquals(AppLinkDecision.DenyKeepPage, d)
    }

    @Test
    fun noAppMarketplaceWhenEnabledAndNotNever() {
        val d = AppLinkClassifier.classify(
            input(
                resolved(hasExternalApp = false, marketplace = true),
                globalMode = AppLinkMode.ASK,
                marketplaceFallbackEnabled = true,
            ),
        )
        assertEquals(
            AppLinkDecision.Prompt(AppLinkPromptKind.MODAL, canRemember = false, isMarketplace = true),
            d,
        )
    }

    @Test
    fun noAppMarketplaceSuppressedUnderNever() {
        val d = AppLinkClassifier.classify(
            input(
                resolved(hasExternalApp = false, marketplace = true, engineSupportsScheme = false),
                globalMode = AppLinkMode.NEVER,
                marketplaceFallbackEnabled = true,
            ),
        )
        assertEquals(AppLinkDecision.DenyKeepPage, d)
    }

    // ---- §2.4 precedence: forced-prompt contexts override rules ----

    @Test
    fun protectedContextPromptsEvenWithAlwaysOpenRule() {
        val d = AppLinkClassifier.classify(
            input(
                resolved(engineSupportsScheme = true),
                isProtected = true,
                matchingRule = AppLinkRule(AppLinkRuleDecision.ALWAYS_OPEN, "host:example.com", "com.example.app"),
                globalMode = AppLinkMode.ALWAYS,
            ),
        )
        assertEquals(
            AppLinkDecision.Prompt(AppLinkPromptKind.BANNER, canRemember = false, isMarketplace = false),
            d,
        )
    }

    @Test
    fun privateTabPromptsWithoutRemember() {
        val d = AppLinkClassifier.classify(
            input(resolved(engineSupportsScheme = false), isPrivate = true, globalMode = AppLinkMode.ALWAYS),
        )
        assertEquals(
            AppLinkDecision.Prompt(AppLinkPromptKind.MODAL, canRemember = false, isMarketplace = false),
            d,
        )
    }

    @Test
    fun walletPromptsWithoutRemember() {
        val d = AppLinkClassifier.classify(
            input(resolved(engineSupportsScheme = false), isWallet = true),
        )
        assertTrue(d is AppLinkDecision.Prompt && !d.canRemember)
    }

    // ---- forced-prompt contexts guard launches, they do not override a "no" (#656) ----

    @Test
    fun `never mode loads the page in a forced-prompt context without asking`() {
        for (i in forcedContexts(input(resolved(engineSupportsScheme = true), globalMode = AppLinkMode.NEVER))) {
            assertEquals(AppLinkDecision.AllowEngine, AppLinkClassifier.classify(i), "$i")
        }
    }

    @Test
    fun `never mode keeps an unsupported scheme in the browser in a forced-prompt context`() {
        for (i in forcedContexts(input(resolved(engineSupportsScheme = false), globalMode = AppLinkMode.NEVER))) {
            assertEquals(AppLinkDecision.DenyKeepPage, AppLinkClassifier.classify(i), "$i")
        }
        val withFallback = resolved(engineSupportsScheme = false, fallbackUrl = "https://fb.example")
        for (i in forcedContexts(input(withFallback, globalMode = AppLinkMode.NEVER))) {
            assertEquals(AppLinkDecision.LoadFallback("https://fb.example"), AppLinkClassifier.classify(i), "$i")
        }
    }

    @Test
    fun `a neverOpen rule is honoured in a forced-prompt context`() {
        val rule = AppLinkRule(AppLinkRuleDecision.NEVER_OPEN, "host:example.com", null)
        for (mode in AppLinkMode.entries) {
            val base = input(resolved(engineSupportsScheme = true), matchingRule = rule, globalMode = mode)
            for (i in forcedContexts(base)) {
                assertEquals(AppLinkDecision.AllowEngine, AppLinkClassifier.classify(i), "$i")
            }
        }
    }

    @Test
    fun `an alwaysOpen exception under never is asked about in a forced-prompt context`() {
        // Outside these contexts the rule beats the mode and launches. Here the launch becomes a
        // question, but the mode must not refuse the site exception outright.
        val rule = AppLinkRule(AppLinkRuleDecision.ALWAYS_OPEN, "host:example.com", "com.example.app")
        for (engineSupported in listOf(true, false)) {
            val base = input(
                resolved(engineSupportsScheme = engineSupported),
                matchingRule = rule,
                globalMode = AppLinkMode.NEVER,
            )
            val kind = if (engineSupported) AppLinkPromptKind.BANNER else AppLinkPromptKind.MODAL
            for (i in forcedContexts(base)) {
                assertEquals(
                    AppLinkDecision.Prompt(kind, canRemember = false, isMarketplace = false),
                    AppLinkClassifier.classify(i),
                    "$i",
                )
            }
        }
    }

    @Test
    fun `a suppression is honoured in a forced-prompt context`() {
        for (i in forcedContexts(input(resolved(engineSupportsScheme = true), suppressionHit = true))) {
            assertEquals(AppLinkDecision.AllowEngine, AppLinkClassifier.classify(i), "$i")
        }
    }

    @Test
    fun `ask mode still prompts in a forced-prompt context`() {
        for (i in forcedContexts(input(resolved(engineSupportsScheme = true), globalMode = AppLinkMode.ASK))) {
            assertEquals(
                AppLinkDecision.Prompt(AppLinkPromptKind.BANNER, canRemember = false, isMarketplace = false),
                AppLinkClassifier.classify(i),
                "$i",
            )
        }
    }

    @Test
    fun `a sign-in callback is asked about under never in a forced-prompt context`() {
        // The auth carve-out exempts a return to the calling app from the mode; a forced-prompt
        // context only downgrades its launch to a question. Refusing it silently would strand the
        // sign-in.
        val callback = input(
            resolved(engineSupportsScheme = false),
            globalMode = AppLinkMode.NEVER,
            isAuthenticationCallback = true,
        )
        for (i in forcedContexts(callback)) {
            assertEquals(
                AppLinkDecision.Prompt(AppLinkPromptKind.MODAL, canRemember = false, isMarketplace = false),
                AppLinkClassifier.classify(i),
                "$i",
            )
        }
    }

    @Test
    fun `a neverOpen rule still beats a sign-in callback in a forced-prompt context`() {
        val rule = AppLinkRule(AppLinkRuleDecision.NEVER_OPEN, "host:example.com", null)
        val callback = input(
            resolved(engineSupportsScheme = false),
            matchingRule = rule,
            globalMode = AppLinkMode.NEVER,
            isAuthenticationCallback = true,
        )
        for (i in forcedContexts(callback)) {
            assertEquals(AppLinkDecision.DenyKeepPage, AppLinkClassifier.classify(i), "$i")
        }
    }

    // (helpers above build ResolvedAppLink/ClassifierInput.)

    @Test
    fun missingSessionNeverAutoLaunches() {
        // Engine-supported → allow the page; unsupported → deny (or fallback).
        assertEquals(
            AppLinkDecision.AllowEngine,
            AppLinkClassifier.classify(
                input(resolved(engineSupportsScheme = true), missingSession = true, globalMode = AppLinkMode.ALWAYS),
            ),
        )
        assertEquals(
            AppLinkDecision.DenyKeepPage,
            AppLinkClassifier.classify(
                input(resolved(engineSupportsScheme = false), missingSession = true, globalMode = AppLinkMode.ALWAYS),
            ),
        )
    }

    // ---- §2.4 step 5: suppression ----

    @Test
    fun suppressionHitNeverLaunchesEngineSupported() {
        val d = AppLinkClassifier.classify(
            input(resolved(engineSupportsScheme = true), suppressionHit = true, globalMode = AppLinkMode.ALWAYS),
        )
        assertEquals(AppLinkDecision.AllowEngine, d)
    }

    @Test
    fun suppressionHitUnsupportedUsesFallbackOnly() {
        val d = AppLinkClassifier.classify(
            input(
                resolved(engineSupportsScheme = false, fallbackUrl = "https://fb.example"),
                suppressionHit = true,
                globalMode = AppLinkMode.ALWAYS,
            ),
        )
        assertEquals(AppLinkDecision.LoadFallback("https://fb.example"), d)
    }

    // ---- §2.4 step 6: remembered rules ----

    @Test
    fun alwaysOpenRuleAutoLaunchesWithExpectedPackage() {
        val d = AppLinkClassifier.classify(
            input(
                resolved(engineSupportsScheme = true),
                matchingRule = AppLinkRule(AppLinkRuleDecision.ALWAYS_OPEN, "host:example.com", "com.example.app"),
                globalMode = AppLinkMode.ASK,
            ),
        )
        assertEquals(AppLinkDecision.AutoLaunch(expectedPackage = "com.example.app"), d)
    }

    @Test
    fun neverOpenRuleFollowsNeverRow() {
        val d = AppLinkClassifier.classify(
            input(
                resolved(engineSupportsScheme = false),
                matchingRule = AppLinkRule(AppLinkRuleDecision.NEVER_OPEN, "host:example.com", null),
                globalMode = AppLinkMode.ALWAYS,
            ),
        )
        assertEquals(AppLinkDecision.DenyKeepPage, d)
    }

    @Test
    fun ambiguousResolutionCannotBeRemembered() {
        val d = AppLinkClassifier.classify(
            input(resolved(engineSupportsScheme = true, isAmbiguous = true), globalMode = AppLinkMode.ASK),
        )
        assertEquals(
            AppLinkDecision.Prompt(AppLinkPromptKind.BANNER, canRemember = false, isMarketplace = false),
            d,
        )
    }
}

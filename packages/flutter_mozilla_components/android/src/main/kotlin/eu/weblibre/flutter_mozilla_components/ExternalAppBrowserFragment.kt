/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.Gravity
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageButton
import android.widget.ImageView
import android.widget.PopupWindow
import androidx.annotation.CallSuper
import androidx.lifecycle.lifecycleScope
import com.google.android.material.color.MaterialColors
import com.google.android.material.materialswitch.MaterialSwitch
import com.mikepenz.iconics.IconicsDrawable
import com.mikepenz.iconics.typeface.IIcon
import com.mikepenz.iconics.typeface.library.community.material.CommunityMaterial
import com.mikepenz.iconics.utils.colorInt
import com.mikepenz.iconics.utils.sizeDp
import eu.weblibre.flutter_mozilla_components.activities.ExternalAppBrowserActivity
import eu.weblibre.flutter_mozilla_components.feature.BlockedNavigationNoticeFeature
import eu.weblibre.flutter_mozilla_components.feature.ContainerCustomTabWindowFeature
import eu.weblibre.flutter_mozilla_components.feature.PwaWindowFeature
import eu.weblibre.flutter_mozilla_components.feature.WebAppWindowFeature
import eu.weblibre.flutter_mozilla_components.widget.CustomTabToolbar
import eu.weblibre.flutter_mozilla_components.widget.CustomTabToolbarFeature
import mozilla.components.feature.contextmenu.ContextMenuCandidate
import mozilla.components.feature.contextmenu.ContextMenuFeature
import mozilla.components.browser.state.selector.findCustomTab
import mozilla.components.browser.state.state.ExternalAppType
import mozilla.components.concept.engine.EngineView
import mozilla.components.feature.pwa.feature.ManifestUpdateFeature
import mozilla.components.feature.pwa.feature.WebAppContentFeature
import mozilla.components.feature.pwa.feature.WebAppHideToolbarFeature
import mozilla.components.feature.pwa.feature.WebAppSiteControlsFeature
import mozilla.components.support.base.feature.LifecycleAwareFeature
import mozilla.components.support.base.feature.UserInteractionHandler
import mozilla.components.support.base.feature.ViewBoundFeatureWrapper
import mozilla.components.support.base.log.logger.Logger
import mozilla.components.support.ktx.android.arch.lifecycle.addObservers

/**
 * Fragment used for browsing the web within external apps (Custom Tabs and PWAs).
 * Extends [BaseBrowserFragment] with Custom Tab toolbar features and PWA support.
 */
class ExternalAppBrowserFragment : BaseBrowserFragment(), UserInteractionHandler {

    private val customTabsToolbarFeature = ViewBoundFeatureWrapper<CustomTabToolbarFeature>()
    private val contextMenuFeature = ViewBoundFeatureWrapper<ContextMenuFeature>()
    private val hideToolbarFeature = ViewBoundFeatureWrapper<WebAppHideToolbarFeature>()
    private val windowFeature = ViewBoundFeatureWrapper<LifecycleAwareFeature>()
    private val blockedNavigationNoticeFeature =
        ViewBoundFeatureWrapper<BlockedNavigationNoticeFeature>()

    private var customTabToolbar: CustomTabToolbar? = null

    /** The view this fragment created, as handed to `externalAppEngineView`. */
    private var ownEngineView: EngineView? = null
    private var activePopup: PopupWindow? = null
    private var fixedToolbarVisible = false

    override val shouldStartBrowserHandlingScrollFeature: Boolean = false

    private val customTabSessionId: String?
        get() = arguments?.getString(CUSTOM_TAB_SESSION_ID_KEY)

    private val webAppManifestUrl: String?
        get() = arguments?.getString(WEB_APP_MANIFEST_URL_KEY)

    override fun createEngine(components: Components): EngineView {
        return components.core.engine.createView(requireContext()).apply {
            selectionActionDelegate = components.selectionAction
        }.also { engineView ->
            components.externalAppEngineView = engineView
            ownEngineView = engineView
        }
    }

    @Suppress("LongMethod")
    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
    }

    /**
     * Installs the custom-tab features once components exist.
     *
     * This used to be its own `view.post` that returned silently when
     * components were not up yet, so a window shown during a cold headless
     * launch got none of them. The base class owns the wait now.
     */
    override fun onComponentsAvailable(view: View) {
        val sessionId = customTabSessionId ?: return
        initializeCustomTabFeatures(view, sessionId)
    }

    /**
     * Nothing can be shown in this window, so send the launch to the browser
     * rather than leaving a blank custom tab.
     */
    override fun onComponentsUnavailable() {
        (activity as? ExternalAppBrowserActivity)?.fallbackToMainActivityFromWindow()
    }

    private fun createContextMenuCandidates(view: View): List<ContextMenuCandidate> {
        return listOf(
            ContextMenuCandidate.createCopyLinkCandidate(requireContext(), view),
            ContextMenuCandidate.createShareLinkCandidate(requireContext()),
            ContextMenuCandidate.createSaveImageCandidate(
                requireContext(),
                components.useCases.contextMenuUseCases,
                downloadsLocation = {
                    DownloadLocationPreference.read(requireContext())
                },
            ),
            ContextMenuCandidate.createSaveVideoAudioCandidate(
                requireContext(),
                components.useCases.contextMenuUseCases,
                downloadsLocation = {
                    DownloadLocationPreference.read(requireContext())
                },
            ),
            ContextMenuCandidate.createCopyImageLocationCandidate(requireContext(), view),
        )
    }

    override fun onEngineSetupComplete() {
        val sessionId = customTabSessionId ?: return
        val store = components.core.store
        val customTab = store.state.findCustomTab(sessionId) ?: return
        val engineView = components.externalAppEngineView ?: return

        contextMenuFeature.set(
            feature = ContextMenuFeature(
                fragmentManager = parentFragmentManager,
                store = store,
                candidates = createContextMenuCandidates(requireView()),
                engineView = engineView,
                useCases = components.useCases.contextMenuUseCases,
                tabId = sessionId,
            ),
            owner = this,
            view = requireView(),
        )

        val isPwaOrTwa = customTab.config.externalAppType == ExternalAppType.PROGRESSIVE_WEB_APP ||
            customTab.config.externalAppType == ExternalAppType.TRUSTED_WEB_ACTIVITY

        if (!isPwaOrTwa) {
            setupCustomTabToolbar(sessionId)
        }

        resetExternalDynamicToolbar()
    }

    private fun setupCustomTabToolbar(sessionId: String) {
        val view = requireView()

        if (customTabToolbar != null) {
            setFixedToolbarVisible(true)
            return
        }

        val toolbar = CustomTabToolbar(requireContext()).apply {
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT
            )
        }
        customTabToolbar = toolbar

        binding.customTabAppBar.apply {
            removeAllViews()
            addView(toolbar)
            addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
                updateBrowserContentMargins()
            }
            visibility = View.VISIBLE
        }

        toolbar.onCloseListener = {
            requireActivity().finishAndRemoveTask()
        }
        toolbar.onShareListener = {
            shareCurrentUrl(sessionId)
        }
        toolbar.onOpenInBrowserListener = {
            openInBrowser(sessionId)
        }
        toolbar.onMenuListener = {
            showCustomTabMenu(sessionId)
        }

        customTabsToolbarFeature.set(
            feature = CustomTabToolbarFeature(
                store = components.core.store,
                toolbar = toolbar,
                sessionId = sessionId,
                window = requireActivity().window
            ),
            owner = this,
            view = view
        )

        setFixedToolbarVisible(true)
    }

    private fun setFixedToolbarVisible(visible: Boolean) {
        fixedToolbarVisible = visible
        binding.customTabAppBar.visibility = if (visible) View.VISIBLE else View.GONE
        resetExternalDynamicToolbar()
        updateBrowserContentMargins()

        if (visible) {
            binding.customTabAppBar.post { updateBrowserContentMargins() }
        }
    }

    private fun updateBrowserContentMargins() {
        val toolbarHeight = if (fixedToolbarVisible) binding.customTabAppBar.height else 0
        val layoutParams = binding.browserContent.layoutParams as ViewGroup.MarginLayoutParams
        if (layoutParams.topMargin == toolbarHeight && layoutParams.bottomMargin == 0) {
            return
        }

        layoutParams.topMargin = toolbarHeight
        layoutParams.bottomMargin = 0
        binding.browserContent.layoutParams = layoutParams
    }

    private fun resetExternalDynamicToolbar() {
        components.externalAppEngineView?.apply {
            setDynamicToolbarMaxHeight(0)
            setVerticalClipping(0)
        }
    }

    private fun showCustomTabMenu(sessionId: String) {
        val toolbar = customTabToolbar ?: return
        val store = components.core.store
        val customTab = store.state.findCustomTab(sessionId) ?: return
        val anchorView = toolbar.getMenuButton()

        val menuView = LayoutInflater.from(requireContext())
            .inflate(R.layout.custom_tab_menu, null)

        val popup = PopupWindow(
            menuView,
            android.view.ViewGroup.LayoutParams.WRAP_CONTENT,
            android.view.ViewGroup.LayoutParams.WRAP_CONTENT,
            true
        ).apply {
            elevation = 10f
            isOutsideTouchable = true
        }
        activePopup = popup

        val iconColor = MaterialColors.getColor(anchorView, com.google.android.material.R.attr.colorOnSurfaceVariant)
        val disabledColor = MaterialColors.getColor(anchorView, com.google.android.material.R.attr.colorOutline)

        // Navigation row icons
        val canGoBack = customTab.content.canGoBack
        val canGoForward = customTab.content.canGoForward

        val backBtn = menuView.findViewById<ImageButton>(R.id.menuBack)
        val forwardBtn = menuView.findViewById<ImageButton>(R.id.menuForward)

        backBtn.setImageDrawable(mdiIcon(CommunityMaterial.Icon.cmd_arrow_left, 22, if (canGoBack) iconColor else disabledColor))
        backBtn.isEnabled = canGoBack
        backBtn.alpha = if (canGoBack) 1.0f else 0.38f
        backBtn.setOnClickListener {
            components.useCases.sessionUseCases.goBack(sessionId)
            popup.dismiss()
        }

        forwardBtn.setImageDrawable(mdiIcon(CommunityMaterial.Icon.cmd_arrow_right, 22, if (canGoForward) iconColor else disabledColor))
        forwardBtn.isEnabled = canGoForward
        forwardBtn.alpha = if (canGoForward) 1.0f else 0.38f
        forwardBtn.setOnClickListener {
            components.useCases.sessionUseCases.goForward(sessionId)
            popup.dismiss()
        }

        // Menu item icons
        menuView.findViewById<ImageView>(R.id.menuRefreshIcon)
            .setImageDrawable(mdiIcon(CommunityMaterial.Icon3.cmd_refresh, 24, iconColor))
        menuView.findViewById<ImageView>(R.id.menuShareIcon)
            .setImageDrawable(mdiIcon(CommunityMaterial.Icon3.cmd_share_variant, 24, iconColor))
        menuView.findViewById<ImageView>(R.id.menuDesktopIcon)
            .setImageDrawable(mdiIcon(CommunityMaterial.Icon3.cmd_monitor, 24, iconColor))
        menuView.findViewById<ImageView>(R.id.menuOpenInBrowserIcon)
            .setImageDrawable(mdiIcon(CommunityMaterial.Icon3.cmd_open_in_new, 24, iconColor))

        // Refresh
        menuView.findViewById<View>(R.id.menuRefresh).setOnClickListener {
            components.useCases.sessionUseCases.reload(sessionId)
            popup.dismiss()
        }

        // Share
        menuView.findViewById<View>(R.id.menuShare).setOnClickListener {
            shareCurrentUrl(sessionId)
            popup.dismiss()
        }

        // Desktop site toggle
        val isDesktop = customTab.content.desktopMode
        val desktopSwitch = menuView.findViewById<MaterialSwitch>(R.id.menuDesktopSwitch)
        desktopSwitch.isChecked = isDesktop
        val desktopRow = menuView.findViewById<View>(R.id.menuDesktopSite)
        desktopRow.setOnClickListener {
            val newState = !desktopSwitch.isChecked
            components.useCases.sessionUseCases.requestDesktopSite(newState, sessionId)
            popup.dismiss()
        }
        desktopSwitch.setOnCheckedChangeListener { _, isChecked ->
            components.useCases.sessionUseCases.requestDesktopSite(isChecked, sessionId)
            popup.dismiss()
        }

        // Open in browser
        menuView.findViewById<View>(R.id.menuOpenInBrowser).setOnClickListener {
            openInBrowser(sessionId)
            popup.dismiss()
        }

        popup.showAsDropDown(anchorView, 0, 0, Gravity.END)
    }

    private fun mdiIcon(icon: IIcon, sizeDp: Int, color: Int): IconicsDrawable {
        return IconicsDrawable(requireContext(), icon).apply {
            this.sizeDp = sizeDp
            this.colorInt = color
        }
    }

    private fun openInBrowser(sessionId: String) {
        val activity = requireActivity()
        val store = components.core.store
        val customTab = store.state.findCustomTab(sessionId) ?: return
        val url = customTab.content.url
        val isPrivateCustomTab = customTab.content.private

        sessionFeature?.get()?.release()

        // Send ACTION_VIEW intent with URL to MainActivity so Flutter shows the Open URL dialog
        activity.startActivity(browserViewIntent(activity, url, isPrivateCustomTab))

        // Remove the custom tab session (don't migrate it)
        components.useCases.customTabsUseCases.remove(sessionId)

        activity.finishAndRemoveTask()
    }

    /**
     * Opens [url] in the browser as a link from outside: as the settings for
     * those say (the Open Link sheet with Prompt, a private tab with Private),
     * and privately when [private].
     *
     * Without [containerMode], a bare `VIEW` opens in no container. With
     * `use-selected`, a site assigned to a container opens there (the Flutter
     * side's `IntentContainerMode`).
     */
    private fun browserViewIntent(
        context: Context,
        url: String,
        private: Boolean,
        containerMode: String? = null,
    ) = Intent(Intent.ACTION_VIEW, android.net.Uri.parse(url)).apply {
        setClassName(context, "eu.weblibre.gecko.MainActivity")
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        putExtra(PRIVATE_BROWSING_MODE, private)
        containerMode?.let { putExtra(PwaConstants.EXTRA_SHORTCUT_CONTAINER_MODE, it) }
    }

    private fun shareCurrentUrl(sessionId: String) {
        val store = components.core.store
        store.state.findCustomTab(sessionId)?.let { tab ->
            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, tab.content.url)
                putExtra(Intent.EXTRA_SUBJECT, tab.content.title)
                // Use NEW_DOCUMENT + MULTIPLE_TASK so the receiving app opens
                // in its own task rather than inside WebLibre's recents entry.
                flags = Intent.FLAG_ACTIVITY_NEW_DOCUMENT or Intent.FLAG_ACTIVITY_MULTIPLE_TASK
            }
            startActivity(Intent.createChooser(shareIntent, null))
        }
    }

    private fun initializeCustomTabFeatures(view: View, sessionId: String) {
        val activity = requireActivity()
        val store = components.core.store
        val customTab = store.state.findCustomTab(sessionId) ?: return

        resetExternalDynamicToolbar()

        val manifest = webAppManifestUrl?.ifEmpty { null }?.let { url ->
            components.core.webAppManifestStorage.getManifestCache(url)
        } ?: customTab.content.webAppManifest

        val isPwaOrTwa = customTab.config.externalAppType == ExternalAppType.PROGRESSIVE_WEB_APP ||
            customTab.config.externalAppType == ExternalAppType.TRUSTED_WEB_ACTIVITY

        windowFeature.set(
            feature = if (isPwaOrTwa) {
                PwaWindowFeature(
                    store = store,
                    loadUrlUseCase = components.useCases.sessionUseCases.loadUrl,
                    sessionId = sessionId,
                )
            } else {
                ContainerCustomTabWindowFeature(
                    activity = activity,
                    components = components,
                    sessionId = sessionId,
                    isPopupWindow = activity.intent
                        ?.getBooleanExtra(ExternalAppBrowserActivity.EXTRA_POPUP_WINDOW, false) == true,
                )
            },
            owner = this,
            view = view,
        )

        // A page the container extension did not let load here: said in the
        // window, and offered to the browser, where the site's assignment
        // places it.
        blockedNavigationNoticeFeature.set(
            feature = BlockedNavigationNoticeFeature(
                rootView = view,
                sessionId = sessionId,
                openInBrowser = { url ->
                    val private = store.state.findCustomTab(sessionId)?.content?.private ?: false
                    activity.startActivity(
                        browserViewIntent(
                            activity,
                            url,
                            private,
                            PwaConstants.SHORTCUT_CONTAINER_MODE_USE_SELECTED,
                        ),
                    )
                },
            ),
            owner = this,
            view = view,
        )

        if (isPwaOrTwa) {
            hideToolbarFeature.set(
                feature = WebAppHideToolbarFeature(
                    store = store,
                    customTabsStore = components.core.customTabsStore,
                    tabId = sessionId,
                    manifest = manifest,
                    scope = viewLifecycleOwner.lifecycleScope,
                ) { toolbarVisible ->
                    Logger.debug("Custom tab toolbar visibility: $toolbarVisible")
                },
                owner = this,
                view = view,
            )
        }

        if (manifest != null) {
            activity.lifecycle.addObservers(
                // Not AC's WebAppActivityFeature, which downloads an icon.
                WebAppWindowFeature(
                    activity,
                    store,
                    sessionId,
                    manifest,
                ),
                WebAppContentFeature(
                    store = store,
                    tabId = sessionId,
                    manifest,
                ),
                ManifestUpdateFeature(
                    activity.applicationContext,
                    store,
                    components.core.webAppShortcutManager,
                    components.core.webAppManifestStorage,
                    sessionId,
                    manifest,
                ),
            )
            viewLifecycleOwner.lifecycle.addObserver(
                WebAppSiteControlsFeature(
                    activity.applicationContext,
                    store,
                    components.useCases.sessionUseCases.reload,
                    sessionId,
                    manifest,
                    notificationsDelegate = components.notificationsDelegate,
                ),
            )
        }
    }

    @Deprecated("Deprecated in Java")
    @CallSuper
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super<BaseBrowserFragment>.onActivityResult(requestCode, data, resultCode)
    }

    override fun onBackPressed(): Boolean {
        return super.onBackPressed()
    }

    /**
     * The profile lock came up over this window. Its panel covers the page,
     * but not the windows of their own the page's controls put up: the menu,
     * which can share the page, and the selection toolbar, which can copy
     * from it. Dialogs are hidden by the activity
     * (`ExternalAppBrowserActivity.onLockChanged`).
     */
    internal fun onWindowLocked() {
        activePopup?.dismiss()
        activePopup = null
        clearEngineSelection()
    }

    /**
     * Takes the page out of this fragment's view, for a replacement fragment
     * to show it: a page is shown in one view at a time, and the
     * replacement's view can come up before this one goes.
     */
    internal fun releaseSession() {
        sessionFeature.get()?.release()
    }

    override fun onDestroyView() {
        super.onDestroyView()
        activePopup?.dismiss()
        activePopup = null
        customTabToolbar = null
        // Same reason as the base cleanup: this can run before components
        // ever existed. Only this fragment's own view: a replacement's can
        // already be in place.
        GlobalComponents.components?.let { components ->
            if (components.externalAppEngineView === ownEngineView) {
                components.externalAppEngineView = null
            }
        }
        ownEngineView = null
    }

    companion object {
        private const val CUSTOM_TAB_SESSION_ID_KEY = "custom_tab_session_id"
        private const val WEB_APP_MANIFEST_URL_KEY = "web_app_manifest_url"
        private const val PRIVATE_BROWSING_MODE = "private_browsing_mode"

        fun create(
            customTabSessionId: String,
            webAppManifestUrl: String? = null,
        ) = ExternalAppBrowserFragment().apply {
            arguments = Bundle().apply {
                putSessionId(customTabSessionId)
                putString(CUSTOM_TAB_SESSION_ID_KEY, customTabSessionId)
                putString(WEB_APP_MANIFEST_URL_KEY, webAppManifestUrl)
            }
        }
    }
}

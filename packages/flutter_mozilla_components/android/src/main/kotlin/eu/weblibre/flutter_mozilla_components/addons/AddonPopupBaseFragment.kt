/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

package eu.weblibre.flutter_mozilla_components.addons

import android.content.Intent
import android.os.Bundle
import android.view.View
import androidx.fragment.app.Fragment
import eu.weblibre.flutter_mozilla_components.DownloadLocationPreference
import eu.weblibre.flutter_mozilla_components.GlobalComponents
import eu.weblibre.flutter_mozilla_components.feature.DownloadAppChooser
import eu.weblibre.flutter_mozilla_components.feature.uploadreview.UploadReviewFeature
import eu.weblibre.flutter_mozilla_components.services.DownloadService
import mozilla.components.browser.state.action.ContentAction
import mozilla.components.browser.state.action.CustomTabListAction
import mozilla.components.browser.state.state.CustomTabSessionState
import mozilla.components.browser.state.state.EngineState
import mozilla.components.browser.state.state.SessionState
import mozilla.components.browser.state.state.content.DownloadState
import mozilla.components.browser.state.state.createCustomTab
import mozilla.components.concept.engine.EngineSession
import mozilla.components.concept.engine.prompt.PromptRequest
import mozilla.components.concept.engine.window.WindowRequest
import mozilla.components.concept.fetch.Response
import mozilla.components.feature.downloads.DownloadsFeature
import mozilla.components.feature.downloads.manager.FetchDownloadManager
import mozilla.components.feature.prompts.PromptFeature
import mozilla.components.support.base.feature.UserInteractionHandler
import mozilla.components.support.base.feature.ViewBoundFeatureWrapper
import mozilla.components.support.utils.DefaultDownloadFileUtils

/**
 * Provides shared functionality to fragments for add-on popups and settings.
 *
 * Manages the engine session lifecycle by wrapping it in a custom tab registered in the
 * BrowserStore, enabling PromptFeature and DownloadsFeature to interact with the session.
 */
abstract class AddonPopupBaseFragment : Fragment(), EngineSession.Observer, UserInteractionHandler {
    private val promptsFeature = ViewBoundFeatureWrapper<PromptFeature>()
    private val downloadsFeature = ViewBoundFeatureWrapper<DownloadsFeature>()
    private val uploadReviewFeature = ViewBoundFeatureWrapper<UploadReviewFeature>()

    protected val components by lazy {
        requireNotNull(GlobalComponents.components) { "Components not initialized" }
    }

    protected var session: SessionState? = null
    protected var engineSession: EngineSession? = null

    /** Registered on [engineSession] from [initializeSession] until [onDestroyView]. */
    private var navigation: AddonSessionNavigation? = null
    private var canGoBack: Boolean = false

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        session?.let {
            promptsFeature.set(
                feature = PromptFeature(
                    fragment = this,
                    store = components.core.store,
                    customTabId = it.id,
                    fragmentManager = parentFragmentManager,
                    fileUploadsDirCleaner = components.core.newFileUploadsDirCleaner(),
                    tabsUseCases = components.useCases.tabsUseCases,
                    onNeedToRequestPermissions = { permissions ->
                        @Suppress("DEPRECATION")
                        requestPermissions(permissions, REQUEST_CODE_PROMPT_PERMISSIONS)
                    },
                ),
                owner = this,
                view = view,
            )

            // An add-on's file input gets the same review as a page's.
            uploadReviewFeature.set(
                feature = UploadReviewFeature(
                    store = components.core.store,
                    reviews = components.core.uploadReviews,
                    fragmentManager = childFragmentManager,
                    customTabId = it.id,
                    rootView = view,
                ),
                owner = this,
                view = view,
            )

            // Same chooser and external-manager gate as a browser tab, so a
            // download an add-on popup starts is routed like any other.
            val downloadAppChooser = DownloadAppChooser(
                components.profileApplicationContext,
                childFragmentManager,
            )
            downloadsFeature.set(
                feature = DownloadsFeature(
                    requireContext().applicationContext,
                    store = components.core.store,
                    useCases = components.useCases.downloadsUseCases,
                    fragmentManager = childFragmentManager,
                    tabId = it.id,
                    downloadFileUtils = DefaultDownloadFileUtils(
                        context = components.profileApplicationContext,
                        downloadLocation = {
                            DownloadLocationPreference.read(components.profileApplicationContext)
                        },
                    ),
                    downloadManager = FetchDownloadManager(
                        requireContext().applicationContext,
                        components.core.store,
                        DownloadService::class,
                        notificationsDelegate = components.notificationsDelegate,
                    ),
                    onNeedToRequestPermissions = { permissions ->
                        @Suppress("DEPRECATION")
                        requestPermissions(permissions, REQUEST_CODE_DOWNLOAD_PERMISSIONS)
                    },
                    shouldForwardToThirdParties = downloadAppChooser::shouldForwardToThirdParties,
                    customThirdPartyDownloadDialog = downloadAppChooser::show,
                    // The navigation cleanup hook; see BaseBrowserFragment.
                    dismissCustomFirstPartyDownloadDialog = downloadAppChooser::dismiss,
                ),
                owner = this,
                view = view,
            )
        }
    }

    override fun onStart() {
        super.onStart()
        engineSession?.register(this)
    }

    override fun onStop() {
        super.onStop()
        engineSession?.unregister(this)
    }

    override fun onDestroyView() {
        navigation?.let { engineSession?.unregister(it) }
        navigation = null
        engineSession?.close()
        session?.let {
            components.core.store.dispatch(CustomTabListAction.RemoveCustomTabAction(it.id))
        }
        super.onDestroyView()
    }

    override fun onPromptRequest(promptRequest: PromptRequest) {
        session?.let { session ->
            components.core.store.dispatch(
                ContentAction.UpdatePromptRequestAction(session.id, promptRequest),
            )
        }
    }

    /**
     * Gecko dismissed a prompt itself, for example because the page went away.
     * This session has no `EngineObserver` (it is added to the store already
     * linked), so this is what removes the prompt from the store, as
     * `EngineObserver.onPromptDismissed` does for a tab.
     */
    override fun onPromptDismissed(promptRequest: PromptRequest) {
        session?.let { session ->
            components.core.store.dispatch(
                ContentAction.ConsumePromptRequestAction(session.id, promptRequest),
            )
        }
    }

    override fun onExternalResource(
        url: String,
        fileName: String?,
        contentLength: Long?,
        contentType: String?,
        cookie: String?,
        userAgent: String?,
        isPrivate: Boolean,
        skipConfirmation: Boolean,
        openInApp: Boolean,
        response: Response?,
    ) {
        session?.let { session ->
            val fileSize = if (contentLength != null && contentLength < 0) null else contentLength
            val download = DownloadState(
                url,
                fileName,
                contentType,
                fileSize,
                0,
                DownloadState.Status.INITIATED,
                userAgent,
                // The eighth argument is `directoryPath`, so the bare
                // `Environment.DIRECTORY_DOWNLOADS` that stood here was a
                // relative "Download" rather than a location.
                DownloadLocationPreference.read(components.profileApplicationContext),
                private = isPrivate,
                skipConfirmation = skipConfirmation,
                openInApp = openInApp,
                response = response,
            )
            components.core.store.dispatch(
                ContentAction.UpdateDownloadAction(session.id, download),
            )
        }
    }

    override fun onWindowRequest(windowRequest: WindowRequest) {
        if (windowRequest.type == WindowRequest.Type.CLOSE) {
            activity?.onBackPressedDispatcher?.onBackPressed()
        } else {
            engineSession?.loadUrl(windowRequest.url)
        }
    }

    override fun onNavigationStateChange(canGoBack: Boolean?, canGoForward: Boolean?) {
        canGoBack?.let { this.canGoBack = it }
    }

    override fun onBackPressed(): Boolean {
        return if (canGoBack) {
            engineSession?.goBack()
            true
        } else {
            false
        }
    }

    protected fun initializeSession(fromEngineSession: EngineSession? = null) {
        navigation?.let { previous -> engineSession?.unregister(previous) }
        engineSession = fromEngineSession ?: components.core.engine.createSession()
        session = createCustomTab(
            url = "",
            source = SessionState.Source.Internal.CustomTab,
        ).copy(engineState = EngineState(engineSession))
        components.core.store.dispatch(
            CustomTabListAction.AddCustomTabAction(session as CustomTabSessionState)
        )
        // For the session's whole life, unlike this fragment's own registration
        // (onStart to onStop); see AddonSessionNavigation.
        navigation = AddonSessionNavigation(components.core.store, requireNotNull(session).id).also {
            engineSession?.register(it)
        }
    }

    /**
     * The file chooser and camera are started through this fragment
     * (`PromptFeature(fragment = this)`), so their results come back here and
     * nowhere else: without this, a file input in an add-on popup or settings
     * page never completes.
     */
    @Suppress("OVERRIDE_DEPRECATION", "DEPRECATION")
    final override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (promptsFeature.onActivityResult(requestCode, data, resultCode)) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    @Suppress("OVERRIDE_DEPRECATION")
    final override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<String>,
        grantResults: IntArray,
    ) {
        when (requestCode) {
            REQUEST_CODE_PROMPT_PERMISSIONS -> promptsFeature.get()?.onPermissionsResult(permissions, grantResults)
            REQUEST_CODE_DOWNLOAD_PERMISSIONS -> downloadsFeature.get()?.onPermissionsResult(permissions, grantResults)
        }
    }

    companion object {
        private const val REQUEST_CODE_PROMPT_PERMISSIONS = 1
        private const val REQUEST_CODE_DOWNLOAD_PERMISSIONS = 2
    }
}

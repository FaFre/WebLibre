/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature.uploadreview

import android.view.View
import androidx.fragment.app.FragmentManager
import com.google.android.material.snackbar.Snackbar
import eu.weblibre.flutter_mozilla_components.R
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import mozilla.components.browser.state.selector.findCustomTabOrSelectedTab
import mozilla.components.browser.state.store.BrowserStore
import mozilla.components.support.base.feature.LifecycleAwareFeature

/**
 * Shows the upload review of the tab a window displays: the selected tab in
 * the browser window ([customTabId] null, as AC's `PromptFeature` there), or
 * the window's own tab in a Custom Tab, web app or add-on popup.
 *
 * Losing the window does not cancel a review: when the window displays
 * another tab, or stops, the dialog goes and the review waits, and the window
 * that next displays the tab shows it again, as AC shows a pending prompt
 * again. A dialog restored with its window keeps its review; one whose review
 * no longer exists (the process died meanwhile) is closed.
 *
 * Copying and checking usually take a moment only, so the progress state
 * shows after [progressDelayMillis] only. A selection that Remove
 * automatically cleaned and the page accepted gets a short confirmation on
 * [rootView], as the app-link banner does.
 */
internal class UploadReviewFeature(
    private val store: BrowserStore,
    private val reviews: UploadReviews,
    private val fragmentManager: FragmentManager,
    private val customTabId: String?,
    private val rootView: View,
    private val progressDelayMillis: Long = PROGRESS_DELAY_MILLIS,
) : LifecycleAwareFeature {
    private var scope: CoroutineScope? = null

    /** The review to show: its id, and whether it is only preparing or finishing. */
    private data class Shown(val reviewId: String, val inProgress: Boolean)

    override fun start() {
        val scope = MainScope().also { scope = it }
        scope.launch {
            val shownTab = store.stateFlow.map { it.findCustomTabOrSelectedTab(customTabId)?.id }.distinctUntilChanged()
            combine(shownTab, reviews.state) { tabId, states -> tabId?.let(states::get) }
                .map { state ->
                    state?.let {
                        Shown(
                            it.reviewId,
                            it is UploadReviewState.Preparing || it is UploadReviewState.Finalizing,
                        )
                    }
                }
                .distinctUntilChanged()
                .collectLatest(::present)
        }
        scope.launch {
            reviews.confirmations.collect { confirmation ->
                if (confirmation.tabId == store.state.findCustomTabOrSelectedTab(customTabId)?.id) confirm(confirmation)
            }
        }
    }

    override fun stop() {
        scope?.cancel()
        scope = null
    }

    private suspend fun present(shown: Shown?) {
        val dialog = findDialog()
        if (shown == null) {
            // Not this window's review any more, or no review at all: the
            // dialog goes, the review (if any) waits.
            dialog?.dismissAllowingStateLoss()
            return
        }
        if (dialog != null && dialog.reviewId == shown.reviewId) {
            dialog.bind(reviews)
            return
        }
        // Cancelled, with the dialog not shown, when the state moves on first.
        if (shown.inProgress) delay(progressDelayMillis)
        dialog?.dismissAllowingStateLoss()
        if (fragmentManager.isStateSaved || fragmentManager.isDestroyed) return
        UploadReviewDialog.newInstance(shown.reviewId).also {
            it.showNow(fragmentManager, UploadReviewDialog.FRAGMENT_TAG)
            it.bind(reviews)
        }
    }

    private fun findDialog(): UploadReviewDialog? =
        fragmentManager.findFragmentByTag(UploadReviewDialog.FRAGMENT_TAG) as? UploadReviewDialog

    private fun confirm(confirmation: UploadConfirmation) {
        val text = rootView.resources.getQuantityString(
            R.plurals.weblibre_upload_review_removed_automatically,
            confirmation.cleanedCount,
            confirmation.cleanedCount,
        )
        Snackbar.make(rootView, text, Snackbar.LENGTH_SHORT).show()
    }

    companion object {
        /** About how long preparing may take before the window shows its progress. */
        const val PROGRESS_DELAY_MILLIS = 400L
    }
}

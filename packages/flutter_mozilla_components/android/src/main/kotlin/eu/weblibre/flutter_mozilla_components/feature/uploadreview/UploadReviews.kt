/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature.uploadreview

import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow

/** What a window needs of the upload reviews: what they are doing, and a way to answer them. */
interface UploadReviews {
    /** Each tab's review, by tab id. */
    val state: StateFlow<Map<String, UploadReviewState>>

    /** One event per selection Remove automatically cleaned and the page accepted. */
    val confirmations: SharedFlow<UploadConfirmation>

    /** The user's choice for [reviewId]; ignored once that review has ended. */
    fun decide(reviewId: String, decision: UploadDecision)
}

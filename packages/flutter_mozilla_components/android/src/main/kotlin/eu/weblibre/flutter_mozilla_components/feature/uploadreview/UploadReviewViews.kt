/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature.uploadreview

import android.content.Context
import android.util.AttributeSet
import android.view.View
import android.view.ViewGroup
import androidx.core.view.isGone
import androidx.core.widget.NestedScrollView
import eu.weblibre.flutter_mozilla_components.R
import kotlin.math.max
import kotlin.math.min

/**
 * One EXIF field in the upload review's list: its name (the first child) at
 * the start of the line and its value (the second) at the end, on one
 * baseline. When both don't fit, the name keeps its width as long as the
 * value still gets half the line, and both wrap.
 *
 * A `TableLayout` shrinks its columns by equal shares, which starves a short
 * name next to a long value, and weights in a `LinearLayout` split the line
 * the same way for every row.
 */
class UploadReviewFieldRow @JvmOverloads constructor(context: Context, attrs: AttributeSet? = null) :
    ViewGroup(context, attrs) {
    private val gap = resources.getDimensionPixelSize(R.dimen.weblibre_upload_review_field_gap)

    private val name: View get() = getChildAt(0)
    private val value: View get() = getChildAt(1)

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val width = MeasureSpec.getSize(widthMeasureSpec)
        val inner = width - paddingLeft - paddingRight
        measureLine(name, inner)
        if (!value.isGone) {
            measureLine(value, inner)
            if (name.measuredWidth + gap + value.measuredWidth > inner) {
                val valueWidth = min(value.measuredWidth, max(inner - gap - name.measuredWidth, (inner - gap) / 2))
                measureLine(value, valueWidth)
                measureLine(name, inner - gap - value.measuredWidth)
            }
        }
        val baseline = sharedBaseline()
        val content = shown().maxOf { baseline - it.baseline + it.measuredHeight }
        setMeasuredDimension(width, max(suggestedMinimumHeight, content + paddingTop + paddingBottom))
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        val rtl = layoutDirection == LAYOUT_DIRECTION_RTL
        val baseline = sharedBaseline()
        // The line's content, centered in a row taller than it (its minimum height).
        val content = shown().maxOf { baseline - it.baseline + it.measuredHeight }
        val top = paddingTop + max(0, (b - t - paddingTop - paddingBottom - content) / 2)
        for (child in shown()) {
            val atStart = child === name
            val left = if (atStart != rtl) paddingLeft else r - l - paddingRight - child.measuredWidth
            val childTop = top + baseline - child.baseline
            child.layout(left, childTop, left + child.measuredWidth, childTop + child.measuredHeight)
        }
    }

    private fun shown() = listOf(name, value).filterNot { it.isGone }

    private fun sharedBaseline() = shown().maxOf { max(0, it.baseline) }

    private fun measureLine(child: View, width: Int) = child.measure(
        MeasureSpec.makeMeasureSpec(max(0, width), MeasureSpec.AT_MOST),
        MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED),
    )
}

/** The upload review's list of other EXIF fields: at most [R.dimen.weblibre_upload_review_fields_max_height] tall, scrolling beyond. */
class UploadReviewFieldList @JvmOverloads constructor(context: Context, attrs: AttributeSet? = null) :
    NestedScrollView(context, attrs) {
    private val maxHeight = resources.getDimensionPixelSize(R.dimen.weblibre_upload_review_fields_max_height)

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val limit = when (MeasureSpec.getMode(heightMeasureSpec)) {
            MeasureSpec.UNSPECIFIED -> maxHeight
            else -> min(maxHeight, MeasureSpec.getSize(heightMeasureSpec))
        }
        val mode = if (MeasureSpec.getMode(heightMeasureSpec) == MeasureSpec.EXACTLY) MeasureSpec.EXACTLY else MeasureSpec.AT_MOST
        super.onMeasure(widthMeasureSpec, MeasureSpec.makeMeasureSpec(limit, mode))
    }
}

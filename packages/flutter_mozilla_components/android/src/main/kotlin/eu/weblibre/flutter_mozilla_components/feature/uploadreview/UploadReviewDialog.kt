/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature.uploadreview

import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.app.Dialog
import android.content.DialogInterface
import android.content.res.ColorStateList
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.graphics.Rect
import android.os.Build
import android.os.Bundle
import android.text.SpannableString
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.view.LayoutInflater
import android.view.MotionEvent
import android.view.TouchDelegate
import android.view.VelocityTracker
import android.view.View
import android.view.ViewConfiguration
import android.view.ViewGroup
import android.view.Window
import android.view.WindowManager.LayoutParams.FLAG_SECURE
import android.view.animation.PathInterpolator
import android.widget.TextView
import androidx.appcompat.app.AppCompatDialogFragment
import androidx.core.animation.doOnEnd
import androidx.core.view.AccessibilityDelegateCompat
import androidx.core.view.ViewCompat
import androidx.core.view.accessibility.AccessibilityNodeInfoCompat
import androidx.core.view.accessibility.AccessibilityNodeInfoCompat.AccessibilityActionCompat
import androidx.core.view.isVisible
import androidx.core.view.marginEnd
import androidx.core.view.marginStart
import androidx.core.view.updateLayoutParams
import androidx.core.widget.TextViewCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import com.google.android.material.color.MaterialColors
import eu.weblibre.flutter_mozilla_components.R
import eu.weblibre.flutter_mozilla_components.databinding.DialogUploadReviewBinding
import eu.weblibre.flutter_mozilla_components.databinding.ItemUploadReviewFieldBinding
import eu.weblibre.flutter_mozilla_components.databinding.ItemUploadReviewFileBinding
import eu.weblibre.flutter_mozilla_components.databinding.ItemUploadReviewGroupBinding
import eu.weblibre.flutter_mozilla_components.feature.PromptSheet
import eu.weblibre.flutter_mozilla_components.feature.uploadreview.UploadReviewText.GroupKind
import eu.weblibre.image_metadata.InspectionStatus
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * One review, shown by the window that displays its tab ([UploadReviewFeature]).
 *
 * Its arguments carry only the review's id; what it shows comes from the
 * coordinator's memory. So a dialog restored with its host after a rotation
 * finds its review again, and one restored after the process died finds
 * nothing and is closed by the feature. Its window takes the host window's
 * `FLAG_SECURE` before anything is shown in it: a private tab's activity
 * window has it, and a dialog's window does not inherit it.
 *
 * Every button only answers the coordinator; the dialog closes when the
 * review leaves the coordinator's state. Back, and dragging the sheet down by
 * its header as the browser's own sheets are, mean Cancel; a tap outside does
 * nothing. The dialog never closes a review by being dismissed.
 */
class UploadReviewDialog : AppCompatDialogFragment() {
    val reviewId: String
        get() = requireNotNull(requireArguments().getString(KEY_REVIEW_ID))

    private var reviews: UploadReviews? = null
    private var observing: Job? = null
    private var binding: DialogUploadReviewBinding? = null

    /** Decoded once per dialog; null when a file has no preview. */
    private val previews = mutableMapOf<File, Bitmap?>()

    /** The files, by their place in the review, whose other EXIF fields the user opened. */
    private val expanded = mutableSetOf<Int>()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        savedInstanceState?.getIntegerArrayList(KEY_EXPANDED)?.let(expanded::addAll)
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putIntegerArrayList(KEY_EXPANDED, ArrayList(expanded))
    }

    /** Shows [reviews]' state for this dialog's review, as long as the dialog is started. */
    fun bind(reviews: UploadReviews) {
        if (this.reviews === reviews) return
        this.reviews = reviews
        observing?.cancel()
        observing = lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.STARTED) {
                reviews.state
                    .map { states -> states.values.firstOrNull { it.reviewId == reviewId } }
                    .distinctUntilChanged()
                    .collect(::render)
            }
        }
    }

    override fun onCreateDialog(savedInstanceState: Bundle?): Dialog {
        val dialog = Dialog(requireContext())
        dialog.requestWindowFeature(Window.FEATURE_NO_TITLE)
        dialog.setCanceledOnTouchOutside(false)
        // Before any content, the previews included, reaches the window.
        matchHostSecureFlag(dialog)

        val binding = DialogUploadReviewBinding.inflate(LayoutInflater.from(requireContext()))
        this.binding = binding
        binding.remove.setOnClickListener { decide(UploadDecision.REMOVE_METADATA) }
        binding.useOriginals.setOnClickListener { decide(UploadDecision.USE_ORIGINALS) }
        binding.cancel.setOnClickListener { decide(UploadDecision.CANCEL) }
        dragDownToCancel(binding.header, binding.root)
        dialog.addContentView(
            binding.root,
            ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT),
        )
        return dialog
    }

    override fun onStart() {
        super.onStart()
        dialog?.let {
            matchHostSecureFlag(it)
            PromptSheet.apply(it)
        }
    }

    override fun onDestroy() {
        binding = null
        super.onDestroy()
    }

    /** Back. */
    override fun onCancel(dialog: DialogInterface) {
        super.onCancel(dialog)
        decide(UploadDecision.CANCEL)
    }

    private fun decide(decision: UploadDecision) {
        val reviews = reviews
        if (reviews == null) {
            // Restored before anything bound it: nothing to answer.
            dismissAllowingStateLoss()
            return
        }
        reviews.decide(reviewId, decision)
    }

    /**
     * Dragging [sheet] down by [handle] moves it with the finger; let go past
     * a quarter of its height, or flung down, it slides out and the review is
     * cancelled, as Back cancels it. Otherwise it slides back. Only the header
     * takes the drag, so the file list keeps its own scrolling.
     */
    @SuppressLint("ClickableViewAccessibility") // Not a tap target: Back and Cancel do the same for every user.
    private fun dragDownToCancel(handle: View, sheet: View) {
        val configuration = ViewConfiguration.get(handle.context)
        var startY = 0f
        var dragging = false
        var velocity: VelocityTracker? = null
        handle.setOnTouchListener { _, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    sheet.animate().cancel()
                    startY = event.rawY - sheet.translationY
                    dragging = sheet.translationY > 0f
                    velocity?.recycle()
                    velocity = VelocityTracker.obtain().apply { addOnScreen(event) }
                }
                MotionEvent.ACTION_MOVE -> {
                    velocity?.addOnScreen(event)
                    val distance = event.rawY - startY
                    if (!dragging && distance > configuration.scaledTouchSlop) {
                        dragging = true
                        startY += configuration.scaledTouchSlop
                    }
                    if (dragging) sheet.translationY = max(0f, event.rawY - startY)
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    val tracker = velocity
                    velocity = null
                    tracker?.addOnScreen(event)
                    tracker?.computeCurrentVelocity(1000)
                    val flung = (tracker?.yVelocity ?: 0f) > configuration.scaledMinimumFlingVelocity * FLING_FACTOR
                    tracker?.recycle()
                    val away = event.actionMasked == MotionEvent.ACTION_UP && dragging &&
                        (sheet.translationY > sheet.height / 4f || flung)
                    dragging = false
                    if (away) {
                        sheet.animate().translationY(sheet.height.toFloat()).withEndAction {
                            decide(UploadDecision.CANCEL)
                        }
                    } else {
                        sheet.animate().translationY(0f)
                    }
                }
            }
            true
        }
    }

    /**
     * Adds [event] in screen coordinates. The header moves with the sheet, so
     * in its own coordinates a finger dragging it stands still.
     */
    private fun VelocityTracker.addOnScreen(event: MotionEvent) {
        val onScreen = MotionEvent.obtain(event)
        onScreen.setLocation(event.rawX, event.rawY)
        addMovement(onScreen)
        onScreen.recycle()
    }

    private fun matchHostSecureFlag(dialog: Dialog) {
        val window = dialog.window ?: return
        val hostFlags = activity?.window?.attributes?.flags ?: 0
        if ((hostFlags and FLAG_SECURE) != 0) window.addFlags(FLAG_SECURE) else window.clearFlags(FLAG_SECURE)
    }

    private fun render(state: UploadReviewState?) {
        val binding = binding ?: return
        dialog?.let(::matchHostSecureFlag)
        when (state) {
            null -> dismissAllowingStateLoss()
            is UploadReviewState.Preparing, is UploadReviewState.Finalizing -> {
                binding.progress.isVisible = true
                binding.message.isVisible = false
                binding.scroll.isVisible = false
                showButtons(binding, emptySet(), leftOut = 0)
            }
            is UploadReviewState.Failed -> {
                binding.progress.isVisible = false
                binding.message.isVisible = true
                binding.message.setText(
                    when (state.failure) {
                        UploadFailure.NO_SPACE -> R.string.weblibre_upload_review_no_space
                        UploadFailure.NOT_PREPARED -> R.string.weblibre_upload_review_not_prepared
                    },
                )
                binding.scroll.isVisible = false
                showButtons(binding, emptySet(), leftOut = 0)
            }
            is UploadReviewState.AwaitingDecision -> {
                binding.progress.isVisible = false
                val found = state.files.any {
                    it.state == UploadFileState.HAS_METADATA || it.inspection.findings.isNotEmpty()
                }
                binding.message.isVisible = true
                binding.message.setText(
                    if (found) R.string.weblibre_upload_review_intro else R.string.weblibre_upload_review_intro_unchecked,
                )
                binding.scroll.isVisible = true
                showFiles(binding, state.files, state.choices)
                showButtons(binding, state.choices, leftOut = state.files.count { it.nameAfterRemoval == null })
            }
        }
    }

    private fun showButtons(binding: DialogUploadReviewBinding, choices: Set<UploadDecision>, leftOut: Int) {
        binding.remove.isVisible = UploadDecision.REMOVE_METADATA in choices
        binding.remove.text =
            if (leftOut > 0) {
                resources.getQuantityString(R.plurals.weblibre_upload_review_remove_leaving_out, leftOut, leftOut)
            } else {
                getString(R.string.weblibre_upload_review_remove)
            }
        binding.useOriginals.isVisible = UploadDecision.USE_ORIGINALS in choices
    }

    private fun showFiles(binding: DialogUploadReviewBinding, files: List<UploadReviewFile>, choices: Set<UploadDecision>) {
        val removable = UploadDecision.REMOVE_METADATA in choices
        val originals = UploadDecision.USE_ORIGINALS in choices
        val words = UploadReviewText(binding.root.context)
        val inflater = LayoutInflater.from(binding.root.context)
        binding.files.removeAllViews()
        files.forEachIndexed { index, file ->
            val card = ItemUploadReviewFileBinding.inflate(inflater, binding.files, true)
            card.name.text = file.originalName
            // What each offered choice does with the file: the name it gets,
            // or that it is left out.
            val newName = file.nameAfterRemoval
            val sentAs = file.originalSentAs
            card.renamed.isVisible = removable && newName != null && newName != file.originalName
            if (card.renamed.isVisible) {
                card.renamed.text = getString(R.string.weblibre_upload_review_removal_renamed, newName)
            }
            card.originalsRenamed.isVisible = originals && sentAs != null && sentAs != file.originalName
            if (card.originalsRenamed.isVisible) {
                card.originalsRenamed.text = getString(R.string.weblibre_upload_review_originals_renamed, sentAs)
            }
            val leftOutByRemoval = removable && newName == null
            val leftOutByOriginals = originals && sentAs == null
            val leftOut = when {
                leftOutByRemoval && leftOutByOriginals -> R.string.weblibre_upload_review_left_out_always
                leftOutByRemoval -> R.string.weblibre_upload_review_left_out
                leftOutByOriginals -> R.string.weblibre_upload_review_originals_left_out
                else -> null
            }
            card.leftOut.isVisible = leftOut != null
            leftOut?.let(card.leftOut::setText)
            showState(card, file, words)
            val groups = words.groups(file.inspection.findings)
            card.divider.isVisible = groups.isNotEmpty()
            for (group in groups) showGroup(card, group, index, inflater)
            showPreview(card, file)
        }
    }

    /** A clean file's or a non-image's note, or a warning for a file that couldn't be checked or cleaned. */
    private fun showState(card: ItemUploadReviewFileBinding, file: UploadReviewFile, words: UploadReviewText) {
        val text = words.state(file)
        val warning = file.state in WARNING_STATES
        card.note.isVisible = text != null && !warning
        card.state.isVisible = text != null && warning
        (if (warning) card.state else card.note).text = text
        if (warning) {
            TextViewCompat.setCompoundDrawablesRelativeWithIntrinsicBounds(
                card.state,
                R.drawable.weblibre_upload_review_ic_warning,
                0,
                0,
                0,
            )
            TextViewCompat.setCompoundDrawableTintList(
                card.state,
                ColorStateList.valueOf(MaterialColors.getColor(card.state, androidx.appcompat.R.attr.colorError)),
            )
        }
    }

    private fun showGroup(
        card: ItemUploadReviewFileBinding,
        group: UploadReviewText.Group,
        fileIndex: Int,
        inflater: LayoutInflater,
    ) {
        val row = ItemUploadReviewGroupBinding.inflate(inflater, card.groups, true)
        row.icon.setImageResource(
            when (group.kind) {
                GroupKind.LOCATION -> R.drawable.weblibre_upload_review_ic_location
                GroupKind.TIME -> R.drawable.weblibre_ic_schedule
                GroupKind.DEVICE -> R.drawable.weblibre_upload_review_ic_device
                GroupKind.IDENTIFIERS -> R.drawable.weblibre_upload_review_ic_identifiers
                GroupKind.OTHER -> R.drawable.weblibre_upload_review_ic_other
            },
        )
        row.title.text = group.title
        for (line in group.rows) row.rows.addView(valueText(line), row.rows.indexOfChild(row.more))
        group.more?.let {
            showMore(row, it, fileIndex, inflater)
            extendHitArea(card.content, row.more)
        }
    }

    /**
     * "N other EXIF fields" as the group's last line, with a chevron. That
     * line alone opens and closes the list of those fields below the group:
     * the lines above it (XMP metadata) are not in the list. The list's rows
     * are made when it first opens, so a large batch costs nothing until then.
     */
    private fun showMore(
        row: ItemUploadReviewGroupBinding,
        more: UploadReviewText.MoreFields,
        fileIndex: Int,
        inflater: LayoutInflater,
    ) {
        row.more.isVisible = true
        row.summary.text = more.summary
        fun fill() {
            if (row.fields.childCount > 0) return
            for (field in more.fields) {
                val line = ItemUploadReviewFieldBinding.inflate(inflater, row.fields, true)
                line.name.text = field.name
                line.value.text = field.value ?: getString(R.string.weblibre_upload_review_exif_empty)
                line.root.contentDescription = field.spoken
                ViewCompat.setScreenReaderFocusable(line.root, true)
            }
            for (text in listOfNotNull(more.notListed, more.unreferenced)) {
                val line = ItemUploadReviewFieldBinding.inflate(inflater, row.fields, true)
                line.name.text = text
                line.value.isVisible = false
                line.root.contentDescription = text
                ViewCompat.setScreenReaderFocusable(line.root, true)
            }
        }
        if (fileIndex in expanded) {
            fill()
            row.drawer.isVisible = true
            row.chevron.rotation = 180f
        }
        row.more.setOnClickListener {
            val open = fileIndex !in expanded
            if (open) {
                expanded += fileIndex
                fill()
            } else {
                expanded -= fileIndex
            }
            slide(row.drawer, open)
            row.chevron.animate().rotation(if (open) 180f else 0f).setDuration(shortAnimation()).start()
        }
        ViewCompat.setAccessibilityDelegate(
            row.more,
            object : AccessibilityDelegateCompat() {
                override fun onInitializeAccessibilityNodeInfo(host: View, info: AccessibilityNodeInfoCompat) {
                    super.onInitializeAccessibilityNodeInfo(host, info)
                    val label = if (fileIndex in expanded) {
                        R.string.weblibre_upload_review_hide_fields
                    } else {
                        R.string.weblibre_upload_review_show_fields
                    }
                    info.addAction(AccessibilityActionCompat(AccessibilityNodeInfoCompat.ACTION_CLICK, getString(label)))
                }
            },
        )
    }

    /** Opens or closes [drawer] by animating its height, from wherever a running slide left it. */
    private fun slide(drawer: View, open: Boolean) {
        (drawer.getTag(R.id.drawer) as? ValueAnimator)?.cancel()
        val from = if (drawer.isVisible) drawer.height else 0
        val to = if (open) {
            val width = (drawer.parent as View).width - drawer.marginStart - drawer.marginEnd
            drawer.measure(
                View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED),
            )
            drawer.measuredHeight
        } else {
            0
        }
        drawer.updateLayoutParams { height = from }
        drawer.isVisible = true
        val animator = ValueAnimator.ofInt(from, to).setDuration(shortAnimation())
        animator.interpolator = PathInterpolator(0.4f, 0f, 0.2f, 1f)
        animator.addUpdateListener {
            drawer.updateLayoutParams { height = it.animatedValue as Int }
        }
        animator.doOnEnd {
            drawer.setTag(R.id.drawer, null)
            drawer.updateLayoutParams { height = ViewGroup.LayoutParams.WRAP_CONTENT }
            if (!open) drawer.isVisible = false
        }
        drawer.setTag(R.id.drawer, animator)
        animator.start()
    }

    private fun shortAnimation() = resources.getInteger(android.R.integer.config_shortAnimTime).toLong()

    /**
     * Gives [target], a one-line toggle, a 48dp touch target without spacing
     * the lines apart: it reaches into the empty space below it (the card's
     * padding, or the gap above its open list) and only then into the line
     * above. [host] is the file's card, which takes those touches.
     */
    private fun extendHitArea(host: ViewGroup, target: View) {
        val minimum = dp(MIN_TOUCH_TARGET_DP)
        host.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            val area = Rect()
            target.getDrawingRect(area)
            host.offsetDescendantRectToMyCoords(target, area)
            val missing = max(0, minimum - area.height())
            val below = min(missing, max(0, host.height - area.bottom))
            area.bottom += below
            area.top -= missing - below
            host.touchDelegate = TouchDelegate(area, target)
        }
    }

    /**
     * One line of a group. A line with marked values ("Taken: " and the date)
     * shows its label muted and its values in full, so the eye goes to what
     * was found; a line without (XMP metadata) is all in full.
     */
    private fun valueText(line: CharSequence) = TextView(requireContext()).apply {
        TextViewCompat.setTextAppearance(this, bodyAppearance())
        val full = MaterialColors.getColor(this, com.google.android.material.R.attr.colorOnSurface)
        val values = (line as? Spanned)?.getSpans(0, line.length, UploadReviewText.Value::class.java).orEmpty()
        if (values.isEmpty()) {
            setTextColor(full)
            text = line
        } else {
            setTextColor(MaterialColors.getColor(this, com.google.android.material.R.attr.colorOnSurfaceVariant))
            text = SpannableString(line).apply {
                for (value in values) {
                    setSpan(ForegroundColorSpan(full), getSpanStart(value), getSpanEnd(value), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                }
            }
        }
        setPadding(0, dp(2), 0, 0)
    }

    private fun showPreview(row: ItemUploadReviewFileBinding, file: UploadReviewFile) {
        val staged = file.staged
        // Decoded in the browser's own process by Android's decoders: only an image our own walk read through, never
        // a format it doesn't parse (WebP, HEIF, GIF …) or one it found damaged.
        val image = file.inspection.status in PREVIEWED
        // The tile's icon: an image until its preview shows, a page for anything else.
        if (file.inspection.format != null) row.placeholder.setImageResource(R.drawable.weblibre_upload_review_ic_image)
        if (staged == null || !image) return
        row.preview.contentDescription = getString(R.string.weblibre_upload_review_preview, file.originalName)
        if (previews.containsKey(staged)) {
            previews[staged]?.let { showBitmap(row, it) }
            return
        }
        val size = dp(PREVIEW_DP)
        lifecycleScope.launch {
            val bitmap = withContext(Dispatchers.IO) { decodePreview(staged, size) }
            previews[staged] = bitmap
            if (bitmap != null && row.root.isAttachedToWindow) showBitmap(row, bitmap)
        }
    }

    /** The preview in place of the icon, which would show through a transparent image. */
    private fun showBitmap(row: ItemUploadReviewFileBinding, bitmap: Bitmap) {
        row.preview.setImageBitmap(bitmap)
        row.preview.isVisible = true
        row.placeholder.isVisible = false
    }

    private fun bodyAppearance() = resolveAppearance(com.google.android.material.R.attr.textAppearanceBodyMedium)

    private fun resolveAppearance(attr: Int): Int {
        val value = android.util.TypedValue()
        requireContext().theme.resolveAttribute(attr, value, true)
        return value.resourceId
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).roundToInt()

    companion object {
        const val FRAGMENT_TAG = "WEBLIBRE_UPLOAD_REVIEW"
        private const val KEY_REVIEW_ID = "review_id"
        private const val KEY_EXPANDED = "expanded"
        private const val PREVIEW_DP = 56
        private const val MIN_TOUCH_TARGET_DP = 48

        /** How much faster than the system's least fling a release must be to throw the sheet out. */
        private const val FLING_FACTOR = 8

        /** Inspections whose file gets a preview: a JPEG or PNG the walk read to its end. */
        private val PREVIEWED = setOf(InspectionStatus.CLEAN, InspectionStatus.HAS_METADATA)

        /** States whose line is a warning: the file couldn't be checked, or not cleaned. */
        private val WARNING_STATES = setOf(
            UploadFileState.UNSUPPORTED,
            UploadFileState.UNREADABLE,
            UploadFileState.MALFORMED,
            UploadFileState.TOO_LARGE,
            UploadFileState.CLEAN_FAILED,
        )

        fun newInstance(reviewId: String) = UploadReviewDialog().apply {
            arguments = Bundle().apply { putString(KEY_REVIEW_ID, reviewId) }
        }
    }
}

/** How much longer than its shorter side a preview's longer side may be. */
private const val MAX_PREVIEW_ASPECT = 4

/**
 * A small preview of [file] from its own image data, never its embedded
 * thumbnail (which may show the photo before it was cropped): its shorter
 * side at least [size], to fill the square tile it is cropped to, and its
 * longer side at most [MAX_PREVIEW_ASPECT] times that, so a panorama stays
 * small. Null when Android can't decode it.
 */
private fun decodePreview(file: File, size: Int): Bitmap? =
    try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(file)) { decoder, info, _ ->
                val scale = min(
                    size.toFloat() / min(info.size.width, info.size.height),
                    size.toFloat() * MAX_PREVIEW_ASPECT / max(info.size.width, info.size.height),
                )
                if (scale < 1f) {
                    decoder.setTargetSize(
                        max(1, (info.size.width * scale).roundToInt()),
                        max(1, (info.size.height * scale).roundToInt()),
                    )
                }
            }
        } else {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(file.path, bounds)
            var sample = 1
            while (min(bounds.outWidth, bounds.outHeight) / (sample * 2) >= size ||
                max(bounds.outWidth, bounds.outHeight) / sample > size * MAX_PREVIEW_ASPECT
            ) {
                sample *= 2
            }
            BitmapFactory.decodeFile(file.path, BitmapFactory.Options().apply { inSampleSize = sample })
        }
    } catch (e: Exception) {
        null
    }

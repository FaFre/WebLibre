/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature.uploadreview

import android.os.Bundle
import android.os.Looper
import android.os.SystemClock
import android.view.MotionEvent
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.view.View
import android.view.ViewConfiguration
import android.view.ViewGroup
import android.view.WindowManager.LayoutParams.FLAG_SECURE
import android.widget.Button
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.TextView
import androidx.core.view.isVisible
import androidx.fragment.app.FragmentActivity
import com.google.android.material.color.MaterialColors
import eu.weblibre.flutter_mozilla_components.R
import eu.weblibre.image_metadata.ExifField
import eu.weblibre.image_metadata.ExifNumber
import eu.weblibre.image_metadata.ExifValue
import eu.weblibre.image_metadata.Finding
import eu.weblibre.image_metadata.ImageFormat
import eu.weblibre.image_metadata.Inspection
import eu.weblibre.image_metadata.InspectionStatus
import eu.weblibre.image_metadata.PresenceKind
import eu.weblibre.image_metadata.TextField
import java.io.File
import java.time.Duration
import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.util.zip.CRC32
import java.util.zip.DeflaterOutputStream
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import mozilla.components.browser.state.action.TabListAction
import mozilla.components.browser.state.state.BrowserState
import mozilla.components.browser.state.state.createTab
import mozilla.components.browser.state.store.BrowserStore
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.android.controller.ActivityController
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

class UploadReviewTestActivity : FragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        setTheme(com.google.android.material.R.style.Theme_Material3_Light_NoActionBar)
        super.onCreate(savedInstanceState)
        setContentView(FrameLayout(this))
    }
}

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class UploadReviewFeatureTest {
    private class FakeReviews : UploadReviews {
        override val state = MutableStateFlow<Map<String, UploadReviewState>>(emptyMap())
        override val confirmations = MutableSharedFlow<UploadConfirmation>(extraBufferCapacity = 8)
        val decisions = mutableListOf<Pair<String, UploadDecision>>()

        override fun decide(reviewId: String, decision: UploadDecision) {
            decisions += reviewId to decision
        }
    }

    private val reviews = FakeReviews()
    private val store = BrowserStore(
        BrowserState(
            tabs = listOf(createTab("https://a.example", id = TAB_A), createTab("https://b.example", id = TAB_B)),
            selectedTabId = TAB_A,
        ),
    )
    private lateinit var controller: ActivityController<UploadReviewTestActivity>
    private lateinit var feature: UploadReviewFeature

    private val activity get() = controller.get()

    @Before
    fun setUp() {
        controller = Robolectric.buildActivity(UploadReviewTestActivity::class.java).setup()
        feature = newFeature()
        feature.start()
        settle()
    }

    @After
    fun tearDown() {
        feature.stop()
    }

    private fun newFeature(reviews: UploadReviews = this.reviews) = UploadReviewFeature(
        store = store,
        reviews = reviews,
        fragmentManager = activity.supportFragmentManager,
        customTabId = null,
        rootView = activity.findViewById<ViewGroup>(android.R.id.content).getChildAt(0),
    )

    private fun settle(millis: Long = 0) {
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(millis))
        shadowOf(Looper.getMainLooper()).idle()
    }

    private fun dialog(): UploadReviewDialog? =
        activity.supportFragmentManager.findFragmentByTag(UploadReviewDialog.FRAGMENT_TAG) as? UploadReviewDialog

    private fun showing() = dialog()?.dialog?.isShowing == true

    private fun dialogView(): View = dialog()!!.requireDialog().window!!.decorView

    private fun texts(view: View = dialogView()): List<String> = when {
        !view.isShown -> emptyList()
        view is TextView -> listOf(view.text.toString())
        view is ViewGroup -> (0 until view.childCount).flatMap { texts(view.getChildAt(it)) }
        else -> emptyList()
    }

    private fun button(id: Int): Button = dialogView().findViewById(id)

    private fun visibleButtons() = listOf(R.id.remove, R.id.use_originals, R.id.cancel).filter { button(it).isShown }

    private fun awaiting(vararg files: UploadReviewFile, choices: Set<UploadDecision> = ALL_CHOICES) =
        UploadReviewState.AwaitingDecision(REVIEW, files.toList(), choices)

    private fun photo(name: String = "IMG_1.jpg", after: String? = "image.jpg") = UploadReviewFile(
        originalName = name,
        state = UploadFileState.HAS_METADATA,
        inspection = Inspection(
            InspectionStatus.HAS_METADATA,
            ImageFormat.JPEG,
            listOf(Finding.Text(TextField.MAKE, "Example")),
        ),
        nameAfterRemoval = after,
        originalSentAs = name,
        staged = null,
    )

    private fun broken(name: String = "cut.jpg") = UploadReviewFile(
        originalName = name,
        state = UploadFileState.MALFORMED,
        inspection = Inspection(InspectionStatus.MALFORMED, ImageFormat.JPEG),
        nameAfterRemoval = null,
        originalSentAs = name,
        staged = null,
    )

    private fun publish(tab: String, state: UploadReviewState?) {
        reviews.state.value = if (state == null) emptyMap() else mapOf(tab to state)
        settle()
    }

    @Test
    fun `a review waiting for a decision shows its files, and each button answers it`() {
        publish(TAB_A, awaiting(photo(), broken()))

        assertTrue(showing())
        val shown = texts()
        assertTrue("Sent as image.jpg if metadata is removed" in shown, shown.toString())
        assertEquals(1, shown.count { it == "IMG_1.jpg" }, "the original name shows once")
        assertTrue("Camera maker: Example" in shown)
        assertTrue("Left out if metadata is removed" in shown)
        assertEquals("Remove metadata and continue without 1 file", button(R.id.remove).text.toString())
        assertEquals(listOf(R.id.remove, R.id.use_originals, R.id.cancel), visibleButtons())

        button(R.id.remove).performClick()
        button(R.id.use_originals).performClick()
        button(R.id.cancel).performClick()
        assertEquals(
            listOf(UploadDecision.REMOVE_METADATA, UploadDecision.USE_ORIGINALS, UploadDecision.CANCEL),
            reviews.decisions.map { it.second },
        )
        assertTrue(showing(), "only the review's end closes the dialog")

        publish(TAB_A, null)
        assertFalse(showing())
    }

    @Test
    fun `each file says what Use originals does with it`() {
        val duplicate = UploadReviewFile(
            "a.pdf",
            UploadFileState.NON_IMAGE,
            Inspection(InspectionStatus.NON_IMAGE, null),
            nameAfterRemoval = "a (2).pdf",
            originalSentAs = "a (2).pdf",
            staged = null,
        )
        val unreadable = UploadReviewFile(
            "gone.jpg",
            UploadFileState.UNREADABLE,
            Inspection(InspectionStatus.UNREADABLE, null),
            nameAfterRemoval = null,
            originalSentAs = null,
            staged = null,
        )
        publish(TAB_A, awaiting(photo(), duplicate, unreadable))

        val shown = texts()
        assertTrue("Sent as a (2).pdf if originals are used" in shown, shown.toString())
        assertTrue("Left out either way" in shown)
        assertFalse("Left out if metadata is removed" in shown)
        assertFalse(shown.any { it.startsWith("Sent as IMG_1.jpg") }, "a name Use originals keeps needs no line")

        publish(TAB_A, null)
        publish(TAB_A, awaiting(unreadable, broken(), choices = setOf(UploadDecision.USE_ORIGINALS, UploadDecision.CANCEL)))
        assertTrue("Left out if originals are used" in texts())
    }

    @Test
    fun `Back cancels the review, and a tap outside does nothing`() {
        publish(TAB_A, awaiting(photo()))

        dialog()!!.requireDialog().cancel()
        settle()

        assertEquals(listOf(REVIEW to UploadDecision.CANCEL), reviews.decisions)
    }

    @Test
    fun `dragging the sheet down by its header cancels the review, a touch that doesn't drag does not`() {
        publish(TAB_A, awaiting(photo()))
        val header = dialogView().findViewById<View>(R.id.header)
        val sheet = header.parent as View
        fun drag(distance: Float) {
            val start = SystemClock.uptimeMillis()
            for ((at, action, y) in listOf(
                Triple(0L, MotionEvent.ACTION_DOWN, 10f),
                Triple(500L, MotionEvent.ACTION_MOVE, 10f + distance),
                Triple(1000L, MotionEvent.ACTION_UP, 10f + distance),
            )) {
                header.dispatchTouchEvent(MotionEvent.obtain(start, start + at, action, 10f, y, 0))
            }
            settle(1000)
        }

        drag(2f)
        assertEquals(0f, sheet.translationY)
        assertEquals(emptyList(), reviews.decisions)

        drag(400f)
        assertEquals(listOf(REVIEW to UploadDecision.CANCEL), reviews.decisions)
    }

    private fun withFields(file: UploadReviewFile, vararg fields: ExifField) =
        file.copy(inspection = file.inspection.copy(findings = file.inspection.findings + Finding.OtherExif(fields.toList())))

    private fun exposure() = ExifField("ExposureTime", 0x829A, ExifValue.Numbers(listOf(ExifNumber.Fraction(1, 125)), 1))

    /** Taps the row that holds [text], as a finger would: the closest clickable view around it. */
    private fun tapRow(text: String) {
        var view: View? = findText(dialogView(), text)
        while (view != null && !view.isClickable) view = view.parent as? View
        assertNotNull(view, "no clickable row holds \"$text\"").performClick()
        settle(1000)
    }

    private fun findText(view: View, text: String): View? = when {
        view is TextView && view.text.toString() == text -> view
        view is ViewGroup -> (0 until view.childCount).firstNotNullOfOrNull { findText(view.getChildAt(it), text) }
        else -> null
    }

    private fun views(view: View, id: Int): List<View> =
        listOfNotNull(view.takeIf { it.id == id }) +
            if (view is ViewGroup) (0 until view.childCount).flatMap { views(view.getChildAt(it), id) } else emptyList()

    /** Every text in the dialog, shown or not. */
    private fun allTexts(view: View = dialogView()): List<String> = when (view) {
        is TextView -> listOf(view.text.toString())
        is ViewGroup -> (0 until view.childCount).flatMap { allTexts(view.getChildAt(it)) }
        else -> emptyList()
    }

    private fun clickableAround(text: String): View? {
        var view: View? = findText(dialogView(), text)
        while (view != null && !view.isClickable) view = view.parent as? View
        return view
    }

    @Test
    fun `the other EXIF fields open and close with a tap on their line, and stay open when the review is redrawn`() {
        val photo = withFields(photo(), exposure()).let {
            it.copy(inspection = it.inspection.copy(findings = it.inspection.findings + Finding.Present(PresenceKind.XMP)))
        }
        publish(TAB_A, awaiting(photo))

        assertTrue("1 other EXIF field" in texts(), texts().toString())
        assertFalse("ExposureTime" in texts())
        assertNull(clickableAround("XMP metadata"), "the list holds EXIF fields only: the XMP line doesn't open it")
        assertNull(clickableAround("Other"))

        tapRow("1 other EXIF field")
        assertTrue(texts().containsAll(listOf("ExposureTime", "1/125")), texts().toString())
        publish(TAB_A, awaiting(photo, broken()))
        assertTrue("ExposureTime" in texts(), "a redraw keeps the list open")

        tapRow("1 other EXIF field")
        assertFalse("ExposureTime" in texts())
    }

    @Test
    @Config(qualifiers = "h900dp") // The list shows the line whole: the default screen cuts it off below the buttons.
    fun `the other EXIF fields' line takes a touch below it, up to a full touch target`() {
        publish(TAB_A, awaiting(withFields(photo(), exposure())))
        assertEquals(emptyList(), reviews.decisions)
        val line = clickableAround("1 other EXIF field")!!
        val target = 48 * activity.resources.displayMetrics.density
        assertTrue(line.height < target - 1, "one line is less than a touch target")
        val at = IntArray(2).also(line::getLocationInWindow)
        val x = at[0] + line.width / 2f
        // The touch target's last pixel, below the line itself, in the card's padding.
        val y = at[1] + target - 1
        val start = SystemClock.uptimeMillis()
        dialogView().dispatchTouchEvent(MotionEvent.obtain(start, start, MotionEvent.ACTION_DOWN, x, y, 0))
        dialogView().dispatchTouchEvent(MotionEvent.obtain(start, start + 50, MotionEvent.ACTION_UP, x, y, 0))
        settle(1000)

        assertTrue("ExposureTime" in texts(), texts().toString())
        assertEquals(emptyList(), reviews.decisions, "the touch reached no button")
    }

    @Test
    fun `a line shows its label muted and what was found in full`() {
        publish(TAB_A, awaiting(photo()))
        val line = findText(dialogView(), "Camera maker: Example") as TextView
        val full = MaterialColors.getColor(line, com.google.android.material.R.attr.colorOnSurface)
        val muted = MaterialColors.getColor(line, com.google.android.material.R.attr.colorOnSurfaceVariant)

        assertEquals(muted, line.currentTextColor)
        val text = line.text as Spanned
        val span = text.getSpans(0, text.length, ForegroundColorSpan::class.java).single()
        assertEquals(full, span.foregroundColor)
        assertEquals("Example", text.subSequence(text.getSpanStart(span), text.getSpanEnd(span)).toString())
    }

    @Test
    fun `the other EXIF fields' rows are made only when their list first opens`() {
        publish(TAB_A, awaiting(withFields(photo(), exposure()), withFields(photo("IMG_2.jpg"), exposure())))

        assertFalse("ExposureTime" in allTexts(), "no hidden rows wait in a closed list")

        tapRow("1 other EXIF field")
        assertEquals(1, allTexts().count { it == "ExposureTime" }, "only the opened file's list has its rows")
    }

    @Test
    fun `a long list of other EXIF fields scrolls within its height, and an empty field shows a dash`() {
        val fields = (1..30).map { ExifField("Field$it", 0xA000 + it, ExifValue.Text("value $it")) } +
            ExifField("Artist", 0x013B, null)
        publish(TAB_A, awaiting(withFields(photo(), *fields.toTypedArray())))

        tapRow("31 other EXIF fields")
        // Every group has a list; only Other's is open.
        val list = views(dialogView(), R.id.drawer).single { it.isShown }
        val cap = activity.resources.getDimensionPixelSize(R.dimen.weblibre_upload_review_fields_max_height)
        assertEquals(cap, list.height)
        assertTrue((list as ViewGroup).getChildAt(0).height > cap)
        assertTrue("—" in allTexts())
    }

    @Test
    fun `a short fling down by the header cancels the review`() {
        publish(TAB_A, awaiting(photo()))
        // Sent to the window, as a finger's touches are: the header gets them
        // in its own coordinates, which move with the sheet. The finger rests,
        // then flicks in equal steps; in the header's coordinates such a
        // flick stands still once the sheet follows it.
        val window = dialogView()
        val header = window.findViewById<View>(R.id.header)
        val sheet = header.parent as View
        val at = IntArray(2).also(header::getLocationInWindow)
        val x = at[0] + header.width / 2f
        val y = at[1] + header.height / 2f
        val slop = ViewConfiguration.get(activity).scaledTouchSlop
        val step = 20f
        assertTrue(slop + 3 * step < sheet.height / 4f, "the flick alone stays short of a quarter of the sheet")
        val start = SystemClock.uptimeMillis()
        for ((after, action, moved) in listOf(
            Triple(0L, MotionEvent.ACTION_DOWN, 0f),
            Triple(300L, MotionEvent.ACTION_MOVE, slop + step),
            Triple(308L, MotionEvent.ACTION_MOVE, slop + 2 * step),
            Triple(316L, MotionEvent.ACTION_MOVE, slop + 3 * step),
            Triple(320L, MotionEvent.ACTION_UP, slop + 3 * step),
        )) {
            window.dispatchTouchEvent(MotionEvent.obtain(start, start + after, action, x, y + moved, 0))
        }
        settle(1000)

        assertEquals(listOf(REVIEW to UploadDecision.CANCEL), reviews.decisions)
    }

    @Test
    fun `the sheet's icons take their tint in a window that is no AppCompat activity`() {
        // The test activity is a FragmentActivity, as the browser's main window is.
        publish(TAB_A, awaiting(withFields(photo(), exposure())))

        for (id in listOf(R.id.placeholder, R.id.icon, R.id.chevron)) {
            for (icon in views(dialogView(), id)) {
                assertNotNull((icon as ImageView).imageTintList, activity.resources.getResourceEntryName(id))
            }
        }
    }

    @Test
    @GraphicsMode(GraphicsMode.Mode.NATIVE)
    fun `a preview hides the icon behind it, which would show through a transparent image`() {
        val png = File.createTempFile("clear", ".png").apply {
            deleteOnExit()
            writeBytes(transparentPng(64))
        }
        val file = photo("clear.png", after = "image.png").let {
            it.copy(staged = png, inspection = it.inspection.copy(format = ImageFormat.PNG))
        }
        publish(TAB_A, awaiting(file))
        val preview = dialogView().findViewById<View>(R.id.preview)
        repeat(200) {
            if (!preview.isVisible) {
                Thread.sleep(10)
                settle()
            }
        }

        assertTrue(preview.isVisible, "the preview decoded")
        assertFalse(dialogView().findViewById<View>(R.id.placeholder).isVisible)
    }

    @Test
    @GraphicsMode(GraphicsMode.Mode.NATIVE)
    fun `only an image the walk read through gets a preview, so Android's decoders never see a damaged or unparsed one`() {
        // The preview is decoded in the browser's own process; a crafted file reaches those decoders only through it.
        val png = File.createTempFile("clear", ".png").apply {
            deleteOnExit()
            writeBytes(transparentPng(64))
        }
        val file = broken("cut.png").copy(staged = png, inspection = Inspection(InspectionStatus.MALFORMED, ImageFormat.PNG))
        publish(TAB_A, awaiting(file))
        val preview = dialogView().findViewById<View>(R.id.preview)
        // Several times what the decoding test above needs to show its preview.
        repeat(50) {
            if (!preview.isVisible) {
                Thread.sleep(10)
                settle()
            }
        }

        assertFalse(preview.isVisible, "no preview decoded")
        assertTrue(dialogView().findViewById<View>(R.id.placeholder).isVisible)
    }

    @Test
    fun `fields a file holds past the listed ones end their list with one line`() {
        val photo = photo().let {
            it.copy(
                inspection = it.inspection.copy(
                    findings = it.inspection.findings + Finding.OtherExif(listOf(exposure()), unlisted = 5),
                ),
            )
        }
        publish(TAB_A, awaiting(photo))

        tapRow("6 other EXIF fields")
        assertTrue(texts().containsAll(listOf("ExposureTime", "More not listed")), texts().toString())
    }

    @Test
    fun `without a cleanable image only Use originals and Cancel are offered`() {
        publish(TAB_A, awaiting(broken(), choices = setOf(UploadDecision.USE_ORIGINALS, UploadDecision.CANCEL)))

        assertEquals(listOf(R.id.use_originals, R.id.cancel), visibleButtons())
        assertTrue("Some files could not be checked for hidden details." in texts())
    }

    @Test
    fun `a failure offers only Cancel`() {
        publish(TAB_A, UploadReviewState.Failed(REVIEW, UploadFailure.NO_SPACE))

        assertEquals(listOf(R.id.cancel), visibleButtons())
        assertTrue("There is not enough free storage to prepare this upload." in texts())
    }

    @Test
    fun `preparing shows only after a moment, and a decision that comes first shows at once`() {
        publish(TAB_A, UploadReviewState.Preparing(REVIEW))
        settle(UploadReviewFeature.PROGRESS_DELAY_MILLIS - 50)
        assertNull(dialog())

        settle(50)
        assertTrue(showing())
        assertTrue("Preparing upload…" in texts())
        assertEquals(listOf(R.id.cancel), visibleButtons())

        publish(TAB_A, null)
        publish(TAB_B, UploadReviewState.Preparing("other"))
        store.dispatch(TabListAction.SelectTabAction(TAB_B))
        settle(100)
        reviews.state.value = mapOf(TAB_B to awaiting(photo()).copy(reviewId = "other"))
        settle()
        assertTrue(showing())
        assertEquals("other", dialog()!!.reviewId)
    }

    @Test
    fun `another tab shown hides the dialog without answering, and showing the tab again brings it back`() {
        publish(TAB_A, awaiting(photo()))

        store.dispatch(TabListAction.SelectTabAction(TAB_B))
        settle()
        assertFalse(showing())

        store.dispatch(TabListAction.SelectTabAction(TAB_A))
        settle()
        assertTrue(showing())
        assertTrue(reviews.decisions.isEmpty())
    }

    @Test
    fun `the dialog takes the host window's FLAG_SECURE before it shows anything`() {
        activity.window.addFlags(FLAG_SECURE)
        publish(TAB_A, awaiting(photo()))
        assertTrue((dialog()!!.requireDialog().window!!.attributes.flags and FLAG_SECURE) != 0)

        publish(TAB_A, null)
        activity.window.clearFlags(FLAG_SECURE)
        publish(TAB_A, awaiting(photo()))
        assertEquals(0, dialog()!!.requireDialog().window!!.attributes.flags and FLAG_SECURE)
    }

    @Test
    fun `a dialog restored with its window keeps its review`() {
        publish(TAB_A, awaiting(photo()))
        feature.stop()

        controller.recreate()
        settle()
        val restored = dialog()
        assertNotNull(restored)
        feature = newFeature()
        feature.start()
        settle()

        assertSame(restored, dialog(), "the restored dialog is kept, not replaced")
        assertTrue(showing())
        button(R.id.remove).performClick()
        assertEquals(listOf(REVIEW to UploadDecision.REMOVE_METADATA), reviews.decisions)
    }

    @Test
    fun `a dialog restored for a review that no longer exists is closed`() {
        publish(TAB_A, awaiting(photo()))
        feature.stop()

        controller.recreate()
        settle()
        assertTrue(showing(), "restored, and bound to nothing yet")
        // The process died meanwhile: the window starts against a new, empty coordinator.
        val restarted = FakeReviews()
        feature = newFeature(restarted)
        feature.start()
        settle()

        assertFalse(showing())
        assertTrue(reviews.decisions.isEmpty())
        assertTrue(restarted.decisions.isEmpty(), "closing it answers nothing")
    }

    @Test
    fun `a removal Remove automatically made is confirmed in the window showing its tab only`() {
        reviews.confirmations.tryEmit(UploadConfirmation(TAB_B, 3))
        settle(1000)
        assertFalse(texts(activity.window.decorView).any { "Metadata removed" in it })

        reviews.confirmations.tryEmit(UploadConfirmation(TAB_A, 2))
        settle(1000)
        assertTrue("Metadata removed from 2 images" in texts(activity.window.decorView))
    }

    private companion object {
        const val TAB_A = "tab-a"
        const val TAB_B = "tab-b"
        const val REVIEW = "review-1"
        val ALL_CHOICES = setOf(UploadDecision.REMOVE_METADATA, UploadDecision.USE_ORIGINALS, UploadDecision.CANCEL)
    }
}

/** A [size]×[size] PNG, every pixel fully transparent. */
private fun transparentPng(size: Int): ByteArray {
    val out = ByteArrayOutputStream()
    val data = DataOutputStream(out)
    fun chunk(type: String, body: ByteArray) {
        val crc = CRC32().apply { update(type.toByteArray()); update(body) }
        data.writeInt(body.size)
        data.write(type.toByteArray())
        data.write(body)
        data.writeInt(crc.value.toInt())
    }
    data.write(byteArrayOf(0x89.toByte(), 'P'.code.toByte(), 'N'.code.toByte(), 'G'.code.toByte(), 13, 10, 26, 10))
    // Width, height, 8 bits, RGBA, deflate, adaptive filtering, no interlace.
    chunk("IHDR", ByteArrayOutputStream().also { DataOutputStream(it).apply { writeInt(size); writeInt(size); write(byteArrayOf(8, 6, 0, 0, 0)) } }.toByteArray())
    val pixels = ByteArrayOutputStream()
    DeflaterOutputStream(pixels).use { deflate -> repeat(size) { deflate.write(ByteArray(1 + size * 4)) } }
    chunk("IDAT", pixels.toByteArray())
    chunk("IEND", ByteArray(0))
    return out.toByteArray()
}

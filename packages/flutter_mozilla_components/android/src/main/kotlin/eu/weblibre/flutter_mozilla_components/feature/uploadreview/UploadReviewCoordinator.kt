/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature.uploadreview

import eu.weblibre.flutter_mozilla_components.pigeons.UploadMetadataReviewMode
import android.content.Context
import android.content.ContextWrapper
import android.graphics.BitmapFactory
import android.net.Uri
import eu.weblibre.flutter_mozilla_components.components.StaleUploads
import eu.weblibre.image_metadata.CleanResult
import eu.weblibre.image_metadata.ImageMetadata
import eu.weblibre.image_metadata.Inspection
import eu.weblibre.image_metadata.InspectionStatus
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import mozilla.components.concept.engine.prompt.PreparedFilesOutcome
import mozilla.components.concept.engine.prompt.PromptRequest
import mozilla.components.support.base.log.logger.Logger
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.OutputStream
import java.util.UUID

/** What the user chose in a review. */
enum class UploadDecision {
    /** Cleanable images cleaned, problem images left out, other files unchanged. */
    REMOVE_METADATA,

    /** Every file as selected, bytes unchanged. */
    USE_ORIGINALS,

    CANCEL,
}

/** Why a review can only be cancelled. */
enum class UploadFailure {
    /** A reservation or a write failed: not enough free space. */
    NO_SPACE,

    /** The files could not be prepared or handed over. Use originals can't be offered. */
    NOT_PREPARED,
}

/** One file's state, as the review shows it. The last five are problem rows. */
enum class UploadFileState(val isProblem: Boolean) {
    NON_IMAGE(false),
    CLEAN(false),
    HAS_METADATA(false),
    UNSUPPORTED(true),
    UNREADABLE(true),
    MALFORMED(true),
    TOO_LARGE(true),

    /** Private metadata was found, but no verified clean copy could be made. */
    CLEAN_FAILED(true),
}

/** One file of a review waiting for a decision. */
data class UploadReviewFile(
    val originalName: String,
    val state: UploadFileState,
    /** What inspection found; `findings` are shown, and are incomplete when malformed. */
    val inspection: Inspection,
    /** The name the site receives after Remove metadata, or null when the file is left out. */
    val nameAfterRemoval: String?,
    /** The name the site receives after Use originals, or null when there is nothing to send. */
    val originalSentAs: String?,
    /** The staged copy, for the dialog's preview; never the embedded thumbnail. */
    val staged: File?,
)

/** Metadata was removed from [cleanedCount] images of a selection in [tabId] without asking, and the page has them. */
data class UploadConfirmation(val tabId: String, val cleanedCount: Int)

/** What a tab's review is doing, for its window. */
sealed interface UploadReviewState {
    /** Dialog arguments carry this id only; the content stays here. */
    val reviewId: String

    /** Copying and inspecting; the host shows progress with Cancel after a moment. */
    data class Preparing(override val reviewId: String) : UploadReviewState

    data class AwaitingDecision(
        override val reviewId: String,
        val files: List<UploadReviewFile>,
        /** Always holds [UploadDecision.CANCEL]. */
        val choices: Set<UploadDecision>,
    ) : UploadReviewState

    /** Moving the files into place and handing them over. */
    data class Finalizing(override val reviewId: String) : UploadReviewState

    /** Only Cancel is left. */
    data class Failed(override val reviewId: String, val failure: UploadFailure) : UploadReviewState
}

/**
 * Reviews the files a picker returned before a page receives them: at most one
 * review per tab, completed exactly once.
 *
 * A review copies every file into the tab's folder (so the tab doesn't sleep
 * while it waits), inspects the copies, makes a verified clean copy of each
 * image with metadata, and then, by its mode and what was found, hands the
 * files over at once or waits for [decide]. What is sent is always a file
 * prepared here, and what is sent is what was inspected.
 *
 * Exactly once: Gecko's prompt is answered by one call of the request's
 * `onPreparedFilesSelected` (which itself confirms or dismisses), or by one
 * `onDismiss`, or not at all when Gecko dismissed it first. A decision for a
 * review that has ended is ignored, and so is a cancel that arrives while the
 * handover runs.
 *
 * Threads: [claim] and [decide] run on Main, cancellations arrive on whatever
 * thread dispatched to the store. State is guarded by a lock, engine callbacks
 * always run on [main], file work on [io]. Logs carry no names, paths or
 * values.
 */
class UploadReviewCoordinator(
    context: Context,
    private val cacheDir: () -> File,
    private val source: UploadSource = ContentResolverUploadSource(context),
    private val budget: UploadSpaceBudget = UploadSpaceBudget.shared(cacheDir),
    private val main: CoroutineDispatcher = Dispatchers.Main.immediate,
    private val io: CoroutineDispatcher = Dispatchers.IO,
    private val bounds: (File) -> Pair<Int, Int>? = ::decodeBounds,
    // Seams for tests: a write that fails mid-copy (a full disk), a move that fails partway.
    private val openOutput: (File) -> OutputStream = ::FileOutputStream,
    private val move: (File, File) -> Boolean = File::renameTo,
) : UploadReviews {
    private val appContext = context.applicationContext
    private val scope = CoroutineScope(SupervisorJob() + main)
    private val logger = Logger("UploadReview")

    private val lock = Any()

    /** By tab id. Guarded by [lock]. */
    private val reviews = mutableMapOf<String, Review>()

    /** Whether the components this belongs to were replaced; see [retire]. Guarded by [lock]. */
    private var retired = false

    private val mutableState = MutableStateFlow<Map<String, UploadReviewState>>(emptyMap())

    /** Each tab's review, for the window that shows the tab. */
    override val state: StateFlow<Map<String, UploadReviewState>> = mutableState.asStateFlow()

    private val mutableConfirmations =
        MutableSharedFlow<UploadConfirmation>(extraBufferCapacity = 8, onBufferOverflow = BufferOverflow.DROP_OLDEST)

    /**
     * One event per handover the page confirmed after metadata was removed
     * without a dialog, for Remove automatically's confirmation. Only the
     * engine's `CONFIRMED` sends one: a review leaving [state] may also have
     * been cancelled or found stale.
     */
    override val confirmations: SharedFlow<UploadConfirmation> = mutableConfirmations.asSharedFlow()

    private enum class Stage { PREPARING, AWAITING_DECISION, FINALIZING, HANDING_OVER, FAILED, DONE }

    private inner class Review(
        val tabId: String,
        /** Gecko's own request, which its dismissal names. */
        val originalUid: String,
        val uris: List<Uri>,
        val mode: UploadMetadataReviewMode,
        val dismiss: () -> Unit,
        val handOver: ((Context, Array<File>) -> PreparedFilesOutcome)?,
    ) {
        val id: String = UUID.randomUUID().toString()
        val folder = File(StaleUploads.tabDir(cacheDir(), tabId), "review-$id")

        // Guarded by [lock].
        var stage = Stage.PREPARING
        var failure: UploadFailure? = null

        /** Whether Gecko's prompt still waits for this review's answer. */
        var promptOpen = true
        var files: List<PreparedFile> = emptyList()
        var reservation: UploadSpaceBudget.Reservation? = null
        var job: Job? = null

        /** The folder the final files move into; known before the move starts, so a cancel can delete it. */
        var pick: File? = null

        /** Whether the files go without the user having seen a dialog: the auto mode's confirmation. */
        var automatic = false
        var cleanedCount = 0
    }

    private class PreparedFile(
        val index: Int,
        val name: String,
        /** Null when the file could not be read. */
        val staged: File?,
        val inspection: Inspection,
        /** A verified clean copy, for an image with metadata. */
        val cleaned: File?,
    ) {
        val state: UploadFileState
            get() = when {
                staged == null -> UploadFileState.UNREADABLE
                inspection.status == InspectionStatus.HAS_METADATA && cleaned == null -> UploadFileState.CLEAN_FAILED
                else -> when (inspection.status) {
                    InspectionStatus.NON_IMAGE -> UploadFileState.NON_IMAGE
                    InspectionStatus.CLEAN -> UploadFileState.CLEAN
                    InspectionStatus.HAS_METADATA -> UploadFileState.HAS_METADATA
                    InspectionStatus.UNSUPPORTED -> UploadFileState.UNSUPPORTED
                    InspectionStatus.UNREADABLE -> UploadFileState.UNREADABLE
                    InspectionStatus.MALFORMED -> UploadFileState.MALFORMED
                    InspectionStatus.TOO_LARGE -> UploadFileState.TOO_LARGE
                }
            }
    }

    /** One file of the final list: what is moved, and the name it lands under. */
    private class Outgoing(val index: Int, val file: File, val name: String, val cleaned: Boolean)

    private class OutOfSpaceException : Exception()

    /**
     * Takes over a non-empty selection for [tabId], on Main and without I/O.
     * Gecko's prompt is answered later, through [handOver] or [dismiss]. A
     * review the tab still had is cancelled: the newest wins.
     *
     * Without [handOver] (an engine without WebLibre's AC patch) the review
     * fails closed before staging anything: Cancel only.
     *
     * Once [retire]d, the selection is dismissed instead: no window watches
     * this coordinator any more, so the page asks again.
     */
    fun claim(
        tabId: String,
        originalUid: String,
        uris: List<Uri>,
        mode: UploadMetadataReviewMode,
        dismiss: () -> Unit,
        handOver: ((Context, Array<File>) -> PreparedFilesOutcome)?,
    ) {
        val review = Review(tabId, originalUid, uris, mode, dismiss, handOver)
        val (accepted, previous) = synchronized(lock) {
            if (retired) false to null else true to reviews.put(tabId, review)
        }
        if (!accepted) {
            dismiss()
            return
        }
        previous?.let { end(it, sendDismiss = true) }

        if (handOver == null) {
            logger.warn("No prepared-files callback on the request: the upload can't be prepared")
            fail(review, UploadFailure.NOT_PREPARED)
            return
        }
        publish()
        launch(review) { prepareAndSettle(review) }
    }

    /** Starts [block] as [review]'s job; recorded before it runs, so a cancel always finds it. */
    private fun launch(review: Review, block: suspend () -> Unit) {
        val job = scope.launch(start = CoroutineStart.LAZY) { block() }
        synchronized(lock) { review.job = job }
        job.start()
    }

    /** The user's choice in the dialog for [reviewId]; ignored once that review has ended. */
    override fun decide(reviewId: String, decision: UploadDecision) {
        val review = synchronized(lock) { reviews.values.firstOrNull { it.id == reviewId } } ?: return
        when (decision) {
            UploadDecision.CANCEL -> end(review, sendDismiss = true)
            UploadDecision.REMOVE_METADATA, UploadDecision.USE_ORIGINALS -> {
                val offered = synchronized(lock) {
                    review.stage == Stage.AWAITING_DECISION && decision in choices(review.files)
                }
                if (offered) finalize(review, decision)
            }
        }
    }

    /** Cancels [tabId]'s review: its page went, its tab closed, or a newer prompt came. */
    fun cancel(tabId: String) {
        val review = synchronized(lock) { reviews[tabId] } ?: return
        end(review, sendDismiss = true)
    }

    /**
     * Gecko dismissed the prompt [originalUid] itself: the review ends without
     * answering it, since there is nothing left to answer.
     */
    fun dismissedByEngine(tabId: String, originalUid: String) {
        val review = synchronized(lock) {
            reviews[tabId]?.takeIf { it.originalUid == originalUid }?.also { it.promptOpen = false }
        } ?: return
        end(review, sendDismiss = false)
    }

    /**
     * The components are going away: every review is cancelled, and every
     * later [claim] is dismissed. A Custom Tab or web app window's pending
     * file prompt moves to the next components' store with its callbacks,
     * which still lead here, while the window then watches the next
     * coordinator.
     */
    fun retire() {
        val all = synchronized(lock) {
            retired = true
            reviews.values.toList()
        }
        all.forEach { end(it, sendDismiss = true) }
    }

    private suspend fun prepareAndSettle(review: Review) {
        val prepared =
            try {
                withContext(io) { prepare(review) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: OutOfSpaceException) {
                null
            } catch (e: Exception) {
                // Fail closed: nothing unchecked is ever sent.
                logger.warn("Preparing an upload failed: ${e.javaClass.simpleName}")
                fail(review, UploadFailure.NOT_PREPARED)
                return
            }
        if (prepared == null) {
            fail(review, UploadFailure.NO_SPACE)
            return
        }
        settle(review, prepared)
    }

    /** Copies, inspects and cleans every file, off Main. */
    private suspend fun prepare(review: Review): List<PreparedFile> {
        val stated = review.uris.map { source.size(it) }
        val reservation = budget.reserve(stated.sumOf { it ?: 0L }) ?: throw OutOfSpaceException()
        synchronized(lock) {
            if (review.stage == Stage.DONE) {
                reservation.release()
                throw CancellationException()
            }
            review.reservation = reservation
        }
        return review.uris.mapIndexed { index, uri -> prepareOne(review, index, uri, reservation) }
    }

    private suspend fun prepareOne(
        review: Review,
        index: Int,
        uri: Uri,
        reservation: UploadSpaceBudget.Reservation,
    ): PreparedFile {
        currentCoroutineContext().ensureActive()
        // A blank name would make the staged file the folder itself.
        val name = source.name(uri).ifBlank { "file" }
        val dir = File(review.folder, "in/$index")
        if (!dir.mkdirs() && !dir.isDirectory) throw OutOfSpaceException()
        val staged = File(dir, name)
        if (!copy(uri, staged, reservation)) {
            staged.delete()
            return PreparedFile(index, name, null, Inspection(InspectionStatus.UNREADABLE, null), null)
        }

        currentCoroutineContext().ensureActive()
        val inspection = ImageMetadata.inspect(staged)
        if (inspection.status != InspectionStatus.HAS_METADATA) return PreparedFile(index, name, staged, inspection, null)

        // A clean copy only drops data, so it is never larger than its source.
        // Its space stays held while it is written: taken off the budget
        // first, it would look free to every other review until the disk
        // caught up. Once written, the disk itself shows it used.
        val held = budget.reserve(staged.length()) ?: throw OutOfSpaceException()
        val cleaned =
            try {
                val out = File(review.folder, "out/$index")
                if (!out.mkdirs() && !out.isDirectory) throw OutOfSpaceException()
                val target = File(out, "clean")
                val verified =
                    when (ImageMetadata.clean(staged, target)) {
                        is CleanResult.Cleaned -> target.takeIf { sameBounds(staged, it) }
                        is CleanResult.Failed -> null
                    }
                if (verified == null) target.delete()
                verified
            } finally {
                held.release()
            }
        return PreparedFile(index, name, staged, inspection, cleaned)
    }

    /** The output must decode to the input's dimensions: a last check on Android's own decoder. */
    private fun sameBounds(input: File, output: File): Boolean {
        val expected = bounds(input) ?: return false
        return bounds(output) == expected
    }

    /**
     * Copies [uri] to [target] through [reservation]. False when reading fails
     * (the file is then unreadable); a failed write, a full disk included, or
     * a reservation that no longer fits stops the whole review.
     */
    private suspend fun copy(uri: Uri, target: File, reservation: UploadSpaceBudget.Reservation): Boolean {
        val input =
            try {
                source.open(uri)
            } catch (e: IOException) {
                return false
            }
        var readFailed = false
        try {
            input.use {
                openOutput(target).use { out ->
                    val buffer = ByteArray(COPY_BUFFER_BYTES)
                    while (true) {
                        currentCoroutineContext().ensureActive()
                        val read =
                            try {
                                input.read(buffer)
                            } catch (e: IOException) {
                                readFailed = true
                                break
                            }
                        if (read < 0) break
                        if (!reservation.consume(read.toLong())) throw OutOfSpaceException()
                        out.write(buffer, 0, read)
                    }
                }
            }
        } catch (e: IOException) {
            if (!readFailed) throw OutOfSpaceException()
        }
        return !readFailed
    }

    /** On Main, once everything is prepared: hand over at once, or wait for the user. */
    private fun settle(review: Review, files: List<PreparedFile>) {
        val next = synchronized(lock) {
            if (review.stage != Stage.PREPARING) return
            review.files = files
            val problems = files.any { it.state.isProblem }
            val private = files.any { it.state == UploadFileState.HAS_METADATA }
            when {
                files.none { it.staged != null } -> null
                review.mode == UploadMetadataReviewMode.ASK && !problems && !private -> UploadDecision.USE_ORIGINALS
                review.mode == UploadMetadataReviewMode.REMOVE_AUTOMATICALLY && !problems -> UploadDecision.REMOVE_METADATA
                else -> {
                    review.stage = Stage.AWAITING_DECISION
                    UploadDecision.CANCEL
                }
            }
        }
        when (next) {
            null -> fail(review, UploadFailure.NOT_PREPARED)
            UploadDecision.CANCEL -> publish()
            // No dialog was shown; the Ask skip cleans nothing, so only Remove automatically confirms.
            else -> finalize(review, next, automatic = true)
        }
    }

    private fun choices(files: List<PreparedFile>): Set<UploadDecision> =
        if (files.any { it.state == UploadFileState.HAS_METADATA }) {
            setOf(UploadDecision.REMOVE_METADATA, UploadDecision.USE_ORIGINALS, UploadDecision.CANCEL)
        } else {
            setOf(UploadDecision.USE_ORIGINALS, UploadDecision.CANCEL)
        }

    /** The files a decision sends, in selection order, with their names. */
    private fun outgoing(files: List<PreparedFile>, decision: UploadDecision): List<Outgoing> {
        val chosen = files.mapNotNull { file ->
            val staged = file.staged ?: return@mapNotNull null
            when (decision) {
                UploadDecision.USE_ORIGINALS ->
                    Triple(file, staged, UploadNames.Entry(file.name, file.inspection.format, cleaned = false))
                UploadDecision.REMOVE_METADATA -> when (file.state) {
                    UploadFileState.HAS_METADATA ->
                        Triple(file, file.cleaned!!, UploadNames.Entry(file.name, file.inspection.format, cleaned = true))
                    UploadFileState.NON_IMAGE, UploadFileState.CLEAN ->
                        Triple(file, staged, UploadNames.Entry(file.name, file.inspection.format, cleaned = false))
                    else -> null
                }
                UploadDecision.CANCEL -> null
            }
        }
        val names = UploadNames.of(chosen.map { it.third })
        return chosen.zip(names) { (file, path, entry), name -> Outgoing(file.index, path, name, entry.cleaned) }
    }

    /**
     * Moves the final files into a pick folder off Main, then hands them over
     * on Main. [automatic]: no dialog was shown.
     */
    private fun finalize(review: Review, decision: UploadDecision, automatic: Boolean = false) {
        // The pick folder, as `TabUploadsMiddleware` makes one.
        val pick = File(StaleUploads.tabDir(cacheDir(), review.tabId), UUID.randomUUID().toString())
        val list = synchronized(lock) {
            if (review.stage != Stage.PREPARING && review.stage != Stage.AWAITING_DECISION) return
            review.stage = Stage.FINALIZING
            review.pick = pick
            review.automatic = automatic
            outgoing(review.files, decision).also { list -> review.cleanedCount = list.count { it.cleaned } }
        }
        publish()
        // A single-file input whose file is left out, or a batch left out whole.
        if (list.isEmpty()) {
            end(review, sendDismiss = true, from = setOf(Stage.FINALIZING))
            return
        }
        launch(review) {
            val moved = withContext(io) { moveIntoPickFolder(pick, list) }
            if (!moved) {
                logger.warn("Moving prepared uploads into place failed")
                fail(review, UploadFailure.NOT_PREPARED)
            } else {
                handOver(review, pick, list)
            }
        }
    }

    /** False when a move failed; whatever was moved goes with the review's end. */
    private fun moveIntoPickFolder(pick: File, list: List<Outgoing>): Boolean {
        val uploads = File(pick, PromptRequest.File.DEFAULT_UPLOADS_DIR_NAME)
        // Same volume, so nothing is copied a second time, and a file only
        // appears under its final name once it is complete.
        return uploads.mkdirs() && list.all { move(it.file, File(uploads, it.name)) }
    }

    private fun handOver(review: Review, pick: File, list: List<Outgoing>) {
        val handOver = synchronized(lock) {
            if (review.stage != Stage.FINALIZING) null else review.handOver.also { review.stage = Stage.HANDING_OVER }
        }
        // Cancelled while the files moved: the cancel deletes both folders.
        if (handOver == null) return
        val uploads = File(pick, PromptRequest.File.DEFAULT_UPLOADS_DIR_NAME)
        val files = list.map { File(uploads, it.name) }.toTypedArray()
        val outcome =
            try {
                handOver(PickContext(appContext, pick), files)
            } catch (e: RuntimeException) {
                logger.warn("Handing over prepared uploads threw: ${e.javaClass.simpleName}")
                null
            }
        when (outcome) {
            PreparedFilesOutcome.CONFIRMED -> {
                end(review, sendDismiss = false, from = setOf(Stage.HANDING_OVER), keepPick = true)
                if (review.automatic && review.cleanedCount > 0) {
                    mutableConfirmations.tryEmit(UploadConfirmation(review.tabId, review.cleanedCount))
                }
            }
            PreparedFilesOutcome.STALE ->
                end(review, sendDismiss = false, from = setOf(Stage.HANDING_OVER), promptAnswered = true)
            PreparedFilesOutcome.REJECTED, null -> {
                if (outcome == PreparedFilesOutcome.REJECTED) logger.warn("The engine rejected prepared uploads")
                // The prompt was dismissed by the engine (or its state is
                // unknown): the failure's Cancel sends nothing.
                synchronized(lock) { review.promptOpen = false }
                fail(review, UploadFailure.NOT_PREPARED)
            }
        }
    }

    /** Stops [review] at a failure only Cancel can leave; partial files go now. */
    private fun fail(review: Review, failure: UploadFailure) {
        val job = synchronized(lock) {
            if (review.stage == Stage.DONE || review.stage == Stage.FAILED) return
            review.stage = Stage.FAILED
            review.failure = failure
            review.job
        }
        review.reservation?.release()
        publish()
        deleteAfter(job, review.folder, review.pick)
    }

    /**
     * Ends [review] for good, from any stage in [from]. Answers Gecko with
     * `onDismiss` when [sendDismiss] and the prompt still waits. The pick
     * folder stays only with [keepPick]: the page has the files.
     */
    private fun end(
        review: Review,
        sendDismiss: Boolean,
        from: Set<Stage> = CANCELLABLE,
        promptAnswered: Boolean = false,
        keepPick: Boolean = false,
    ) {
        val (send, job) = synchronized(lock) {
            if (review.stage !in from) return
            review.stage = Stage.DONE
            reviews.remove(review.tabId, review)
            if (promptAnswered) review.promptOpen = false
            val send = sendDismiss && review.promptOpen
            review.promptOpen = false
            send to review.job
        }
        review.reservation?.release()
        job?.cancel()
        publish()
        if (send) scope.launch(main) { review.dismiss() }
        deleteAfter(job, review.folder, review.pick.takeUnless { keepPick })
    }

    /** Deletes [folders] once [job] has stopped writing into them. I/O errors after a cancel are dropped. */
    private fun deleteAfter(job: Job?, vararg folders: File?) {
        scope.launch(io) {
            job?.join()
            folders.forEach { it?.deleteRecursively() }
        }
    }

    private fun publish() {
        mutableState.value = synchronized(lock) {
            buildMap { reviews.forEach { (tabId, review) -> snapshotLocked(review)?.let { put(tabId, it) } } }
        }
    }

    private fun snapshotLocked(review: Review): UploadReviewState? = when (review.stage) {
        Stage.PREPARING -> UploadReviewState.Preparing(review.id)
        Stage.AWAITING_DECISION -> {
            val removal = outgoing(review.files, UploadDecision.REMOVE_METADATA).associateBy { it.index }
            val originals = outgoing(review.files, UploadDecision.USE_ORIGINALS).associateBy { it.index }
            UploadReviewState.AwaitingDecision(
                review.id,
                review.files.map { file ->
                    UploadReviewFile(
                        originalName = file.name,
                        state = file.state,
                        inspection = file.inspection,
                        nameAfterRemoval = removal[file.index]?.name,
                        originalSentAs = originals[file.index]?.name,
                        staged = file.staged,
                    )
                },
                choices(review.files),
            )
        }
        Stage.FINALIZING, Stage.HANDING_OVER -> UploadReviewState.Finalizing(review.id)
        Stage.FAILED -> UploadReviewState.Failed(review.id, review.failure ?: UploadFailure.NOT_PREPARED)
        Stage.DONE -> null
    }

    private companion object {
        const val COPY_BUFFER_BYTES = 64 * 1024

        /** Every stage but the handover, which ends by its own outcome. */
        val CANCELLABLE = setOf(Stage.PREPARING, Stage.AWAITING_DECISION, Stage.FINALIZING, Stage.FAILED)
    }
}

/** The handover's context: its cache directory is the pick folder, which the engine validates against. */
private class PickContext(base: Context, private val folder: File) : ContextWrapper(base) {
    override fun getCacheDir(): File = folder
}

/** Bounds-only decode; null when Android can't read the image's size. */
private fun decodeBounds(file: File): Pair<Int, Int>? {
    val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeFile(file.path, options)
    return if (options.outWidth > 0 && options.outHeight > 0) options.outWidth to options.outHeight else null
}

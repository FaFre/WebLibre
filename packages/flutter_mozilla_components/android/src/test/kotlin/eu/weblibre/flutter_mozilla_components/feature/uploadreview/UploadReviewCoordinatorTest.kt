/*
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/.
 */

package eu.weblibre.flutter_mozilla_components.feature.uploadreview

import eu.weblibre.flutter_mozilla_components.pigeons.UploadMetadataReviewMode
import android.content.Context
import android.net.Uri
import eu.weblibre.flutter_mozilla_components.components.StaleUploads
import eu.weblibre.image_metadata.ImageMetadata
import eu.weblibre.image_metadata.InspectionStatus
import java.io.ByteArrayInputStream
import java.io.File
import java.io.FileOutputStream
import java.io.FilterOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.nio.file.Files
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import mozilla.components.concept.engine.prompt.PreparedFilesOutcome
import mozilla.components.concept.engine.prompt.PromptRequest
import org.junit.After
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class UploadReviewCoordinatorTest {
    private val context: Context = RuntimeEnvironment.getApplication()
    private val cacheDir = Files.createTempDirectory("weblibre_upload_review").toFile()

    /** Live free space; the files the tests write don't lower it. */
    private var free = 1L shl 40
    private val budget = UploadSpaceBudget({ free }, keepFree = 0, chunkBytes = 1024)
    private val source = FakeSource()

    /** Bytes the next copies may write before the disk is full. */
    private var writableBytes = Long.MAX_VALUE

    /** Which move of the finalize step fails, counting from 0. */
    private var failingMove = -1
    private var moves = 0

    /** Runs before each move of the finalize step. */
    private var onMove: () -> Unit = {}

    private var bounds: (File) -> Pair<Int, Int>? = { 640 to 480 }

    private val coordinator = UploadReviewCoordinator(
        context,
        cacheDir = { cacheDir },
        source = source,
        budget = budget,
        main = Dispatchers.Unconfined,
        io = Dispatchers.Unconfined,
        bounds = { bounds(it) },
        openOutput = { file -> FullDiskStream(FileOutputStream(file)) },
        move = { from, to ->
            onMove()
            moves++ != failingMove && from.renameTo(to)
        },
    )

    @After
    fun tearDown() {
        cacheDir.deleteRecursively()
    }

    private inner class FullDiskStream(out: OutputStream) : FilterOutputStream(out) {
        override fun write(b: ByteArray, off: Int, len: Int) {
            if (len > writableBytes) throw IOException("ENOSPC")
            writableBytes -= len
            out.write(b, off, len)
        }
    }

    private class FakeSource : UploadSource {
        class Entry(val name: String, val bytes: ByteArray?, val stated: Long?)

        val entries = mutableMapOf<Uri, Entry>()
        val opened = mutableListOf<Uri>()
        var onOpen: (Uri) -> Unit = {}

        fun add(name: String, bytes: ByteArray?, stated: Long? = bytes?.size?.toLong()): Uri =
            Uri.parse("content://test/${entries.size}/$name").also { entries[it] = Entry(name, bytes, stated) }

        override fun name(uri: Uri) = entries.getValue(uri).name

        override fun size(uri: Uri) = entries.getValue(uri).stated

        override fun open(uri: Uri): InputStream {
            opened += uri
            onOpen(uri)
            return ByteArrayInputStream(entries.getValue(uri).bytes ?: throw IOException("unreadable"))
        }
    }

    /** Gecko's prompt, as the patched adapter answers it. */
    private class Prompt(var outcome: PreparedFilesOutcome = PreparedFilesOutcome.CONFIRMED) {
        var dismissed = 0
        var handOvers = 0
        var received: List<Pair<String, ByteArray>> = emptyList()
        var receivedFrom: File? = null
        var cacheDirSeen: File? = null

        val dismiss = { dismissed++; Unit }
        val handOver: (Context, Array<File>) -> PreparedFilesOutcome = { context, files ->
            handOvers++
            cacheDirSeen = context.cacheDir
            receivedFrom = files.firstOrNull()?.parentFile
            received = files.map { it.name to it.readBytes() }
            outcome
        }
    }

    private fun fixture(name: String) = javaClass.getResourceAsStream("/uploadreview/$name")!!.use { it.readBytes() }

    private fun claim(
        prompt: Prompt,
        vararg uris: Uri,
        mode: UploadMetadataReviewMode = UploadMetadataReviewMode.ASK,
        tab: String = TAB,
        originalUid: String = "gecko-1",
        handOver: ((Context, Array<File>) -> PreparedFilesOutcome)? = prompt.handOver,
    ) = coordinator.claim(tab, originalUid, uris.toList(), mode, prompt.dismiss, handOver)

    private fun state(tab: String = TAB) = coordinator.state.value[tab]

    private fun awaiting() = assertIs<UploadReviewState.AwaitingDecision>(state())

    private fun decide(decision: UploadDecision) = coordinator.decide(state()!!.reviewId, decision)

    private fun tabFolders(prefix: String, tab: String = TAB) =
        StaleUploads.tabDir(cacheDir, tab).listFiles()?.filter { it.name.startsWith("review-") == (prefix == "review") }
            .orEmpty()

    private fun assertNoReviewFiles() {
        assertEquals(emptyList(), tabFolders("review"))
        assertEquals(free, budget.available(), "the reservation is released")
    }

    private fun inspect(bytes: ByteArray) =
        File.createTempFile("received", null, cacheDir).apply { writeBytes(bytes) }.let { ImageMetadata.inspect(it).status }

    @Test
    fun `metadata waits for a decision, and Remove hands over clean copies under neutral names, in order`() {
        val prompt = Prompt()
        claim(
            prompt,
            source.add("IMG_1.jpg", fixture("exif_full.jpg")),
            source.add("notes.txt", "hello".toByteArray()),
            source.add("shot.png", fixture("exif_text.png")),
        )

        val waiting = awaiting()
        assertEquals(0, prompt.handOvers, "nothing reaches the page before the decision")
        assertEquals(
            listOf(UploadFileState.HAS_METADATA, UploadFileState.NON_IMAGE, UploadFileState.HAS_METADATA),
            waiting.files.map { it.state },
        )
        assertEquals(listOf("image.jpg", "notes.txt", "image-2.png"), waiting.files.map { it.nameAfterRemoval })
        assertEquals(setOf(UploadDecision.REMOVE_METADATA, UploadDecision.USE_ORIGINALS, UploadDecision.CANCEL), waiting.choices)

        decide(UploadDecision.REMOVE_METADATA)

        assertEquals(1, prompt.handOvers)
        assertEquals(listOf("image.jpg", "notes.txt", "image-2.png"), prompt.received.map { it.first })
        assertEquals(InspectionStatus.CLEAN, inspect(prompt.received[0].second))
        assertContentEquals("hello".toByteArray(), prompt.received[1].second)
        assertEquals(InspectionStatus.CLEAN, inspect(prompt.received[2].second))
        // The engine validates against the context's cache directory: the pick folder.
        val pick = tabFolders("pick").single()
        assertEquals(pick, prompt.cacheDirSeen)
        assertEquals(File(pick, PromptRequest.File.DEFAULT_UPLOADS_DIR_NAME), prompt.receivedFrom)
        assertEquals(0, prompt.dismissed)
        assertNull(state())
        assertNoReviewFiles()
    }

    @Test
    fun `Use originals sends the bytes and names as selected, duplicates told apart`() {
        val prompt = Prompt()
        claim(
            prompt,
            source.add("IMG_1.jpg", fixture("exif_full.jpg")),
            source.add("a.pdf", "one".toByteArray()),
            source.add("a.pdf", "two".toByteArray()),
        )
        assertEquals(listOf("IMG_1.jpg", "a.pdf", "a (2).pdf"), awaiting().files.map { it.originalSentAs })

        decide(UploadDecision.USE_ORIGINALS)

        assertEquals(listOf("IMG_1.jpg", "a.pdf", "a (2).pdf"), prompt.received.map { it.first })
        assertContentEquals(fixture("exif_full.jpg"), prompt.received[0].second)
        assertNoReviewFiles()
    }

    @Test
    fun `Ask hands over at once when nothing private was found`() {
        val prompt = Prompt()
        claim(prompt, source.add("photo.jpg", fixture("base.jpg")), source.add("notes.txt", "hi".toByteArray()))

        assertEquals(1, prompt.handOvers)
        assertEquals(listOf("photo.jpg", "notes.txt"), prompt.received.map { it.first })
        assertContentEquals(fixture("base.jpg"), prompt.received[0].second)
        assertNull(state())
        assertNoReviewFiles()
    }

    @Test
    fun `Remove automatically cleans without asking, and asks when an image can't be cleaned`() {
        val first = Prompt()
        claim(first, source.add("IMG_1.jpg", fixture("exif_full.jpg")), mode = UploadMetadataReviewMode.REMOVE_AUTOMATICALLY)
        assertEquals(listOf("image.jpg"), first.received.map { it.first })
        assertEquals(InspectionStatus.CLEAN, inspect(first.received[0].second))

        val second = Prompt()
        claim(
            second,
            source.add("cut.jpg", fixture("truncated.jpg")),
            source.add("IMG_2.jpg", fixture("exif_full.jpg")),
            mode = UploadMetadataReviewMode.REMOVE_AUTOMATICALLY,
        )
        val waiting = awaiting()
        assertEquals(listOf(UploadFileState.MALFORMED, UploadFileState.HAS_METADATA), waiting.files.map { it.state })
        assertEquals(listOf(null, "image.jpg"), waiting.files.map { it.nameAfterRemoval }, "a problem row is left out")

        decide(UploadDecision.REMOVE_METADATA)
        assertEquals(listOf("image.jpg"), second.received.map { it.first })
    }

    @Test
    fun `when no image can be cleaned only Use originals and Cancel are offered`() {
        val prompt = Prompt()
        claim(prompt, source.add("cut.jpg", fixture("truncated.jpg")))
        assertEquals(setOf(UploadDecision.USE_ORIGINALS, UploadDecision.CANCEL), awaiting().choices)

        decide(UploadDecision.REMOVE_METADATA)
        assertEquals(0, prompt.handOvers, "a choice not offered is ignored")

        decide(UploadDecision.USE_ORIGINALS)
        assertEquals(listOf("cut.jpg"), prompt.received.map { it.first })
        assertContentEquals(fixture("truncated.jpg"), prompt.received[0].second)
    }

    @Test
    fun `a clean copy Android decodes to other dimensions is a problem row`() {
        bounds = { if (it.name == "clean") 1 to 1 else 640 to 480 }
        val prompt = Prompt()
        claim(prompt, source.add("IMG_1.jpg", fixture("exif_full.jpg")))

        val waiting = awaiting()
        assertEquals(UploadFileState.CLEAN_FAILED, waiting.files.single().state)
        assertEquals(setOf(UploadDecision.USE_ORIGINALS, UploadDecision.CANCEL), waiting.choices)
    }

    @Test
    fun `an unreadable file is a problem row, and with nothing readable only Cancel is left`() {
        val first = Prompt()
        claim(first, source.add("gone.jpg", null), source.add("IMG_1.jpg", fixture("exif_full.jpg")))
        val row = awaiting().files.first()
        assertEquals(UploadFileState.UNREADABLE, row.state)
        assertNull(row.nameAfterRemoval)
        assertNull(row.originalSentAs, "there is nothing to send for it")
        coordinator.cancel(TAB)

        val second = Prompt()
        claim(second, source.add("gone.jpg", null))
        assertEquals(UploadFailure.NOT_PREPARED, assertIs<UploadReviewState.Failed>(state()).failure)
        decide(UploadDecision.CANCEL)
        assertEquals(1, second.dismissed)
        assertNoReviewFiles()
    }

    @Test
    fun `the prompt is answered exactly once, whatever comes after`() {
        val cancelled = Prompt()
        claim(cancelled, source.add("IMG_1.jpg", fixture("exif_full.jpg")))
        val reviewId = awaiting().reviewId
        coordinator.cancel(TAB)
        assertEquals(1, cancelled.dismissed)
        assertNoReviewFiles()
        // A decision after the cancel, and a second cancel, change nothing.
        coordinator.decide(reviewId, UploadDecision.REMOVE_METADATA)
        coordinator.decide(reviewId, UploadDecision.CANCEL)
        coordinator.cancel(TAB)
        assertEquals(0, cancelled.handOvers)
        assertEquals(1, cancelled.dismissed)

        val decided = Prompt()
        claim(decided, source.add("IMG_2.jpg", fixture("exif_full.jpg")))
        val decidedId = awaiting().reviewId
        decide(UploadDecision.REMOVE_METADATA)
        coordinator.decide(decidedId, UploadDecision.REMOVE_METADATA)
        coordinator.cancel(TAB)
        assertEquals(1, decided.handOvers)
        assertEquals(0, decided.dismissed, "a cancel after the handover sends nothing")
    }

    @Test
    fun `a newer claim in the tab cancels the older review`() {
        val older = Prompt()
        claim(older, source.add("IMG_1.jpg", fixture("exif_full.jpg")))
        val olderId = awaiting().reviewId
        val newer = Prompt()
        claim(newer, source.add("IMG_2.jpg", fixture("exif_full.jpg")), originalUid = "gecko-2")

        assertEquals(1, older.dismissed)
        assertNotEquals(olderId, awaiting().reviewId)
        assertEquals(1, tabFolders("review").size, "only the newer review's folder is left")
    }

    @Test
    fun `Gecko's own dismissal ends the review without answering it, and a later decision is ignored`() {
        val prompt = Prompt()
        claim(prompt, source.add("IMG_1.jpg", fixture("exif_full.jpg")), originalUid = "gecko-1")
        val reviewId = awaiting().reviewId

        coordinator.dismissedByEngine(TAB, "some-other-request")
        awaiting()

        coordinator.dismissedByEngine(TAB, "gecko-1")
        assertNull(state())
        assertEquals(0, prompt.dismissed)
        assertNoReviewFiles()
        coordinator.decide(reviewId, UploadDecision.REMOVE_METADATA)
        assertEquals(0, prompt.handOvers)
    }

    @Test
    fun `teardown cancels every review`() {
        val inA = Prompt()
        val inB = Prompt()
        claim(inA, source.add("IMG_1.jpg", fixture("exif_full.jpg")))
        claim(inB, source.add("IMG_2.jpg", fixture("exif_full.jpg")), tab = "tab-b")

        coordinator.retire()

        assertEquals(1, inA.dismissed)
        assertEquals(1, inB.dismissed)
        assertTrue(coordinator.state.value.isEmpty())
        assertEquals(emptyList(), tabFolders("review", "tab-b"))
    }

    @Test
    fun `after teardown a selection is dismissed, not reviewed`() {
        coordinator.retire()

        val prompt = Prompt()
        claim(prompt, source.add("IMG_1.jpg", fixture("exif_full.jpg")))

        assertEquals(1, prompt.dismissed)
        assertEquals(0, prompt.handOvers)
        assertTrue(coordinator.state.value.isEmpty())
        assertNoReviewFiles()
    }

    @Test
    fun `a cancel while files are still copied stops the copy and leaves nothing`() {
        val prompt = Prompt()
        val second = source.add("notes.txt", "hello".toByteArray())
        source.onOpen = { if (it == second) coordinator.cancel(TAB) }

        claim(prompt, source.add("IMG_1.jpg", fixture("exif_full.jpg")), second)

        assertEquals(1, prompt.dismissed)
        assertEquals(0, prompt.handOvers)
        assertNull(state())
        assertNoReviewFiles()
    }

    @Test
    fun `a full disk while copying stops the review, deletes every partial file and offers only Cancel`() {
        writableBytes = 1000
        val prompt = Prompt()
        claim(prompt, source.add("notes.txt", ByteArray(500)), source.add("IMG_1.jpg", fixture("exif_full.jpg")))

        assertEquals(UploadFailure.NO_SPACE, assertIs<UploadReviewState.Failed>(state()).failure)
        assertEquals(0, prompt.handOvers)
        assertNoReviewFiles()
        decide(UploadDecision.USE_ORIGINALS)
        assertEquals(0, prompt.handOvers)
        decide(UploadDecision.CANCEL)
        assertEquals(1, prompt.dismissed)
        assertNull(state())
    }

    @Test
    fun `a batch that doesn't fit up front stops before anything is copied`() {
        free = 100
        val prompt = Prompt()
        claim(prompt, source.add("IMG_1.jpg", fixture("exif_full.jpg")))

        assertEquals(UploadFailure.NO_SPACE, assertIs<UploadReviewState.Failed>(state()).failure)
        assertTrue(source.opened.isEmpty())
        assertNoReviewFiles()
    }

    @Test
    fun `a provider that understated a size stops the copy once it no longer fits`() {
        free = 600
        val prompt = Prompt()
        claim(prompt, source.add("IMG_1.jpg", fixture("exif_full.jpg"), stated = 10))

        assertEquals(UploadFailure.NO_SPACE, assertIs<UploadReviewState.Failed>(state()).failure)
        assertNoReviewFiles()
    }

    @Test
    fun `a move that fails partway deletes both folders, confirms nothing and offers only Cancel`() {
        failingMove = 1
        val prompt = Prompt()
        claim(prompt, source.add("IMG_1.jpg", fixture("exif_full.jpg")), source.add("notes.txt", "hi".toByteArray()))
        decide(UploadDecision.REMOVE_METADATA)

        assertEquals(UploadFailure.NOT_PREPARED, assertIs<UploadReviewState.Failed>(state()).failure)
        assertEquals(0, prompt.handOvers)
        assertEquals(emptyList(), tabFolders("pick"))
        assertNoReviewFiles()
        decide(UploadDecision.USE_ORIGINALS)
        assertEquals(0, prompt.handOvers, "the originals may be gone: Use originals is not offered")
        decide(UploadDecision.CANCEL)
        assertEquals(1, prompt.dismissed)
    }

    @Test
    fun `a batch the engine rejects is deleted and leaves a Cancel that sends nothing`() {
        val prompt = Prompt(PreparedFilesOutcome.REJECTED)
        claim(prompt, source.add("photo.jpg", fixture("base.jpg")))

        assertEquals(1, prompt.handOvers)
        assertEquals(UploadFailure.NOT_PREPARED, assertIs<UploadReviewState.Failed>(state()).failure)
        assertEquals(emptyList(), tabFolders("pick"))
        decide(UploadDecision.CANCEL)
        assertEquals(0, prompt.dismissed, "the engine dismissed the prompt already")
        assertNull(state())
        assertNoReviewFiles()
    }

    @Test
    fun `a prompt the engine had already closed ends the review quietly`() {
        val prompt = Prompt(PreparedFilesOutcome.STALE)
        claim(prompt, source.add("photo.jpg", fixture("base.jpg")))

        assertNull(state())
        assertEquals(0, prompt.dismissed)
        assertEquals(emptyList(), tabFolders("pick"))
        assertNoReviewFiles()
    }

    @Test
    fun `without the engine's prepared-files callback the review fails closed before staging`() {
        val prompt = Prompt()
        claim(prompt, source.add("IMG_1.jpg", fixture("exif_full.jpg")), handOver = null)

        assertEquals(UploadFailure.NOT_PREPARED, assertIs<UploadReviewState.Failed>(state()).failure)
        assertTrue(source.opened.isEmpty())
        assertFalse(StaleUploads.tabDir(cacheDir, TAB).exists())
        decide(UploadDecision.CANCEL)
        assertEquals(1, prompt.dismissed)
    }

    @Test
    fun `a clean copy's space stays held until it is written`() {
        val seen = mutableListOf<Long?>()
        // The size check runs while the clean copy is written.
        bounds = { seen += budget.available(); 640 to 480 }
        val image = fixture("exif_full.jpg")
        claim(Prompt(), source.add("IMG_1.jpg", image))

        assertEquals(listOf<Long?>(free - image.size, free - image.size), seen)
        assertEquals(free, budget.available(), "and given back once it is written")
    }

    @Test
    fun `a cancel while the files move into place deletes the pick folder too`() {
        val prompt = Prompt()
        claim(prompt, source.add("IMG_1.jpg", fixture("exif_full.jpg")), source.add("notes.txt", "hi".toByteArray()))
        onMove = { coordinator.cancel(TAB) }

        decide(UploadDecision.REMOVE_METADATA)

        assertEquals(0, prompt.handOvers)
        assertEquals(1, prompt.dismissed)
        assertEquals(emptyList(), tabFolders("pick"))
        assertNoReviewFiles()
    }

    @Test
    fun `only a removal without a dialog that the page confirmed sends a confirmation`() {
        val confirmations = mutableListOf<UploadConfirmation>()
        val collecting = CoroutineScope(Dispatchers.Unconfined)
        collecting.launch { coordinator.confirmations.collect { confirmations += it } }
        try {
            claim(Prompt(), source.add("IMG_1.jpg", fixture("exif_full.jpg")), mode = UploadMetadataReviewMode.REMOVE_AUTOMATICALLY)
            assertEquals(listOf(UploadConfirmation(TAB, 1)), confirmations)

            // Nothing to remove, a dialog the user saw, a prompt already gone: no confirmation.
            claim(Prompt(), source.add("photo.jpg", fixture("base.jpg")), mode = UploadMetadataReviewMode.REMOVE_AUTOMATICALLY)
            claim(Prompt(), source.add("IMG_2.jpg", fixture("exif_full.jpg")))
            decide(UploadDecision.REMOVE_METADATA)
            claim(
                Prompt(PreparedFilesOutcome.STALE),
                source.add("IMG_3.jpg", fixture("exif_full.jpg")),
                mode = UploadMetadataReviewMode.REMOVE_AUTOMATICALLY,
            )
            assertEquals(1, confirmations.size)
        } finally {
            collecting.cancel()
        }
    }

    private companion object {
        const val TAB = "tab-a"
    }
}

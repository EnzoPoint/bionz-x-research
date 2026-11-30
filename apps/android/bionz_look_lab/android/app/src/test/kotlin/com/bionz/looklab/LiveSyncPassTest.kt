package com.bionz.looklab

import java.io.File
import java.io.IOException
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

private const val MB = 1024L * 1024L

private fun arw(seq: Int, size: Long = 24 * MB) =
    ManifestEntry(seq, "DSC%05d.ARW".format(seq), "ARW", size, 0L, "crc%05d".format(seq))

private fun jpg(seq: Int, size: Long = 9 * MB) =
    ManifestEntry(seq, "DSC%05d.JPG".format(seq), "JPG", size, 0L, "crc%05d".format(seq))

/**
 * What the sync did before the live gallery, for the same entries: in seq order,
 * a file already on the phone is acked, any other is downloaded then acked.
 */
private fun baseOrder(entries: List<ManifestEntry>, synced: Set<String>): List<String> =
    entries.sortedBy { it.seqId }.flatMap {
        if (it.name in synced) listOf("ack ${it.seqId}") else listOf("full ${it.seqId}", "ack ${it.seqId}")
    }

/**
 * A scripted camera and phone. Records every request in [calls]. Like the
 * service, a transfer writes into a partial file kept between attempts (a
 * resumed one is a Range request, "full N from X"), acks right after its
 * verified download and only then records the file as synced.
 */
private class FakeIo : LiveSyncIo {
    val calls = ArrayList<String>()
    val acks = ArrayList<Triple<Int, Long, String>>()

    /** The watermark cap given with each ack, in ack order. */
    val caps = ArrayList<Int>()
    val synced = HashSet<String>()
    val cached = HashSet<String>()
    val landedNames = HashSet<String>()
    val previewsKept = ArrayList<String>()
    val logs = ArrayList<String>()
    val views = ArrayList<LiveSyncView>()
    val progressViews = ArrayList<LiveSyncView>()
    var previewAnswer: (ManifestEntry) -> PreviewFetch = { PreviewFetch.Jpeg(byteArrayOf(-1, -40, 1)) }
    var polls = ArrayDeque<List<ManifestEntry>?>()

    /** The link drops while this seq downloads, after its first chunk. */
    var failTransferOf = -1

    /** The first copy of these seqs is bad: the camera refuses its ack (409). */
    val badFirstCopy = HashSet<Int>()
    var stopDuringTransferOf = -1
    var running = true
    var bytesPending = -1L

    /** Bytes of each file in its partial file, as the service keeps them between attempts. */
    val parts = HashMap<String, Long>()

    /** Byte ranges written into each file, attempt by attempt: never overlapping, never a gap. */
    val written = HashMap<String, MutableList<LongRange>>()

    /** Chunks per file: each attempt writes from its partial file on, one chunk at a time. */
    var chunksPerFile = 2

    /** Runs after each chunk is written, before the pause check (seq, bytes on the phone). */
    var afterChunk: (Int, Long) -> Unit = { _, _ -> }
    var beforeProgress: () -> Unit = {}

    override fun isSynced(entry: ManifestEntry) = entry.name in synced
    override fun hasCachedPreview(entry: ManifestEntry) = entry.name in cached

    override fun fetchPreview(entry: ManifestEntry): PreviewFetch {
        calls.add("preview ${entry.seqId}")
        return previewAnswer(entry)
    }

    override fun onPreview(entry: ManifestEntry, jpeg: ByteArray) {
        previewsKept.add(entry.name)
    }

    override fun keptBytes(entry: ManifestEntry) = parts[entry.name] ?: 0L

    /** A download is running: no /status (nor camera log) request may happen now. */
    var inTransfer = false
    var statusDuringTransfer = 0

    override fun transfer(entry: ManifestEntry, control: TransferControl): TransferEnd {
        inTransfer = true
        try {
            return transferChunks(entry, control)
        } finally {
            inTransfer = false
        }
    }

    private fun transferChunks(entry: ManifestEntry, control: TransferControl): TransferEnd {
        if (!control.mayResume && parts.remove(entry.name) != null) {
            calls.add("restart ${entry.seqId}")
            written.remove(entry.name)
        }
        val from = parts[entry.name] ?: 0L
        calls.add(if (from > 0L) "full ${entry.seqId} from $from" else "full ${entry.seqId}")
        val chunk = maxOf(1L, entry.sizeBytes / chunksPerFile)
        var at = from
        while (at < entry.sizeBytes) {
            val next = minOf(entry.sizeBytes, at + chunk)
            written.getOrPut(entry.name) { ArrayList() }.add(at until next)
            at = next
            parts[entry.name] = at
            beforeProgress()
            progressViews.add(control.progress(at))
            if (entry.seqId == stopDuringTransferOf) running = false
            if (entry.seqId == failTransferOf) {
                failTransferOf = -1
                throw IOException("Wi-Fi dropped")
            }
            afterChunk(entry.seqId, at)
            if (at < entry.sizeBytes && control.shouldPause()) {
                calls.add("pause ${entry.seqId}")
                return TransferEnd.Paused(at)
            }
        }
        val crc = if (badFirstCopy.remove(entry.seqId)) "badc0py0" else entry.crc32Hex
        val dl = DownloadResult(entry.sizeBytes, crc, from)
        if (crc != entry.crc32Hex) {
            parts.remove(entry.name)
            calls.add("ack ${entry.seqId} refused")
            throw CameraHttpException("/ack/${entry.seqId} failed with HTTP 409", 409)
        }
        ack(entry, dl.sizeBytes, dl.crc32Hex, control.watermarkCap)
        parts.remove(entry.name)
        synced.add(entry.name) // recorded only after the ack
        return TransferEnd.Done(dl)
    }

    override fun ack(entry: ManifestEntry, sizeBytes: Long, crc32Hex: String, watermarkCap: Int) {
        calls.add("ack ${entry.seqId}")
        acks.add(Triple(entry.seqId, sizeBytes, crc32Hex))
        caps.add(watermarkCap)
    }

    /** /status checks so far. */
    var statusChecks = 0

    /** ring_free the camera reports; each /status check takes the next of [ringFrees]. */
    var ringFree = -1
    val ringFrees = ArrayDeque<Int>()

    override fun cameraRingFree() = ringFree

    override fun pollNew(afterSeq: Int): List<ManifestEntry>? {
        statusChecks++
        if (inTransfer) statusDuringTransfer++
        ringFrees.removeFirstOrNull()?.let { ringFree = it }
        return if (polls.isEmpty()) emptyList() else polls.removeFirst()
    }

    override fun cameraBytesPending() = bytesPending
    override fun hasLanded(entry: ManifestEntry) = entry.name in landedNames
    override fun keepGoing() = running

    override fun publish(view: LiveSyncView) {
        views.add(view)
    }

    override fun log(message: String) {
        logs.add(message)
    }

    /** Every byte of [name] written exactly once, in order. */
    fun assertWrittenOnce(name: String, size: Long) {
        val ranges = written.getValue(name)
        var expect = 0L
        for (r in ranges) {
            assertEquals("$name: no gap, no byte written twice", expect, r.first)
            expect = r.last + 1
        }
        assertEquals(size, expect)
    }
}

class LiveSyncPassTest {
    private var now = 0L
    private val clock: () -> Long = { now += 1_000_000L; now }

    private fun pass(
        io: FakeIo,
        entries: List<ManifestEntry>,
        previews: PreviewPolicy = PreviewPolicy(),
        session: LiveSyncSession = LiveSyncSession(),
        freshAfterSeq: Int = Int.MAX_VALUE,
        pollEveryStep: Boolean = false,
        perFileAcks: Boolean = false,
        requests: PriorityRequests = PriorityRequests(),
        resumes: ResumeBudget = ResumeBudget()
    ) = LiveSyncPass(
        io, entries, session, previews, freshAfterSeq, clock,
        pollIntervalNanos = if (pollEveryStep) 0L else Long.MAX_VALUE,
        perFileAcks = perFileAcks,
        requests = requests,
        resumes = resumes
    )

    @Test
    fun previewsComeFirstNewestFirstThenFullFilesOldestFirst() {
        val io = FakeIo()
        val outcome = pass(io, listOf(arw(1), arw(2), jpg(3), arw(4))).run()

        assertEquals(LiveSyncPass.Outcome.DONE, outcome)
        assertEquals(
            listOf(
                "preview 4", "preview 2", "preview 1",
                "full 1", "ack 1", "full 2", "ack 2", "full 3", "ack 3", "full 4", "ack 4"
            ),
            io.calls
        )
        assertEquals(listOf("DSC00004.ARW", "DSC00002.ARW", "DSC00001.ARW"), io.previewsKept)
    }

    @Test
    fun withoutPreviewsTheDownloadAndAckOrderIsTheBaseOrder() {
        // Today's camera: no /preview. The user keeps shooting while the backlog
        // downloads, and one file is already on the phone.
        val io = FakeIo().apply {
            previewAnswer = { PreviewFetch.Unsupported }
            synced.add("DSC00003.JPG")
            polls.add(listOf(arw(6)))
            polls.add(listOf(arw(7)))
            polls.add(listOf(jpg(8)))
        }
        val backlog = listOf(arw(1), arw(2), jpg(3), arw(4), arw(5))
        val synced = HashSet(io.synced)
        pass(io, backlog, pollEveryStep = true).run()

        val all = backlog + listOf(arw(6), arw(7), jpg(8))
        assertEquals(baseOrder(all, synced), io.calls.filter { !it.startsWith("preview") })
        assertEquals("asked once, then off", 1, io.calls.count { it.startsWith("preview") })
    }

    @Test
    fun aNewShotJumpsTheQueueForItsPreviewOnly() {
        val io = FakeIo().apply { polls.add(listOf(arw(4))) }
        pass(io, listOf(arw(1), arw(2), arw(3)), pollEveryStep = true).run()

        assertEquals(
            listOf(
                "preview 4", "preview 3", "preview 2", "preview 1",
                "full 1", "ack 1", "full 2", "ack 2", "full 3", "ack 3", "full 4", "ack 4"
            ),
            io.calls
        )
        // Every ack right after its own download, in seq order.
        assertEquals(listOf(1, 2, 3, 4), io.acks.map { it.first })
    }

    @Test
    fun aNewShotDuringTheFullFilesShowsBeforeTheNextFile() {
        val io = FakeIo().apply {
            polls.add(emptyList()) // before preview 2
            polls.add(emptyList()) // before preview 1
            polls.add(emptyList()) // before full 1
            polls.add(listOf(arw(3))) // before full 2
        }
        pass(io, listOf(arw(1), arw(2)), pollEveryStep = true).run()
        assertEquals(
            listOf(
                "preview 2", "preview 1", "full 1", "ack 1",
                "preview 3", "full 2", "ack 2", "full 3", "ack 3"
            ),
            io.calls
        )
    }

    @Test
    fun entriesNewerThanTheLastPassGetTheirPreviewFirst() {
        val io = FakeIo()
        pass(io, listOf(arw(1), arw(2), arw(3)), freshAfterSeq = 1).run()
        assertEquals(
            listOf(
                "preview 3", "preview 2", "preview 1",
                "full 1", "ack 1", "full 2", "ack 2", "full 3", "ack 3"
            ),
            io.calls
        )
    }

    @Test
    fun previewIsNeverAcked() {
        val io = FakeIo().apply { failTransferOf = 2 }
        try {
            pass(io, listOf(arw(1), arw(2), arw(3))).run()
            fail("the dropped transfer should end the pass")
        } catch (_: IOException) {
        }
        // All three previews arrived, only the one verified full file was acked.
        assertEquals(3, io.previewsKept.size)
        assertEquals(listOf(1), io.acks.map { it.first })
        assertEquals(setOf("DSC00001.ARW"), io.synced)
        val firstAck = io.calls.indexOf("ack 1")
        assertEquals("full 1", io.calls[firstAck - 1])
    }

    @Test
    fun aRefusedAckDoesNotWedgeTheNextPass() {
        // A new shot arrives; its first copy is bad, so the camera refuses the ack.
        val io = FakeIo().apply {
            previewAnswer = { PreviewFetch.Unsupported }
            polls.add(listOf(arw(3)))
            badFirstCopy.add(3)
        }
        try {
            pass(io, listOf(arw(1), arw(2)), pollEveryStep = true).run()
            fail("the refused ack should end the pass")
        } catch (e: CameraHttpException) {
            assertEquals(409, e.httpCode)
        }
        assertEquals(listOf(1, 2), io.acks.map { it.first })
        assertFalse("never recorded without its ack", "DSC00003.ARW" in io.synced)

        // Next pass: the camera still lists 3 and a newer shot 4. The file is
        // downloaded again (and checked again), then the sync goes on.
        io.calls.clear()
        pass(io, listOf(arw(3), arw(4))).run()
        assertEquals(listOf("preview 4", "full 3", "ack 3", "full 4", "ack 4"), io.calls)
        assertEquals(listOf(1, 2, 3, 4), io.acks.map { it.first })
    }

    @Test
    fun aStopPausesTheTransferInFlightAndKeepsItsPartialFile() {
        val io = FakeIo().apply { stopDuringTransferOf = 1 }
        val outcome = pass(io, listOf(jpg(1), jpg(2), jpg(3))).run()
        assertEquals(LiveSyncPass.Outcome.STOPPED, outcome)
        // The file in flight stops at the next chunk, unacked; nothing else is asked.
        assertEquals(listOf("full 1", "pause 1"), io.calls)
        assertTrue(io.acks.isEmpty())
        assertEquals((9 * MB) / 2, io.parts["DSC00001.JPG"])
    }

    @Test
    fun aRestartedCameraEndsThePassWithoutAnotherRequest() {
        val io = FakeIo().apply {
            polls.add(emptyList()) // before full 1
            polls.add(null) // before full 2: the camera's queue started again
        }
        val outcome = pass(io, listOf(jpg(1), jpg(2), jpg(3)), pollEveryStep = true).run()
        assertEquals(LiveSyncPass.Outcome.CAMERA_RESTARTED, outcome)
        assertEquals(listOf("full 1", "ack 1"), io.calls)
    }

    @Test
    fun noRouteTurnsPreviewsOffForTheSessionWithoutErrors() {
        val io = FakeIo().apply { previewAnswer = { PreviewFetch.Unsupported } }
        val policy = PreviewPolicy()
        pass(io, listOf(arw(1), arw(2), arw(3)), previews = policy).run()

        assertEquals(1, io.calls.count { it.startsWith("preview") })
        assertEquals(listOf(1, 2, 3), io.acks.map { it.first })
        assertEquals(false, policy.supported)
        assertEquals(1, io.logs.size)

        // The next pass of the same session does not ask again.
        val io2 = FakeIo()
        pass(io2, listOf(arw(4), arw(5)), previews = policy).run()
        assertEquals(listOf("full 4", "ack 4", "full 5", "ack 5"), io2.calls)
        assertTrue(io2.logs.isEmpty())
        assertFalse(io2.views.last().previewsSupported ?: true)
    }

    @Test
    fun aMissingPreviewForOneEntryKeepsPreviewsOn() {
        val io = FakeIo().apply {
            previewAnswer = { if (it.seqId == 2) PreviewFetch.NotAvailable else PreviewFetch.Jpeg(byteArrayOf(-1, -40)) }
        }
        val policy = PreviewPolicy()
        pass(io, listOf(arw(1), arw(2), arw(3)), previews = policy).run()

        assertEquals(listOf("preview 3", "preview 2", "preview 1"), io.calls.take(3))
        assertEquals(true, policy.supported)
        assertEquals(listOf("DSC00003.ARW", "DSC00001.ARW"), io.previewsKept)
    }

    @Test
    fun aBusyPreviewIsRetriedOnceAfterTheOthers() {
        val io = FakeIo().apply {
            previewAnswer = { if (it.seqId == 3) PreviewFetch.Busy else PreviewFetch.Jpeg(byteArrayOf(-1, -40)) }
        }
        pass(io, listOf(arw(1), arw(2), arw(3))).run()

        assertEquals(
            listOf("preview 3", "preview 2", "preview 1", "preview 3", "full 1"),
            io.calls.take(5)
        )
        assertEquals(2, io.calls.count { it == "preview 3" })
    }

    @Test
    fun theArwInstantPreviewSettingOffMeansNoPreviewRequests() {
        val io = FakeIo()
        pass(io, listOf(arw(1), arw(2)), previews = PreviewPolicy().apply { enabled = false }).run()
        assertEquals(listOf("full 1", "ack 1", "full 2", "ack 2"), io.calls)
    }

    @Test
    fun filesAlreadyOnThePhoneAreAckedInOrderWithTheManifestValues() {
        val io = FakeIo().apply { synced.add("DSC00002.JPG") }
        pass(io, listOf(jpg(1), jpg(2), jpg(3))).run()
        assertEquals(listOf("full 1", "ack 1", "ack 2", "full 3", "ack 3"), io.calls)
        assertEquals(Triple(2, 9 * MB, "crc00002"), io.acks[1])
        assertTrue(io.views.none { v -> v.items.any { it.name == "DSC00002.JPG" } })
    }

    @Test
    fun progressCountsFilesAndBytesOfTheSession() {
        val io = FakeIo()
        val session = LiveSyncSession()
        pass(io, listOf(jpg(1, 10 * MB), jpg(2, 20 * MB)), session = session).run()

        val half = io.progressViews.first()
        assertEquals(0, half.filesDone)
        assertEquals(2, half.filesTotal)
        assertEquals(5 * MB, half.bytesDone)
        assertEquals(25 * MB, half.bytesRemaining)
        assertEquals(LiveItemState.RECEIVING, half.items.single { it.seqId == 1 }.state)
        assertEquals(5 * MB, half.items.single { it.seqId == 1 }.receivedBytes)
        assertEquals(LiveItemState.ON_CAMERA, half.items.single { it.seqId == 2 }.state)

        val end = io.views.last()
        assertEquals(2, end.filesDone)
        assertEquals(2, end.filesTotal)
        assertEquals(0L, end.bytesRemaining)
        assertEquals(30 * MB, end.bytesDone)
        assertFalse(session.isOpen)
    }

    @Test
    fun aResumedDownloadDoesNotInflateTheSpeed() {
        // 20 of 24 MB were already on the phone: only this attempt's bytes count.
        // One second passes before each 1 MB chunk.
        var t = 0L
        val io = FakeIo().apply {
            parts["DSC00001.JPG"] = 20 * MB
            chunksPerFile = 24
            beforeProgress = { t += 1_000_000_000L }
        }
        LiveSyncPass(
            io, listOf(jpg(1, 24 * MB)), LiveSyncSession(), PreviewPolicy(),
            nanoTime = { t }, pollIntervalNanos = Long.MAX_VALUE
        ).run()
        assertEquals(listOf("full 1 from ${20 * MB}", "ack 1"), io.calls)
        // 3 MB in the 3 seconds after the first report, not 24 MB in 4 seconds.
        assertEquals(1.0 * MB, io.progressViews.last().rateBytesPerSec, 1.0)
    }

    @Test
    fun theSessionKeepsCountingAcrossADroppedConnection() {
        val session = LiveSyncSession()
        val io = FakeIo().apply { failTransferOf = 2 }
        try {
            pass(io, listOf(jpg(1), jpg(2)), session = session).run()
        } catch (_: IOException) {
        }
        assertTrue(session.isOpen)
        val io2 = FakeIo()
        pass(io2, listOf(jpg(2)), session = session).run()
        assertEquals(2, io2.views.last().filesDone)
        assertEquals(2, io2.views.last().filesTotal)

        // The next batch starts from zero.
        val io3 = FakeIo()
        pass(io3, listOf(jpg(3)), session = session).run()
        assertEquals(1, io3.views.last().filesTotal)
    }

    @Test
    fun cameraBytesPendingOnlyAddsWhatTheManifestDoesNotList() {
        val io = FakeIo().apply { bytesPending = 40 * MB }
        val p = pass(io, listOf(jpg(1, 10 * MB), jpg(2, 20 * MB)))
        assertEquals(40 * MB, p.view().bytesRemaining)

        val io2 = FakeIo().apply { bytesPending = 30 * MB }
        assertEquals(30 * MB, pass(io2, listOf(jpg(1, 10 * MB), jpg(2, 20 * MB))).view().bytesRemaining)

        val io3 = FakeIo().apply { bytesPending = 5 * MB }
        assertEquals(30 * MB, pass(io3, listOf(jpg(1, 10 * MB), jpg(2, 20 * MB))).view().bytesRemaining)
    }

    @Test
    fun rateUsesFullFilesThenPreviewsAndIsUnknownAtFirst() {
        val s = LiveSyncSession()
        assertEquals(0.0, s.rateBytesPerSec(0L, 0L), 0.0)
        s.previewDone(200_000L, 200_000_000L)
        assertEquals("under half a second is too little to measure", 0.0, s.rateBytesPerSec(0L, 0L), 0.0)
        s.previewDone(300_000L, 300_000_000L)
        assertEquals(1_000_000.0, s.rateBytesPerSec(0L, 0L), 1.0)
        s.fileDone(10 * MB, 10 * MB, 2_000_000_000L)
        assertEquals(5.0 * MB, s.rateBytesPerSec(0L, 0L), 1.0)
        assertEquals(11.0 * MB / 2.5, s.rateBytesPerSec(1 * MB, 500_000_000L), 1.0)
    }

    @Test
    fun cameraTilesAreNewestFirstAndLeaveOnceTheFullFileIsListed() {
        val io = FakeIo()
        pass(io, listOf(jpg(1), jpg(2), jpg(3))).run()
        val first = io.views.first()
        assertEquals(listOf(3, 2, 1), first.items.map { it.seqId })
        assertTrue(first.items.all { it.state == LiveItemState.ON_CAMERA })
        // Verified but not yet listed in the synced photos: shown as saving.
        assertEquals(LiveItemState.SAVING, io.views.last().items.single { it.seqId == 3 }.state)

        val io2 = FakeIo().apply { landedNames.addAll(listOf("DSC00001.JPG", "DSC00002.JPG")) }
        pass(io2, listOf(jpg(1), jpg(2))).run()
        assertTrue(io2.views.last().items.isEmpty())
    }

    @Test
    fun aCachedPreviewIsNotFetchedAgain() {
        val io = FakeIo().apply { cached.add("DSC00002.ARW") }
        val p = pass(io, listOf(arw(1), arw(2)))
        assertTrue(p.view().items.single { it.seqId == 2 }.hasPreview)
        p.run()
        assertEquals(listOf("preview 1"), io.calls.filter { it.startsWith("preview") })
    }

    @Test
    fun previewAnswersAreClassified() {
        val jpeg = byteArrayOf(-1, -40, -1, -32)
        fun body(code: String) = "{\"error\":\"$code\"}".toByteArray()
        assertTrue(PreviewFetch.classify(200, jpeg) is PreviewFetch.Jpeg)
        assertTrue(PreviewFetch.classify(200, jpeg, 4L) is PreviewFetch.Jpeg)
        assertEquals(
            "a body shorter than announced: the camera closed mid-stream",
            PreviewFetch.Busy,
            PreviewFetch.classify(200, jpeg, 70_000L)
        )
        assertEquals(PreviewFetch.NotAvailable, PreviewFetch.classify(200, "<html>".toByteArray()))
        assertEquals(PreviewFetch.Unsupported, PreviewFetch.classify(404, body("no_route")))
        assertEquals(PreviewFetch.Unsupported, PreviewFetch.classify(404, ByteArray(0)))
        for (code in listOf("not_arw", "unknown_seq", "no_preview")) {
            assertEquals(code, PreviewFetch.NotAvailable, PreviewFetch.classify(404, body(code)))
        }
        assertEquals(PreviewFetch.NotAvailable, PreviewFetch.classify(422, body("preview_too_large")))
        assertEquals(PreviewFetch.Busy, PreviewFetch.classify(503, body("read_failed")))
        assertEquals(PreviewFetch.Unsupported, PreviewFetch.classify(405, body("method")))
        assertEquals(PreviewFetch.NotAvailable, PreviewFetch.classify(500, body("path")))
    }

    @Test
    fun previewCacheKeepsOnlyListedPhotosInsideItsFolder() {
        val root = Files.createTempDirectory("live").toFile()
        val dir = File(root, "live_previews")
        val cache = LivePreviewCache(dir)
        cache.put("DSC00001.ARW", byteArrayOf(1))
        cache.put("DSC00002.ARW", byteArrayOf(2))
        cache.put("../escape.ARW", byteArrayOf(3))
        assertTrue(cache.has("DSC00001.ARW"))
        assertEquals(dir, cache.get("../escape.ARW")!!.parentFile)
        assertFalse(File(root, "escape.ARW.jpg").exists())

        cache.retainOnly(listOf("DSC00002.ARW"))
        assertFalse(cache.has("DSC00001.ARW"))
        assertTrue(cache.has("DSC00002.ARW"))
        cache.remove("DSC00002.ARW")
        assertNull(cache.get("DSC00002.ARW"))
        cache.clear()
        assertEquals(0, dir.listFiles()!!.size)
        root.deleteRecursively()
    }

    // ---- Two lanes: what jumps, and when a download pauses ----

    @Test
    fun withCumulativeAcksOnlyPreviewsJumpAskedThenNewThenBacklog() {
        val io = FakeIo()
        val requests = PriorityRequests().apply { ask("DSC00002.ARW") }
        pass(io, listOf(arw(1), arw(2), arw(3), arw(4)), freshAfterSeq = 3, requests = requests).run()
        assertEquals(
            listOf(
                "preview 2", "preview 4", "preview 3", "preview 1",
                "full 1", "ack 1", "full 2", "ack 2", "full 3", "ack 3", "full 4", "ack 4"
            ),
            io.calls
        )
        assertTrue("no watermark cap", io.caps.all { it == Int.MAX_VALUE })
    }

    @Test
    fun withPerFileAcksThePriorityLaneFullFilesJumpToo() {
        val io = FakeIo()
        val requests = PriorityRequests().apply { ask("DSC00002.ARW") }
        pass(
            io, listOf(arw(1), arw(2), arw(3), arw(4)), freshAfterSeq = 3,
            requests = requests, perFileAcks = true
        ).run()
        assertEquals(
            listOf(
                "preview 2", "full 2", "ack 2", "preview 4", "full 4", "ack 4",
                "preview 3", "preview 1", "full 1", "ack 1", "full 3", "ack 3"
            ),
            io.calls
        )
        // The phone's watermark never passes a file it has not acked: 1 is still
        // on the camera when 2 and 4 are acked.
        assertEquals(listOf(0, 0, 2, 4), io.caps)
        assertEquals(0, requests.orderOf("DSC00002.ARW"))
    }

    @Test
    fun aNewShotIsSeenBetweenFilesNeverByPausingOne() {
        val io = FakeIo().apply {
            chunksPerFile = 4
            polls.addAll(listOf(emptyList(), emptyList(), emptyList(), listOf(arw(3))))
        }
        pass(io, listOf(arw(1), arw(2)), pollEveryStep = true).run()
        assertEquals(
            listOf(
                "preview 2", "preview 1", "full 1", "ack 1",
                // Seen after file 1: its preview goes first, then the files in order.
                "preview 3", "full 2", "ack 2", "full 3", "ack 3"
            ),
            io.calls
        )
        assertTrue(io.calls.none { it.startsWith("pause") })
    }
    @Test
    fun aFileIsPausedAtMostOnce() {
        val requests = PriorityRequests()
        val io = FakeIo().apply {
            chunksPerFile = 8
            previewAnswer = { PreviewFetch.Unsupported }
            afterChunk = { seq, at ->
                if (seq == 1 && at == 3 * MB) requests.ask("DSC00004.ARW")
                if (seq == 1 && at == 6 * MB) requests.ask("DSC00005.ARW")
            }
        }
        // No time budget here: only the once-per-file rule holds file 1.
        pass(
            io, (1..5).map { arw(it) }, requests = requests, perFileAcks = true,
            resumes = ResumeBudget(intervalNanos = 0L)
        ).run()
        assertEquals(
            listOf(
                "preview 5", "full 1", "pause 1", "full 4", "ack 4",
                "full 1 from ${3 * MB}", "ack 1", "full 5", "ack 5",
                "full 2", "ack 2", "full 3", "ack 3"
            ),
            io.calls
        )
        io.assertWrittenOnce("DSC00001.ARW", 24 * MB)
    }

    @Test
    fun atMostOneRangeResumeAMinute() {
        val requests = PriorityRequests()
        val resumes = ResumeBudget()
        val io = FakeIo().apply {
            chunksPerFile = 4
            previewAnswer = { PreviewFetch.Unsupported }
            afterChunk = { seq, at ->
                if (seq == 1 && at == 6 * MB) requests.ask("DSC00004.ARW")
                if (seq == 2 && at == 6 * MB) requests.ask("DSC00005.ARW")
            }
        }
        pass(io, (1..5).map { arw(it) }, requests = requests, perFileAcks = true, resumes = resumes).run()
        assertEquals(
            listOf(
                "preview 5", "full 1", "pause 1", "full 4", "ack 4",
                "full 1 from ${6 * MB}", "ack 1",
                // The minute's resume is spent: file 2 is not paused.
                "full 2", "ack 2", "full 5", "ack 5", "full 3", "ack 3"
            ),
            io.calls
        )

        // A link lost within the minute: the file comes again from its start
        // (one stream for the camera) rather than a second Range resume.
        val io2 = FakeIo().apply { parts["DSC00007.ARW"] = 12 * MB }
        pass(io2, listOf(arw(7)), resumes = resumes).run()
        assertEquals(listOf("preview 7", "restart 7", "full 7", "ack 7"), io2.calls)
        io2.assertWrittenOnce("DSC00007.ARW", 24 * MB)
    }
    @Test
    fun withPerFileAcksANewShotJumpsWithItsFullFileEvenWithoutPreviews() {
        val io = FakeIo().apply {
            previewAnswer = { PreviewFetch.Unsupported }
            polls.addAll(listOf(emptyList(), emptyList(), listOf(arw(3))))
        }
        val session = LiveSyncSession()
        pass(io, listOf(arw(1), arw(2)), session = session, perFileAcks = true, pollEveryStep = true).run()
        assertEquals(
            listOf("preview 2", "full 1", "ack 1", "full 3", "ack 3", "full 2", "ack 2"),
            io.calls
        )
        assertEquals(listOf(1, 1, 3), io.caps)
        assertEquals(1, session.priorityFilesDone)
        assertEquals(2, io.views.last().olderDone)
        val newShot = io.progressViews.first { v -> v.items.any { it.seqId == 3 && it.state == LiveItemState.RECEIVING } }
        assertEquals(1, newShot.newArriving)
    }
    @Test
    fun withCumulativeAcksAndNoPreviewsNothingJumpsAndNothingPauses() {
        val io = FakeIo().apply {
            chunksPerFile = 4
            previewAnswer = { PreviewFetch.Unsupported }
            polls.addAll(listOf(emptyList(), emptyList(), listOf(arw(3))))
        }
        pass(io, listOf(arw(1), arw(2)), pollEveryStep = true).run()
        assertEquals(
            listOf("preview 2", "full 1", "ack 1", "full 2", "ack 2", "full 3", "ack 3"),
            io.calls
        )
    }
    @Test
    fun getItNowPausesTheBacklogAndShowsOnTheTile() {
        val requests = PriorityRequests()
        val io = FakeIo().apply {
            chunksPerFile = 4
            previewAnswer = { PreviewFetch.Unsupported }
            afterChunk = { seq, at -> if (seq == 1 && at == 6 * MB) requests.ask("DSC00004.ARW") }
        }
        pass(
            io, (1..5).map { arw(it) }, requests = requests, perFileAcks = true
        ).run()
        assertEquals(
            listOf(
                "preview 5", "full 1", "pause 1", "full 4", "ack 4",
                "full 1 from ${6 * MB}", "ack 1",
                "full 2", "ack 2", "full 3", "ack 3", "full 5", "ack 5"
            ),
            io.calls
        )
        assertEquals(listOf(0, 1, 2, 4, 5), io.caps)
        assertTrue(io.logs.contains("Paused DSC00001.ARW for DSC00004.ARW"))

        // The tile: queued for priority, arriving with its share, then done.
        val asked = io.views.first { v -> v.items.any { it.seqId == 4 && it.priority } }
        val tile = asked.items.single { it.seqId == 4 }
        assertEquals(LiveItemState.ON_CAMERA, tile.state)
        assertFalse("already asked for", tile.canAsk)
        assertTrue(asked.items.single { it.seqId == 2 }.canAsk)
        assertEquals(1, asked.askedArriving)
        val arriving = io.progressViews.first { v -> v.items.any { it.seqId == 4 && it.state == LiveItemState.RECEIVING } }
        assertEquals(6 * MB, arriving.items.single { it.seqId == 4 }.receivedBytes)
        val done = io.views.first { v -> v.items.any { it.seqId == 4 && it.state == LiveItemState.SAVING } }
        assertFalse(done.items.single { it.seqId == 4 }.priority)
        for (seq in 1..5) io.assertWrittenOnce(arw(seq).name, 24 * MB)
    }

    @Test
    fun withCumulativeAcksGetItNowOnlyBringsThePreviewForward() {
        val requests = PriorityRequests()
        val io = FakeIo().apply {
            previewAnswer = {
                if (it.seqId == 4) requests.ask("DSC00001.ARW")
                PreviewFetch.Jpeg(byteArrayOf(-1, -40, 1))
            }
        }
        pass(io, (1..4).map { arw(it) }, requests = requests).run()
        assertEquals(
            listOf(
                "preview 4", "preview 1", "preview 3", "preview 2",
                "full 1", "ack 1", "full 2", "ack 2", "full 3", "ack 3", "full 4", "ack 4"
            ),
            io.calls
        )
        // Once every preview is in, asking cannot bring a full file sooner.
        val during = io.progressViews.first()
        assertTrue(during.items.none { it.canAsk || it.priority })
    }

    @Test
    fun aStopDuringAPreemptionKeepsBothPartialFilesForNextTime() {
        val requests = PriorityRequests()
        val policy = PreviewPolicy()
        val io = FakeIo().apply {
            chunksPerFile = 4
            previewAnswer = { PreviewFetch.Unsupported }
            afterChunk = { seq, at ->
                if (seq == 1 && at == 6 * MB) requests.ask("DSC00003.ARW")
                if (seq == 3 && at == 6 * MB) running = false
            }
        }
        val entries = (1..3).map { arw(it) }
        val outcome = pass(io, entries, previews = policy, requests = requests, perFileAcks = true).run()
        assertEquals(LiveSyncPass.Outcome.STOPPED, outcome)
        assertEquals(listOf("preview 3", "full 1", "pause 1", "full 3", "pause 3"), io.calls)
        assertTrue("nothing acked", io.acks.isEmpty())
        assertEquals(mapOf("DSC00001.ARW" to 6 * MB, "DSC00003.ARW" to 6 * MB), io.parts.toMap())

        // Sync again: the request still stands, both files resume where they stopped.
        io.calls.clear()
        io.running = true
        io.afterChunk = { _, _ -> }
        pass(io, entries, previews = policy, requests = requests, perFileAcks = true).run()
        assertEquals(
            listOf(
                "full 3 from ${6 * MB}", "ack 3",
                // One Range resume a minute: file 1 comes again from its start.
                "restart 1", "full 1", "ack 1", "full 2", "ack 2"
            ),
            io.calls
        )
        for (seq in 1..3) io.assertWrittenOnce(arw(seq).name, 24 * MB)
    }

    @Test
    fun aDroppedLinkKeepsThePartialFileAndTheNextPassResumesIt() {
        val io = FakeIo().apply { failTransferOf = 1 }
        try {
            pass(io, listOf(jpg(1), jpg(2))).run()
            fail("the dropped link should end the pass")
        } catch (_: IOException) {
        }
        assertTrue(io.acks.isEmpty())
        // The link is back: the next pass asks for the rest only.
        pass(io, listOf(jpg(1), jpg(2))).run()
        assertEquals(
            listOf("full 1", "full 1 from ${(9 * MB) / 2}", "ack 1", "full 2", "ack 2"),
            io.calls
        )
        io.assertWrittenOnce("DSC00001.JPG", 9 * MB)
    }

    @Test
    fun theSessionBarCountsBothLanes() {
        val requests = PriorityRequests()
        val io = FakeIo().apply {
            chunksPerFile = 4
            afterChunk = { seq, at -> if (seq == 1 && at == (10 * MB) / 4) requests.ask("DSC00003.JPG") }
        }
        pass(
            io, listOf(jpg(1, 10 * MB), jpg(2, 10 * MB), jpg(3, 10 * MB)),
            perFileAcks = true, requests = requests
        ).run()
        val asked = io.progressViews.first { v -> v.items.any { it.seqId == 3 && it.state == LiveItemState.RECEIVING } }
        assertEquals(1, asked.askedArriving)
        assertEquals(0, asked.newArriving)
        assertEquals(0, asked.olderDone)
        assertEquals(2, asked.olderTotal)
        // 2.5 MB of file 1 stay in its partial file: neither bar goes back.
        assertEquals(10 * MB - (10 * MB) / 4 + 10 * MB, asked.olderBytesRemaining)
        assertEquals((10 * MB) / 4 * 2, asked.bytesDone)

        val end = io.views.last()
        assertEquals(0, end.askedArriving)
        assertEquals(2, end.olderDone)
        assertEquals(2, end.olderTotal)
        assertEquals(3, end.filesDone)
    }
    @Test
    fun withFewCameraSlotsLeftNewShotsWaitForTheOldestFile() {
        val io = FakeIo().apply {
            previewAnswer = { PreviewFetch.Unsupported }
            ringFree = 20
            polls.addAll(listOf(emptyList(), listOf(arw(4)), emptyList(), emptyList()))
            // Tight, still tight (under the high mark), then free again.
            ringFrees.addAll(listOf(20, 20, 50, 100))
        }
        pass(io, listOf(arw(1), arw(2), arw(3)), perFileAcks = true, pollEveryStep = true).run()
        assertEquals(
            listOf(
                "preview 3", "full 1", "ack 1", "full 2", "ack 2",
                "full 4", "ack 4", "full 3", "ack 3"
            ),
            io.calls
        )
        assertEquals(listOf(1, 2, 2, 4), io.caps)
    }

    @Test
    fun aFileHalfInFinishesBeforeARequest() {
        val requests = PriorityRequests()
        val io = FakeIo().apply {
            chunksPerFile = 4
            previewAnswer = { PreviewFetch.Unsupported }
            // 12 of 24 MB in: half way.
            afterChunk = { seq, at -> if (seq == 1 && at == 12 * MB) requests.ask("DSC00003.ARW") }
        }
        pass(io, (1..3).map { arw(it) }, requests = requests, perFileAcks = true).run()
        assertEquals(
            listOf("preview 3", "full 1", "ack 1", "full 3", "ack 3", "full 2", "ack 2"),
            io.calls
        )
    }

    @Test
    fun statusAndCameraLogChecksOnlyHappenBetweenFiles() {
        // Checks as often as possible, a long file, a new shot arriving: the
        // camera is never asked anything while a file streams.
        val io = FakeIo().apply {
            chunksPerFile = 8
            polls.addAll(listOf(emptyList(), listOf(arw(3)), emptyList()))
        }
        pass(io, listOf(arw(1), arw(2)), pollEveryStep = true).run()
        assertTrue(io.statusChecks >= 4)
        assertEquals(0, io.statusDuringTransfer)
        assertTrue(io.calls.none { it.startsWith("pause") })
    }
}

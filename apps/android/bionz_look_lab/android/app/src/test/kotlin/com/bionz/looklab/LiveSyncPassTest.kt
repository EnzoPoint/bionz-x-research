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
 * service, a transfer acks right after its verified download and only then
 * records the file as synced.
 */
private class FakeIo : LiveSyncIo {
    val calls = ArrayList<String>()
    val acks = ArrayList<Triple<Int, Long, String>>()
    val synced = HashSet<String>()
    val cached = HashSet<String>()
    val landedNames = HashSet<String>()
    val previewsKept = ArrayList<String>()
    val logs = ArrayList<String>()
    val views = ArrayList<LiveSyncView>()
    val progressViews = ArrayList<LiveSyncView>()
    var previewAnswer: (ManifestEntry) -> PreviewFetch = { PreviewFetch.Jpeg(byteArrayOf(-1, -40, 1)) }
    var polls = ArrayDeque<List<ManifestEntry>?>()
    var failTransferOf = -1

    /** The first copy of these seqs is bad: the camera refuses its ack (409). */
    val badFirstCopy = HashSet<Int>()
    var stopDuringTransferOf = -1
    var running = true
    var bytesPending = -1L

    /** Bytes reported by the first progress call (a resumed download starts above 0). */
    var resumeFrom = 0L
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

    override fun transfer(entry: ManifestEntry, progress: (Long) -> LiveSyncView): DownloadResult {
        calls.add("full ${entry.seqId}")
        beforeProgress()
        progressViews.add(progress(maxOf(resumeFrom, entry.sizeBytes / 2)))
        if (entry.seqId == stopDuringTransferOf) running = false
        if (entry.seqId == failTransferOf) throw IOException("Wi-Fi dropped")
        beforeProgress()
        progressViews.add(progress(entry.sizeBytes))
        val crc = if (badFirstCopy.remove(entry.seqId)) "badc0py0" else entry.crc32Hex
        val dl = DownloadResult(entry.sizeBytes, crc, resumeFrom)
        if (crc != entry.crc32Hex) {
            calls.add("ack ${entry.seqId} refused")
            throw CameraHttpException("/ack/${entry.seqId} failed with HTTP 409", 409)
        }
        ack(entry, dl.sizeBytes, dl.crc32Hex)
        synced.add(entry.name) // recorded only after the ack
        return dl
    }

    override fun ack(entry: ManifestEntry, sizeBytes: Long, crc32Hex: String) {
        calls.add("ack ${entry.seqId}")
        acks.add(Triple(entry.seqId, sizeBytes, crc32Hex))
    }

    override fun pollNew(afterSeq: Int): List<ManifestEntry>? =
        if (polls.isEmpty()) emptyList() else polls.removeFirst()

    override fun cameraBytesPending() = bytesPending
    override fun hasLanded(entry: ManifestEntry) = entry.name in landedNames
    override fun keepGoing() = running

    override fun publish(view: LiveSyncView) {
        views.add(view)
    }

    override fun log(message: String) {
        logs.add(message)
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
        pollEveryStep: Boolean = false
    ) = LiveSyncPass(
        io, entries, session, previews, freshAfterSeq, clock,
        pollIntervalNanos = if (pollEveryStep) 0L else Long.MAX_VALUE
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
    fun aStopDuringATransferEndsThePassRightAfterIt() {
        val io = FakeIo().apply { stopDuringTransferOf = 1 }
        val outcome = pass(io, listOf(jpg(1), jpg(2), jpg(3))).run()
        assertEquals(LiveSyncPass.Outcome.STOPPED, outcome)
        // The file in flight finishes with its ack; nothing else is asked.
        assertEquals(listOf("full 1", "ack 1"), io.calls)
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
        // One second passes before each progress report.
        var t = 0L
        val io = FakeIo().apply {
            resumeFrom = 20 * MB
            beforeProgress = { t += 1_000_000_000L }
        }
        LiveSyncPass(
            io, listOf(jpg(1, 24 * MB)), LiveSyncSession(), PreviewPolicy(),
            nanoTime = { t }, pollIntervalNanos = Long.MAX_VALUE
        ).run()
        // 4 MB in the second between the two reports, not 24 MB in two seconds.
        assertEquals(4.0 * MB, io.progressViews.last().rateBytesPerSec, 1.0)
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
}

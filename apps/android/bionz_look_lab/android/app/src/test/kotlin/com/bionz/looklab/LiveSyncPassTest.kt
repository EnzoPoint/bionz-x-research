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

/** A scripted camera and phone. Records every request in [calls]. */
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
    var bytesPending = -1L

    override fun isSynced(entry: ManifestEntry) = entry.name in synced
    override fun hasCachedPreview(entry: ManifestEntry) = entry.name in cached

    override fun fetchPreview(entry: ManifestEntry): PreviewFetch {
        calls.add("preview ${entry.seqId}")
        return previewAnswer(entry)
    }

    override fun onPreview(entry: ManifestEntry, jpeg: ByteArray) {
        previewsKept.add(entry.name)
    }

    override fun transfer(
        entry: ManifestEntry,
        ackNow: Boolean,
        progress: (Long) -> LiveSyncView
    ): DownloadResult {
        calls.add(if (ackNow) "full ${entry.seqId}" else "full ${entry.seqId} (ack later)")
        progressViews.add(progress(entry.sizeBytes / 2))
        if (entry.seqId == failTransferOf) throw IOException("Wi-Fi dropped")
        progressViews.add(progress(entry.sizeBytes))
        val dl = DownloadResult(entry.sizeBytes, entry.crc32Hex, 0L)
        if (ackNow) ack(entry, dl.sizeBytes, dl.crc32Hex)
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
    override fun keepGoing() = true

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
        carried: MutableMap<String, DownloadResult> = HashMap(),
        freshAfterSeq: Int = Int.MAX_VALUE,
        pollEveryStep: Boolean = false
    ) = LiveSyncPass(
        io, entries, session, previews, carried, freshAfterSeq, clock,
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
    fun previewIsNeverAcked() {
        val io = FakeIo().apply { failTransferOf = 2 }
        val carried = HashMap<String, DownloadResult>()
        try {
            pass(io, listOf(arw(1), arw(2), arw(3)), carried = carried).run()
            fail("the dropped transfer should end the pass")
        } catch (_: IOException) {
        }
        // All three previews arrived, only the one verified full file was acked.
        assertEquals(3, io.previewsKept.size)
        assertEquals(listOf(1), io.acks.map { it.first })
        assertTrue(carried.isEmpty())
        val firstAck = io.calls.indexOf("ack 1")
        assertEquals("full 1", io.calls[firstAck - 1])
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
    fun aNewShotGoesFirstAndItsAckWaitsForTheBacklog() {
        val io = FakeIo().apply { polls.add(listOf(arw(4))) }
        val carried = HashMap<String, DownloadResult>()
        pass(io, listOf(arw(1), arw(2), arw(3)), carried = carried, pollEveryStep = true).run()

        assertEquals(
            listOf(
                "preview 4", "full 4 (ack later)",
                "preview 3", "preview 2", "preview 1",
                "full 1", "ack 1", "full 2", "ack 2", "full 3", "ack 3", "ack 4"
            ),
            io.calls
        )
        // Acks stay in seq order: acking 4 first would pass 1..3 on the camera.
        assertEquals(listOf(1, 2, 3, 4), io.acks.map { it.first })
        assertTrue(carried.isEmpty())
    }

    @Test
    fun entriesNewerThanTheLastPassAreNewArrivals() {
        val io = FakeIo()
        pass(io, listOf(arw(1), arw(2), arw(3)), freshAfterSeq = 2).run()
        assertEquals(
            listOf(
                "preview 3", "full 3 (ack later)", "preview 2", "preview 1",
                "full 1", "ack 1", "full 2", "ack 2", "ack 3"
            ),
            io.calls
        )
    }

    @Test
    fun aDownloadWhoseAckWaitedIsAckedByTheNextPassWithoutDownloadingAgain() {
        val carried = HashMap<String, DownloadResult>()
        val io = FakeIo().apply {
            polls.add(listOf(arw(3)))
            failTransferOf = 1
        }
        try {
            pass(io, listOf(arw(1), arw(2)), carried = carried, pollEveryStep = true).run()
            fail("the dropped transfer should end the pass")
        } catch (_: IOException) {
        }
        assertTrue(io.acks.isEmpty())
        assertEquals(setOf("DSC00003.ARW"), carried.keys)

        // Reconnected: the camera still lists 1..3 (OFF/ON would give new seqs, same names).
        val io2 = FakeIo().apply { cached.addAll(listOf("DSC00001.ARW", "DSC00002.ARW")) }
        pass(io2, listOf(arw(1), arw(2), arw(3)), carried = carried).run()
        assertEquals(listOf("full 1", "ack 1", "full 2", "ack 2", "ack 3"), io2.calls)
        assertTrue(carried.isEmpty())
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
    fun aRestartedCameraEndsThePass() {
        val io = FakeIo().apply { polls.add(null) }
        val outcome = pass(io, listOf(arw(1)), pollEveryStep = true).run()
        assertEquals(LiveSyncPass.Outcome.CAMERA_RESTARTED, outcome)
        assertTrue(io.calls.isEmpty())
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

package com.bionz.looklab

import java.io.File
import java.util.Locale
import java.util.TreeMap
import java.util.concurrent.atomic.AtomicBoolean

// Live camera gallery: the camera's queue shown as tiles, the JPEG embedded in
// each pending .ARW fetched before the full files, and progress for the whole
// sync session. Plain Kotlin, no Android types, so the ordering and ack rules
// are unit tested on the JVM (LiveSyncPassTest).

/** Answer of GET /preview/<seq>. */
sealed class PreviewFetch {
    class Jpeg(val bytes: ByteArray) : PreviewFetch()

    /** No preview for this entry: a JPG, none embedded, or a malformed file (404, 422). */
    object NotAvailable : PreviewFetch()

    /** The camera could not read the file just now (503): worth one more try, later. */
    object Busy : PreviewFetch()

    /** The camera has no /preview route at all (WiFiSync before previews). */
    object Unsupported : PreviewFetch()

    companion object {
        private val ERROR_CODE = Regex("\"error\"\\s*:\\s*\"([A-Za-z0-9_]+)\"")

        /**
         * [contentLength] is the length the camera announced: a shorter body means
         * it closed the connection mid-stream (a read failure), so try again later.
         */
        fun classify(
            statusCode: Int,
            body: ByteArray,
            contentLength: Long? = null
        ): PreviewFetch = when (statusCode) {
            200 -> when {
                contentLength != null && body.size.toLong() != contentLength -> Busy
                isJpeg(body) -> Jpeg(body)
                else -> NotAvailable
            }
            // The route answers 404 with not_arw, unknown_seq or no_preview; an
            // older camera answers no_route (or a bare 404) for any unknown path.
            404 -> when (errorCode(body)) {
                null, "no_route" -> Unsupported
                else -> NotAvailable
            }
            503 -> Busy
            400, 405, 501 -> Unsupported
            else -> NotAvailable
        }

        private fun isJpeg(b: ByteArray) =
            b.size >= 2 && b[0] == 0xFF.toByte() && b[1] == 0xD8.toByte()

        private fun errorCode(body: ByteArray): String? =
            ERROR_CODE.find(String(body, Charsets.UTF_8))?.groupValues?.get(1)
    }
}

internal fun isArwName(name: String) = name.lowercase(Locale.US).endsWith(".arw")

/**
 * Whether to fetch previews: the ARW instant preview setting and what the camera
 * has said in this connection. Only the sync worker thread touches it.
 */
class PreviewPolicy {
    var enabled = true

    /** null until the camera answers, false once it has no /preview route. */
    var supported: Boolean? = null

    /** Entries (ManifestEntry.key) whose preview request failed on the network: not asked again. */
    val failed = HashSet<String>()

    fun wants(entry: ManifestEntry) =
        enabled && supported != false && isArwName(entry.name) && entry.key !in failed

    /** A new camera session (OFF/ON, another camera): ask again, it may have been updated. */
    fun forgetAnswer() {
        supported = null
        failed.clear()
    }
}

/**
 * Counts of one sync session: from the first file waiting on the camera until the
 * camera has nothing left. A dropped connection or an OFF/ON of the camera does not
 * end it, so the bar keeps counting; the next batch starts from zero.
 */
class LiveSyncSession {
    var filesDone = 0
        private set
    var bytesDone = 0L
        private set

    /** Files of the priority lane among [filesDone] (full files that jumped the backlog). */
    var priorityFilesDone = 0
        private set
    var isOpen = false
        private set
    private var fullWireBytes = 0L
    private var fullNanos = 0L
    private var previewWireBytes = 0L
    private var previewNanos = 0L

    fun begin() {
        if (!isOpen) reset()
        isOpen = true
    }

    fun finish() {
        isOpen = false
    }

    fun reset() {
        filesDone = 0
        bytesDone = 0L
        priorityFilesDone = 0
        fullWireBytes = 0L
        fullNanos = 0L
        previewWireBytes = 0L
        previewNanos = 0L
        isOpen = false
    }

    fun fileDone(sizeBytes: Long, wireBytes: Long, nanos: Long, priority: Boolean = false) {
        filesDone++
        if (priority) priorityFilesDone++
        bytesDone += sizeBytes
        wireDone(wireBytes, nanos)
    }

    /** Bytes moved by a download attempt, a paused one included (for the speed). */
    fun wireDone(wireBytes: Long, nanos: Long) {
        fullWireBytes += wireBytes
        fullNanos += nanos
    }

    fun previewDone(bytes: Long, nanos: Long) {
        previewWireBytes += bytes
        previewNanos += nanos
    }

    /**
     * Measured speed in bytes per second: full files of this session plus the one in
     * flight; the previews only until a full file has moved. 0 when unknown.
     */
    fun rateBytesPerSec(inflightBytes: Long, inflightNanos: Long): Double {
        val bytes = fullWireBytes + inflightBytes
        val nanos = fullNanos + inflightNanos
        if (nanos >= MIN_RATE_NANOS && bytes > 0L) return bytes * 1e9 / nanos
        if (previewNanos >= MIN_RATE_NANOS && previewWireBytes > 0L) {
            return previewWireBytes * 1e9 / previewNanos
        }
        return 0.0
    }

    companion object {
        private const val MIN_RATE_NANOS = 500_000_000L
    }
}

enum class LiveItemState(val wire: String) {
    ON_CAMERA("camera"),
    RECEIVING("receiving"),

    /** Verified, being saved to the phone's gallery. */
    SAVING("saving"),

    /**
     * On the phone and listed, while older photos still wait on the camera:
     * the tile stays in place as the photo instead of jumping to the synced
     * list, after every tile still on the camera (a "Get it now" or a new shot).
     */
    LANDED("landed")
}

data class LiveQueueItem(
    val seqId: Int,
    val name: String,
    val sizeBytes: Long,
    val state: LiveItemState,
    val hasPreview: Boolean,
    val receivedBytes: Long,
    /** Still on the camera, next in the priority lane. */
    val priority: Boolean = false,
    /** "Get it now" would bring it sooner. */
    val canAsk: Boolean = false,
    /** Its DCF folder; "" when the camera does not say. */
    val folder: String = ""
) {
    /** The camera file it is (ManifestEntry.key). */
    val key: String get() = cameraFileKey(folder, name)

    fun toMap(): Map<String, Any> = mapOf(
        "seqId" to seqId,
        "dcfName" to name,
        "folder" to folder,
        "sizeBytes" to sizeBytes,
        "state" to state.wire,
        "hasPreview" to hasPreview,
        "receivedBytes" to receivedBytes,
        "priority" to priority,
        "canAsk" to canAsk
    )
}

/** What the app shows: camera tiles (newest first) and the session's progress. */
data class LiveSyncView(
    val items: List<LiveQueueItem>,
    val filesDone: Int,
    val filesTotal: Int,
    val bytesDone: Long,
    val bytesRemaining: Long,
    val rateBytesPerSec: Double,
    val previewsDone: Int,
    val previewsTotal: Int,
    val previewsSupported: Boolean?,
    /** The priority lane: new arrivals, and photos the user asked for, still to come. */
    val newArriving: Int = 0,
    val askedArriving: Int = 0,
    /** The background lane: the backlog's files done, in all, and the bytes left. */
    val olderDone: Int = 0,
    val olderTotal: Int = 0,
    val olderBytesRemaining: Long = 0L,
    /** Files the camera keeps refusing, set aside for now (see [UnreadableFiles]). */
    val unreadable: Int = 0
) {
    /** previewsSupported is left out while the camera has not answered. */
    fun sessionMap(): Map<String, Any> = buildMap {
        put("filesDone", filesDone)
        put("filesTotal", filesTotal)
        put("bytesDone", bytesDone)
        put("bytesRemaining", bytesRemaining)
        put("rateBytesPerSec", rateBytesPerSec)
        put("previewsDone", previewsDone)
        put("previewsTotal", previewsTotal)
        previewsSupported?.let { put("previewsSupported", it) }
        put("newArriving", newArriving)
        put("askedArriving", askedArriving)
        put("olderDone", olderDone)
        put("olderTotal", olderTotal)
        put("olderBytesRemaining", olderBytesRemaining)
        put("unreadable", unreadable)
    }

    companion object {
        val EMPTY = LiveSyncView(emptyList(), 0, 0, 0L, 0L, 0.0, 0, 0, null)
    }
}

/**
 * The user's "Get it now" requests, by camera file (ManifestEntry.key: folder
 * and name; the name alone from a camera that does not say the folder): seq
 * numbers start again every camera session, files do not. Written by the app's
 * thread, read by the sync worker; the newest request goes first.
 */
class PriorityRequests {
    private val order = HashMap<String, Long>()
    private var counter = 0L
    private val changed = AtomicBoolean(false)

    @Synchronized
    fun ask(name: String) {
        order[name] = ++counter
        changed.set(true)
    }

    /** When [name] was asked for (higher is newer); 0 when it was not. */
    @Synchronized
    fun orderOf(name: String): Long = order[name] ?: 0L

    /** The file is on the phone: its request is done. */
    @Synchronized
    fun done(name: String) {
        order.remove(name)
    }

    @Synchronized
    fun clear() {
        order.clear()
        changed.set(false)
    }

    /** True once after new requests came in. */
    fun takeChanged(): Boolean = changed.getAndSet(false)
}

/**
 * Files the camera will not serve: /file answers 503, 404 or 410 (a photo
 * deleted on the card while it was queued, or one it cannot read), by
 * ManifestEntry.key. Each refusal sets the file aside for a growing wait (2 s,
 * then twice as long each time, 10 min at most) while the files after it come;
 * after [UNREADABLE_AFTER] refusals in a row it counts as unreadable for the
 * app ("1 photo could not be read"). It is asked for again whenever its wait
 * is over, and forgotten once served or no longer listed. Only with per-file
 * acks: a cumulative ack would pass it. Kept by the sync service across passes;
 * only its worker thread uses it.
 */
class UnreadableFiles(
    private val firstWaitNanos: Long = 2_000L * 1_000_000L,
    private val maxWaitNanos: Long = 10L * 60_000L * 1_000_000L
) {
    private class Refusals(var count: Int, var retryAt: Long)

    private val byKey = HashMap<String, Refusals>()

    /** The camera refused [key] once more, at [now]. */
    fun refused(key: String, now: Long) {
        val r = byKey.getOrPut(key) { Refusals(0, 0L) }
        r.count++
        // Doubled per refusal; 2^20 times the first wait is already past the cap.
        r.retryAt = now + minOf(maxWaitNanos, firstWaitNanos shl minOf(r.count - 1, 20))
    }

    /** It came, or the phone has it: no longer set aside. */
    fun served(key: String) {
        byKey.remove(key)
    }

    /** Set aside, and its wait is not over at [now]. */
    fun isWaiting(key: String, now: Long) = byKey[key]?.let { now < it.retryAt } ?: false

    /** Refused [UNREADABLE_AFTER] times in a row or more. */
    fun isUnreadable(key: String) = (byKey[key]?.count ?: 0) >= UNREADABLE_AFTER

    /** Forgets every file the camera no longer lists. */
    fun retainOnly(keys: Collection<String>) {
        byKey.keys.retainAll(keys.toSet())
    }

    fun clear() = byKey.clear()

    companion object {
        const val UNREADABLE_AFTER = 3

        /** A refusal of this file, not a lost link or a camera that restarted. */
        fun isRefusal(t: Throwable) = t is CameraHttpException && t.httpCode in REFUSALS

        private val REFUSALS = setOf(404, 410, 503)
    }
}

/**
 * How rarely the sync resumes a file with a Range request. Bytes are only
 * kept after a genuine link loss (the sync never pauses a download itself),
 * and even then at most one resume every five minutes: a Range resume of a
 * file whose CRC the camera does not know yet makes it read the whole file
 * first, and the camera restarted under such resumes. Otherwise the file
 * comes again from its start. Kept by the sync service across runs; only its
 * worker thread uses it.
 */
class ResumeBudget(private val intervalNanos: Long = RESUME_INTERVAL_MS * 1_000_000L) {
    private var lastResume: Long? = null

    /** A resume now would be within the budget. */
    fun canResume(now: Long) = lastResume.let { it == null || now - it >= intervalNanos }

    /** Spends the budget on a resume now; false when it is spent. */
    fun takeResume(now: Long): Boolean {
        if (!canResume(now)) return false
        lastResume = now
        return true
    }

    companion object {
        const val RESUME_INTERVAL_MS = 300_000L
    }
}

/** What the pass tells the transfer of one full file while it runs. */
interface TransferControl {
    /**
     * Bytes of the file on the phone so far (a resumed download starts above 0).
     * Returns the view to show.
     */
    fun progress(receivedBytes: Long): LiveSyncView

    /**
     * Asked after every chunk written, before the last one: true to stop at this
     * chunk boundary and keep the partial file, which a later request resumes
     * with a Range header.
     */
    fun shouldPause(): Boolean

    /**
     * The highest watermark the phone may store once this file is acked. With
     * per-file acks the camera's ack no longer covers every lower seq, so it is
     * the seq below the oldest file not acked yet; otherwise no cap.
     */
    val watermarkCap: Int

    /**
     * false: the bytes kept from an earlier attempt are dropped and the file
     * comes again from its start (one stream, no CRC pre-read on the camera).
     */
    val mayResume: Boolean
}

/** How the transfer of one full file ended. */
sealed class TransferEnd {
    /** Downloaded, verified, acked, and being saved. */
    class Done(val result: DownloadResult) : TransferEnd()

    /** Stopped at a chunk boundary; [keptBytes] stay in the partial file. */
    class Paused(val keptBytes: Long) : TransferEnd()
}

/** What a live pass needs from the camera and the phone. */
interface LiveSyncIo {
    /** The phone already keeps this very file (SyncStore.isSynced: not by name alone). */
    fun isSynced(entry: ManifestEntry): Boolean

    fun hasCachedPreview(entry: ManifestEntry): Boolean

    fun fetchPreview(entry: ManifestEntry): PreviewFetch

    /** Keeps a fetched preview for display. Never acks, never records the file as synced. */
    fun onPreview(entry: ManifestEntry, jpeg: ByteArray)

    /**
     * The sync's own transfer of one full file into its partial file: download
     * and verify, ack, then record it as synced (the record follows a successful
     * ack). A refused ack throws and nothing is recorded, so the next pass
     * downloads it again. It may stop early when [TransferControl.shouldPause]
     * says so; the partial file is kept, and so it is when the link drops.
     */
    fun transfer(entry: ManifestEntry, control: TransferControl): TransferEnd

    /** Acks a file the phone already keeps, with the manifest's values (dedup rule). */
    fun ack(entry: ManifestEntry, sizeBytes: Long, crc32Hex: String, watermarkCap: Int)

    /**
     * Entries queued after [afterSeq] (empty when none). null when the camera's
     * queue started again (another camera session): the pass stops.
     */
    fun pollNew(afterSeq: Int): List<ManifestEntry>?

    /** bytes_pending of the camera's last /status, or -1 when it does not say. */
    fun cameraBytesPending(): Long

    /** ring_free of the camera's last /status, or -1 when it does not say. */
    fun cameraRingFree(): Int = -1

    /** Bytes of [entry] kept from an earlier attempt (its partial file). */
    fun keptBytes(entry: ManifestEntry): Long = 0L

    /** The full file's record is saved and shown in the synced list. */
    fun hasLanded(entry: ManifestEntry): Boolean

    fun keepGoing(): Boolean

    fun publish(view: LiveSyncView)

    fun log(message: String)
}

/**
 * One pass over the camera's queue, from the manifest until nothing is left,
 * in two lanes on the camera's one connection:
 * - the priority lane: photos the user asked for ("Get it now"), newest request
 *   first, then new arrivals (seen as the queue head moving), newest first;
 * - the background lane: the backlog, previews newest first, then full files
 *   oldest first.
 *
 * What may jump depends on the camera's acks. A cumulative ack is a watermark
 * (acking seq N also passes every pending seq below N), so only previews jump
 * and full files go strictly in seq order, each acked right after its verified
 * download: the order of the sync before the live gallery. When the camera acks
 * each file on its own ("ack_mode":"per_file"), full files of the priority lane
 * jump too, each acked right after its verified download, and the phone's
 * watermark never passes a file it has not acked.
 *
 * Everything moves between files: a download in flight is never paused or
 * aborted, for a new shot, a "Get it now" or Stop (the camera restarted when
 * downloads were closed mid-file and resumed). Stop keeps the camera link
 * until the worker has left, a minute at most (runAfterWorker). New arrivals are seen by a
 * /status check between files; a photo asked for becomes the next file (its
 * preview first when it has none). Bytes kept after a lost link are resumed
 * at most once every five minutes (ResumeBudget), else the file starts over.
 * With per-file acks, records above the oldest pending one hold camera queue
 * slots, so full files stop jumping while the camera is short of them
 * (ring_free) and the oldest pending file comes next. A preview is never acked
 * and never recorded as synced. On a camera without /preview and without per-file acks, nothing can
 * jump: the pass asks for a preview once, then downloads and acks as before.
 */
class LiveSyncPass(
    private val io: LiveSyncIo,
    entries: List<ManifestEntry>,
    private val session: LiveSyncSession,
    private val previews: PreviewPolicy,
    /** Entries above this seq count as new arrivals (they arrived after we last looked). */
    private val freshAfterSeq: Int = Int.MAX_VALUE,
    private val nanoTime: () -> Long = System::nanoTime,
    private val pollIntervalNanos: Long = POLL_INTERVAL_MS * 1_000_000L,
    /** The camera acks each file on its own: full files may leave seq order. */
    private val perFileAcks: Boolean = false,
    private val requests: PriorityRequests = PriorityRequests(),
    private val resumes: ResumeBudget = ResumeBudget(),
    private val unreadable: UnreadableFiles = UnreadableFiles()
) {
    enum class Outcome { DONE, STOPPED, CAMERA_RESTARTED }

    private class Item(val entry: ManifestEntry, val fresh: Boolean) {
        var wantsPreview = false
        var previewAttempts = 0
        var previewSettled = false
        var hasPreview = false

        /** Bytes on the phone: the download in flight, or a paused one's partial file. */
        var received = 0L

        /** When the user asked for it ("Get it now"); 0 when not asked. */
        var askedAt = 0L

        /** Downloaded, verified and acked by this pass; its record is being saved. */
        var downloaded = false

        /** On the phone already: only acked, with the manifest's values. */
        var alreadySynced = false
        var acked = false
    }

    private sealed class Step(val item: Item) {
        class Preview(item: Item) : Step(item)
        class Full(item: Item) : Step(item)
    }

    private val items = TreeMap<Int, Item>()
    private var lastPollNanos = nanoTime()
    private var inflight: Item? = null

    /** First progress report of the file in flight (a resumed download starts above 0). */
    private var inflightBaseRx = -1L
    private var inflightBaseNanos = 0L
    private var extraPendingBytes = 0L

    /**
     * The camera is short of queue slots: records above the oldest pending one
     * hold theirs until it is acked, so full files stop jumping until the
     * backlog has freed some (previews still do).
     */
    private var ringTight = false

    /** Highest seq seen in this pass. */
    var maxSeq = 0
        private set

    init {
        add(entries, poll = false)
        noteRequests()
        noteCameraBytesPending()
        noteRing()
    }

    fun run(): Outcome {
        if (items.isEmpty()) return Outcome.DONE
        session.begin()
        try {
            publish()
            while (true) {
                if (!io.keepGoing()) return Outcome.STOPPED
                if (requests.takeChanged()) {
                    noteRequests()
                    publish()
                }
                val idle = nextStep() == null
                if (idle || nanoTime() - lastPollNanos >= pollIntervalNanos) {
                    if (!poll()) return Outcome.CAMERA_RESTARTED
                    if (idle && nextStep() == null) break
                }
                when (val step = nextStep() ?: continue) {
                    is Step.Preview -> preview(step.item)
                    is Step.Full -> full(step.item)
                }
            }
            session.finish()
            return Outcome.DONE
        } finally {
            inflight = null
            publish()
        }
    }

    private fun add(entries: List<ManifestEntry>, poll: Boolean) {
        for (e in entries.sortedBy { it.seqId }) {
            if (items.containsKey(e.seqId)) continue
            val item = Item(e, fresh = poll || e.seqId > freshAfterSeq)
            if (io.isSynced(e)) {
                item.alreadySynced = true
            } else {
                item.hasPreview = io.hasCachedPreview(e)
                item.wantsPreview = item.hasPreview || previews.wants(e)
                item.previewSettled = item.hasPreview
                item.askedAt = requests.orderOf(e.key)
            }
            items[e.seqId] = item
            if (e.seqId > maxSeq) maxSeq = e.seqId
        }
    }

    private fun noteRequests() {
        for (item in items.values) {
            if (!item.acked && !item.alreadySynced) item.askedAt = requests.orderOf(item.entry.key)
        }
    }

    /** Checks the camera for new arrivals; false when its queue started again. */
    private fun poll(): Boolean {
        lastPollNanos = nanoTime()
        val fresh = io.pollNew(maxSeq) ?: return false
        noteCameraBytesPending()
        noteRing()
        val before = items.size
        add(fresh.filter { it.seqId > maxSeq }, poll = true)
        if (items.size > before) publish()
        return true
    }

    /** Bytes the camera still has that the manifest does not list (normally 0). */
    private fun noteCameraBytesPending() {
        val pending = io.cameraBytesPending()
        val unacked = items.values.filter { !it.acked }.sumOf { it.entry.sizeBytes }
        extraPendingBytes = if (pending < 0L) 0L else maxOf(0L, pending - unacked)
    }

    private fun noteRing() {
        val free = io.cameraRingFree()
        ringTight = free >= 0 && (free < RING_LOW || (ringTight && free < RING_HIGH))
    }

    /** Full files of the priority lane may leave seq order now. */
    private fun fullsMayJump() = perFileAcks && !ringTight

    private fun needsPreview(i: Item) =
        i.wantsPreview && !i.previewSettled && previews.supported != false

    /** 2: asked for by the user, 1: a new arrival, 0: the backlog. */
    private fun rank(i: Item) = when {
        i.askedAt > 0L -> 2
        i.fresh -> 1
        else -> 0
    }

    /** Its full file goes before the backlog's (per-file acks only). */
    private fun fullJumps(i: Item) = fullsMayJump() && rank(i) > 0

    /** Waiting for a step of the priority lane: its preview, or its full file when it may jump. */
    private fun inPriorityLane(i: Item) =
        !i.acked && !i.alreadySynced && rank(i) > 0 && (needsPreview(i) || fullsMayJump())

    /** "Get it now" would change something: its preview can jump, or its full file can. */
    private fun canAsk(i: Item) = i.askedAt == 0L && (fullsMayJump() || needsPreview(i))

    /** New arrivals can jump something: their previews, or their full files. */
    private fun newArrivalsCanJump() =
        fullsMayJump() || (previews.enabled && previews.supported != false)

    /**
     * Its full file may be asked for now. A file the camera refused waits its
     * turn again (per-file acks only: see [UnreadableFiles]).
     */
    private fun fullDue(i: Item) = !perFileAcks || !unreadable.isWaiting(i.entry.key, nanoTime())

    private fun nextStep(): Step? {
        val pending = items.values.filter { !it.acked }
        if (pending.isEmpty()) return null
        // First attempts before the one retry of a busy file, newest first.
        fun previewOf(list: List<Item>): Item? =
            list.lastOrNull { needsPreview(it) && it.previewAttempts == 0 }
                ?: list.lastOrNull { needsPreview(it) }
        // 1. Asked for, newest request first: its preview, then its full file.
        val asked = pending.filter { it.askedAt > 0L }.sortedBy { it.askedAt }
        previewOf(asked)?.let { return Step.Preview(it) }
        if (fullsMayJump()) asked.lastOrNull { fullDue(it) }?.let { return Step.Full(it) }
        // 2. New arrivals: previews newest first, then full files oldest first.
        val (fresh, backlog) = pending.filter { it.askedAt == 0L }.partition { it.fresh }
        previewOf(fresh)?.let { return Step.Preview(it) }
        if (fullsMayJump()) fresh.firstOrNull { fullDue(it) }?.let { return Step.Full(it) }
        // 3. The backlog: previews newest first, then full files strictly in seq order
        // (past a file the camera refuses, with per-file acks).
        previewOf(backlog)?.let { return Step.Preview(it) }
        return pending.firstOrNull { fullDue(it) }?.let { Step.Full(it) }
    }

    /**
     * Asked after each chunk of a download. It never pauses it, not even for
     * Stop: closing a download mid-file and resuming it later made the camera
     * restart. A photo asked for meanwhile shows as "Up next" at once and comes
     * right after this file.
     */
    private fun duringDownload(): Boolean {
        if (requests.takeChanged()) {
            noteRequests()
            publish()
        }
        return false
    }

    private fun preview(item: Item) {
        item.previewAttempts++
        val t0 = nanoTime()
        val answer = try {
            io.fetchPreview(item.entry)
        } catch (t: Throwable) {
            // A network failure: not asked again for this entry, and the sync
            // loop retries the connection as before.
            item.previewSettled = true
            previews.failed.add(item.entry.key)
            throw t
        }
        when (answer) {
            is PreviewFetch.Jpeg -> {
                previews.supported = true
                item.previewSettled = true
                item.hasPreview = true
                session.previewDone(answer.bytes.size.toLong(), nanoTime() - t0)
                io.onPreview(item.entry, answer.bytes)
            }
            PreviewFetch.NotAvailable -> item.previewSettled = true
            PreviewFetch.Busy -> item.previewSettled = item.previewAttempts >= 2
            PreviewFetch.Unsupported -> {
                item.previewSettled = true
                if (previews.supported != false) {
                    io.log("Camera has no /preview: photos show as they arrive")
                }
                previews.supported = false
            }
        }
        publish()
    }

    /**
     * The highest watermark the phone may store after acking [acking]: with
     * per-file acks, the seq below the oldest other file not acked yet.
     */
    private fun watermarkCap(acking: Item): Int {
        if (!perFileAcks) return Int.MAX_VALUE
        val oldest = items.values.firstOrNull { !it.acked && it !== acking }
        return oldest?.let { it.entry.seqId - 1 } ?: maxSeq
    }

    /** A full file: acked if already on the phone, else transferred (or resumed). */
    private fun full(item: Item) {
        if (io.isSynced(item.entry)) {
            item.alreadySynced = true
            io.ack(item.entry, item.entry.sizeBytes, item.entry.crc32Hex, watermarkCap(item))
            item.acked = true
            requests.done(item.entry.key)
            unreadable.served(item.entry.key)
            publish()
            return
        }
        inflight = item
        val startNanos = nanoTime()
        inflightBaseRx = -1L
        // Bytes kept from a lost link are resumed only within the budget;
        // otherwise the file comes again from its start.
        val mayResume = io.keptBytes(item.entry) <= 0L || resumes.takeResume(startNanos)
        if (!mayResume) io.log("Starting ${item.entry.name} over: one resume every 5 min at most")
        publish()
        val end = try {
            io.transfer(item.entry, transferControl(item, mayResume))
        } catch (t: Throwable) {
            inflight = null
            // One photo the camera will not serve must not hold the others
            // back: set aside, the next ones come (per-file acks only).
            if (!perFileAcks || !UnreadableFiles.isRefusal(t)) throw t
            unreadable.refused(item.entry.key, nanoTime())
            item.received = 0L
            io.log("Camera refused ${item.entry.key}: ${t.message}; trying the next files")
            publish()
            return
        }
        inflight = null
        when (end) {
            is TransferEnd.Paused -> {
                val moved = if (inflightBaseRx >= 0L) end.keptBytes - inflightBaseRx else 0L
                item.received = end.keptBytes
                session.wireDone(maxOf(0L, moved), nanoTime() - startNanos)
            }
            is TransferEnd.Done -> {
                item.downloaded = true
                item.acked = true
                requests.done(item.entry.key)
                unreadable.served(item.entry.key)
                session.fileDone(
                    item.entry.sizeBytes,
                    end.result.sizeBytes - end.result.resumedFromBytes,
                    nanoTime() - startNanos,
                    priority = fullJumps(item)
                )
            }
        }
        publish()
    }

    private fun transferControl(item: Item, mayResume: Boolean) = object : TransferControl {
        override fun progress(receivedBytes: Long): LiveSyncView {
            if (inflightBaseRx < 0L) {
                inflightBaseRx = receivedBytes
                inflightBaseNanos = nanoTime()
            }
            item.received = receivedBytes
            return view()
        }

        override fun shouldPause() = duringDownload()

        override val watermarkCap = watermarkCap(item)

        override val mayResume = mayResume
    }

    private fun publish() = io.publish(view())

    fun view(): LiveSyncView {
        val live = inflight
        val waiting = items.values.filter { !it.acked && !it.alreadySynced }
        // In flight, or kept in a paused download's partial file.
        val kept = waiting.sumOf { it.received }
        // Speed of this attempt only: a resumed download starts above 0.
        val measured = live != null && inflightBaseRx >= 0L
        val wireBytes = if (measured) live!!.received - inflightBaseRx else 0L
        val wireNanos = if (measured) nanoTime() - inflightBaseNanos else 0L
        // The oldest photo not on the phone yet: a photo that landed before it
        // keeps its tile in place.
        val oldestOpen = items.values.firstOrNull {
            !it.alreadySynced && !(it.downloaded && io.hasLanded(it.entry))
        }?.entry?.seqId ?: Int.MAX_VALUE
        val shown = ArrayList<LiveQueueItem>()
        for (item in items.descendingMap().values) {
            if (shown.size >= MAX_SHOWN) break
            if (item.alreadySynced) continue
            val state = when {
                item.downloaded -> when {
                    !io.hasLanded(item.entry) -> LiveItemState.SAVING
                    item.entry.seqId > oldestOpen -> LiveItemState.LANDED
                    // In order: the synced list starts right after the tiles.
                    else -> continue
                }
                item === live -> LiveItemState.RECEIVING
                else -> LiveItemState.ON_CAMERA
            }
            val waitingTile = state == LiveItemState.ON_CAMERA
            shown.add(
                LiveQueueItem(
                    seqId = item.entry.seqId,
                    name = item.entry.name,
                    sizeBytes = item.entry.sizeBytes,
                    state = state,
                    hasPreview = item.hasPreview,
                    receivedBytes = if (waitingTile) 0L else item.received,
                    priority = waitingTile && inPriorityLane(item),
                    canAsk = waitingTile && canAsk(item),
                    folder = item.entry.folder
                )
            )
        }
        val wanted = items.values.filter { it.wantsPreview && (it.previewSettled || !it.acked) }
        val (lane, older) = waiting.partition { inPriorityLane(it) }
        val olderDone = session.filesDone - session.priorityFilesDone
        return LiveSyncView(
            items = shown,
            filesDone = session.filesDone,
            filesTotal = session.filesDone + waiting.size,
            bytesDone = session.bytesDone + kept,
            bytesRemaining = maxOf(0L, waiting.sumOf { it.entry.sizeBytes } - kept + extraPendingBytes),
            rateBytesPerSec = session.rateBytesPerSec(wireBytes, wireNanos),
            previewsDone = wanted.count { it.previewSettled },
            previewsTotal = wanted.size,
            previewsSupported = previews.supported,
            newArriving = lane.count { it.askedAt == 0L },
            askedArriving = lane.count { it.askedAt > 0L },
            olderDone = olderDone,
            olderTotal = olderDone + older.size,
            olderBytesRemaining = maxOf(
                0L,
                older.sumOf { it.entry.sizeBytes - it.received } + extraPendingBytes
            ),
            unreadable = waiting.count { unreadable.isUnreadable(it.entry.key) }
        )
    }

    companion object {
        /** How often new arrivals are checked between steps. */
        const val POLL_INTERVAL_MS = 2_000L

        /** Queue slots left under which full files stop jumping, and over which they may again. */
        const val RING_LOW = 32
        const val RING_HIGH = 96

        /** Camera tiles sent to the app at most (the counts cover everything). */
        const val MAX_SHOWN = 120
    }
}

/**
 * Tells camera sessions apart. WiFiSync restarts seq at 1 every camera session
 * while camera_id stays the same, so a new session shows as the camera_id
 * changing, or its uptime, queue head or ack going back (the ack catches an
 * OFF/ON after a long absence, when uptime and head may both be higher).
 */
class CameraSessionTracker {
    enum class Change { SAME, NEW_SESSION, OTHER_CAMERA }

    private var cameraId: String? = null
    private var uptimeMs = 0L
    private var head = 0
    private var ack = 0

    /** Notes [st] and says how it relates to the last status noted. */
    fun note(st: CameraStatus): Change {
        val change = when {
            st.cameraId != cameraId -> Change.OTHER_CAMERA
            st.uptimeMs < uptimeMs || st.queueHead < head || st.ack < ack -> Change.NEW_SESSION
            else -> Change.SAME
        }
        cameraId = st.cameraId
        uptimeMs = st.uptimeMs
        head = st.queueHead
        ack = st.ack
        return change
    }
}

/**
 * The live view the app shows, written only by the sync run that owns it. Stop
 * (or a new run) opens a new generation and clears the view, so a late write
 * from an older run, such as a download's progress after Stop, is dropped. Not
 * thread-safe by itself: the service uses it under its state lock.
 */
class LiveViewSlot {
    var view: LiveSyncView = LiveSyncView.EMPTY
        private set
    private var generation = 0

    /** Clears the view; returns the generation allowed to write it from now on. */
    fun open(): Int {
        generation++
        view = LiveSyncView.EMPTY
        return generation
    }

    fun isCurrent(gen: Int) = gen == generation

    /** Writes [next] when [gen] is the current generation; false when dropped. */
    fun write(gen: Int, next: LiveSyncView): Boolean {
        if (gen != generation) return false
        view = next
        return true
    }

    /**
     * The full file [key] (ManifestEntry.key) is saved and listed. Its tile
     * goes, unless an older tile is still on its way: then it stays in place as
     * the photo (LANDED), as the next view from the pass shows it too.
     */
    fun drop(key: String) {
        val tile = view.items.firstOrNull { it.key == key } ?: return
        val olderWaiting = view.items.any { it.seqId < tile.seqId && it.state != LiveItemState.LANDED }
        val items = if (olderWaiting) {
            view.items.map {
                if (it.key != key) {
                    it
                } else {
                    it.copy(
                        state = LiveItemState.LANDED,
                        receivedBytes = it.sizeBytes,
                        priority = false,
                        canAsk = false
                    )
                }
            }
        } else {
            view.items.filterNot { it.key == key }
        }
        view = view.copy(items = items)
    }
}

/**
 * Embedded previews of photos still on the camera, in the app's cache only. A
 * preview lives until its full file arrives (or the camera no longer lists it).
 */
class LivePreviewCache(private val dir: File) {

    /**
     * [key] is ManifestEntry.key: "<folder>/<name>" is kept in a folder of its
     * own, so two card folders' photos of the same name never share a preview;
     * a name alone (a camera that does not say the folder) at the top.
     */
    private fun fileFor(key: String): File {
        val slash = key.indexOf('/')
        return if (slash < 0) {
            File(dir, safe(key) + SUFFIX)
        } else {
            // A DCF folder has no dot: none kept, so ".." cannot leave the cache.
            val folder = safe(key.substring(0, slash)).replace('.', '_')
            File(File(dir, folder), safe(key.substring(slash + 1)) + SUFFIX)
        }
    }

    fun put(key: String, jpeg: ByteArray) {
        val target = fileFor(key)
        target.parentFile?.mkdirs()
        val tmp = File(target.parentFile, "." + target.name + ".partial")
        tmp.writeBytes(jpeg)
        if (!tmp.renameTo(target)) tmp.delete()
    }

    /**
     * The preview of [key]. A bare name finds a folder's preview only when
     * exactly one folder holds that name: never another photo's preview.
     */
    fun get(key: String): File? {
        fileFor(key).takeIf { it.isFile }?.let { return it }
        if (key.contains('/')) return null
        val name = safe(key) + SUFFIX
        return dir.listFiles()
            ?.filter { it.isDirectory }
            ?.map { File(it, name) }
            ?.singleOrNull { it.isFile }
    }

    fun has(key: String) = fileFor(key).isFile

    fun remove(key: String) {
        val file = fileFor(key)
        file.delete()
        if (file.parentFile != dir) file.parentFile?.delete() // only when empty
    }

    /** Deletes every preview whose photo is not in [keys], and the folders left empty. */
    fun retainOnly(keys: Collection<String>) {
        val keep = keys.mapTo(HashSet()) { fileFor(it).path }
        dir.listFiles()?.forEach { f ->
            if (f.isDirectory) {
                f.listFiles()?.forEach { if (it.path !in keep) it.delete() }
                f.delete() // only when empty
            } else if (f.path !in keep) {
                f.delete()
            }
        }
    }

    fun clear() = retainOnly(emptyList())

    companion object {
        private const val SUFFIX = ".jpg"

        /** Camera names are DCF names; anything else cannot escape the folder. */
        private fun safe(name: String) = name.replace(Regex("[^A-Za-z0-9._-]"), "_")
    }
}

/**
 * A verified copy left in staging, of [cameraId]; [folder] "" when unknown.
 * [mtime] is 0 when unknown: the older flat layout, or a copy that grew since
 * the camera listed it (see recordedMtime).
 */
data class StagedFile(val cameraId: String, val folder: String, val file: File, val mtime: Long = 0L)

/**
 * Where a camera file lives on its way to the phone, under [root] (the app's
 * files folder): its partial file while it downloads, then its verified copy
 * until it is saved. Keyed by the camera, the card folder, and the file's size
 * and date, so two photos of the same name (another folder, or the camera's
 * numbering started again) never resume or replace each other's bytes. Not by
 * seq: it starts again every camera session, and a camera back from sleep may
 * come back as a new session that should resume the bytes already here.
 */
class IncomingFiles(private val root: File) {

    fun partOf(cameraId: String, entry: ManifestEntry) =
        File(dirOf(PARTS, cameraId, entry), safe(entry.name) + ".part")

    fun stagedOf(cameraId: String, entry: ManifestEntry) =
        File(dirOf(STAGED, cameraId, entry), safe(entry.name))

    /**
     * Deletes the partial files of [cameraId] the camera no longer lists, the
     * older flat ones ("parts/<camera>/<name>.part") included.
     */
    fun retainParts(cameraId: String, entries: List<ManifestEntry>) {
        val keep = entries.mapTo(HashSet()) { partOf(cameraId, it).path }
        val dir = File(root, "$PARTS/${safe(cameraId)}")
        dir.walkBottomUp().forEach { f ->
            if (f.isFile && f.path !in keep) f.delete()
            // Only empty folders go.
            if (f.isDirectory && f != dir) f.delete()
        }
    }

    /** Every staged copy, of every camera, older flat layout included. */
    fun staged(): List<StagedFile> {
        val out = ArrayList<StagedFile>()
        for (camDir in File(root, STAGED).listFiles().orEmpty()) {
            if (!camDir.isDirectory) continue
            camDir.walkTopDown().filter { it.isFile }.forEach { f ->
                val parts = f.relativeTo(camDir).path.split(File.separatorChar)
                // <folder>/<size>-<date>/<name>, or <name> before folders.
                val folder = if (parts.size == 3 && parts[0] != NO_FOLDER) parts[0] else ""
                val mtime = if (parts.size == 3) listedMtime(parts[1], f) else 0L
                out.add(StagedFile(camDir.name, folder, f, mtime))
            }
        }
        return out
    }

    /** The date in "<size>-<date>", when [file] still has the size it was listed with. */
    private fun listedMtime(sizeAndDate: String, file: File): Long {
        val listedSize = sizeAndDate.substringBefore('-').toLongOrNull()
        val mtime = sizeAndDate.substringAfter('-', "").toLongOrNull() ?: 0L
        return if (listedSize == file.length()) mtime else 0L
    }

    /** Deletes [file]'s folders when empty, never the camera's own. */
    fun pruneAfter(file: File) {
        var dir = file.parentFile
        // "verified/<camera>/<folder>/<size>-<date>": the last two only.
        while (dir != null && dir.relativeTo(root).path.split(File.separatorChar).size >= 3) {
            if (!dir.delete()) return
            dir = dir.parentFile
        }
    }

    private fun dirOf(kind: String, cameraId: String, entry: ManifestEntry): File {
        val folder = if (entry.folder.isEmpty()) NO_FOLDER else safe(entry.folder)
        return File(root, "$kind/${safe(cameraId)}/$folder/${entry.sizeBytes}-${entry.mtime}")
    }

    companion object {
        private const val PARTS = "parts"
        private const val STAGED = "verified"
        private const val NO_FOLDER = "_"

        /** Names come from the camera: nothing can leave its folder. */
        fun safe(name: String): String {
            val s = name.replace(Regex("[^A-Za-z0-9._-]"), "_")
            return if (s.isEmpty() || s.all { it == '.' }) "_" else s
        }
    }
}

package com.bionz.looklab

import java.io.File
import java.util.Locale
import java.util.TreeMap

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

    /** Entries whose preview request failed on the network: not asked again. */
    val failed = HashSet<String>()

    fun wants(entry: ManifestEntry) =
        enabled && supported != false && isArwName(entry.name) && entry.name !in failed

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
        fullWireBytes = 0L
        fullNanos = 0L
        previewWireBytes = 0L
        previewNanos = 0L
        isOpen = false
    }

    fun fileDone(sizeBytes: Long, wireBytes: Long, nanos: Long) {
        filesDone++
        bytesDone += sizeBytes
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
    SAVING("saving")
}

data class LiveQueueItem(
    val seqId: Int,
    val name: String,
    val sizeBytes: Long,
    val state: LiveItemState,
    val hasPreview: Boolean,
    val receivedBytes: Long
) {
    fun toMap(): Map<String, Any> = mapOf(
        "seqId" to seqId,
        "dcfName" to name,
        "sizeBytes" to sizeBytes,
        "state" to state.wire,
        "hasPreview" to hasPreview,
        "receivedBytes" to receivedBytes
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
    val previewsSupported: Boolean?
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
    }

    companion object {
        val EMPTY = LiveSyncView(emptyList(), 0, 0, 0L, 0L, 0.0, 0, 0, null)
    }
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
     * The sync's own transfer of one full file: download and verify, ack, then
     * record it as synced (the record follows a successful ack). A refused ack
     * throws and nothing is recorded, so the next pass downloads it again.
     * [progress] gets the bytes received so far and returns the view to show.
     */
    fun transfer(entry: ManifestEntry, progress: (Long) -> LiveSyncView): DownloadResult

    /** Acks a file the phone already keeps, with the manifest's values (dedup rule). */
    fun ack(entry: ManifestEntry, sizeBytes: Long, crc32Hex: String)

    /**
     * Entries queued after [afterSeq] (empty when none). null when the camera's
     * queue started again (another camera session): the pass stops.
     */
    fun pollNew(afterSeq: Int): List<ManifestEntry>?

    /** bytes_pending of the camera's last /status, or -1 when it does not say. */
    fun cameraBytesPending(): Long

    /** The full file's record is saved and shown in the synced list. */
    fun hasLanded(entry: ManifestEntry): Boolean

    fun keepGoing(): Boolean

    fun publish(view: LiveSyncView)

    fun log(message: String)
}

/**
 * One pass over the camera's queue, from the manifest until nothing is left.
 *
 * Full files go strictly in seq order, oldest first, each acked right after its
 * verified download: the download and ack order of the sync before the live
 * gallery. Only previews are reordered: those of new arrivals first, then those
 * of everything already queued, newest first, so the whole card shows quickly.
 * New arrivals are spotted with a cheap /status check between steps, never with
 * the long poll, which only runs once the pass is over. Every request is
 * sequential: the camera serves one connection at a time.
 *
 * A camera ack is a watermark (acking seq N also passes every pending seq below
 * N), which is why full files never jump the queue. A preview is never acked and
 * never recorded as synced. On a camera without /preview, the pass asks once and
 * then downloads and acks exactly as before.
 */
class LiveSyncPass(
    private val io: LiveSyncIo,
    entries: List<ManifestEntry>,
    private val session: LiveSyncSession,
    private val previews: PreviewPolicy,
    /** Entries above this seq count as new arrivals (they arrived after we last looked). */
    private val freshAfterSeq: Int = Int.MAX_VALUE,
    private val nanoTime: () -> Long = System::nanoTime,
    private val pollIntervalNanos: Long = POLL_INTERVAL_MS * 1_000_000L
) {
    enum class Outcome { DONE, STOPPED, CAMERA_RESTARTED }

    private class Item(val entry: ManifestEntry, val fresh: Boolean) {
        var wantsPreview = false
        var previewAttempts = 0
        var previewSettled = false
        var hasPreview = false
        var received = 0L

        /** Downloaded, verified and acked by this pass; its record is being saved. */
        var downloaded = false

        /** On the phone already: only acked, with the manifest's values. */
        var alreadySynced = false
        var acked = false
    }

    private sealed class Step {
        class Preview(val item: Item) : Step()
        class Full(val item: Item) : Step()
    }

    private val items = TreeMap<Int, Item>()
    private var lastPollNanos = nanoTime()
    private var inflight: Item? = null

    /** First progress report of the file in flight (a resumed download starts above 0). */
    private var inflightBaseRx = -1L
    private var inflightBaseNanos = 0L
    private var extraPendingBytes = 0L

    /** Highest seq seen in this pass. */
    var maxSeq = 0
        private set

    init {
        add(entries, poll = false)
        noteCameraBytesPending()
    }

    fun run(): Outcome {
        if (items.isEmpty()) return Outcome.DONE
        session.begin()
        try {
            publish()
            while (true) {
                if (!io.keepGoing()) return Outcome.STOPPED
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
            }
            items[e.seqId] = item
            if (e.seqId > maxSeq) maxSeq = e.seqId
        }
    }

    /** Checks the camera for new arrivals; false when its queue started again. */
    private fun poll(): Boolean {
        lastPollNanos = nanoTime()
        val fresh = io.pollNew(maxSeq) ?: return false
        noteCameraBytesPending()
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

    private fun needsPreview(i: Item) =
        i.wantsPreview && !i.previewSettled && previews.supported != false

    private fun nextStep(): Step? {
        val pending = items.values.filter { !it.acked }
        if (pending.isEmpty()) return null
        // Previews: new arrivals first, newest first; first attempts before the
        // one retry of a busy file.
        fun previewOf(list: List<Item>): Item? =
            list.lastOrNull { needsPreview(it) && it.previewAttempts == 0 }
                ?: list.lastOrNull { needsPreview(it) }
        val (fresh, backlog) = pending.partition { it.fresh }
        previewOf(fresh)?.let { return Step.Preview(it) }
        previewOf(backlog)?.let { return Step.Preview(it) }
        // Full files: strictly in seq order.
        return Step.Full(pending.first())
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
            previews.failed.add(item.entry.name)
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

    /** The head of the queue: acked if already on the phone, else transferred. */
    private fun full(item: Item) {
        if (io.isSynced(item.entry)) {
            item.alreadySynced = true
            io.ack(item.entry, item.entry.sizeBytes, item.entry.crc32Hex)
            item.acked = true
            publish()
            return
        }
        inflight = item
        val startNanos = nanoTime()
        inflightBaseRx = -1L
        item.received = 0L
        publish()
        val dl = io.transfer(item.entry) { rx ->
            if (inflightBaseRx < 0L) {
                inflightBaseRx = rx
                inflightBaseNanos = nanoTime()
            }
            item.received = rx
            view()
        }
        inflight = null
        item.downloaded = true
        item.acked = true
        session.fileDone(
            item.entry.sizeBytes,
            dl.sizeBytes - dl.resumedFromBytes,
            nanoTime() - startNanos
        )
        publish()
    }

    private fun publish() = io.publish(view())

    fun view(): LiveSyncView {
        val live = inflight
        val waiting = items.values.filter { !it.acked && !it.alreadySynced }
        val inflightRx = live?.received ?: 0L
        // Speed of this attempt only: a resumed download starts above 0.
        val measured = live != null && inflightBaseRx >= 0L
        val wireBytes = if (measured) inflightRx - inflightBaseRx else 0L
        val wireNanos = if (measured) nanoTime() - inflightBaseNanos else 0L
        val shown = ArrayList<LiveQueueItem>()
        for (item in items.descendingMap().values) {
            if (shown.size >= MAX_SHOWN) break
            if (item.alreadySynced) continue
            val state = when {
                item.downloaded -> {
                    // Saved and shown in the synced list: its tile goes.
                    if (io.hasLanded(item.entry)) continue
                    LiveItemState.SAVING
                }
                item === live -> LiveItemState.RECEIVING
                else -> LiveItemState.ON_CAMERA
            }
            shown.add(
                LiveQueueItem(
                    seqId = item.entry.seqId,
                    name = item.entry.name,
                    sizeBytes = item.entry.sizeBytes,
                    state = state,
                    hasPreview = item.hasPreview,
                    receivedBytes = if (state == LiveItemState.ON_CAMERA) 0L else item.received
                )
            )
        }
        val wanted = items.values.filter { it.wantsPreview && (it.previewSettled || !it.acked) }
        return LiveSyncView(
            items = shown,
            filesDone = session.filesDone,
            filesTotal = session.filesDone + waiting.size,
            bytesDone = session.bytesDone + inflightRx,
            bytesRemaining = maxOf(
                0L,
                waiting.sumOf { it.entry.sizeBytes } - inflightRx + extraPendingBytes
            ),
            rateBytesPerSec = session.rateBytesPerSec(wireBytes, wireNanos),
            previewsDone = wanted.count { it.previewSettled },
            previewsTotal = wanted.size,
            previewsSupported = previews.supported
        )
    }

    companion object {
        /** How often new arrivals are checked between steps. */
        const val POLL_INTERVAL_MS = 2_000L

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

    /** The full file of [name] is saved and listed: its tile goes. */
    fun drop(name: String) {
        view = view.copy(items = view.items.filterNot { it.name == name })
    }
}

/**
 * Embedded previews of photos still on the camera, in the app's cache only. A
 * preview lives until its full file arrives (or the camera no longer lists it).
 */
class LivePreviewCache(private val dir: File) {

    private fun fileFor(name: String) = File(dir, safe(name) + SUFFIX)

    fun put(name: String, jpeg: ByteArray) {
        dir.mkdirs()
        val tmp = File(dir, "." + safe(name) + ".partial")
        tmp.writeBytes(jpeg)
        if (!tmp.renameTo(fileFor(name))) tmp.delete()
    }

    fun get(name: String): File? = fileFor(name).takeIf { it.isFile }

    fun has(name: String) = fileFor(name).isFile

    fun remove(name: String) {
        fileFor(name).delete()
    }

    /** Deletes every preview whose photo is not in [names]. */
    fun retainOnly(names: Collection<String>) {
        val keep = names.mapTo(HashSet()) { safe(it) + SUFFIX }
        dir.listFiles()?.forEach { if (it.name !in keep) it.delete() }
    }

    fun clear() = retainOnly(emptyList())

    companion object {
        private const val SUFFIX = ".jpg"

        /** Camera names are DCF names; anything else cannot escape the folder. */
        private fun safe(name: String) = name.replace(Regex("[^A-Za-z0-9._-]"), "_")
    }
}

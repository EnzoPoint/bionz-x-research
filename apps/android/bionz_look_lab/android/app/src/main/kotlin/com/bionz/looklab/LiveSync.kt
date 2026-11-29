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

        fun classify(statusCode: Int, body: ByteArray): PreviewFetch = when (statusCode) {
            200 -> if (isJpeg(body)) Jpeg(body) else NotAvailable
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
    /** The phone already keeps this file (today's dedup rule). */
    fun isSynced(entry: ManifestEntry): Boolean

    fun hasCachedPreview(entry: ManifestEntry): Boolean

    fun fetchPreview(entry: ManifestEntry): PreviewFetch

    /** Keeps a fetched preview for display. Never acks, never records the file as synced. */
    fun onPreview(entry: ManifestEntry, jpeg: ByteArray)

    /**
     * Downloads, verifies and saves the full file. With [ackNow] it acks right after
     * the verified download, as the sync always did; otherwise the pass acks later,
     * in seq order. [progress] gets the bytes received and returns the view to show.
     */
    fun transfer(
        entry: ManifestEntry,
        ackNow: Boolean,
        progress: (Long) -> LiveSyncView
    ): DownloadResult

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
 * Order: new arrivals first (preview, then full file, newest first), then the
 * previews of everything already queued (newest first, so the whole card shows
 * quickly), then those full files oldest first. New arrivals are spotted with a
 * cheap /status check between steps, never with the long poll, which only runs once
 * the pass is over. Every request is sequential: the camera serves one connection
 * at a time.
 *
 * Acks: a camera ack is a watermark (acking seq N also passes every pending seq
 * below N), so a file is acked only once every lower seq of the pass is acked. A
 * new arrival downloaded ahead of the backlog keeps its ack until the backlog
 * reaches it; [carried] remembers it if the pass ends first. A preview is never
 * acked and never recorded as synced.
 */
class LiveSyncPass(
    private val io: LiveSyncIo,
    entries: List<ManifestEntry>,
    private val session: LiveSyncSession,
    private val previews: PreviewPolicy,
    private val carried: MutableMap<String, DownloadResult>,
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
        var download: DownloadResult? = null

        /** Downloaded by an earlier pass, only its ack is left. */
        var carriedIn = false
        var alreadySynced = false
        var acked = false
        val complete get() = download != null || alreadySynced
    }

    private sealed class Step {
        class Preview(val item: Item) : Step()
        class Full(val item: Item) : Step()
    }

    private val items = TreeMap<Int, Item>()
    private var lastPollNanos = nanoTime()
    private var inflight: Item? = null
    private var inflightStartNanos = 0L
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
                flushAcks()
                val idle = nextStep() == null
                if (idle || nanoTime() - lastPollNanos >= pollIntervalNanos) {
                    val added = poll() ?: return Outcome.CAMERA_RESTARTED
                    if (idle && added == 0 && nextStep() == null) break
                }
                when (val step = nextStep() ?: continue) {
                    is Step.Preview -> preview(step.item)
                    is Step.Full -> full(step.item)
                }
            }
            flushAcks()
            session.finish()
            return Outcome.DONE
        } finally {
            inflight = null
            publish()
        }
    }

    private fun add(entries: List<ManifestEntry>, poll: Boolean): Int {
        var added = 0
        for (e in entries.sortedBy { it.seqId }) {
            if (items.containsKey(e.seqId)) continue
            val item = Item(e, fresh = poll || e.seqId > freshAfterSeq)
            val earlier = carried[e.name]?.takeIf { it.sizeBytes == e.sizeBytes }
            when {
                earlier != null -> {
                    item.download = earlier
                    item.carriedIn = true
                }
                io.isSynced(e) -> item.alreadySynced = true
                else -> {
                    item.hasPreview = io.hasCachedPreview(e)
                    item.wantsPreview = item.hasPreview || previews.wants(e)
                    item.previewSettled = item.hasPreview
                    added++
                }
            }
            items[e.seqId] = item
            if (e.seqId > maxSeq) maxSeq = e.seqId
        }
        return added
    }

    /** Checks the camera for new arrivals; null when its queue started again. */
    private fun poll(): Int? {
        lastPollNanos = nanoTime()
        val fresh = io.pollNew(maxSeq) ?: return null
        noteCameraBytesPending()
        val added = add(fresh.filter { it.seqId > maxSeq }, poll = true)
        if (added > 0) publish()
        return added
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
        val pending = items.values.filter { !it.complete }
        if (pending.isEmpty()) return null
        val (fresh, backlog) = pending.partition { it.fresh }
        // Previews: first attempts before the one retry of a busy file.
        fun previewOf(list: List<Item>): Item? =
            list.lastOrNull { needsPreview(it) && it.previewAttempts == 0 }
                ?: list.lastOrNull { needsPreview(it) }
        previewOf(fresh)?.let { return Step.Preview(it) }
        fresh.lastOrNull()?.let { return Step.Full(it) }
        previewOf(backlog)?.let { return Step.Preview(it) }
        return Step.Full(backlog.first())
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

    private fun full(item: Item) {
        if (io.isSynced(item.entry)) {
            item.alreadySynced = true
            publish()
            return
        }
        val ackNow = items.headMap(item.entry.seqId).values.all { it.acked }
        inflight = item
        inflightStartNanos = nanoTime()
        item.received = 0L
        publish()
        val dl = io.transfer(item.entry, ackNow) { rx ->
            item.received = rx
            view()
        }
        val nanos = nanoTime() - inflightStartNanos
        inflight = null
        item.download = dl
        item.acked = ackNow
        if (!ackNow) carried[item.entry.name] = dl
        session.fileDone(item.entry.sizeBytes, dl.sizeBytes - dl.resumedFromBytes, nanos)
        publish()
    }

    /** Acks every completed file at the head of the pass, in seq order. */
    private fun flushAcks() {
        for (item in items.values) {
            if (item.acked) continue
            if (!item.complete) return
            val dl = item.download
            if (dl != null) {
                io.ack(item.entry, dl.sizeBytes, dl.crc32Hex)
            } else {
                // Already on the phone: the values the sync always sent.
                io.ack(item.entry, item.entry.sizeBytes, item.entry.crc32Hex)
            }
            item.acked = true
            carried.remove(item.entry.name)
        }
    }

    private fun publish() = io.publish(view())

    fun view(): LiveSyncView {
        val live = inflight
        val incomplete = items.values.filter { !it.complete }
        val inflightRx = live?.received ?: 0L
        val inflightNanos = if (live != null) nanoTime() - inflightStartNanos else 0L
        val shown = ArrayList<LiveQueueItem>()
        for (item in items.descendingMap().values) {
            if (shown.size >= MAX_SHOWN) break
            // Already on the phone, or saved and shown in the synced list.
            if (item.alreadySynced || item.carriedIn) continue
            val state = when {
                item.download != null -> {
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
        val wanted = items.values.filter { it.wantsPreview && (it.previewSettled || !it.complete) }
        return LiveSyncView(
            items = shown,
            filesDone = session.filesDone,
            filesTotal = session.filesDone + incomplete.size,
            bytesDone = session.bytesDone + inflightRx,
            bytesRemaining = maxOf(
                0L,
                incomplete.sumOf { it.entry.sizeBytes } - inflightRx + extraPendingBytes
            ),
            rateBytesPerSec = session.rateBytesPerSec(inflightRx, inflightNanos),
            previewsDone = wanted.count { it.previewSettled },
            previewsTotal = wanted.size,
            previewsSupported = previews.supported
        )
    }

    companion object {
        /** How often new arrivals are checked between steps. */
        const val POLL_INTERVAL_MS = 2_000L

        /** Camera tiles sent to the app at most (the counts cover everything). */
        const val MAX_SHOWN = 300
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
        val tmp = File(dir, ".partial")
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

package com.bionz.looklab

import java.io.File
import java.time.LocalDateTime
import java.time.ZoneOffset
import java.time.format.DateTimeParseException
import java.util.Locale
import org.json.JSONObject

// The camera's card through its catalog (WiFiSync "catalog":1): the
// previews of the whole card come to the phone by themselves, and a full file
// only when the user asks for it (one photo, or "Download all files", which
// Pause holds and Cancel drops). Plain Kotlin, no Android types, so the rules
// are unit tested on the JVM (CatalogPassTest); the ledger is CardLedger.

/** One file of the camera's card, as GET /catalog lists it. */
data class CardEntry(
    val folder: String,
    val name: String,
    val ext: String,
    val sizeBytes: Long,
    /**
     * The file's date: the camera's clock time (it has no zone) in seconds,
     * counted as if it were UTC, so its day is the camera's day wherever the
     * phone is; 0 when the camera does not say.
     */
    val date: Long = 0L,
    /** The FAT read-only bit (Protect); null when the camera does not say. */
    val protected: Boolean? = null
) {
    val key: String get() = cameraFileKey(folder, name)
}

/**
 * A page of GET /catalog: its files, what to pass as "after" for the next
 * one (a file key, or a bare folder when the camera cut the page on its
 * time limit), [done] once nothing comes after it, and [seen], the
 * directory entries the camera walked for it (-1 when it does not say).
 */
data class CatalogPage(val entries: List<CardEntry>, val next: String?, val done: Boolean, val seen: Int = -1) {
    /**
     * No photo, though the camera walked entries: a listing the camera may
     * have cut. Never read as "nothing there".
     */
    val suspicious: Boolean get() = entries.isEmpty() && seen > 0
}

/**
 * The card folder of the camera's queue entries when the queue does not say
 * it: the one folder WiFiSync watches ("dcim_dir" "A:/DCIM/102MSDCF"), unless
 * it follows every folder ("all_folders"); null when it cannot be told.
 */
fun queueFolderOf(dcimDir: String, allFolders: Boolean): String? {
    if (allFolders) return null
    return dcimDir.trimEnd('/').substringAfterLast('/').takeIf { CatalogFormat.isDcfFolder(it) }
}

/** [entries] with the watched [folder] where they say none. */
fun withQueueFolder(entries: List<ManifestEntry>, folder: String?): List<ManifestEntry> =
    if (folder == null) entries else entries.map { if (it.folder.isEmpty()) it.copy(folder = folder) else it }

/**
 * A camera without a catalog serves a full file only while its queue lists
 * it (/file/<seq>): the files of [asked] (asked for, not on the phone yet)
 * that [queue] does not list cannot come. Asked from a card list kept from
 * an earlier WiFiSync, or with the camera off, they would wait for ever.
 */
fun unservableRequests(asked: Collection<CardRow>, queue: Collection<ManifestEntry>): List<CardRow> {
    val listed = queue.mapTo(HashSet()) { CardLedger.rowKey(it.folder, it.name, it.sizeBytes) }
    return asked.filter { it.requestedMs > 0L && !it.downloaded && it.rowKey !in listed }
}

/**
 * A read of the whole catalog in progress: where it is, and every file it
 * listed. Kept across busy answers and pauses for new photos, so the read
 * goes on from its cursor instead of starting over. [suspicious] once a
 * page looked cut: that read never marks a photo gone from the card.
 */
class CatalogScan(val cameraId: String) {
    var cursor: String? = null
    val listed = HashSet<String>()

    /** The photos listed so far ("folder/stem": a RAW+JPG pair is one), as the app counts them. */
    val photos = HashSet<String>()
    var suspicious = false
}

/**
 * A whole card read that lists no file while the ledger still has files on
 * that card is not trusted alone: a card taken out or not mounted yet, or an
 * older WiFiSync answering "no A:/DCIM" for a moment, would empty the
 * gallery. Such a read marks nothing gone; the next whole read of the same
 * camera, empty too, confirms it (a formatted or new, empty card). A read
 * that lists any file is trusted as before.
 */
class EmptyReadGuard {
    private var unconfirmedCamera: String? = null

    /**
     * Whether the whole read of [cameraId] that listed [listed] files may mark
     * files gone; [onCard] counts the files the ledger has on that card.
     */
    fun mayMarkGone(cameraId: String, listed: Int, onCard: Int): Boolean {
        val confirmed = listed > 0 || onCard == 0 || unconfirmedCamera == cameraId
        unconfirmedCamera = if (confirmed) null else cameraId
        return confirmed
    }
}

/**
 * Reads the catalog page by page from [scan]'s cursor, handing each page's
 * files to [onPage]. After each page but the last, [between] runs (a pause,
 * so the camera's worker serves the queue in between) and may stop the
 * read (false: new photos first; it goes on later from the cursor). Returns
 * true once the last page came. A page that does not move the cursor, or
 * more than [maxPages] pages, throws: the sync loop retries after a pause.
 *
 * An empty page from a camera that walked entries ([CatalogPage.suspicious],
 * done or not) stops the read the same way: [log] says so, the scan is
 * marked suspicious (it will mark nothing gone), and the cursor moves only
 * to a later bare folder the camera gave.
 */
fun readCatalogPages(
    fetch: (after: String?) -> CatalogPage,
    scan: CatalogScan,
    onPage: (List<CardEntry>) -> Unit,
    between: () -> Boolean,
    log: (String) -> Unit = {},
    maxPages: Int = 1000,
    /** After each page's files are in [scan] (its photos counted). */
    onListed: () -> Unit = {}
): Boolean {
    repeat(maxPages) {
        val page = fetch(scan.cursor)
        if (page.suspicious) {
            scan.suspicious = true
            val next = page.next
            if (!page.done && next != null && next != scan.cursor) scan.cursor = next
            log("Card listing after ${scan.cursor ?: "the start"}: no photo though ${page.seen} entries were walked; read again later")
            throw CameraHttpException("/catalog page empty with seen=${page.seen}", 503, "suspicious_page")
        }
        if (page.entries.isNotEmpty()) onPage(page.entries)
        for (e in page.entries) {
            scan.listed.add(CardLedger.rowKey(e.folder, e.name, e.sizeBytes))
            scan.photos.add(cameraFileKey(e.folder, e.name.substringBeforeLast('.')))
        }
        onListed()
        if (page.done) return true
        val next = page.next ?: throw CameraHttpException("/catalog gave no next page after ${scan.cursor}")
        if (next == scan.cursor && page.entries.isEmpty()) {
            throw CameraHttpException("/catalog did not move past $next")
        }
        scan.cursor = next
        if (!between()) return false
    }
    throw CameraHttpException("/catalog longer than $maxPages pages")
}

/**
 * The phone's record of one file of a camera's card (see CardLedger). [preview]
 * is [PREVIEW_NONE] before it was asked for, [PREVIEW_FETCHED] once fetched,
 * or [PREVIEW_UNAVAILABLE] when the camera has none for it.
 */
data class CardRow(
    val folder: String,
    val name: String,
    val sizeBytes: Long,
    val ext: String = name.substringAfterLast('.', ""),
    val date: Long = 0L,
    val protected: Boolean? = null,
    val firstSeenMs: Long = 0L,
    /** On the card at first contact: not a new photo. */
    val baseline: Boolean = false,
    val onCard: Boolean = true,
    val preview: Int = PREVIEW_NONE,
    val downloaded: Boolean = false,
    /** Its entry in the camera's queue was acknowledged. */
    val acked: Boolean = false,
    /** When the user asked for its full file; 0 when not asked. */
    val requestedMs: Long = 0L,
    /**
     * Asked for one photo (a download from its sheet, or for an export):
     * it comes first and Pause does not hold it. false: part of "Download
     * all files", which Pause holds.
     */
    val urgent: Boolean = false
) {
    val key: String get() = cameraFileKey(folder, name)

    /** The photo it belongs to: a RAW+JPG pair shares one ("100MSDCF/DSC00001"). */
    val photoKey: String get() = cameraFileKey(folder, name.substringBeforeLast('.'))

    val isRaw: Boolean get() = isArwName(name)

    val rowKey: String get() = CardLedger.rowKey(folder, name, sizeBytes)

    /** The camera can serve it by name: a DCF folder and a DCF file name (a queue entry may lack its folder). */
    val servable: Boolean get() = CatalogFormat.isDcfFolder(folder) && CatalogFormat.isDcfName(name)

    /** For the transfer code, which works on manifest entries: no seq, no CRC, date unknown. */
    fun asManifestEntry() = ManifestEntry(0, name, ext, sizeBytes, 0L, "", folder)

    fun toMap(previewCached: Boolean): Map<String, Any> = buildMap {
        put("folder", folder)
        put("name", name)
        put("ext", ext)
        put("sizeBytes", sizeBytes)
        put("date", date)
        protected?.let { put("protected", it) }
        put("baseline", baseline)
        put("onCard", onCard)
        put("preview", previewCached)
        put("previewState", preview)
        put("downloaded", downloaded)
        put("requested", requestedMs > 0L)
        put("urgent", urgent)
    }

    companion object {
        const val PREVIEW_NONE = 0
        const val PREVIEW_FETCHED = 1
        const val PREVIEW_UNAVAILABLE = 2
    }
}

/** Reads the camera's catalog answers. Tolerant of the field names WiFiSync may use. */
object CatalogFormat {
    /**
     * A /catalog page (mods/wifisync, "catalog":1): {"after","limit",
     * "files":[{"folder","name","ext","size","date","protected"}],"count",
     * "next","done","seen","ms"}. "date" is "YYYY-MM-DDTHH:MM:SS" in the
     * camera's clock time, or null; "protected" true, false or null.
     */
    fun page(json: String): CatalogPage {
        val j = JSONObject(json)
        val files = j.optJSONArray("files")
        val out = ArrayList<CardEntry>()
        if (files != null) {
            for (i in 0 until files.length()) {
                val f = files.optJSONObject(i) ?: continue
                val name = f.optString("name", "")
                if (!isDcfName(name)) continue
                // Served by folder and name only: a file without its DCF folder cannot be asked for.
                val folder = if (f.isNull("folder")) "" else f.optString("folder", "")
                if (!isDcfFolder(folder)) continue
                out.add(
                    CardEntry(
                        folder = folder,
                        name = name,
                        ext = f.optString("ext", name.substringAfterLast('.', "")).uppercase(Locale.US),
                        sizeBytes = f.optLong("size", 0L),
                        date = dateOf(f.opt("date")),
                        protected = when {
                            !f.has("protected") || f.isNull("protected") -> null
                            else -> f.optBoolean("protected", f.optInt("protected", 0) != 0)
                        }
                    )
                )
            }
        }
        val next = if (j.isNull("next")) null else j.optString("next", "").ifEmpty { null }
        return CatalogPage(out, next, j.optBoolean("done", false), j.optInt("seen", -1))
    }

    /**
     * Seconds of the camera's clock time counted as UTC (see CardEntry.date);
     * 0 for null or a date that does not read.
     */
    fun dateOf(v: Any?): Long = when (v) {
        is Number -> v.toLong()
        is String -> try {
            LocalDateTime.parse(v).toEpochSecond(ZoneOffset.UTC)
        } catch (_: DateTimeParseException) {
            0L
        }
        else -> 0L
    }

    /** A DCF file name ("DSC00001.ARW", "_DSC0001.ARW"): what the camera serves by name. */
    fun isDcfName(name: String) = DCF_NAME.matches(name)

    /** A DCF folder ("100MSDCF"). */
    fun isDcfFolder(folder: String) = DCF_FOLDER.matches(folder)

    private val DCF_NAME = Regex("[A-Za-z0-9_]{4}[0-9]{4}\\.[A-Za-z0-9]{3}")
    private val DCF_FOLDER = Regex("[1-9][0-9]{2}[A-Za-z0-9_]{5}")
}

/**
 * Embedded previews of a camera's card, kept by camera, folder and name, so
 * the gallery shows them with the camera off. No size cap: the phone keeps
 * them; when it runs out of space, the write fails (ENOSPC) and the app says
 * the phone is full.
 */
class CardPreviewCache(private val root: File) {

    fun fileFor(cameraId: String, folder: String, name: String): File {
        val dir = File(File(root, safe(cameraId)), if (folder.isEmpty()) "_" else safe(folder).replace('.', '_'))
        return File(dir, safe(name) + ".jpg")
    }

    fun has(cameraId: String, folder: String, name: String) = fileFor(cameraId, folder, name).isFile

    /** Keeps [jpeg]; throws when it cannot be written (a full phone: the sync says so). */
    fun put(cameraId: String, folder: String, name: String, jpeg: ByteArray) {
        val target = fileFor(cameraId, folder, name)
        target.parentFile?.mkdirs()
        val tmp = File(target.parentFile, "." + target.name + ".partial")
        try {
            tmp.writeBytes(jpeg)
        } catch (e: java.io.IOException) {
            tmp.delete()
            throw e
        }
        if (!tmp.renameTo(target)) tmp.delete()
    }

    fun remove(cameraId: String, folder: String, name: String) {
        fileFor(cameraId, folder, name).delete()
    }

    /**
     * The preview of "folder/name" ([key]) of any camera, the newest when
     * two cameras have one (the editor opens a card photo by its key).
     */
    fun find(key: String): File? {
        val slash = key.lastIndexOf('/')
        if (slash <= 0) return null
        val folder = safe(key.substring(0, slash)).replace('.', '_')
        val name = safe(key.substring(slash + 1)) + ".jpg"
        return root.listFiles()
            ?.map { File(File(it, folder), name) }
            ?.filter { it.isFile }
            ?.maxByOrNull { it.lastModified() }
    }

    companion object {
        /** Names come from the camera: nothing can leave its folder. */
        private fun safe(name: String) = IncomingFiles.safe(name)
    }
}

/**
 * The phone's measured download speed, kept between syncs (an average of the
 * recent full files), so a size and time estimate can be shown before a
 * download starts. [load] and [save] keep it (the sync preferences).
 */
class ThroughputMeter(private val load: () -> Double, private val save: (Double) -> Unit) {
    val bytesPerSec: Double get() = load()

    /** A full file of [bytes] moved in [nanos]: folded into the average (newer weighs more). */
    fun note(bytes: Long, nanos: Long) {
        if (bytes <= 0L || nanos < MIN_NANOS) return
        val rate = bytes * 1e9 / nanos
        val old = load()
        save(if (old <= 0.0) rate else old * (1 - WEIGHT) + rate * WEIGHT)
    }

    companion object {
        private const val MIN_NANOS = 300_000_000L
        private const val WEIGHT = 0.3

        /** Seconds to move [bytes] at [bytesPerSec]; null while the speed is unknown. */
        fun seconds(bytes: Long, bytesPerSec: Double): Long? =
            if (bytesPerSec <= 0.0) null else Math.ceil(bytes / bytesPerSec).toLong()
    }
}

/**
 * What the catalog pass shows: the card's previews still to come, and the
 * full files asked for (done, left, their bytes), paused or not. The app
 * gets the counts of files from [RequestTally], which the queue's
 * downloads move too.
 */
data class CardSyncView(
    val previewsDone: Int = 0,
    val previewsLeft: Int = 0,
    val filesDone: Int = 0,
    val filesLeft: Int = 0,
    val bytesDone: Long = 0L,
    val bytesLeft: Long = 0L,
    val rateBytesPerSec: Double = 0.0,
    /** The full-file downloads are paused (photos asked for one by one still come). */
    val paused: Boolean = false,
    /** Card name of the file arriving now; "" when none. */
    val current: String = "",
    /** The card's photos (a RAW+JPG pair is one): "previews: total - left of total". */
    val previewsTotal: Int = 0,
    /** The card's catalog is being read (set by the service, not the pass). */
    val reading: Boolean = false,
    /** Photos the read in progress has found so far. */
    val found: Int = 0
) {
    fun toMap(): Map<String, Any> = mapOf(
        "previewsDone" to previewsDone,
        "previewsLeft" to previewsLeft,
        "previewsTotal" to previewsTotal,
        "reading" to reading,
        "found" to found,
        "filesDone" to filesDone,
        "filesLeft" to filesLeft,
        "bytesDone" to bytesDone,
        "bytesLeft" to bytesLeft,
        "rateBytesPerSec" to rateBytesPerSec,
        "paused" to paused,
        "current" to current
    )

    companion object {
        val EMPTY = CardSyncView()
    }
}

/**
 * The previews' counts of a pass over the queue of a camera without a
 * catalog (its card's photos as the phone sees them): shown like the
 * catalog pass's, "Loading previews · done of total".
 */
fun queuePreviewsView(view: LiveSyncView) = CardSyncView(
    previewsDone = view.previewsDone,
    previewsLeft = maxOf(0, view.previewsTotal - view.previewsDone),
    previewsTotal = view.previewsTotal
)

/**
 * The full files asked for, counted the same whichever way they come (the
 * camera's queue by seq, or its card by name), so the bar with Pause and
 * Cancel shows while any of them is on its way. What is left is the
 * ledger's files still asked for (CardLedger.requestedTotals); what is
 * done, the files asked for that came since the batch began. A batch ends
 * when nothing is left (everything came, or Cancel), and the next one
 * counts from 0; so does another camera's.
 */
class RequestTally {
    private var cameraId = ""
    private var filesDone = 0
    private var bytesDone = 0L
    private var filesLeft = 0
    private var bytesLeft = 0L

    /** Bytes received of the file in flight (still counted as left). */
    private var inflight = 0L

    /**
     * [cameraId]'s card has [files] files ([bytes]) still asked for;
     * [landedBytes]: a file asked for has just come, of that size.
     */
    fun update(cameraId: String, files: Int, bytes: Long, landedBytes: Long? = null) {
        if (cameraId != this.cameraId) {
            this.cameraId = cameraId
            clearBatch()
        }
        if (landedBytes != null) {
            filesDone++
            bytesDone += landedBytes
            inflight = 0L
        }
        filesLeft = files
        bytesLeft = bytes
        if (files == 0) clearBatch()
    }

    /** Bytes received of the file in flight; 0 once it ended. */
    fun inflight(bytes: Long) {
        inflight = maxOf(0L, bytes)
    }

    /** A new sync run: nothing known until the ledger is read. */
    fun reset() {
        cameraId = ""
        filesLeft = 0
        bytesLeft = 0L
        clearBatch()
    }

    private fun clearBatch() {
        filesDone = 0
        bytesDone = 0L
        inflight = 0L
    }

    /** [view] with these counts of files: the ones the app shows, whichever pass published it. */
    fun applyTo(view: CardSyncView): CardSyncView {
        val moving = minOf(inflight, bytesLeft)
        return view.copy(
            filesDone = filesDone,
            filesLeft = filesLeft,
            bytesDone = bytesDone + moving,
            bytesLeft = bytesLeft - moving
        )
    }
}

/**
 * What the catalog pass works on next. Order: a photo asked for on its own
 * (newest request first); then, once the queue's new photos are in, the
 * previews of the whole card (newest photo first, one per photo, the RAW's
 * for a RAW+JPG pair); then the files of "Download all files", oldest first.
 * Pause holds every full file; the previews still come. Never a full file
 * nobody asked for.
 */
class CatalogPlanner(
    private val paused: () -> Boolean,
    /** A file the camera refused lately waits its turn (UnreadableFiles). */
    private val waiting: (CardRow) -> Boolean = { false }
) {
    sealed class Step(val row: CardRow) {
        class Preview(row: CardRow) : Step(row)
        class Full(row: CardRow) : Step(row)
    }

    /** Asked for and not on the phone yet: one by one first (newest first), then the rest by name. */
    fun asked(rows: Collection<CardRow>) =
        rows.filter { it.onCard && it.servable && it.requestedMs > 0L && !it.downloaded }
            .sortedWith(
                compareByDescending<CardRow> { it.urgent }
                    .thenByDescending { if (it.urgent) it.requestedMs else 0L }
                    .thenBy { it.key }
            )

    /**
     * Photos still to get a preview, newest first, each with the file to ask:
     * the RAW's preview first, then the JPG's when the RAW has none. A photo
     * whose files are all on the phone needs none.
     */
    fun previewsDue(rows: Collection<CardRow>): List<CardRow> {
        val out = ArrayList<CardRow>()
        for ((_, photo) in rows.filter { it.onCard && it.servable }.groupBy { it.photoKey }.toSortedMap(reverseOrder())) {
            if (photo.any { it.preview == CardRow.PREVIEW_FETCHED }) continue
            if (photo.all { it.downloaded }) continue
            val ask = photo.filter { it.preview == CardRow.PREVIEW_NONE }
                .sortedByDescending { it.isRaw }
                .firstOrNull() ?: continue
            out.add(ask)
        }
        return out
    }

    fun next(rows: Collection<CardRow>, queueDrained: Boolean): Step? {
        val asked = asked(rows).filter { !waiting(it) }
        // Pause holds every full file, the ones asked for on their own too.
        if (!paused()) asked.firstOrNull { it.urgent }?.let { return Step.Full(it) }
        // New photos in the camera's queue come before the card's work.
        if (!queueDrained) return null
        previewsDue(rows).firstOrNull()?.let { return Step.Preview(it) }
        if (paused()) return null
        return asked.firstOrNull()?.let { Step.Full(it) }
    }
}

/** What an error in a card file's step means. */
enum class FileError {
    /** The file's own and lasting (a name the camera cannot be asked for, a 4xx): it is set aside now. */
    PERMANENT,

    /** The file's own, maybe passing (busy, a bad copy): tried again later, set aside after a few tries. */
    RETRY,

    /** The link or the camera as a whole: the sync loop retries the connection. */
    LINK;

    companion object {
        fun of(t: Throwable): FileError = when {
            // The card refused as a whole (403): the sync loop asks again later.
            CameraHttpClient.isCardRefused(t) -> LINK
            // The file changed while the camera computed its CRC: checked again later.
            t is CameraHttpException && t.httpCode == 409 && t.errorCode == "file_changed" -> RETRY
            t is IllegalArgumentException -> PERMANENT
            t is CameraHttpException && t.httpCode in 400..499 -> PERMANENT
            t is CameraHttpException && t.httpCode >= 500 -> RETRY
            t is CameraHttpException && t.httpCode == 0 && BAD_COPY.any { t.message.orEmpty().contains(it) } -> RETRY
            t !is java.io.IOException -> RETRY
            else -> LINK
        }

        private val BAD_COPY = listOf("CRC-32 mismatch", "Size mismatch", " is now ")
    }
}

/** What the catalog pass needs from the camera and the phone. */
interface CatalogIo {
    /** The ledger's rows for this camera's card. */
    fun loadRows(): List<CardRow>

    /** GET /cpreview/<folder>/<name>. */
    fun fetchPreview(row: CardRow): PreviewFetch

    /** Keeps a fetched preview (capped cache) and notes it in the ledger. */
    fun onPreview(row: CardRow, jpeg: ByteArray)

    /** The camera has no preview for this file: noted, not asked again. */
    fun noPreview(row: CardRow)

    /**
     * [row] cannot be downloaded ([reason]): no longer asked for, and the
     * app says so; the pass moves on to the next file.
     */
    fun fileFailed(row: CardRow, reason: String) {}

    /**
     * GET /cfile/<folder>/<name> into its partial file, verified, saved to the
     * phone, recorded as synced and as downloaded in the ledger. It may stop
     * early as [TransferControl.shouldPause] says; the partial file is kept,
     * and so it is when the link drops.
     */
    fun transfer(row: CardRow, control: TransferControl): TransferEnd

    /** Bytes of [row] kept from an earlier attempt (its partial file). */
    fun keptBytes(row: CardRow): Long = 0L

    /**
     * A /status between files: true when new photos wait in the camera's
     * queue (they go first), null when the camera started another session.
     */
    fun newArrivals(): Boolean?

    /** True once after the user asked for files (the rows are read again). */
    fun requestsChanged(): Boolean

    fun keepGoing(): Boolean

    fun publish(view: CardSyncView)

    fun log(message: String)
}

/**
 * One pass over the camera's card through its catalog: the files the user
 * asked for, then (unless paused) the previews and the full files the
 * settings call for, one step at a time on the camera's one connection. New
 * photos come first: every [pollIntervalNanos] between steps it checks the
 * camera's queue and gives way when something new waits there
 * ([Outcome.NEW_ARRIVALS]). Like the live pass, a download in flight is never
 * cut; Pause and Stop act between files. A file the camera refuses is set
 * aside for a growing wait while the others come.
 */
class CatalogPass(
    private val io: CatalogIo,
    private val planner: CatalogPlanner,
    /** The camera's queue had nothing left: the card's work may go (else only photos asked for one by one). */
    private val queueDrained: Boolean,
    private val paused: () -> Boolean,
    private val nanoTime: () -> Long = System::nanoTime,
    private val pollIntervalNanos: Long = LiveSyncPass.POLL_INTERVAL_MS * 1_000_000L,
    private val resumes: ResumeBudget = ResumeBudget(),
    private val unreadable: UnreadableFiles = UnreadableFiles(),
    private val session: LiveSyncSession = LiveSyncSession()
) {
    enum class Outcome { DONE, STOPPED, CAMERA_RESTARTED, NEW_ARRIVALS }

    private val rows = LinkedHashMap<String, CardRow>()
    private var lastPoll = nanoTime()
    private var previewsDone = 0
    private var current: CardRow? = null
    private var currentRx = 0L
    private var baseRx = -1L
    private var baseNanos = 0L

    fun run(): Outcome {
        reload()
        try {
            while (true) {
                if (!io.keepGoing()) return Outcome.STOPPED
                if (io.requestsChanged()) reload()
                if (nanoTime() - lastPoll >= pollIntervalNanos) {
                    lastPoll = nanoTime()
                    when (io.newArrivals()) {
                        null -> return Outcome.CAMERA_RESTARTED
                        true -> return Outcome.NEW_ARRIVALS
                        false -> {}
                    }
                }
                when (val step = planner.next(rows.values, queueDrained)) {
                    null -> return Outcome.DONE
                    is CatalogPlanner.Step.Preview -> preview(step.row)
                    is CatalogPlanner.Step.Full -> full(step.row)
                }
            }
        } finally {
            current = null
            publish()
        }
    }

    private fun reload() {
        rows.clear()
        for (r in io.loadRows()) rows[r.rowKey] = r
        publish()
    }

    private fun update(r: CardRow) {
        rows[r.rowKey] = r
    }

    private fun preview(row: CardRow) {
        val t0 = nanoTime()
        // A network failure throws: the sync loop retries the connection. A
        // failure of this file's own (a name the camera cannot be asked for)
        // leaves it without a preview, and the pass goes on.
        val answer = try {
            io.fetchPreview(row)
        } catch (t: Throwable) {
            if (FileError.of(t) == FileError.LINK) throw t
            io.log("No preview for ${row.key}: ${t.message}")
            PreviewFetch.NotAvailable
        }
        when (answer) {
            is PreviewFetch.Jpeg -> {
                session.previewDone(answer.bytes.size.toLong(), nanoTime() - t0)
                io.onPreview(row, answer.bytes)
                update(row.copy(preview = CardRow.PREVIEW_FETCHED))
                previewsDone++
            }
            PreviewFetch.Busy -> {
                // Asked again on the next pass; this one moves on.
                update(row.copy(preview = CardRow.PREVIEW_UNAVAILABLE))
            }
            PreviewFetch.NotAvailable, PreviewFetch.Unsupported -> {
                io.noPreview(row)
                update(row.copy(preview = CardRow.PREVIEW_UNAVAILABLE))
            }
        }
        publish()
    }

    private fun full(row: CardRow) {
        val kept = io.keptBytes(row)
        current = row
        currentRx = kept
        baseRx = -1L
        val start = nanoTime()
        // Bytes kept from a lost link are resumed only within the budget.
        val mayResume = kept <= 0L || resumes.takeResume(start)
        if (!mayResume) io.log("Starting ${row.key} over: one resume every 5 min at most")
        publish()
        val end = try {
            io.transfer(row, control(row, mayResume))
        } catch (t: Throwable) {
            current = null
            // An error of this file's own stays with it: set aside now when
            // it lasts, after a few tries when it may pass; never the whole
            // sync retried every second.
            when (FileError.of(t)) {
                FileError.LINK -> throw t
                FileError.PERMANENT -> failed(row, t)
                FileError.RETRY -> {
                    unreadable.refused(row.key, nanoTime())
                    if (unreadable.isUnreadable(row.key)) {
                        failed(row, t)
                    } else {
                        io.log("${row.key} not downloaded (${t.message}); trying the next files")
                    }
                }
            }
            publish()
            return
        }
        current = null
        when (end) {
            is TransferEnd.Paused -> session.wireDone(maxOf(0L, end.keptBytes - maxOf(0L, baseRx)), nanoTime() - start)
            is TransferEnd.Done -> {
                unreadable.served(row.key)
                update(row.copy(downloaded = true, requestedMs = 0L))
                session.fileDone(
                    row.sizeBytes,
                    end.result.sizeBytes - end.result.resumedFromBytes,
                    nanoTime() - start,
                    priority = row.requestedMs > 0L
                )
            }
        }
        publish()
    }

    private fun failed(row: CardRow, t: Throwable) {
        unreadable.served(row.key)
        update(row.copy(requestedMs = 0L, urgent = false))
        io.fileFailed(row, t.message ?: t.javaClass.simpleName)
    }

    private fun control(row: CardRow, mayResume: Boolean) = object : TransferControl {
        override fun progress(receivedBytes: Long): LiveSyncView {
            if (baseRx < 0L) {
                baseRx = receivedBytes
                baseNanos = nanoTime()
            }
            currentRx = receivedBytes
            publish(recount = false)
            return LiveSyncView.EMPTY
        }

        // Never cut a download (the camera restarted when downloads were cut mid-file).
        override fun shouldPause() = false

        override val watermarkCap = Int.MAX_VALUE

        override val mayResume = mayResume
    }

    // Counts of the rows, taken between steps (not on every progress report).
    private var filesLeft = 0
    private var bytesLeft = 0L
    private var previewsLeft = 0
    private var previewsTotal = 0

    /** What is left, paused or not: Pause holds it, the counts still say it. */
    private fun recount() {
        val all = rows.values
        val asked = planner.asked(all)
        filesLeft = asked.size
        bytesLeft = asked.sumOf { it.sizeBytes }
        previewsLeft = planner.previewsDue(all).size
        previewsTotal = all.filter { it.onCard && it.servable }.mapTo(HashSet()) { it.photoKey }.size
    }

    fun view(): CardSyncView {
        val live = current
        val inflight = if (live != null) currentRx else 0L
        val measured = live != null && baseRx >= 0L
        return CardSyncView(
            previewsDone = previewsDone,
            previewsLeft = previewsLeft,
            previewsTotal = previewsTotal,
            filesDone = session.filesDone,
            filesLeft = filesLeft,
            bytesDone = session.bytesDone + inflight,
            bytesLeft = maxOf(0L, bytesLeft - inflight),
            rateBytesPerSec = session.rateBytesPerSec(
                if (measured) currentRx - baseRx else 0L,
                if (measured) nanoTime() - baseNanos else 0L
            ),
            paused = paused(),
            current = live?.name ?: ""
        )
    }

    private fun publish(recount: Boolean = true) {
        if (recount) recount()
        io.publish(view())
    }
}

/**
 * How the live pass treats each entry of the camera's queue. The default
 * (tests only; the service always uses [CatalogQueuePolicy]) is the sync of
 * the first versions: every file downloaded, its preview first, new arrivals
 * told by seq.
 */
interface QueuePolicy {
    /** true/false: [entry] is a new photo / part of the backlog; null: by seq (arrived after we looked). */
    fun isNew(entry: ManifestEntry): Boolean? = null

    /**
     * When the user asked for [entry] on its own (a photo's Download, an
     * export): it then goes with the photos asked for, newest request first,
     * before the backlog's previews; 0 when it was not.
     */
    fun askedAt(entry: ManifestEntry): Long = 0L

    /** Download the full file; false: only acknowledge it once its preview is settled. */
    fun wantsFull(entry: ManifestEntry): Boolean = true

    /** Ask its preview (with PreviewPolicy's rules). */
    fun wantsPreview(entry: ManifestEntry): Boolean = true

    /** The backlog waits (Pause): new arrivals and photos asked for still come. */
    fun backlogPaused(): Boolean = false

    /** Work of higher rank waits outside the queue (files asked for on the card): end the pass between steps. */
    fun shouldYield(): Boolean = false

    /**
     * A file not downloaded now is left in the camera's queue instead of
     * acked without download: the queue is then the only way to fetch it
     * later (/file/<seq>), as when the card routes are off.
     */
    fun leavesUnwanted(): Boolean = false

    companion object {
        val DEFAULT = object : QueuePolicy {}
    }
}

/**
 * The camera's queue, with or without a catalog: every photo gets its
 * preview, new photos first, and its full file comes only when the user
 * asked for it (one photo, or "Download all files" while not paused).
 *
 * With the card routes ([queueOnly] false), anything else is acknowledged
 * without a download once its preview is in, so it frees its queue slot for
 * new shots: the catalog still serves it by name.
 *
 * Without them ([queueOnly]: a camera without a catalog, or one that refuses
 * its card for now), nothing is acknowledged that the phone did not get. An
 * acknowledgement tells the camera the phone has the photo: it leaves the
 * queue (/file/<seq> answers 404 after it) and is not queued again in this
 * camera session, and without a catalog the queue is the only way to it. So
 * it waits in the queue, previewed, until it is asked for; files the phone
 * already keeps are acknowledged as always.
 */
class CatalogQueuePolicy(
    private val rowOf: (ManifestEntry) -> CardRow,
    /** The photo (RAW+JPG pair) already has a preview on the phone. */
    private val photoHasPreview: (CardRow) -> Boolean,
    /** "Download all files" is paused. */
    private val paused: () -> Boolean,
    /** The app changed the rows since [rowOf] read them (files asked for, Cancel): end the pass. */
    private val rowsChanged: () -> Boolean,
    /**
     * The card routes do not answer (a camera without a catalog, or one that
     * refuses its card for now): the same rules through the queue alone.
     * Previews by /preview/<seq> (RAWs only), a full file by /file/<seq>
     * when asked for, and nothing acked without a download, so it can still
     * be asked for later.
     */
    private val queueOnly: Boolean = false
) : QueuePolicy {
    override fun leavesUnwanted() = queueOnly

    override fun isNew(entry: ManifestEntry) = !rowOf(entry).baseline

    override fun askedAt(entry: ManifestEntry): Long {
        val r = rowOf(entry)
        return if (r.urgent && !r.downloaded) r.requestedMs else 0L
    }

    override fun wantsFull(entry: ManifestEntry): Boolean {
        val r = rowOf(entry)
        // Pause holds every full file, the ones asked for on their own too.
        return !r.downloaded && r.requestedMs > 0L && !paused()
    }

    override fun wantsPreview(entry: ManifestEntry): Boolean {
        val r = rowOf(entry)
        // Without its folder it cannot be kept as the card's: the card's read
        // brings it. One deleted on the camera has none to give.
        return r.servable && r.onCard && r.preview == CardRow.PREVIEW_NONE && !photoHasPreview(r)
    }

    override fun shouldYield() = rowsChanged()
}

/**
 * Turns of the sync loop that start again at once instead of waiting for the
 * camera (files asked for, new photos, a camera restart). One that moved
 * nothing waits [pauseMs] first, so a pass that keeps giving way can never
 * ask the camera again and again; after [logAfter] such turns in a row the
 * loop says so once.
 */
class IdleTurns(private val pauseMs: Long = 1_000L, private val logAfter: Int = 3) {
    /** Turns in a row that moved nothing. */
    var count = 0
        private set

    /** The next turn starts at once; [moved]: this one moved something. Returns the wait before it, in ms. */
    fun again(moved: Boolean): Long {
        if (moved) {
            count = 0
            return 0L
        }
        count++
        return pauseMs
    }

    /** True once, at the turn that reaches [logAfter]. */
    fun shouldLog() = count == logAfter

    /** The loop waits for the camera (its long poll): the count starts over. */
    fun reset() {
        count = 0
    }
}

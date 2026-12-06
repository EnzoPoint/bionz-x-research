package com.bionz.looklab.video

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.os.storage.StorageManager
import com.bionz.looklab.SyncConfig
import com.bionz.looklab.rawvideo.FillStats
import com.bionz.looklab.rawvideo.FrameFill
import com.bionz.looklab.rawvideo.RawVideoExport
import com.bionz.looklab.rawvideo.RlfClipSummary
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * "Video RAW" in the Gallery: clips from a card reader, the camera over USB or
 * WiFiSync, copied to the phone, developed and exported. Channel
 * com.bionz.looklab/rawvideo, events on com.bionz.looklab/rawvideo/events
 * (lib/services/video_raw_bridge.dart is the other side).
 *
 * Nothing here writes to a card: sources are [ClipSource]s (read only), and the
 * tree permission kept is READ only.
 */
class VideoRawChannel(private val activity: Activity, messenger: BinaryMessenger) {

    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor()
    private val work = Executors.newSingleThreadExecutor()
    private var events: EventChannel.EventSink? = null
    private var pendingPick: Pair<String, MethodChannel.Result>? = null
    private val stops = ConcurrentHashMap<String, AtomicBoolean>()
    private val sources = ConcurrentHashMap<String, ClipSource>()
    private val prefs = activity.getSharedPreferences("rawvideo", Activity.MODE_PRIVATE)

    init {
        MethodChannel(messenger, METHOD).setMethodCallHandler { call, result -> handle(call, result) }
        EventChannel(messenger, EVENTS).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, sink: EventChannel.EventSink?) { events = sink }
            override fun onCancel(arguments: Any?) { events = null }
        })
    }

    private val clipsDir: File get() = File(activity.filesDir, "rawclips")
    private val exportDir: File
        get() = File(activity.getExternalFilesDir(Environment.DIRECTORY_MOVIES) ?: activity.filesDir, "LookLab RAW")

    private fun emit(map: Map<String, Any?>) = main.post { events?.success(map) }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickSource" -> pickSource(call.argument<String>("kind") ?: "card", result)
            "listClips" -> background(result) { listClips(call.argument<String>("kind") ?: "phone", call.argument("host")) }
            "transfer" -> startTransfer(call, result)
            "stopTransfer" -> {
                stops[call.argument<String>("clipId") ?: ""]?.set(true)
                result.success(true)
            }
            "freeBytes" -> result.success(StatFs(activity.filesDir.path).availableBytes)
            "engines" -> result.success(
                mapOf(
                    "developer" to (RawVideoEngines.developer != null),
                    "exporter" to (RawVideoEngines.exporter != null),
                    "prores" to ProResWriter.isAvailable,
                ),
            )
            "preview" -> preview(call, result)
            "export" -> startExport(call, result)
            "stopExport" -> {
                stops["export:" + (call.argument<String>("clipId") ?: "")]?.set(true)
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun background(result: MethodChannel.Result, block: () -> Any?) {
        io.execute {
            try {
                val v = block()
                main.post { result.success(v) }
            } catch (e: Exception) {
                main.post { result.error("FAILED", e.message ?: e.javaClass.simpleName, null) }
            }
        }
    }

    // ---- sources ----------------------------------------------------------

    private fun pickSource(kind: String, result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.error("BUSY", "a picker is already open", null)
            return
        }
        pendingPick = kind to result
        val intent = (removableVolumeIntent() ?: Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        }
        activity.startActivityForResult(intent, REQUEST_PICK_CARD)
    }

    /**
     * The picker opened at the top of the plugged card (reader or camera in Mass
     * Storage), so "Use this folder" is the only tap left; null when no removable
     * volume is mounted (the picker then opens where Android likes).
     */
    private fun removableVolumeIntent(): Intent? = try {
        activity.getSystemService(StorageManager::class.java)?.storageVolumes
            ?.firstOrNull { it.isRemovable && it.state == Environment.MEDIA_MOUNTED }
            ?.createOpenDocumentTreeIntent()
    } catch (e: Exception) {
        null
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_PICK_CARD) return false
        val (kind, result) = pendingPick ?: return true
        pendingPick = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(false)
            return true
        }
        // READ only: the app never asks to write to a card. The permission is kept
        // across restarts; the folder it replaces is let go.
        activity.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        val old = treeUri()
        if (old != null && old != uri) {
            try {
                activity.contentResolver.releasePersistableUriPermission(old, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            } catch (e: SecurityException) {
                // Already gone.
            }
        }
        prefs.edit().putString(KEY_TREE, uri.toString()).remove("tree_usb").apply()
        sources.remove("card")
        sources.remove("usb")
        result.success(true)
        return true
    }

    private fun sourceFor(kind: String, host: String?): ClipSource? = when (kind) {
        "wifi" -> {
            val cfg = SyncConfig.load(activity)
            val base = "http://" + (host ?: "${cfg.host}:${cfg.port}")
            sources.getOrPut("wifi:$base") { ClipHttpClient(base) }
        }
        // One folder for both: a card in a reader and the camera in Mass Storage
        // are the same SD card to Android, so the user picks it once.
        "card", "usb" -> sources[kind] ?: treeUri()?.let {
            SafCardSource(activity.contentResolver, it, kind).also { s -> sources[kind] = s }
        }
        else -> null
    }

    /** The card folder picked (older builds kept one per kind: the card's first). */
    private fun treeUri(): Uri? =
        (prefs.getString(KEY_TREE, null) ?: prefs.getString("tree_usb", null))?.let(Uri::parse)

    private fun localClips(): List<RawClip> {
        val entries = mutableListOf<Pair<String, Long>>()
        val times = HashMap<String, Long>()
        clipsDir.listFiles()?.forEach { d ->
            val (root, folder) = d.name.split('_', limit = 2).takeIf { it.size == 2 } ?: return@forEach
            d.listFiles()?.filter { it.isFile && !it.name.endsWith(".part") }?.forEach { f ->
                val path = "$root/$folder/${f.name}"
                entries += path to f.length()
                times[path] = f.lastModified()
            }
        }
        return ClipLayout.clipsOf(entries, times)
    }

    private fun localDir(clip: RawClip) = File(clipsDir, "${clip.root.dir}_${clip.folder}")

    private fun listClips(kind: String, host: String?): List<Map<String, Any?>> {
        if (kind == "phone") return localClips().map { it.toMap(kind) + headerInfo(it, localDir(it)) }
        val clips = sourceFor(kind, host)?.listClips() ?: throw IllegalStateException("no_source")
        return clips.map { it.toMap(kind) }
    }

    // ---- transfer ---------------------------------------------------------

    private fun startTransfer(call: MethodCall, result: MethodChannel.Result) {
        val kind = call.argument<String>("kind") ?: "card"
        val clipId = call.argument<String>("clipId") ?: return result.error("ARG", "clipId", null)
        val host = call.argument<String>("host")
        val stop = AtomicBoolean(false)
        if (stops.putIfAbsent(clipId, stop) != null) return result.error("BUSY", "already copying", null)
        result.success(true)
        work.execute {
            try {
                val source = sourceFor(kind, host) ?: throw IllegalStateException("no_source")
                val clip = source.listClips().firstOrNull { it.id == clipId }
                    ?: throw IllegalStateException("clip_gone")
                val dest = File(clipsDir, "${clip.root.dir}_${clip.folder}")
                var last = 0L
                val outcome = ClipCopier(source).copy(clip, dest, { stop.get() }) { p ->
                    val now = System.currentTimeMillis()
                    if (now - last >= 200 || p.doneBytes == p.totalBytes) {
                        last = now
                        emit(transferEvent(clipId, "running", p.doneBytes, p.totalBytes, p.doneFiles, p.totalFiles))
                    }
                }
                when (outcome) {
                    is ClipCopier.Outcome.Done ->
                        emit(transferEvent(clipId, "done", outcome.bytes, clip.bytes, clip.files.size, clip.files.size))
                    is ClipCopier.Outcome.Paused ->
                        emit(transferEvent(clipId, "paused", outcome.doneBytes, clip.bytes, 0, clip.files.size))
                    is ClipCopier.Outcome.Failed ->
                        emit(transferEvent(clipId, "failed", 0, clip.bytes, 0, clip.files.size, "${outcome.file}: ${outcome.message}"))
                }
            } catch (e: Exception) {
                emit(transferEvent(clipId, "failed", 0, 0, 0, 0, e.message ?: e.javaClass.simpleName))
            } finally {
                stops.remove(clipId)
            }
        }
    }

    // ---- develop and export ------------------------------------------------

    private fun localClip(clipId: String): RawClip =
        localClips().firstOrNull { it.id == clipId } ?: throw IllegalStateException("clip_not_on_phone")

    /** Opens a clip on the phone; the caller closes it. */
    private fun openLocal(clipId: String): LocalClip {
        val dev = RawVideoEngines.developer ?: throw IllegalStateException("engine_missing")
        val clip = localClip(clipId)
        return dev.open(localDir(clip), clip)
    }

    /** The clip the Develop screen shows, kept open between previews (touched on the io thread only). */
    private var previewClip: LocalClip? = null

    private fun previewLocal(clipId: String): LocalClip {
        val dev = RawVideoEngines.developer ?: throw IllegalStateException("engine_missing")
        val clip = localClip(clipId)
        previewClip?.let { if (it.clip == clip) return it }
        previewClip?.close()
        previewClip = null
        return dev.open(localDir(clip), clip).also { previewClip = it }
    }

    private fun preview(call: MethodCall, result: MethodChannel.Result) {
        val clipId = call.argument<String>("clipId") ?: return result.error("ARG", "clipId", null)
        val frame = call.argument<Int>("frame") ?: 0
        val params = DevelopParams.fromMap(call.argument<Map<*, *>>("settings"))
        io.execute {
            try {
                val dev = RawVideoEngines.developer ?: throw IllegalStateException("engine_missing")
                val local = previewLocal(clipId)
                val p = dev.preview(local, frame.coerceIn(0, maxOf(0, local.frames - 1)), params, 1008)
                val out = mapOf(
                    "width" to p.width, "height" to p.height, "rgba" to p.rgba,
                    "histogram" to p.histogram, "waveform" to p.waveform, "columns" to p.columns,
                    "frames" to local.frames, "fpsNum" to local.fpsNum, "fpsDen" to local.fpsDen,
                ) + (local.stats?.toMap() ?: emptyMap())
                main.post { result.success(out) }
            } catch (e: Exception) {
                main.post { result.error(codeOf(e), e.message, null) }
            }
        }
    }

    private fun startExport(call: MethodCall, result: MethodChannel.Result) {
        val clipId = call.argument<String>("clipId") ?: return result.error("ARG", "clipId", null)
        val format = call.argument<String>("format") ?: "hevc10"
        val fill = FrameFill.of(call.argument<String>("fill"))
        val params = DevelopParams.fromMap(call.argument<Map<*, *>>("settings"))
        val key = "export:$clipId"
        val stop = AtomicBoolean(false)
        if (stops.putIfAbsent(key, stop) != null) return result.error("BUSY", "already exporting", null)
        result.success(true)
        work.execute {
            try {
                openLocal(clipId).use { local -> export(local.withFill(fillFor(format, fill)), clipId, format, params, stop) }
            } catch (e: Exception) {
                emit(exportEvent(clipId, "failed", 0, 0, error = codeOf(e)))
            } finally {
                stops.remove(key)
            }
        }
    }

    /**
     * The fill an export gets: DNG always repeats (raw files, nothing to blend; repeats are listed in
     * NAME_frames.csv); variable rate only in the HEVC MP4, since the ProRes writer (FFmpeg mov muxer in
     * libbionz_prores) stamps every frame on its fixed cadence.
     */
    private fun fillFor(format: String, fill: FrameFill): FrameFill = when {
        format == "dng" -> FrameFill.REPEAT
        fill == FrameFill.VFR && format != "hevc10" -> throw IllegalStateException("vfr_needs_hevc")
        else -> fill
    }

    private fun export(local: LocalClip, clipId: String, format: String, params: DevelopParams, stop: AtomicBoolean) {
        exportDir.mkdirs()
        val base = "${local.clip.root.dir}_${local.clip.folder}_${System.currentTimeMillis() / 1000}"
        val progress: (Int, Int) -> Unit = { done, total -> emit(exportEvent(clipId, "running", done, total)) }
        when (format) {
            "prores422hq", "prores4444" -> {
                val dev = RawVideoEngines.developer ?: throw IllegalStateException("engine_missing")
                if (!ProResWriter.isAvailable) throw IllegalStateException("prores_missing")
                val (w, h) = RawVideoExport.outputSize(local.width, local.height)
                val settings = ProResSettings(
                    width = w, height = h, fpsNum = local.fpsNum, fpsDen = local.fpsDen,
                    profile = if (format == "prores4444") ProResProfile.P4444 else ProResProfile.HQ_422,
                    audioRate = local.audio?.sampleRate ?: 0, audioChannels = local.audio?.channels ?: 0,
                )
                val sound = local.audio
                val out = File(exportDir, "$base.mov")
                val outcome = ProResExport.run(
                    ProResWriter.open(out, settings), settings, local.plan?.frames?.size ?: local.frames,
                    { i, dst -> dev.fillRgb48(local, i, params, settings.width, settings.height, dst) },
                    { stop.get() }, progress,
                    sound?.let { a -> ProResExport.AudioSource { a.samplesFor(it) } },
                )
                when (outcome) {
                    is ProResExport.Outcome.Done ->
                        emit(exportEvent(clipId, "done", local.frames, local.frames, out.path, outcome.bytes))
                    ProResExport.Outcome.Cancelled -> emit(exportEvent(clipId, "cancelled", 0, local.frames))
                    is ProResExport.Outcome.Failed ->
                        emit(exportEvent(clipId, "failed", 0, local.frames, error = outcome.message))
                }
            }
            "dng", "hevc10" -> {
                val ex = RawVideoEngines.exporter ?: throw IllegalStateException("engine_missing")
                val out = File(exportDir, if (format == "dng") base else "$base.mp4")
                val file = ex.export(local, format, params, out, { stop.get() }, progress)
                val written = local.plan?.frames?.size ?: local.frames
                if (stop.get()) emit(exportEvent(clipId, "cancelled", 0, written))
                else emit(exportEvent(clipId, "done", written, written, file.path, sizeOf(file)))
            }
            else -> throw IllegalArgumentException("unknown format $format")
        }
    }

    private fun sizeOf(f: File): Long = if (f.isDirectory) f.walk().filter { it.isFile }.sumOf { it.length() } else f.length()

    private fun codeOf(e: Exception): String = e.message ?: e.javaClass.simpleName

    companion object {
        const val METHOD = "com.bionz.looklab/rawvideo"
        const val EVENTS = "com.bionz.looklab/rawvideo/events"
        private const val REQUEST_PICK_CARD = 4342
        private const val KEY_TREE = "tree_card"

        /**
         * What a RawLive clip's headers say (size, cadence, whole and lost
         * frames), for the Gallery tile; empty for other clips or unreadable headers.
         */
        fun headerInfo(clip: RawClip, dir: File): Map<String, Any?> {
            if (clip.root != ClipRoot.RAWLIVE) return emptyMap()
            val files = clip.files.filter { it.name.endsWith(".RLF") }.map { File(dir, it.name) }.filter { it.isFile }
            val s = RlfClipSummary.of(files) ?: return emptyMap()
            // Real views against repeated frames of the 24p timeline, from the headers (no engine needed).
            val fill = runCatching { FillStats.ofHeaders(dir, files) }.getOrNull()
            return mapOf(
                "frames" to s.wholeFrames, "fpsNum" to s.fpsNum, "fpsDen" to s.fpsDen,
                "width" to s.width, "height" to s.height, "bits" to s.bits, "droppedFrames" to s.lostFrames,
            ) + (fill?.toMap() ?: emptyMap())
        }

        fun RawClip.toMap(location: String): Map<String, Any?> = mapOf(
            "id" to id,
            "root" to root.dir,
            "folder" to folder,
            "bytes" to bytes,
            "files" to files.size,
            "frameFiles" to frameFiles,
            "location" to location,
            "modified" to modified,
        )

        fun transferEvent(
            clipId: String, state: String, done: Long, total: Long, doneFiles: Int, totalFiles: Int, error: String? = null,
        ): Map<String, Any?> = mapOf(
            "type" to "transfer", "clipId" to clipId, "state" to state, "doneBytes" to done, "totalBytes" to total,
            "doneFiles" to doneFiles, "totalFiles" to totalFiles, "error" to error,
        )

        fun exportEvent(
            clipId: String, state: String, done: Int, total: Int, path: String? = null, bytes: Long = 0, error: String? = null,
        ): Map<String, Any?> = mapOf(
            "type" to "export", "clipId" to clipId, "state" to state, "done" to done, "total" to total,
            "path" to path, "bytes" to bytes, "error" to error,
        )
    }
}

package com.bionz.looklab

import java.io.File
import java.io.RandomAccessFile
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * The camera's own log, kept on the phone: WiFiSync keeps its last 32 lines in
 * RAM (GET /log, "uptime_ms message value") and loses them when the camera
 * restarts. Only new lines are appended, each after the phone's time; a header
 * line marks another camera, or a camera that restarted (its uptime went back).
 * The file rolls over at about [capBytes], dropping its oldest half. Nothing is
 * written but what the camera sends and the phone's time.
 *
 * Plain Kotlin (CameraLogBookTest). Not thread-safe by itself: the sync worker
 * writes, the app's thread only reads the file ([tail]).
 */
class CameraLogBook(
    private val dir: File,
    private val wallClock: () -> Long = System::currentTimeMillis,
    private val capBytes: Long = CAP_BYTES
) {
    val file = File(dir, FILE_NAME)
    private val stateFile = File(dir, STATE_NAME)
    private var cameraId: String? = null
    private var uptimeMs = -1L

    /** Lines already kept since the last header, newest last (bounded). */
    private val seen = LinkedHashSet<String>()

    init {
        loadState()
    }

    /**
     * Notes the camera behind a /status. A header goes in for the first camera
     * seen, another camera, or the same one with its uptime gone back.
     */
    @Synchronized
    fun noteStatus(cameraId: String, uptimeMs: Long) {
        val previousId = this.cameraId
        val previousUptime = this.uptimeMs
        when {
            previousId == null -> header("camera $cameraId (uptime $uptimeMs ms)")
            cameraId != previousId -> header("another camera $cameraId (uptime $uptimeMs ms)")
            uptimeMs < previousUptime ->
                header("camera restarted (uptime went from $previousUptime to $uptimeMs)")
        }
        if (cameraId != previousId || uptimeMs != previousUptime) {
            this.cameraId = cameraId
            this.uptimeMs = uptimeMs
            saveState()
        }
    }

    /** Appends the lines of a GET /log answer not kept yet; returns how many. */
    @Synchronized
    fun addLines(text: String): Int {
        val now = stamp()
        val out = StringBuilder()
        var added = 0
        for (raw in text.lineSequence()) {
            val line = clean(raw) ?: continue
            if (!seen.add(line)) continue
            while (seen.size > MAX_SEEN) seen.remove(seen.first())
            out.append(now).append("  ").append(line).append('\n')
            added++
        }
        if (added > 0) append(out.toString())
        return added
    }

    /** The last [n] lines of the file, oldest first. */
    fun tail(n: Int): List<String> = tailOf(file, n)

    private fun header(what: String) {
        seen.clear()
        append("----- ${stamp()} $what -----\n")
    }

    private fun append(text: String) {
        dir.mkdirs()
        file.appendText(text)
        if (file.length() > capBytes) rollOver()
    }

    /** Keeps the newest half, from a line start. */
    private fun rollOver() {
        val kept = readTail(capBytes / 2)
        val tmp = File(dir, "$FILE_NAME.tmp")
        tmp.writeText(kept)
        if (!tmp.renameTo(file)) {
            file.delete()
            tmp.renameTo(file)
        }
    }

    private fun readTail(bytes: Long) = readTail(file, bytes)


    private fun stamp() = SimpleDateFormat(STAMP, Locale.US).format(Date(wallClock()))

    /** The camera and uptime last seen, and the lines kept since the last header. */
    private fun loadState() {
        if (stateFile.isFile) {
            val parts = stateFile.readText().trim().split('\n')
            if (parts.size == 2) {
                cameraId = parts[0]
                uptimeMs = parts[1].toLongOrNull() ?: -1L
            }
        }
        if (!file.isFile) return
        for (line in readTail(SEEN_TAIL_BYTES).lines()) {
            when {
                line.startsWith("-----") -> seen.clear()
                line.length > STAMP.length + 2 -> seen.add(line.substring(STAMP.length + 2))
            }
        }
        while (seen.size > MAX_SEEN) seen.remove(seen.first())
    }

    private fun saveState() {
        dir.mkdirs()
        stateFile.writeText("${cameraId.orEmpty()}\n$uptimeMs")
    }

    companion object {
        const val FILE_NAME = "camera-log.txt"
        private const val STATE_NAME = "camera-log.state"
        const val CAP_BYTES = 2L * 1024 * 1024
        private const val STAMP = "yyyy-MM-dd HH:mm:ss.SSS"
        private const val MAX_SEEN = 256
        private const val TAIL_BYTES = 64L * 1024
        private const val SEEN_TAIL_BYTES = 32L * 1024
        private const val MAX_LINE = 160

        /** The last [n] lines of [file], oldest first; none when it does not exist. */
        fun tailOf(file: File, n: Int): List<String> {
            if (!file.isFile) return emptyList()
            return readTail(file, TAIL_BYTES).lines().filter { it.isNotEmpty() }.takeLast(n)
        }

        /** The last [bytes] of [file], starting at a line. */
        private fun readTail(file: File, bytes: Long): String {
            RandomAccessFile(file, "r").use { f ->
                val start = maxOf(0L, f.length() - bytes)
                f.seek(start)
                val buf = ByteArray((f.length() - start).toInt())
                f.readFully(buf)
                val text = String(buf, Charsets.UTF_8)
                return if (start == 0L) text else text.substringAfter('\n', "")
            }
        }

        /** One camera line, trimmed; null when blank or not text. */
        internal fun clean(raw: String): String? {
            val line = raw.trim()
            if (line.isEmpty()) return null
            if (line.any { it.code < 0x20 || it.code > 0x7E }) return null
            return line.take(MAX_LINE)
        }
    }
}

/** When to read the camera's log: between files, at most every [intervalNanos]. */
class CameraLogSchedule(private val intervalNanos: Long = INTERVAL_MS * 1_000_000L) {
    private var last: Long? = null

    /** True (and noted) when a read is due at [now]. */
    fun due(now: Long): Boolean {
        val prev = last
        if (prev != null && now - prev < intervalNanos) return false
        last = now
        return true
    }

    companion object {
        const val INTERVAL_MS = 10_000L
    }
}

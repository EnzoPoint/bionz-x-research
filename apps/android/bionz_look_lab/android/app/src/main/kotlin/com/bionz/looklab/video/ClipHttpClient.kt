package com.bionz.looklab.video

import java.io.FilterInputStream
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import org.json.JSONObject

/**
 * Client of WiFiSync's read-only clip routes (mods/wifisync README, "Clip routes"):
 * /clips (pages of clips), /clipinfo (pages of one clip's files), /clipfile (a file
 * or a Range of it), /clipcrc (its CRC-32). Nothing is ever sent but GET.
 *
 * Only used when /status says "clips":1. The camera has no seek: a Range resume
 * re-reads the skipped prefix on its side, so the copier resumes per file and
 * RawLive is asked for lots of 64 MB at most.
 *
 * [connect] opens a connection; binding it to the camera's network (as
 * CameraHttpClient does) is left to the caller; the tests pass a fake.
 */
class ClipHttpClient(
    private val baseUrl: String,
    private val connect: (URL) -> HttpURLConnection = { it.openConnection() as HttpURLConnection },
    private val readTimeoutMs: Int = 15_000,
) : ClipSource {

    class HttpError(val code: Int, val error: String?) : IOException("HTTP $code${error?.let { " $it" } ?: ""}")

    override val kind = "wifi"

    override fun listClips(): List<RawClip> {
        val out = mutableListOf<RawClip>()
        var after = ""
        var guard = 0
        do {
            val page = getJson("/clips?limit=50" + if (after.isEmpty()) "" else "&after=$after")
            val clips = page.getJSONArray("clips")
            for (i in 0 until clips.length()) {
                val c = clips.getJSONObject(i)
                val root = ClipRoot.of(c.getString("root")) ?: continue
                val folder = c.getString("clip")
                if (!ClipLayout.dirOk(root, folder)) continue
                out += RawClip(root, folder, filesOf(root, folder))
            }
            val done = page.optBoolean("done", true)
            val next = page.optString("next", "")
            if (done || next.isEmpty() || next == after) break
            after = next
        } while (++guard < MAX_PAGES)
        return out
    }

    /** Every file of one clip, from /clipinfo pages; names outside the closed list are dropped. */
    fun filesOf(root: ClipRoot, folder: String): List<ClipFile> {
        val files = mutableListOf<ClipFile>()
        var after = ""
        var guard = 0
        do {
            val page = getJson(
                "/clipinfo/${root.dir}/$folder?limit=500" + if (after.isEmpty()) "" else "&after=$after",
            )
            val entries = page.getJSONArray("entries")
            for (i in 0 until entries.length()) {
                val e = entries.getJSONObject(i)
                val name = e.getString("name").uppercase()
                val size = e.getLong("size")
                if (ClipLayout.nameOk(root, name) && size in 0 until ClipLayout.MAX_FILE_BYTES) {
                    files += ClipFile(name, size)
                }
            }
            val next = page.optString("next", "")
            if (page.optBoolean("done", true) || next.isEmpty() || next == after) break
            after = next
        } while (++guard < MAX_PAGES)
        return files.sortedBy { it.name }
    }

    /** The CRC-32 the camera knows for a file (null when it has none yet). */
    fun crcOf(clip: RawClip, name: String, computeNow: Boolean = false): Long? {
        val j = getJson("/clipcrc/${clip.id}/$name" + if (computeNow) "?crc=1" else "")
        if (j.isNull("crc32")) return null
        return j.getString("crc32").toLong(16)
    }

    override fun open(clip: RawClip, name: String, offset: Long): InputStream {
        require(ClipLayout.nameOk(clip.root, name)) { "not a clip file: $name" }
        val conn = connect(URL("$baseUrl/clipfile/${clip.id}/$name"))
        conn.requestMethod = "GET"
        conn.readTimeout = readTimeoutMs
        conn.connectTimeout = readTimeoutMs
        if (offset > 0) conn.setRequestProperty("Range", "bytes=$offset-")
        val code = conn.responseCode
        val expected = if (offset > 0) 206 else 200
        if (code != expected) {
            val err = runCatching { conn.errorStream?.readBytes()?.toString(Charsets.UTF_8) }.getOrNull()
            conn.disconnect()
            throw HttpError(code, err?.let { runCatching { JSONObject(it).optString("error") }.getOrNull() })
        }
        if (offset > 0) {
            val range = conn.getHeaderField("Content-Range") ?: ""
            if (!range.startsWith("bytes $offset-")) {
                conn.disconnect()
                throw IOException("the camera answered another range: $range")
            }
        }
        return object : FilterInputStream(conn.inputStream) {
            override fun close() {
                try { super.close() } finally { conn.disconnect() }
            }
        }
    }

    private fun getJson(path: String): JSONObject {
        val conn = connect(URL(baseUrl + path))
        try {
            conn.requestMethod = "GET"
            conn.readTimeout = readTimeoutMs
            conn.connectTimeout = readTimeoutMs
            val code = conn.responseCode
            if (code != 200) {
                val err = runCatching { conn.errorStream?.readBytes()?.toString(Charsets.UTF_8) }.getOrNull()
                throw HttpError(code, err?.let { runCatching { JSONObject(it).optString("error") }.getOrNull() })
            }
            val body = conn.inputStream.use { it.readBytes() }
            if (body.size > MAX_JSON_BYTES) throw IOException("answer too large")
            return JSONObject(body.toString(Charsets.UTF_8))
        } finally {
            conn.disconnect()
        }
    }

    companion object {
        const val MAX_PAGES = 200
        const val MAX_JSON_BYTES = 512 * 1024
    }
}

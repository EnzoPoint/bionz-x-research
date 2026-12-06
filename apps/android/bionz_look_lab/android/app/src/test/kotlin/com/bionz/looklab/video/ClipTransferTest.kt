package com.bionz.looklab.video

import java.io.ByteArrayInputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.nio.file.Files
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Clip recognition, the read-only copier and its resume, and the WiFiSync clip client. */
class ClipTransferTest {

    private val tmp: File = Files.createTempDirectory("clips").toFile()

    @After
    fun cleanUp() {
        tmp.deleteRecursively()
    }

    @Test
    fun recognisesOnlyTheClosedListOfPaths() {
        val clips = ClipLayout.clipsOf(
            listOf(
                "A:/RAWLOOP/C001/V001.BIN" to 10L,
                "RAWLOOP/C001/CLIP.HDR" to 2L,
                "rawloop/c001/index.csv" to 3L,
                "RAWLOOP/C001/NOTES.TXT" to 1L,
                "RAWLOOP/X001/V001.BIN" to 1L,
                "RAW1/S007/RAW1_007.BIN" to 5L,
                "RAWLIVE/C0001/L0000001.RLF" to 64L,
                "RAWLIVE/C0001/AUDIO.PCM" to 4L,
                "RAWLIVE/C0001/AUDIO.RLA" to 2L,
                "RAWLIVE/C0001/A0000001.PCM" to 4L,
                "RAWLIVE/C0001/AUDIO.WAV" to 4L,
                "RAWLIVE/C0001/../V001.BIN" to 1L,
                "DCIM/100MSDCF/DSC00001.ARW" to 9L,
                "RAWLIVE/C0002/BIG.RLF" to ClipLayout.MAX_FILE_BYTES,
            ),
        )
        assertEquals(listOf("RAW1/S007", "RAWLOOP/C001", "RAWLIVE/C0001"), clips.map { it.id })
        val loop = clips[1]
        assertEquals(listOf("CLIP.HDR", "INDEX.CSV", "V001.BIN"), loop.files.map { it.name })
        assertEquals(15L, loop.bytes)
        assertEquals(1, loop.frameFiles)
        assertEquals("CLIP.HDR", loop.transferOrder.first().name)
        // a RawLive clip's sound goes with it, its sync table first
        val live = clips[2]
        assertEquals(listOf("A0000001.PCM", "AUDIO.PCM", "AUDIO.RLA", "L0000001.RLF"), live.files.map { it.name })
        assertEquals("AUDIO.RLA", live.transferOrder.first().name)
        assertEquals(1, live.frameFiles)
    }

    /** A fake card: counts opens, has no way to write (ClipSource has none). */
    private class FakeCard(val data: Map<String, ByteArray>, val failAfter: Int = Int.MAX_VALUE) : ClipSource {
        override val kind = "card"
        val opens = mutableListOf<Pair<String, Long>>()
        override fun listClips() = ClipLayout.clipsOf(data.map { (k, v) -> k to v.size.toLong() })
        override fun open(clip: RawClip, name: String, offset: Long): InputStream {
            opens += name to offset
            val bytes = data.getValue("${clip.id}/$name")
            val limit = minOf(bytes.size, failAfter)
            return ByteArrayInputStream(bytes, offset.toInt(), maxOf(0, limit - offset.toInt()))
        }
    }

    private fun bytes(n: Int, seed: Int) = ByteArray(n) { (it * 31 + seed).toByte() }

    @Test
    fun keepsTheCardDateOnTheListingAndTheCopy() {
        val filmed = 1_765_000_000_000L
        val clips = ClipLayout.clipsOf(
            listOf("RAWLIVE/C0003/R0000000.RLF" to 10L, "RAWLIVE/C0003/AUDIO.RLA" to 4L),
            mapOf("RAWLIVE/C0003/R0000000.RLF" to filmed),
        )
        val clip = clips.single()
        assertEquals(filmed, clip.files.single { it.name == "R0000000.RLF" }.modified)
        assertEquals(0L, clip.files.single { it.name == "AUDIO.RLA" }.modified)
        assertEquals(filmed, clip.modified)

        val data = mapOf("RAWLIVE/C0003/R0000000.RLF" to bytes(10, 4), "RAWLIVE/C0003/AUDIO.RLA" to bytes(4, 5))
        val card = object : ClipSource {
            override val kind = "card"
            override fun listClips() = clips
            override fun open(clip: RawClip, name: String, offset: Long): InputStream =
                ByteArrayInputStream(data.getValue("${clip.id}/$name"), offset.toInt(), Int.MAX_VALUE)
        }
        val dest = File(tmp, "C0003")
        assertTrue(ClipCopier(card).copy(clip, dest) is ClipCopier.Outcome.Done)
        assertEquals(filmed, File(dest, "R0000000.RLF").lastModified())
    }

    @Test
    fun copiesHeaderFirstAndResumesFromThePartialFile() {
        val card = mapOf(
            "RAWLOOP/C002/CLIP.HDR" to bytes(100, 1),
            "RAWLOOP/C002/V001.BIN" to bytes(5000, 2),
            "RAWLOOP/C002/V002.BIN" to bytes(5000, 3),
        )
        val dest = File(tmp, "C002")
        // First pass: the card stream breaks at 3000 bytes.
        val broken = FakeCard(card, failAfter = 3000)
        val clip = broken.listClips().single()
        val first = ClipCopier(broken, bufferBytes = 512).copy(clip, dest)
        assertTrue(first is ClipCopier.Outcome.Failed)
        assertEquals("CLIP.HDR", broken.opens.first().first)
        assertTrue(File(dest, "CLIP.HDR").isFile)
        assertEquals(3000L, File(dest, "V001.BIN.part").length())
        assertFalse(File(dest, "V001.BIN").exists())

        // Second pass: the header is kept, V001 continues at 3000, never from zero.
        val good = FakeCard(card)
        val progress = mutableListOf<CopyProgress>()
        val second = ClipCopier(good, bufferBytes = 512).copy(clip, dest) { progress += it }
        assertTrue(second is ClipCopier.Outcome.Done)
        assertEquals(listOf("V001.BIN" to 3000L, "V002.BIN" to 0L), good.opens)
        for ((k, v) in card) assertArrayEquals(v, File(dest, k.substringAfterLast('/')).readBytes())
        assertEquals(10100L, progress.last().doneBytes)
        assertEquals(3, progress.last().doneFiles)
        assertFalse(File(dest, "V001.BIN.part").exists())
    }

    @Test
    fun pausesBetweenBuffersAndKeepsWhatCame() {
        val card = mapOf("RAW1/S001/RAW1_001.BIN" to bytes(4096, 5))
        val src = FakeCard(card)
        val clip = src.listClips().single()
        var reads = 0
        val out = ClipCopier(src, bufferBytes = 1024).copy(clip, File(tmp, "p"), { reads++ >= 2 })
        assertTrue(out is ClipCopier.Outcome.Paused)
        assertEquals(2048L, (out as ClipCopier.Outcome.Paused).doneBytes)
        assertEquals(2048L, File(tmp, "p/RAW1_001.BIN.part").length())
    }

    /** A camera answering on a fake connection: method, path and headers are recorded. */
    private class FakeConn(url: URL, val serve: (FakeConn) -> Unit) : HttpURLConnection(url) {
        val headers = mutableMapOf<String, String>()
        var code = 200
        var body = ByteArray(0)
        val outHeaders = mutableMapOf<String, String>()
        private var served = false
        override fun setRequestProperty(key: String, value: String) { headers[key] = value }
        override fun connect() { if (!served) { served = true; serve(this) } }
        override fun getResponseCode(): Int { connect(); return code }
        override fun getInputStream(): InputStream {
            connect()
            if (code >= 400) throw IOException("HTTP $code")
            return ByteArrayInputStream(body)
        }
        override fun getErrorStream(): InputStream? = if (code >= 400) ByteArrayInputStream(body) else null
        override fun getHeaderField(name: String): String? { connect(); return outHeaders[name] }
        override fun disconnect() {}
        override fun usingProxy() = false
    }

    @Test
    fun httpClientListsPagesAndResumesWithRange() {
        val file = bytes(10_000, 9)
        val requests = mutableListOf<String>()
        val client = ClipHttpClient("http://camera", connect = { url ->
            FakeConn(url) { c ->
                val uri = url.file
                requests += "${c.requestMethod} $uri ${c.headers["Range"] ?: ""}".trim()
                fun json(text: String) { c.body = text.toByteArray() }
                when {
                    uri.startsWith("/clips") && !uri.contains("after=") -> json(
                        """{"clips":[{"root":"RAWLOOP","clip":"C001","files":2,"bytes":10010}],"next":"RAWLOOP/C001","done":false}""",
                    )
                    uri.startsWith("/clips") -> json(
                        """{"clips":[{"root":"RAWLIVE","clip":"../X","files":1,"bytes":1}],"next":"RAWLIVE/../X","done":true}""",
                    )
                    uri.startsWith("/clipinfo/RAWLOOP/C001") -> json(
                        """{"entries":[{"name":"CLIP.HDR","size":10},{"name":"V001.BIN","size":10000},{"name":"EVIL.SH","size":1}],"done":true}""",
                    )
                    uri.startsWith("/clipcrc/") -> json("""{"crc32":"0000abcd"}""")
                    uri == "/clipfile/RAWLOOP/C001/V001.BIN" -> {
                        val range = c.headers["Range"]
                        if (range == null) {
                            c.body = file
                        } else {
                            val start = range.removePrefix("bytes=").removeSuffix("-").toInt()
                            c.code = 206
                            c.outHeaders["Content-Range"] = "bytes $start-${file.size - 1}/${file.size}"
                            c.body = file.copyOfRange(start, file.size)
                        }
                    }
                    else -> { c.code = 400; json("""{"error":"bad_path"}""") }
                }
            }
        })
        val clips = client.listClips()
        assertEquals(listOf("RAWLOOP/C001"), clips.map { it.id })
        assertEquals(listOf("CLIP.HDR", "V001.BIN"), clips.single().files.map { it.name })
        val resumed = client.open(clips.single(), "V001.BIN", 4000).use { it.readBytes() }
        assertArrayEquals(file.copyOfRange(4000, file.size), resumed)
        assertEquals(0xabcdL, client.crcOf(clips.single(), "V001.BIN"))
        try {
            client.open(clips.single(), "CLIP.HDR", 0).close()
            throw AssertionError("expected an HTTP error")
        } catch (e: ClipHttpClient.HttpError) {
            assertEquals(400, e.code)
            assertEquals("bad_path", e.error)
        }
        assertTrue(requests.all { it.startsWith("GET ") })
        assertTrue(requests.contains("GET /clipfile/RAWLOOP/C001/V001.BIN bytes=4000-"))
    }

    @Test(expected = IllegalArgumentException::class)
    fun httpClientRefusesNamesOutsideTheList() {
        val clip = RawClip(ClipRoot.RAWLOOP, "C001", listOf(ClipFile("V001.BIN", 1)))
        ClipHttpClient("http://127.0.0.1:1").open(clip, "../../DCIM/X.ARW", 0)
    }

    @Test
    fun developParamsAreClamped() {
        val p = DevelopParams.fromMap(
            mapOf("render" to "log", "exposureEv" to 9.0, "kelvin" to 100, "curve" to listOf(listOf(1.0, 0.8), listOf(0.0, -1.0))),
        )
        assertEquals("log", p.render)
        assertEquals(4.0, p.exposureEv, 0.0)
        assertEquals(2000, p.kelvin)
        assertEquals(listOf(0.0 to 0.0, 1.0 to 0.8), p.curve)
        assertTrue(p.lensVignetting && p.lensDistortion && p.lensChromaticAberration) // on unless said
        val off = DevelopParams.fromMap(mapOf("lensDistortion" to false, "lensCa" to false))
        assertTrue(off.lensVignetting)
        assertFalse(off.lensDistortion)
        assertFalse(off.lensChromaticAberration)
    }
}

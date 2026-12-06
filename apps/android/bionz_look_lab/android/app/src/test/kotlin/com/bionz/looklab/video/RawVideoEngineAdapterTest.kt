package com.bionz.looklab.video

import com.bionz.looklab.rawvideo.RawVideoNative
import com.bionz.looklab.rawvideo.RlfHeaderTest
import com.bionz.looklab.rawvideo.TenBitSupport
import com.bionz.looklab.rawvideo.ToneCurve
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * The engine adapter end to end on the JVM: the native engine built for this
 * machine (build.gradle.kts, buildRawVideoJniHost) runs on a real RawLive
 * frame (64 lines of the camera's C0016). The DNG it writes is read back here
 * and its samples checked: they are the camera's own cRAW2 codes.
 */
class RawVideoEngineAdapterTest {

    @get:Rule val tmp = TemporaryFolder()

    private fun needEngine() = assumeTrue("libbionz_raw not built for this machine (needs the JDK's jni.h)", RawVideoNative.isAvailable)

    private fun listing(dir: File): RawClip =
        RawClip(ClipRoot.RAWLIVE, "C0016", dir.listFiles()!!.map { ClipFile(it.name, it.length()) })

    private fun openFixture(adapter: RawVideoEngineAdapter = RawVideoEngineAdapter()): LocalClip {
        val dir = RlfHeaderTest.fixtureDir()
        return adapter.open(dir, listing(dir))
    }

    @Test
    fun opensTheRealClip() {
        needEngine()
        openFixture().use { c ->
            assertEquals(2016, c.width)
            assertEquals(64, c.height)
            assertEquals(1, c.frames)
            // the header says 12000/1001 (a view rate): a RawLive clip plays at 24000/1001
            assertEquals(24000, c.fpsNum)
            assertEquals(1001, c.fpsDen)
        }
    }

    @Test
    fun dngSequenceHoldsTheCameraCodes() {
        needEngine()
        val out = File(tmp.root, "C0016_dng")
        val seen = mutableListOf<Pair<Int, Int>>()
        val adapter = RawVideoEngineAdapter()
        val file = openFixture(adapter).use { c ->
            adapter.export(c, "dng", DevelopParams(), out, { false }) { d, t -> seen += d to t }
        }
        assertEquals(out, file)
        val dng = File(out, "C0016_dng_000000.dng")
        assertTrue(dng.isFile)
        assertTrue(File(out, "C0016_dng_info.txt").readText().contains("2016 x 64"))
        assertEquals(1 to 1, seen.last())

        val t = Tiff(dng.readBytes())
        assertEquals(2016, t.int(256))
        assertEquals(64, t.int(257))
        assertEquals(12, t.int(258))
        assertEquals(32803, t.int(262)) // CFA
        assertArrayEquals(intArrayOf(0, 1, 1, 2), t.values(33422)) // RGGB
        assertEquals(512, t.int(50714))
        assertEquals(16300, t.int(50717))
        assertArrayEquals(intArrayOf(24000, 1001), t.values(51044)) // CinemaDNG frame rate: the export cadence
        val strip = t.int(273)
        assertEquals(2016 * 64 * 3 / 2, t.int(279))
        val codes = unpack12(t.bytes, strip, 2016, 64)
        val lin = t.values(50712)
        assertTrue(codes.all { it < 2048 }) // cRAW2 codes: 11 bits
        val linear = codes.map { lin[it] }.sorted()
        val p01 = linear[linear.size / 1000]
        val median = linear[linear.size / 2]
        assertTrue("black near 512, 0.1th percentile $p01", p01 in 480..520)
        assertTrue("median $median", median in 500..600)
        assertTrue("highlights present, max ${linear.last()}", linear.last() > 2000)
    }

    @Test
    fun previewAndProResFrames() {
        needEngine()
        val adapter = RawVideoEngineAdapter()
        openFixture(adapter).use { c ->
            val p = adapter.preview(c, 0, DevelopParams(), 1008)
            assertEquals(1008, p.width)
            assertEquals(32, p.height)
            assertEquals(p.width * p.height * 4, p.rgba.size)
            for (ch in 0 until 3) assertEquals(p.width * p.height, p.histogram.slice(ch * 64 until ch * 64 + 64).sum())
            assertEquals(p.width * p.height, p.waveform.sum())
            assertTrue("some light in the frame", p.histogram.slice(64 + 8 until 128).sum() > 0)
            // A frame past the end shows the last one, it does not fail.
            assertEquals(1008, adapter.preview(c, 99, DevelopParams(render = "log"), 1008).width)

            val dst = ByteBuffer.allocateDirect(1920 * 60 * 6).order(ByteOrder.nativeOrder())
            adapter.fillRgb48(c, 0, DevelopParams(render = "hdr"), 1920, 60, dst)
            var nonZero = 0
            for (i in 0 until dst.capacity()) if (dst.get(i).toInt() != 0) nonZero++
            assertTrue(nonZero > dst.capacity() / 4)
        }
    }

    @Test
    fun lensCorrectionsThroughTheBridge() {
        needEngine()
        val adapter = RawVideoEngineAdapter()
        openFixture(adapter).use { c ->
            val engine = c.engine!!
            val plain = adapter.preview(c, 0, DevelopParams(), 1008).rgba
            // A6400, E PZ 16-50 at 16 mm: Sony's tags as exiftool -n prints them.
            val vig = shortArrayOf(11, 0, 64, 256, 640, 1280, 2112, 3456, 5504, 8192, 11392, 15168, 0, 0, 0, 0, 0)
            val dist = shortArrayOf(11, 72, -7, -129, -266, -453, -654, -898, -1143, -1409, -1667, -1948, 0, 0, 0, 0, 0)
            val ca = ShortArray(33).also { it[0] = 22; for (i in 1..22) it[i] = (if (i <= 11) 512 else -512).toShort() }
            assertEquals(7, engine.setLens(vig, ca, dist))
            assertEquals(7, engine.lensMask)
            val corrected = adapter.preview(c, 0, DevelopParams(), 1008).rgba
            assertTrue("lens corrections change the frame", !plain.contentEquals(corrected))
            val off = DevelopParams(lensVignetting = false, lensDistortion = false, lensChromaticAberration = false)
            assertArrayEquals("all switches off = no lens", plain, adapter.preview(c, 0, off, 1008).rgba)
            assertEquals(0, engine.setLens(null, null, null))
        }
    }

    @Test
    fun hevcRefusedWithoutTrueTenBit() {
        needEngine()
        val adapter = RawVideoEngineAdapter(tenBit = { _, _ -> TenBitSupport.No("8-bit only") })
        openFixture(adapter).use { c ->
            val e = runCatching { adapter.export(c, "hevc10", DevelopParams(), File(tmp.root, "x.mp4"), { false }) { _, _ -> } }
                .exceptionOrNull()
            assertEquals(RawVideoEngineAdapter.HEVC_NOT_10BIT, e?.message)
        }
    }

    @Test
    fun settingsFollowTheDevelopScreen() {
        needEngine()
        val s = RawVideoEngineAdapter.settingsFor(
            DevelopParams(render = "hdr", exposureEv = 1.0, kelvin = 3200, tint = 0, curve = listOf(0.0 to 0.1, 1.0 to 0.9)),
        )
        assertEquals(ToneCurve.HLG, s.curve)
        assertEquals(1f, s.exposureEv)
        assertEquals(listOf(0f to 0.1f, 1f to 0.9f), s.userCurve)
        assertTrue("tungsten: towards the A matrix", s.illuminantAMix > 0.7f)
        val day = RawVideoEngineAdapter.settingsFor(DevelopParams(kelvin = 6500))
        assertTrue(s.wbRed < day.wbRed && s.wbBlue > day.wbBlue)
        assertEquals(ToneCurve.REC709, day.curve)
        assertEquals(ToneCurve.LOG, RawVideoEngineAdapter.settingsFor(DevelopParams(render = "log")).curve)
    }

    @Test
    fun wholeRealClipWhenGiven() {
        needEngine()
        val dir = File(System.getProperty("rawVideoSamples") ?: "", "rawlive-v49-reel/C0016")
        assumeTrue("set -DrawVideoSamples=<dir> to develop the whole C0016", dir.isDirectory)
        val adapter = RawVideoEngineAdapter()
        adapter.open(dir, listing(dir)).use { c ->
            assertEquals(1134, c.height)
            assertEquals(6, c.frames)
            val out = File(tmp.root, "C0016")
            adapter.export(c, "dng", DevelopParams(), out, { false }) { _, _ -> }
            assertEquals(6, out.listFiles { f -> f.name.endsWith(".dng") }!!.size)
            val p = adapter.preview(c, 5, DevelopParams(), 1008)
            assertEquals(1008 to 566, p.width to p.height)
        }
    }

    @Test
    fun headerInfoForTheGalleryTile() {
        val dir = RlfHeaderTest.fixtureDir()
        val m = VideoRawChannel.headerInfo(listing(dir), dir)
        assertEquals(1, m["frames"])
        assertEquals(24000, m["fpsNum"])
        assertEquals(2016, m["width"])
        assertEquals(64, m["height"])
        assertEquals(11, m["bits"])
        assertEquals(emptyMap<String, Any?>(), VideoRawChannel.headerInfo(RawClip(ClipRoot.RAW1, "S001", emptyList()), dir))
    }

    @Test
    fun previewScopesFromRgb16() {
        val w = 4
        val h = 2
        val b = ByteBuffer.allocate(w * h * 6).order(ByteOrder.LITTLE_ENDIAN)
        repeat(w * h) { i -> if (i == 0) repeat(3) { b.putShort(0xFFFF.toShort()) } else repeat(3) { b.putShort(0) } }
        val p = RawVideoEngineAdapter.previewOf(b, w, h)
        assertEquals(0xFF.toByte(), p.rgba[0])
        assertEquals(0.toByte(), p.rgba[4])
        assertEquals(0xFF.toByte(), p.rgba[7])
        assertEquals(1, p.histogram[63])
        assertEquals(w * h - 1, p.histogram[0])
        assertEquals(4, p.columns)
        assertEquals(1, p.waveform[31]) // column 0, top row
        assertEquals(1008 to 566, RawVideoEngineAdapter.previewSize(2016, 1134, 1008))
        assertEquals(64 to 36, RawVideoEngineAdapter.previewSize(64, 36, 1008))
    }

    /** Just enough TIFF to read the DNG's first IFD. */
    private class Tiff(val bytes: ByteArray) {
        private val b = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
        private val tags = HashMap<Int, IntArray>()

        init {
            check(bytes[0] == 'I'.code.toByte() && bytes[1] == 'I'.code.toByte() && b.getShort(2).toInt() == 42)
            val ifd = b.getInt(4)
            val n = b.getShort(ifd).toInt() and 0xFFFF
            for (i in 0 until n) {
                val e = ifd + 2 + 12 * i
                val tag = b.getShort(e).toInt() and 0xFFFF
                val type = b.getShort(e + 2).toInt()
                val count = b.getInt(e + 4)
                val size = when (type) { 1, 2, 7 -> 1; 3 -> 2; 4, 9 -> 4; else -> 8 }
                val at = if (size * count <= 4) e + 8 else b.getInt(e + 8)
                tags[tag] = IntArray(if (type == 5 || type == 10) count * 2 else count) { k ->
                    when (type) {
                        1, 2, 7 -> bytes[at + k].toInt() and 0xFF
                        3 -> b.getShort(at + 2 * k).toInt() and 0xFFFF
                        else -> b.getInt(at + 4 * k)
                    }
                }
            }
        }

        fun values(tag: Int): IntArray = tags[tag] ?: error("tag $tag missing")
        fun int(tag: Int): Int = values(tag)[0]
    }

    private fun unpack12(p: ByteArray, at: Int, w: Int, h: Int): IntArray {
        val out = IntArray(w * h)
        val rowBytes = (w * 12 + 7) / 8
        for (y in 0 until h) {
            var r = at + rowBytes * y
            var x = 0
            while (x + 1 < w) {
                val b0 = p[r].toInt() and 0xFF
                val b1 = p[r + 1].toInt() and 0xFF
                val b2 = p[r + 2].toInt() and 0xFF
                out[y * w + x] = (b0 shl 4) or (b1 ushr 4)
                out[y * w + x + 1] = ((b1 and 0xF) shl 8) or b2
                x += 2
                r += 3
            }
        }
        return out
    }
}

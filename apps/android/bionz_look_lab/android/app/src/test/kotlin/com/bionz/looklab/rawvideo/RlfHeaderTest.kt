package com.bionz.looklab.rawvideo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.CRC32

/**
 * The RLF header reader on a real RawLive file: 64 lines cropped from the
 * camera's V49 clip C0016 (src/test/resources/rawvideo, header rewritten for
 * the crop, CRC recomputed). With -DrawVideoSamples=<dir> the whole clip
 * (<dir>/rawlive-v49-reel/C0016, kept out of git) is read too.
 */
class RlfHeaderTest {

    @Test
    fun readsTheRealV49Header() {
        val h = RlfHeader.read(fixtureFile())
        assertTrue(h.isCraw2)
        assertEquals(2016, h.widthPx)
        assertEquals(2016, h.lineBytes)
        assertEquals(64, h.lines)
        assertEquals(2016L * 64, h.frameBytes)
        assertEquals(512, h.black)
        assertEquals(11, h.bits)
        assertEquals(12000, h.fpsNum)
        assertEquals(1001, h.fpsDen)
        assertEquals(2, h.step)
        assertEquals(16, h.clipId)
        assertEquals(1, h.frames.size) // one frame per file in V49
        assertEquals(1L, h.frames[0].seq)
        assertEquals(3, h.frames[0].flags) // RL_SF_ENDFLAG | RL_SF_IDLE, tolerated
        assertEquals(64, h.linesOk) // RLX1 extension read
        assertNotNull(h.cadenceMilliHz)
        assertFalse(h.emulator)
        assertTrue(h.isComplete(h.frames[0], fixtureFile().length()))
        assertFalse(h.isComplete(h.frames[0], fixtureFile().length() - 1))
    }

    @Test
    fun summarisesAClipFolder() {
        val s = RlfClipSummary.of(listOf(fixtureFile()))!!
        assertEquals(2016, s.width)
        assertEquals(64, s.height)
        assertEquals(11, s.bits)
        assertEquals(1, s.wholeFrames)
        assertEquals(0, s.lostFrames)
        assertEquals(0, s.badFiles)
    }

    @Test
    fun refusesDamagedOrNewerHeaders() {
        val page = fixtureFile().readBytes().copyOf(RlfHeader.PAGE)
        val bad = page.copyOf().also { it[300] = (it[300] + 1).toByte() }
        assertMessage("CRC", bad)
        val newer = page.copyOf().also { put32(it, 4, 2); recrc(it) }
        assertMessage("newer", newer)
        val notRlf = page.copyOf().also { put32(it, 0, 0x12345678) }
        assertMessage("not an RLF", notRlf)
        assertMessage("shorter", page.copyOf(100))
        val tmp = File.createTempFile("bad", ".RLF").apply { writeBytes(bad); deleteOnExit() }
        assertNull(RlfClipSummary.of(listOf(tmp)))
    }

    @Test
    fun readsTheV56V63V64Blocks() {
        val page = fixtureFile().readBytes().copyOf(RlfHeader.PAGE)
        assertNull(RlfHeader.parse(page).clipStartUs)
        // same words as rl_mod.c: RL56 at 2352, RL64 at 2368 (layout 1), RL63 at 2448 (layout 1)
        put32(page, 2352, RlfHeader.RL56_MAGIC); put32(page, 2356, 128); put32(page, 2360, 844); put32(page, 2364, 1134)
        put32(page, 2368, RlfHeader.RL64_MAGIC); put32(page, 2372, 1); put32(page, 2376, 2); put32(page, 2380, 3)
        put32(page, 2448, RlfHeader.RL63_MAGIC); put32(page, 2452, 1); put32(page, 2456, 2); put32(page, 2460, 4321)
        put32(page, 2468, 0x89ABCDEF.toInt()); put32(page, 2472, 1)
        put32(page, 112, 1000); put32(page, 116, 0)
        recrc(page)
        val h = RlfHeader.parse(page)
        assertEquals(128, h.bandFirstLine)
        assertEquals(1134, h.frameLines)
        assertEquals(2, h.captureStep)
        assertEquals(3, h.stepChanges)
        assertEquals(2, h.pauses)
        assertEquals(4321L, h.pausedMs)
        assertEquals(0x1_89AB_CDEFL, h.clipStartUs)
        assertEquals(1000L, h.t0Us)
        // the header fps words are a view rate: the summary gives the export cadence
        val s = RlfClipSummary.of(listOf(fixtureFile()))!!
        assertEquals(24000, s.fpsNum)
        assertEquals(1001, s.fpsDen)
    }

    @Test
    fun readsTheV66Block() {
        val page = fixtureFile().readBytes().copyOf(RlfHeader.PAGE)
        assertNull(RlfHeader.parse(page).id4Clock)
        assertFalse(RlfHeader.parse(page).timeFromId4)
        // rl_v63.c v66_block: "RL66" at 2568, layout 1, flags, pause why, aborts, src[6], err[6], note ms, views before
        put32(page, 2568, RlfHeader.RL66_MAGIC); put32(page, 2572, 1); put32(page, 2576, 1 or 2); put32(page, 2580, 0x200)
        put32(page, 2588, 1); put32(page, 2612, 12_500)
        put32(page, 2636, 50); put32(page, 2640, 17)
        // RL64 w7 bit 6 = t_us on the id4 clock
        put32(page, 2368, RlfHeader.RL64_MAGIC); put32(page, 2372, 1); put32(page, 2376, 1); put32(page, 2396, 2 or 64)
        recrc(page)
        val h = RlfHeader.parse(page)
        assertTrue(h.timeFromId4)
        assertEquals(listOf(true), h.id4Clock)        // one entry in this file
        assertEquals(listOf<Long?>(12_500L), h.timeErrorUs)
        assertEquals(RlfHeader.RL66_CARD_FULL, h.rl66Flags!! and RlfHeader.RL66_CARD_FULL)
        // worker-time entry: source 0, error unknown
        put32(page, 2588, 0); put32(page, 2612, -1); recrc(page)
        val w = RlfHeader.parse(page)
        assertEquals(listOf(false), w.id4Clock)
        assertEquals(listOf<Long?>(null), w.timeErrorUs)
        // another layout is not read
        put32(page, 2572, 3); recrc(page)
        assertNull(RlfHeader.parse(page).id4Clock)
        assertNull(RlfHeader.parse(page).rl66Version)
    }

    @Test
    fun readsTheV67Layout2Block() {
        val page = fixtureFile().readBytes().copyOf(RlfHeader.PAGE)
        val n = RlfHeader.parse(page).frames.size
        assertTrue("fixture has a table", n >= 1)
        put32(page, 2568, RlfHeader.RL66_MAGIC); put32(page, 2572, 2); put32(page, 2576, 1 or 2)
        put32(page, 2588, 3)                 // bit 0 id4 + bit 1 sentinel laid
        put32(page, 2612, 41_000)            // whole id4 period
        recrc(page)
        val h = RlfHeader.parse(page)
        assertEquals(2, h.rl66Version)
        assertEquals(true, h.id4Clock!![0])
        assertEquals(true, h.sentinelLaid!![0])
        assertEquals(41_000L, h.timeErrorUs!![0])
        assertTrue(h.cardLow)
        assertFalse("no RL_F_LAST needed", h.lastFile)
        // bit 1 alone: worker time, sentinel laid; unused bits are masked off
        put32(page, 2588, 2 or 0x100); recrc(page)
        val s = RlfHeader.parse(page)
        assertEquals(false, s.id4Clock!![0])
        assertEquals(true, s.sentinelLaid!![0])
        // not laid and no stub END+IDLE: unproven; with END+IDLE (flags 0x3) proven
        put32(page, 2588, 1); put32(page, 128 + 28, 0x4); recrc(page)
        val u = RlfHeader.parse(page)
        assertEquals(false, u.sentinelLaid!![0])
        assertTrue(u.unprovenView(0))
        put32(page, 128 + 28, 0x3 or 0x4); recrc(page)
        assertFalse(RlfHeader.parse(page).unprovenView(0))
        // layout 1 never flags a view and has no sentinel bits
        put32(page, 2572, 1); recrc(page)
        val v1 = RlfHeader.parse(page)
        assertNull(v1.sentinelLaid)
        assertFalse(v1.unprovenView(0))
        assertEquals(1, v1.rl66Version)
    }

    @Test
    fun headerWithoutTheExtensionStillReads() {
        val page = fixtureFile().readBytes().copyOf(RlfHeader.PAGE)
        for (i in 3072 until 3200) page[i] = 0
        recrc(page)
        val h = RlfHeader.parse(page)
        assertNull(h.linesOk)
        assertNull(h.cadenceMilliHz)
        assertEquals(64, h.lines)
    }

    @Test
    fun wholeRealClipWhenGiven() {
        val dir = File(System.getProperty("rawVideoSamples") ?: "", "rawlive-v49-reel/C0016")
        assumeTrue("set -DrawVideoSamples=<dir> to read the whole C0016", dir.isDirectory)
        val files = dir.listFiles { f -> f.name.endsWith(".RLF") }!!.toList()
        val s = RlfClipSummary.of(files)!!
        assertEquals(6, files.size)
        assertEquals(2016, s.width)
        assertEquals(1134, s.height)
        assertEquals(6, s.wholeFrames)
        val h = RlfHeader.read(files.minByOrNull { it.name }!!)
        assertEquals(1133, h.linesOk)
        assertEquals(72704L, h.dataOffset) // header zone padded to the card cluster
    }

    private fun assertMessage(part: String, page: ByteArray) {
        val e = runCatching { RlfHeader.parse(page) }.exceptionOrNull()
        assertTrue("expected '$part', got $e", e is RlfException && e.message!!.contains(part))
    }

    private fun put32(b: ByteArray, at: Int, v: Int) {
        ByteBuffer.wrap(b).order(ByteOrder.LITTLE_ENDIAN).putInt(at, v)
    }

    private fun recrc(page: ByteArray) {
        val crc = CRC32().apply { update(page, 0, RlfHeader.PAGE - 4) }.value
        put32(page, RlfHeader.PAGE - 4, crc.toInt())
    }

    companion object {
        fun fixtureDir(): File {
            val url = RlfHeaderTest::class.java.classLoader!!.getResource("rawvideo/rawlive-v49-crop/C0016/F0000000.RLF")
                ?: error("test fixture missing")
            return File(url.toURI()).parentFile!!
        }

        fun fixtureFile(): File = File(fixtureDir(), "F0000000.RLF")
    }
}

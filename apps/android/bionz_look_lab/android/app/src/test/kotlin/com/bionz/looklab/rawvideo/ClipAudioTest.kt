package com.bionz.looklab.rawvideo

import com.bionz.looklab.video.ProResExport
import com.bionz.looklab.video.ProResSettings
import com.bionz.looklab.video.VideoFrameSink
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.CRC32
import kotlin.math.abs

/**
 * RawLive sound on a synthetic clip: AUDIO.RLA + AUDIO.PCM laid out as the camera module writes them
 * (video-raw/audio/rl-son/rl_son.h), and RLF headers carrying the frames' worker times. Every stored sample
 * frame says which Sony byte it is (left = Sony word number, right = its complement), so alignment is exact.
 * With -DrlaSample=<clip dir> a folder written by the camera module's host simulation is read too.
 */
class ClipAudioTest {
    @get:Rule val tmp = TemporaryFolder()

    private val rate = 192_000L          // bytes per second, 48 kHz stereo 16-bit
    private val t0 = 50_000_000L         // worker clock at the clip's first position read

    /** Sony byte -> sample frame content: left = (byte / 4) & 0x7fff, right = its negative. */
    private fun sampleOf(sonyAbs: Long): Pair<Short, Short> {
        val w = ((sonyAbs / 4) and 0x7FFF).toInt()
        return Pair(w.toShort(), (-w).toShort())
    }

    private fun rla(entries: List<AudioSync>, pcmBytes: Long, lost: Long, rateBps: Int = 190_208, flags: Int = 0): ByteArray {
        val b = ByteBuffer.allocate(64 + 32 * entries.size).order(ByteOrder.LITTLE_ENDIAN)
        b.putInt(0, RlaSidecar.MAGIC); b.putInt(4, 1); b.putInt(8, 64); b.putInt(12, flags); b.putInt(16, 0)
        b.putInt(20, 0x3e842400); b.putInt(24, 0x10e000); b.putInt(28, rateBps); b.putInt(32, 48000); b.putInt(36, 2)
        b.putInt(40, 16); b.putInt(44, pcmBytes.toInt()); b.putInt(48, lost.toInt()); b.putInt(52, entries.size); b.putInt(56, 4 shl 8)
        entries.forEachIndexed { i, e ->
            val o = 64 + 32 * i
            b.putLong(o, e.timeUs); b.putLong(o + 8, e.sonyAbs); b.putInt(o + 16, e.pcmOff.toInt()); b.putInt(o + 20, e.flags)
            b.putInt(o + 24, e.ch0Wp.toInt()); b.putInt(o + 28, e.ch1Wp.toInt())
        }
        val a = b.array()
        val crc = CRC32().apply { update(a, 0, 60); update(a, 64, a.size - 64) }.value
        b.putInt(60, crc.toInt())
        return a
    }

    /** Stream of Sony bytes [from, from + len) in sample-frame form. */
    private fun pcm(from: Long, len: Long): ByteArray {
        val b = ByteBuffer.allocate(len.toInt()).order(ByteOrder.LITTLE_ENDIAN)
        var a = from
        while (b.remaining() >= 4) { val (l, r) = sampleOf(a); b.putShort(l); b.putShort(r); a += 4 }
        return b.array()
    }

    /** RLF page with [frames] (seq, worker time) only: enough for RlfHeader and the frame clock. */
    private fun rlf(dir: File, name: String, frames: List<Pair<Long, Long>>) {
        val b = ByteBuffer.allocate(RlfHeader.PAGE).order(ByteOrder.LITTLE_ENDIAN)
        b.putInt(0, RlfHeader.MAGIC); b.putInt(4, 1); b.putInt(8, 4096); b.putInt(20, frames.size)
        frames.forEachIndexed { i, (seq, t) -> val e = 128 + 32 * i; b.putInt(e, seq.toInt()); b.putLong(e + 8, t) }
        val a = b.array()
        val crc = CRC32().apply { update(a, 0, RlfHeader.PAGE - 4) }.value
        b.putInt(RlfHeader.PAGE - 4, crc.toInt())
        File(dir, name).writeBytes(a)
    }

    /** A 10 s clip: Sony's bytes 0.. stored from 0, sync every second, worker reads late by 0..400 µs. */
    private fun clip(gapAt: Long = -1, gapLen: Long = 0): File {
        val dir = tmp.newFolder("C0001")
        val entries = ArrayList<AudioSync>()
        val total = 10 * rate - 8192
        for (s in 0..10) {
            val t = t0 + s * 1_000_000L + (s * 37 % 400)
            val sony = (t - t0) * rate / 1_000_000L
            val shift = if (gapAt in 0 until sony) -gapLen else 0L
            val wp0 = 0x3e842400L + (sony + 0x10e000L - 4) % 0x10e000L
            val wp1 = 0x3e842400L + (sony + 2 * 0x10e000L - 4 - 0x3c00) % 0x10e000L
            entries.add(AudioSync(t, sony, sony + shift, if (s == 0) AudioSync.FLAG_START else 0, wp0, wp1))
        }
        if (gapAt >= 0) {
            // the gap entry: from Sony byte gapAt + gapLen on, the stream continues at gapAt
            val t = t0 + (gapAt + gapLen) * 1_000_000L / rate
            entries.add(AudioSync(t, gapAt + gapLen, gapAt, AudioSync.FLAG_GAP))
            entries.sortBy { it.timeUs }
            File(dir, "AUDIO.PCM").writeBytes(pcm(0, gapAt) + pcm(gapAt + gapLen, total - gapAt - gapLen))
            File(dir, "AUDIO.RLA").writeBytes(rla(entries, total - gapLen, gapLen))
        } else {
            File(dir, "AUDIO.PCM").writeBytes(pcm(0, total))
            File(dir, "AUDIO.RLA").writeBytes(rla(entries, total, 0))
        }
        return dir
    }

    @Test
    fun parsesTheSidecarAndRefusesDamage() {
        val dir = clip()
        val side = File(dir, "AUDIO.RLA").readBytes()
        val r = RlaSidecar.parse(side)
        assertEquals(11, r.sync.size)
        assertEquals(190_208, r.rateBps)
        assertEquals(48000, r.sampleRate)
        assertEquals(2, r.channels)
        assertEquals(16, r.bits)
        assertEquals(4, r.frameBytes)
        // both raw pointers kept: channel 1 trails channel 0 by 0x3C00 bytes, as on the camera
        assertTrue(r.sync.all { (it.ch0Wp - it.ch1Wp + 0x10e000L) % 0x10e000L == 0x3c00L })
        val bad = side.copyOf().also { it[70] = (it[70] + 1).toByte() }
        assertTrue(runCatching { RlaSidecar.parse(bad) }.exceptionOrNull() is ClipAudioException)
        val newer = side.copyOf().also { it[4] = 2 }
        assertTrue(runCatching { RlaSidecar.parse(newer) }.exceptionOrNull() is ClipAudioException)
        // 384000 B/s measured: the ring holds 32-bit samples
        assertEquals(32, RlaSidecar.parse(rla(r.sync, 1000, 0, rateBps = 384_000)).bits)
    }

    @Test
    fun noSoundFolderGivesNull() {
        val dir = tmp.newFolder("C0002")
        assertNull(ClipAudio.load(dir))
        File(dir, "AUDIO.RLA").writeBytes(ByteArray(10))
        assertNull(ClipAudio.load(dir))
    }

    @Test
    fun rendersTheSamplesSonyWroteAtThatTime() {
        val a = ClipAudio.load(clip())!!
        for (sec in listOf(0.25, 1.0, 3.5, 7.75)) {
            val t = t0 + sec * 1e6
            val pcm = a.render(t, 480)
            val expect = Math.round((t - t0) * rate / 1e6 / 4) * 4
            val (l, r) = sampleOf(expect)
            // within 2 sample frames: the sync jitter of 0..400 µs is averaged by the fit
            val got = pcm[0].toInt() and 0x7FFF
            assertTrue("at $sec s: left $got want ${l.toInt()}", abs(got - l.toInt()) <= 2)
            assertEquals((-pcm[0]).toShort(), pcm[1])
            for (i in 1 until 480) assertEquals(((got + i) and 0x7FFF).toShort(), pcm[2 * i])
            assertEquals(r, (-l).toShort())
        }
    }

    @Test
    fun silenceBeforeTheStreamAndAfterItsEnd() {
        val a = ClipAudio.load(clip())!!
        val before = a.render(t0 - 10_000.0, 960)          // 10 ms before the first byte, 20 ms long
        assertTrue((0 until 2 * 470).all { before[it] == 0.toShort() })
        assertTrue(before[2 * 959] != 0.toShort())
        val after = a.render(t0 + 11e6, 100)
        assertTrue(after.all { it == 0.toShort() })
    }

    @Test
    fun aGapKeepsTheMappingOnBothSides() {
        val gapAt = 4L * rate
        val gapLen = 96_000L                                // half a second lost by the camera
        val a = ClipAudio.load(clip(gapAt, gapLen))!!
        assertEquals(gapAt, a.pcmOffsetOf(gapAt + gapLen))
        assertEquals(gapAt - 4, a.pcmOffsetOf(gapAt - 4))
        assertNull(a.pcmOffsetOf(gapAt + 100))
        val late = a.render(t0 + 6e6, 10)
        val expect = (6 * rate / 4) and 0x7FFF
        assertTrue(abs((late[0].toInt() and 0x7FFF) - expect.toInt()) <= 2)
        // inside the lost half second: silence, never the samples that follow the gap
        val lost = a.render(t0 + 4.2e6, 10)
        assertTrue(lost.all { it == 0.toShort() })
        // just before the gap: the samples Sony wrote then
        val before = a.render(t0 + 3.9e6, 10)
        assertTrue(abs((before[0].toInt() and 0x7FFF) - ((3.9 * rate / 4).toLong() and 0x7FFF).toInt()) <= 2)
    }

    @Test
    fun timelineAudioCutsExactSampleCountsPerFrame() {
        val a = ClipAudio.load(clip())!!
        val rate = FrameRate(24000, 1001)
        val ta = TimelineAudio(a, t0 + 1e6, rate)
        var total = 0L
        for (n in 0 until 1001) total += ta.samplesFor(n).size / 2
        assertEquals(ta.samplesBefore(1001), total)
        assertEquals(1001L * 48000 * 1001 / 24000, total)
        // the first sample of frame 24 is about one 23.976 fps second of Sony bytes after the start
        val f24 = ta.samplesFor(24)
        val expect = ((1e6 + 24 * 1001 / 24000.0 * 1e6) * this.rate / 1e6 / 4).toLong() and 0x7FFF
        assertTrue(abs((f24[0].toInt() and 0x7FFF) - expect.toInt()) <= 3)
    }

    @Test
    fun firstFrameTimeComesFromTheRlfTables() {
        val dir = clip()
        // 48 views in 8 files of 6, seen by the worker 0.3 to 60 ms late (every fifth one nearly on time)
        fun late(it: Int) = if (it % 5 == 0) 300L else (it * 7919L % 60_000)
        for (f in 0 until 8) rlf(dir, "F%07d.RLF".format(f), (6 * f until 6 * f + 6).map { Pair(10L + it, t0 + 200_000 + it * 41_708L + late(it)) })
        val frames = (0 until 48).map { FrameEntry(it * 41_708L, 10L + it, 0, true) }
        val info = ClipInfo(ClipKind.RAWLIVE, FramePacking.CRAW2, 64, 32, frames, 0, 24000, 1001, 512, 16383, false, false, "t")
        val tl = Timeline.plan(frames, fillLost = true)
        val start = TimelineAudio.firstFrameUs(dir, tl)!!
        assertTrue("start $start", abs(start - (t0 + 200_000)) < 2_000)
        // the timeline's own start moves the sound with it
        assertEquals(start + 41_708, TimelineAudio.firstFrameUs(dir, tl.copy(startUs = 41_708))!!, 0.5)
        assertNotNull(TimelineAudio.of(dir, info, tl, FrameRate(24000, 1001)))
        assertNull(TimelineAudio.of(dir, info.copy(kind = ClipKind.RAW1), tl, FrameRate(24000, 1001)))
    }

    @Test
    fun proResExportHandsTheSoundOfEachFrame() {
        val settings = ProResSettings(width = 16, height = 16, audioRate = 48000, audioChannels = 2)
        val got = ArrayList<Int>()
        val sink = object : VideoFrameSink {
            override var framesWritten = 0L
            override val bytesWritten get() = 0L
            override fun addRgb48(frame: ByteBuffer, strideValues: Int) { framesWritten++ }
            override fun addPcm16(samples: ShortArray, frames: Int) { assertEquals(samples.size, 2 * frames); got += frames }
            override fun finish() {}
            override fun abort() {}
            override fun close() {}
        }
        val ta = TimelineAudio(ClipAudio.load(clip())!!, t0 + 1e6, FrameRate(24000, 1001))
        val out = ProResExport.run(sink, settings, 48, { _, _ -> }, audio = { ta.samplesFor(it) })
        assertTrue(out is ProResExport.Outcome.Done)
        assertEquals(48, got.size)
        assertEquals(ta.samplesBefore(48), got.sumOf { it.toLong() })
        assertTrue(got.all { it == 2002 || it == 2003 })      // 48000 x 1001 / 24000 = 2002
    }

    @Test
    fun streamWithoutItsSidecarIsReadFromTheClipStart() {
        val dir = tmp.newFolder("C0011")
        // a crash: AUDIO.PCM (sample k holds k) but no AUDIO.RLA
        val n = 48_000
        val pcm = ByteBuffer.allocate(4 * n).order(ByteOrder.LITTLE_ENDIAN)
        for (k in 0 until n) { pcm.putShort(k.toShort()); pcm.putShort(k.toShort()) }
        File(dir, "AUDIO.PCM").writeBytes(pcm.array())
        assertNull(ClipAudio.load(dir))
        val a = ClipAudio.load(dir, fallbackStartUs = 5_000_000)!!
        assertTrue(a.sidecar.approximate)
        assertEquals(48_000, a.sampleRate)
        // half a second after the clip start: sample 24000
        assertEquals(24_000, a.render(5_500_000.0, 1)[0].toInt() and 0xFFFF)
        // an empty stream stays silent
        File(dir, "AUDIO.PCM").writeBytes(ByteArray(0))
        assertNull(ClipAudio.load(dir, fallbackStartUs = 5_000_000))
    }

    @Test
    fun sidecarWithoutEndPlaysTheWholeStream() {
        // V63+: AUDIO.RLA rewritten every 2 s; a crash keeps a copy whose pcm_bytes is older than the stream
        val dir = tmp.newFolder("C0040")
        val entries = (0..4).map { s ->
            val t = t0 + s * 1_000_000L
            val sony = s * rate
            AudioSync(t, sony, sony, if (s == 0) AudioSync.FLAG_START else 0)
        }
        val total = 6 * rate                          // 2 s more in the stream than the copy says
        File(dir, "AUDIO.PCM").writeBytes(pcm(0, total))
        File(dir, "AUDIO.RLA").writeBytes(rla(entries, 4 * rate, 0, rateBps = rate.toInt()))
        val a = ClipAudio.load(dir)!!
        assertFalse(a.sidecar.closed)
        assertEquals(total, a.storedBytes)
        // 5.5 s: past the last sync entry, read on the fitted line
        val s = a.render((t0 + 5_500_000L).toDouble(), 1)
        assertEquals(sampleOf(5_500_000L * rate / 1_000_000L).first, s[0])
        // with its END entry the table's count is final
        File(dir, "AUDIO.RLA").writeBytes(rla(entries + AudioSync(t0 + 4_000_000L, 4 * rate, 4 * rate, AudioSync.FLAG_END), 4 * rate, 0, rateBps = rate.toInt()))
        val closed = ClipAudio.load(dir)!!
        assertTrue(closed.sidecar.closed)
        assertEquals(4 * rate, closed.storedBytes)
    }

    @Test
    fun stoppedBeforeMeasuringTheRatePlaysTheStreamOnceThenSilence() {
        // V67 C0021: the module stopped early (flags 0x10), rate 0, one START entry, 0.29 s of stream
        val dir = tmp.newFolder("C0041")
        val total = 55_680L
        File(dir, "AUDIO.PCM").writeBytes(pcm(0, total))
        File(dir, "AUDIO.RLA").writeBytes(rla(listOf(AudioSync(t0, 0, 0, AudioSync.FLAG_START)), total, 0, rateBps = 0, flags = 0x10))
        val a = ClipAudio.load(dir)!!
        val mid = a.render(t0 + 100_000.0, 1)
        assertEquals(sampleOf(100_000L * rate / 1_000_000L).first, mid[0])
        assertTrue(a.render(t0 + 1e6, 4800).all { it == 0.toShort() })
    }

    @Test
    fun tornSidecarFallsBackToTheClipStart() {
        val dir = clip()
        val side = File(dir, "AUDIO.RLA")
        side.writeBytes(side.readBytes().copyOf(64 + 32 * 3))   // cut in the middle of a rewrite: CRC and count disagree
        assertNull(ClipAudio.load(dir))
        val a = ClipAudio.load(dir, fallbackStartUs = t0)!!
        assertTrue(a.sidecar.approximate)
        assertEquals(File(dir, "AUDIO.PCM").length() and 3L.inv(), a.storedBytes)
    }

    @Test
    fun readsAClipWrittenByTheCameraModuleSimulation() {
        val dir = System.getProperty("rlaSample")?.let(::File)
        assumeTrue(dir != null && dir.isDirectory)
        val a = ClipAudio.load(dir!!)!!
        assertTrue(a.sidecar.sync.size >= 2)
        assertEquals(a.sidecar.pcmBytes, a.storedBytes)
        // the simulation stores Sony words 0x50000000 | word number (left = its low 16 bits): consecutive in a gap-free stream
        val s = a.render(a.sidecar.sync[1].timeUs.toDouble(), 64)
        for (i in 1 until 64) assertEquals(((s[2 * (i - 1)].toInt() and 0xFFFF) + 1) and 0xFFFF, s[2 * i].toInt() and 0xFFFF)
    }
}

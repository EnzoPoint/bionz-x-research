package com.bionz.looklab.rawvideo

import com.bionz.looklab.video.ProResExport
import com.bionz.looklab.video.ProResSettings
import com.bionz.looklab.video.VideoFrameSink
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer

class RawVideoExportTest {

    private fun info(w: Int = 2016, h: Int = 1134, fps: Int = 0, frames: List<FrameEntry> = emptyList()) = ClipInfo(
        kind = ClipKind.RAWLOOP, packing = FramePacking.CRAW2, width = w, height = h, frames = frames,
        lostFrames = 0, fpsNum = fps, fpsDen = 1001, black = 512, white = 16300, emulator = false,
        curveFromClip = false, build = ""
    )

    private fun f(complete: Boolean = true, lost: Int = 0) = FrameEntry(-1, 0, lost, complete)

    @Test
    fun tenBitOnlyFromAProvenPhone() {
        val yes = RawVideoExport.choose(ExportFormat.HEVC_MAIN10, TenBitSupport.Yes("c2.qti.hevc.encoder", 870))
        assertEquals(ExportFormat.HEVC_MAIN10, yes.format)
        assertFalse(yes.fellBack)
        val no = RawVideoExport.choose(ExportFormat.HEVC_MAIN10, TenBitSupport.No("Android 13 or later is needed"))
        assertEquals(ExportFormat.DNG_SEQUENCE, no.format)
        assertTrue(no.fellBack)
        assertEquals("Android 13 or later is needed", no.reason)
        val untested = RawVideoExport.choose(ExportFormat.HEVC_MAIN10, null)
        assertEquals(ExportFormat.DNG_SEQUENCE, untested.format)
        assertTrue(untested.fellBack)
    }

    @Test
    fun proResNeedsItsLibraryOnly() {
        assertEquals(ExportFormat.PRORES, RawVideoExport.choose(ExportFormat.PRORES, null, proResAvailable = true).format)
        val missing = RawVideoExport.choose(ExportFormat.PRORES, TenBitSupport.Yes("x", 900), proResAvailable = false)
        assertEquals(ExportFormat.DNG_SEQUENCE, missing.format)
        assertTrue(missing.fellBack)
        val dng = RawVideoExport.choose(ExportFormat.DNG_SEQUENCE, null)
        assertFalse(dng.fellBack)
        assertNull(dng.reason)
    }

    @Test
    fun trueTenBitNeedsBothStreamAndLevels() {
        val ten = HevcSpsInfo(2, 1, 1920, 1080, 10, 10)
        assertTrue(RawVideoExport.isTrueTenBit(ten, 300))
        assertFalse(RawVideoExport.isTrueTenBit(ten, 256)) // an 8-bit path collapses the ramp
        assertFalse(RawVideoExport.isTrueTenBit(null, 877))
        assertFalse(RawVideoExport.isTrueTenBit(HevcSpsInfo(2, 1, 1920, 1080, 10, 8), 877))
    }

    @Test
    fun rampHasMoreThan256Levels() {
        val ramp = IntArray(1920) { RawVideoExport.rampLuma(it, 1920) }
        assertEquals(64, ramp.first())
        assertEquals(940, ramp.last())
        assertTrue(RawVideoExport.distinctLevels(ramp) > 800)
        val eight = IntArray(1920) { (RawVideoExport.rampLuma(it, 1920) shr 2) shl 2 }
        assertTrue(RawVideoExport.distinctLevels(eight) <= 256)
    }

    @Test
    fun outputSizes() {
        assertEquals(Pair(1920, 1080), RawVideoExport.outputSize(2016, 1134))
        assertEquals(Pair(1920, 774), RawVideoExport.outputSize(1984, 800))
        assertEquals(Pair(1600, 900), RawVideoExport.outputSize(1600, 900))
    }

    @Test
    fun estimates() {
        val i = info()
        val rate = FrameRate.FILM
        val hevc = RawVideoExport.estimateBytes(ExportFormat.HEVC_MAIN10, i, 240, rate)
        assertTrue(hevc in 80_000_000L..95_000_000L) // 10 s at 70 Mbit/s
        val dng = RawVideoExport.estimateBytes(ExportFormat.DNG_SEQUENCE, i, 240, rate)
        assertTrue(dng > 240L * 2016 * 1134 * 3 / 2)
        val prores = RawVideoExport.estimateBytes(ExportFormat.PRORES, i, 240, rate)
        assertTrue(prores in 260_000_000L..290_000_000L)
    }

    @Test
    fun dngNames() {
        assertEquals("C0007_000000.dng", RawVideoExport.dngFrameName("C0007", 0))
        assertEquals("C0007_000123.dng", RawVideoExport.dngFrameName("C0007", 123))
    }

    @Test
    fun frameRateFallsBackToFilm() {
        assertEquals(FrameRate.FILM, FrameRate.of(info()))
        assertEquals(FrameRate(24000, 1001), FrameRate.of(info(fps = 24000)))
        assertEquals(41708L, FrameRate.FILM.ptsUs(1))
    }

    @Test
    fun timelineFillsLostFramesWithThePreviousOne() {
        val frames = listOf(f(), f(), f(lost = 2), f(complete = false), f(), f(complete = false))
        val filled = Timeline.plan(frames, fillLost = true)
        assertEquals(listOf(0, 1, 1, 1, 2, 2, 4), filled.sources)
        assertEquals(3, filled.filled)
        val dropped = Timeline.plan(frames, fillLost = false)
        assertEquals(listOf(0, 1, 2, 4), dropped.sources)
        assertEquals(3, dropped.dropped) // the trailing stop frame is not a loss
    }

    @Test
    fun rawLivePlaysAtFilmWhateverItsHeaderSays() {
        assertEquals(FrameRate.FILM, FrameRate.of(info(fps = 12000).copy(kind = ClipKind.RAWLIVE)))
    }

    @Test
    fun captureTimesSpreadALotBackFromItsNewestView() {
        // lot 1: seq 1..3 stamped one by one; lot 2: seq 4..7 stamped together at 300 ms; lot 3: 8, 10, 12 at 400 ms
        val seq = listOf(1L, 2, 3, 4, 5, 6, 7, 8, 10, 12)
        val t = listOf(0L, 42_000, 84_000, 300_000, 300_000, 300_000, 300_000, 400_000, 400_000, 400_000)
        val e = CaptureTimes.estimate(seq, t)
        assertEquals(listOf(0L, 42_000, 84_000), e.take(3).toList())
        // lot 2 pace: (300 - 84) ms over 4 numbers = 54 ms, newest view at 300 ms
        assertEquals(300_000L, e[6])
        assertEquals(300_000L - 3 * 54_000L, e[3])
        // lot 3 pace: 100 ms over 5 numbers = 20 ms
        assertEquals(400_000L - 4 * 20_000L, e[7])
        assertEquals(400_000L, e[9])
        for (i in 1 until e.size) assertTrue(e[i] > e[i - 1])
        // a pause: the pace is capped at 90 ms a number, so views stay near their lot
        val p = CaptureTimes.estimate(listOf(1L, 2, 3), listOf(0L, 5_000_000, 5_000_000))
        assertEquals(5_000_000L - 90_000L, p[1])
    }

    @Test
    fun timelineByTimeHoldsThroughGapsAndDropsDenseViews() {
        val us = FrameRate.FILM.frameDurationUs
        fun e(t: Double, s: Long, ok: Boolean = true) = FrameEntry(Math.round(t), s, 0, ok)
        // views at output frames 0, 1, (2 missing on the card), 5 (pause), then two within one frame
        val frames = listOf(e(0.0, 1), e(us, 2), e(2 * us + 3_000, 3, ok = false), e(5 * us, 6), e(6 * us, 7), e(6 * us + 5_000, 8))
        val tl = Timeline.byTime(frames, FrameRate.FILM)
        assertEquals(listOf(0, 1, 1, 1, 1, 3, 5), tl.sources)
        assertEquals(3, tl.filled)
        assertEquals(1, tl.dropped) // view 4 is replaced by view 5, captured in the same output frame
        assertEquals(0L, tl.startUs)
        val live = info(frames = frames).copy(kind = ClipKind.RAWLIVE)
        assertEquals(tl, Timeline.forClip(live, FrameRate.FILM))
        // other clips keep the frame-count timeline
        assertEquals(Timeline.plan(frames, fillLost = true), Timeline.forClip(info(frames = frames), FrameRate.FILM))
    }

    @Test
    fun timelineOfAnEmptyClip() {
        assertTrue(Timeline.plan(listOf(f(complete = false)), fillLost = true).sources.isEmpty())
    }

    @Test
    fun clipInfoFromNativeArrays() {
        val ints = intArrayOf(2, 2, 1984, 800, 3, 2, 1, 24000, 1001, 512, 16300, 1, 0)
        val longs = longArrayOf(0, 10, 0, 1, 41708, 11, 0, 1, 125124, 14, 2, 0)
        val i = ClipInfo.fromNative(ints, longs, "ILCE-6400 8.2.5.7")!!
        assertEquals(ClipKind.RAWLIVE, i.kind)
        assertEquals(FramePacking.CRAW2, i.packing)
        assertEquals(2, i.completeFrames)
        assertEquals(2, i.frames[2].lostBefore)
        assertTrue(i.emulator)
        assertNull(ClipInfo.fromNative(intArrayOf(9, 2, 1, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0), LongArray(0), ""))
    }

    @Test
    fun settingsLayoutMatchesTheNativeSide() {
        val s = RawDevelopSettings(exposureEv = 0.5f, curve = ToneCurve.LOG, demosaic = DemosaicMethod.BILINEAR,
            correctHotPixels = false)
        val a = s.toNative()
        assertEquals(15, a.size)
        assertEquals(0f, a[10]) // no user curve
        assertEquals(listOf(1f, 1f, 1f, 1f), a.slice(11..14)) // lens switches on, full vignetting
        assertEquals(RawDevelopSettings.DAYLIGHT_RED, a[0])
        assertEquals(0.5f, a[3])
        assertEquals(2f, a[5])
        assertEquals(0f, a[6])
        assertEquals(1f, a[7])
        assertEquals(0f, a[8])
        val n = s.asShotNeutral()
        assertEquals(1f / RawDevelopSettings.DAYLIGHT_RED, n[0], 1e-6f)
        val c = s.copy(curve = ToneCurve.HLG, userCurve = listOf(0f to 0f, 0.5f to 0.4f, 1f to 1f)).toNative()
        assertEquals(21, c.size)
        assertEquals(3f, c[5])
        assertEquals(3f, c[10])
        assertEquals(0.5f, c[13])
        assertEquals(0.4f, c[14])
        val d = s.copy(lensDistortion = false, lensVignettingAmount = 0.5f).toNative()
        assertEquals(listOf(1f, 0f, 1f, 0.5f), d.slice(11..14))
    }

    @Test
    fun proResSettingsFollowTheClip() {
        val s = RawProResExport.settingsFor(info(), FrameRate.FILM)
        assertEquals(1920, s.width)
        assertEquals(1080, s.height)
        assertEquals(24000, s.fpsNum)
        assertEquals(1920 * 1080 * 6, s.rgb48FrameBytes)
    }

    @Test
    fun infoTextSaysWhatWasFilled() {
        val t = Timeline(listOf(0, 0, 1), filled = 1, dropped = 0)
        val text = DngSequenceExporter.infoText(info(), "C0001", t, FrameRate.FILM)
        assertTrue(text.contains("frames written: 3"))
        assertTrue(text.contains("filled with the previous one: 1"))
        assertTrue(text.contains("not in the clip"))
    }

    private class CountingSink : VideoFrameSink {
        override var framesWritten = 0L
        override val bytesWritten get() = framesWritten * 10
        var aborted = false
        override fun addRgb48(frame: ByteBuffer, strideValues: Int) {
            framesWritten++
        }
        override fun finish() {}
        override fun abort() {
            aborted = true
        }
        override fun close() {}
    }

    @Test
    fun proResLoopRunsOverTheTimeline() {
        // The ProRes loop itself, fed like RawProResExport feeds it (no native code here).
        val sink = CountingSink()
        val settings = ProResSettings(64, 32)
        val timeline = Timeline(listOf(0, 1, 1, 2), 1, 0)
        val seen = ArrayList<Int>()
        val out = ProResExport.run(sink, settings, timeline.sources.size, { n, _ -> seen.add(timeline.sources[n]) })
        assertTrue(out is ProResExport.Outcome.Done)
        assertEquals(listOf(0, 1, 1, 2), seen)
        assertEquals(4L, sink.framesWritten)
        assertFalse(sink.aborted)
    }
}

package com.bionz.looklab.rawvideo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder

class FrameFillTest {

    private val rate = FrameRate.FILM
    private val dur = rate.frameDurationUs

    /** Whole views at [timesUs] (sequence = index), as ClipInfo gives a RawLive clip. */
    private fun views(vararg timesUs: Long, broken: Set<Int> = emptySet()) =
        timesUs.mapIndexed { i, t -> FrameEntry(t, i.toLong(), 0, i !in broken) }

    @Test
    fun repeatIsTheTimelineAsItWas() {
        val frames = views(0, 100_000, 200_000)
        val t = Timeline.byTime(frames, rate)
        val plan = FillPlan.of(t, rate, Timeline.captureTimes(frames), FrameFill.REPEAT)
        assertEquals(FrameFill.REPEAT, plan.fill)
        assertEquals(t.sources, plan.frames.map { it.a })
        assertEquals(List(t.sources.size) { rate.ptsUs(it) }, plan.frames.map { it.ptsUs })
        assertEquals(0, plan.blendedFrames)
        assertEquals(t.sources.size, plan.audioFrames)
    }

    @Test
    fun blendFadesOnlyHeldFramesTowardTheNextView() {
        // views 125 ms apart: each shown for 3 frames, the 2 held ones blended
        val frames = views(0, 125_000, 250_000)
        val t = Timeline.byTime(frames, rate)
        val times = Timeline.captureTimes(frames)
        val plan = FillPlan.of(t, rate, times, FrameFill.BLEND)
        assertEquals(t.sources, plan.frames.map { it.a })
        assertEquals(t.sources.size, plan.frames.size)
        plan.frames.forEachIndexed { n, f ->
            val held = n > 0 && t.sources[n - 1] == f.a
            if (!held) {
                assertFalse("frame $n is a real view", f.blended)
            } else if (f.blended) {
                assertEquals(f.a + 1, f.b)
                val expected = (t.startUs + n * dur - times[f.a]) / (times[f.b] - times[f.a])
                assertEquals(expected, f.weight.toDouble(), 1e-4)
                assertTrue(f.weight > 0f && f.weight < 1f)
            }
            assertEquals(rate.ptsUs(n), f.ptsUs)
        }
        assertTrue(plan.blendedFrames > 0)
        // the last view has nothing after it: never blended
        assertFalse(plan.frames.last().blended)
    }

    @Test
    fun blendHoldsAcrossAPause() {
        // 2 s gap: a pause, not motion; the held view stays as it is
        val frames = views(0, 42_000, 2_042_000, 2_084_000)
        val t = Timeline.byTime(frames, rate)
        val plan = FillPlan.of(t, rate, Timeline.captureTimes(frames), FrameFill.BLEND)
        assertTrue(plan.frames.none { it.blended && it.a == 1 })
    }

    @Test
    fun vfrKeepsRealViewsAtTheirOwnTimes() {
        val frames = views(0, 50_000, 55_000, 200_000, 500_000)
        val t = Timeline.byTime(frames, rate)
        val times = Timeline.captureTimes(frames)
        val whole = BooleanArray(frames.size) { frames[it].complete }
        val plan = FillPlan.of(t, rate, times, FrameFill.VFR, whole)
        // every whole view once, the one the 24p grid left out (50 ms) included, in time order
        assertEquals(1, t.dropped)
        assertEquals(listOf(0, 1, 2, 3, 4), plan.frames.map { it.a })
        assertEquals(plan.frames.map { times[it.a] - t.startUs }, plan.frames.map { it.ptsUs })
        assertEquals(plan.frames.size, plan.frames.map { it.a }.toSet().size)
        assertEquals(0, plan.blendedFrames)
        // the sound stays on the 24p grid of the repeat timeline: same track, same sync
        assertEquals(t.sources.size, plan.audioFrames)
        // the last view lands where the 24p timeline put it, within half a frame
        assertEquals((t.sources.size - 1) * dur, plan.frames.last().ptsUs.toDouble(), dur / 2)
    }

    @Test
    fun vfrSkipsBrokenViewsAndTimingFixUps() {
        val frames = views(0, 3_000, 100_000, 200_000, broken = setOf(2))
        val t = Timeline.byTime(frames, rate)
        val whole = BooleanArray(frames.size) { frames[it].complete }
        val plan = FillPlan.of(t, rate, Timeline.captureTimes(frames), FrameFill.VFR, whole)
        assertEquals(listOf(0, 3), plan.frames.map { it.a })
        for (k in 1 until plan.frames.size) assertTrue(plan.frames[k].ptsUs - plan.frames[k - 1].ptsUs >= FillPlan.MIN_VFR_GAP_US)
    }

    @Test
    fun noCaptureTimesMeansRepeat() {
        val t = Timeline(listOf(0, 0, 1), 1, 0)
        assertEquals(FrameFill.REPEAT, FillPlan.of(t, rate, null, FrameFill.VFR).fill)
        assertEquals(FrameFill.REPEAT, FillPlan.of(t, rate, null, FrameFill.BLEND).fill)
    }

    @Test
    fun fillCodesRoundTrip() {
        for (f in FrameFill.entries) assertEquals(f, FrameFill.of(f.code))
        assertEquals(FrameFill.REPEAT, FrameFill.of(null))
        assertEquals(FrameFill.REPEAT, FrameFill.of("optical-flow"))
    }

    @Test
    fun statsCountRealViewsAndTheLongestHold() {
        val t = Timeline(listOf(0, 0, 1, 2, 2, 2, 2, 3), filled = 4, dropped = 0)
        val s = FillStats.of(t, rate)
        assertEquals(8, s.outputFrames)
        assertEquals(4, s.realFrames)
        assertEquals(50, s.realPercent)
        assertEquals(4, s.longestHoldFrames)
        assertEquals(4 * 1001 / 24000.0, s.longestHoldSeconds, 1e-9)
        assertEquals(167L, s.toMap()["longestHoldMs"])
        // C0020 as measured: 445 real of 528 never rounds up to a better figure
        assertEquals(84, FillStats(528, 445, 2, dur).realPercent)
        assertEquals(100, FillStats.of(Timeline(listOf(0, 1, 2), 0, 0), rate).realPercent)
    }

    @Test
    fun mixIsAWeightedAverage() {
        assertEquals(1000, FrameBlend.mixSample(1000, 3000, 0))
        assertEquals(2000, FrameBlend.mixSample(1000, 3000, 32768))
        assertEquals(65535, FrameBlend.mixSample(65535, 65535, 40000))
        val a = ByteBuffer.allocateDirect(8).order(ByteOrder.LITTLE_ENDIAN)
        val b = ByteBuffer.allocateDirect(8).order(ByteOrder.LITTLE_ENDIAN)
        for (i in 0 until 4) {
            a.putShort(2 * i, 0)
            b.putShort(2 * i, 40000.toShort())
        }
        FrameBlend.mix16(a, b, 4, 0.25f)
        for (i in 0 until 4) assertEquals(10000, a.getShort(2 * i).toInt() and 0xFFFF)
    }

    @Test
    fun planeMixFollowsBothStrides() {
        // dst interleaved (pixel stride 4, like a P010 UV plane), other planar (stride 2)
        val dst = ByteBuffer.allocateDirect(2 * 8).order(ByteOrder.LITTLE_ENDIAN)
        val other = ByteBuffer.allocateDirect(2 * 4).order(ByteOrder.LITTLE_ENDIAN)
        for (i in 0 until 8) dst.putShort(2 * i, 100)
        for (i in 0 until 4) other.putShort(2 * i, 300)
        FrameBlend.mixPlane(dst, 8, 4, other, 4, 2, rows = 2, cols = 2, weight = 0.5f)
        val got = (0 until 8).map { dst.getShort(2 * it).toInt() }
        assertEquals(listOf(200, 100, 200, 100, 200, 100, 200, 100), got)
    }

    @Test
    fun dngSidecarMarksRepeats() {
        val frames = views(0, 125_000)
        val info = ClipInfo(
            kind = ClipKind.RAWLIVE, packing = FramePacking.CRAW2, width = 64, height = 32, frames = frames,
            lostFrames = 0, fpsNum = 0, fpsDen = 1, black = 512, white = 16300, emulator = false,
            curveFromClip = false, build = "",
        )
        val t = Timeline.byTime(frames, rate)
        val csv = DngSequenceExporter.framesCsv(info, "C0001", t, rate, Timeline.captureTimes(frames)).lines()
        assertEquals("output_frame,file,output_time_us,source_frame,sequence,repeat,capture_time_us", csv[0])
        val rows = csv.drop(1).filter { it.isNotEmpty() }
        assertEquals(t.sources.size, rows.size)
        assertTrue(rows[0].endsWith(",0,0,0,0"))
        assertEquals(t.filled, rows.count { it.split(',')[5] == "1" })
        assertTrue(rows.last().endsWith(",1,1,0,125000"))
    }
}

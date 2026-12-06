package com.bionz.looklab.rawvideo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.random.Random

/**
 * V66 view times (RL66): the mod's id4-clock stamps rebuilt here exactly as rl_v66.h v66_tq_at makes them
 * (heartbeat notes (time, id4 count) every 50 ms plus scheduling jitter, linear interpolation between the two
 * notes around the view's sequence, the last one possibly "now" at the write), then [CaptureTimes.fromId4Clock]
 * compared with the true capture times.
 */
class ViewClockTest {

    private class Sim(seed: Int) {
        val rnd = Random(seed)
        val id4 = ArrayList<Long>()          // id4 k (sequence k + 1) at id4[k]
        val notes = ArrayList<Pair<Long, Long>>()
        var viewsUntil = 0L

        /** id4 and notes go on 1 s past [untilUs] (Sony keeps running after the last view is written). */
        fun run(untilUs: Long, periodAt: (Long) -> Double) {
            viewsUntil = untilUs
            val untilUs = untilUs + 1_000_000
            var t = 150_000.0
            while (t < untilUs) { id4.add(t.toLong()); t += periodAt(t.toLong()) + (rnd.nextDouble() - 0.5) * 3_000 }
            var n = 0L
            while (n < untilUs) { notes.add(n to countAt(n)); n += 50_000 + rnd.nextLong(6_000) }
        }

        fun countAt(t: Long): Long = id4.count { it <= t }.toLong()

        /** v66_tq_at: 1 found (time), null = view older than the 128 notes kept (6.4 s). */
        fun stamp(seq: Long, nowUs: Long): Long? {
            val kept = notes.filter { it.first <= nowUs }.takeLast(127)
            val all = kept + (nowUs to countAt(nowUs))
            for (k in 0 until all.size - 1) {
                val (ta, sa) = all[k]
                val (tb, sb) = all[k + 1]
                if (sa < seq && sb >= seq) {
                    val ds = sb - sa
                    val dt = maxOf(0L, tb - ta)
                    return ta + if (ds > 0) dt * (seq - sa) / ds else 0
                }
            }
            return null
        }
    }

    private data class Views(val seq: List<Long>, val stamp: List<Long>, val truth: List<Long>, val clock: ViewClock)

    /** Views every [every](t) id4 (1 or 2), written 80..300 ms after capture, none during [pause]. */
    private fun views(sim: Sim, every: (Long) -> Int, pause: LongRange? = null, stallSeq: Set<Long> = emptySet()): Views {
        val seq = ArrayList<Long>(); val stamp = ArrayList<Long>(); val truth = ArrayList<Long>()
        val id4 = HashMap<Long, Boolean>(); val step = HashMap<Long, Int>()
        for ((k, t) in sim.id4.withIndex()) {
            val s = k + 1L
            if (t > sim.viewsUntil) break
            if (s % every(t) != 0L || (pause != null && t in pause)) continue
            if (sim.rnd.nextDouble() < 0.05) continue                     // lost (ring, busy, V65 skipping)
            val written = t + 80_000 + sim.rnd.nextLong(220_000)
            val st = if (s in stallSeq) null else sim.stamp(s, written)
            seq.add(s); truth.add(t)
            stamp.add(st ?: (t + 7_000_000))                                // worker time after a 7 s card stall
            id4[s] = st != null
            step[s] = every(t)
        }
        // ClipInfo times: relative to the first frame's stamp, as raw_video.cpp gives them
        val t0 = stamp[0]
        return Views(seq, stamp.map { it - t0 }, truth.map { it - t0 }, ViewClock(id4, step))
    }

    private fun errors(v: Views, out: LongArray): List<Long> = out.indices.map { out[it] - v.truth[it] }

    @Test
    fun rawStampsAreLateAndTheFitRemovesIt() {
        val sim = Sim(1).apply { run(10_000_000) { 1e6 * 1001 / 24000 } }
        val v = views(sim, { 1 })
        val raw = v.stamp.indices.map { v.stamp[it] - v.truth[it] }
        val rawMean = raw.average()
        assertTrue("raw stamps late by about half an id4: $rawMean", rawMean in 12_000.0..30_000.0)
        val e = errors(v, CaptureTimes.fromId4Clock(v.seq, v.stamp, v.clock))
        assertTrue("mean ${e.average()}", abs(e.average()) < 4_000)
        assertTrue("max ${e.maxOf { abs(it) }}", e.maxOf { abs(it) } < 12_000)
    }

    @Test
    fun layout2TimesAreNotShiftedByHalfAPeriod() {
        val sim = Sim(1).apply { run(10_000_000) { 1e6 * 1001 / 24000 } }
        val v = views(sim, { 1 })
        // V67 stamps already target seq - 0.5: half an id4 period earlier than the layout 1 interpolation
        val half = Math.round(1e6 * 1001 / 24000 / 2)
        val stamp2 = v.stamp.map { it - half }
        val v2 = ViewClock(v.clock.id4, v.clock.step, exact = v.seq.toSet())
        val out2 = CaptureTimes.fromId4Clock(v.seq, stamp2, v2)
        val e = out2.indices.map { out2[it] - v.truth[it] }
        assertTrue("mean ${e.average()}", abs(e.average()) < 4_000)
        assertTrue("max ${e.maxOf { abs(it) }}", e.maxOf { abs(it) } < 12_000)
        // the same stamps read as layout 1 would be early by about half a period
        val wrong = CaptureTimes.fromId4Clock(v.seq, stamp2, v.clock)
        val m = wrong.indices.map { wrong[it] - v.truth[it] }.average()
        assertTrue("layout 1 rule on layout 2 stamps: $m", m < -12_000)
    }

    @Test
    fun readsLayout2FromFiles() {
        val dir = java.nio.file.Files.createTempDirectory("clk").toFile().apply { deleteOnExit() }
        val page = RlfHeaderTest.fixtureFile().readBytes().copyOf(RlfHeader.PAGE)
        val bb = { at: Int, v: Int -> java.nio.ByteBuffer.wrap(page).order(java.nio.ByteOrder.LITTLE_ENDIAN).putInt(at, v) }
        bb(2568, RlfHeader.RL66_MAGIC); bb(2572, 2); bb(2588, 1)       // id4 time, sentinel not laid
        bb(128 + 28, 0)                                                 // stub flags: not END+IDLE
        val crc = java.util.zip.CRC32().apply { update(page, 0, RlfHeader.PAGE - 4) }.value
        bb(RlfHeader.PAGE - 4, crc.toInt())
        val f = java.io.File(dir, "F0000000.RLF")
        f.writeBytes(page + ByteArray(0)); f.deleteOnExit()
        val seq = RlfHeader.parse(page).frames[0].seq
        val c = ViewClock.read(dir)!!
        assertEquals(true, c.id4[seq])
        assertTrue(seq in c.exact)
        assertTrue(seq in c.unproven)
    }

    @Test
    fun stepChangeUnderS1() {
        // S1 2.5 .. 5 s: id4 at 47.95 Hz, one view every 2 id4
        val s1 = 2_500_000L..5_000_000L
        val sim = Sim(2).apply { run(8_000_000) { if (it in s1) 1e6 * 1001 / 48000 else 1e6 * 1001 / 24000 } }
        val v = views(sim, { if (it in s1) 2 else 1 })
        val e = errors(v, CaptureTimes.fromId4Clock(v.seq, v.stamp, v.clock))
        assertTrue("max ${e.maxOf { abs(it) }}", e.maxOf { abs(it) } < 15_000)
    }

    @Test
    fun pauseGap() {
        val sim = Sim(3).apply { run(10_000_000) { 1e6 * 1001 / 24000 } }
        val v = views(sim, { 1 }, pause = 3_500_000L..6_700_000L)
        val out = CaptureTimes.fromId4Clock(v.seq, v.stamp, v.clock)
        val e = errors(v, out)
        assertTrue("max ${e.maxOf { abs(it) }}", e.maxOf { abs(it) } < 12_000)
        // the output holds the last view before the pause for about 3.2 s
        val tl = Timeline.byTime(v.seq.indices.map { FrameEntry(v.stamp[it], v.seq[it], 0, true) }, FrameRate.FILM, v.clock)
        val longest = tl.sources.groupBy { it }.maxOf { it.value.size }
        assertTrue("held $longest frames", longest in 74..80)
    }

    @Test
    fun viewsOlderThanTheNotesArePlacedBySequence() {
        val sim = Sim(4).apply { run(12_000_000) { 1e6 * 1001 / 24000 } }
        val stall = (70L..74L).toSet()
        val v = views(sim, { 1 }, stallSeq = stall)
        val out = CaptureTimes.fromId4Clock(v.seq, v.stamp, v.clock)
        for (i in v.seq.indices) if (v.seq[i] in stall) {
            assertTrue("seq ${v.seq[i]}: ${out[i] - v.truth[i]}", abs(out[i] - v.truth[i]) < 15_000)
            assertTrue(out[i] <= v.stamp[i])
        }
        for (i in 1 until out.size) assertTrue(out[i] > out[i - 1])
        // the old estimate puts them 7 s late
        val old = CaptureTimes.estimate(v.seq, v.stamp)
        val k = v.seq.indexOf(72L)
        assertTrue(old[k] - v.truth[k] > 1_000_000)
    }

    @Test
    fun negativeRelativeTimesStillGoByTime() {
        // first view by sequence dated by the worker (late): later views come out before it on ClipInfo's axis
        val clock = ViewClock(mapOf(1L to false, 2L to true, 3L to true, 4L to true), emptyMap())
        val frames = listOf(
            FrameEntry(0, 1, 0, true), FrameEntry(-400_000, 2, 0, true),
            FrameEntry(-358_000, 3, 0, true), FrameEntry(-316_000, 4, 0, true),
        )
        val info = ClipInfo(ClipKind.RAWLIVE, FramePacking.CRAW2, 2016, 1134, frames, 0, 24000, 1001, 512, 16383, false, false, "t")
        val tl = Timeline.forClip(info, FrameRate.FILM, clock)
        assertEquals(listOf(0, 1, 2, 3), tl.sources.distinct())
        assertEquals(Timeline.plan(frames, fillLost = true), Timeline.forClip(info, FrameRate.FILM))
    }
}

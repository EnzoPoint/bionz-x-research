package com.bionz.looklab.rawvideo

import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * How an export fills the output cadence between real RawLive views (the sensor gives fewer views than 24 a
 * second, and they come unevenly).
 *
 * [REPEAT] (default): each output frame shows the newest real view, held as long as needed. Every picture is
 * a real view. [BLEND]: the held frames cross-fade from the held view to the next real one: smoother motion,
 * but those frames are made up, not real images (listed as such). [VFR]: real views only, each at its own
 * capture time, in an MP4 with a variable frame rate; nothing repeated, nothing made up.
 */
enum class FrameFill(val code: String) {
    REPEAT("repeat"), BLEND("blend"), VFR("vfr");

    companion object {
        fun of(code: String?): FrameFill = entries.firstOrNull { it.code == code } ?: REPEAT
    }
}

/**
 * One encoded picture: source frame [a] (clip frame index), or when [weight] > 0 a cross-fade
 * (1 - weight) x a + weight x [b]. [ptsUs]: its presentation time from the export's start.
 */
data class OutputFrame(val a: Int, val ptsUs: Long, val b: Int = -1, val weight: Float = 0f) {
    val blended: Boolean get() = weight > 0f && b >= 0
}

/**
 * What an export writes: [frames] in order, and the sound cut in [audioFrames] chunks of one output frame on the
 * constant grid of the timeline (TimelineAudio.samplesFor). The sound is the same in every mode, and the video
 * times are on the same axis, so lip sync does not depend on the fill.
 */
data class FillPlan(val fill: FrameFill, val frames: List<OutputFrame>, val audioFrames: Int) {
    val blendedFrames: Int get() = frames.count { it.blended }

    companion object {
        /** A blend gap longer than this is a pause or a stall, not motion: the picture is held, not faded. */
        const val MAX_BLEND_GAP_US = 500_000L
        /** VFR: views closer than this (a timing fix-up, not a real interval) keep the first one only. */
        const val MIN_VFR_GAP_US = 5_000L

        /**
         * The plan for [timeline] (Timeline.forClip). [viewTimesUs]: capture time of each clip frame on the
         * timeline's axis (Timeline.viewTimes); without them (clips with no times) BLEND and VFR fall back to
         * REPEAT, since nothing says when a view was taken. [whole]: clip frames written whole (ClipInfo); VFR
         * then also keeps the whole views the 24p grid left out, else only the views the timeline shows.
         */
        fun of(
            timeline: Timeline, rate: FrameRate, viewTimesUs: LongArray?, fill: FrameFill, whole: BooleanArray? = null,
        ): FillPlan {
            val n = timeline.sources.size
            val repeat = FillPlan(FrameFill.REPEAT, List(n) { OutputFrame(timeline.sources[it], rate.ptsUs(it)) }, n)
            if (fill == FrameFill.REPEAT || viewTimesUs == null || n == 0) return repeat
            return when (fill) {
                FrameFill.BLEND -> blend(timeline, rate, viewTimesUs)
                FrameFill.VFR -> vfr(timeline, viewTimesUs, whole)
                FrameFill.REPEAT -> repeat
            }
        }

        private fun blend(timeline: Timeline, rate: FrameRate, times: LongArray): FillPlan {
            val src = timeline.sources
            // the real views the timeline can show, in time order: the next one after a held view
            val shown = src.toSortedSet().toList()
            val wholeAfter = HashMap<Int, Int>()
            for (k in 0 until shown.size - 1) wholeAfter[shown[k]] = shown[k + 1]
            val dur = rate.frameDurationUs
            val frames = src.mapIndexed { n, a ->
                val pts = rate.ptsUs(n)
                val held = n > 0 && src[n - 1] == a
                val b = wholeAfter[a]
                if (!held || b == null) return@mapIndexed OutputFrame(a, pts)
                val gap = times[b] - times[a]
                if (gap <= 0 || gap > MAX_BLEND_GAP_US) return@mapIndexed OutputFrame(a, pts)
                val t = timeline.startUs + n * dur
                val w = ((t - times[a]) / gap).coerceIn(0.0, 1.0).toFloat()
                if (w <= 0f || w >= 1f) OutputFrame(a, pts) else OutputFrame(a, pts, b, w)
            }
            return FillPlan(FrameFill.BLEND, frames, src.size)
        }

        private fun vfr(timeline: Timeline, times: LongArray, whole: BooleanArray?): FillPlan {
            val src = timeline.sources
            val shown = src.toHashSet()
            // every whole view from the first to the last shown, the ones the 24p grid left out included
            // (the timeline starts at the first whole view, which the grid may have left out too)
            val from = whole?.indexOfFirst { it }?.takeIf { it in 0..src.first() } ?: src.first()
            val views = (from..src.last()).filter { it in shown || whole?.getOrNull(it) == true }
            val frames = ArrayList<OutputFrame>(views.size)
            for (v in views) {
                val pts = times[v] - timeline.startUs
                if (frames.isNotEmpty() && pts - frames.last().ptsUs < MIN_VFR_GAP_US) continue
                frames.add(OutputFrame(v, maxOf(0L, pts)))
            }
            return FillPlan(FrameFill.VFR, frames, src.size)
        }
    }
}

/**
 * How honest a clip's 24p timeline is: [realFrames] of [outputFrames] show a view for the first time (the others
 * repeat it), and the longest run of one view lasts [longestHoldFrames] output frames.
 */
data class FillStats(val outputFrames: Int, val realFrames: Int, val longestHoldFrames: Int, val frameDurationUs: Double) {
    /** Real views in percent of the output frames, rounded down (never shows 100 when one frame repeats). */
    val realPercent: Int get() = if (outputFrames == 0) 0 else (100L * realFrames / outputFrames).toInt()

    /** The longest time the picture stands still, in seconds (one output frame when nothing repeats). */
    val longestHoldSeconds: Double get() = longestHoldFrames * frameDurationUs / 1e6

    fun toMap(): Map<String, Any?> = mapOf(
        "outputFrames" to outputFrames, "realFrames" to realFrames, "realPercent" to realPercent,
        "longestHoldMs" to Math.round(longestHoldSeconds * 1000),
    )

    companion object {
        fun of(timeline: Timeline, rate: FrameRate): FillStats {
            val s = timeline.sources
            var real = 0
            var run = 0
            var longest = 0
            for (n in s.indices) {
                if (n == 0 || s[n] != s[n - 1]) {
                    real++
                    run = 1
                } else {
                    run++
                }
                longest = maxOf(longest, run)
            }
            return FillStats(s.size, real, longest, rate.frameDurationUs)
        }

        /**
         * The same from the RLF headers alone, before the native engine opens the clip (Gallery list): views by
         * sequence, times relative to the first, whole when the table says written in full, as raw_video.cpp
         * reads them. Null when no header is readable.
         */
        fun ofHeaders(clipDir: File, files: List<File>): FillStats? {
            val bySeq = java.util.TreeMap<Long, FrameEntry>()
            for (f in files) {
                val h = try { RlfHeader.read(f) } catch (_: Exception) { continue }
                val len = f.length()
                for (fr in h.frames) {
                    bySeq[fr.seq] = FrameEntry(fr.timeUs, fr.seq, fr.lostBefore, h.isComplete(fr, len))
                }
            }
            if (bySeq.isEmpty()) return null
            val t0 = bySeq.firstEntry().value.timeUs
            val frames = bySeq.values.map { if (t0 >= 0) it.copy(timeUs = it.timeUs - t0) else it }
            val info = ClipInfo(
                kind = ClipKind.RAWLIVE, packing = FramePacking.CRAW2, width = 0, height = 0, frames = frames,
                lostFrames = 0, fpsNum = 0, fpsDen = 1, black = 0, white = 0, emulator = false,
                curveFromClip = false, build = "",
            )
            val clock = runCatching { ViewClock.read(clipDir) }.getOrNull()
            val timeline = Timeline.forClip(info, FrameRate.FILM, clock)
            if (timeline.sources.isEmpty()) return null
            return of(timeline, FrameRate.FILM)
        }
    }
}

/**
 * Cross-fade of two developed pictures of 16-bit samples, in place in [dst]: dst = (1 - w) dst + w [other].
 * Mixed in the encoded (gamma) values, as an editor's dissolve does.
 */
object FrameBlend {
    /** [count] little-endian or native 16-bit values from position 0 of both buffers. */
    fun mix16(dst: ByteBuffer, other: ByteBuffer, count: Int, weight: Float) {
        val w = (weight.coerceIn(0f, 1f) * 65536).toInt()
        val d = dst.duplicate().order(dst.order())
        val o = other.duplicate().order(other.order())
        for (i in 0 until count) {
            val at = 2 * i
            d.putShort(at, mixSample(d.getShort(at).toInt() and 0xFFFF, o.getShort(at).toInt() and 0xFFFF, w).toShort())
        }
    }

    /** One 16-bit sample, [w16] the weight of [b] in 1/65536. */
    fun mixSample(a: Int, b: Int, w16: Int): Int = (a * (65536L - w16) + b.toLong() * w16 + 32768 shr 16).toInt()

    /**
     * Same over one plane with strides (P010 encoder images): [rows] rows of [cols] samples, each buffer read at
     * row x rowStride + col x pixelStride.
     */
    fun mixPlane(
        dst: ByteBuffer, dRow: Int, dPix: Int, other: ByteBuffer, oRow: Int, oPix: Int, rows: Int, cols: Int, weight: Float,
    ) {
        val w = (weight.coerceIn(0f, 1f) * 65536).toInt()
        val d = dst.duplicate().order(ByteOrder.LITTLE_ENDIAN)
        val o = other.duplicate().order(ByteOrder.LITTLE_ENDIAN)
        for (y in 0 until rows) {
            for (x in 0 until cols) {
                val da = y * dRow + x * dPix
                val oa = y * oRow + x * oPix
                d.putShort(da, mixSample(d.getShort(da).toInt() and 0xFFFF, o.getShort(oa).toInt() and 0xFFFF, w).toShort())
            }
        }
    }
}

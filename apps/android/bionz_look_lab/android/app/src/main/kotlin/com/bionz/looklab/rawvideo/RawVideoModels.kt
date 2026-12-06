package com.bionz.looklab.rawvideo

/** Where the clip came from: one RAW1 shot, a RAWLOOP burst, or a RawLive clip. */
enum class ClipKind { RAW1, RAWLOOP, RAWLIVE }

/** How each frame is stored: cRAW2 (11-bit codes) or 16-bit words. */
enum class FramePacking { RAW16, CRAW2 }

data class FrameEntry(
    /** Capture time from the first frame, microseconds; -1 when the clip does not say. */
    val timeUs: Long,
    /** Sensor frame number (RawLive) or frame index. */
    val sequence: Long,
    /** Frames the camera reported lost just before this one. */
    val lostBefore: Int,
    /** The whole frame is on the card and the camera reported it written. */
    val complete: Boolean
)

data class ClipInfo(
    val kind: ClipKind,
    val packing: FramePacking,
    val width: Int,
    val height: Int,
    val frames: List<FrameEntry>,
    val lostFrames: Int,
    /** Cadence the clip declares; 0 when it does not (RAW1, RAWLOOP). */
    val fpsNum: Int,
    val fpsDen: Int,
    val black: Int,
    val white: Int,
    val emulator: Boolean,
    val curveFromClip: Boolean,
    val build: String
) {
    val completeFrames: Int get() = frames.count { it.complete }

    companion object {
        /** Builds the info from nativeInfo / nativeFrames arrays (see raw_video_jni.cpp). */
        fun fromNative(info: IntArray, frames: LongArray, build: String): ClipInfo? {
            if (info.size < 13 || frames.size % 4 != 0) return null
            val kind = ClipKind.entries.getOrNull(info[0]) ?: return null
            val packing = when (info[1]) {
                0 -> FramePacking.RAW16
                2 -> FramePacking.CRAW2
                else -> return null
            }
            val list = (0 until frames.size / 4).map { i ->
                FrameEntry(
                    timeUs = frames[4 * i],
                    sequence = frames[4 * i + 1],
                    lostBefore = frames[4 * i + 2].toInt(),
                    complete = frames[4 * i + 3] != 0L
                )
            }
            return ClipInfo(
                kind = kind, packing = packing, width = info[2], height = info[3], frames = list,
                lostFrames = info[6], fpsNum = info[7], fpsDen = maxOf(1, info[8]), black = info[9],
                white = info[10], emulator = info[11] != 0, curveFromClip = info[12] != 0, build = build
            )
        }
    }
}

/** Output curve; HLG stays on Rec.709 primaries (as Sony's HLG with the 709 colour mode). */
enum class ToneCurve(val code: Int) { LINEAR(0), REC709(1), LOG(2), HLG(3) }

enum class DemosaicMethod(val code: Int) { BILINEAR(0), MALVAR(1) }

/**
 * Development settings. White balance is in camera RGB multipliers (green 1);
 * the default is the A6400 daylight balance, since the clip headers carry none yet.
 */
data class RawDevelopSettings(
    val wbRed: Float = DAYLIGHT_RED,
    val wbGreen: Float = 1f,
    val wbBlue: Float = DAYLIGHT_BLUE,
    val exposureEv: Float = 0f,
    /** 0 = D65 colour matrix, 1 = standard illuminant A matrix (tungsten). */
    val illuminantAMix: Float = 0f,
    val curve: ToneCurve = ToneCurve.REC709,
    val demosaic: DemosaicMethod = DemosaicMethod.MALVAR,
    val correctDarkFrame: Boolean = true,
    val correctHotPixels: Boolean = true,
    val correctVignetting: Boolean = true,
    /** User curve on the encoded 0..1 values, after [curve]: (x, y) points, at most 64. */
    val userCurve: List<Pair<Float, Float>> = emptyList(),
    /** Lens corrections, used only when the clip has lens parameters ([RawClip.setLens]). */
    val lensVignetting: Boolean = true,
    val lensDistortion: Boolean = true,
    val lensChromaticAberration: Boolean = true,
    /** Share of the lens vignetting removed, 0..1. */
    val lensVignettingAmount: Float = 1f
) {
    /**
     * Float layout read by read_params() in raw_video_jni.cpp: 10 values, the
     * user curve (count, then pairs), then the 3 lens switches and the amount.
     */
    fun toNative(): FloatArray {
        val pts = userCurve.take(MAX_CURVE_POINTS)
        val out = FloatArray(11 + 2 * pts.size + 4)
        floatArrayOf(
            wbRed, wbGreen, wbBlue, exposureEv, illuminantAMix.coerceIn(0f, 1f),
            curve.code.toFloat(), demosaic.code.toFloat(),
            if (correctDarkFrame) 1f else 0f, if (correctHotPixels) 1f else 0f, if (correctVignetting) 1f else 0f
        ).copyInto(out)
        out[10] = pts.size.toFloat()
        pts.forEachIndexed { k, (x, y) ->
            out[11 + 2 * k] = x
            out[12 + 2 * k] = y
        }
        val lensAt = 11 + 2 * pts.size
        out[lensAt] = if (lensVignetting) 1f else 0f
        out[lensAt + 1] = if (lensDistortion) 1f else 0f
        out[lensAt + 2] = if (lensChromaticAberration) 1f else 0f
        out[lensAt + 3] = lensVignettingAmount.coerceIn(0f, 1f)
        return out
    }

    /** DNG AsShotNeutral: the inverse of the multipliers. */
    fun asShotNeutral(): FloatArray = floatArrayOf(wbGreen / wbRed, 1f, wbGreen / wbBlue)

    companion object {
        const val DAYLIGHT_RED = 2.4609f // 2520 / 1024, A6400 daylight WB_RGGBLevels
        const val DAYLIGHT_BLUE = 1.5078f // 1544 / 1024
        const val MAX_CURVE_POINTS = 64
    }
}

/**
 * Output cadence: 24000/1001 for RawLive (its header fps words are the view rate measured over the last 2 s,
 * different in each file, or a placeholder in the first ones: not an output cadence), the clip's own for the
 * others when it has one, else 24000/1001.
 */
data class FrameRate(val num: Int, val den: Int) {
    val frameDurationUs: Double get() = 1_000_000.0 * den / num

    fun ptsUs(outputFrame: Int): Long = Math.round(outputFrame * frameDurationUs)

    companion object {
        val FILM = FrameRate(24000, 1001)

        fun of(info: ClipInfo): FrameRate =
            if (info.kind != ClipKind.RAWLIVE && info.fpsNum > 0 && info.fpsDen > 0) FrameRate(info.fpsNum, info.fpsDen)
            else FILM
    }
}

/**
 * Which clip frame goes to each output frame. [filled]: output frames that repeat the previous clip frame;
 * [dropped]: clip frames left out. [startUs]: time of output frame 0 on the clip's time axis (FrameEntry.timeUs).
 */
data class Timeline(val sources: List<Int>, val filled: Int, val dropped: Int, val startUs: Long = 0) {
    companion object {
        /**
         * The timeline the app uses: by capture time for a RawLive clip ([byTime]), else by frame count
         * ([plan], lost frames filled with the previous one).
         */
        fun forClip(info: ClipInfo, rate: FrameRate, clock: ViewClock? = null): Timeline =
            if (goesByTime(info, clock)) byTime(info.frames, rate, clock)
            else plan(info.frames, fillLost = true)

        private fun goesByTime(info: ClipInfo, clock: ViewClock?): Boolean =
            info.kind == ClipKind.RAWLIVE && info.frames.isNotEmpty() &&
                (info.frames.all { it.timeUs >= 0 } || clock?.hasId4 == true)

        /**
         * Output frame n shows the newest whole frame captured by start + (n + 1/2) frame durations, start being
         * the first whole frame's capture time ([CaptureTimes]): the picture holds through losses, pauses and
         * slower stretches, and views closer than one output frame are left out (counted in [dropped]). The
         * output ends on the last whole frame. [frames] in sequence order, as ClipInfo gives them. [clock]: the V66
         * per-view time source (RL66), used when the clip has it.
         */
        fun byTime(frames: List<FrameEntry>, rate: FrameRate, clock: ViewClock? = null): Timeline {
            val times = captureTimes(frames, clock)
            val whole = frames.indices.filter { frames[it].complete }
            if (whole.isEmpty()) return Timeline(emptyList(), 0, 0)
            val start = times[whole.first()]
            val dur = rate.frameDurationUs
            val count = ((times[whole.last()] - start) / dur + 0.5).toLong().toInt() + 1
            val out = ArrayList<Int>(count)
            val used = HashSet<Int>()
            var k = 0
            var filled = 0
            for (n in 0 until count) {
                val limit = start + (n + 0.5) * dur
                while (k + 1 < whole.size && times[whole[k + 1]] <= limit) k++
                val src = whole[k]
                if (out.isNotEmpty() && out.last() == src) filled++
                out.add(src)
                used.add(src)
            }
            return Timeline(out, filled, whole.size - used.size, start)
        }

        /** Capture time of each frame, the axis [byTime] works on (and [Timeline.startUs] is on). */
        fun captureTimes(frames: List<FrameEntry>, clock: ViewClock? = null): LongArray {
            val seqs = frames.map { it.sequence }
            return if (clock?.hasId4 == true) CaptureTimes.fromId4Clock(seqs, frames.map { it.timeUs }, clock)
            else CaptureTimes.estimate(seqs, frames.map { it.timeUs })
        }

        /**
         * The view times [forClip] used, for the frame fill (FillPlan): null when it planned by frame count
         * (not RawLive, or no capture times), since then nothing says when a view was taken.
         */
        fun viewTimesFor(info: ClipInfo, clock: ViewClock? = null): LongArray? =
            if (goesByTime(info, clock)) captureTimes(info.frames, clock) else null

        fun plan(frames: List<FrameEntry>, fillLost: Boolean): Timeline {
            val out = ArrayList<Int>(frames.size)
            var filled = 0
            var dropped = 0
            var last = -1
            // Frames missing after the last whole one are the end of the clip, not losses.
            val end = frames.indexOfLast { it.complete }
            for (i in 0..end) {
                val f = frames[i]
                val missing = f.lostBefore + if (f.complete) 0 else 1
                if (fillLost && last >= 0) {
                    repeat(missing) { out.add(last) }
                    filled += missing
                } else {
                    dropped += missing
                }
                if (f.complete) {
                    out.add(i)
                    last = i
                }
            }
            return Timeline(out, filled, dropped)
        }
    }
}

/**
 * Capture time of each RawLive view, from the RLF tables. The mod stamps a view when its Linux worker collects
 * it for a file, so the 1 to 6 views of one file mostly share one time, the newest view's (it was collected
 * right after it came); older views of the lot are older by their distance in sensor frame numbers. Their pace is
 * the lot's own (sequence advance over time since the previous lot), since the sensor rate the numbers follow
 * changes during a clip (about 24, then 48 per second on the A6400), kept between 15 and 90 ms per number so a
 * pause or a burst does not spread a lot's views over it. Views stamped one by one keep their own time. The
 * result never goes backwards.
 */
object CaptureTimes {
    /** Stamps closer than this belong to one lot (the worker stamps a lot in a few microseconds). */
    const val SAME_LOT_US = 2_000L
    const val MIN_STEP_US = 15_000.0
    const val MAX_STEP_US = 90_000.0
    private const val DEFAULT_STEP_US = 1_000_000.0 * 1001 / 24000

    /** [sequence] and [timeUs] in sequence order, same size; a time below 0 (unknown) leaves the list as is. */
    fun estimate(sequence: List<Long>, timeUs: List<Long>): LongArray {
        require(sequence.size == timeUs.size) { "one time per frame" }
        val n = timeUs.size
        val out = LongArray(n) { timeUs[it] }
        if (n == 0 || timeUs.any { it < 0 }) return out
        // lots: runs of nearly equal stamps; anchor = newest view (last sequence) at the lot's latest stamp
        val lots = ArrayList<IntRange>()
        var a = 0
        for (i in 1..n) {
            if (i == n || kotlin.math.abs(timeUs[i] - timeUs[i - 1]) > SAME_LOT_US) {
                lots.add(a until i)
                a = i
            }
        }
        fun anchorT(r: IntRange) = r.maxOf { timeUs[it] }
        fun anchorS(r: IntRange) = sequence[r.last]
        fun step(from: IntRange, to: IntRange): Double {
            val ds = anchorS(to) - anchorS(from)
            if (ds <= 0) return DEFAULT_STEP_US
            return ((anchorT(to) - anchorT(from)).toDouble() / ds).coerceIn(MIN_STEP_US, MAX_STEP_US)
        }
        for ((j, r) in lots.withIndex()) {
            if (r.first == r.last) continue
            val p = when {
                j > 0 -> step(lots[j - 1], r)
                lots.size > 1 -> step(r, lots[1])
                else -> DEFAULT_STEP_US
            }
            val t = anchorT(r)
            val s = anchorS(r)
            for (i in r) out[i] = t - Math.round((s - sequence[i]) * p)
        }
        for (i in 1 until n) if (out[i] <= out[i - 1]) out[i] = out[i - 1] + 1
        return out
    }

    /** Neighbours (in sequence numbers, each side) of the local line fitted through id4-clock times. */
    const val FIT_HALF_SEQ = 24L
    /** A pause, a card stall or a cadence change: id4-clock views further apart than this are not fitted together. */
    const val SEGMENT_GAP_US = 300_000L
    const val MIN_ID4_US = 10_000.0
    const val MAX_ID4_US = 100_000.0

    /**
     * V66 clips (RL66 block): [timeUs] of an id4-clock view is the time the id4 counter reached its sequence,
     * interpolated by the mod between heartbeat notes 50 ms apart. The counter is a step function, so that linear
     * interpolation lands half an id4 period late on average (about 21 ms at 24 Hz, spread +-11 ms: measured on
     * the synthetic V66 clips of AUDIT-APP-V66). The id4 interrupt itself is regular, so each id4-clock time is
     * replaced by a local straight line in sequence numbers (least squares over +-[FIT_HALF_SEQ] numbers, never
     * across a pause, a stall over [SEGMENT_GAP_US] or a capture step change), minus half the fitted id4 period for RL66 layout 1 (layout 2, V67, already targets seq - 0.5: [ViewClock.exact] views keep the fit).
     * Views the mod could not date on the id4 clock (older than its 6.4 s of notes: their time is the worker's,
     * seconds late after a card stall) are placed by sequence number from the nearest dated view, never after
     * their own stamp. The result never goes backwards.
     */
    fun fromId4Clock(sequence: List<Long>, timeUs: List<Long>, clock: ViewClock): LongArray {
        require(sequence.size == timeUs.size) { "one time per frame" }
        val n = sequence.size
        val id4 = BooleanArray(n) { clock.id4[sequence[it]] == true }
        val step = IntArray(n) { clock.step[sequence[it]] ?: 0 }
        val out = LongArray(n) { timeUs[it] }
        val pace = DoubleArray(n) { DEFAULT_STEP_US }
        val dated = (0 until n).filter { id4[it] }
        if (dated.isEmpty()) return estimate(sequence, timeUs)
        // segments of id4-clock views fitted together
        val segments = ArrayList<List<Int>>()
        var cur = ArrayList<Int>()
        for (i in dated) {
            val p = cur.lastOrNull()
            val cut = p != null && (timeUs[i] - timeUs[p] > SEGMENT_GAP_US ||
                (step[i] > 0 && step[p] > 0 && step[i] != step[p]))
            if (cut) { segments.add(cur); cur = ArrayList() }
            cur.add(i)
        }
        segments.add(cur)
        for (seg in segments) {
            val segPace = if (seg.size >= 2) {
                val ds = sequence[seg.last()] - sequence[seg.first()]
                if (ds > 0) ((timeUs[seg.last()] - timeUs[seg.first()]).toDouble() / ds).coerceIn(MIN_ID4_US, MAX_ID4_US)
                else DEFAULT_STEP_US
            } else DEFAULT_STEP_US
            var lo = 0
            var hi = 0
            for (i in seg) {
                while (sequence[i] - sequence[seg[lo]] > FIT_HALF_SEQ) lo++
                while (hi + 1 < seg.size && sequence[seg[hi + 1]] - sequence[i] <= FIT_HALF_SEQ) hi++
                var fitted = timeUs[i].toDouble()
                var b = segPace
                if (hi - lo + 1 >= 4) {
                    // least squares t = a + b (seq - seq_i): a is the fitted time of view i
                    var sx = 0.0; var sy = 0.0; var sxx = 0.0; var sxy = 0.0
                    val m = (hi - lo + 1).toDouble()
                    for (j in lo..hi) {
                        val x = (sequence[seg[j]] - sequence[i]).toDouble()
                        val y = (timeUs[seg[j]] - timeUs[i]).toDouble()
                        sx += x; sy += y; sxx += x * x; sxy += x * y
                    }
                    val den = m * sxx - sx * sx
                    if (den > 0) {
                        b = ((m * sxy - sx * sy) / den).coerceIn(MIN_ID4_US, MAX_ID4_US)
                        fitted = timeUs[i] + (sy - b * sx) / m
                    }
                }
                pace[i] = b
                // layout 1 stamps are half an id4 period late; layout 2 already targets seq - 0.5
                out[i] = Math.round(if (sequence[i] in clock.exact) fitted else fitted - b / 2)
            }
        }
        // views without an id4 time: by sequence number from the nearest dated view
        for (i in 0 until n) {
            if (id4[i]) continue
            val p = dated.lastOrNull { it < i }
            val q = dated.firstOrNull { it > i }
            val fromP = p?.let { out[it] + Math.round((sequence[i] - sequence[it]) * pace[it]) }
            val fromQ = q?.let { out[it] - Math.round((sequence[it] - sequence[i]) * pace[it]) }
            var t = when {
                fromP != null && (fromQ == null || sequence[i] - sequence[p] <= sequence[q] - sequence[i]) -> fromP
                else -> fromQ!!
            }
            t = minOf(t, timeUs[i])                     // collected by the worker at its stamp, so taken before
            if (q != null) t = minOf(t, out[q] - 1)
            out[i] = t
        }
        for (i in 1 until n) if (out[i] <= out[i - 1]) out[i] = out[i - 1] + 1
        return out
    }
}

/**
 * Per-view time source of a V66 RawLive clip, by sensor sequence, from the RLF headers: [id4] true when the
 * view's timeUs is on the id4 clock (RL66), [step] the capture step of the file it is in (RL64: 1, 2; 0 written
 * while paused). Null from [read] when no file has the RL66 block (clips before V66 keep [CaptureTimes.estimate]).
 */
data class ViewClock(
    val id4: Map<Long, Boolean>,
    val step: Map<Long, Int>,
    /** Sequences whose id4 time comes from an RL66 layout 2 header: no half-period correction. Others are layout 1. */
    val exact: Set<Long> = emptySet(),
    /** Sequences of layout 2 views with no sentinel proof and no stub END+IDLE: not proven whole. */
    val unproven: Set<Long> = emptySet(),
) {
    val hasId4: Boolean get() = id4.values.any { it }

    companion object {
        fun read(clipDir: java.io.File): ViewClock? {
            val files = clipDir.listFiles()?.filter { it.name.uppercase().endsWith(".RLF") }.orEmpty()
            val id4 = HashMap<Long, Boolean>()
            val step = HashMap<Long, Int>()
            val exact = HashSet<Long>()
            val unproven = HashSet<Long>()
            for (f in files) {
                val h = try { RlfHeader.read(f) } catch (_: Exception) { continue }
                val src = h.id4Clock ?: continue
                h.frames.forEachIndexed { i, fr ->
                    id4[fr.seq] = src[i]
                    if (h.rl66Version == 2) exact.add(fr.seq)
                    if (h.unprovenView(i)) unproven.add(fr.seq)
                    h.captureStep?.let { step[fr.seq] = it }
                }
            }
            return if (id4.isEmpty()) null else ViewClock(id4, step, exact, unproven)
        }
    }
}

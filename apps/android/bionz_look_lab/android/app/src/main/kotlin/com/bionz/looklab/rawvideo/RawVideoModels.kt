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

/** Output cadence: the clip's own when it has one, else 24000/1001. */
data class FrameRate(val num: Int, val den: Int) {
    val frameDurationUs: Double get() = 1_000_000.0 * den / num

    fun ptsUs(outputFrame: Int): Long = Math.round(outputFrame * frameDurationUs)

    companion object {
        val FILM = FrameRate(24000, 1001)

        fun of(info: ClipInfo): FrameRate =
            if (info.fpsNum > 0 && info.fpsDen > 0) FrameRate(info.fpsNum, info.fpsDen) else FILM
    }
}

/**
 * Which clip frame goes to each output frame. A frame the camera lost is
 * filled with the previous one (counted in [filled]) when [fillLost] is set,
 * so the output keeps the real timing; frames missing on the card count too.
 */
data class Timeline(val sources: List<Int>, val filled: Int, val dropped: Int) {
    companion object {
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

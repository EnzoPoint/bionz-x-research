package com.bionz.looklab.rawvideo

/** Export formats: HEVC Main10 MP4, ProRes .mov (FFmpeg prores_ks, video/ProResWriter), CinemaDNG. */
enum class ExportFormat { HEVC_MAIN10, PRORES, DNG_SEQUENCE }

/** Whether this phone writes a real 10-bit HEVC (from [TenBitProbe]). */
sealed class TenBitSupport {
    data class Yes(val codecName: String, val levelsSeen: Int) : TenBitSupport()
    data class No(val reason: String) : TenBitSupport()
}

data class ExportChoice(val format: ExportFormat, val fellBack: Boolean, val reason: String? = null)

object RawVideoExport {
    /** Default bit rate of the 10-bit video: about 70 Mbit/s at 1080p. */
    const val HEVC_BIT_RATE = 70_000_000

    /**
     * A 10-bit HEVC only from a phone that proved it; ProRes only when this build
     * carries its library (software encode, no phone test needed); otherwise
     * the DNG sequence, said plainly.
     */
    fun choose(requested: ExportFormat, support: TenBitSupport?, proResAvailable: Boolean = false): ExportChoice = when {
        requested == ExportFormat.DNG_SEQUENCE -> ExportChoice(ExportFormat.DNG_SEQUENCE, fellBack = false)
        requested == ExportFormat.PRORES && proResAvailable -> ExportChoice(ExportFormat.PRORES, fellBack = false)
        requested == ExportFormat.PRORES ->
            ExportChoice(ExportFormat.DNG_SEQUENCE, fellBack = true, reason = "ProRes is not available in this build")
        support is TenBitSupport.Yes -> ExportChoice(ExportFormat.HEVC_MAIN10, fellBack = false)
        support is TenBitSupport.No -> ExportChoice(ExportFormat.DNG_SEQUENCE, fellBack = true, reason = support.reason)
        else -> ExportChoice(ExportFormat.DNG_SEQUENCE, fellBack = true, reason = "10-bit test not run on this phone")
    }

    /** Video size: native when it fits, else scaled to [maxWidth] keeping the shape; both even. */
    fun outputSize(width: Int, height: Int, maxWidth: Int = 1920): Pair<Int, Int> {
        if (width <= maxWidth) return Pair(width and 1.inv(), height and 1.inv())
        val h = Math.round(height.toDouble() * maxWidth / width).toInt()
        return Pair(maxWidth and 1.inv(), h and 1.inv())
    }

    /** Bytes the export will take, to compare with the free space before starting. */
    fun estimateBytes(format: ExportFormat, info: ClipInfo, outputFrames: Int, rate: FrameRate,
                      bitRate: Int = HEVC_BIT_RATE): Long = when (format) {
        ExportFormat.HEVC_MAIN10 -> {
            val seconds = outputFrames * rate.frameDurationUs / 1_000_000.0
            Math.round(seconds * bitRate / 8.0) + 64 * 1024
        }
        ExportFormat.PRORES -> {
            // ProRes 422 HQ: about 220 Mbit/s at 1080p 23.976 (Apple's figure), scaled by area and rate.
            val (w, h) = outputSize(info.width, info.height)
            val seconds = outputFrames * rate.frameDurationUs / 1_000_000.0
            val mbps = 220.0 * (w.toDouble() * h / (1920.0 * 1080.0)) * (rate.num.toDouble() / rate.den / 23.976)
            Math.round(seconds * mbps * 1_000_000 / 8.0) + 64 * 1024
        }
        ExportFormat.DNG_SEQUENCE -> {
            // 12-bit uncompressed samples, plus the tags and the linearization table.
            val perFrame = info.width.toLong() * info.height * 3 / 2 + 16 * 1024
            perFrame * outputFrames + 4 * 1024
        }
    }

    /** CinemaDNG sequence names: one folder per clip, frames numbered from 0. */
    fun dngFrameName(clipName: String, outputFrame: Int): String =
        "%s_%06d.dng".format(java.util.Locale.ROOT, clipName, outputFrame)

    /** True 10-bit only if the stream says 10/10 and a decoded ramp kept more than 256 luma levels. */
    fun isTrueTenBit(sps: HevcSpsInfo?, lumaLevels: Int): Boolean =
        sps != null && sps.isTenBit420 && lumaLevels > 256

    /** Distinct values among 10-bit luma samples. */
    fun distinctLevels(samples: IntArray): Int = samples.toHashSet().size

    /** Test ramp across the width, 10-bit limited range 64..940 (877 levels). */
    fun rampLuma(x: Int, width: Int): Int = 64 + ((x.toLong() * 877) / width).toInt().coerceAtMost(876)
}

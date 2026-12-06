package com.bionz.looklab.video

import java.io.File
import java.nio.ByteBuffer

/**
 * Develop settings sent by the Develop screen, as plain values (the Dart side's
 * DevelopSettings.toMap()). Curve points are (x, y) pairs in 0..1.
 */
data class DevelopParams(
    val render: String = "standard",
    val exposureEv: Double = 0.0,
    val kelvin: Int = 5600,
    val tint: Int = 0,
    val curve: List<Pair<Double, Double>> = listOf(0.0 to 0.0, 1.0 to 1.0),
    /** Lens corrections, on by default; they act only when the clip has lens parameters. */
    val lensVignetting: Boolean = true,
    val lensDistortion: Boolean = true,
    val lensChromaticAberration: Boolean = true,
) {
    companion object {
        fun fromMap(m: Map<*, *>?): DevelopParams {
            if (m == null) return DevelopParams()
            val pts = (m["curve"] as? List<*>)?.mapNotNull { p ->
                val l = p as? List<*> ?: return@mapNotNull null
                val x = (l.getOrNull(0) as? Number)?.toDouble() ?: return@mapNotNull null
                val y = (l.getOrNull(1) as? Number)?.toDouble() ?: return@mapNotNull null
                x.coerceIn(0.0, 1.0) to y.coerceIn(0.0, 1.0)
            }
            return DevelopParams(
                render = m["render"] as? String ?: "standard",
                exposureEv = ((m["exposureEv"] as? Number)?.toDouble() ?: 0.0).coerceIn(-4.0, 4.0),
                kelvin = ((m["kelvin"] as? Number)?.toInt() ?: 5600).coerceIn(2000, 12000),
                tint = ((m["tint"] as? Number)?.toInt() ?: 0).coerceIn(-100, 100),
                curve = if (pts.isNullOrEmpty()) listOf(0.0 to 0.0, 1.0 to 1.0) else pts.sortedBy { it.first },
                lensVignetting = m["lensVignetting"] as? Boolean ?: true,
                lensDistortion = m["lensDistortion"] as? Boolean ?: true,
                lensChromaticAberration = m["lensCa"] as? Boolean ?: true,
            )
        }
    }
}

/**
 * A clip on the phone, ready to develop: its folder and what its header says.
 * [frames] counts output frames (lost ones filled, see [timeline]). Holds the
 * open engine clip when there is one: close it when done.
 */
data class LocalClip(
    val dir: File,
    val clip: RawClip,
    val width: Int,
    val height: Int,
    val frames: Int,
    val fpsNum: Int = 24000,
    val fpsDen: Int = 1001,
    val engine: com.bionz.looklab.rawvideo.RawClip? = null,
    val timeline: com.bionz.looklab.rawvideo.Timeline? = null,
    /** The clip's sound cut to [timeline] (RawLive AUDIO.RLA + AUDIO.PCM), null when it has none. */
    val audio: com.bionz.looklab.rawvideo.TimelineAudio? = null,
    /** Capture time of each clip frame on the timeline's axis (Timeline.viewTimesFor), null when unknown. */
    val viewTimesUs: LongArray? = null,
    /** Clip frames written whole, by clip frame index. */
    val whole: BooleanArray? = null,
    /** Real views against repeated ones in [timeline]; null without a timeline. */
    val stats: com.bionz.looklab.rawvideo.FillStats? = null,
    /** The frame fill an export uses (repeat, blend, variable rate); null = repeat along [timeline]. */
    val plan: com.bionz.looklab.rawvideo.FillPlan? = null,
) : AutoCloseable {
    /** The plan for [fill] on this clip ([FillPlan.of]); repeat when the clip has no capture times. */
    fun withFill(fill: com.bionz.looklab.rawvideo.FrameFill): LocalClip {
        val t = timeline ?: return this
        val rate = com.bionz.looklab.rawvideo.FrameRate(fpsNum, fpsDen)
        return copy(plan = com.bionz.looklab.rawvideo.FillPlan.of(t, rate, viewTimesUs, fill, whole))
    }

    override fun close() {
        engine?.close()
    }
}

/** One preview frame: RGBA8 pixels plus the scopes the Develop screen draws. */
class PreviewFrame(
    val width: Int,
    val height: Int,
    val rgba: ByteArray,
    /** 3 x 64 bins (R, G, B), counts. */
    val histogram: IntArray,
    /** Luma waveform: [columns] columns x 32 rows of counts, row 0 = black. */
    val waveform: IntArray,
    val columns: Int,
)

/**
 * The develop engine (decode cRAW2, black, demosaic, white balance, colour,
 * curve, scale), written apart in C++ (PLAN-APP-VIDEO-RAW 3.1). The app only
 * calls these three functions; [RawVideoEngineAdapter] plugs the native engine
 * in at start, and when its library is missing [RawVideoEngines.developer]
 * stays null and the app says "engine not installed".
 */
interface ClipDeveloper {
    /** Reads the clip's header: size, frame count, cadence. */
    fun open(dir: File, clip: RawClip): LocalClip

    /** A small frame for the Develop screen (about 1008 px wide). */
    fun preview(clip: LocalClip, frame: Int, params: DevelopParams, maxWidth: Int): PreviewFrame

    /** Full frame [index] as RGB48 into [dst] (ProResExport's frame source). */
    fun fillRgb48(clip: LocalClip, index: Int, params: DevelopParams, width: Int, height: Int, dst: ByteBuffer)
}

/**
 * Exports the ProRes writer does not cover: a DNG sequence and HEVC Main10,
 * written by the develop engine. [onProgress] gets (frames done, total);
 * returns the output file or folder.
 */
interface ClipExporter {
    fun export(
        clip: LocalClip,
        format: String,
        params: DevelopParams,
        out: File,
        isCancelled: () -> Boolean,
        onProgress: (Int, Int) -> Unit,
    ): File
}

/** Where the engines are plugged in (set once at start by the engine's own code). */
object RawVideoEngines {
    @Volatile var developer: ClipDeveloper? = null
    @Volatile var exporter: ClipExporter? = null
}

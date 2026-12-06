package com.bionz.looklab.video

import android.os.Build
import com.bionz.looklab.rawvideo.DngExportResult
import com.bionz.looklab.rawvideo.DngSequenceExporter
import com.bionz.looklab.rawvideo.FillPlan
import com.bionz.looklab.rawvideo.FillStats
import com.bionz.looklab.rawvideo.FrameBlend
import com.bionz.looklab.rawvideo.FrameFill
import com.bionz.looklab.rawvideo.FrameRate
import com.bionz.looklab.rawvideo.HevcMain10Exporter
import com.bionz.looklab.rawvideo.TimelineAudio
import com.bionz.looklab.rawvideo.RawDevelopSettings
import com.bionz.looklab.rawvideo.RawVideoExport
import com.bionz.looklab.rawvideo.RawVideoNative
import com.bionz.looklab.rawvideo.TenBitProbe
import com.bionz.looklab.rawvideo.TenBitSupport
import com.bionz.looklab.rawvideo.Timeline
import com.bionz.looklab.rawvideo.ToneCurve
import com.bionz.looklab.rawvideo.ViewClock
import com.bionz.looklab.rawvideo.VideoExportResult
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import com.bionz.looklab.rawvideo.RawClip as EngineClip

/**
 * Plugs the native RAW video engine (package rawvideo, libbionz_raw.so) into
 * the Gallery's [ClipDeveloper] and [ClipExporter] slots: preview frames,
 * RGB48 frames for ProRes, the DNG sequence and HEVC Main10.
 *
 * Frame numbers seen by the app are output frames ([Timeline.forClip]: a
 * RawLive clip by capture time at 24000/1001, the picture held through losses
 * and pauses), so the preview slider, ProRes, DNG and HEVC all count the same
 * frames.
 */
class RawVideoEngineAdapter(
    /** Whether this phone writes true 10-bit HEVC at a size (a one-second encoder test, run once per size). */
    private val tenBit: (Int, Int) -> TenBitSupport = ::probeTenBit,
) : ClipDeveloper, ClipExporter {

    private val tenBitCache = HashMap<Pair<Int, Int>, TenBitSupport>()

    override fun open(dir: File, clip: RawClip): LocalClip {
        val engine = EngineClip.open(dir)
        val rate = engine.frameRate
        // V66 clips date each view on the id4 clock (RL66): read from the headers, older clips have none.
        val clock = runCatching { ViewClock.read(dir) }.getOrNull()
        val timeline = Timeline.forClip(engine.info, rate, clock)
        if (timeline.sources.isEmpty()) {
            engine.close()
            throw IllegalStateException(NO_WHOLE_FRAME)
        }
        // A sound file that cannot be read never blocks the pictures: the export is then silent.
        val audio = runCatching { TimelineAudio.of(dir, engine.info, timeline, rate) }.getOrNull()
        return LocalClip(
            dir = dir, clip = clip, width = engine.info.width, height = engine.info.height,
            frames = timeline.sources.size, fpsNum = rate.num, fpsDen = rate.den,
            engine = engine, timeline = timeline, audio = audio,
            viewTimesUs = Timeline.viewTimesFor(engine.info, clock),
            whole = BooleanArray(engine.info.frames.size) { engine.info.frames[it].complete },
            stats = FillStats.of(timeline, rate),
        )
    }

    override fun preview(clip: LocalClip, frame: Int, params: DevelopParams, maxWidth: Int): PreviewFrame {
        val (w, h) = previewSize(clip.width, clip.height, maxWidth)
        val rgb16 = engineOf(clip).developRgb16(sourceFrame(clip, frame), settingsFor(params), w, h)
        return previewOf(rgb16, w, h)
    }

    override fun fillRgb48(clip: LocalClip, index: Int, params: DevelopParams, width: Int, height: Int, dst: ByteBuffer) {
        val engine = engineOf(clip)
        val settings = settingsFor(params)
        val step = clip.plan?.frames?.getOrNull(index)
        engine.developRgb16Into(step?.a ?: sourceFrame(clip, index), settings, width, height, dst)
        if (step == null || !step.blended) return
        // the next real view, developed once for the whole held stretch
        val other = synchronized(this) {
            val cached = blendRgb
            if (cached != null && cached.first == BlendKey(step.b, width, height)) cached.second
            else ByteBuffer.allocateDirect(width * height * 6).order(dst.order()).also { buf ->
                engine.developRgb16Into(step.b, settings, width, height, buf)
                blendRgb = BlendKey(step.b, width, height) to buf
            }
        }
        FrameBlend.mix16(dst, other, width * height * 3, step.weight)
    }

    private data class BlendKey(val source: Int, val width: Int, val height: Int)

    /** The last "next view" developed for a blend (ProRes runs one export at a time, on one thread). */
    private var blendRgb: Pair<BlendKey, ByteBuffer>? = null

    override fun export(
        clip: LocalClip,
        format: String,
        params: DevelopParams,
        out: File,
        isCancelled: () -> Boolean,
        onProgress: (Int, Int) -> Unit,
    ): File {
        val engine = engineOf(clip)
        val timeline = clip.timeline ?: throw IllegalStateException(NO_WHOLE_FRAME)
        val rate = FrameRate(clip.fpsNum, clip.fpsDen)
        val settings = settingsFor(params)
        val progress: (Int, Int) -> Boolean = { done, total ->
            onProgress(done, total)
            !isCancelled()
        }
        when (format) {
            "dng" -> when (val r = DngSequenceExporter.export(engine, out.name, settings, timeline, rate, out, progress, clip.viewTimesUs)) {
                is DngExportResult.Failed -> throw IllegalStateException(r.reason)
                is DngExportResult.Done, DngExportResult.Cancelled -> return out
            }
            "hevc10" -> {
                val (w, h) = RawVideoExport.outputSize(clip.width, clip.height)
                val support = synchronized(tenBitCache) { tenBitCache.getOrPut(w to h) { tenBit(w, h) } }
                if (support !is TenBitSupport.Yes || Build.VERSION.SDK_INT < 33) throw IllegalStateException(HEVC_NOT_10BIT)
                return when (val r = HevcMain10Exporter(support.codecName).export(
                    engine, settings, timeline, rate, out, progress = progress, audio = clip.audio,
                    plan = clip.plan ?: FillPlan.of(timeline, rate, null, FrameFill.REPEAT),
                )) {
                    is VideoExportResult.Done -> r.file
                    VideoExportResult.Cancelled -> out
                    is VideoExportResult.NotTenBit -> throw IllegalStateException(HEVC_NOT_10BIT)
                    is VideoExportResult.Failed -> throw IllegalStateException(r.reason)
                }
            }
            else -> throw IllegalArgumentException("unknown format $format")
        }
    }

    private fun engineOf(clip: LocalClip): EngineClip = clip.engine ?: throw IllegalStateException("engine_missing")

    private fun sourceFrame(clip: LocalClip, frame: Int): Int {
        val sources = clip.timeline?.sources ?: throw IllegalStateException(NO_WHOLE_FRAME)
        return sources[frame.coerceIn(0, sources.size - 1)]
    }

    companion object {
        /** Error codes the Gallery says in words (lib/screens/video_raw/video_gallery.dart). */
        const val NO_WHOLE_FRAME = "no_whole_frame"
        const val HEVC_NOT_10BIT = "hevc_not_10bit"

        /** Waveform columns of the preview scopes. */
        const val WAVEFORM_COLUMNS = 128

        /** Installs the adapter in both slots when the native library loaded. */
        fun install(): Boolean {
            if (!RawVideoNative.isAvailable) return false
            val adapter = RawVideoEngineAdapter()
            RawVideoEngines.developer = adapter
            RawVideoEngines.exporter = adapter
            return true
        }

        private fun probeTenBit(w: Int, h: Int): TenBitSupport = TenBitProbe.check(w, h)

        /**
         * Develop screen settings to engine settings: the render picks the curve
         * (Standard = Rec.709, Log, HDR = HLG), kelvin and tint give the camera
         * white balance and the matrix mix, the curve points go as they are.
         */
        fun settingsFor(p: DevelopParams): RawDevelopSettings {
            val wb = RawVideoNative.nativeWhiteBalance(p.kelvin.toFloat(), p.tint.toFloat())
            val curve = when (p.render) {
                "log" -> ToneCurve.LOG
                "hdr" -> ToneCurve.HLG
                else -> ToneCurve.REC709
            }
            val base = RawDevelopSettings(
                exposureEv = p.exposureEv.toFloat(), curve = curve,
                userCurve = p.curve.map { (x, y) -> x.toFloat() to y.toFloat() },
                lensVignetting = p.lensVignetting,
                lensDistortion = p.lensDistortion,
                lensChromaticAberration = p.lensChromaticAberration,
            )
            return if (wb == null || wb.size < 4) base
            else base.copy(wbRed = wb[0], wbGreen = wb[1], wbBlue = wb[2], illuminantAMix = wb[3])
        }

        /** Preview size: at most [maxWidth] wide, the clip's shape, both even. */
        fun previewSize(width: Int, height: Int, maxWidth: Int): Pair<Int, Int> {
            val w = minOf(width, maxOf(2, maxWidth)) and 1.inv()
            val h = maxOf(2, Math.round(height.toDouble() * w / width).toInt() and 1.inv())
            return w to h
        }

        /**
         * RGBA8 pixels and the scopes from 16-bit R'G'B' (little-endian,
         * interleaved): histogram 3 x 64 bins, luma waveform
         * [WAVEFORM_COLUMNS] x 32 rows (row 0 = black), Rec.709 luma weights.
         */
        fun previewOf(rgb16: ByteBuffer, w: Int, h: Int): PreviewFrame {
            val src = rgb16.duplicate().order(ByteOrder.LITTLE_ENDIAN)
            src.rewind()
            val columns = minOf(WAVEFORM_COLUMNS, w)
            val rgba = ByteArray(w * h * 4)
            val hist = IntArray(3 * 64)
            val wave = IntArray(columns * 32)
            var i = 0
            for (y in 0 until h) {
                for (x in 0 until w) {
                    val r = src.getShort().toInt() and 0xFFFF
                    val g = src.getShort().toInt() and 0xFFFF
                    val b = src.getShort().toInt() and 0xFFFF
                    rgba[i] = (r ushr 8).toByte()
                    rgba[i + 1] = (g ushr 8).toByte()
                    rgba[i + 2] = (b ushr 8).toByte()
                    rgba[i + 3] = 0xFF.toByte()
                    i += 4
                    hist[r ushr 10]++
                    hist[64 + (g ushr 10)]++
                    hist[128 + (b ushr 10)]++
                    val luma = (0.2126 * r + 0.7152 * g + 0.0722 * b).toInt()
                    val row = minOf(31, luma * 32 / 65536)
                    wave[(x * columns / w) * 32 + row]++
                }
            }
            return PreviewFrame(w, h, rgba, hist, wave, columns)
        }
    }
}

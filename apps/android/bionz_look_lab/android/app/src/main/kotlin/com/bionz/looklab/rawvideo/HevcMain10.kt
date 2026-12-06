package com.bionz.looklab.rawvideo

import android.graphics.ImageFormat
import android.media.Image
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecInfo.CodecCapabilities
import android.media.MediaCodecInfo.CodecProfileLevel
import android.media.MediaCodecList
import android.media.MediaFormat
import android.media.MediaMuxer
import android.os.Build
import androidx.annotation.RequiresApi
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

private const val MIME_HEVC = MediaFormat.MIMETYPE_VIDEO_HEVC
private const val TIMEOUT_US = 10_000L
private const val MAX_EMPTY_WAITS = 500 // 5 s without output at the end of a stream

class NotTenBitException(message: String) : Exception(message)

/**
 * One HEVC Main10 encode fed with P010 frames through MediaCodec input images
 * (COLOR_FormatYUVP010, Android 13). The SPS the encoder writes is checked
 * before the first sample leaves: anything but 10-bit 4:2:0 stops the encode,
 * so an 8-bit stream is never labelled 10-bit.
 */
@RequiresApi(33)
internal class Main10Session(
    codecName: String,
    private val width: Int,
    private val height: Int,
    rate: FrameRate,
    bitRate: Int,
    private val sink: Sink,
    transfer: Int = MediaFormat.COLOR_TRANSFER_SDR_VIDEO
) : AutoCloseable {

    interface Sink {
        fun onFormat(format: MediaFormat)
        fun onSample(data: ByteBuffer, info: MediaCodec.BufferInfo)
    }

    private val codec = MediaCodec.createByCodecName(codecName)
    var sps: HevcSpsInfo? = null
        private set

    init {
        val format = MediaFormat.createVideoFormat(MIME_HEVC, width, height).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, CodecCapabilities.COLOR_FormatYUVP010)
            setInteger(MediaFormat.KEY_PROFILE, CodecProfileLevel.HEVCProfileMain10)
            setInteger(MediaFormat.KEY_BIT_RATE, bitRate)
            setFloat(MediaFormat.KEY_FRAME_RATE, rate.num.toFloat() / rate.den)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
            setInteger(MediaFormat.KEY_COLOR_STANDARD, MediaFormat.COLOR_STANDARD_BT709)
            setInteger(MediaFormat.KEY_COLOR_TRANSFER, transfer)
            setInteger(MediaFormat.KEY_COLOR_RANGE, MediaFormat.COLOR_RANGE_LIMITED)
        }
        try {
            codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            codec.start()
        } catch (e: Exception) {
            codec.release()
            throw e
        }
    }

    fun encode(ptsUs: Long, fill: (P010Planes) -> Unit) {
        while (true) {
            val index = codec.dequeueInputBuffer(TIMEOUT_US)
            if (index >= 0) {
                val image = codec.getInputImage(index) ?: throw IllegalStateException("encoder gave no input image")
                fill(planesOf(image))
                codec.queueInputBuffer(index, 0, width * height * 3, ptsUs, 0)
                break
            }
            drain(endOfStream = false)
        }
        drain(endOfStream = false)
    }

    fun finish() {
        while (true) {
            val index = codec.dequeueInputBuffer(TIMEOUT_US)
            if (index >= 0) {
                codec.queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                break
            }
            drain(endOfStream = false)
        }
        drain(endOfStream = true)
    }

    private fun drain(endOfStream: Boolean) {
        val info = MediaCodec.BufferInfo()
        var waits = 0
        while (true) {
            val index = codec.dequeueOutputBuffer(info, if (endOfStream) TIMEOUT_US else 0)
            when {
                index == MediaCodec.INFO_TRY_AGAIN_LATER -> {
                    if (!endOfStream) return
                    if (++waits > MAX_EMPTY_WAITS) throw IllegalStateException("encoder stopped answering")
                }
                index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                    val format = codec.outputFormat
                    val parsed = format.getByteBuffer("csd-0")?.let { HevcSps.fromCsd(it) }
                    if (parsed == null || !parsed.isTenBit420) {
                        throw NotTenBitException(
                            if (parsed == null) "encoder wrote no readable HEVC header"
                            else "encoder wrote ${parsed.bitDepthLuma}-bit luma, ${parsed.bitDepthChroma}-bit chroma"
                        )
                    }
                    sps = parsed
                    sink.onFormat(format)
                }
                index >= 0 -> {
                    val buf = codec.getOutputBuffer(index)
                    val config = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                    if (buf != null && !config && info.size > 0) {
                        if (sps == null) throw NotTenBitException("encoder output came before its format")
                        buf.position(info.offset)
                        buf.limit(info.offset + info.size)
                        sink.onSample(buf, info)
                    }
                    codec.releaseOutputBuffer(index, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
                }
            }
        }
    }

    override fun close() {
        try {
            codec.stop()
        } catch (_: Exception) {
        }
        codec.release()
    }

    companion object {
        fun planesOf(image: Image): P010Planes {
            val p = image.planes
            return P010Planes(
                p[0].buffer, p[0].rowStride, p[0].pixelStride,
                p[1].buffer, p[1].rowStride, p[1].pixelStride,
                p[2].buffer, p[2].rowStride, p[2].pixelStride
            )
        }
    }
}

/**
 * Finds out once whether this phone writes a real 10-bit HEVC: an encoder that
 * takes P010 frames in Main10, then a one-second test (a grey ramp of 877
 * levels encoded, decoded again, and its distinct luma levels counted).
 * More than 256 levels and a 10-bit SPS = yes; anything else = no.
 */
object TenBitProbe {
    private const val TEST_FRAMES = 24
    private const val TEST_BIT_RATE = 40_000_000

    fun check(width: Int, height: Int): TenBitSupport {
        if (Build.VERSION.SDK_INT < 33) {
            return TenBitSupport.No("Android 13 or later is needed to hand 10-bit frames to the video encoder")
        }
        val codec = findEncoder(width, height)
            ?: return TenBitSupport.No("no HEVC Main10 encoder takes 10-bit frames at ${width}x$height")
        return try {
            selfTest(codec, width, height)
        } catch (e: NotTenBitException) {
            TenBitSupport.No(e.message ?: "encoder is not 10-bit")
        } catch (e: Exception) {
            TenBitSupport.No("10-bit test failed: ${e.message ?: e.javaClass.simpleName}")
        }
    }

    /** Hardware encoders first; software ones are too slow for video. */
    @RequiresApi(33)
    fun findEncoder(width: Int, height: Int): String? {
        val candidates = MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.filter { info ->
            info.isEncoder && info.supportedTypes.any { it.equals(MIME_HEVC, ignoreCase = true) } &&
                supportsMain10P010(info, width, height)
        }
        return (candidates.firstOrNull { it.isHardwareAccelerated } ?: candidates.firstOrNull())?.name
    }

    @RequiresApi(33)
    private fun supportsMain10P010(info: MediaCodecInfo, width: Int, height: Int): Boolean = try {
        val caps = info.getCapabilitiesForType(MIME_HEVC)
        caps.profileLevels.any { it.profile == CodecProfileLevel.HEVCProfileMain10 } &&
            caps.colorFormats.contains(CodecCapabilities.COLOR_FormatYUVP010) &&
            caps.videoCapabilities?.isSizeSupported(width, height) == true
    } catch (_: IllegalArgumentException) {
        false
    }

    private class Sample(val data: ByteArray, val ptsUs: Long, val flags: Int)

    @RequiresApi(33)
    private fun selfTest(codecName: String, width: Int, height: Int): TenBitSupport {
        val samples = ArrayList<Sample>()
        var outFormat: MediaFormat? = null
        val sink = object : Main10Session.Sink {
            override fun onFormat(format: MediaFormat) {
                outFormat = format
            }

            override fun onSample(data: ByteBuffer, info: MediaCodec.BufferInfo) {
                val b = ByteArray(info.size)
                data.get(b)
                samples.add(Sample(b, info.presentationTimeUs, info.flags))
            }
        }
        val rate = FrameRate(24, 1)
        val sps = Main10Session(codecName, width, height, rate, TEST_BIT_RATE, sink).use { s ->
            for (i in 0 until TEST_FRAMES) s.encode(rate.ptsUs(i)) { fillRamp(it, width, height) }
            s.finish()
            s.sps
        }
        val format = outFormat ?: return TenBitSupport.No("encoder gave no output format")
        val levels = decodeAndCountLevels(format, samples, width, height)
        return if (RawVideoExport.isTrueTenBit(sps, levels)) {
            TenBitSupport.Yes(codecName, levels)
        } else {
            TenBitSupport.No("decoded test ramp kept $levels luma levels, more than 256 are needed")
        }
    }

    private fun fillRamp(p: P010Planes, width: Int, height: Int) {
        val y = p.y.duplicate().order(ByteOrder.LITTLE_ENDIAN)
        for (row in 0 until height) {
            for (x in 0 until width) {
                y.putShort(row * p.yRowStride + x * p.yPixelStride, (RawVideoExport.rampLuma(x, width) shl 6).toShort())
            }
        }
        val u = p.u.duplicate().order(ByteOrder.LITTLE_ENDIAN)
        val v = p.v.duplicate().order(ByteOrder.LITTLE_ENDIAN)
        val grey = (512 shl 6).toShort()
        for (row in 0 until height / 2) {
            for (x in 0 until width / 2) {
                u.putShort(row * p.uRowStride + x * p.uPixelStride, grey)
                v.putShort(row * p.vRowStride + x * p.vPixelStride, grey)
            }
        }
    }

    /** Decodes the test stream asking for P010 and counts the luma levels of the middle row. */
    @RequiresApi(33)
    private fun decodeAndCountLevels(encoded: MediaFormat, samples: List<Sample>, width: Int, height: Int): Int {
        val format = MediaFormat.createVideoFormat(MIME_HEVC, width, height).apply {
            encoded.getByteBuffer("csd-0")?.let { setByteBuffer("csd-0", it) }
            setInteger(MediaFormat.KEY_COLOR_FORMAT, CodecCapabilities.COLOR_FormatYUVP010)
        }
        val dec = MediaCodec.createDecoderByType(MIME_HEVC)
        var best = 0
        try {
            dec.configure(format, null, null, 0)
            dec.start()
            var next = 0
            var inputDone = false
            val info = MediaCodec.BufferInfo()
            var waits = 0
            while (true) {
                if (!inputDone) {
                    val i = dec.dequeueInputBuffer(TIMEOUT_US)
                    if (i >= 0) {
                        if (next < samples.size) {
                            val s = samples[next++]
                            dec.getInputBuffer(i)!!.put(s.data)
                            dec.queueInputBuffer(i, 0, s.data.size, s.ptsUs, 0)
                        } else {
                            dec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        }
                    }
                }
                val o = dec.dequeueOutputBuffer(info, TIMEOUT_US)
                if (o >= 0) {
                    waits = 0
                    dec.getOutputImage(o)?.use { img -> best = maxOf(best, lumaLevels(img, width, height)) }
                    dec.releaseOutputBuffer(o, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                } else if (inputDone && ++waits > MAX_EMPTY_WAITS) {
                    break
                }
            }
        } finally {
            try {
                dec.stop()
            } catch (_: Exception) {
            }
            dec.release()
        }
        return best
    }

    /** 8-bit decoder output cannot prove 10 bits: it counts as at most 256 levels. */
    @RequiresApi(33)
    private fun lumaLevels(img: Image, width: Int, height: Int): Int {
        val plane = img.planes[0]
        val row = height / 2
        val values = IntArray(width)
        if (img.format == ImageFormat.YCBCR_P010 && plane.pixelStride >= 2) {
            val b = plane.buffer.duplicate().order(ByteOrder.LITTLE_ENDIAN)
            for (x in 0 until width) {
                values[x] = (b.getShort(row * plane.rowStride + x * plane.pixelStride).toInt() and 0xFFFF) shr 6
            }
        } else {
            val b = plane.buffer.duplicate()
            for (x in 0 until width) values[x] = b.get(row * plane.rowStride + x * plane.pixelStride).toInt() and 0xFF
        }
        return RawVideoExport.distinctLevels(values)
    }
}

sealed class VideoExportResult {
    data class Done(val file: File, val frames: Int, val filled: Int, val sps: HevcSpsInfo) : VideoExportResult()
    /** The encoder did not write 10 bits: nothing kept, the caller offers the DNG sequence. */
    data class NotTenBit(val reason: String) : VideoExportResult()
    data class Failed(val reason: String) : VideoExportResult()
    object Cancelled : VideoExportResult()
}

/** Develops a clip frame by frame into an HEVC Main10 MP4, with the clip's sound in AAC when given. */
@RequiresApi(33)
class HevcMain10Exporter(private val codecName: String) {

    /** progress(done, total) returns false to cancel. */
    fun export(
        clip: RawClip,
        settings: RawDevelopSettings,
        timeline: Timeline,
        rate: FrameRate,
        out: File,
        bitRate: Int = RawVideoExport.HEVC_BIT_RATE,
        progress: (Int, Int) -> Boolean = { _, _ -> true },
        /** The clip's sound cut to [timeline], null = silent. */
        audio: TimelineAudio? = null,
        /** Which pictures go out and when (FillPlan.of); repeat along [timeline] by default. */
        plan: FillPlan = FillPlan.of(timeline, rate, null, FrameFill.REPEAT),
    ): VideoExportResult {
        if (timeline.sources.isEmpty() || plan.frames.isEmpty()) return VideoExportResult.Failed("no whole frame in the clip")
        val (w, h) = RawVideoExport.outputSize(clip.info.width, clip.info.height)
        val part = File(out.parentFile, out.name + ".part")
        part.delete()
        var muxer: MediaMuxer? = null
        var track = -1
        var audioTrack = -1
        var started = false
        // The muxer starts once both tracks are known: AAC's header is waited for before the first video frame.
        val aac = audio?.let { runCatching { AacTrack(it.sampleRate, it.channels) }.getOrNull() }   // no AAC encoder: silent
        val writeAudio: (ByteBuffer, MediaCodec.BufferInfo) -> Unit = { b, i -> muxer?.writeSampleData(audioTrack, b, i) }
        val sink = object : Main10Session.Sink {
            override fun onFormat(format: MediaFormat) {
                val m = MediaMuxer(part.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
                track = m.addTrack(format)
                if (aac != null) audioTrack = m.addTrack(aac.format ?: throw IllegalStateException("AAC encoder gave no format"))
                m.start()
                muxer = m
                started = true
                aac?.flushTo(writeAudio)
            }

            override fun onSample(data: ByteBuffer, info: MediaCodec.BufferInfo) {
                muxer?.writeSampleData(track, data, info)
            }
        }
        return try {
            // HLG frames are tagged HLG (on BT.709 primaries); every other curve is SDR video.
            val transfer = if (settings.curve == ToneCurve.HLG) MediaFormat.COLOR_TRANSFER_HLG
            else MediaFormat.COLOR_TRANSFER_SDR_VIDEO
            if (aac != null) {
                aac.feed(audio!!.samplesFor(0), null)
                if (!aac.awaitFormat()) throw IllegalStateException("AAC encoder gave no format")
            }
            // The sound goes in chunks of one 24p frame whatever the fill (FillPlan.audioFrames), each fed once
            // the picture at or after its start is in: the same track in every mode, so sync never moves.
            var chunk = 1
            fun feedUpTo(ptsUs: Long) {
                if (aac == null) return
                while (chunk < plan.audioFrames && rate.ptsUs(chunk) <= ptsUs) {
                    aac.feed(audio!!.samplesFor(chunk), if (started) writeAudio else null)
                    chunk++
                }
            }
            val total = plan.frames.size
            val blend = if (plan.blendedFrames > 0) P010Scratch(w, h) else null
            val sps = Main10Session(codecName, w, h, rate, bitRate, sink, transfer).use { s ->
                for ((n, f) in plan.frames.withIndex()) {
                    if (!progress(n, total)) return cleanup(muxer, started, part, VideoExportResult.Cancelled, aac)
                    s.encode(f.ptsUs) { planes ->
                        clip.developP010(f.a, settings, w, h, planes)
                        if (f.blended) blend!!.mixInto(planes, clip, f.b, settings, f.weight)
                    }
                    feedUpTo(f.ptsUs)
                }
                feedUpTo(Long.MAX_VALUE)
                s.finish()
                aac?.finish(writeAudio)
                s.sps ?: throw NotTenBitException("encoder wrote no 10-bit header")
            }
            aac?.close()
            muxer?.stop()
            muxer?.release()
            muxer = null
            if (!part.renameTo(out)) return VideoExportResult.Failed("cannot rename ${part.name}")
            progress(total, total)
            VideoExportResult.Done(out, total, timeline.filled, sps)
        } catch (e: NotTenBitException) {
            cleanup(muxer, started, part, VideoExportResult.NotTenBit(e.message ?: "not 10-bit"), aac)
        } catch (e: Exception) {
            cleanup(muxer, started, part, VideoExportResult.Failed(e.message ?: e.javaClass.simpleName), aac)
        }
    }

    /** The next real view of a blend, developed once into P010 planes of its own and mixed into each held frame. */
    private class P010Scratch(private val w: Int, private val h: Int) {
        private val planes = P010Planes(
            ByteBuffer.allocateDirect(w * h * 2), w * 2, 2,
            ByteBuffer.allocateDirect(w * h / 2), w, 2,
            ByteBuffer.allocateDirect(w * h / 2), w, 2,
        )
        private var source = -1

        fun mixInto(dst: P010Planes, clip: RawClip, b: Int, settings: RawDevelopSettings, weight: Float) {
            if (source != b) {
                clip.developP010(b, settings, w, h, planes)
                source = b
            }
            FrameBlend.mixPlane(dst.y, dst.yRowStride, dst.yPixelStride, planes.y, planes.yRowStride, planes.yPixelStride, h, w, weight)
            FrameBlend.mixPlane(dst.u, dst.uRowStride, dst.uPixelStride, planes.u, planes.uRowStride, planes.uPixelStride, h / 2, w / 2, weight)
            FrameBlend.mixPlane(dst.v, dst.vRowStride, dst.vPixelStride, planes.v, planes.vRowStride, planes.vPixelStride, h / 2, w / 2, weight)
        }
    }

    private fun cleanup(muxer: MediaMuxer?, started: Boolean, part: File, r: VideoExportResult, aac: AacTrack? = null): VideoExportResult {
        try {
            aac?.close()
        } catch (_: Exception) {
        }
        try {
            if (started) muxer?.stop()
        } catch (_: Exception) {
        }
        try {
            muxer?.release()
        } catch (_: Exception) {
        }
        part.delete()
        return r
    }
}

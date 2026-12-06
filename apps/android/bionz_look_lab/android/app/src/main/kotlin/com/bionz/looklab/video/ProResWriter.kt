package com.bionz.looklab.video

import android.os.ParcelFileDescriptor
import java.io.Closeable
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer

/** A ProRes writer refused a frame, the file, or its settings; the message says why. */
class ProResException(message: String) : IOException(message)

/** ProRes flavours written by FFmpeg's prores_ks encoder (numbers are its profile ids). */
enum class ProResProfile(val code: Int) {
    /** 4:2:2, 10 bits. */
    HQ_422(3),

    /** 4:4:4; the bitstream allows 12 bits, prores_ks is fed 10-bit samples. */
    P4444(4),
}

/** Size, cadence and flavour of a clip. 23.976 fps is 24000/1001. */
data class ProResSettings(
    val width: Int,
    val height: Int,
    val fpsNum: Int = 24000,
    val fpsDen: Int = 1001,
    val profile: ProResProfile = ProResProfile.HQ_422,
    /** Encoder threads, 0 = one per core. */
    val threads: Int = 0,
    /** Sound track sample rate (16-bit PCM stored as is), 0 = no sound track. */
    val audioRate: Int = 0,
    val audioChannels: Int = 0,
) {
    init {
        require(width in 16..8192 && width % 2 == 0) { "width must be even and between 16 and 8192" }
        require(height in 16..8192) { "height must be between 16 and 8192" }
        require(fpsNum > 0 && fpsDen > 0 && fpsNum / fpsDen <= 240) { "frame rate must be positive and at most 240 fps" }
        require(threads in 0..64) { "threads must be between 0 and 64" }
        require(audioRate == 0 || (audioRate in 8000..192000 && audioChannels in 1..8)) { "audio must be 1 to 8 channels at 8 to 192 kHz" }
    }

    /** Bytes of one RGB48 frame: width x height x 3 values of 16 bits. */
    val rgb48FrameBytes: Int get() = width * height * 3 * 2
}

/**
 * Where encoded frames go: the native ProRes writer, or a fake in JVM tests.
 * Frames are direct ByteBuffers in native byte order, read from index 0.
 */
interface VideoFrameSink : Closeable {
    val framesWritten: Long
    val bytesWritten: Long

    /** Interleaved R, G, B, 16 bits each, `strideValues` 16-bit values per row. */
    fun addRgb48(frame: ByteBuffer, strideValues: Int)

    /** Interleaved 16-bit PCM following the previous call (the sound of the frame just added). */
    fun addPcm16(samples: ShortArray, frames: Int) {
        throw UnsupportedOperationException("this sink has no sound track")
    }

    /** Drain and write the index; the file is complete when this returns. */
    fun finish()

    /** Stop and remove the partial output. */
    fun abort()
}

/**
 * JNI bridge to libbionz_prores.so: FFmpeg prores_ks plus the mov muxer
 * (tool/build_ffmpeg_prores.sh, LGPL 2.1, docs/PRORES_FFMPEG.md).
 * One writer is used from one thread. [close] without [finish] aborts.
 */
class ProResWriter private constructor(
    private var handle: Long,
    val settings: ProResSettings,
) : VideoFrameSink {

    override val framesWritten: Long get() = if (handle != 0L) nativeFramesWritten(handle) else lastFrames
    override val bytesWritten: Long get() = if (handle != 0L) nativeBytesWritten(handle) else lastBytes
    private var lastFrames = 0L
    private var lastBytes = 0L
    private var done = false

    override fun addRgb48(frame: ByteBuffer, strideValues: Int) {
        check(!done) { "the writer is finished" }
        require(frame.isDirect) { "the frame must be a direct ByteBuffer" }
        require(strideValues >= settings.width * 3) { "row stride too small" }
        nativeAddRgb48(liveHandle(), frame, strideValues, settings.height)
    }

    override fun addPcm16(samples: ShortArray, frames: Int) {
        check(!done) { "the writer is finished" }
        check(settings.audioRate > 0) { "this writer has no sound track" }
        require(frames >= 0 && samples.size >= frames * settings.audioChannels) { "PCM array shorter than frames x channels" }
        nativeAddPcm16(liveHandle(), samples, frames, settings.audioChannels)
    }

    /** Planar 10-bit Y'CbCr 4:2:2, video range, in 16-bit values; 422 HQ only. */
    fun addYuv422p10(y: ByteBuffer, yStride: Int, cb: ByteBuffer, cbStride: Int, cr: ByteBuffer, crStride: Int) {
        check(!done) { "the writer is finished" }
        require(y.isDirect && cb.isDirect && cr.isDirect) { "planes must be direct ByteBuffers" }
        nativeAddYuv422p10(liveHandle(), y, yStride, cb, cbStride, cr, crStride, settings.height)
    }

    override fun finish() {
        check(!done) { "the writer is finished" }
        done = true
        val h = liveHandle()
        try {
            nativeFinish(h)
        } finally {
            release(h)
        }
    }

    override fun abort() {
        if (handle == 0L) return
        done = true
        val h = handle
        nativeAbort(h)
        release(h)
    }

    override fun close() {
        if (!done) abort() else if (handle != 0L) release(handle)
    }

    private fun liveHandle(): Long {
        check(handle != 0L) { "the writer is closed" }
        return handle
    }

    private fun release(h: Long) {
        lastFrames = nativeFramesWritten(h)
        lastBytes = nativeBytesWritten(h)
        nativeFree(h)
        handle = 0L
    }

    companion object {
        /** False when libbionz_prores.so (or FFmpeg) is missing from this build. */
        val isAvailable: Boolean = try {
            System.loadLibrary("bionz_prores")
            true
        } catch (_: Throwable) {
            false
        }

        /** Create or truncate [file] and write a ProRes .mov into it. */
        @Throws(ProResException::class)
        fun open(file: File, settings: ProResSettings): ProResWriter =
            open(file.absolutePath, -1, settings)

        /** Write into an open descriptor (e.g. from the Storage Access Framework); it must be seekable. */
        @Throws(ProResException::class)
        fun open(descriptor: ParcelFileDescriptor, settings: ProResSettings): ProResWriter =
            open(null, descriptor.fd, settings)

        private fun open(path: String?, fd: Int, s: ProResSettings): ProResWriter {
            if (!isAvailable) throw ProResException("ProRes export is not available in this build")
            val h = nativeOpen(path, fd, s.width, s.height, s.fpsNum, s.fpsDen, s.profile.code, s.threads, s.audioRate, s.audioChannels)
            return ProResWriter(h, s)
        }

        @JvmStatic private external fun nativeOpen(
            path: String?, fd: Int, width: Int, height: Int, fpsNum: Int, fpsDen: Int, profile: Int, threads: Int,
            audioRate: Int, audioChannels: Int,
        ): Long
        @JvmStatic private external fun nativeAddPcm16(handle: Long, samples: ShortArray, frames: Int, channels: Int)
        @JvmStatic private external fun nativeAddRgb48(handle: Long, frame: ByteBuffer, stride: Int, height: Int)
        @JvmStatic private external fun nativeAddYuv422p10(
            handle: Long, y: ByteBuffer, yStride: Int, cb: ByteBuffer, cbStride: Int, cr: ByteBuffer, crStride: Int, height: Int,
        )
        @JvmStatic private external fun nativeFinish(handle: Long)
        @JvmStatic private external fun nativeAbort(handle: Long)
        @JvmStatic private external fun nativeFree(handle: Long)
        @JvmStatic private external fun nativeFramesWritten(handle: Long): Long
        @JvmStatic private external fun nativeBytesWritten(handle: Long): Long
    }
}

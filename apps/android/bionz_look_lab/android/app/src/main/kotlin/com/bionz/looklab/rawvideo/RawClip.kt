package com.bionz.looklab.rawvideo

import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

class RawClipException(message: String) : Exception(message)

/**
 * One RAW clip read from files copied off the card (or a mounted card): a
 * RAW1_nnn.BIN/.HDR shot, a RAWLOOP Cnnn folder, or a RawLive Cnnnn folder.
 * Read-only: nothing is written next to the clip.
 */
class RawClip private constructor(private var handle: Long, val info: ClipInfo) : AutoCloseable {

    val frameRate: FrameRate get() = FrameRate.of(info)

    /** Develops frame [index] to 16-bit R'G'B' (little-endian, interleaved), for previews and checks. */
    fun developRgb16(index: Int, settings: RawDevelopSettings, outWidth: Int = 0, outHeight: Int = 0): ByteBuffer {
        val w = if (outWidth > 0) outWidth else info.width
        val h = if (outHeight > 0) outHeight else info.height
        val buf = ByteBuffer.allocateDirect(w * h * 6).order(ByteOrder.LITTLE_ENDIAN)
        developRgb16Into(index, settings, w, h, buf)
        return buf
    }

    /** Same into [dst] (direct, at least width * height * 6 bytes): the RGB48 frame ProResWriter takes. */
    fun developRgb16Into(index: Int, settings: RawDevelopSettings, width: Int, height: Int, dst: ByteBuffer) {
        require(dst.isDirect) { "the frame must be a direct ByteBuffer" }
        val n = RawVideoNative.nativeDevelopRgb16(checkOpen(), index, settings.toNative(), width, height, dst)
        if (n < 0) throw RawClipException(RawVideoNative.nativeLastError())
    }

    /** Develops frame [index] into the three planes of a P010 encoder input image. */
    internal fun developP010(
        index: Int, settings: RawDevelopSettings, width: Int, height: Int, planes: P010Planes
    ) {
        val ok = RawVideoNative.nativeDevelopP010(
            checkOpen(), index, settings.toNative(), width, height,
            planes.y, planes.yRowStride, planes.yPixelStride,
            planes.u, planes.uRowStride, planes.uPixelStride,
            planes.v, planes.vRowStride, planes.vPixelStride
        )
        if (!ok) throw RawClipException(RawVideoNative.nativeLastError())
    }

    /** Writes frame [index] as a DNG with the exact numbers the camera stored. */
    fun writeDng(index: Int, file: File, rate: FrameRate, outputFrame: Int, settings: RawDevelopSettings) {
        val ok = RawVideoNative.nativeWriteDng(
            checkOpen(), index, file.absolutePath, rate.num, rate.den, outputFrame, settings.asShotNeutral()
        )
        if (!ok) throw RawClipException(RawVideoNative.nativeLastError())
    }

    /** Dark frame and hot photosites from a lens-capped clip (same ISO). Returns the hot count. */
    fun calibrateFromDarkClip(dark: RawClip, maxFrames: Int = 24): Int {
        val n = RawVideoNative.nativeCalibrateFromDark(checkOpen(), dark.checkOpen(), maxFrames)
        if (n < 0) throw RawClipException(RawVideoNative.nativeLastError())
        return n
    }

    /** Vignetting from a reference photo's Sony VignettingCorrParams (tag 0x7031). */
    fun setVignetting(params: ShortArray, part: Float) {
        if (!RawVideoNative.nativeSetVignette(checkOpen(), params, part)) {
            throw RawClipException("vignetting parameters refused")
        }
    }

    /** What [setLens] took, bit mask: 1 vignetting, 2 distortion, 4 lateral CA. 0 = no lens parameters. */
    var lensMask: Int = 0
        private set

    /**
     * Lens corrections from a reference ARW of the same lens state (lens,
     * focal length, aperture, focus distance): Sony's VignettingCorrParams,
     * ChromaticAberrationCorrParams and DistortionCorrParams, each as exiftool
     * -n prints it (count first), null to skip one. They are applied on the
     * full sensor frame, the RawLive band at its own place in it. [part] is the
     * half-diagonal of the full video frame over the photo sensor's (0 = 0.946).
     */
    fun setLens(vignetting: ShortArray?, chromaticAberration: ShortArray?, distortion: ShortArray?, part: Float = 0f): Int {
        val mask = RawVideoNative.nativeSetLens(checkOpen(), vignetting, chromaticAberration, distortion, part)
        if (mask < 0) throw RawClipException("lens parameters refused")
        lensMask = mask
        return mask
    }

    private fun checkOpen(): Long {
        check(handle != 0L) { "clip closed" }
        return handle
    }

    override fun close() {
        if (handle != 0L) {
            RawVideoNative.nativeClose(handle)
            handle = 0L
        }
    }

    companion object {
        fun open(path: File): RawClip {
            if (!RawVideoNative.isAvailable) throw RawClipException("native RAW library not available")
            val h = RawVideoNative.nativeOpen(path.absolutePath)
            if (h == 0L) throw RawClipException(RawVideoNative.nativeLastError())
            val info = ClipInfo.fromNative(
                RawVideoNative.nativeInfo(h) ?: IntArray(0),
                RawVideoNative.nativeFrames(h) ?: LongArray(0),
                RawVideoNative.nativeBuild(h)
            )
            if (info == null) {
                RawVideoNative.nativeClose(h)
                throw RawClipException("clip description unreadable")
            }
            return RawClip(h, info)
        }
    }
}

/** The planes of an Image in YCBCR_P010 (from MediaCodec.getInputImage). */
internal class P010Planes(
    val y: ByteBuffer, val yRowStride: Int, val yPixelStride: Int,
    val u: ByteBuffer, val uRowStride: Int, val uPixelStride: Int,
    val v: ByteBuffer, val vRowStride: Int, val vPixelStride: Int
)

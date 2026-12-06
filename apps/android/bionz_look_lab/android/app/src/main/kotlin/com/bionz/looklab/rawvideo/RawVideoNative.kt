package com.bionz.looklab.rawvideo

import java.nio.ByteBuffer

/** JNI entry points of the RAW video engine (raw_video_jni.cpp in libbionz_raw.so). */
internal object RawVideoNative {

    val isAvailable: Boolean = try {
        System.loadLibrary("bionz_raw")
        true
    } catch (_: Throwable) {
        false
    }

    @JvmStatic external fun nativeOpen(path: String): Long
    @JvmStatic external fun nativeClose(handle: Long)
    @JvmStatic external fun nativeLastError(): String
    @JvmStatic external fun nativeInfo(handle: Long): IntArray?
    @JvmStatic external fun nativeFrames(handle: Long): LongArray?
    @JvmStatic external fun nativeBuild(handle: Long): String

    @JvmStatic external fun nativeDevelopRgb16(
        handle: Long, index: Int, params: FloatArray, outW: Int, outH: Int, out: ByteBuffer
    ): Int

    @JvmStatic external fun nativeDevelopP010(
        handle: Long, index: Int, params: FloatArray, outW: Int, outH: Int,
        y: ByteBuffer, yRow: Int, yPix: Int,
        u: ByteBuffer, uRow: Int, uPix: Int,
        v: ByteBuffer, vRow: Int, vPix: Int
    ): Boolean

    @JvmStatic external fun nativeWriteDng(
        handle: Long, index: Int, path: String, fpsNum: Int, fpsDen: Int, frameNumber: Int, neutral: FloatArray
    ): Boolean

    /** Camera multipliers and matrix mix for a light: wbR, wbG, wbB, stdAMix (white_balance_for). */
    @JvmStatic external fun nativeWhiteBalance(kelvin: Float, tint: Float): FloatArray?

    @JvmStatic external fun nativeCalibrateFromDark(handle: Long, darkHandle: Long, maxFrames: Int): Int
    @JvmStatic external fun nativeSetVignette(handle: Long, params: ShortArray, part: Float): Boolean
    @JvmStatic external fun nativeSetLens(
        handle: Long, vignetting: ShortArray?, chromaticAberration: ShortArray?, distortion: ShortArray?, part: Float
    ): Int
}

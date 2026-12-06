package com.bionz.looklab.rawvideo

import java.nio.ByteBuffer

/** What an HEVC sequence parameter set says about the stream. */
data class HevcSpsInfo(
    val profileIdc: Int,
    val chromaFormatIdc: Int,
    val width: Int,
    val height: Int,
    val bitDepthLuma: Int,
    val bitDepthChroma: Int
) {
    /** Main10 (profile 2) or a range-extension profile coding 10-bit 4:2:0. */
    val isTenBit420: Boolean get() = bitDepthLuma == 10 && bitDepthChroma == 10 && chromaFormatIdc == 1
}

/**
 * Reads the SPS the encoder wrote (csd-0: VPS, SPS, PPS with start codes),
 * so an export is checked from the bitstream itself, not from what was asked.
 */
object HevcSps {
    private const val NAL_SPS = 33

    fun fromCsd(csd: ByteBuffer): HevcSpsInfo? {
        val b = ByteArray(csd.remaining())
        csd.duplicate().get(b)
        return fromAnnexB(b)
    }

    fun fromAnnexB(data: ByteArray): HevcSpsInfo? {
        for (nal in splitAnnexB(data)) {
            if (nal.size > 2 && (nal[0].toInt() shr 1) and 0x3F == NAL_SPS) {
                return try {
                    parseSps(unescape(nal))
                } catch (_: IndexOutOfBoundsException) {
                    null
                }
            }
        }
        return null
    }

    internal fun splitAnnexB(data: ByteArray): List<ByteArray> {
        val starts = ArrayList<Int>()
        var i = 0
        while (i + 2 < data.size) {
            if (data[i].toInt() == 0 && data[i + 1].toInt() == 0 && data[i + 2].toInt() == 1) {
                starts.add(i + 3)
                i += 3
            } else {
                i++
            }
        }
        return starts.mapIndexed { k, s ->
            var end = if (k + 1 < starts.size) starts[k + 1] - 3 else data.size
            while (end > s && data[end - 1].toInt() == 0) end-- // trailing zero of a 4-byte start code
            data.copyOfRange(s, end)
        }
    }

    /** Drops the emulation prevention bytes (00 00 03 -> 00 00). */
    internal fun unescape(nal: ByteArray): ByteArray {
        val out = java.io.ByteArrayOutputStream(nal.size)
        var zeros = 0
        for (byte in nal) {
            val v = byte.toInt() and 0xFF
            if (zeros >= 2 && v == 3) {
                zeros = 0
                continue
            }
            out.write(v)
            zeros = if (v == 0) zeros + 1 else 0
        }
        return out.toByteArray()
    }

    private class Bits(private val b: ByteArray, private var pos: Int) {
        fun u(n: Int): Int {
            var v = 0
            repeat(n) {
                val bit = (b[pos shr 3].toInt() shr (7 - (pos and 7))) and 1
                v = (v shl 1) or bit
                pos++
            }
            return v
        }

        fun skip(n: Int) {
            pos += n
            if (pos > b.size * 8) throw IndexOutOfBoundsException()
        }

        fun ue(): Int {
            var zeros = 0
            while (u(1) == 0) {
                zeros++
                if (zeros > 31) throw IndexOutOfBoundsException()
            }
            return ((1 shl zeros) - 1) + u(zeros)
        }
    }

    private fun parseSps(nal: ByteArray): HevcSpsInfo {
        val r = Bits(nal, 16) // after the 2-byte NAL header
        r.skip(4) // sps_video_parameter_set_id
        val maxSubLayersMinus1 = r.u(3)
        r.skip(1) // sps_temporal_id_nesting_flag
        // profile_tier_level(1, maxSubLayersMinus1)
        r.skip(2 + 1) // general_profile_space, general_tier_flag
        val profileIdc = r.u(5)
        r.skip(32 + 4 + 43 + 1) // compatibility flags, source flags, constraint flags, inbld/reserved
        r.skip(8) // general_level_idc
        val profilePresent = BooleanArray(maxSubLayersMinus1)
        val levelPresent = BooleanArray(maxSubLayersMinus1)
        for (i in 0 until maxSubLayersMinus1) {
            profilePresent[i] = r.u(1) == 1
            levelPresent[i] = r.u(1) == 1
        }
        if (maxSubLayersMinus1 > 0) for (i in maxSubLayersMinus1 until 8) r.skip(2)
        for (i in 0 until maxSubLayersMinus1) {
            if (profilePresent[i]) r.skip(88)
            if (levelPresent[i]) r.skip(8)
        }
        r.ue() // sps_seq_parameter_set_id
        val chroma = r.ue()
        if (chroma == 3) r.skip(1) // separate_colour_plane_flag
        val width = r.ue()
        val height = r.ue()
        if (r.u(1) == 1) repeat(4) { r.ue() } // conformance window
        val lumaBits = r.ue() + 8
        val chromaBits = r.ue() + 8
        return HevcSpsInfo(profileIdc, chroma, width, height, lumaBits, chromaBits)
    }
}

package com.bionz.looklab

import kotlin.math.pow

/**
 * A Sony set to Adobe RGB writes its JPEGs, and the previews inside its .ARW
 * files, in Adobe RGB without an ICC profile. Only EXIF says so (ColorSpace
 * 0xFFFF "uncalibrated" with InteropIndex "R03"), and so does the DCF name
 * (first character "_", as in _DSC0616.ARW). Android decodes such a JPEG as
 * sRGB, which looks washed out: [toSrgb] converts its pixels.
 */
object AdobeRgb {

    /**
     * Whether a camera file is in Adobe RGB: its EXIF when [head] (start of a
     * TIFF/ARW or JPEG file) says, else its DCF [name]. The previews fetched
     * from the camera have no EXIF, only the name.
     */
    fun isAdobeRgb(head: ByteArray, name: String): Boolean =
        exifSaysAdobeRgb(head) ?: name.substringAfterLast('/').startsWith("_")

    /** true for Adobe RGB, false for sRGB, null when [head] has no such EXIF. */
    fun exifSaysAdobeRgb(head: ByteArray): Boolean? {
        val base = tiffStart(head) ?: return null
        val le = head[base] == 'I'.code.toByte()
        fun u16(at: Int): Int? {
            if (at < 0 || at + 2 > head.size) return null
            val a = head[at].toInt() and 0xFF
            val b = head[at + 1].toInt() and 0xFF
            return if (le) a or (b shl 8) else (a shl 8) or b
        }
        fun u32(at: Int): Int? {
            val lo = u16(if (le) at else at + 2) ?: return null
            val hi = u16(if (le) at + 2 else at) ?: return null
            return (hi shl 16) or lo
        }
        // Offset of the value field of [tag] in the IFD at [ifd], from the TIFF start.
        fun valueOf(ifd: Int, tag: Int): Int? {
            val count = u16(base + ifd) ?: return null
            for (i in 0 until count) {
                val entry = base + ifd + 2 + i * 12
                if (u16(entry) == tag) return entry + 8
            }
            return null
        }
        val ifd0 = u32(base + 4) ?: return null
        val exif = valueOf(ifd0, 0x8769)?.let { u32(it) } ?: return null
        val colorSpace = valueOf(exif, 0xA001)?.let { u16(it) } ?: return null
        if (colorSpace == 1) return false
        if (colorSpace != 0xFFFF) return null
        val interop = valueOf(exif, 0xA005)?.let { u32(it) } ?: return null
        val index = valueOf(interop, 0x0001) ?: return null
        if (index + 3 > head.size) return null
        return if (String(head, index, 3, Charsets.US_ASCII) == "R03") true else null
    }

    /** Start of the TIFF structure: the file itself (ARW), or a JPEG's Exif APP1. */
    private fun tiffStart(head: ByteArray): Int? {
        if (head.size < 8) return null
        if (isTiff(head, 0)) return 0
        if (head[0] != 0xFF.toByte() || head[1] != 0xD8.toByte()) return null
        var p = 2
        while (p + 4 <= head.size && head[p] == 0xFF.toByte()) {
            val marker = head[p + 1].toInt() and 0xFF
            if (marker == 0xDA || marker == 0xD9) return null
            val len = ((head[p + 2].toInt() and 0xFF) shl 8) or (head[p + 3].toInt() and 0xFF)
            if (marker == 0xE1 && p + 10 < head.size &&
                String(head, p + 4, 4, Charsets.US_ASCII) == "Exif" && isTiff(head, p + 10)
            ) {
                return p + 10
            }
            p += 2 + len
        }
        return null
    }

    private fun isTiff(b: ByteArray, at: Int): Boolean =
        at + 8 <= b.size && b[at] == b[at + 1] &&
            (b[at] == 'I'.code.toByte() || b[at] == 'M'.code.toByte())

    // Adobe RGB (1998) code value to linear light: a pure 563/256 power.
    private val adobeToLinear = FloatArray(256) { (it / 255.0).pow(563.0 / 256.0).toFloat() }

    private const val LINEAR_STEPS = 16384

    // Linear light to sRGB code value, sampled finely enough for the shadows.
    private val linearToSrgb = IntArray(LINEAR_STEPS + 1) {
        val l = it.toDouble() / LINEAR_STEPS
        val v = if (l <= 0.0031308) l * 12.92 else 1.055 * l.pow(1 / 2.4) - 0.055
        (v * 255 + 0.5).toInt().coerceIn(0, 255)
    }

    private fun encode(linear: Float): Int =
        linearToSrgb[(linear.coerceIn(0f, 1f) * LINEAR_STEPS + 0.5f).toInt()]

    /**
     * Converts ARGB pixels from Adobe RGB (1998) to sRGB, in place. Both are
     * D65, so the matrix only moves the red and blue primaries and greys stay
     * grey; colours outside sRGB are clipped.
     */
    fun toSrgb(argb: IntArray) {
        for (i in argb.indices) {
            val c = argb[i]
            val r = adobeToLinear[(c ushr 16) and 0xFF]
            val g = adobeToLinear[(c ushr 8) and 0xFF]
            val b = adobeToLinear[c and 0xFF]
            val sr = 1.39829f * r - 0.39829f * g
            val sb = -0.04294f * g + 1.04294f * b
            argb[i] = (c and 0xFF000000.toInt()) or (encode(sr) shl 16) or (encode(g) shl 8) or encode(sb)
        }
    }
}

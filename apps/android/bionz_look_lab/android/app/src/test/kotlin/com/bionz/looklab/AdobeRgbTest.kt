package com.bionz.looklab

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.pow
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Previews and JPEGs from a Sony set to Adobe RGB carry no ICC profile: the
 * app finds the colour space in EXIF (or the DCF name) and converts to sRGB,
 * so they no longer show washed out.
 */
class AdobeRgbTest {

    /** A TIFF header as Sony writes it: IFD0 -> Exif IFD (ColorSpace) -> Interop IFD. */
    private fun tiff(colorSpace: Int, interop: String, order: ByteOrder = ByteOrder.LITTLE_ENDIAN): ByteArray {
        val b = ByteBuffer.allocate(128).order(order)
        val mark = (if (order == ByteOrder.LITTLE_ENDIAN) 'I' else 'M').code.toByte()
        b.put(0, mark).put(1, mark).putShort(2, 42).putInt(4, 8)
        fun ifd(at: Int, tag: Int, type: Int, value: (Int) -> Unit) {
            b.putShort(at, 1).putShort(at + 2, tag.toShort()).putShort(at + 4, type.toShort())
            b.putInt(at + 6, if (type == 2) 4 else 1)
            value(at + 10)
            b.putInt(at + 14, 0)
        }
        ifd(8, 0x8769, 4) { b.putInt(it, 32) }
        // Exif IFD with two entries: ColorSpace and the Interop IFD pointer.
        b.putShort(32, 2)
        b.putShort(34, 0xA001.toShort()).putShort(36, 3).putInt(38, 1).putShort(42, colorSpace.toShort())
        b.putShort(46, 0xA005.toShort()).putShort(48, 4).putInt(50, 1).putInt(54, 64)
        b.putInt(58, 0)
        ifd(64, 0x0001, 2) { at -> interop.toByteArray().forEachIndexed { i, c -> b.put(at + i, c) } }
        return b.array()
    }

    /** The same EXIF inside a JPEG's APP1 segment. */
    private fun jpegWithExif(tiff: ByteArray): ByteArray {
        val app1 = byteArrayOf(0xFF.toByte(), 0xE1.toByte(), 0, (tiff.size + 8).toByte()) +
            "Exif".toByteArray() + byteArrayOf(0, 0) + tiff
        return byteArrayOf(0xFF.toByte(), 0xD8.toByte()) + app1 + byteArrayOf(0xFF.toByte(), 0xDA.toByte())
    }

    @Test
    fun exifTellsAdobeRgbFromSrgb() {
        assertEquals(true, AdobeRgb.exifSaysAdobeRgb(tiff(0xFFFF, "R03")))
        assertEquals(false, AdobeRgb.exifSaysAdobeRgb(tiff(1, "R98")))
        assertEquals(true, AdobeRgb.exifSaysAdobeRgb(tiff(0xFFFF, "R03", ByteOrder.BIG_ENDIAN)))
        assertEquals(true, AdobeRgb.exifSaysAdobeRgb(jpegWithExif(tiff(0xFFFF, "R03"))))
        assertEquals(false, AdobeRgb.exifSaysAdobeRgb(jpegWithExif(tiff(1, "R98"))))
        // An ARW preview or a /preview answer: a bare JPEG, no EXIF.
        assertNull(AdobeRgb.exifSaysAdobeRgb(byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 0xFF.toByte(), 0xDB.toByte(), 0, 4, 0, 0)))
        assertNull(AdobeRgb.exifSaysAdobeRgb(ByteArray(0)))
    }

    @Test
    fun withoutExifTheDcfNameDecides() {
        val bare = ByteArray(16)
        assertTrue(AdobeRgb.isAdobeRgb(bare, "_DSC0616.ARW"))
        assertTrue(AdobeRgb.isAdobeRgb(bare, "_DSC0616.ARW.jpg"))
        assertFalse(AdobeRgb.isAdobeRgb(bare, "DSC00012.ARW"))
        // EXIF wins over the name.
        assertFalse(AdobeRgb.isAdobeRgb(tiff(1, "R98"), "_DSC0616.ARW"))
        assertTrue(AdobeRgb.isAdobeRgb(tiff(0xFFFF, "R03"), "DSC0616.ARW"))
    }

    private fun argb(r: Int, g: Int, b: Int) = (0xFF shl 24) or (r shl 16) or (g shl 8) or b

    private fun srgbByte(linear: Double): Int {
        val l = linear.coerceIn(0.0, 1.0)
        val v = if (l <= 0.0031308) l * 12.92 else 1.055 * l.pow(1 / 2.4) - 0.055
        return (v * 255 + 0.5).toInt()
    }

    @Test
    fun greysStayGrey() {
        val px = IntArray(256) { argb(it, it, it) }
        AdobeRgb.toSrgb(px)
        for (v in 0..255) {
            val c = px[v]
            val r = (c shr 16) and 0xFF
            val g = (c shr 8) and 0xFF
            val b = c and 0xFF
            assertEquals("alpha of $v", 0xFF, c ushr 24)
            assertEquals("grey $v red", g, r)
            assertEquals("grey $v blue", g, b)
            val want = srgbByte((v / 255.0).pow(563.0 / 256.0))
            assertTrue("grey $v: $g, want $want", abs(g - want) <= 1)
        }
    }

    @Test
    fun srgbColoursStoredInAdobeRgbComeBack() {
        // An sRGB colour, written as the camera would in Adobe RGB, then converted.
        val colours = listOf(intArrayOf(200, 60, 40), intArrayOf(40, 120, 200), intArrayOf(230, 200, 60), intArrayOf(90, 160, 80))
        for (s in colours) {
            val lin = s.map { v -> (v / 255.0).let { if (it <= 0.04045) it / 12.92 else ((it + 0.055) / 1.055).pow(2.4) } }
            val adobeLinear = doubleArrayOf(
                (lin[0] + 0.39829 * lin[1]) / 1.39829,
                lin[1],
                (lin[2] + 0.04294 * lin[1]) / 1.04294
            )
            val adobe = adobeLinear.map { (it.pow(256.0 / 563.0) * 255 + 0.5).toInt() }
            val px = intArrayOf(argb(adobe[0], adobe[1], adobe[2]))
            AdobeRgb.toSrgb(px)
            val got = intArrayOf((px[0] shr 16) and 0xFF, (px[0] shr 8) and 0xFF, px[0] and 0xFF)
            for (c in 0..2) {
                assertTrue("${s.toList()} came back as ${got.toList()}", abs(got[c] - s[c]) <= 2)
            }
        }
    }
}

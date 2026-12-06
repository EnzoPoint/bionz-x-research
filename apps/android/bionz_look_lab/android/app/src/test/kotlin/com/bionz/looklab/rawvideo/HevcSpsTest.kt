package com.bionz.looklab.rawvideo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class HevcSpsTest {

    private class BitWriter {
        private val bits = ArrayList<Int>()
        fun u(n: Int, v: Long) {
            for (i in n - 1 downTo 0) bits.add(((v shr i) and 1L).toInt())
        }
        fun ue(v: Int) {
            val x = v + 1
            val len = 32 - Integer.numberOfLeadingZeros(x)
            u(len - 1, 0)
            u(len, x.toLong())
        }
        fun bytes(): ByteArray {
            u(1, 1) // rbsp stop bit
            while (bits.size % 8 != 0) bits.add(0)
            return ByteArray(bits.size / 8) { i ->
                var b = 0
                for (k in 0 until 8) b = (b shl 1) or bits[i * 8 + k]
                b.toByte()
            }
        }
    }

    /** Escapes 00 00 0x (x <= 3) the way an encoder does. */
    private fun escape(rbsp: ByteArray): ByteArray {
        val out = java.io.ByteArrayOutputStream()
        var zeros = 0
        for (b in rbsp) {
            val v = b.toInt() and 0xFF
            if (zeros >= 2 && v <= 3) {
                out.write(3)
                zeros = 0
            }
            out.write(v)
            zeros = if (v == 0) zeros + 1 else 0
        }
        return out.toByteArray()
    }

    private fun sps(profile: Int, lumaBits: Int, chromaBits: Int, subLayers: Int = 0, conformance: Boolean = true): ByteArray {
        val w = BitWriter()
        w.u(1, 0); w.u(6, 33); w.u(6, 0); w.u(3, 1) // NAL header: SPS
        w.u(4, 0) // vps id
        w.u(3, subLayers.toLong())
        w.u(1, 1)
        w.u(2, 0); w.u(1, 0); w.u(5, profile.toLong())
        w.u(32, 1L shl (31 - profile)) // compatibility flag for the profile
        w.u(4, 0b1001)
        w.u(43, 0); w.u(1, 0)
        w.u(8, 120) // level 4
        repeat(subLayers) { w.u(1, 1); w.u(1, 0) }
        if (subLayers > 0) for (i in subLayers until 8) w.u(2, 0)
        repeat(subLayers) { w.u(44, 0); w.u(44, 0) } // 88 bits of sub-layer profile
        w.ue(0) // sps id
        w.ue(1) // 4:2:0
        w.ue(1920)
        w.ue(1088)
        if (conformance) {
            w.u(1, 1); w.ue(0); w.ue(0); w.ue(0); w.ue(4)
        } else {
            w.u(1, 0)
        }
        w.ue(lumaBits - 8)
        w.ue(chromaBits - 8)
        w.u(16, 0) // a few zero bytes, so emulation prevention gets exercised
        return escape(w.bytes())
    }

    private fun csd(vararg nals: ByteArray): ByteArray {
        val out = java.io.ByteArrayOutputStream()
        out.write(byteArrayOf(0, 0, 0, 1, 0x40, 0x01, 0x0C)) // a short VPS-like NAL first
        for (n in nals) {
            out.write(byteArrayOf(0, 0, 0, 1))
            out.write(n)
        }
        out.write(byteArrayOf(0, 0, 0, 1, 0x44, 0x01, 0xC1.toByte())) // PPS-like
        return out.toByteArray()
    }

    @Test
    fun main10IsTenBit() {
        val info = HevcSps.fromAnnexB(csd(sps(2, 10, 10)))
        assertNotNull(info)
        assertEquals(2, info!!.profileIdc)
        assertEquals(1920, info.width)
        assertEquals(1088, info.height)
        assertEquals(10, info.bitDepthLuma)
        assertTrue(info.isTenBit420)
    }

    @Test
    fun mainEightBitIsNotTenBit() {
        val info = HevcSps.fromAnnexB(csd(sps(1, 8, 8, conformance = false)))!!
        assertEquals(8, info.bitDepthLuma)
        assertFalse(info.isTenBit420)
        assertFalse(RawVideoExport.isTrueTenBit(info, 877))
    }

    @Test
    fun subLayersAreSkipped() {
        val info = HevcSps.fromAnnexB(csd(sps(2, 10, 10, subLayers = 2)))!!
        assertEquals(10, info.bitDepthChroma)
        assertEquals(1920, info.width)
    }

    @Test
    fun noSpsGivesNull() {
        assertNull(HevcSps.fromAnnexB(csd()))
        assertNull(HevcSps.fromAnnexB(ByteArray(0)))
    }

    @Test
    fun unescapeDropsPreventionBytes() {
        val e = byteArrayOf(0x11, 0, 0, 3, 1, 0, 0, 3, 0)
        val u = HevcSps.unescape(e)
        assertTrue(u.contentEquals(byteArrayOf(0x11, 0, 0, 1, 0, 0, 0)))
    }
}

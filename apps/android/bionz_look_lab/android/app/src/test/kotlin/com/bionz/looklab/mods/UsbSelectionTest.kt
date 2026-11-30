package com.bionz.looklab.mods

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Interface and endpoint selection, on descriptor fakes. */
class UsbSelectionTest {

    private fun bulk(address: Int) = EndpointInfo(address, EndpointInfo.USB_ENDPOINT_XFER_BULK, 512)
    private fun interrupt(address: Int) = EndpointInfo(address, 3, 8)

    private fun msc(index: Int = 0, protocol: Int = 0x50, endpoints: List<EndpointInfo> = listOf(bulk(0x81), bulk(0x02))) =
        InterfaceInfo(index, index, 0x08, 0x06, protocol, endpoints)

    private fun device(pid: Int, vararg interfaces: InterfaceInfo, vid: Int = 0x054C, name: String = "/dev/bus/usb/001/002") =
        DeviceInfo(name, vid, pid, interfaces.toList())

    @Test
    fun a6400MassStorageSelectsItsBulkPair() {
        // Research map: 1 interface 08/06/50, EP 0x81 bulk IN, EP 0x02 bulk OUT, 512 bytes.
        assertEquals(Selection.Msc(0, 0x81, 0x02), UsbSelection.select(device(0x0CA8, msc())))
        assertEquals(Selection.Msc(0, 0x81, 0x02), UsbSelection.select(device(0x0CA7, msc())))
    }

    @Test
    fun endpointsAreFoundByTypeAndDirectionNotPosition() {
        val shuffled = msc(endpoints = listOf(interrupt(0x83), bulk(0x05), bulk(0x86)))
        assertEquals(Selection.Msc(0, 0x86, 0x05), UsbSelection.select(device(0x0CA8, shuffled)))
    }

    @Test
    fun theMassStorageInterfaceIsPickedAmongOthers() {
        val vendor = InterfaceInfo(0, 0, 0xFF, 0xDB, 0x01, listOf(bulk(0x85), bulk(0x05)))
        assertEquals(Selection.Msc(1, 0x81, 0x02), UsbSelection.select(device(0x0CA8, vendor, msc(index = 1))))
    }

    @Test
    fun serviceUpdaterAndOtherModesAreRefused() {
        for (pid in listOf(0x02A9, 0x0336)) {
            val s = UsbSelection.select(device(pid, msc())) as Selection.Refused
            assertTrue(s.reason, s.reason.contains("service mode"))
        }
        for (pid in listOf(0x033A, 0x03E2)) {
            val s = UsbSelection.select(device(pid, msc())) as Selection.Refused
            assertTrue(s.reason, s.reason.contains("update"))
        }
        val ptp = InterfaceInfo(0, 0, 0x06, 0x01, 0x01, listOf(bulk(0x81), bulk(0x02), interrupt(0x83)))
        val pcRemote = UsbSelection.select(device(0x0CAA, ptp)) as Selection.Refused
        assertTrue(pcRemote.reason, pcRemote.reason.contains("Mass Storage"))
        assertTrue(UsbSelection.select(device(0x0CA8, msc(protocol = 0x01))) is Selection.Refused)
        assertTrue(UsbSelection.select(device(0x0CA8, msc(endpoints = listOf(bulk(0x81))))) is Selection.Refused)
        assertTrue(UsbSelection.select(device(0x0CA8, msc(), vid = 0x1234)) is Selection.Refused)
    }

    @Test
    fun pickPrefersAUsableSonyDevice() {
        assertNull(UsbSelection.pick(listOf(device(0x0001, msc(), vid = 0x18D1))))
        val service = device(0x0336, msc(), name = "/dev/bus/usb/001/003")
        val camera = device(0x0CA8, msc(), name = "/dev/bus/usb/001/009")
        assertEquals(camera, UsbSelection.pick(listOf(service, camera))!!.first)
        assertTrue(UsbSelection.pick(listOf(service))!!.second is Selection.Refused)
    }

    @Test
    fun describeListsInterfaceClasses() {
        val text = device(0x0CA8, msc()).describe()
        assertTrue(text, text.startsWith("054c:0ca8 /dev/bus/usb/001/002"))
        assertTrue(text, text.contains("class 08/06/50, endpoints 81b,02b"))
    }
}

package com.bionz.looklab.mods

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.security.MessageDigest

/**
 * CBW/CSW vectors were packed in Python with PMCA's MscCommandBlockWrapper
 * layout, struct '<4sIIBBB16s' and '<4sIIB', and the CDB of NativeExchange
 * (b'\x7a' + struct.pack('<I', FEATURE) + b'\0' * 7). No USB was used.
 */
class SonyMscTransportTest {

    @Test
    fun commandBlocksMatchPythonPacking() {
        assertEquals("7a2300000000000000000000", MscCommands.DEBUGGER.hex())
        assertEquals("7a0100000000000000000000", MscCommands.MODEL_INFO.hex())
        assertEquals(
            "55534243010000000010000000000c7a230000000000000000000000000000",
            MscBulkOnly.encodeCbw(1, 4096, dataIn = false, cdb = MscCommands.DEBUGGER).hex(),
        )
        assertEquals(
            "55534243020000000010000080000c7a230000000000000000000000000000",
            MscBulkOnly.encodeCbw(2, 4096, dataIn = true, cdb = MscCommands.DEBUGGER).hex(),
        )
        assertEquals(
            "55534243030000002400000080000612000000240000000000000000000000",
            MscBulkOnly.encodeCbw(3, 36, dataIn = true, cdb = MscCommands.INQUIRY).hex(),
        )
        assertEquals(
            "55534243040000001200000080000603000000120000000000000000000000",
            MscBulkOnly.encodeCbw(4, 18, dataIn = true, cdb = MscCommands.REQUEST_SENSE).hex(),
        )
        assertEquals(
            "55534243050000000020000000000c7a010000000000000000000000000000",
            MscBulkOnly.encodeCbw(5, 8192, dataIn = false, cdb = MscCommands.MODEL_INFO).hex(),
        )
        // struct.pack('<IHH8x', 0, 1, 0).ljust(8192, b'\0')
        assertEquals(
            "f7d7aea26b80ca97661fa8293d5edee22ee86766e2c2b9fde637b44b4cd2f3c3",
            MessageDigest.getInstance("SHA-256").digest(MscCommands.MODEL_REQUEST).hex(),
        )
    }

    @Test
    fun gateAdmitsOnlyTheReadOnlyCommands() {
        val c = MscCommands
        val info = DebuggerProtocol.encode(ReadOnlyOp.INFO, 1)
        assertEquals("scsi_test_unit_ready", CommandGate.admit(c.TEST_UNIT_READY, null, 0))
        assertEquals("scsi_inquiry", CommandGate.admit(c.INQUIRY, null, 36))
        assertEquals("scsi_request_sense", CommandGate.admit(c.REQUEST_SENSE, null, 18))
        assertEquals("sony_model_info_request", CommandGate.admit(c.MODEL_INFO, c.MODEL_REQUEST, 0))
        assertEquals("sony_model_info_reply", CommandGate.admit(c.MODEL_INFO, null, 8192))
        assertEquals("debugger_request", CommandGate.admit(c.DEBUGGER, info, 0))
        assertEquals("debugger_reply", CommandGate.admit(c.DEBUGGER, null, 4096))

        val exec = info.copyOf().also { it[6] = 3 }
        val refused = listOf<Triple<ByteArray, ByteArray?, Int>>(
            Triple(byteArrayOf(0x28, 0, 0, 0, 0, 0, 0, 0, 1, 0), null, 512), // READ(10) of the SD card
            Triple(byteArrayOf(0x2A, 0, 0, 0, 0, 0, 0, 0, 1, 0), ByteArray(512), 0), // WRITE(10)
            Triple(byteArrayOf(0x04, 0, 0, 0, 0, 0), null, 0), // FORMAT UNIT
            Triple(c.DEBUGGER, exec, 0), // EXEC frame
            Triple(c.DEBUGGER, ByteArray(4096), 0), // not a frame
            Triple(c.MODEL_INFO, ByteArray(8192).also { it[4] = 2 }, 0), // feature 1, other sub-command
            Triple(c.sonyExt(0), ByteArray(32), 0), // updater feature 0
            Triple(c.sonyExt(4), ByteArray(8192), 0), // ExtBackupCommunicator (power off, registrations)
            Triple(c.sonyExt(7), ByteArray(8192), 0), // NetworkServiceInfo (can delete configuration)
            Triple(c.INQUIRY, null, 255), // other length
        )
        for ((cdb, out, size) in refused) {
            try {
                CommandGate.admit(cdb, out, size)
                fail("admitted ${cdb.hex()}")
            } catch (_: NotImplementedInThisStep) {
            }
        }
    }

    @Test
    fun refusedCommandNeverReachesTheWire() {
        val camera = FakeSonyCamera()
        val bot = MscBulkOnly(camera)
        try {
            bot.transfer(MscCommands.sonyExt(0), ByteArray(32), 0)
            fail("updater command sent")
        } catch (_: NotImplementedInThisStep) {
        }
        assertTrue(camera.cdbs.isEmpty())
    }

    @Test
    fun failedStatusFetchesSense() {
        val camera = FakeSonyCamera(daemon = null)
        val result = MscBulkOnly(camera).transfer(MscCommands.DEBUGGER, DebuggerProtocol.encode(ReadOnlyOp.INFO, 1), 0)
        assertEquals(Sense.ILLEGAL_COMMAND, result.sense)
        assertTrue(result.sense.illegalCommand)
        assertEquals(listOf("7a2300000000000000000000", "030000001200"), camera.cdbs)
    }

    @Test
    fun noCardIsReportedNotThrown() {
        val camera = FakeSonyCamera().also { it.noCard = true }
        val sense = SonyExtTransport(MscBulkOnly(camera), FakeClock()).testUnitReady()
        assertEquals("02/3a/00", sense.toString())
    }

    @Test
    fun stalledDataPhaseClearsHaltAndStillReadsStatus() {
        val camera = FakeSonyCamera().also { it.stallNextDataIn = true }
        try {
            MscBulkOnly(camera).transfer(MscCommands.INQUIRY, null, 36)
            fail("stall with good status accepted")
        } catch (_: MscTransportException) {
        }
        assertEquals(listOf(true), camera.halts)
        // The pipe is back in step: the next command works.
        assertTrue(SonyExtTransport(MscBulkOnly(camera), FakeClock()).inquiry().isSonyCamera)
    }

    @Test
    fun phaseErrorAndForeignStatusStopTheScan() {
        for (setup in listOf<(FakeSonyCamera) -> Unit>({ it.phaseError = true }, { it.tagSkew = 1 })) {
            val camera = FakeSonyCamera().also(setup)
            try {
                MscBulkOnly(camera).transfer(MscCommands.INQUIRY, null, 36)
                fail("bad status accepted")
            } catch (_: MscTransportException) {
            }
        }
    }

    @Test
    fun usesTagZeroLikePmca() {
        val sent = mutableListOf<ByteArray>()
        val camera = FakeSonyCamera()
        val spy = object : BulkPipe by camera {
            override fun bulkOut(data: ByteArray, length: Int, timeoutMs: Int): Int {
                if (length == 31) sent += data.copyOf(31)
                return camera.bulkOut(data, length, timeoutMs)
            }
        }
        val ext = SonyExtTransport(MscBulkOnly(spy), FakeClock())
        ext.inquiry()
        ext.testUnitReady()
        assertEquals(2, sent.size)
        for (cbw in sent) assertArrayEquals(ByteArray(4), cbw.copyOfRange(4, 8))
    }

    @Test
    fun inquiryAndModelInfoParseLikePython() {
        val ext = SonyExtTransport(MscBulkOnly(FakeSonyCamera()), FakeClock())
        assertEquals(InquiryInfo("Sony", "DSC", "1.00"), ext.inquiry())
        val model = ext.modelInfo()
        assertEquals("ILCE-6400", model.model)
        assertEquals("0032858730", model.productCode)
        assertFalse("serial must not be kept", model.toString().contains(FakeSonyCamera.SERIAL_HEX))
        assertFalse(InquiryInfo("Sony", "Storage", "1.00").isSonyCamera)
    }

    @Test
    fun modelInfoIsResentWhileBusyLikePmcaAndItsReplyIsPolled() {
        val busyRequest = FakeSonyCamera().also { it.busyModelRequests = 2 }
        val info = SonyExtTransport(MscBulkOnly(busyRequest), FakeClock()).modelInfo()
        assertEquals("ILCE-6400", info.model)
        assertEquals(2, info.busyRequests)
        // Two busy requests, the accepted one, then the reply read.
        assertEquals(4, busyRequest.cdbs.count { it == MscCommands.MODEL_INFO.hex() })

        val stuck = FakeSonyCamera().also { it.busyModelRequests = Int.MAX_VALUE }
        try {
            SonyExtTransport(MscBulkOnly(stuck), FakeClock()).modelInfo()
            fail("endless busy accepted")
        } catch (_: SonyBusyException) {
        }

        val clock = FakeClock()
        val busyReply = FakeSonyCamera().also { it.busyModelReads = 3 }
        assertEquals("ILCE-6400", SonyExtTransport(MscBulkOnly(busyReply), clock).modelInfo().model)
        assertEquals(listOf(200L, 200L, 200L), clock.sleeps)
        assertEquals(3, SonyExtTransport(MscBulkOnly(FakeSonyCamera().also { it.busyModelReads = 3 }), FakeClock()).modelInfo().busyReplies)
    }

    @Test
    fun debuggerExchangeRetriesBusyEvery20msWithin8s() {
        val clock = FakeClock()
        val camera = FakeSonyCamera().also {
            it.busyDebuggerWrites = 2
            it.busyDebuggerReads = 3
        }
        val ext = SonyExtTransport(MscBulkOnly(camera), clock)
        val reply = DebuggerProtocol.decode(ext.debuggerExchange(DebuggerProtocol.encode(ReadOnlyOp.INFO, 1)), ReadOnlyOp.INFO, 1)
        assertTrue(reply.text().startsWith("A6400_USB_DEBUG_V1"))
        assertEquals(List(5) { 20L }, clock.sleeps)
        assertEquals(listOf(1), camera.daemon!!.ops)

        val stuck = FakeSonyCamera().also { it.busyDebuggerReads = Int.MAX_VALUE }
        val slow = FakeClock()
        try {
            SonyExtTransport(MscBulkOnly(stuck), slow).debuggerExchange(DebuggerProtocol.encode(ReadOnlyOp.INFO, 1))
            fail("endless busy accepted")
        } catch (_: SonyBusyException) {
        }
        assertTrue(slow.now - 1_000 in 8_000L..8_100L)
    }

    @Test
    fun parseModelInfoRejectsBrokenRepliesWithoutAUsbError() {
        val good = FakeSonyCamera.modelReply("ILCE-6400")
        val bad = listOf(
            good.copyOf(15),
            good.copyOf().also { it[0] = 0; it[1] = 0x40 }, // extent too large
            good.copyOf().also { it[16 + 4 + 8 + 4] = 0 }, // empty model name
        )
        for (raw in bad) {
            try {
                SonyExtTransport.parseModelInfo(raw)
                fail("accepted a bad model reply")
            } catch (_: ModelInfoException) {
            }
        }
    }

    @Test
    fun commandAndDirectionWordsAreLoggedNotRequired() {
        // PMCA ignores them; the Mac reads the model on this body that way.
        val other = FakeSonyCamera.modelReply("ILCE-6400").also { it[6] = 0 }
        val info = SonyExtTransport.parseModelInfo(other)
        assertEquals("ILCE-6400", info.model)
        assertTrue(info.header, info.header.endsWith("01000000"))
    }
}

package com.bionz.looklab.mods

import java.nio.ByteBuffer
import java.nio.ByteOrder

/** One claimed bulk IN/OUT endpoint pair (the camera's Mass Storage interface). */
interface BulkPipe {
    /** Bytes sent, or a negative value on stall, error or timeout. */
    fun bulkOut(data: ByteArray, length: Int, timeoutMs: Int): Int

    /** Reads up to [length] bytes into [buffer]: bytes read, or negative on stall, error or timeout. */
    fun bulkIn(buffer: ByteArray, length: Int, timeoutMs: Int): Int

    /** Standard CLEAR_FEATURE(ENDPOINT_HALT) on the IN or the OUT endpoint. */
    fun clearHalt(inEndpoint: Boolean): Boolean
}

/** An opened, claimed interface. [close] releases the interface and the connection. */
interface UsbLink : BulkPipe {
    fun close()
}

interface Clock {
    fun nowMs(): Long
    fun sleepMs(ms: Long)
}

object RealClock : Clock {
    override fun nowMs(): Long = System.nanoTime() / 1_000_000
    override fun sleepMs(ms: Long) = Thread.sleep(ms)
}

/** SCSI sense key / ASC / ASCQ after a failed command (PMCA parseMscSense). */
data class Sense(val key: Int, val asc: Int, val ascq: Int) {
    val ok: Boolean get() = this == OK
    val busy: Boolean get() = this == SONY_BUSY

    /** 05/20/00: nobody registered this command (for 0x7A/0x23: no debugger). */
    val illegalCommand: Boolean get() = this == ILLEGAL_COMMAND

    override fun toString(): String = "%02x/%02x/%02x".format(key, asc, ascq)

    companion object {
        val OK = Sense(0, 0, 0)
        val SONY_BUSY = Sense(0x9, 0x81, 0x81)
        val ILLEGAL_COMMAND = Sense(0x5, 0x20, 0x0)

        fun parse(raw: ByteArray): Sense {
            if (raw.size < 14) throw MscTransportException("Short REQUEST SENSE reply (${raw.size} bytes)")
            return Sense(raw[2].toInt() and 0x0F, raw[12].toInt() and 0xFF, raw[13].toInt() and 0xFF)
        }
    }
}

/** The SCSI commands this step can send, byte for byte. */
object MscCommands {
    val TEST_UNIT_READY = ByteArray(6)
    val INQUIRY = byteArrayOf(0x12, 0, 0, 0, 0x24, 0)
    const val INQUIRY_SIZE = 36

    /** INQUIRY with allocation length [size], as PMCA's MscDevice sends it. */
    fun inquiry(size: Int): ByteArray = byteArrayOf(0x12, 0, 0, 0, size.toByte(), 0)

    /** Sony updater (feature 0): PMCA SonyUpdaterCamera, INIT and QUERY_VERSION only. */
    val UPDATER = sonyExt(0)
    const val UPDATER_REPLY_SIZE = 512
    val UPDATER_INIT = updaterPacket(0x1)
    val UPDATER_QUERY_VERSION = updaterPacket(0x20)

    /** PacketHeader(bodySize=0, protocolVersion=0x100, commandId, responseId=0, sequenceNumber=0, 20 reserved). */
    private fun updaterPacket(command: Int): ByteArray = ByteBuffer.allocate(32).order(ByteOrder.LITTLE_ENDIAN)
        .putInt(0).putShort(0x100.toShort()).putShort(command.toShort()).putShort(0).putShort(0).array()
    val REQUEST_SENSE = byteArrayOf(0x03, 0, 0, 0, 0x12, 0)
    const val SENSE_SIZE = 18

    /** Sony external command: opcode 0x7A, little-endian feature, 7 zero bytes (12 bytes). */
    fun sonyExt(feature: Int): ByteArray =
        ByteBuffer.allocate(12).order(ByteOrder.LITTLE_ENDIAN).put(0x7A.toByte()).putInt(feature).array()

    val DEBUGGER = sonyExt(DebuggerProtocol.FEATURE)

    /** DevInfoSender GetModelInfo: feature 1, sub-command 1 (E0509, E0669). */
    val MODEL_INFO = sonyExt(1)
    const val MODEL_INFO_SIZE = 8192

    /** ExtCmdHeader(dataSize=0, cmd=1, direction=0) padded to 8192, as in a6400a_native_readonly.py. */
    val MODEL_REQUEST: ByteArray =
        ByteBuffer.allocate(MODEL_INFO_SIZE).order(ByteOrder.LITTLE_ENDIAN).putInt(0).putShort(1.toShort()).array()
}

/**
 * The allowlist every USB command passes before any I/O, like admit_request()
 * in tools/research/a6400a_native_readonly.py, plus the debugger frames.
 * Debugger requests must also pass [DebuggerProtocol.isReadOnlyRequest].
 */
object CommandGate {
    /**
     * [session] says what this pipe may carry beyond the read-only commands:
     * the Mac's read-only shell commands (scan), its write templates
     * (install), MEM reads inside an allow-list.
     */
    fun admit(cdb: ByteArray, dataOut: ByteArray?, readSize: Int, session: GateSession = GateSession.READ_ONLY): String {
        val c = MscCommands
        return when {
            cdb.contentEquals(c.TEST_UNIT_READY) && dataOut == null && readSize == 0 -> "scsi_test_unit_ready"
            cdb.size == 6 && cdb.contentEquals(c.inquiry(readSize)) && dataOut == null && readSize in 5..255 -> "scsi_inquiry"
            cdb.contentEquals(c.UPDATER) && dataOut != null && readSize == 0 &&
                (dataOut.contentEquals(c.UPDATER_INIT) || dataOut.contentEquals(c.UPDATER_QUERY_VERSION)) -> "sony_updater_request"
            cdb.contentEquals(c.UPDATER) && dataOut == null && readSize == c.UPDATER_REPLY_SIZE -> "sony_updater_reply"
            cdb.contentEquals(c.REQUEST_SENSE) && dataOut == null && readSize == c.SENSE_SIZE -> "scsi_request_sense"
            cdb.contentEquals(c.MODEL_INFO) && dataOut != null && readSize == 0 &&
                dataOut.contentEquals(c.MODEL_REQUEST) -> "sony_model_info_request"
            cdb.contentEquals(c.MODEL_INFO) && dataOut == null && readSize == c.MODEL_INFO_SIZE -> "sony_model_info_reply"
            cdb.contentEquals(c.DEBUGGER) && dataOut != null && readSize == 0 &&
                DebuggerProtocol.isReadOnlyRequest(dataOut) -> "debugger_request"
            cdb.contentEquals(c.DEBUGGER) && dataOut != null && readSize == 0 &&
                DebuggerProtocol.isAllowedMemoryRequest(dataOut, session.memory) -> "debugger_memory_read"
            cdb.contentEquals(c.DEBUGGER) && dataOut != null && readSize == 0 && execAllowed(dataOut, session) -> "debugger_exec_request"
            cdb.contentEquals(c.DEBUGGER) && dataOut == null && readSize == DebuggerProtocol.FRAME_SIZE -> "debugger_reply"
            else -> throw NotImplementedInThisStep("USB command ${cdb.hex()} is outside the allowlist")
        }
    }

    private fun execAllowed(frame: ByteArray, session: GateSession): Boolean = when (DebuggerProtocol.execKind(frame)) {
        ExecTemplates.Kind.READ_ONLY -> session.readOnlyExec || session.writes
        ExecTemplates.Kind.WRITE -> session.writes
        null -> false
    }
}

class MscResult(val sense: Sense, val data: ByteArray?)

/** USB-level failure: the exchange cannot go on (unplug and replug the camera). */
class MscTransportException(message: String) : RuntimeException(message)

/** The camera refused a command with this sense. */
class MscCommandException(val sense: Sense, what: String) :
    RuntimeException("$what failed: sense $sense")

class SonyBusyException(message: String) : RuntimeException(message)

/**
 * USB Mass Storage Bulk-Only Transport, as PMCA's MscBbbDriver does it:
 * 31-byte CBW, optional data phase, 13-byte CSW, REQUEST SENSE after a failed
 * status, CLEAR_FEATURE(HALT) after a stalled data phase. No reset recovery:
 * a phase error stops the scan instead of resetting the camera's USB function.
 */
class MscBulkOnly(
    private val pipe: BulkPipe,
    private val timeoutMs: Int = 5000,
    private val log: (String) -> Unit = {},
    private val onCommand: (String) -> Unit = {},
    /** What this pipe may carry beyond read-only commands (see [GateSession]). */
    private val session: GateSession = GateSession.READ_ONLY,
) {
    fun transfer(cdb: ByteArray, dataOut: ByteArray?, readSize: Int): MscResult {
        val result = exchange(cdb, dataOut, readSize, failOnError = false)
        log("${cdb.hex()} -> sense ${result.sense}" + (result.data?.let { ", ${it.size} bytes in" } ?: ""))
        return result
    }

    /** Every command block, REQUEST SENSE included, passes [CommandGate] first. */
    private fun exchange(cdb: ByteArray, dataOut: ByteArray?, readSize: Int, failOnError: Boolean): MscResult {
        onCommand(CommandGate.admit(cdb, dataOut, readSize, session))
        val length = dataOut?.size ?: readSize
        val cbw = encodeCbw(CBW_TAG, length, dataIn = dataOut == null && readSize > 0, cdb = cdb)
        if (pipe.bulkOut(cbw, cbw.size, timeoutMs) != cbw.size) {
            throw MscTransportException("Command block not accepted by the camera")
        }
        var stalled = false
        var data: ByteArray? = null
        if (dataOut != null && dataOut.isNotEmpty()) {
            val sent = pipe.bulkOut(dataOut, dataOut.size, timeoutMs)
            if (sent != dataOut.size) {
                stalled = true
                if (sent < 0) pipe.clearHalt(inEndpoint = false)
            }
        } else if (readSize > 0) {
            val buffer = ByteArray(readSize)
            val got = pipe.bulkIn(buffer, readSize, timeoutMs)
            if (got < 0) {
                stalled = true
                pipe.clearHalt(inEndpoint = true)
            } else {
                data = buffer.copyOf(got)
            }
        }
        val status = readCsw()
        val sense = when (status) {
            0 -> Sense.OK
            1 -> if (failOnError) throw MscTransportException("REQUEST SENSE itself failed") else requestSense()
            else -> throw MscTransportException("Mass Storage phase error (status $status)")
        }
        if (stalled && sense.ok) throw MscTransportException("Data phase stalled with a good status")
        return MscResult(sense, data)
    }

    private fun requestSense(): Sense {
        val result = exchange(MscCommands.REQUEST_SENSE, null, MscCommands.SENSE_SIZE, failOnError = true)
        return Sense.parse(result.data ?: ByteArray(0))
    }

    private fun readCsw(): Int {
        val csw = ByteArray(CSW_SIZE)
        var got = pipe.bulkIn(csw, CSW_SIZE, timeoutMs)
        if (got < 0) {
            // Bulk-Only spec: clear a stalled IN pipe and try the status once more.
            pipe.clearHalt(inEndpoint = true)
            got = pipe.bulkIn(csw, CSW_SIZE, timeoutMs)
        }
        if (got != CSW_SIZE) throw MscTransportException("No command status from the camera ($got bytes)")
        val b = ByteBuffer.wrap(csw).order(ByteOrder.LITTLE_ENDIAN)
        val signature = b.int
        val tag = b.int.toLong() and 0xFFFFFFFFL
        b.int // residue
        val status = b.get().toInt() and 0xFF
        if (signature != CSW_SIGNATURE) throw MscTransportException("Wrong command status signature")
        if (tag != CBW_TAG) throw MscTransportException("Command status for another command (tag $tag)")
        return status
    }

    companion object {
        const val CBW_SIZE = 31
        const val CSW_SIZE = 13
        const val CBW_SIGNATURE = 0x43425355 // "USBC"
        const val CSW_SIGNATURE = 0x53425355 // "USBS"

        /** PMCA always sends tag 0 and the camera answers it; the CSW must echo it. */
        const val CBW_TAG = 0L

        /** PMCA MscCommandBlockWrapper: signature, tag, length, flags, LUN 0, CB length, CB[16]. */
        fun encodeCbw(tag: Long, dataLength: Int, dataIn: Boolean, cdb: ByteArray): ByteArray {
            require(cdb.size in 1..16) { "Command block must be 1..16 bytes" }
            return ByteBuffer.allocate(CBW_SIZE).order(ByteOrder.LITTLE_ENDIAN)
                .putInt(CBW_SIGNATURE)
                .putInt(tag.toInt())
                .putInt(dataLength)
                .put(if (dataIn) 0x80.toByte() else 0.toByte())
                .put(0.toByte())
                .put(cdb.size.toByte())
                .put(cdb)
                .array()
        }
    }
}

data class InquiryInfo(val vendor: String, val product: String, val revision: String) {
    /** What PMCA's isSonyMscCamera() checks: "Sony" and "DSC" (or "Camcorder"). */
    val isSonyCamera: Boolean get() = vendor == "Sony" && (product == "DSC" || product == "Camcorder")
}

/**
 * Model and product code; the serial number in the same reply is never
 * kept. [header] is the reply's first 8 bytes (size, command, direction),
 * for the log.
 */
data class ModelInfo(
    val model: String,
    val productCode: String,
    val header: String = "",
    val busyRequests: Int = 0,
    val busyReplies: Int = 0,
)

/** The model-info reply could not be read; the scan goes on without the model. */
class ModelInfoException(message: String) : RuntimeException(message)

/**
 * Sony external commands over Mass Storage: the identity reads of the Mac's
 * detect_msc_camera() and the frame exchange of NativeExchange in
 * tools/camera_debugger.py.
 */
class SonyExtTransport(
    private val bot: MscBulkOnly,
    private val clock: Clock = RealClock,
) {
    /** TEST UNIT READY, as PMCA sends on open. A not-ready sense (no SD card) is not an error. */
    fun testUnitReady(): Sense = bot.transfer(MscCommands.TEST_UNIT_READY, null, 0).sense

    fun inquiry(): InquiryInfo {
        val result = bot.transfer(MscCommands.INQUIRY, null, MscCommands.INQUIRY_SIZE)
        if (!result.sense.ok) throw MscCommandException(result.sense, "INQUIRY")
        return parseInquiry(result.data ?: ByteArray(0))
    }

    /**
     * GetModelInfo as PMCA's SonyExtCmdCamera does it, which works on the
     * ILCE-6400 from the Mac: the request is sent again while the camera
     * answers BUSY, then the reply is read, retried while BUSY, all within
     * one 8-second budget. The serial number in the reply is never kept.
     */
    fun modelInfo(): ModelInfo {
        val deadline = clock.nowMs() + IDENTITY_BUDGET_MS
        var busyRequests = 0
        while (true) {
            if (clock.nowMs() >= deadline) {
                throw SonyBusyException("Sony model info request stayed busy ($busyRequests times in 8 s)")
            }
            val request = bot.transfer(MscCommands.MODEL_INFO, MscCommands.MODEL_REQUEST, 0)
            if (request.sense.busy) {
                busyRequests++
                clock.sleepMs(20)
                continue
            }
            if (!request.sense.ok) throw MscCommandException(request.sense, "Sony model info request")
            break
        }
        var busyReplies = 0
        while (true) {
            if (clock.nowMs() >= deadline) {
                throw SonyBusyException("Sony model info reply stayed busy ($busyReplies times in 8 s)")
            }
            val reply = bot.transfer(MscCommands.MODEL_INFO, null, MscCommands.MODEL_INFO_SIZE)
            if (reply.sense.busy) {
                busyReplies++
                clock.sleepMs(minOf(200L, maxOf(0L, deadline - clock.nowMs())))
                continue
            }
            if (!reply.sense.ok) throw MscCommandException(reply.sense, "Sony model info reply")
            return parseModelInfo(reply.data ?: ByteArray(0)).copy(busyRequests = busyRequests, busyReplies = busyReplies)
        }
    }

    /**
     * NativeExchange: send the 4096-byte frame, then read the 4096-byte reply,
     * each phase retried while the camera answers BUSY, within 8 seconds.
     */
    fun debuggerExchange(frame: ByteArray): ByteArray {
        val deadline = clock.nowMs() + DEBUGGER_BUDGET_MS
        untilNotBusy(deadline, "Debugger request") { bot.transfer(MscCommands.DEBUGGER, frame, 0) }
        val reply = untilNotBusy(deadline, "Debugger reply") {
            bot.transfer(MscCommands.DEBUGGER, null, DebuggerProtocol.FRAME_SIZE)
        }
        return reply.data ?: ByteArray(0)
    }

    /**
     * PMCA's sendSonyExtCommand(): the request is resent while BUSY, then the
     * reply is read, retried while BUSY, in one 8-second budget.
     */
    fun retryWhileBusy(cdb: ByteArray, out: ByteArray, readSize: Int, what: String): ByteArray {
        val deadline = clock.nowMs() + DEBUGGER_BUDGET_MS
        untilNotBusy(deadline, "$what request") { bot.transfer(cdb, out, 0) }
        return untilNotBusy(deadline, "$what reply") { bot.transfer(cdb, null, readSize) }.data ?: ByteArray(0)
    }

    private fun untilNotBusy(deadline: Long, what: String, send: () -> MscResult): MscResult {
        while (true) {
            if (clock.nowMs() >= deadline) throw SonyBusyException("Sony USB command stayed busy; no mode switch attempted")
            val result = send()
            if (result.sense.busy) {
                clock.sleepMs(20)
                continue
            }
            if (!result.sense.ok) throw MscCommandException(result.sense, what)
            return result
        }
    }

    companion object {
        const val IDENTITY_BUDGET_MS = 8000L
        const val DEBUGGER_BUDGET_MS = 8000L

        fun parseInquiry(raw: ByteArray): InquiryInfo {
            if (raw.size < 36) throw MscTransportException("Short INQUIRY reply (${raw.size} bytes)")
            fun field(from: Int, to: Int) =
                raw.copyOfRange(from, to).toString(Charsets.ISO_8859_1).trimEnd(' ', '\u0000')
            return InquiryInfo(field(8, 16), field(16, 32), field(32, 36))
        }

        /**
         * Port of parse_model_info() without the expected-model check. Like
         * PMCA, the reply's command and direction words are not required to
         * be 1/1 (E0509 saw 1/1 on the a6400A); they go to [ModelInfo.header].
         */
        fun parseModelInfo(raw: ByteArray): ModelInfo {
            if (raw.size < 16) throw ModelInfoException("Short model-info reply (${raw.size} bytes)")
            val header = raw.copyOf(8).hex()
            val b = ByteBuffer.wrap(raw).order(ByteOrder.LITTLE_ENDIAN)
            val size = b.int.toLong() and 0xFFFFFFFFL
            if (size !in 13..(MscCommands.MODEL_INFO_SIZE - 16).toLong() || size + 16 > raw.size) {
                throw ModelInfoException("Invalid model-info payload extent (header $header)")
            }
            val payload = raw.copyOfRange(16, 16 + size.toInt())
            val plistSize = ByteBuffer.wrap(payload).order(ByteOrder.LITTLE_ENDIAN).int.toLong() and 0xFFFFFFFFL
            var offset = 4L + plistSize + 4
            if (offset >= payload.size) throw ModelInfoException("Truncated model-info metadata (header $header)")
            val modelSize = payload[offset.toInt()].toInt() and 0xFF
            offset += 1
            if (modelSize == 0 || offset + modelSize + 5 + 4 > payload.size) {
                throw ModelInfoException("Truncated model-info identity (header $header)")
            }
            val start = offset.toInt()
            val model = payload.copyOfRange(start, start + modelSize).toString(Charsets.US_ASCII)
            val code = payload.copyOfRange(start + modelSize, start + modelSize + 5).hex()
            return ModelInfo(model, code, header)
        }
    }
}

package com.bionz.looklab.mods

import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Frame format of the bionz-x-research native USB debugger, ported from
 * tools/camera_debugger.py (encode/decode) and tools/native_camera/a6400_usb_debugd.c.
 *
 * Every request and every reply is one 4096-byte frame: a 32-byte little-endian
 * header (struct '<IHHIiIIII') followed by up to 4064 payload bytes, zero padded.
 *
 *   offset size field
 *        0    4 magic      0x44343641 ("A64D")
 *        4    2 version    1
 *        6    2 op
 *        8    4 request id (echoed by the camera)
 *       12    4 status     signed; negative errno on failure (reply only)
 *       16    4 length     payload bytes
 *       20    4 flags      bit 0 truncated, bit 1 timed out (reply only)
 *       24    4 arg0
 *       28    4 arg1
 */
object DebuggerProtocol {
    const val MAGIC = 0x44343641
    const val VERSION = 1
    const val HEADER_SIZE = 32
    const val FRAME_SIZE = 4096
    const val MAX_DATA = FRAME_SIZE - HEADER_SIZE

    /** Sony external-command feature the daemon registers (opcode 0x7A). */
    const val FEATURE = 0x23

    const val FLAG_TRUNCATED = 1
    const val FLAG_TIMED_OUT = 2

    private const val U32_MAX = 0xFFFFFFFFL

    /** Builds one request frame. Only [ReadOnlyOp] values can be encoded. */
    fun encode(
        op: ReadOnlyOp,
        requestId: Long,
        payload: ByteArray = ByteArray(0),
        arg0: Long = 0,
        arg1: Long = 0,
    ): ByteArray = encodeRaw(op.code, requestId, payload, arg0, arg1)

    /** EXEC frame (op 3) of one allow-listed command, for install sessions. */
    fun encodeExec(requestId: Long, command: ExecCommand): ByteArray =
        encodeRaw(OP_EXEC, requestId, command.text.toByteArray(Charsets.US_ASCII), 0, 0)

    private fun encodeRaw(opCode: Int, requestId: Long, payload: ByteArray, arg0: Long, arg1: Long): ByteArray {
        require(requestId in 0..U32_MAX) { "Request ID outside wire range" }
        require(payload.size <= MAX_DATA) { "Payload outside wire range" }
        require(arg0 in 0..U32_MAX && arg1 in 0..U32_MAX) { "Argument outside wire range" }
        val frame = ByteArray(FRAME_SIZE)
        ByteBuffer.wrap(frame).order(ByteOrder.LITTLE_ENDIAN).apply {
            putInt(MAGIC)
            putShort(VERSION.toShort())
            putShort(opCode.toShort())
            putInt(requestId.toInt())
            putInt(0) // status
            putInt(payload.size)
            putInt(0) // flags
            putInt(arg0.toInt())
            putInt(arg1.toInt())
            put(payload)
        }
        return frame
    }

    /**
     * Checks a reply against the request it answers, like decode() in
     * camera_debugger.py: exact frame size, same magic/version/op/id, sane
     * length and only the two known flag bits.
     */
    fun decode(raw: ByteArray, op: ReadOnlyOp, requestId: Long): DebuggerReply = decodeRaw(raw, op.code, requestId)

    fun decodeExec(raw: ByteArray, requestId: Long): DebuggerReply = decodeRaw(raw, OP_EXEC, requestId)

    private fun decodeRaw(raw: ByteArray, opCode: Int, requestId: Long): DebuggerReply {
        if (raw.size != FRAME_SIZE) {
            throw DebuggerProtocolException("Expected $FRAME_SIZE response bytes, received ${raw.size}")
        }
        val header = parseHeader(raw)
        if (header.magic != MAGIC || header.version != VERSION ||
            header.op != opCode || header.requestId != requestId
        ) {
            throw DebuggerProtocolException("Wrong protocol, version, operation, or request ID")
        }
        if (header.length > MAX_DATA || header.flags and 3L.inv() != 0L) {
            throw DebuggerProtocolException("Invalid response length or flags")
        }
        val payload = raw.copyOfRange(HEADER_SIZE, HEADER_SIZE + header.length.toInt())
        return DebuggerReply(header.status, header.flags.toInt(), payload, header.arg0, header.arg1)
    }

    /**
     * True when [frame] is a request this step is allowed to send: right size,
     * magic and version, an op from [ReadOnlyOp], zero status and flags. The
     * USB layer checks every outgoing debugger frame with this.
     */
    fun isReadOnlyRequest(frame: ByteArray): Boolean {
        if (frame.size != FRAME_SIZE) return false
        val header = parseHeader(frame)
        return header.magic == MAGIC &&
            header.version == VERSION &&
            ReadOnlyOp.fromCode(header.op) != null &&
            header.status == 0 &&
            header.flags == 0L &&
            header.length <= MAX_DATA
    }

    /**
     * True when [frame] is an EXEC request whose command is exactly one of
     * [ExecTemplates]: the install session's only write. The USB gate admits
     * it only for a session opened for writing.
     */
    fun isInstallRequest(frame: ByteArray): Boolean {
        if (frame.size != FRAME_SIZE) return false
        val header = parseHeader(frame)
        if (header.magic != MAGIC || header.version != VERSION || header.op != OP_EXEC ||
            header.status != 0 || header.flags != 0L || header.length !in 1L until MAX_DATA.toLong()
        ) {
            return false
        }
        val payload = frame.copyOfRange(HEADER_SIZE, HEADER_SIZE + header.length.toInt())
        if (payload.any { it.toInt() == 0 }) return false
        return ExecTemplates.recognize(payload.toString(Charsets.US_ASCII))
    }

    private const val OP_EXEC = 3

    private class Header(
        val magic: Int,
        val version: Int,
        val op: Int,
        val requestId: Long,
        val status: Int,
        val length: Long,
        val flags: Long,
        val arg0: Long,
        val arg1: Long,
    )

    private fun parseHeader(raw: ByteArray): Header {
        val b = ByteBuffer.wrap(raw, 0, HEADER_SIZE).order(ByteOrder.LITTLE_ENDIAN)
        return Header(
            magic = b.int,
            version = b.short.toInt() and 0xFFFF,
            op = b.short.toInt() and 0xFFFF,
            requestId = b.int.toLong() and U32_MAX,
            status = b.int,
            length = b.int.toLong() and U32_MAX,
            flags = b.int.toLong() and U32_MAX,
            arg0 = b.int.toLong() and U32_MAX,
            arg1 = b.int.toLong() and U32_MAX,
        )
    }
}

/**
 * The only debugger operations this step sends. None of them changes the
 * camera: INFO and USB_STATE return text built by the daemon, PS lists
 * /proc/<pid>/comm, READ is an O_RDONLY pread of one file.
 */
enum class ReadOnlyOp(val code: Int) {
    INFO(1),
    READ(2),
    PS(6),
    USB_STATE(8);

    companion object {
        fun fromCode(code: Int): ReadOnlyOp? = entries.firstOrNull { it.code == code }
    }
}

/**
 * Protocol operations this step deliberately does not implement, with the
 * reason. Asking for one throws [NotImplementedInThisStep] before any USB I/O.
 */
object RefusedOps {
    val reasons: Map<Int, String> = mapOf(
        3 to "EXEC runs a root shell command on the camera",
        4 to "MEM attaches ptrace to a camera process (stops a thread)",
        7 to "THREADS is not needed for detection",
        9 to "RECOVER unloads kernel modules on the camera",
        10 to "DMESG is not needed for detection",
        11 to "RING_DUMP reads the klog ring through /dev/mem",
        12 to "RING_INFO reads the klog ring through /dev/mem",
        13 to "PING is not implemented by the v1 daemon; INFO is used instead",
        255 to "STOP ends the debugger process",
    )

    fun refuse(code: Int): Nothing =
        throw NotImplementedInThisStep(reasons[code] ?: "Operation $code is not implemented")
}

class DebuggerReply(
    val status: Int,
    val flags: Int,
    val payload: ByteArray,
    val arg0: Long,
    val arg1: Long,
) {
    val truncated: Boolean get() = flags and DebuggerProtocol.FLAG_TRUNCATED != 0
    fun text(): String = payload.toString(Charsets.UTF_8)
}

class DebuggerProtocolException(message: String) : RuntimeException(message)

/** The daemon answered with a negative errno (for example -2, file not found). */
class DebuggerStatusException(val status: Int, val payload: ByteArray) :
    RuntimeException("Camera error $status: ${payload.toString(Charsets.UTF_8)}")

/** A write, exec or memory operation: refused on purpose in this read-only step. */
class NotImplementedInThisStep(reason: String) :
    UnsupportedOperationException("Not implemented in this read-only step: $reason")

internal fun ByteArray.hex(): String = joinToString("") { "%02x".format(it.toInt() and 0xFF) }

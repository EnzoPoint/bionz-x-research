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

    /** EXEC frame (op 3) of one allow-listed command. */
    fun encodeExec(requestId: Long, command: ExecCommand): ByteArray =
        encodeRaw(OP_EXEC, requestId, command.text.toByteArray(Charsets.US_ASCII), 0, 0)

    /** MEM frame (op 4), a ptrace READ: payload u32 size, arg0 pid, arg1 address (camera_debugger.memory()). */
    fun encodeMemory(requestId: Long, pid: Int, address: Long, size: Int): ByteArray =
        encodeRaw(OP_MEM, requestId, ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(size).array(), pid.toLong(), address)

    fun decodeMemory(raw: ByteArray, requestId: Long): DebuggerReply = decodeRaw(raw, OP_MEM, requestId)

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
        if (!(header.magic == MAGIC &&
                header.version == VERSION &&
                ReadOnlyOp.fromCode(header.op) != null &&
                header.status == 0 &&
                header.flags == 0L &&
                header.length <= MAX_DATA)
        ) {
            return false
        }
        if (header.op != ReadOnlyOp.READ.code) return true
        // A READ names its file: only the allow-listed ones pass the gate, each within its range.
        val path = frame.copyOfRange(HEADER_SIZE, HEADER_SIZE + header.length.toInt()).toString(Charsets.UTF_8)
        return ReadablePaths.isAllowed(path) && ReadablePaths.allowsRange(path, header.arg0, header.arg1)
    }

    /**
     * The template class of an EXEC request whose command is exactly one of
     * [ExecTemplates], or null for any other frame.
     */
    fun execKind(frame: ByteArray): ExecTemplates.Kind? {
        if (frame.size != FRAME_SIZE) return null
        val header = parseHeader(frame)
        if (header.magic != MAGIC || header.version != VERSION || header.op != OP_EXEC ||
            header.status != 0 || header.flags != 0L || header.length !in 1L until MAX_DATA.toLong()
        ) {
            return null
        }
        val payload = frame.copyOfRange(HEADER_SIZE, HEADER_SIZE + header.length.toInt())
        if (payload.any { it.toInt() == 0 }) return null
        return ExecTemplates.recognize(payload.toString(Charsets.US_ASCII))
    }

    /** True for a MEM read request whose (pid, address, size) is on [allowed]. */
    fun isAllowedMemoryRequest(frame: ByteArray, allowed: MemAllowList?): Boolean {
        if (allowed == null || frame.size != FRAME_SIZE) return false
        val header = parseHeader(frame)
        if (header.magic != MAGIC || header.version != VERSION || header.op != OP_MEM ||
            header.status != 0 || header.flags != 0L || header.length != 4L
        ) {
            return false
        }
        val size = ByteBuffer.wrap(frame, HEADER_SIZE, 4).order(ByteOrder.LITTLE_ENDIAN).int
        return allowed.contains(header.arg0.toInt(), header.arg1, size)
    }

    private const val OP_EXEC = 3
    private const val OP_MEM = 4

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
 * The read-only debugger operations the Mac sends in detect_camera() and
 * execute_install(). None of them changes the camera: INFO returns text
 * built by the daemon, PS lists /proc/<pid>/comm, READ is an O_RDONLY pread
 * of one allow-listed file ([ReadablePaths]).
 */
enum class ReadOnlyOp(val code: Int) {
    INFO(1),
    READ(2),
    PS(6),

    /** Transport check; the installed v1 daemon answers -38, the Mac then sends INFO. */
    PING(13);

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
        4 to "MEM outside the hook ranges the Mac reads (ptrace read; never a write)",
        7 to "THREADS is not needed for detection",
        8 to "USB_STATE reads the klog ring through /dev/mem on protocol 2; the Mac does not send it",
        9 to "RECOVER unloads kernel modules on the camera",
        10 to "DMESG is not needed for detection",
        11 to "RING_DUMP reads the klog ring through /dev/mem",
        12 to "RING_INFO reads the klog ring through /dev/mem",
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

/**
 * The only process-memory reads a session may make: the (pid, address, size)
 * ranges the Mac reads, added as the session learns them (the hook addresses
 * of the camera's layout plus its view bias; after a hot reload, the reloaded
 * code or its hook targets). MEM is a ptrace read; there is no memory write.
 */
/**
 * Where a MEM (ptrace) read may go, set from what this session read, not by
 * the code that asks for the read: the pid of the im.elf the session found
 * (PS then /proc/<pid>/comm), at most [MAX_READ] bytes (the largest hook),
 * inside a file-backed mapping of /proc/<pid>/maps read in this session (the
 * libraries the hooks patch; never a /dev mapping), or inside a mod
 * hot-reloaded in this session.
 * Anything else is refused at the USB gate and in [DebuggerClient.memory].
 */
class MemAllowList {
    @Volatile
    private var pid: Int? = null
    private val ranges = mutableListOf<LongRange>()

    /** im.elf as detected in this session, and its file-backed mappings from [maps]. */
    @Synchronized
    fun target(pid: Int, maps: String) {
        this.pid = pid
        ranges.clear()
        for (line in maps.lines()) {
            val parts = line.trim().split(Regex("\\s+"))
            val path = parts.getOrNull(5) ?: continue
            // A file, not a device im.elf mapped (/dev/mem, /dev/stream): those are never read.
            if (!path.startsWith("/") || path.startsWith("/dev/")) continue
            val (lo, hi) = parts[0].split('-').mapNotNull { it.toLongOrNull(16) }.takeIf { it.size == 2 } ?: continue
            if (hi > lo) ranges += lo until hi
        }
    }

    /** A mod hot-reloaded in this session: its code at [base], [size] bytes. */
    @Synchronized
    fun reloaded(base: Long, size: Long) {
        val lo = base and 0xFFFFFFFEL
        if (size > 0) ranges += lo until (lo + size + 1)
    }

    @Synchronized
    fun contains(pid: Int, address: Long, size: Int): Boolean {
        if (pid != this.pid || size !in 1..MAX_READ || address < 0 || address + size > 0x1_0000_0000L) return false
        val last = address + size - 1
        return ranges.any { address >= it.first && last <= it.last }
    }

    companion object {
        /** The largest hook the Mac reads (16 bytes; SMOD patches are at most 16 too). */
        const val MAX_READ = 16
    }
}

/** What one USB session may send beyond the read-only ops. */
class GateSession(
    /** Write templates (install session). */
    val writes: Boolean = false,
    /** The Mac's read-only shell commands (detection). */
    val readOnlyExec: Boolean = false,
    /** MEM reads, only within this allow-list. */
    val memory: MemAllowList? = null,
) {
    companion object {
        val READ_ONLY = GateSession()
        fun scan(memory: MemAllowList) = GateSession(readOnlyExec = true, memory = memory)
        fun install(memory: MemAllowList) = GateSession(writes = true, readOnlyExec = true, memory = memory)
    }
}

package com.bionz.looklab.mods

import java.io.ByteArrayOutputStream

/**
 * Read-only client of the native USB debugger, the Kotlin side of the
 * Debugger class in tools/camera_debugger.py. [exchange] sends one 4096-byte
 * request frame and returns the 4096-byte reply.
 */
class DebuggerClient(
    private val exchange: (ByteArray) -> ByteArray,
    private val log: (String) -> Unit = {},
    /** What this client may send beyond read-only ops (see [GateSession]). */
    private val session: GateSession = GateSession.READ_ONLY,
) {

    private var sequence = 0L

    fun request(
        op: ReadOnlyOp,
        payload: ByteArray = ByteArray(0),
        arg0: Long = 0,
        arg1: Long = 0,
    ): DebuggerReply {
        sequence = (sequence + 1) and 0xFFFFFFFFL
        val id = sequence
        val reply = DebuggerProtocol.decode(
            exchange(DebuggerProtocol.encode(op, id, payload, arg0, arg1)),
            op,
            id,
        )
        log(
            "debugger $op id=$id -> status ${reply.status}, ${reply.payload.size} bytes" +
                if (reply.truncated) ", truncated" else "",
        )
        if (reply.status < 0) throw DebuggerStatusException(reply.status, reply.payload)
        return reply
    }

    /** OP_INFO: daemon banner, pid, uid, protocol and limits. */
    fun info(): String = request(ReadOnlyOp.INFO).text()

    /** OP_PS: one "pid comm" line per process. */
    fun processes(): DebuggerReply = request(ReadOnlyOp.PS)

    /** OP_READ of one block of an allowlisted file. Empty means end of file. */
    fun read(path: String, offset: Long = 0, size: Int = DebuggerProtocol.MAX_DATA): ByteArray {
        val encoded = ReadablePaths.check(path)
        require(size in 1..DebuggerProtocol.MAX_DATA && offset in 0..(0x7FFFFFFFL - size)) {
            "Read range outside supported file bounds"
        }
        if (!ReadablePaths.allowsRange(path, offset, size.toLong())) {
            throw NotImplementedInThisStep("reading $path past its first ${CameraBuild.BYTES} bytes is not on the read-only allowlist")
        }
        return request(ReadOnlyOp.READ, encoded, offset, size.toLong()).payload
    }

    /** Reads up to [limit] bytes; the flag says whether the file is longer. */
    fun readAll(path: String, limit: Int): Pair<ByteArray, Boolean> {
        require(limit > 0) { "Positive read limit required" }
        val data = ByteArrayOutputStream()
        while (data.size() < limit) {
            val block = read(path, data.size().toLong(), minOf(DebuggerProtocol.MAX_DATA, limit - data.size()))
            if (block.isEmpty()) return data.toByteArray() to false
            data.write(block)
        }
        return data.toByteArray() to read(path, data.size().toLong(), 1).isNotEmpty()
    }

    // Everything below changes the camera, or can.

    /**
     * EXEC of one allow-listed template (install sessions only). A positive
     * status is the command's exit code; a negative one (-errno, -110 after
     * the camera's 5 s limit) throws.
     */
    fun exec(command: ExecCommand): ExecResult {
        val allowed = if (command.readOnly) session.readOnlyExec || session.writes else session.writes
        if (!allowed) RefusedOps.refuse(3)
        sequence = (sequence + 1) and 0xFFFFFFFFL
        val id = sequence
        val reply = DebuggerProtocol.decodeExec(exchange(DebuggerProtocol.encodeExec(id, command)), id)
        log("debugger EXEC id=$id `$command` -> status ${reply.status}, flags ${reply.flags}, ${reply.payload.size} bytes")
        if (reply.status < 0) throw DebuggerStatusException(reply.status, reply.payload)
        return ExecResult(reply.status, reply.flags, reply.text())
    }

    /**
     * camera_debugger.push(): 768-byte `echo -ne` chunks (BusyBox 1.13.4 has
     * no printf), each checked, then a byte-for-byte read-back of the whole
     * file, one byte more than its size to catch a longer file.
     */
    fun push(path: UploadPath, data: ByteArray, onChunk: (Int, Int) -> Unit = { _, _ -> }) {
        if (!session.writes) RefusedOps.refuse(3)
        require(data.size <= 1024 * 1024) { "Upload larger than 1 MiB" }
        val chunks = if (data.isEmpty()) listOf(ByteArray(0)) else data.toList().chunked(ExecTemplates.CHUNK) { it.toByteArray() }
        chunks.forEachIndexed { index, chunk ->
            val r = exec(ExecCommand.WriteChunk(path, chunk, append = index > 0))
            // camera_debugger.push(): DebuggerError(status or -5, payload).
            if (r.status != 0 || r.flags != 0) {
                throw DebuggerStatusException(if (r.status != 0) r.status else -5, r.output.toByteArray())
            }
            onChunk(index + 1, chunks.size)
        }
        val (actual, longer) = readAll(path.path, maxOf(1, data.size + 1))
        if (longer || !actual.contentEquals(data)) throw DebuggerProtocolException("Upload read-back mismatch")
    }

    /**
     * camera_debugger.memory(): a ptrace READ of [size] bytes at [address] in
     * [pid], only for a range on the session's allow-list (the hook addresses
     * the Mac reads). The reply must be exactly [size] bytes.
     */
    fun memory(pid: Int, address: Long, size: Int): ByteArray {
        if (session.memory?.contains(pid, address, size) != true) RefusedOps.refuse(4)
        require(pid > 0 && size in 1..DebuggerProtocol.MAX_DATA && address in 0..(0xFFFFFFFFL - size)) { "Invalid process memory range" }
        sequence = (sequence + 1) and 0xFFFFFFFFL
        val id = sequence
        val reply = DebuggerProtocol.decodeMemory(exchange(DebuggerProtocol.encodeMemory(id, pid, address, size)), id)
        log("debugger MEM id=$id pid=$pid addr=${Smod.hex32(address)} size=$size -> status ${reply.status}, ${reply.payload.size} bytes")
        if (reply.status < 0) throw DebuggerStatusException(reply.status, reply.payload)
        if (reply.payload.size != size) throw DebuggerProtocolException("Short successful process-memory read")
        return reply.payload
    }

    /** camera_debugger.ping(): the v1 daemon answers -38, which throws like DebuggerError. */
    fun ping(nonce: Long = 0xA6400001L): String {
        val reply = request(ReadOnlyOp.PING, arg0 = nonce)
        if (reply.arg0 != nonce) throw DebuggerProtocolException("ping nonce mismatch")
        return reply.text()
    }

    fun recover(): Nothing = RefusedOps.refuse(9)

    fun stop(): Nothing = RefusedOps.refuse(255)
}

/**
 * Files the phone may READ: what the Mac reads with OP_READ
 * (/proc/<im.elf>/maps, each staged .mod, the read-back of each upload),
 * plus the two the phone's own checks read ([PhoneChecks]: /proc/mounts and
 * Mod Loader's log).
 * Anything else, and every /dev path, is refused before a frame is built,
 * and again at the USB gate (no /dev/mem, no /dev/stream).
 */
object ReadablePaths {
    private val processMaps = Regex("^/proc/[1-9][0-9]{0,9}/maps$")

    /** Mod file names as smod.py validates them (at most 47 characters). */
    private val stagedMod = Regex("^/tmp_bt/mods/[A-Za-z0-9][A-Za-z0-9._-]{0,42}\\.mod$")

    fun maps(pid: Int): String = "/proc/$pid/maps"

    private val phoneChecks = setOf(PhoneChecks.MOUNTS, PhoneChecks.LOADER_LOG, CameraBuild.FILE)

    fun isAllowed(path: String): Boolean =
        !path.startsWith("/dev/") && ".." !in path && '\u0000' !in path &&
            (processMaps.matches(path) || stagedMod.matches(path) || UploadPath.isUploadPath(path) || path in phoneChecks)

    /** A READ of [size] bytes at [offset] stays inside what [path] may be read for (the build file: its first 4096 bytes). */
    fun allowsRange(path: String, offset: Long, size: Long): Boolean =
        path != CameraBuild.FILE || (offset >= 0 && size >= 0 && offset + size <= CameraBuild.BYTES)

    /** Same checks as _validate_camera_path() in camera_debugger.py, then the allowlist. */
    fun check(path: String): ByteArray {
        val encoded = path.toByteArray(Charsets.UTF_8)
        require(
            path.startsWith("/") && '\u0000' !in path && encoded.size in 1..511 &&
                ".." !in path.split('/'),
        ) { "Expected a clean absolute camera path without \"..\" shorter than 512 bytes" }
        if (!isAllowed(path)) throw NotImplementedInThisStep("reading $path is not on the read-only allowlist")
        return encoded
    }
}

class ExecResult(val status: Int, val flags: Int, val output: String)

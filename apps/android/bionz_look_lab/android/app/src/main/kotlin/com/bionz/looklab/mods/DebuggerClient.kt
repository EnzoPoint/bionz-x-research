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
    /** Only the installer: EXEC of allow-listed templates and uploads. */
    private val allowWrites: Boolean = false,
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

    /**
     * OP_USB_STATE (protocol 2 only). Implemented but not called by the scan:
     * on a protocol-2 daemon it reads the 128 KiB klog ring through /dev/mem.
     */
    fun usbState(): String = request(ReadOnlyOp.USB_STATE).text()

    /** OP_PS: one "pid comm" line per process. */
    fun processes(): DebuggerReply = request(ReadOnlyOp.PS)

    /** OP_READ of one block of an allowlisted file. Empty means end of file. */
    fun read(path: String, offset: Long = 0, size: Int = DebuggerProtocol.MAX_DATA): ByteArray {
        val encoded = ReadablePaths.check(path)
        require(size in 1..DebuggerProtocol.MAX_DATA && offset in 0..(0x7FFFFFFFL - size)) {
            "Read range outside supported file bounds"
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
        if (!allowWrites) RefusedOps.refuse(3)
        sequence = (sequence + 1) and 0xFFFFFFFFL
        val id = sequence
        val reply = DebuggerProtocol.decodeExec(exchange(DebuggerProtocol.encodeExec(id, command)), id)
        log("debugger EXEC id=$id `$command` -> status ${reply.status}, flags ${reply.flags}, ${reply.payload.size} bytes")
        if (reply.status < 0) throw DebuggerStatusException(reply.status, reply.payload)
        return ExecResult(reply.status, reply.flags, reply.text())
    }

    /** [exec] that must end with status 0 and no flag, like CameraService._exec(check=True). */
    fun execChecked(command: ExecCommand): ExecResult {
        val result = exec(command)
        if (result.status != 0 || result.flags != 0) {
            throw ExecFailedException("`$command` failed: status ${result.status}, flags ${result.flags}: ${result.output.trim()}")
        }
        return result
    }

    /**
     * camera_debugger.push(): 768-byte `echo -ne` chunks (BusyBox 1.13.4 has
     * no printf), each checked, then a byte-for-byte read-back of the whole
     * file, one byte more than its size to catch a longer file.
     */
    fun push(path: UploadPath, data: ByteArray, onChunk: (Int, Int) -> Unit = { _, _ -> }) {
        if (!allowWrites) RefusedOps.refuse(3)
        require(data.size <= 1024 * 1024) { "Upload larger than 1 MiB" }
        val chunks = if (data.isEmpty()) listOf(ByteArray(0)) else data.toList().chunked(ExecTemplates.CHUNK) { it.toByteArray() }
        chunks.forEachIndexed { index, chunk ->
            execChecked(ExecCommand.WriteChunk(path, chunk, append = index > 0))
            onChunk(index + 1, chunks.size)
        }
        val (actual, longer) = readAll(path.path, maxOf(1, data.size + 1))
        if (longer || !actual.contentEquals(data)) {
            throw ExecFailedException("Upload read-back mismatch for ${path.path}: ${actual.size} bytes read, ${data.size} sent")
        }
    }

    @Suppress("UNUSED_PARAMETER")
    fun memory(pid: Int, address: Long, size: Int): Nothing = RefusedOps.refuse(4)

    fun recover(): Nothing = RefusedOps.refuse(9)

    fun stop(): Nothing = RefusedOps.refuse(255)
}

/**
 * Files the scan may read. Anything else, and every /dev path, is refused
 * before a frame is built (no /dev/mem, no /dev/stream).
 */
object ReadablePaths {
    const val UPTIME = "/proc/uptime"
    const val MOUNTS = "/proc/mounts"
    const val MOD_LOADER_CORE = "/tmp_bt/mlv2/core.bin"
    const val MOD_LOADER_LOG = "/tmp_bt/mods/mod_loader.log"

    private val fixed = setOf(UPTIME, MOUNTS, MOD_LOADER_CORE, MOD_LOADER_LOG)
    private val processFile = Regex("^/proc/[1-9][0-9]{0,9}/(comm|maps)$")

    /** Mod file names as smod.py validates them (at most 47 characters). */
    private val stagedMod = Regex("^/tmp_bt/mods/[A-Za-z0-9][A-Za-z0-9._-]{0,42}\\.mod$")

    fun comm(pid: Int): String = "/proc/$pid/comm"
    fun maps(pid: Int): String = "/proc/$pid/maps"
    fun stagedMod(fileName: String): String = "/tmp_bt/mods/$fileName"

    fun isAllowed(path: String): Boolean =
        !path.startsWith("/dev/") && ".." !in path &&
            (path in fixed || processFile.matches(path) || stagedMod.matches(path) || UploadPath.isUploadPath(path))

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

/** An install command did not end as required; the installer cleans up and stops. */
class ExecFailedException(message: String) : RuntimeException(message)

/** Text parsing of the daemon's replies. */
object DebuggerText {

    /** First line of OP_INFO plus its key=value lines. */
    data class Info(val banner: String, val values: Map<String, String>) {
        /** "protocol 2", or "protocol 1" when the daemon does not say. */
        val protocol: Int get() = values["protocol"]?.toIntOrNull() ?: 1
        val pid: Int? get() = values["pid"]?.toIntOrNull()
        val version: String get() = "$banner, protocol $protocol"
        val ops: List<String> get() = values["ops"]?.split(',')?.map { it.trim() }?.filter { it.isNotEmpty() } ?: emptyList()

        /** What the phone needs before any later step: our daemon, feature 0x23, 4064-byte frames. */
        val problems: List<String>
            get() = buildList {
                if (!banner.startsWith("A6400_USB_DEBUG")) add("unknown daemon banner \"$banner\"")
                values["feature"]?.let { if (it != "0x23") add("feature $it, expected 0x23") }
                values["max_data"]?.let { if (it != DebuggerProtocol.MAX_DATA.toString()) add("max_data $it, expected 4064") }
            }
    }

    fun parseInfo(text: String): Info {
        val lines = text.lines().map { it.trim() }.filter { it.isNotEmpty() }
        val values = lines.drop(1).mapNotNull { line ->
            val eq = line.indexOf('=')
            if (eq <= 0) null else line.substring(0, eq) to line.substring(eq + 1)
        }.toMap()
        return Info(lines.firstOrNull() ?: "", values)
    }

    sealed class ImElf {
        data class Found(val pid: Int) : ImElf()
        object Missing : ImElf()
        data class Several(val pids: List<Int>) : ImElf()
    }

    /** Same rule as CameraService._find_im_pid(): exactly one "pid im.elf" line. */
    fun findImElf(psText: String): ImElf {
        val pids = psText.lines().mapNotNull { line ->
            val parts = line.trim().split(Regex("\\s+"), limit = 2)
            if (parts.size == 2 && parts[0].all(Char::isDigit) && parts[1].trim() == "im.elf") {
                parts[0].toIntOrNull()
            } else {
                null
            }
        }
        return when (pids.size) {
            0 -> ImElf.Missing
            1 -> ImElf.Found(pids[0])
            else -> ImElf.Several(pids)
        }
    }

    /** Reference load addresses of the ILCE-6400 2.00 layout (camera_service.py TARGET_MLV2_LAYOUTS). */
    const val REF_VIEW_BASE = 0x155E6000L
    const val REF_TESTCMD_BASE = 0x05660000L

    data class Layout(val viewBase: Long?, val testcmdBase: Long?) {
        val viewBias: Long? get() = viewBase?.minus(REF_VIEW_BASE)
        val testcmdBias: Long? get() = testcmdBase?.minus(REF_TESTCMD_BASE)
    }

    /** Same rule as CameraService._read_im_layout(): first mapping at file offset 0 of each library. */
    fun parseLayout(maps: String): Layout {
        var view: Long? = null
        var testcmd: Long? = null
        for (line in maps.lines()) {
            val parts = line.trim().split(Regex("\\s+"))
            if (parts.size < 6 || parts[2] != "00000000") continue
            val base = parts[0].substringBefore('-').toLongOrNull(16) ?: continue
            val path = parts[5]
            if (path.endsWith("/viewUnified2.so") && view == null) view = base
            else if (path.endsWith("/libtestcmd.so") && testcmd == null) testcmd = base
        }
        return Layout(view, testcmd)
    }

    /** The /proc/mounts line that mounts /tmp_bt, or null. */
    fun tmpBtMount(mounts: String): String? =
        mounts.lines().lastOrNull { it.split(Regex("\\s+")).getOrNull(1) == "/tmp_bt" }?.trim()

    /** True when that line is a read-write tmpfs: RAM, cleared by a power cycle. */
    fun isRamDisk(mountLine: String?): Boolean {
        val parts = mountLine?.split(Regex("\\s+")) ?: return false
        return parts.getOrNull(2) == "tmpfs" && parts.getOrNull(3)?.split(',')?.contains("rw") == true
    }

    fun signedHex(value: Long): String = if (value < 0) "-0x%x".format(-value) else "+0x%x".format(value)

    /** What /tmp_bt/mods/mod_loader.log says, one "event hexvalue" per line (mlv2_sys.h ml_log). */
    data class LoaderLog(val coreLoaded: Boolean, val modsOn: Int, val problems: List<String>)

    private val loaderProblems = setOf(
        "core_bad", "core_reject", "core_refuse", "scan_bad", "reloc_nolib", "tgl_err", "mod_off_failed",
    )

    /**
     * The core writes "core_load" when the shim loads it and "core_init" when
     * it starts (core.c, shim.c); the shim only runs from the hooks, so either
     * line means Mod Loader ran this boot. "mod_on"/"auto_on" and "mod_off"
     * follow each mod by its address.
     */
    fun parseLoaderLog(text: String): LoaderLog {
        var loaded = false
        val on = mutableSetOf<String>()
        val problems = mutableListOf<String>()
        for (line in text.lines()) {
            val parts = line.trim().split(Regex("\\s+"))
            val event = parts.getOrNull(0) ?: continue
            val value = parts.getOrNull(1).orEmpty()
            when {
                event == "core_load" || event == "core_init" -> loaded = true
                event == "mod_on" -> on += value
                event == "auto_on" && value.trimStart('0').isNotEmpty() -> on += value
                event == "mod_off" -> on -= value
                event in loaderProblems -> problems += line.trim()
            }
        }
        return LoaderLog(loaded, on.size, problems.takeLast(5))
    }

    /** The last [count] non-empty lines. */
    fun tail(text: String, count: Int = 20): String =
        text.lines().filter { it.isNotBlank() }.takeLast(count).joinToString("\n")
}

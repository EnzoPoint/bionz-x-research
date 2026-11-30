package com.bionz.looklab.mods

import java.nio.ByteBuffer
import java.nio.ByteOrder

/** The Mod Manager's SmodError: an SMOD file or name breaks a loader rule. Same messages. */
class SmodError(message: String) : IllegalArgumentException(message)

/**
 * Port of src/a6400/mod_manager/smod.py: parse_smod(), validate_mod_filename()
 * and SmodInfo.to_dict(), with the same checks, limits and error messages.
 */
object Smod {
    const val MAGIC = 0x444F4D53
    const val HEADER_SIZE = 68
    const val HOOK_SIZE = 40
    const val MAX_HOOKS = 8
    const val MAX_PATCH = 16
    const val NO_FIXUP = 0xFF
    const val MAX_TOTAL_BYTES = 1024 * 1024
    const val MAX_FILENAME_LEN = 47
    private const val V1_FLAG_STATE_INIT = 1
    private const val V1_FLAG_LIFECYCLE = 2
    private const val FLAG_RELOC = 4
    private const val FLAG_AUTO_ON = 8
    private const val FLAG_ACTION = 16
    private const val FLAG_SUBMENU = 32
    private const val RELOC_MAGIC = 0x31434C52
    private const val RELOC_MAX_LIBS = 8
    private const val RELOC_MAX_RELOCS = 1024
    private const val SUBMENU_MAGIC = 0x554E4D53
    private const val SUBMENU_MAX_ITEMS = 8
    private const val SUBMENU_MAX_OPTS = 6
    private val SAFE_NAME = Regex("^[A-Za-z0-9][A-Za-z0-9._-]*\\.mod$")

    fun fnv1a32(data: ByteArray, from: Int = 0, to: Int = data.size): Long {
        var h = 0x811C9DC5L
        for (i in from until to) h = ((h xor (data[i].toLong() and 0xFF)) * 0x01000193L) and 0xFFFFFFFFL
        return h
    }

    fun validateFilename(filename: String): String {
        if (filename.isEmpty()) throw SmodError("Mod filename must be a non-empty string")
        if ('/' in filename || '\\' in filename || ".." in filename) {
            throw SmodError("Mod filename must not contain path separators: ${pyRepr(filename)}")
        }
        if (filename.length > MAX_FILENAME_LEN) {
            throw SmodError("Mod filename ${pyRepr(filename)} exceeds $MAX_FILENAME_LEN characters")
        }
        if (!SAFE_NAME.containsMatchIn(filename) || !filename.all { it.code < 128 }) {
            throw SmodError("Mod filename ${pyRepr(filename)} must be ASCII alphanumeric/._- and end with .mod")
        }
        return filename
    }

    /** parse_smod(data, filename).to_dict(), or SmodError. */
    fun parse(data: ByteArray, filename: String? = null): Map<String, Any?> {
        if (filename != null) validateFilename(filename)
        if (data.size < HEADER_SIZE) throw SmodError("File shorter than 68-byte SMOD header")
        if (data.size > MAX_TOTAL_BYTES) throw SmodError("SMOD file exceeds 1 MiB loader bound")
        val b = le(data)
        val magic = b.getInt(0)
        val version = b.getInt(4).toLong() and 0xFFFFFFFFL
        if (magic != MAGIC) throw SmodError("Invalid SMOD magic ${hex8(magic.toLong() and 0xFFFFFFFFL)}")
        return when (version) {
            1L -> parseV1(data)
            2L -> parseV2(data)
            else -> throw SmodError("Unsupported SMOD version $version")
        }
    }

    private fun parseV1(data: ByteArray): Map<String, Any?> {
        val b = le(data)
        val flags = u32(b, 8)
        val name = cstr(data, 12, 32)
        val codeAddr = u32(b, 44)
        val codeSize = u32(b, 48)
        val stateSize = u32(b, 56)
        val hookCount = u32(b, 60)
        val expectedFnv = u32(b, 64)
        if (codeSize == 0L || (codeSize and 3) != 0L || hookCount > MAX_HOOKS) throw SmodError("SMOD v1 header outside loader limits")
        if (codeSize + stateSize > MAX_TOTAL_BYTES) throw SmodError("SMOD v1 payload exceeds 1 MiB loader bound")
        val hooksEnd = HEADER_SIZE + hookCount.toInt() * HOOK_SIZE
        val codeEnd = hooksEnd + codeSize
        if (data.size < codeEnd) throw SmodError("SMOD v1 file truncated before end of code")
        val hooks = (0 until hookCount.toInt()).map { index ->
            val off = HEADER_SIZE + index * HOOK_SIZE
            val target = u32(b, off)
            val size = u32(b, off + 4).toInt()
            if (size !in 1..MAX_PATCH) throw SmodError("SMOD v1 hook $index patch size $size out of bounds")
            linkedMapOf<String, Any?>(
                "target" to hex8(target),
                "size" to size.toLong(),
                "orig_hex" to data.copyOfRange(off + 8, off + 8 + size).hex(),
                "patch_hex" to data.copyOfRange(off + 24, off + 24 + size).hex(),
            )
        }
        if (fnv1a32(data, hooksEnd, codeEnd.toInt()) != expectedFnv) throw SmodError("SMOD v1 code bytes fail FNV-1a checksum")
        if ((flags and V1_FLAG_STATE_INIT.toLong()) != 0L && data.size < codeEnd + stateSize) {
            throw SmodError("SMOD v1 file truncated before end of initial state")
        }
        return info(
            1, name, flags, codeSize, stateSize, hookCount, expectedFnv, data, false, false,
            (flags and V1_FLAG_LIFECYCLE.toLong()) != 0L, (flags and V1_FLAG_STATE_INIT.toLong()) != 0L, codeAddr, hooks,
        )
    }

    private fun parseV2(data: ByteArray): Map<String, Any?> {
        val b = le(data)
        val flags = u32(b, 8)
        val name = cstr(data, 12, 32)
        val codeSize = u32(b, 44)
        val expectedFnv = u32(b, 48)
        val bssSize = u32(b, 52)
        val onOff = u32(b, 56)
        val offOff = u32(b, 60)
        val hookCount = u32(b, 64)
        if (codeSize == 0L || (codeSize and 3) != 0L || hookCount > MAX_HOOKS) throw SmodError("SMOD v2 header outside loader limits")
        if (codeSize + bssSize > MAX_TOTAL_BYTES) throw SmodError("SMOD v2 payload exceeds 1 MiB loader bound")
        for (entry in listOf(onOff, offOff)) {
            if (entry != 0L && ((entry and 1) == 0L || entry >= codeSize)) {
                throw SmodError("SMOD v2 lifecycle entry offset outside valid Thumb code range")
            }
        }
        val hooksEnd = HEADER_SIZE + hookCount.toInt() * HOOK_SIZE
        val codeEnd = hooksEnd + codeSize
        if (data.size < codeEnd) throw SmodError("SMOD v2 file truncated before end of code")
        val hooks = (0 until hookCount.toInt()).map { index ->
            val off = HEADER_SIZE + index * HOOK_SIZE
            val target = u32(b, off)
            val size = data[off + 4].toInt() and 0xFF
            val fixup = data[off + 5].toInt() and 0xFF
            if (size !in 1..MAX_PATCH) throw SmodError("SMOD v2 hook $index patch size $size out of bounds")
            if (fixup != NO_FIXUP && fixup + 4 > size) throw SmodError("SMOD v2 hook $index fixup offset out of bounds")
            linkedMapOf<String, Any?>(
                "target" to hex8(target),
                "size" to size.toLong(),
                "fixup" to fixup.toLong(),
                "orig_hex" to data.copyOfRange(off + 8, off + 8 + size).hex(),
                "tmpl_hex" to data.copyOfRange(off + 24, off + 24 + size).hex(),
            )
        }
        if (fnv1a32(data, hooksEnd, codeEnd.toInt()) != expectedFnv) throw SmodError("SMOD v2 code bytes fail FNV-1a checksum")
        val hasReloc = (flags and FLAG_RELOC.toLong()) != 0L
        var trail = codeEnd.toInt()
        if (hasReloc) trail = relocTable(data, trail)
        if ((flags and FLAG_SUBMENU.toLong()) != 0L) {
            if ((flags and FLAG_ACTION.toLong()) != 0L) throw SmodError("SMOD v2 submenu and action flags are mutually exclusive")
            submenuTable(data, trail, codeSize, bssSize)
        }
        return info(
            2, name, flags, codeSize, bssSize, hookCount, expectedFnv, data, hasReloc,
            (flags and FLAG_AUTO_ON.toLong()) != 0L, onOff != 0L || offOff != 0L, false, 0L, hooks,
        )
    }

    private fun relocTable(data: ByteArray, offset: Int): Int {
        if (data.size < offset + 8) throw SmodError("SMOD v2 relocation table header truncated")
        val b = le(data)
        val magic = b.getInt(offset)
        val nlib = b.getShort(offset + 4).toInt() and 0xFFFF
        val nrel = b.getShort(offset + 6).toInt() and 0xFFFF
        if (magic != RELOC_MAGIC) throw SmodError("Invalid SMOD v2 relocation table magic")
        if (nlib > RELOC_MAX_LIBS || nrel > RELOC_MAX_RELOCS) throw SmodError("SMOD v2 relocation table exceeds loader limits")
        val tableLen = 8 + nlib * 32 + nrel * 4
        if (data.size < offset + tableLen + 4) throw SmodError("SMOD v2 relocation table truncated")
        if (fnv1a32(data, offset, offset + tableLen) != u32(b, offset + tableLen)) {
            throw SmodError("SMOD v2 relocation table fails FNV-1a checksum")
        }
        return offset + tableLen + 4
    }

    private fun submenuTable(data: ByteArray, offset: Int, codeSize: Long, bssSize: Long): Int {
        if (data.size < offset + 12) throw SmodError("SMOD v2 submenu table header truncated")
        val b = le(data)
        val magic = b.getInt(offset)
        val itemCount = data[offset + 4].toInt() and 0xFF
        val bssCfgOff = data[offset + 5].toInt() and 0xFF
        val cfgCallOff = u32(b, offset + 8)
        if (magic != SUBMENU_MAGIC) throw SmodError("Invalid SMOD v2 submenu table magic")
        if (itemCount !in 1..SUBMENU_MAX_ITEMS) throw SmodError("SMOD v2 submenu item count outside loader limits")
        if (bssCfgOff + itemCount > bssSize) throw SmodError("SMOD v2 submenu config slice exceeds bss_size")
        if (cfgCallOff != 0L && ((cfgCallOff and 1) == 0L || cfgCallOff >= codeSize)) {
            throw SmodError("SMOD v2 submenu callback offset outside valid Thumb code range")
        }
        val tableLen = 12 + itemCount * 136
        if (data.size < offset + tableLen + 4) throw SmodError("SMOD v2 submenu table truncated")
        for (idx in 0 until itemCount) {
            val item = offset + 12 + idx * 136
            val opts = data[item].toInt() and 0xFF
            val def = data[item + 1].toInt() and 0xFF
            if (opts !in 2..SUBMENU_MAX_OPTS || def >= opts) throw SmodError("SMOD v2 submenu item $idx options out of bounds")
        }
        if (fnv1a32(data, offset, offset + tableLen) != u32(b, offset + tableLen)) {
            throw SmodError("SMOD v2 submenu table fails FNV-1a checksum")
        }
        return offset + tableLen + 4
    }

    private fun info(
        version: Int, name: String, flags: Long, codeSize: Long, bssSize: Long, hookCount: Long, fnv: Long,
        data: ByteArray, hasReloc: Boolean, autoOn: Boolean, lifecycle: Boolean, stateInit: Boolean, codeAddr: Long,
        hooks: List<Map<String, Any?>>,
    ): Map<String, Any?> = linkedMapOf(
        "version" to version.toLong(),
        "name" to name.ifEmpty { "Unnamed Mod" },
        "flags" to flags,
        "code_size" to codeSize,
        "bss_size" to bssSize,
        "hook_count" to hookCount,
        "fnv1a_32" to hex8(fnv),
        "sha256" to VerifiedArtifacts.sha256(data),
        "file_size" to data.size.toLong(),
        "has_reloc" to hasReloc,
        "auto_on" to autoOn,
        "lifecycle" to lifecycle,
        "state_init" to stateInit,
        "code_addr" to (if (codeAddr != 0L) hex8(codeAddr) else null),
        "hooks" to hooks,
    )

    private fun le(data: ByteArray) = ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN)
    private fun u32(b: ByteBuffer, off: Int) = b.getInt(off).toLong() and 0xFFFFFFFFL
    fun hex8(v: Long) = "0x%08x".format(v)

    /** _decode_cstr: up to the first NUL, ASCII (others as U+FFFD), stripped. */
    private fun cstr(data: ByteArray, from: Int, len: Int): String {
        val raw = data.copyOfRange(from, from + len)
        val end = raw.indexOf(0).let { if (it < 0) raw.size else it }
        return String(CharArray(end) { val c = raw[it].toInt() and 0xFF; if (c < 128) c.toChar() else '�' }).trim()
    }

    /** Python repr() of a plain string, for messages. */
    fun pyRepr(s: String): String = if ('\'' in s && '"' !in s) "\"$s\"" else "'" + s.replace("\\", "\\\\").replace("'", "\\'") + "'"
}

/**
 * Port of tools_bundle.validate_mlv2_build() on in-memory files (build.json,
 * core.bin, mlv2.req, mlv2_guard_arm). Returns the same dict without "path",
 * or throws IllegalArgumentException with the same message.
 */
object Mlv2Build {
    private val A6400A_SHIM_RANGE = 0x05D76000L until 0x05D77000L
    private val RELOAD_MARKER = "/tmp_bt/mlv2/reload".toByteArray()

    fun validate(files: Map<String, ByteArray?>): Map<String, Any?> {
        val required = listOf("build.json", "core.bin", "mlv2.req", "mlv2_guard_arm")
        val missing = required.filter { files[it] == null }
        if (missing.isNotEmpty()) throw IllegalArgumentException("Missing Mod Loader v2 file(s): ${missing.joinToString(", ")}")
        val info = PyJson.loads(files.getValue("build.json")!!.toString(Charsets.UTF_8)).asMap()
        val core = files.getValue("core.bin")!!
        val req = files.getValue("mlv2.req")!!
        val guard = files.getValue("mlv2_guard_arm")!!
        val coreSha = VerifiedArtifacts.sha256(core)
        val reqSha = VerifiedArtifacts.sha256(req)
        val guardSha = VerifiedArtifacts.sha256(guard)
        val expectedCore = (info["core"] as? Map<*, *>)?.get("sha256") as? String
        val expectedReq = (info["request"] as? Map<*, *>)?.get("sha256") as? String
        if (expectedCore.isNullOrEmpty() || coreSha != expectedCore) throw IllegalArgumentException("core.bin SHA-256 does not match build.json")
        if (expectedReq.isNullOrEmpty() || reqSha != expectedReq) throw IllegalArgumentException("mlv2.req SHA-256 does not match build.json")
        if (req.size < 28) throw IllegalArgumentException("mlv2.req is truncated")
        val b = ByteBuffer.wrap(req).order(ByteOrder.LITTLE_ENDIAN)
        val shim = b.getInt(8).toLong() and 0xFFFFFFFFL
        val entries = (0 until 3).map { b.getInt(16 + it * 4).toLong() and 0xFFFFFFFFL }
        val target = if (shim in A6400A_SHIM_RANGE) "ilce_6400a" else "ilce_6400"
        val official = coreSha == ReleaseBuild5.CORE.sha256 && reqSha == ReleaseBuild5.REQUEST.sha256 &&
            guardSha == ReleaseBuild5.GUARD.sha256
        return linkedMapOf(
            "available" to true,
            "target_id" to target,
            "core_sha256" to coreSha,
            "request_sha256" to reqSha,
            "guard_sha256" to guardSha,
            "shim_addr" to shim,
            "shim_addr_hex" to Smod.hex8(shim),
            "entries" to entries.map(Smod::hex8),
            "entry_ints" to entries,
            "reload_capable" to contains(core, RELOAD_MARKER),
            "error" to null,
            "is_official_release" to official,
            "release_tag" to (if (official) ReleaseBuild5.TAG else null),
        )
    }

    private fun contains(hay: ByteArray, needle: ByteArray): Boolean =
        (0..hay.size - needle.size).any { i -> needle.indices.all { hay[i + it] == needle[it] } }
}

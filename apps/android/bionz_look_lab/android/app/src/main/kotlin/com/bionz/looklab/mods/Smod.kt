package com.bionz.looklab.mods

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest

/** An SMOD file or name the Mac would refuse; the message is the Mac's own (smod.py). */
class SmodError(message: String) : IllegalArgumentException(message)

/**
 * Validated metadata of an SMOD v1 or v2 file: SmodInfo of
 * src/a6400/mod_manager/smod.py, with [toMap] equal to its to_dict().
 */
class SmodInfo(
    val version: Int,
    val name: String,
    val flags: Long,
    val codeSize: Long,
    val bssSize: Long,
    val hookCount: Long,
    val fnv1a32: Long,
    val sha256: String,
    val fileSize: Int,
    val hasReloc: Boolean,
    val autoOn: Boolean,
    val lifecycle: Boolean,
    val stateInit: Boolean,
    val codeAddr: Long,
    val hooks: List<Map<String, Any?>>,
) {
    fun toMap(): Map<String, Any?> = linkedMapOf(
        "version" to version.toLong(),
        "name" to name,
        "flags" to flags,
        "code_size" to codeSize,
        "bss_size" to bssSize,
        "hook_count" to hookCount,
        "fnv1a_32" to Smod.hex32(fnv1a32),
        "sha256" to sha256,
        "file_size" to fileSize.toLong(),
        "has_reloc" to hasReloc,
        "auto_on" to autoOn,
        "lifecycle" to lifecycle,
        "state_init" to stateInit,
        "code_addr" to if (codeAddr != 0L) Smod.hex32(codeAddr) else null,
        "hooks" to hooks,
    )
}

/**
 * Port of smod.py, the strict SMOD v1 / v2 parser behind the Mac Mod
 * Manager's "+ Add Custom .mod": the same checks in the same order, with
 * the same refusal texts (test vectors in src/test/resources/mods/ come from
 * the Python code itself, tool/gen_mod_vectors.py).
 *
 * One deliberate difference: Python's `$` in the file name pattern also
 * matches before a final newline, so the Mac accepts "x.mod\n"; the phone
 * refuses any newline in a name, which would end up in a shell command.
 */
object Smod {
    const val MAGIC = 0x444F4D53L // "SMOD"
    const val HEADER_SIZE = 68
    const val HOOK_SIZE = 40
    const val MAX_HOOKS = 8
    const val MAX_PATCH = 16
    const val V2_NO_FIXUP = 0xFF
    const val MAX_TOTAL_BYTES = 1024 * 1024
    const val MAX_MOD_FILENAME_LEN = 47

    const val V1_FLAG_STATE_INIT = 1L
    const val V1_FLAG_LIFECYCLE = 2L
    const val V2_FLAG_RELOC = 4L
    const val V2_FLAG_AUTO_ON = 8L
    const val V2_FLAG_ACTION = 16L
    const val V2_FLAG_SUBMENU = 32L

    private const val RELOC_MAGIC = 0x31434C52L // "RLC1"
    private const val RELOC_MAX_LIBS = 8
    private const val RELOC_MAX_RELOCS = 1024
    private const val RELOC_HEADER = 8
    private const val RELOC_LIB = 32
    private const val SUBMENU_MAGIC = 0x554E4D53L // "SMNU"
    private const val SUBMENU_MAX_ITEMS = 8
    private const val SUBMENU_MAX_OPTS = 6
    private const val SUBMENU_HEADER = 12
    private const val SUBMENU_ITEM = 136

    private val SAFE_NAME = Regex("^[A-Za-z0-9][A-Za-z0-9._-]*\\.mod$")

    /** 32-bit FNV-1a, as Mod Loader v1/v2 computes it. */
    fun fnv1a32(data: ByteArray, from: Int = 0, to: Int = data.size): Long {
        var h = 0x811C9DC5L
        for (i in from until to) {
            h = ((h xor (data[i].toLong() and 0xFF)) * 0x01000193L) and 0xFFFFFFFFL
        }
        return h
    }

    /** validate_mod_filename(): Mod Loader v2 naming and path bounds. */
    fun validateModFilename(filename: String?): String {
        if (filename.isNullOrEmpty()) throw SmodError("Mod filename must be a non-empty string")
        if ('/' in filename || '\\' in filename || ".." in filename) {
            throw SmodError("Mod filename must not contain path separators: ${pyRepr(filename)}")
        }
        if (filename.codePointCount(0, filename.length) > MAX_MOD_FILENAME_LEN) {
            throw SmodError("Mod filename ${pyRepr(filename)} exceeds $MAX_MOD_FILENAME_LEN characters")
        }
        if (!SAFE_NAME.matches(filename)) {
            throw SmodError("Mod filename ${pyRepr(filename)} must be ASCII alphanumeric/._- and end with .mod")
        }
        return filename
    }

    /** parse_smod(): validates and parses an SMOD v1 or v2 file. */
    fun parse(data: ByteArray, filename: String? = null): SmodInfo {
        if (filename != null) validateModFilename(filename)
        if (data.size < HEADER_SIZE) throw SmodError("File shorter than 68-byte SMOD header")
        if (data.size > MAX_TOTAL_BYTES) throw SmodError("SMOD file exceeds 1 MiB loader bound")
        val magic = u32(data, 0)
        val version = u32(data, 4)
        if (magic != MAGIC) throw SmodError("Invalid SMOD magic ${hex32(magic)}")
        return when (version) {
            1L -> parseV1(data)
            2L -> parseV2(data)
            else -> throw SmodError("Unsupported SMOD version $version")
        }
    }

    private fun parseV1(data: ByteArray): SmodInfo {
        val flags = u32(data, 8)
        val name = decodeName(data)
        val codeAddr = u32(data, 44)
        val codeSize = u32(data, 48)
        val stateSize = u32(data, 56)
        val hookCount = u32(data, 60)
        val expectedFnv = u32(data, 64)
        if (codeSize == 0L || (codeSize and 3) != 0L || hookCount > MAX_HOOKS) {
            throw SmodError("SMOD v1 header outside loader limits")
        }
        if (codeSize + stateSize > MAX_TOTAL_BYTES) throw SmodError("SMOD v1 payload exceeds 1 MiB loader bound")
        val hooksEnd = HEADER_SIZE + hookCount * HOOK_SIZE
        val codeEnd = hooksEnd + codeSize
        if (data.size < codeEnd) throw SmodError("SMOD v1 file truncated before end of code")

        val hooks = (0 until hookCount.toInt()).map { index ->
            val off = HEADER_SIZE + index * HOOK_SIZE
            val target = u32(data, off)
            val patchSize = u32(data, off + 4)
            if (patchSize < 1 || patchSize > MAX_PATCH) {
                throw SmodError("SMOD v1 hook $index patch size $patchSize out of bounds")
            }
            val size = patchSize.toInt()
            linkedMapOf<String, Any?>(
                "target" to hex32(target),
                "size" to patchSize,
                "orig_hex" to data.copyOfRange(off + 8, off + 8 + size).hex(),
                "patch_hex" to data.copyOfRange(off + 24, off + 24 + size).hex(),
            )
        }
        if (fnv1a32(data, hooksEnd.toInt(), codeEnd.toInt()) != expectedFnv) {
            throw SmodError("SMOD v1 code bytes fail FNV-1a checksum")
        }
        if ((flags and V1_FLAG_STATE_INIT) != 0L && data.size < codeEnd + stateSize) {
            throw SmodError("SMOD v1 file truncated before end of initial state")
        }
        return SmodInfo(
            version = 1,
            name = name,
            flags = flags,
            codeSize = codeSize,
            bssSize = stateSize,
            hookCount = hookCount,
            fnv1a32 = expectedFnv,
            sha256 = sha256(data),
            fileSize = data.size,
            hasReloc = false,
            autoOn = false,
            lifecycle = (flags and V1_FLAG_LIFECYCLE) != 0L,
            stateInit = (flags and V1_FLAG_STATE_INIT) != 0L,
            codeAddr = codeAddr,
            hooks = hooks,
        )
    }

    private fun parseV2(data: ByteArray): SmodInfo {
        val flags = u32(data, 8)
        val name = decodeName(data)
        val codeSize = u32(data, 44)
        val expectedFnv = u32(data, 48)
        val bssSize = u32(data, 52)
        val onOff = u32(data, 56)
        val offOff = u32(data, 60)
        val hookCount = u32(data, 64)
        if (codeSize == 0L || (codeSize and 3) != 0L || hookCount > MAX_HOOKS) {
            throw SmodError("SMOD v2 header outside loader limits")
        }
        if (codeSize + bssSize > MAX_TOTAL_BYTES) throw SmodError("SMOD v2 payload exceeds 1 MiB loader bound")
        for (entry in listOf(onOff, offOff)) {
            if (entry != 0L && ((entry and 1) == 0L || entry >= codeSize)) {
                throw SmodError("SMOD v2 lifecycle entry offset outside valid Thumb code range")
            }
        }
        val hooksEnd = HEADER_SIZE + hookCount * HOOK_SIZE
        val codeEnd = hooksEnd + codeSize
        if (data.size < codeEnd) throw SmodError("SMOD v2 file truncated before end of code")

        val hooks = (0 until hookCount.toInt()).map { index ->
            val off = HEADER_SIZE + index * HOOK_SIZE
            val target = u32(data, off)
            val patchSize = data[off + 4].toInt() and 0xFF
            val fixup = data[off + 5].toInt() and 0xFF
            if (patchSize < 1 || patchSize > MAX_PATCH) {
                throw SmodError("SMOD v2 hook $index patch size $patchSize out of bounds")
            }
            if (fixup != V2_NO_FIXUP && fixup + 4 > patchSize) {
                throw SmodError("SMOD v2 hook $index fixup offset out of bounds")
            }
            linkedMapOf<String, Any?>(
                "target" to hex32(target),
                "size" to patchSize.toLong(),
                "fixup" to fixup.toLong(),
                "orig_hex" to data.copyOfRange(off + 8, off + 8 + patchSize).hex(),
                "tmpl_hex" to data.copyOfRange(off + 24, off + 24 + patchSize).hex(),
            )
        }
        if (fnv1a32(data, hooksEnd.toInt(), codeEnd.toInt()) != expectedFnv) {
            throw SmodError("SMOD v2 code bytes fail FNV-1a checksum")
        }
        val hasReloc = (flags and V2_FLAG_RELOC) != 0L
        var trail = codeEnd.toInt()
        if (hasReloc) trail = validateReloc(data, trail)
        if ((flags and V2_FLAG_SUBMENU) != 0L) {
            if ((flags and V2_FLAG_ACTION) != 0L) {
                throw SmodError("SMOD v2 submenu and action flags are mutually exclusive")
            }
            validateSubmenu(data, trail, codeSize, bssSize)
        }
        return SmodInfo(
            version = 2,
            name = name,
            flags = flags,
            codeSize = codeSize,
            bssSize = bssSize,
            hookCount = hookCount,
            fnv1a32 = expectedFnv,
            sha256 = sha256(data),
            fileSize = data.size,
            hasReloc = hasReloc,
            autoOn = (flags and V2_FLAG_AUTO_ON) != 0L,
            lifecycle = onOff != 0L || offOff != 0L,
            stateInit = false,
            codeAddr = 0,
            hooks = hooks,
        )
    }

    private fun validateReloc(data: ByteArray, offset: Int): Int {
        if (data.size < offset + RELOC_HEADER) throw SmodError("SMOD v2 relocation table header truncated")
        val magic = u32(data, offset)
        val nlib = u16(data, offset + 4)
        val nrel = u16(data, offset + 6)
        if (magic != RELOC_MAGIC) throw SmodError("Invalid SMOD v2 relocation table magic")
        if (nlib > RELOC_MAX_LIBS || nrel > RELOC_MAX_RELOCS) {
            throw SmodError("SMOD v2 relocation table exceeds loader limits")
        }
        val tableLen = RELOC_HEADER + nlib * RELOC_LIB + nrel * 4
        if (data.size < offset + tableLen + 4) throw SmodError("SMOD v2 relocation table truncated")
        if (fnv1a32(data, offset, offset + tableLen) != u32(data, offset + tableLen)) {
            throw SmodError("SMOD v2 relocation table fails FNV-1a checksum")
        }
        return offset + tableLen + 4
    }

    private fun validateSubmenu(data: ByteArray, offset: Int, codeSize: Long, bssSize: Long): Int {
        if (data.size < offset + SUBMENU_HEADER) throw SmodError("SMOD v2 submenu table header truncated")
        val magic = u32(data, offset)
        val itemCount = data[offset + 4].toInt() and 0xFF
        val bssCfgOff = data[offset + 5].toInt() and 0xFF
        val cfgCallOff = u32(data, offset + 8)
        if (magic != SUBMENU_MAGIC) throw SmodError("Invalid SMOD v2 submenu table magic")
        if (itemCount < 1 || itemCount > SUBMENU_MAX_ITEMS) {
            throw SmodError("SMOD v2 submenu item count outside loader limits")
        }
        if (bssCfgOff + itemCount > bssSize) throw SmodError("SMOD v2 submenu config slice exceeds bss_size")
        if (cfgCallOff != 0L && ((cfgCallOff and 1) == 0L || cfgCallOff >= codeSize)) {
            throw SmodError("SMOD v2 submenu callback offset outside valid Thumb code range")
        }
        val tableLen = SUBMENU_HEADER + itemCount * SUBMENU_ITEM
        if (data.size < offset + tableLen + 4) throw SmodError("SMOD v2 submenu table truncated")
        for (idx in 0 until itemCount) {
            val at = offset + SUBMENU_HEADER + idx * SUBMENU_ITEM
            val optCount = data[at].toInt() and 0xFF
            val defaultVal = data[at + 1].toInt() and 0xFF
            if (optCount < 2 || optCount > SUBMENU_MAX_OPTS || defaultVal >= optCount) {
                throw SmodError("SMOD v2 submenu item $idx options out of bounds")
            }
        }
        if (fnv1a32(data, offset, offset + tableLen) != u32(data, offset + tableLen)) {
            throw SmodError("SMOD v2 submenu table fails FNV-1a checksum")
        }
        return offset + tableLen + 4
    }

    /** _decode_cstr(): up to the first NUL, ASCII with U+FFFD for other bytes, stripped. */
    private fun decodeName(data: ByteArray): String {
        val raw = data.copyOfRange(12, 44)
        val end = raw.indexOf(0).let { if (it < 0) raw.size else it }
        val text = buildString {
            for (i in 0 until end) {
                val b = raw[i].toInt() and 0xFF
                append(if (b < 0x80) b.toChar() else '�')
            }
        }.trim()
        return text.ifEmpty { "Unnamed Mod" }
    }

    /** Python's f"{value:#010x}". */
    fun hex32(value: Long): String = "0x%08x".format(value)

    fun sha256(data: ByteArray): String = MessageDigest.getInstance("SHA-256").digest(data).hex()

    private fun u32(data: ByteArray, at: Int): Long =
        ByteBuffer.wrap(data, at, 4).order(ByteOrder.LITTLE_ENDIAN).int.toLong() and 0xFFFFFFFFL

    private fun u16(data: ByteArray, at: Int): Int =
        ByteBuffer.wrap(data, at, 2).order(ByteOrder.LITTLE_ENDIAN).short.toInt() and 0xFFFF

    /** repr() of a Python str, for the refusal texts that quote a name. */
    fun pyRepr(s: String): String {
        val quote = if ('\'' in s && '"' !in s) '"' else '\''
        val sb = StringBuilder().append(quote)
        var i = 0
        while (i < s.length) {
            val cp = s.codePointAt(i)
            i += Character.charCount(cp)
            when {
                cp == quote.code -> sb.append('\\').append(quote)
                cp == '\\'.code -> sb.append("\\\\")
                cp == '\t'.code -> sb.append("\\t")
                cp == '\n'.code -> sb.append("\\n")
                cp == '\r'.code -> sb.append("\\r")
                cp < 0x20 || cp in 0x7F..0xA0 || cp == 0xAD -> sb.append("\\x%02x".format(cp))
                !printable(cp) -> sb.append(if (cp <= 0xFFFF) "\\u%04x".format(cp) else "\\U%08x".format(cp))
                else -> sb.appendCodePoint(cp)
            }
        }
        return sb.append(quote).toString()
    }

    private fun printable(cp: Int): Boolean = when (Character.getType(cp).toByte()) {
        Character.CONTROL, Character.FORMAT, Character.SURROGATE, Character.PRIVATE_USE,
        Character.UNASSIGNED, Character.LINE_SEPARATOR, Character.PARAGRAPH_SEPARATOR,
        -> false
        Character.SPACE_SEPARATOR -> cp == ' '.code
        else -> true
    }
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
            "shim_addr_hex" to Smod.hex32(shim),
            "entries" to entries.map(Smod::hex32),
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

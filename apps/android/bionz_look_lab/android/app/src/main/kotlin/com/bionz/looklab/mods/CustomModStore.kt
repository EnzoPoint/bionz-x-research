package com.bionz.looklab.mods

import java.io.File
import java.io.InputStream

/** A user-imported .mod kept in the app's storage, validated like the Mac's custom mods. */
class CustomMod(val filename: String, val info: SmodInfo) {
    val id: String get() = "${CustomModStore.ID_PREFIX}$filename"

    /** The fields of the Mac's _custom_entry() (catalog.py) the phone shows and plans with. */
    fun toMap(): Map<String, Any?> = linkedMapOf(
        "id" to id,
        "category" to "runtime_mod",
        "persistence" to "ram_only",
        "builtin" to false,
        "title" to info.name,
        "filename" to filename,
        "summary" to "Custom SMOD v${info.version} binary (${info.hookCount} hook(s), ${info.fileSize} B).",
        "details" to "User-imported .mod binary validated with SMOD header and FNV-1a checksum checks.",
        "status" to "custom",
        "target_note" to "Custom .mod · Verify target firmware before enabling",
        "exclusive_group" to null,
        "requires_ack" to false,
        "warning" to null,
        "default_enabled" to false,
        "available" to true,
        "unavailable_reason" to null,
        "path" to "${CustomModStore.DIR_NAME}/$filename",
        "smod" to info.toMap(),
    )
}

/**
 * The phone's "+ Add Custom .mod": the Mac's import_custom_mod_bytes(),
 * remove_custom_mod() and the custom part of build_catalog() (catalog.py),
 * over a folder of the app's private storage (files/custom_mods). Every file
 * is parsed again whenever it is listed or read for an install.
 */
class CustomModStore(private val dir: File) {

    /** The Android file picker cannot filter on ".mod": the Mac's drop zone check (app.js). */
    fun checkPickedName(displayName: String) {
        if (!displayName.lowercase().endsWith(".mod")) {
            throw SmodError("Ignored $displayName: only .mod binaries are supported.")
        }
    }

    /** import_custom_mod_bytes(): name rules, built-in names, SMOD checks, then an atomic save. */
    fun import(filename: String, data: ByteArray): CustomMod {
        val safe = Smod.validateModFilename(filename)
        if (safe.lowercase() in BUILTIN_MOD_FILENAMES) {
            throw SmodError("Filename ${Smod.pyRepr(safe)} is reserved by a built-in mod")
        }
        val info = parseCustom(data, safe)
        dir.mkdirs()
        val tmp = File(dir, ".$safe.tmp")
        tmp.writeBytes(data)
        if (!tmp.renameTo(File(dir, safe))) {
            tmp.delete()
            throw java.io.IOException("Could not save $safe in the app's storage")
        }
        return CustomMod(safe, info)
    }

    /** Reads at most 1 MiB + 1 bytes: a longer file is refused by the SMOD size check anyway. */
    fun import(filename: String, input: InputStream): CustomMod {
        checkPickedName(filename)
        return import(filename, readBounded(input))
    }

    /** build_catalog()'s custom part: sorted by lower-case name, built-in names and invalid files skipped. */
    fun list(): List<CustomMod> {
        val files = dir.listFiles { f -> f.isFile && f.name.endsWith(".mod") && !f.name.startsWith(".") }
            ?: return emptyList()
        return files.sortedBy { it.name.lowercase() }.mapNotNull { f ->
            if (f.name.lowercase() in BUILTIN_MOD_FILENAMES) return@mapNotNull null
            try {
                Smod.validateModFilename(f.name)
                CustomMod(f.name, parseCustom(readFile(f), f.name))
            } catch (_: SmodError) {
                null
            }
        }
    }

    /** The bytes of one listed custom mod, parsed again; null when it is gone or no longer valid. */
    fun read(filename: String): Pair<CustomMod, ByteArray>? {
        val file = File(dir, Smod.validateModFilename(filename))
        if (!file.isFile || filename.lowercase() in BUILTIN_MOD_FILENAMES) return null
        val data = readFile(file)
        return try {
            CustomMod(filename, parseCustom(data, filename)) to data
        } catch (_: SmodError) {
            null
        }
    }

    /** remove_custom_mod(): only "custom:<name>" ids; false when the file is not there. */
    fun remove(modId: String): Boolean {
        require(modId.startsWith(ID_PREFIX)) { "Only custom mods can be removed" }
        val file = File(dir, Smod.validateModFilename(modId.substringAfter(ID_PREFIX)))
        if (!file.isFile) return false
        return file.delete()
    }

    private fun readFile(file: File): ByteArray = file.inputStream().use(::readBounded)

    /** parse_smod(), then the phone's own refusal of a computer-only mod ([computerOnlyReason]). */
    private fun parseCustom(data: ByteArray, filename: String): SmodInfo {
        val info = Smod.parse(data, filename)
        computerOnlyReason(info.name, info.sha256)?.let { throw SmodError(it) }
        return info
    }

    companion object {
        const val DIR_NAME = "custom_mods"
        const val ID_PREFIX = "custom:"

        /**
         * catalog.BUILTIN_MOD_FILENAMES: the built-in mods' file names of both
         * catalog targets, lower case (checked against catalog.py by the tests).
         */
        val BUILTIN_MOD_FILENAMES: Set<String> = setOf(
            "arrivederci.mod", "menutouchfull.mod", "modstablook.mod", "opengate32.mod",
            "opengate_5400_test.mod", "opengatesensor.mod", "photonbin6mp.mod", "rcraw_enable_test.mod",
            "rcraw_w2_probe.mod", "rearlcd60fps.mod", "usbstreamingtest.mod",
        )

        /**
         * Arrivederci v5 as published (release mlv2-layout-build-5, the Mac's
         * ARRIVEDERCI_V5_ASSET) and its ILCE-6400A port (mods/ilce_6400a).
         */
        val COMPUTER_ONLY_SHA256: Set<String> = setOf(
            "46c41981e7b37231a6cadb0d033f514c5b05a17ecb38c85f68d909d64a0b64b7",
            "31beab47dd10e4ec43c0419e558ec64734430dd5e40d71bc31bd6e29585f5694",
        )

        const val COMPUTER_ONLY_REASON =
            "Arrivederci is computer only for now: it can leave its colour matrix saved in the camera's settings " +
                "(Backup.bin), and a phone install must be undone by a restart. Install it with the Mod Manager on a computer."

        /**
         * Why a .mod is not taken as a custom mod, whatever its file is called:
         * the phone leaves Arrivederci to the computer (controller ruling of
         * 30/11), so neither the published file nor a build whose own SMOD name
         * says Arrivederci is imported, listed or read for an install. Null for
         * every other file.
         */
        fun computerOnlyReason(smodName: String, sha256: String): String? =
            if (sha256.lowercase() in COMPUTER_ONLY_SHA256 || "arrivederci" in smodName.lowercase()) COMPUTER_ONLY_REASON else null

        fun readBounded(input: InputStream, limit: Int = Smod.MAX_TOTAL_BYTES + 1): ByteArray {
            val out = java.io.ByteArrayOutputStream()
            val buffer = ByteArray(64 * 1024)
            while (out.size() < limit) {
                val n = input.read(buffer, 0, minOf(buffer.size, limit - out.size()))
                if (n < 0) break
                out.write(buffer, 0, n)
            }
            return out.toByteArray()
        }
    }
}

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
        val info = Smod.parse(data, safe)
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
                CustomMod(f.name, Smod.parse(readFile(f), f.name))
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
            CustomMod(filename, Smod.parse(data, filename)) to data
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

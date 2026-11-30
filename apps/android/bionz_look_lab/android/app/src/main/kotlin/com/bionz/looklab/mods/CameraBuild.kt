package com.bionz.looklab.mods

import java.io.ByteArrayOutputStream

/**
 * The camera's internal build, read-only. ILCE-6400 firmware 2.00 exists as
 * two Sony builds, 8.2.5.7 (the public updater) and 8.2.6.0, that show the
 * same "2.00" and differ in their fixed addresses. Neither the Mac nor the
 * updater's QUERY_VERSION tells them apart. The phone does as the WiFiSync
 * mod does (mods/wifisync/wifisync_mod.c fnv_file_prefix(), LIBFSYS_FNV4096):
 * the FNV-1a 32 of the first 4096 bytes of /usr/lib/libInfraFsys.so, read
 * with OP_READ on the phone's own debugger client (so the Mac's frames keep
 * their ids), against the table tool/fetch_mods.py writes into
 * phone_mods.json from that source. An unknown fingerprint is an unknown
 * build: never guessed.
 */
object CameraBuild {
    /** The one file the phone fingerprints, and how much of it (the gate allows nothing more). */
    const val FILE = "/usr/lib/libInfraFsys.so"
    const val BYTES = 4096

    /** What each fingerprint means, from phone_mods.json ("build_probe"). */
    class Probe(val builds: Map<Long, String>) {
        fun buildOf(fingerprint: Long?): String? = fingerprint?.let { builds[it] }

        companion object {
            /** phone_mods.json's build_probe, or an error when it names another file or length than the gate allows. */
            fun parse(m: Map<String, Any?>): Probe {
                require(m["path"] == FILE && (m["bytes"] as? Number)?.toInt() == BYTES) {
                    "build_probe must read the first $BYTES bytes of $FILE"
                }
                val table = (m["fnv1a32"] as? Map<*, *>).orEmpty().entries.associate { (k, v) ->
                    k.toString().toLong(16) to v.toString()
                }
                require(table.isNotEmpty() && table.values.toSet().size == table.size) { "build_probe needs one fingerprint per build" }
                return Probe(table)
            }
        }
    }

    /** One read: the fingerprint when the 4096 bytes were read, the build when the table knows it. */
    class Reading(val fingerprint: Long?, val build: String?, val problem: String?) {
        val hex: String? get() = fingerprint?.let { "%08x".format(it) }
    }

    /**
     * Reads exactly [BYTES] bytes of [FILE] and looks the fingerprint up. A
     * camera that answers with an error or a shorter file gives no
     * fingerprint; a USB failure is thrown, as for every other read.
     */
    fun read(client: DebuggerClient, probe: Probe): Reading {
        val data = ByteArrayOutputStream()
        try {
            while (data.size() < BYTES) {
                val block = client.read(FILE, data.size().toLong(), minOf(DebuggerProtocol.MAX_DATA, BYTES - data.size()))
                if (block.isEmpty()) break
                data.write(block)
            }
        } catch (e: MscTransportException) {
            throw e
        } catch (e: Exception) {
            return Reading(null, null, "$FILE could not be read (${e.message ?: e.javaClass.simpleName})")
        }
        if (data.size() != BYTES) return Reading(null, null, "$FILE is shorter than $BYTES bytes")
        val fingerprint = Smod.fnv1a32(data.toByteArray())
        val build = probe.buildOf(fingerprint)
        return Reading(fingerprint, build, if (build == null) "fingerprint ${"%08x".format(fingerprint)} is not a known build" else null)
    }
}

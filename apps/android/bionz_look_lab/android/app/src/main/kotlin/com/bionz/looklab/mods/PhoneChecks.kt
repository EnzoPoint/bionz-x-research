package com.bionz.looklab.mods

/**
 * The phone's own checks around the Mac's install, from the controller's
 * rulings (USB_MODS_PARITY.md, intentional differences). Each one is a
 * read-only OP_READ sent on its own debugger client, so the Mac's frames keep
 * their ids, and each one stops the install where it stands (its message says
 * what was written by then).
 */
object PhoneChecks {
    const val MOUNTS = "/proc/mounts"
    const val LOADER_LOG = "/tmp_bt/mods/mod_loader.log"
    private const val MOUNTS_LIMIT = 64 * 1024
    private const val LOG_LIMIT = 256 * 1024
    private const val ENOENT = -2

    /**
     * Before the Mac's mkdir, the first command that writes: the two folders
     * it creates must land in RAM or nowhere ([stageStaysInRam]). The Mac
     * does not check. True when /tmp_bt is a tmpfs already: then the Mac's
     * mount fallback is not used (a new tmpfs would hide the one there).
     */
    fun requireStageInRam(client: DebuggerClient): Boolean {
        val mounts = readMounts(client)
        if (!stageStaysInRam(mounts)) throw notRam("Nothing was written.")
        return tmpBtIsRam(mounts)
    }

    /**
     * Before the first file is copied: /tmp_bt must be a tmpfs (RAM), so a
     * restart undoes the install. The Mac does not check; its mount
     * fallback stays, and this runs after it.
     */
    fun requireTmpBtInRam(client: DebuggerClient) {
        if (!tmpBtIsRam(readMounts(client))) throw notRam("No file was copied.")
    }

    private fun notRam(written: String) = MacFailure(
        "PhoneCheck",
        "/tmp_bt is not a RAM disk (tmpfs) on this camera, so a restart would not undo the install. " +
            "$written Restart the camera and detect it again.",
    )

    /** /proc/mounts whole, or nothing when it is longer than the phone reads (a later line could change the answer). */
    private fun readMounts(client: DebuggerClient): String {
        val (data, longer) = client.readAll(MOUNTS, MOUNTS_LIMIT)
        return if (longer) "" else data.toString(Charsets.UTF_8)
    }

    private class Mount(val point: String, val type: String, val options: List<String>)

    private fun mountRows(mounts: String): List<Mount> = mounts.lines().mapNotNull { line ->
        val parts = line.trim().split(Regex("\\s+"))
        if (parts.size < 4) null else Mount(parts[1], parts[2], parts[3].split(','))
    }

    /** Nothing but tmpfs is mounted inside /tmp_bt. */
    private fun onlyRamInside(rows: List<Mount>): Boolean = rows.none { it.point.startsWith("/tmp_bt/") && it.type != "tmpfs" }

    /** The last /proc/mounts line for /tmp_bt says tmpfs. */
    fun tmpBtIsRam(mounts: String): Boolean {
        val rows = mountRows(mounts)
        return onlyRamInside(rows) && rows.lastOrNull { it.point == "/tmp_bt" }?.type == "tmpfs"
    }

    /**
     * `mkdir -p /tmp_bt/mlv2 /tmp_bt/mods` cannot write anything a restart
     * keeps: /tmp_bt is a tmpfs already, or it is not mounted and "/" is
     * read-only, so the mkdir fails and the Mac's own tmpfs mount follows.
     */
    fun stageStaysInRam(mounts: String): Boolean {
        val rows = mountRows(mounts)
        if (!onlyRamInside(rows)) return false
        val tmpBt = rows.lastOrNull { it.point == "/tmp_bt" }
        if (tmpBt != null) return tmpBt.type == "tmpfs"
        return rows.lastOrNull { it.point == "/" }?.options?.contains("ro") == true
    }

    /**
     * Before a plan removes staged mods: Mod Loader keeps a switched-on mod
     * whose file is gone as "ERR", and switching it off then is unproven. Its
     * log names mods by address, not by file, so any mod still on stops the
     * removal (and an unreadable or overlong log does too). It runs twice:
     * before any write, and again just before the first file is removed
     * ([midInstall]), because copying Mod Loader first takes about a minute.
     */
    fun requireNoModOnBeforeRemoving(client: DebuggerClient, removing: List<String>, midInstall: Boolean = false) {
        if (removing.isEmpty()) return
        val text = try {
            val (data, longer) = client.readAll(LOADER_LOG, LOG_LIMIT)
            if (longer) null else data.toString(Charsets.UTF_8)
        } catch (e: DebuggerStatusException) {
            if (e.status == ENOENT) "" else null
        }
        val on = text?.let(::modsOn)
        if (on == null || on.isNotEmpty()) {
            val names = removing.joinToString()
            val advice = "On the camera: MENU > Mods, switch every mod OFF, or restart the camera; then detect it again."
            val message = if (midInstall) {
                "Mod Loader now reports a mod switched on (it does not say which file each one is), so $names was not removed " +
                    "from the camera's memory and the install stopped there. What was copied is in RAM only. $advice"
            } else {
                "This install would remove $names from the camera's memory, and Mod Loader " +
                    "reports mods switched on (it does not say which file each one is). $advice Nothing was written."
            }
            throw MacFailure("PhoneCheck", message)
        }
    }

    /** The addresses of the mods the loader log says are on: mod_on, auto_on and v1_import, less mod_off. */
    fun modsOn(log: String): Set<String> {
        val on = linkedSetOf<String>()
        for (line in log.lines()) {
            val parts = line.trim().split(Regex("\\s+"))
            val value = parts.getOrNull(1) ?: continue
            when (parts[0]) {
                "mod_on", "v1_import" -> on += value
                "auto_on" -> if (value.trimStart('0').isNotEmpty()) on += value
                "mod_off" -> on -= value
            }
        }
        return on
    }
}

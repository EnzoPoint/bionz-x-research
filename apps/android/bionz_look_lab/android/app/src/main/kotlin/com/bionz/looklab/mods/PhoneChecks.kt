package com.bionz.looklab.mods

/**
 * The phone's own checks around the Mac's install, from the controller's
 * rulings (USB_MODS_PARITY.md, intentional differences). Each one is a
 * read-only OP_READ sent on its own debugger client, so the Mac's frames keep
 * their ids, and each one stops the install before anything is written.
 */
object PhoneChecks {
    const val MOUNTS = "/proc/mounts"
    const val LOADER_LOG = "/tmp_bt/mods/mod_loader.log"
    private const val MOUNTS_LIMIT = 64 * 1024
    private const val LOG_LIMIT = 256 * 1024
    private const val ENOENT = -2

    /**
     * Before the first file is copied: /tmp_bt must be a tmpfs (RAM), so a
     * restart undoes the install. The Mac does not check; its mount
     * fallback stays, and this runs after it.
     */
    fun requireTmpBtInRam(client: DebuggerClient) {
        val (data, _) = client.readAll(MOUNTS, MOUNTS_LIMIT)
        if (!tmpBtIsRam(data.toString(Charsets.UTF_8))) {
            throw MacFailure(
                "PhoneCheck",
                "/tmp_bt is not a RAM disk (tmpfs) on this camera, so a restart would not undo the install. " +
                    "No file was copied. Restart the camera and detect it again.",
            )
        }
    }

    /** The last /proc/mounts line for /tmp_bt says tmpfs. */
    fun tmpBtIsRam(mounts: String): Boolean {
        val line = mounts.lines().map { it.trim().split(Regex("\\s+")) }.lastOrNull { it.getOrNull(1) == "/tmp_bt" }
        return line?.getOrNull(2) == "tmpfs"
    }

    /**
     * Before a plan removes staged mods: Mod Loader keeps a switched-on mod
     * whose file is gone as "ERR", and switching it off then is unproven. Its
     * log names mods by address, not by file, so any mod still on stops the
     * removal (and an unreadable or overlong log does too).
     */
    fun requireNoModOnBeforeRemoving(client: DebuggerClient, removing: List<String>) {
        if (removing.isEmpty()) return
        val text = try {
            val (data, longer) = client.readAll(LOADER_LOG, LOG_LIMIT)
            if (longer) null else data.toString(Charsets.UTF_8)
        } catch (e: DebuggerStatusException) {
            if (e.status == ENOENT) "" else null
        }
        val on = text?.let(::modsOn)
        if (on == null || on.isNotEmpty()) {
            throw MacFailure(
                "PhoneCheck",
                "This install would remove ${removing.joinToString()} from the camera's memory, and Mod Loader " +
                    "reports mods switched on (it does not say which file each one is). On the camera: MENU > Mods, " +
                    "switch every mod OFF, or restart the camera; then detect it again. Nothing was written.",
            )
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

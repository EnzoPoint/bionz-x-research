package com.bionz.looklab.mods

import java.io.File
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter

/** The Mod Loader v2 build the phone carries, validated like validate_mlv2_build(). */
class Mlv2BuildFiles(val core: ByteArray, val request: ByteArray, val guard: ByteArray, val buildJson: ByteArray, val label: String) {
    /** validate_mlv2_build() dict without "path" (throws its ValueError message). */
    fun status(): Map<String, Any?> = Mlv2Build.validate(
        mapOf("build.json" to buildJson, "core.bin" to core, "mlv2.req" to request, "mlv2_guard_arm" to guard),
    )
}

/**
 * Port of CameraService.execute_install() (camera_service.py:1284-1404) and
 * _sync_mlv2_and_mods() (1109-1282): the same debugger ops in the same order,
 * the same checks and messages, the same receipt (install-receipt-*.json,
 * json.dumps(indent=2)). Differences, all documented in USB_MODS_PARITY.md:
 * no PMCA tweaks and no debugger bootstrap (Senser), and "mlv2_build" names the
 * build the APK carries instead of a folder on a computer.
 */
class MacSync(
    private val session: () -> Pair<DebuggerClient, MemAllowList>,
    private val build: Mlv2BuildFiles,
    /** The bytes of a plan item ("path" as the catalog gave it). */
    private val readMod: (Map<String, Any?>) -> ByteArray,
    private val receiptsDir: File?,
    private val clock: Clock = RealClock,
    private val now: () -> LocalDateTime = { LocalDateTime.now() },
    private val progress: (step: String, status: String, message: String) -> Unit = { _, _, _ -> },
    private val chunks: (path: String, done: Int, total: Int) -> Unit = { _, _, _ -> },
    /** The phone's check before the Mac's mkdir, the first write ([PhoneChecks.requireStageInRam]); throws to stop. */
    private val beforeStage: () -> Boolean = { false },
    /** The phone's check before the first file is copied ([PhoneChecks.requireTmpBtInRam]); throws to stop. */
    private val beforeFirstWrite: () -> Unit = {},
    /** The phone's check just before the first of these files is removed ([PhoneChecks.requireNoModOnBeforeRemoving]); throws to stop. */
    private val beforeRemove: (List<String>) -> Unit = {},
) {
    val logs = mutableListOf<String>()

    /** A write command was sent (set before it goes out, so a write that failed half-way counts). */
    @Volatile
    var wrote = false
        private set

    /** The last step message, "[step] message": where a failure stopped. */
    val lastStep: String? get() = logs.lastOrNull()

    private fun emit(step: String, status: String, message: String) {
        logs += "[$step] $message"
        progress(step, status, message)
    }

    /** execute_install(plan, catalog, mlv2_status, confirmed_permanent). Returns the receipt (with receipt_path). */
    fun executeInstall(plan: Map<String, Any?>, mlv2Status: Map<String, Any?>, confirmedPermanent: Boolean): Map<String, Any?> {
        val blocking = (plan["blocking_errors"] as? List<*>).orEmpty()
        if (blocking.isNotEmpty()) throw MacFailure("RuntimeError", blocking.joinToString("; "))
        if (plan["requires_confirmation"] == true && !confirmedPermanent) {
            throw MacFailure("RuntimeError", "Explicit user confirmation is required before permanent writes or risky mods.")
        }
        val receipt = linkedMapOf<String, Any?>(
            "operation" to "one_click_install",
            "timestamp" to now().format(ISO_SECONDS),
            "camera_model" to plan["camera_model"],
            "status" to "started",
            "tweaks" to null,
            "bootstrap" to null,
            "mlv2_sync" to null,
            "logs" to logs,
        )
        emit("verify", "running", "Verifying local mod binaries and checksums...")
        for (item in items(plan, "mods_to_add") + items(plan, "mods_to_update")) verifiedMod(item)
        emit("verify", "done", "All selected mod binaries passed integrity checks.")
        if (plan["needs_debugger_bootstrap"] == true) {
            // The Mac would enter Senser here and write /setting. Never from the phone.
            throw MacFailure("RuntimeError", "The one-time USB debugger setup is done from a computer, with the Mod Manager.")
        }
        if (plan["needs_runtime_sync"] == true) {
            emit("mlv2_sync", "running", "Syncing Mod Loader v2 and toggled runtime mods (RAM-only)...")
            receipt["mlv2_sync"] = sync(plan, mlv2Status)
            emit("mlv2_sync", "done", "Mod Loader v2 and runtime mods synced and verified.")
        }
        receipt["status"] = "success"
        val out = receiptsDir?.let { uniqueReceiptPath(it, "install-receipt", now()) }
        out?.let {
            it.parentFile?.mkdirs()
            it.writeText(PyJson.dumps(receipt, 2) + "\n")
        }
        receipt["receipt_path"] = out?.path
        emit("receipt", "done", "Receipt saved to ${out?.path}")
        return receipt
    }

    /** _sync_mlv2_and_mods(plan, mlv2_status, emit). */
    fun sync(plan: Map<String, Any?>, @Suppress("UNUSED_PARAMETER") mlv2Status: Map<String, Any?>): Map<String, Any?> {
        val verified = try {
            build.status()
        } catch (e: IllegalArgumentException) {
            throw MacFailure("ValueError", e.message ?: "invalid build")
        }
        val targetId = (verified["target_id"] as? String)?.ifEmpty { null } ?: "ilce_6400"
        val layout = Mlv2Layouts.ALL[targetId] ?: Mlv2Layouts.ALL.getValue("ilce_6400")
        val entries = (verified["entry_ints"] as List<*>).map { it.asLong() }
        val pushed = mutableListOf<Any?>()
        val reloaded = mutableListOf<Any?>()
        val reloadPending = mutableListOf<Any?>()
        val removed = mutableListOf<Any?>()
        val receipt = linkedMapOf<String, Any?>(
            "mlv2_build" to build.label,
            "target_id" to targetId,
            "core_sha256" to verified["core_sha256"],
            "mods_pushed" to pushed,
            "mods_reloaded" to reloaded,
            "mods_removed" to removed,
        )

        val (dbg, allow) = session()
        receipt["uptime_before"] = exec(dbg, ExecCommand.CatUptime).trim()
        val imPid = MacDetect.findImPid(dbg)
        val im = MacDetect.readImLayout(dbg, imPid, targetId, allow)
        val viewBias = im["view_bias"]
        val testcmdBias = im["testcmd_bias"]
        if (viewBias == null || testcmdBias == null) {
            throw MacFailure("RuntimeError", "Could not locate viewUnified2.so / libtestcmd.so in /proc/$imPid/maps; aborting safely.")
        }
        receipt["im_pid"] = imPid.toLong()
        receipt["comm"] = "im.elf"
        receipt["view_base"] = pyHex(im.getValue("view_base")!!)
        receipt["testcmd_base"] = pyHex(im.getValue("testcmd_base")!!)
        receipt["view_bias"] = viewBias
        receipt["testcmd_bias"] = testcmdBias
        receipt["hooks_before"] = MacDetect.readHooks(dbg, imPid, viewBias, targetId)

        val alreadyRam = beforeStage()
        var writable = exec(dbg, ExecCommand.MakeStage)
        if ("OK" !in writable) {
            if (alreadyRam) {
                // Unlike the Mac: a tmpfs mounted over the one there would hide Sony's files and the staged mods.
                throw MacFailure(
                    "PhoneCheck",
                    "/tmp_bt is a RAM disk already but cannot take Mod Loader's folders (it may be full). " +
                        "No file was copied. Restart the camera (it empties /tmp_bt) and detect it again.",
                )
            }
            writable = exec(dbg, ExecCommand.MountStage)
        }
        if ("OK" !in writable) {
            throw MacFailure("RuntimeError", "/tmp_bt is not writable on camera (enable Bluetooth / disable Airplane Mode and retry).")
        }
        beforeFirstWrite()

        emit("mlv2_sync", "running", "Running mlv2_guard check against live firmware hooks...")
        try {
            push(dbg, UploadPath.GUARD, build.guard)
            push(dbg, UploadPath.REQUEST, build.request)
            exec(dbg, ExecCommand.ChmodGuard, check = true)
        } catch (e: Exception) {
            // Unlike the Mac, which leaves them: a guard cut short would hold most of the camera's 1 MiB /tmp_bt.
            if (e !is MscTransportException) runCatching { exec(dbg, ExecCommand.RemoveGuard) }
            throw e
        }
        val op: String
        try {
            val checkOut = exec(dbg, ExecCommand.Guard(GuardOp.CHECK))
            val state = checkOut.lines().firstOrNull { it.startsWith("STATE ") } ?: ""
            receipt["guard_check_state"] = state
            op = when {
                "hooks=stock" in state -> "install"
                "hooks=v1" in state -> "upgrade"
                "hooks=v2" in state && "shim=shim" in state -> "already"
                else -> throw MacFailure(
                    "RuntimeError",
                    "Refusing install: hook state is unrecognized (${Smod.pyRepr(state.ifEmpty { checkOut.trim() })}).",
                )
            }
            emit("mlv2_sync", "running", "Staging Mod Loader v2 core.bin atomically...")
            push(dbg, UploadPath.CORE_TMP, build.core)
            exec(dbg, ExecCommand.MoveCore, check = true)
            if (op != "already") {
                emit("mlv2_sync", "running", "Applying Mod Loader v2 hooks ($op)...")
                val opOut = exec(dbg, ExecCommand.Guard(if (op == "install") GuardOp.INSTALL else GuardOp.UPGRADE))
                receipt["guard_result"] = opOut.lines().firstOrNull { it.startsWith("MLV2_RESULT") } ?: ""
                val ok = "GUARD_EXIT=0" in opOut && ("INSTALLED" in opOut || "UPGRADED" in opOut)
                if (!ok) throw MacFailure("RuntimeError", "mlv2_guard $op failed: ${opOut.trim()}")
            } else {
                receipt["guard_result"] = "already_v2"
            }
        } finally {
            // Delete ~678 KiB mlv2_guard + mlv2.req before staging .mod files into /tmp_bt.
            exec(dbg, ExecCommand.RemoveGuard)
        }

        val toPush = items(plan, "mods_to_add").toMutableList()
        val reloadQueue = mutableListOf<Map<String, Any?>>()
        for (item in items(plan, "mods_to_update")) {
            if (op == "already" && verified["reload_capable"] == true) reloadQueue += item else toPush += item
        }
        for (item in toPush) {
            val name = modName(item)
            val bytes = verifiedMod(item)
            emit("mlv2_sync", "running", "Pushing ${name.name} with read-back verification...")
            push(dbg, UploadPath.modPart(name), bytes)
            exec(dbg, ExecCommand.MoveMod(name), check = true)
            pushed += linkedMapOf("filename" to name.name, "sha256" to VerifiedArtifacts.sha256(bytes))
        }
        val toRemove = items(plan, "mods_to_remove")
        if (toRemove.isNotEmpty()) beforeRemove(toRemove.map { it["filename"].toString() })
        for (item in toRemove) {
            val name = modName(item)
            emit("mlv2_sync", "running", "Removing toggled-OFF mod ${name.name} from /tmp_bt/mods/...")
            exec(dbg, ExecCommand.RemoveMod(name), check = true)
            removed += name.name
        }
        for (item in reloadQueue) {
            val name = modName(item)
            val bytes = verifiedMod(item)
            val smod = try {
                Smod.parse(bytes, name.name)
            } catch (e: SmodError) {
                throw MacFailure("SmodError", e.message ?: "invalid SMOD")
            }
            emit("mlv2_sync", "running", "Hot-reloading ${name.name} (open camera MENU if prompted)...")
            push(dbg, UploadPath.modPart(name), bytes)
            exec(dbg, ExecCommand.MoveMod(name), check = true)
            exec(dbg, ExecCommand.RemoveReloadResult, check = true)
            push(dbg, UploadPath.RELOAD_PART, (name.name + "\n").toByteArray(Charsets.US_ASCII))
            exec(dbg, ExecCommand.MoveReload, check = true)
            val deadline = clock.nowMs() + 30_000
            var result: Pair<String, Long>? = null
            while (clock.nowMs() < deadline) {
                val out = exec(dbg, ExecCommand.PollReload)
                result = if (out.isNotBlank()) parseReloadResult(out.lines().first()) else null
                if (result != null) break
                clock.sleepMs(500)
            }
            if (result == null) {
                // Unlike the Mac: the camera's MENU did not open in 30 s, but the new file is in place and the
                // reload request stays; Mod Loader picks it up when the MENU opens.
                emit("mlv2_sync", "running", "${name.name}: file updated; open the camera's MENU to load it.")
                reloadPending += name.name
                continue
            }
            if (result.first != "reload_ok") {
                throw MacFailure("RuntimeError", "Hot-reload failed or timed out for ${name.name}: ('${result.first}', ${result.second})")
            }
            val base = result.second
            if (base == 0L) throw MacFailure("RuntimeError", "Hot-reload returned invalid base 0x0 for ${name.name}")
            // The reloaded code is where MEM may now read too; hook targets are in the libraries.
            allow.reloaded(base, smod.codeSize)
            if (smod.hasReloc) {
                if (dbg.memory(imPid, base, 4).size != 4) {
                    throw MacFailure("RuntimeError", "Hot-reload could not read relocated code at ${pyHex(base)} for ${name.name}")
                }
            } else {
                val ok = reloadHooks(bytes).all { (target, size, expected) ->
                    dbg.memory(imPid, target, size).contentEquals(expected(base))
                }
                if (!ok) throw MacFailure("RuntimeError", "Hot-reload hook verification mismatch for ${name.name}")
            }
            reloaded += linkedMapOf("filename" to name.name, "base" to pyHex(base))
        }

        // Only when the MENU wait ran out: the Mac has no such key (it fails there).
        if (reloadPending.isNotEmpty()) receipt["mods_reload_pending"] = reloadPending

        val after = MacDetect.readHooks(dbg, imPid, viewBias, targetId)
        receipt["hooks_after"] = after
        val expect = Mlv2Layouts.expectedBranches(entries, testcmdBias)
        val pointsToV2 = layout.hooks.zip(expect).all { (def, e) -> after.getValue(def.first).unhex().copyOf(8).contentEquals(e) }
        receipt["hooks_point_to_v2"] = pointsToV2
        if (!pointsToV2) throw MacFailure("RuntimeError", "Post-install hook verification failed: branches do not point to MLv2 shim.")
        receipt["uptime_after"] = exec(dbg, ExecCommand.CatUptime).trim()
        receipt["ping"] = try {
            dbg.ping()
        } catch (_: DebuggerStatusException) {
            // A6400_USB_DEBUG_V1 returns ENOSYS on OP_PING; verify transport via OP_INFO.
            MacDetect.probeInfo(dbg)
        }
        return receipt
    }

    /** CameraService._exec(): decoded output; with check, status and flags must be 0. */
    private fun exec(dbg: DebuggerClient, command: ExecCommand, check: Boolean = false): String {
        if (!command.readOnly) wrote = true
        val r = dbg.exec(command)
        if (check && (r.status != 0 || r.flags != 0)) {
            throw MacFailure("RuntimeError", "Camera command failed (status=${r.status}, flags=${r.flags}): ${command.text}: ${r.output.trim()}")
        }
        return r.output
    }

    private fun push(dbg: DebuggerClient, path: UploadPath, data: ByteArray) {
        wrote = true
        dbg.push(path, data) { done, total -> chunks(path.path, done, total) }
    }

    /**
     * The file of a plan item, with the SHA-256 the plan names. The Mac checks
     * it in its verify step and reads the path again for the upload; the phone
     * checks every read, so the file copied is the one the owner confirmed.
     */
    private fun verifiedMod(item: Map<String, Any?>): ByteArray {
        val bytes = readMod(item)
        if (VerifiedArtifacts.sha256(bytes) != item["sha256"]) {
            throw MacFailure("RuntimeError", "SHA-256 mismatch on ${item["filename"]} before upload.")
        }
        return bytes
    }

    private fun modName(item: Map<String, Any?>): ModFileName = try {
        ModFileName(item["filename"].toString())
    } catch (e: IllegalArgumentException) {
        throw MacFailure("SmodError", e.message ?: "invalid mod file name")
    }

    @Suppress("UNCHECKED_CAST")
    private fun items(plan: Map<String, Any?>, key: String): List<Map<String, Any?>> =
        (plan[key] as? List<*>).orEmpty().map { it as Map<String, Any?> }

    companion object {
        private val ISO_SECONDS = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss")
        private val STAMP = DateTimeFormatter.ofPattern("yyyyMMdd-HHmmss")

        /** Python hex(): "0x15585000", "-0x61000". */
        fun pyHex(v: Long): String = if (v < 0) "-0x" + (-v).toString(16) else "0x" + v.toString(16)

        /** tools.research.reload_mod.parse_result(). */
        fun parseReloadResult(text: String): Pair<String, Long>? {
            val parts = text.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }
            if (parts.size != 2 || !parts[0].startsWith("reload_")) return null
            return parts[0] to (parts[1].toLongOrNull(16) ?: return null)
        }

        /** parse_smod_v2() hooks with hook_bytes(): (target, size, bytes the core writes for a base). */
        fun reloadHooks(data: ByteArray): List<Triple<Long, Int, (Long) -> ByteArray>> {
            val b = java.nio.ByteBuffer.wrap(data).order(java.nio.ByteOrder.LITTLE_ENDIAN)
            val count = b.getInt(64)
            return (0 until count).map { i ->
                val off = 68 + 40 * i
                val target = b.getInt(off).toLong() and 0xFFFFFFFFL
                val size = data[off + 4].toInt() and 0xFF
                val fixup = data[off + 5].toInt() and 0xFF
                val tmpl = data.copyOfRange(off + 24, off + 24 + size)
                Triple(target, size) { base: Long ->
                    val out = tmpl.copyOf()
                    if (fixup != Smod.V2_NO_FIXUP) {
                        val bb = java.nio.ByteBuffer.wrap(out).order(java.nio.ByteOrder.LITTLE_ENDIAN)
                        bb.putInt(fixup, ((bb.getInt(fixup).toLong() + base) and 0xFFFFFFFFL).toInt())
                    }
                    out
                }
            }
        }

        /** _unique_receipt_path(): <dir>/<prefix>-YYYYmmdd-HHMMSS[-n].json. */
        fun uniqueReceiptPath(dir: File, prefix: String, now: LocalDateTime = LocalDateTime.now()): File {
            dir.mkdirs()
            val stamp = now.format(STAMP)
            var candidate = File(dir, "$prefix-$stamp.json")
            var counter = 1
            while (candidate.exists()) {
                candidate = File(dir, "$prefix-$stamp-$counter.json")
                counter++
            }
            return candidate
        }
    }
}

package com.bionz.looklab.mods

/** Install steps, in order; the Dart side shows them as progress. */
enum class InstallStep(val wire: String) {
    CHECK_FILES("check_files"),
    PREFLIGHT("preflight"),
    STAGE("stage"),
    PUSH_GUARD("push_guard"),
    PUSH_REQUEST("push_request"),
    GUARD_CHECK("guard_check"),
    PUSH_CORE("push_core"),
    GUARD_INSTALL("guard_install"),
    VERIFY_HOOKS("verify_hooks"),
    CLEANUP("cleanup"),
    PUSH_MOD("push_mod"),
    VERIFY("verify"),
    DONE("done"),
}

/** [done] of [total] units inside [step]. */
data class InstallProgress(val step: InstallStep, val done: Int, val total: Int)

/** Refused before anything was written, or a check failed: the reason, in plain words. */
class InstallRefused(message: String) : RuntimeException(message)

/**
 * Installs Mod Loader v2 and MenuTouchFull.mod into the camera's RAM, as the
 * protocol map's phone POC describes it (the Mac's _sync_mlv2_and_mods() with
 * stricter refusals):
 *
 * 1. Read-only preflight in the same session: Sony camera, ILCE-6400, debugger
 *    INFO, uptime, exactly one im.elf, the FW 2.00 (8.2.5.7) library layout,
 *    /tmp_bt a RAM tmpfs.
 * 2. mkdir /tmp_bt/mlv2 /tmp_bt/mods; no tmpfs mount if that fails.
 * 3. Upload mlv2_guard and mlv2.req (echo -ne chunks, read back), chmod 700.
 * 4. `mlv2_guard check`: hooks=stock -> install; hooks=v2 shim=shim -> already;
 *    anything else (v1, unknown) -> stop and leave it to the Mac.
 * 5. Upload core.bin.tmp, mv to core.bin.
 * 6. `mlv2_guard install` (stock only): GUARD_EXIT=0 and INSTALLED required.
 * 7. `mlv2_guard check` again: hooks=v2 shim=shim required (the phone does
 *    not read the hook bytes with MEM; the guard reads them).
 * 8. Always, once the guard was uploaded: rm -f mlv2_guard mlv2.req; also the
 *    temporary core after a failure.
 * 9. Upload .MenuTouchFull.mod.part, mv to MenuTouchFull.mod (rm the part on
 *    failure).
 * 10. Verify: mod file SHA-256 read back, uptime grew (no restart), INFO.
 *
 * With a [ModSyncRequest], steps 9 and 10 follow the Mac's plan lists
 * instead of the touch mod alone: after the preflight the staged copies of
 * the request's names are read (read-only) and planned; then each added or
 * updated mod is uploaded as in step 9, each removed one is `rm -f`, and each
 * upload and removal is checked in step 10. The receipt facts carry the Mac's
 * mods_pushed, mods_removed and mods_reloaded (always empty: the phone never
 * hot-reloads; see [ModSyncPlan]).
 *
 * Every write is an [ExecCommand] template under /tmp_bt. Everything is in
 * RAM: turning the camera off clears it.
 */
class ModInstaller(
    private val ext: SonyExtTransport,
    private val client: DebuggerClient,
    private val artifacts: VerifiedArtifacts,
    private val log: (String) -> Unit,
    private val progress: (InstallProgress) -> Unit = {},
    /** Model from the scan's fallback (USB product string) if GetModelInfo fails here. */
    private val fallbackModel: String? = null,
    private val release: Release = ReleaseBuild5.RELEASE,
    /** Mods to sync (the Mac's plan lists); null: the touch mod of [release] only. */
    private val sync: ModSyncRequest? = null,
) {
    /** What happened, for the result and the receipt. */
    val facts = linkedMapOf<String, Any?>()
    var wrote = false
        private set
    var cleanup = "not needed"
        private set

    private class Preflight(val imPid: Int, val uptime: Double)

    /** Runs the whole sequence; throws on refusal or failure, after cleaning up. */
    fun run() {
        val pre = preflight()
        val plan = planMods()
        step(InstallStep.STAGE)
        val stage = client.exec(ExecCommand.MakeStage)
        wrote = true
        if (stage.status != 0 || "OK" !in stage.output) {
            throw InstallRefused("/tmp_bt is not writable. Turn the camera's Airplane Mode off and restart it.")
        }
        val loaderAlready = installLoader()
        val pushed = syncMods(plan, loaderAlready)
        verify(pre, pushed, plan.remove)
        step(InstallStep.DONE)
    }

    private fun preflight(): Preflight {
        step(InstallStep.PREFLIGHT)
        val inquiry = ext.inquiry()
        if (!inquiry.isSonyCamera) throw InstallRefused("Not a Sony camera in Mass Storage mode.")
        val model = try {
            ext.modelInfo().model
        } catch (e: MscTransportException) {
            throw e
        } catch (e: Exception) {
            log("Preflight: model info failed (${e.message}), fallback ${fallbackModel ?: "none"}")
            fallbackModel
        }
        facts["model"] = model
        if (model != TARGET_MODEL) throw InstallRefused("This install is only for the $TARGET_MODEL (camera says ${model ?: "nothing"}).")
        val info = DebuggerText.parseInfo(client.info())
        facts["debugger"] = info.version
        if (info.problems.isNotEmpty()) throw InstallRefused("Unexpected USB debugger: ${info.problems.joinToString()}.")
        val uptime = readUptime()
        facts["uptime_before"] = uptime
        val pid = when (val found = DebuggerText.findImElf(client.processes().text())) {
            is DebuggerText.ImElf.Found -> found.pid
            DebuggerText.ImElf.Missing -> throw InstallRefused("The camera program im.elf is not running.")
            is DebuggerText.ImElf.Several -> throw InstallRefused("Several im.elf processes: ${found.pids}.")
        }
        val comm = client.read(ReadablePaths.comm(pid), 0, 64).toString(Charsets.UTF_8).trim()
        if (comm != "im.elf") throw InstallRefused("Process $pid is \"$comm\", not im.elf.")
        facts["im_pid"] = pid
        val (maps, _) = client.readAll(ReadablePaths.maps(pid), CameraScanner.MAPS_LIMIT)
        val layout = DebuggerText.parseLayout(maps.toString(Charsets.UTF_8))
        facts["view_bias"] = layout.viewBias?.let(DebuggerText::signedHex)
        facts["testcmd_bias"] = layout.testcmdBias?.let(DebuggerText::signedHex)
        layoutProblem(layout.viewBias, layout.testcmdBias)?.let { throw InstallRefused(it) }
        val (mounts, _) = client.readAll(ReadablePaths.MOUNTS, CameraScanner.MOUNTS_LIMIT)
        val tmpBt = DebuggerText.tmpBtMount(mounts.toString(Charsets.UTF_8))
        facts["tmp_bt_mount"] = tmpBt
        if (!DebuggerText.isRamDisk(tmpBt)) {
            throw InstallRefused("/tmp_bt is not in RAM. Turn the camera's Airplane Mode off and restart it.")
        }
        log("Preflight passed: $model, im.elf $pid, uptime $uptime s, layout of FW 2.00 (8.2.5.7)")
        return Preflight(pid, uptime)
    }

    /** True when the guard found Mod Loader v2 already in place. */
    private fun installLoader(): Boolean {
        var guardUploaded = false
        var coreTmpUploaded = false
        var already = false
        try {
            step(InstallStep.PUSH_GUARD)
            guardUploaded = true
            client.push(UploadPath.GUARD, artifacts[release.guard]) { done, total ->
                progress(InstallProgress(InstallStep.PUSH_GUARD, done, total))
            }
            step(InstallStep.PUSH_REQUEST)
            client.push(UploadPath.REQUEST, artifacts[release.request])
            client.execChecked(ExecCommand.ChmodGuard)

            step(InstallStep.GUARD_CHECK)
            val state = guardState(client.exec(ExecCommand.Guard(GuardOp.CHECK)).output)
            facts["guard_check_state"] = state
            already = when {
                "hooks=stock" in state -> false
                "hooks=v2" in state && "shim=shim" in state -> true
                else -> throw InstallRefused("Mod Loader hooks in an unexpected state ($state). Nothing was patched; use the Mac.")
            }

            step(InstallStep.PUSH_CORE)
            coreTmpUploaded = true
            client.push(UploadPath.CORE_TMP, artifacts[release.core])
            client.execChecked(ExecCommand.MoveCore)
            coreTmpUploaded = false

            step(InstallStep.GUARD_INSTALL)
            if (already) {
                facts["guard_result"] = "already_v2"
            } else {
                val out = client.exec(ExecCommand.Guard(GuardOp.INSTALL)).output
                facts["guard_result"] = out.lines().firstOrNull { it.startsWith("MLV2_RESULT") }.orEmpty()
                if ("GUARD_EXIT=0" !in out || "INSTALLED" !in out) {
                    throw ExecFailedException("mlv2_guard install failed: ${out.trim().lines().takeLast(4).joinToString(" | ")}")
                }
            }

            step(InstallStep.VERIFY_HOOKS)
            val after = guardState(client.exec(ExecCommand.Guard(GuardOp.CHECK)).output)
            facts["guard_state_after"] = after
            if ("hooks=v2" !in after || "shim=shim" !in after) {
                throw ExecFailedException("After install the guard reads \"$after\", not hooks=v2 shim=shim.")
            }
        } finally {
            if (guardUploaded || coreTmpUploaded) {
                step(InstallStep.CLEANUP)
                val steps = buildList {
                    if (coreTmpUploaded) add(ExecCommand.RemoveCoreTmp)
                    if (guardUploaded) add(ExecCommand.RemoveGuard)
                }
                cleanup = steps.map(::bestEffort).let { r -> if (r.all { it }) "done" else "failed: restart the camera to clear its RAM" }
                log("Cleanup: $cleanup")
            }
        }
        return already
    }

    /**
     * Read-only, before any write: the touch mod alone without a request;
     * otherwise the staged copies of the request's names, then its plan.
     */
    private fun planMods(): ModSyncPlan {
        val request = sync
            ?: return ModSyncPlan(add = listOf(ModUpload(ModFileName(release.touchMod.name), artifacts[release.touchMod])))
        val staged = linkedMapOf<String, String>()
        for (name in request.probe) {
            val bytes = try {
                client.readAll(name.path, MAX_MOD_BYTES + 1).first
            } catch (e: DebuggerStatusException) {
                if (e.status != ENOENT) throw e
                continue
            }
            staged[name.name] = VerifiedArtifacts.sha256(bytes)
        }
        facts["staged_mods"] = staged.map { (n, sha) -> mapOf("filename" to n, "sha256" to sha) }
        log("Staged mods: ${staged.keys.ifEmpty { listOf("none") }.joinToString()}")
        return request.plan(staged)
    }

    /** The mod part of _sync_mlv2_and_mods(): pushes (add, then update), then removals. */
    private fun syncMods(plan: ModSyncPlan, loaderAlready: Boolean): List<ModUpload> {
        step(InstallStep.PUSH_MOD)
        val pushed = mutableListOf<Map<String, String>>()
        val removed = mutableListOf<String>()
        if (sync != null) {
            facts["mods_pushed"] = pushed
            facts["mods_removed"] = removed
            facts["mods_reloaded"] = emptyList<Any>()
            facts["mods_kept"] = plan.keep
        }
        if (loaderAlready && plan.update.isNotEmpty() && reloadCapable()) {
            throw InstallRefused(
                "Mod Loader was already running and ${plan.update.joinToString { it.name.name }} is on the camera in " +
                    "another version. The Mac swaps it with a hot reload, which the phone cannot check. " +
                    "No mod was changed: restart the camera (it clears its RAM), then install again.",
            )
        }
        val toPush = plan.add + plan.update
        val total = toPush.size + plan.remove.size
        for (mod in toPush) {
            try {
                client.push(UploadPath.modPart(mod.name), mod.bytes)
                client.execChecked(ExecCommand.MoveMod(mod.name))
            } catch (e: Exception) {
                if (e !is MscTransportException) bestEffort(ExecCommand.RemoveModPart(mod.name))
                throw e
            }
            pushed += mapOf("filename" to mod.name.name, "sha256" to mod.sha256)
            progress(InstallProgress(InstallStep.PUSH_MOD, pushed.size, total))
        }
        for (name in plan.remove) {
            client.execChecked(ExecCommand.RemoveMod(name))
            removed += name.name
            progress(InstallProgress(InstallStep.PUSH_MOD, pushed.size + removed.size, total))
        }
        return toPush
    }

    /** validate_mlv2_build()'s reload_capable: the core knows the hot-reload request path. */
    private fun reloadCapable(): Boolean =
        artifacts[release.core].toString(Charsets.ISO_8859_1).contains(RELOAD_MARKER)

    private fun verify(pre: Preflight, pushed: List<ModUpload>, removed: List<ModFileName>) {
        step(InstallStep.VERIFY)
        for (mod in pushed) {
            val (bytes, longer) = client.readAll(mod.name.path, mod.bytes.size + 1)
            val sha = VerifiedArtifacts.sha256(bytes)
            if (sync == null) facts["mod_sha256"] = sha
            if (longer || sha != mod.sha256) {
                val what = if (sync == null) "the release" else "the file sent"
                throw ExecFailedException("${mod.name.name} on the camera does not match $what (sha256 $sha).")
            }
        }
        for (name in removed) {
            val gone = try {
                client.read(name.path, 0, 1)
                false
            } catch (e: DebuggerStatusException) {
                if (e.status != ENOENT) throw e
                true
            }
            if (!gone) throw ExecFailedException("${name.name} is still in /tmp_bt/mods after rm -f.")
        }
        val uptime = readUptime()
        facts["uptime_after"] = uptime
        if (uptime <= pre.uptime) throw ExecFailedException("The camera's uptime went back: it restarted during the install.")
        facts["debugger_after"] = DebuggerText.parseInfo(client.info()).version
    }

    private fun readUptime(): Double =
        client.read(ReadablePaths.UPTIME, 0, 64).toString(Charsets.UTF_8).trim().split(Regex("\\s+"))
            .firstOrNull()?.toDoubleOrNull() ?: throw InstallRefused("Could not read /proc/uptime.")

    /** Cleanup must not hide the first failure; a dead USB link just fails it. */
    private fun bestEffort(command: ExecCommand): Boolean = try {
        client.execChecked(command)
        true
    } catch (e: Exception) {
        log("Cleanup `$command` failed: ${e.message}")
        false
    }

    private fun step(step: InstallStep) {
        log("Install step: ${step.wire}")
        progress(InstallProgress(step, 0, 1))
    }

    companion object {
        const val TARGET_MODEL = "ILCE-6400"
        private const val ENOENT = -2
        private const val MAX_MOD_BYTES = 1024 * 1024

        /** tools_bundle.RELOAD_MARKER. */
        const val RELOAD_MARKER = "/tmp_bt/mlv2/reload"

        /**
         * The library layout the release was checked on: viewUnified2.so and
         * libtestcmd.so biases of FW 2.00 (8.2.5.7) on the owner's camera, the
         * same in all twelve Mac install receipts (protocol map 3.2). The guard
         * still checks the exact original bytes before patching.
         */
        const val EXPECTED_VIEW_BIAS = -0x61000L
        const val EXPECTED_TESTCMD_BIAS = 0x27B8000L

        fun guardState(output: String): String =
            output.lines().firstOrNull { it.startsWith("STATE ") }?.trim() ?: output.trim().lines().lastOrNull().orEmpty()

        fun layoutProblem(viewBias: Long?, testcmdBias: Long?): String? =
            if (viewBias == EXPECTED_VIEW_BIAS && testcmdBias == EXPECTED_TESTCMD_BIAS) {
                null
            } else {
                "Camera software layout differs from FW 2.00 (8.2.5.7) as the release was checked " +
                    "(view ${viewBias?.let(DebuggerText::signedHex)}, testcmd ${testcmdBias?.let(DebuggerText::signedHex)})."
            }

        /** Why the Install button stays off after a scan; empty when it can be offered. */
        fun blockers(report: ScanReport, artifactProblems: List<String>): List<String> = buildList {
            if (report.stage != Stage.DONE) add("The camera was not read")
            if (report.model != TARGET_MODEL) add("Only for the $TARGET_MODEL (camera: ${report.model ?: "not read"})")
            if (!report.debuggerReachable) add("The USB debugger does not answer")
            if (report.imElfPid == null) add("The camera program im.elf was not found")
            layoutProblem(report.viewBias, report.testcmdBias)?.let { if (report.imElfPid != null) add(it) }
            if (report.tmpBtIsRam != true) add("/tmp_bt is not in RAM")
            addAll(artifactProblems)
        }
    }
}

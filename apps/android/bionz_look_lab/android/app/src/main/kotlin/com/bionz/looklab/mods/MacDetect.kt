package com.bionz.looklab.mods

import java.nio.ByteBuffer
import java.nio.ByteOrder

/** src/a6400/targets/usb_debugger_compat.py USB_DEBUGGER_TARGETS (the fields detection uses). */
data class DebuggerTarget(
    val targetId: String,
    val modelName: String,
    val firmwareVersions: List<String>,
    val qualification: String,
    val bootstrapMode: String,
)

object DebuggerTargets {
    val ALL = listOf(
        DebuggerTarget("ilce_6400", "ILCE-6400", listOf("2.00"), "verified", "senser_ff01"),
        DebuggerTarget("ilce_7c", "ILCE-7C", listOf("2.00"), "verified", "senser_ff01"),
        DebuggerTarget("ilce_6400a", "ILCE-6400A", listOf("1.01"), "reference", "jiritsu_ram_only"),
        DebuggerTarget("zv_e10", "ZV-E10", listOf("2.00", "2.01", "2.02", "2.03"), "verified", "senser_ff01"),
    )

    /** find_debugger_target_by_model(). */
    fun find(modelName: String, firmwareVersion: String? = null): DebuggerTarget? {
        val model = modelName.trim().uppercase()
        if (model.isEmpty()) return null
        val fw = firmwareVersion?.trim()
        val candidates = ALL.filter { it.modelName.uppercase() == model }
        if (candidates.isEmpty()) return null
        if (fw != null) candidates.firstOrNull { fw in it.firmwareVersions }?.let { return it }
        return candidates.first()
    }
}

/** camera_service.py TARGET_MLV2_LAYOUTS: reference bases and the three hooks (address, size). */
object Mlv2Layouts {
    class Layout(val refViewBase: Long, val refTestcmdBase: Long, val hooks: List<Triple<String, Long, Int>>)

    val ALL = mapOf(
        "ilce_6400" to Layout(
            0x155E6000L, 0x05660000L,
            listOf(Triple("set_root", 0x15B91654L, 16), Triple("refresh", 0x15B91A80L, 16), Triple("open_item", 0x15B92044L, 12)),
        ),
        "ilce_6400a" to Layout(
            0x12F46000L, 0x05D74000L,
            listOf(Triple("set_root", 0x134F58A4L, 16), Triple("refresh", 0x134F5CD0L, 16), Triple("open_item", 0x134F6294L, 12)),
        ),
    )

    /** _expected_v2_branches(): DF F8 00 F0 + (entry + testcmd bias) little-endian. */
    fun expectedBranches(entries: List<Long>, testcmdBias: Long): List<ByteArray> = entries.map { e ->
        byteArrayOf(0xDF.toByte(), 0xF8.toByte(), 0x00, 0xF0.toByte()) +
            ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(((e + testcmdBias) and 0xFFFFFFFFL).toInt()).array()
    }
}

/** A Python exception as camera_service.py formats it: "Type: message". */
class MacFailure(val type: String, message: String) : RuntimeException(message) {
    override fun toString() = "$type: $message"
}

fun describe(e: Throwable): String = when (e) {
    is MacFailure -> e.toString()
    is DebuggerStatusException -> "DebuggerError: ${e.message}"
    is DebuggerProtocolException -> "ProtocolError: ${e.message}"
    is SonyBusyException -> "TimeoutError: ${e.message}"
    is MscCommandException -> "MscException: Mass storage error: Sense 0x%x 0x%x 0x%x".format(e.sense.key, e.sense.asc, e.sense.ascq)
    else -> "${e.javaClass.simpleName}: ${e.message}"
}

/**
 * PMCA's mass-storage side, exactly as detect_msc_camera() and connect_device()
 * drive it on the Mac: listDevices() (TEST UNIT READY, INQUIRY 5, INQUIRY
 * 5+n, TEST UNIT READY), SonyExtCmdCamera.getCameraInfo() and
 * SonyUpdaterCamera.init() / getFirmwareVersion() (feature 0, INIT and
 * QUERY_VERSION only).
 */
class PmcaIdentity(private val bot: MscBulkOnly, private val ext: SonyExtTransport) {

    /**
     * pmca.commands.usb.listDevices() for one mass-storage device: MscDevice(drv)
     * (reset: TEST UNIT READY), getDeviceInfo() (INQUIRY 5, then 5 + additional
     * length), SonyMscExtCmdDevice(drv) (TEST UNIT READY). Null when PMCA would
     * not take it as a camera (isSonyMscCamera()).
     */
    fun listDevices(): InquiryInfo? {
        bot.transfer(MscCommands.TEST_UNIT_READY, null, 0)
        val head = inquiry(5)
        val full = inquiry(5 + (head[4].toInt() and 0xFF))
        val info = InquiryInfo(
            full.copyOfRange(8, 16).toString(Charsets.ISO_8859_1).trimEnd(' ', '\u0000'),
            full.copyOfRange(16, minOf(32, full.size)).toString(Charsets.ISO_8859_1).trimEnd(' ', '\u0000'),
            if (full.size >= 36) full.copyOfRange(32, 36).toString(Charsets.ISO_8859_1).trimEnd(' ', '\u0000') else "",
        )
        if (!info.isSonyCamera) return null
        bot.transfer(MscCommands.TEST_UNIT_READY, null, 0)
        return info
    }

    private fun inquiry(size: Int): ByteArray {
        val r = bot.transfer(MscCommands.inquiry(size), null, size)
        if (!r.sense.ok) throw MscCommandException(r.sense, "INQUIRY")
        return r.data ?: ByteArray(0)
    }

    /**
     * tools/setup_usb_debugger.detect_msc_camera(): the model from GetModelInfo;
     * the firmware from the updater only for bodies whose bootstrap mode is
     * senser_ff01 (or unknown), as the Mac does.
     */
    fun detectMscCamera(): Map<String, String> {
        listDevices() ?: throw MacFailure(
            "RuntimeError",
            "No Sony camera found in Mass Storage / MTP mode. Connect the camera in normal Mass Storage mode and try again.",
        )
        val info = ext.modelInfo()
        val identity = linkedMapOf("model_name" to info.model.trim(), "model_code" to info.productCode.trim(), "firmware_version" to "")
        val spec = DebuggerTargets.find(identity.getValue("model_name"))
        if (spec != null && spec.bootstrapMode != "senser_ff01") return identity
        updater(MscCommands.UPDATER_INIT, 0x1)
        val qv = updater(MscCommands.UPDATER_QUERY_VERSION, 0x20)
        val b = ByteBuffer.wrap(qv).order(ByteOrder.LITTLE_ENDIAN)
        val oldMinor = b.getShort(0).toInt() and 0xFFFF
        val oldMajor = b.getShort(2).toInt() and 0xFFFF
        identity["firmware_version"] = "%x.%02x".format(oldMajor, oldMinor)
        return identity
    }

    /** SonyUpdaterCamera._sendCommand(): 32-byte header out, 512 bytes in, responseId must be ERR_OK (1). */
    private fun updater(packet: ByteArray, command: Int): ByteArray {
        val reply = ext.retryWhileBusy(MscCommands.UPDATER, packet, MscCommands.UPDATER_REPLY_SIZE, "Sony updater")
        if (reply.size < 32) throw MacFailure("Exception", "Short updater response")
        val b = ByteBuffer.wrap(reply).order(ByteOrder.LITTLE_ENDIAN)
        val bodySize = b.getInt(0)
        val responseId = b.getShort(8).toInt() and 0xFFFF
        if (responseId != 1) {
            if (responseId == 0x101) throw MacFailure("SonyUpdaterSequenceError", "Wrong updater command sequence")
            throw MacFailure("Exception", "Response error: 0x%x".format(responseId))
        }
        val body = reply.copyOfRange(32, minOf(reply.size, 32 + bodySize))
        val need = if (command == 0x1) 20 else 8
        if (body.size < need) throw MacFailure("error", "unpack requires a buffer of $need bytes")
        return body
    }
}

/**
 * CameraService.detect_camera() and its helpers, on the phone: the same
 * debugger ops in the same order, the same dict. The debugger session opens
 * with PMCA's listDevices() again, as connect_device() does on the Mac.
 */
class MacDetect(
    private val identity: () -> Map<String, String>,
    private val debuggerSession: () -> Pair<DebuggerClient, MemAllowList>,
) {
    /** detect_camera(mlv2_status). */
    fun detectCamera(mlv2Status: Map<String, Any?>?): Map<String, Any?> {
        val targetId = (mlv2Status?.get("target_id") as? String) ?: "ilce_6400"
        var msc: Map<String, String>? = null
        var mscError: String? = null
        try {
            msc = identity()
        } catch (e: MscTransportException) {
            throw e
        } catch (e: Exception) {
            mscError = describe(e)
        }
        val mscModel = msc?.get("model_name").orEmpty()
        val mscFw = msc?.get("firmware_version").orEmpty()
        val mscSpec = if (mscModel.isNotEmpty()) DebuggerTargets.find(mscModel, mscFw.ifEmpty { null }) else null
        val inspectTarget = mscSpec?.targetId ?: if (mscModel.isNotEmpty()) "unknown" else targetId

        var details: Map<String, Any?>? = null
        var dbgError: String? = null
        try {
            val (client, allow) = debuggerSession()
            details = inspectDebuggerState(client, allow, inspectTarget)
        } catch (e: MscTransportException) {
            throw e
        } catch (e: Exception) {
            dbgError = describe(e)
        }

        if (details != null) {
            val defaultModel = if (targetId == "ilce_6400a") "ILCE-6400A" else "ILCE-6400"
            val modelName = mscModel.ifEmpty { defaultModel }
            val spec = if (mscModel.isNotEmpty()) mscSpec else DebuggerTargets.find(modelName, mscFw.ifEmpty { null })
            var hookState = "unknown"
            @Suppress("UNCHECKED_CAST")
            val hooks = details["hooks"] as Map<String, String>
            val testcmdBias = details["testcmd_bias"] as Long?
            val hookDefs = Mlv2Layouts.ALL[inspectTarget]?.hooks.orEmpty()
            if (mlv2Status != null && mlv2Status["available"] == true && inspectTarget == targetId &&
                hookDefs.isNotEmpty() && hooks.isNotEmpty() && testcmdBias != null
            ) {
                val entries = (mlv2Status["entry_ints"] as? List<*>).orEmpty().map { it.asLong() }
                val expect = Mlv2Layouts.expectedBranches(entries, testcmdBias)
                if (entries.size == 3 && hookDefs.size == 3 && expect.size == 3 &&
                    hooks.keys == hookDefs.map { it.first }.toSet() &&
                    hookDefs.zip(expect).all { (def, e) -> hooks.getValue(def.first).unhex().copyOf(8).contentEquals(e) }
                ) {
                    hookState = "v2"
                }
            }
            if (hookState == "unknown" && details["core_present"] == true) hookState = "v2_core_staged"
            return linkedMapOf(
                "connected" to true,
                "state" to "debugger_ready",
                "transport" to "native_debugger",
                "debugger_active" to true,
                "model_name" to modelName,
                "model_code" to msc?.get("model_code").orEmpty(),
                "firmware_version" to mscFw,
                "qualification" to (spec?.qualification ?: "verified"),
                "bootstrap_mode" to (spec?.bootstrapMode ?: "senser_ff01"),
                "mlv2_hook_state" to hookState,
                "staged_mods" to details["staged_mods"],
                "uptime" to details["uptime"],
                "im_pid" to details["im_pid"],
                "im_comm" to details["im_comm"],
                "debugger_info" to details["debugger_info"],
                "log_tail" to details["log_tail"],
                "detail" to "Native USB debugger active in normal Mass Storage mode.",
            )
        }

        if (msc != null) {
            val modelName = msc["model_name"].orEmpty().ifEmpty { "Unknown Sony Camera" }
            val firmware = msc["firmware_version"].orEmpty()
            val spec = DebuggerTargets.find(modelName, firmware.ifEmpty { null })
            val common = { state: String, qualification: String, mode: String, detail: String ->
                linkedMapOf<String, Any?>(
                    "connected" to true, "state" to state, "transport" to "msc", "debugger_active" to false,
                    "model_name" to modelName, "model_code" to msc["model_code"].orEmpty(), "firmware_version" to firmware,
                    "qualification" to qualification, "bootstrap_mode" to mode, "mlv2_hook_state" to "none",
                    "staged_mods" to emptyList<Any?>(), "detail" to detail,
                )
            }
            if (spec != null && spec.bootstrapMode != "senser_ff01") {
                return common(
                    "msc_blocked", spec.qualification, spec.bootstrapMode,
                    "${spec.modelName} uses ${spec.bootstrapMode} and does not allow the Senser FileControl debugger installer. " +
                        "Runtime mod deployment is blocked.",
                )
            }
            if (spec != null) {
                return common(
                    "msc_verified", spec.qualification, spec.bootstrapMode,
                    "$modelName detected in Mass Storage mode. 1-Click Install will bootstrap the native USB debugger (once) " +
                        "and deploy Mod Loader v2.",
                )
            }
            return common(
                "msc_unsupported", "unverified", "unknown",
                "$modelName is not yet qualified for automatic debugger install. " +
                    "Use Tools -> Collect Onboarding Bundle for a safe read-only dump.",
            )
        }
        return linkedMapOf(
            "connected" to false, "state" to "offline", "transport" to "none", "debugger_active" to false,
            "model_name" to null, "model_code" to null, "firmware_version" to null, "qualification" to null,
            "bootstrap_mode" to null, "mlv2_hook_state" to "none", "staged_mods" to emptyList<Any?>(),
            "detail" to (mscError ?: dbgError ?: "No Sony camera detected. Connect via USB in Mass Storage mode."),
        )
    }

    companion object {
        /** _probe_debugger_info(). */
        fun probeInfo(client: DebuggerClient): String = client.info().trim()

        /** _find_im_pid(): exactly one "pid im.elf", confirmed with `cat /proc/<pid>/comm`. */
        fun findImPid(client: DebuggerClient): Int {
            val pids = client.processes().text().lines().mapNotNull { line ->
                val parts = line.trim().split(Regex("\\s+"), limit = 2)
                if (parts.size == 2 && parts[0].isNotEmpty() && parts[0].all(Char::isDigit) && parts[1].trim() == "im.elf") {
                    parts[0].toInt()
                } else {
                    null
                }
            }
            if (pids.isEmpty()) throw MacFailure("RuntimeError", "No running 'im.elf' process found on camera; aborting safely.")
            if (pids.size > 1) throw MacFailure("RuntimeError", "Multiple 'im.elf' processes found (${pids.joinToString(", ", "[", "]")}); aborting safely.")
            val pid = pids[0]
            val comm = client.exec(ExecCommand.CatComm(pid)).output.trim()
            if (comm != "im.elf") throw MacFailure("RuntimeError", "PID $pid is ${Smod.pyRepr(comm)}, expected 'im.elf'; aborting safely.")
            return pid
        }

        /**
         * _read_im_layout(): bases from /proc/<pid>/maps (512 KiB), biases
         * against the target's references. The same maps set where MEM may
         * read in this session ([MemAllowList.target]).
         */
        fun readImLayout(client: DebuggerClient, imPid: Int, targetId: String, allow: MemAllowList? = null): Map<String, Long?> {
            val spec = Mlv2Layouts.ALL[targetId] ?: Mlv2Layouts.ALL.getValue("ilce_6400")
            val (maps, _) = client.readAll(ReadablePaths.maps(imPid), 512 * 1024)
            allow?.target(imPid, maps.toString(Charsets.UTF_8))
            var view: Long? = null
            var testcmd: Long? = null
            for (line in maps.toString(Charsets.UTF_8).lines()) {
                val parts = line.trim().split(Regex("\\s+"))
                if (parts.size < 6 || parts[2] != "00000000") continue
                val base = parts[0].substringBefore('-').toLongOrNull(16) ?: continue
                val path = parts[5]
                if (path.endsWith("/viewUnified2.so") && view == null) view = base
                else if (path.endsWith("/libtestcmd.so") && testcmd == null) testcmd = base
            }
            return linkedMapOf(
                "im_pid" to imPid.toLong(),
                "view_base" to view,
                "testcmd_base" to testcmd,
                "view_bias" to view?.minus(spec.refViewBase),
                "testcmd_bias" to testcmd?.minus(spec.refTestcmdBase),
            )
        }

        /** _read_hooks(): MEM reads of the three hooks at reference + view bias. */
        fun readHooks(client: DebuggerClient, imPid: Int, viewBias: Long, targetId: String): Map<String, String> {
            val hooks = (Mlv2Layouts.ALL[targetId] ?: Mlv2Layouts.ALL.getValue("ilce_6400")).hooks
            return hooks.associate { (name, addr, size) ->
                val at = (addr + viewBias) and 0xFFFFFFFFL
                name to client.memory(imPid, at, size).hex()
            }.toMap(LinkedHashMap())
        }

        /** _inspect_debugger_state(). */
        fun inspectDebuggerState(client: DebuggerClient, allow: MemAllowList, targetId: String): Map<String, Any?> {
            val info = probeInfo(client)
            val uptimeParts = client.exec(ExecCommand.CatUptime).output.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }
            val uptime = uptimeParts.firstOrNull() ?: ""
            var imPid: Int? = null
            var comm = ""
            var viewBias: Long? = null
            var testcmdBias: Long? = null
            var hooks: Map<String, String> = emptyMap()
            try {
                imPid = findImPid(client)
                comm = "im.elf"
                if (targetId in Mlv2Layouts.ALL) {
                    val layout = readImLayout(client, imPid, targetId, allow)
                    viewBias = layout["view_bias"]
                    testcmdBias = layout["testcmd_bias"]
                    if (viewBias != null) hooks = readHooks(client, imPid, viewBias, targetId)
                }
            } catch (e: MscTransportException) {
                throw e
            } catch (_: MacFailure) {
            } catch (_: DebuggerStatusException) {
            } catch (_: DebuggerProtocolException) {
            }
            val corePresent = client.exec(ExecCommand.TestCore).output.trim() == "YES"
            val rawMods = client.exec(ExecCommand.ListMods).output
            val staged = mutableListOf<Map<String, Any?>>()
            for (line in rawMods.lines()) {
                val remote = line.trim()
                if (!remote.endsWith(".mod")) continue
                val fname = remote.substringAfterLast('/')
                var digest: String? = null
                var size: Long? = null
                try {
                    val (blob, truncated) = client.readAll(remote, 1024 * 1024)
                    digest = if (truncated) null else VerifiedArtifacts.sha256(blob)
                    size = blob.size.toLong()
                } catch (e: MscTransportException) {
                    throw e
                } catch (_: Exception) {
                    digest = null
                    size = null
                }
                staged += linkedMapOf("filename" to fname, "remote_path" to remote, "bytes" to size, "sha256" to digest)
            }
            val logTail = client.exec(ExecCommand.TailLoaderLog).output.trim()
            return linkedMapOf(
                "debugger_info" to info,
                "uptime" to uptime,
                "im_pid" to imPid?.toLong(),
                "im_comm" to comm,
                "view_bias" to viewBias,
                "testcmd_bias" to testcmdBias,
                "hooks" to hooks,
                "core_present" to corePresent,
                "staged_mods" to staged,
                "log_tail" to logTail,
            )
        }
    }
}

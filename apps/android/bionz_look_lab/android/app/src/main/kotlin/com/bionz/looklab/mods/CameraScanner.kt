package com.bionz.looklab.mods

import java.security.MessageDigest
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** What the scan needs from Android's UsbManager, so tests can use fakes. */
interface UsbHost {
    fun devices(): List<DeviceInfo>
    fun hasPermission(device: DeviceInfo): Boolean

    /**
     * Shows Android's USB permission dialog; [onResult] runs once, on any thread.
     * Returns a function that stops listening for the answer.
     */
    fun requestPermission(device: DeviceInfo, onResult: (Boolean) -> Unit): () -> Unit

    /** Opens the device and claims the interface with force = true. Throws on failure. */
    fun open(device: DeviceInfo, selection: Selection.Msc): UsbLink

    /**
     * Removable storage volumes Android knows, as "description: state"
     * (mounted, unmountable, ...). Read only, for the log.
     */
    fun storageVolumes(): List<String> = emptyList()
}

enum class PermissionOutcome { ALREADY_GRANTED, GRANTED, DENIED, TIMED_OUT, UNPLUGGED }

/** Waits for Android's answer to the USB permission dialog, on the scan thread. */
class PermissionGate(private val host: UsbHost, private val timeoutMs: Long = 60_000) {

    private class Pending {
        val latch = CountDownLatch(1)

        @Volatile
        var outcome: PermissionOutcome = PermissionOutcome.TIMED_OUT

        fun finish(value: PermissionOutcome) {
            synchronized(this) {
                if (latch.count == 0L) return
                outcome = value
                latch.countDown()
            }
        }
    }

    @Volatile
    private var pending: Pending? = null

    fun await(device: DeviceInfo): PermissionOutcome {
        if (host.hasPermission(device)) return PermissionOutcome.ALREADY_GRANTED
        val request = Pending()
        pending = request
        var stopListening: () -> Unit = {}
        try {
            stopListening = host.requestPermission(device) { granted ->
                request.finish(if (granted) PermissionOutcome.GRANTED else PermissionOutcome.DENIED)
            }
            request.latch.await(timeoutMs, TimeUnit.MILLISECONDS)
            return request.outcome
        } finally {
            pending = null
            stopListening()
        }
    }

    /** The camera was unplugged while the dialog was open. */
    fun cancel() {
        pending?.finish(PermissionOutcome.UNPLUGGED)
    }
}

/**
 * The read-only camera scan behind scanCamera(). It mirrors the Mac's
 * CameraService.detect_camera() and _inspect_debugger_state(), with every
 * shell command replaced by an OP_READ of one allowlisted file:
 *
 * 1. TEST UNIT READY, INQUIRY and Sony GetModelInfo (feature 1) for the model.
 * 2. Debugger OP_INFO (reachable, version, ops).
 * 3. OP_PS to find im.elf, OP_READ /proc/<pid>/comm to confirm it and
 *    /proc/<pid>/maps for the viewUnified2.so and libtestcmd.so biases.
 * 4. OP_READ /proc/uptime and /proc/mounts (/tmp_bt must be a tmpfs).
 * 5. OP_READ one byte of /tmp_bt/mlv2/core.bin (Mod Loader staged or not),
 *    the staged MenuTouchFull.mod (SHA-256) and mod_loader.log (last 20 lines).
 *
 * Not done here: hook bytes (needs OP_MEM, a ptrace attach), the firmware
 * version (needs the updater command set), anything that writes.
 * Nothing in this class can write: see [CommandGate] and [ReadOnlyOp].
 */
class CameraScanner(
    private val host: UsbHost,
    private val clock: Clock = RealClock,
    permissionTimeoutMs: Long = 60_000,
    /** Release files for the touch-mod install: problems, empty when all match their pins. */
    private val artifactProblems: () -> List<String> = { listOf("Release files are not in this build") },
    /**
     * More .mod names to look for in /tmp_bt/mods besides [KNOWN_MOD_FILES]
     * (the phone's custom mods): a directory cannot be READ.
     */
    private val extraModFiles: () -> List<String> = { emptyList() },
) {
    private val gate = PermissionGate(host, permissionTimeoutMs)
    private val lock = Any()

    /**
     * The camera interface this app holds while the camera stays plugged in.
     * Holding the claim keeps Android's storage driver off the camera's card
     * (Samsung offers to "set up", i.e. format, a card it cannot mount).
     * Nothing is sent to the camera while it is only held.
     */
    private var held: Pair<DeviceInfo, UsbLink>? = null

    @Volatile
    private var current: DeviceInfo? = null

    @Volatile
    private var unplugged = false

    /** True while the interface of [deviceName] is claimed by this app. */
    fun isHeld(deviceName: String): Boolean = synchronized(lock) { held?.first?.name == deviceName }

    /** Android reported a detach: stop waiting, release the interface, end any scan. */
    fun onDetached(deviceName: String) {
        if (current?.name == deviceName) {
            unplugged = true
            gate.cancel()
        }
        synchronized(lock) {
            if (held?.first?.name == deviceName) dropHeld()
        }
    }

    /** Releases the held interface (app closing). */
    fun release() = synchronized(lock) { dropHeld() }

    private fun dropHeld() {
        held?.second?.close()
        held = null
    }

    /**
     * Passive check for the Mods tab: lists USB devices and, when Android
     * already allows it, claims the camera's interface at once. Sends no
     * command to the camera and never shows the permission dialog.
     */
    fun peek(): ScanReport {
        val report = ScanReport(clock)
        report.log("Passive check: nothing is sent to the camera.")
        val (device, selection) = selectCamera(report) ?: return report
        if (host.hasPermission(device)) {
            claimAndHold(device, selection, report)
        } else {
            report.log("USB permission not granted yet: the interface is not claimed.")
        }
        logVolumes(report)
        report.interfaceHeld = isHeld(device.name)
        return report.finish(Stage.NOT_READ, "Camera on USB, not read yet.")
    }

    /** The read-only scan behind "Detect camera". */
    fun scan(): ScanReport {
        val report = ScanReport(clock)
        unplugged = false
        report.log("Read-only scan: no write, exec or memory operation exists in this step.")
        val (device, selection) = selectCamera(report) ?: return report
        current = device
        try {
            val permission = gate.await(device)
            report.log("USB permission: $permission")
            when (permission) {
                PermissionOutcome.ALREADY_GRANTED, PermissionOutcome.GRANTED -> Unit
                PermissionOutcome.DENIED -> return report.finish(Stage.PERMISSION_DENIED, "USB access was refused.")
                PermissionOutcome.TIMED_OUT -> return report.finish(Stage.PERMISSION_DENIED, "No answer to the USB permission dialog.")
                PermissionOutcome.UNPLUGGED -> return report.finish(Stage.UNPLUGGED, "The camera was unplugged.")
            }
            val link = claimAndHold(device, selection, report)
                ?: return report.finish(Stage.OPEN_FAILED, "Could not open the camera's USB interface: ${report.openError}")
            logVolumes(report)
            val result = inspect(link, device, report)
            if (result.stage == Stage.TRANSPORT_ERROR || result.stage == Stage.UNPLUGGED) {
                // A broken exchange leaves the pipe in an unknown state: start clean next time.
                synchronized(lock) { if (held?.second === link) dropHeld() }
                report.log("Interface released after the failure.")
            } else {
                report.log("Done. The interface stays claimed until the camera is unplugged.")
            }
            report.interfaceHeld = isHeld(device.name)
            if (result.stage == Stage.DONE) {
                report.installBlockers = ModInstaller.blockers(result, artifactProblems())
                report.log("Install from the phone: ${if (report.installBlockers.isEmpty()) "possible" else report.installBlockers.joinToString("; ")}")
            }
            return result
        } finally {
            current = null
        }
    }

    /**
     * Installs Mod Loader v2 and MenuTouchFull.mod, or the mods of [sync]
     * (see [ModInstaller]), on the held link. Release files are checked
     * first, before any USB command.
     */
    fun install(
        source: ArtifactSource,
        fallbackModel: String?,
        release: Release = ReleaseBuild5.RELEASE,
        sync: ModSyncRequest? = null,
        onProgress: (InstallProgress) -> Unit = {},
    ): InstallResult {
        val report = ScanReport(clock)
        report.log("Install of Mod Loader v2 and ${release.touchMod.name} (${release.tag}).")
        onProgress(InstallProgress(InstallStep.CHECK_FILES, 0, 1))
        val artifacts = VerifiedArtifacts.load(source, release.all)
            ?: return InstallResult.refused(
                report,
                InstallStep.CHECK_FILES,
                "Release files: " + VerifiedArtifacts.problems(source, release.all).joinToString("; "),
            )
        val (device, selection) = selectCamera(report)
            ?: return InstallResult.refused(report, InstallStep.PREFLIGHT, report.message ?: "No camera")
        current = device
        unplugged = false
        try {
            if (!host.hasPermission(device)) {
                return InstallResult.refused(report, InstallStep.PREFLIGHT, "USB access is not granted: detect the camera first.")
            }
            val link = claimAndHold(device, selection, report)
                ?: return InstallResult.refused(report, InstallStep.PREFLIGHT, "Could not open the camera's USB interface: ${report.openError}")
            val bot = MscBulkOnly(link, log = report::log, onCommand = report::count, allowWrites = true)
            val ext = SonyExtTransport(bot, clock)
            val client = DebuggerClient(ext::debuggerExchange, report::log, allowWrites = true)
            var last = InstallStep.PREFLIGHT
            val installer = ModInstaller(ext, client, artifacts, report::log, { p ->
                last = p.step
                onProgress(p)
            }, fallbackModel, release, sync)
            return try {
                installer.run()
                report.log(
                    if (sync == null) {
                        "Install done. On the camera: MENU > Mods > Menu Touch Full > ON."
                    } else {
                        "Install done. On the camera: MENU > Mods, then switch each mod on."
                    },
                )
                InstallResult(true, InstallStep.DONE, "Installed", installer, report)
            } catch (e: Exception) {
                val message = when {
                    e is MscTransportException && unplugged -> "The camera was unplugged during the install. Restart the camera: everything was in RAM."
                    e is MscTransportException -> "USB exchange failed: ${e.message}. Restart the camera: everything was in RAM."
                    else -> e.message ?: e.javaClass.simpleName
                }
                if (e is MscTransportException) synchronized(lock) { if (held?.second === link) dropHeld() }
                report.log("Install stopped at ${last.wire}: $message")
                InstallResult(false, last, message, installer, report)
            }
        } finally {
            current = null
        }
    }

    /** The camera to talk to, or null after finishing [report] with the reason. */
    private fun selectCamera(report: ScanReport): Pair<DeviceInfo, Selection.Msc>? {
        val sony = UsbSelection.sonyDevices(host.devices())
        sony.forEach { report.log("Sony USB device ${it.describe()}") }
        report.usbDevices = sony.map { it.describe() }
        val picked = UsbSelection.pick(sony)
        if (picked == null) {
            synchronized(lock) { dropHeld() }
            report.finish(Stage.NO_CAMERA, "No Sony camera on USB.")
            return null
        }
        val (device, selection) = picked
        report.usbVendorId = device.vendorId
        report.usbProductId = device.productId
        if (selection is Selection.Refused) {
            report.finish(Stage.UNSUPPORTED_MODE, selection.reason)
            return null
        }
        return device to (selection as Selection.Msc)
    }

    /** The held link for [device], claiming the interface (force) if needed. */
    private fun claimAndHold(device: DeviceInfo, selection: Selection.Msc, report: ScanReport): UsbLink? =
        synchronized(lock) {
            held?.let { (heldDevice, link) ->
                if (heldDevice.name == device.name) {
                    report.log("Interface already claimed since the camera was plugged in.")
                    return link
                }
                dropHeld()
            }
            val link = try {
                host.open(device, selection)
            } catch (e: Exception) {
                report.openError = e.message
                report.log("Could not claim the interface: ${e.message}")
                return null
            }
            held = device to link
            report.log(
                "Claimed interface ${selection.interfaceIndex} (force), bulk in %02x, bulk out %02x"
                    .format(selection.inEndpoint, selection.outEndpoint),
            )
            link
        }

    private fun logVolumes(report: ScanReport) {
        val volumes = try {
            host.storageVolumes()
        } catch (e: Exception) {
            listOf("unreadable: ${e.message}")
        }
        report.storageVolumes = volumes
        report.log("Android removable volumes: ${volumes.ifEmpty { listOf("none") }.joinToString("; ")}")
    }

    private fun inspect(pipe: BulkPipe, device: DeviceInfo, report: ScanReport): ScanReport {
        val bot = MscBulkOnly(pipe, log = report::log, onCommand = report::count)
        val ext = SonyExtTransport(bot, clock)
        try {
            val ready = ext.testUnitReady()
            if (!ready.ok) report.log("TEST UNIT READY sense $ready (no SD card answers 02/3a/00; not an error)")
            val inquiry = ext.inquiry()
            report.inquiry = "${inquiry.vendor} ${inquiry.product} ${inquiry.revision}".trim()
            if (!inquiry.isSonyCamera) {
                return report.finish(Stage.NOT_A_CAMERA, "This Sony device is not a camera in Mass Storage mode (${report.inquiry}).")
            }
            readModel(ext, report)
            if (report.model == null) modelFromUsbName(device, report)
            val client = DebuggerClient({ frame -> ext.debuggerExchange(frame) }, report::log)
            if (!readDebugger(client, report)) return report.finish(Stage.DONE, null)
            step(report, "Process check") { readImElf(client, report) }
            step(report, "Mount check") { readMounts(client, report) }
            step(report, "Mod Loader check") { readModLoader(client, report) }
            return report.finish(Stage.DONE, null)
        } catch (e: MscTransportException) {
            return transportFailure(report, e)
        }
    }

    /** Runs one read; a camera-side refusal is logged, a USB failure ends the scan. */
    private inline fun step(report: ScanReport, name: String, block: () -> Unit) {
        try {
            block()
        } catch (e: MscTransportException) {
            throw e
        } catch (e: Exception) {
            report.log("$name: ${e.message}")
        }
    }

    private fun readModel(ext: SonyExtTransport, report: ScanReport) {
        try {
            val model = ext.modelInfo()
            report.model = model.model
            report.modelSource = "sony_model_info"
            report.productCode = model.productCode
            report.log(
                "Model info: ${model.model}, product code ${model.productCode}, reply header ${model.header}, " +
                    "busy request ${model.busyRequests}x, busy reply ${model.busyReplies}x (serial not kept)",
            )
        } catch (e: MscTransportException) {
            throw e
        } catch (e: Exception) {
            report.modelError = "${e.javaClass.simpleName}: ${e.message}"
            report.log("Model info failed: ${report.modelError}")
        }
    }

    /**
     * Fallback when GetModelInfo gives nothing: the USB product string
     * Android read at enumeration, only if it looks like a Sony model name.
     * INQUIRY only says "DSC" and the debugger's INFO has no model, so
     * neither can stand in.
     */
    private fun modelFromUsbName(device: DeviceInfo, report: ScanReport) {
        val name = device.productName?.trim()
        if (name != null && SONY_MODEL.matches(name)) {
            report.model = name
            report.modelSource = "usb_product_name"
            report.log("Model from the USB product string: $name")
        } else {
            report.log("No model: USB product string is ${name?.let { "\"$it\"" } ?: "absent"}")
        }
    }

    /** False when the debugger does not answer: the rest needs it. */
    private fun readDebugger(client: DebuggerClient, report: ScanReport): Boolean {
        try {
            val info = DebuggerText.parseInfo(client.info())
            report.debuggerReachable = true
            report.debuggerVersion = info.version
            report.debuggerPid = info.pid
            report.debuggerOps = info.ops
            report.debuggerProblems = info.problems
            report.log("Debugger INFO: ${info.banner} ${info.values}")
            return true
        } catch (e: MscTransportException) {
            throw e
        } catch (e: MscCommandException) {
            report.debuggerError = if (e.sense.illegalCommand) {
                "The debugger is not running (feature 0x23 not registered). Check Airplane Mode is OFF, then restart the camera."
            } else {
                e.message
            }
        } catch (e: Exception) {
            report.debuggerError = e.message
        }
        report.log("Debugger: ${report.debuggerError}")
        return false
    }

    private fun readImElf(client: DebuggerClient, report: ScanReport) {
        val uptime = client.read(ReadablePaths.UPTIME, 0, 64).toString(Charsets.UTF_8).trim()
        report.uptimeSeconds = uptime.split(Regex("\\s+")).firstOrNull()
        val ps = client.processes()
        val text = ps.text()
        report.log("PS: ${text.lines().count { it.isNotBlank() }} processes" + if (ps.truncated) " (truncated)" else "")
        when (val found = DebuggerText.findImElf(text)) {
            is DebuggerText.ImElf.Found -> {
                val comm = client.read(ReadablePaths.comm(found.pid), 0, 64).toString(Charsets.UTF_8).trim()
                if (comm != "im.elf") {
                    report.imElfNote = "Process ${found.pid} is now \"$comm\", not im.elf."
                    return
                }
                report.imElfPid = found.pid
                val (maps, longer) = client.readAll(ReadablePaths.maps(found.pid), MAPS_LIMIT)
                val layout = DebuggerText.parseLayout(maps.toString(Charsets.UTF_8))
                report.viewBias = layout.viewBias
                report.testcmdBias = layout.testcmdBias
                report.log(
                    "im.elf maps: ${maps.size} bytes" + (if (longer) " (limit reached)" else "") +
                        ", view bias ${layout.viewBias?.let(DebuggerText::signedHex)}" +
                        ", testcmd bias ${layout.testcmdBias?.let(DebuggerText::signedHex)}",
                )
            }
            DebuggerText.ImElf.Missing -> report.imElfNote = "im.elf is not running."
            is DebuggerText.ImElf.Several -> report.imElfNote = "Several im.elf processes: ${found.pids}."
        }
    }

    private fun readMounts(client: DebuggerClient, report: ScanReport) {
        val (mounts, _) = client.readAll(ReadablePaths.MOUNTS, MOUNTS_LIMIT)
        val line = DebuggerText.tmpBtMount(mounts.toString(Charsets.UTF_8))
        report.tmpBtMount = line
        report.tmpBtIsRam = DebuggerText.isRamDisk(line)
        report.log("/tmp_bt mount: ${line ?: "none"}")
    }

    /**
     * Read-only evidence of Mod Loader, strongest first: its own log in
     * /tmp_bt (RAM, so from this boot), the known .mod files, the core file.
     * core.bin alone is not enough: once loaded the core lives in anonymous
     * memory, so its file says nothing either way.
     */
    private fun readModLoader(client: DebuggerClient, report: ScanReport) {
        report.modLoaderStaged = presence(client, ReadablePaths.MOD_LOADER_CORE)
        val names = (KNOWN_MOD_FILES + extraModFiles().filter { runCatching { ModFileName(it) }.isSuccess }).distinct()
        report.stagedModFiles = names.filter { presence(client, ReadablePaths.stagedMod(it)) }
        report.log("Known mod files in /tmp_bt/mods: ${report.stagedModFiles.ifEmpty { listOf("none") }.joinToString()}")
        // Their SHA-256, for plan_install()'s staged_mods (same, other, or unknown version).
        report.stagedModHashes = report.stagedModFiles.associateWith { name ->
            val (bytes, _) = client.readAll(ReadablePaths.stagedMod(name), POC_MOD_LIMIT + 1)
            MessageDigest.getInstance("SHA-256").digest(bytes).hex()
        }
        val modPath = ReadablePaths.stagedMod(POC_MOD_NAME)
        report.pocModStaged = POC_MOD_NAME in report.stagedModFiles
        if (report.pocModStaged == true) {
            val (bytes, longer) = client.readAll(modPath, POC_MOD_LIMIT)
            val sha = MessageDigest.getInstance("SHA-256").digest(bytes).hex()
            report.pocModMatchesRelease = !longer && sha == POC_MOD_SHA256
            report.log("$POC_MOD_NAME: ${bytes.size} bytes, sha256 $sha")
        }
        report.loaderLogSeen = presence(client, ReadablePaths.MOD_LOADER_LOG)
        if (report.loaderLogSeen == true) {
            val (log, longer) = client.readAll(ReadablePaths.MOD_LOADER_LOG, LOG_LIMIT)
            val text = log.toString(Charsets.UTF_8)
            val evidence = DebuggerText.parseLoaderLog(text)
            report.loaderSeenInLog = evidence.coreLoaded
            report.modsSwitchedOn = evidence.modsOn
            report.loaderLogProblems = evidence.problems
            report.modLoaderLogTail = DebuggerText.tail(text)
            report.log(
                "mod_loader.log: ${log.size} bytes, core loaded ${evidence.coreLoaded}, " +
                    "mods on ${evidence.modsOn}, problems ${evidence.problems.size}",
            )
            if (longer) report.log("mod_loader.log is longer than $LOG_LIMIT bytes; only the start was read.")
        } else {
            report.log("mod_loader.log: absent")
        }
    }

    /** One byte read: true if the file exists, false on -ENOENT. */
    private fun presence(client: DebuggerClient, path: String): Boolean = try {
        client.read(path, 0, 1)
        true
    } catch (e: DebuggerStatusException) {
        if (e.status != ENOENT) throw e
        false
    }

    private fun transportFailure(report: ScanReport, e: MscTransportException): ScanReport =
        if (unplugged) {
            report.finish(Stage.UNPLUGGED, "The camera was unplugged during the scan.")
        } else {
            report.finish(Stage.TRANSPORT_ERROR, "USB exchange failed: ${e.message}. Unplug and replug the camera.")
        }

    companion object {
        private const val ENOENT = -2
        private val SONY_MODEL = Regex("^(ILCE|ILME|ILCA|ZV|DSC|NEX|SLT)-[A-Z0-9]{2,}$")
        const val LOG_LIMIT = 64 * 1024

        /** Same limit as CameraService._read_im_layout(). */
        const val MAPS_LIMIT = 512 * 1024
        const val MOUNTS_LIMIT = 16 * 1024

        /** The POC mod of release mlv2-layout-build-5, for FW 2.00 (8.2.5.7). */
        const val POC_MOD_NAME = "MenuTouchFull.mod"
        const val POC_MOD_SHA256 = "6abfd294cbd72f36cfda4e6ad4e02ece3754886b145128f823e6593c0b796ad5"
        const val POC_MOD_LIMIT = 1024 * 1024

        /**
         * The ILCE-6400 catalog's mod files (assets/mods/catalog.json), read
         * by name: a directory cannot be READ. Hash-named builds (WiFiSync
         * POCs) cannot be guessed and show only through the log.
         */
        val KNOWN_MOD_FILES = listOf(
            "MenuTouchFull.mod", "Arrivederci.mod", "RearLcd60fps.mod",
            "ModsTabLook.mod", "OpenGateSensor.mod", "OpenGate32.mod",
        )
    }
}

enum class Stage(val wire: String) {
    NO_CAMERA("no_camera"),
    UNSUPPORTED_MODE("unsupported_mode"),
    PERMISSION_DENIED("permission_denied"),
    UNPLUGGED("unplugged"),
    OPEN_FAILED("open_failed"),
    NOT_A_CAMERA("not_a_camera"),
    NOT_READ("not_read"),
    TRANSPORT_ERROR("transport_error"),
    DONE("done"),
}

/** Everything scanCamera() returns, plus the raw log. */
class ScanReport(private val clock: Clock) {
    private val started = clock.nowMs()
    private val lines = mutableListOf<String>()

    var stage: Stage = Stage.NO_CAMERA
    var message: String? = null
    var usbVendorId: Int? = null
    var usbProductId: Int? = null
    var inquiry: String? = null
    var model: String? = null
    var productCode: String? = null
    var modelError: String? = null
    var debuggerReachable = false
    var debuggerVersion: String? = null
    var debuggerPid: Int? = null
    var debuggerError: String? = null
    var imElfPid: Int? = null
    var imElfNote: String? = null
    var uptimeSeconds: String? = null
    var modLoaderStaged: Boolean? = null
    var modLoaderLogTail: String? = null
    var usbDevices: List<String> = emptyList()
    var debuggerOps: List<String> = emptyList()
    var debuggerProblems: List<String> = emptyList()
    var viewBias: Long? = null
    var testcmdBias: Long? = null
    var tmpBtMount: String? = null
    var tmpBtIsRam: Boolean? = null
    var pocModStaged: Boolean? = null
    var pocModMatchesRelease: Boolean? = null
    var interfaceHeld = false
    var storageVolumes: List<String> = emptyList()
    var openError: String? = null
    var installBlockers: List<String> = listOf("The camera was not read")
    var modelSource: String? = null
    var stagedModFiles: List<String> = emptyList()
    var stagedModHashes: Map<String, String> = emptyMap()
    var loaderLogSeen: Boolean? = null
    var loaderSeenInLog: Boolean? = null
    var modsSwitchedOn: Int? = null
    var loaderLogProblems: List<String> = emptyList()

    private val commands = linkedMapOf<String, Int>()

    val log: List<String> get() = lines.toList()

    /** USB commands sent, by allowlist kind (see [CommandGate]). */
    val commandsSent: Map<String, Int> get() = commands.toMap()

    fun count(kind: String) {
        commands[kind] = (commands[kind] ?: 0) + 1
    }

    fun log(line: String) {
        lines += "+%5d ms  %s".format(clock.nowMs() - started, line)
    }

    fun finish(stage: Stage, message: String?): ScanReport {
        this.stage = stage
        this.message = message
        log("Result: ${stage.wire}" + (message?.let { ", $it" } ?: ""))
        return this
    }

    fun toMap(): Map<String, Any?> = mapOf(
        "stage" to stage.wire,
        "message" to message,
        "usbVendorId" to usbVendorId,
        "usbProductId" to usbProductId,
        "inquiry" to inquiry,
        "model" to model,
        "modelSource" to modelSource,
        "productCode" to productCode,
        "modelError" to modelError,
        "firmware" to null,
        "firmwareNote" to FIRMWARE_NOTE,
        "debuggerReachable" to debuggerReachable,
        "debuggerVersion" to debuggerVersion,
        "debuggerPid" to debuggerPid,
        "debuggerError" to debuggerError,
        "imElfPid" to imElfPid,
        "imElfNote" to imElfNote,
        "uptimeSeconds" to uptimeSeconds,
        "modLoaderStaged" to modLoaderStaged,
        "modLoaderLogTail" to modLoaderLogTail,
        "usbDevices" to usbDevices,
        "debuggerOps" to debuggerOps,
        "debuggerProblems" to debuggerProblems,
        "usbStateNote" to usbStateNote(),
        "viewBias" to viewBias?.let(DebuggerText::signedHex),
        "testcmdBias" to testcmdBias?.let(DebuggerText::signedHex),
        "hookState" to null,
        "hookStateNote" to HOOK_NOTE,
        "tmpBtMount" to tmpBtMount,
        "tmpBtIsRam" to tmpBtIsRam,
        "pocModName" to CameraScanner.POC_MOD_NAME,
        "pocModStaged" to pocModStaged,
        "pocModMatchesRelease" to pocModMatchesRelease,
        "interfaceHeld" to interfaceHeld,
        "installReady" to (stage == Stage.DONE && installBlockers.isEmpty()),
        "installBlockers" to installBlockers,
        "stagedModFiles" to stagedModFiles,
        "stagedModHashes" to stagedModHashes,
        "loaderLogSeen" to loaderLogSeen,
        "loaderSeenInLog" to loaderSeenInLog,
        "modsSwitchedOn" to modsSwitchedOn,
        "loaderLogProblems" to loaderLogProblems,
        "storageVolumes" to storageVolumes,
        "commandsSent" to commandsSent,
        "log" to log,
    )

    private fun usbStateNote(): String = when {
        !debuggerReachable -> "Not requested."
        "usb_state" !in debuggerOps ->
            "Not available: this daemon does not list usb_state (the installed v1 daemon answers -38)."
        else -> "Not requested: on a protocol-2 daemon it reads the 128 KiB klog ring through /dev/mem."
    }

    companion object {
        const val HOOK_NOTE =
            "Not checked. Reading the hook bytes needs OP_MEM (a ptrace attach on im.elf), which this step does not use."
        const val FIRMWARE_NOTE =
            "Not read. The Mac reads it with the updater command set (SonyUpdaterCamera.init), " +
                "which is not read-only and is not used here."
    }
}

/** What the install did, for the Dart side and the phone-side receipt. */
class InstallResult(
    val success: Boolean,
    val step: InstallStep,
    val message: String,
    private val installer: ModInstaller?,
    private val report: ScanReport,
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "success" to success,
        "step" to step.wire,
        "message" to message,
        "wrote" to (installer?.wrote ?: false),
        "cleanup" to (installer?.cleanup ?: "not needed"),
        "release" to ReleaseBuild5.TAG,
        "facts" to (installer?.facts ?: emptyMap<String, Any?>()),
        "commandsSent" to report.commandsSent,
        "log" to report.log,
    )

    companion object {
        fun refused(report: ScanReport, step: InstallStep, message: String): InstallResult {
            report.log("Install refused before writing: $message")
            return InstallResult(false, step, message, null, report)
        }
    }
}

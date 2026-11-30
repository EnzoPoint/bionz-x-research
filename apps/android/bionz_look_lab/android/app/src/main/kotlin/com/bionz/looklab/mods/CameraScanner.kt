package com.bionz.looklab.mods

import java.io.File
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
 * What the phone carries for the Mac's flow: the catalog (as build_catalog()
 * gives it), the Mod Loader v2 build, the mod files, where receipts go.
 */
interface PhoneBundle {
    fun catalog(): Map<String, Any?>

    /**
     * plan_install()'s selection: {"runtime_mods": {id: on}, "pmca_tweaks": {}}.
     * Every mod it switches on goes through the same plan and sync, one or many.
     */
    fun selection(): Map<String, Any?> = CameraScanner.TOUCH_MOD_SELECTION

    /** validate_mlv2_build() of the carried build, or {"available": false, "error": ...}. */
    fun mlv2Status(): Map<String, Any?>
    fun build(): Mlv2BuildFiles?
    fun modBytes(item: Map<String, Any?>): ByteArray
    fun receiptsDir(): File?
}

/**
 * The camera behind the Mods tab, as the Mac Mod Manager sees it:
 *
 * - [peek]: passive, lists USB devices, claims the interface when allowed.
 * - [scan]: CameraService.detect_camera() (PMCA identity with the updater's
 *   INIT/QUERY_VERSION, then the debugger session: INFO, uptime, im.elf,
 *   maps, the three hooks by MEM read, core.bin, the staged mods, the loader
 *   log), then plan_install() for "Menu Touch Full ON", as the Mac's Guided
 *   Setup does.
 * - [install]: execute_install() of that plan (see [MacSync]).
 *
 * The interface stays claimed while the camera is plugged in (Android's
 * storage driver is kept off the card).
 */
class CameraScanner(
    private val host: UsbHost,
    private val clock: Clock = RealClock,
    permissionTimeoutMs: Long = 60_000,
    private val bundle: PhoneBundle? = null,
    private val now: () -> java.time.LocalDateTime = { java.time.LocalDateTime.now() },
) {
    private val gate = PermissionGate(host, permissionTimeoutMs)
    private val lock = Any()
    private var held: Pair<DeviceInfo, UsbLink>? = null

    @Volatile
    private var current: DeviceInfo? = null

    @Volatile
    private var unplugged = false

    /** detect_camera() and plan_install() of the last scan, for [install]. */
    private class LastScan(val device: String, val detect: Map<String, Any?>, val plan: Map<String, Any?>, val mlv2: Map<String, Any?>)

    @Volatile
    private var last: LastScan? = null

    fun isHeld(deviceName: String): Boolean = synchronized(lock) { held?.first?.name == deviceName }

    /** Android reported a detach: stop waiting, release the interface, forget the last scan. */
    fun onDetached(deviceName: String) {
        if (current?.name == deviceName) {
            unplugged = true
            gate.cancel()
        }
        synchronized(lock) {
            if (held?.first?.name == deviceName) dropHeld()
        }
        if (last?.device == deviceName) last = null
    }

    fun release() = synchronized(lock) { dropHeld() }

    private fun dropHeld() {
        held?.second?.close()
        held = null
    }

    /** Passive check: device list, early claim when allowed; no command, no dialog. */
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

    /** detect_camera() then plan_install(), exactly as the Mac; nothing is written. */
    fun scan(): ScanReport {
        val report = ScanReport(clock)
        unplugged = false
        last = null
        report.log("Read-only scan, as the Mac's detect_camera(): no write in this session.")
        val (device, selection) = selectCamera(report) ?: return report
        current = device
        try {
            if (!permitted(device, report)) return report
            val link = claimAndHold(device, selection, report)
                ?: return report.finish(Stage.OPEN_FAILED, "Could not open the camera's USB interface: ${report.openError}")
            logVolumes(report)
            val allow = MemAllowList()
            try {
                val bot = MscBulkOnly(link, log = report::log, onCommand = report::count, session = GateSession.scan(allow))
                val ext = SonyExtTransport(bot, clock)
                val pmca = PmcaIdentity(bot, ext)
                val mlv2 = bundle?.mlv2Status() ?: linkedMapOf("available" to false, "error" to "No Mod Loader v2 build in this app")
                val detect = MacDetect({ pmca.detectMscCamera() }) {
                    session(pmca, ext, report, GateSession.scan(allow), allow)
                }.detectCamera(mlv2)
                report.detect = detect
                report.mlv2Status = mlv2
                report.log("detect_camera(): state ${detect["state"]}, model ${detect["model_name"]}, firmware ${detect["firmware_version"]}, hooks ${detect["mlv2_hook_state"]}")
                bundle?.let { b ->
                    val plan = MacPlan.plan(b.selection(), b.catalog(), detect, mlv2)
                    report.plan = plan
                    report.installBlockers = phoneBlockers(plan)
                    last = LastScan(device.name, detect, plan, mlv2)
                    report.log("plan_install(): ${if (report.installBlockers.isEmpty()) "ready" else report.installBlockers.joinToString("; ")}")
                }
            } catch (e: MscTransportException) {
                return transportFailure(report, link)
            }
            report.interfaceHeld = isHeld(device.name)
            return report.finish(Stage.DONE, null)
        } finally {
            current = null
        }
    }

    /**
     * The Mac GUI's start_install(): detect_camera() and plan_install() again,
     * then execute_install(), confirmed by the user (the Mac's
     * confirmed_permanent). The new plan must be the one the user confirmed
     * (same files to add, update and remove), else nothing is written.
     * [onEvent] gets the Mac's progress events and upload chunk counts.
     */
    fun install(confirmed: Boolean, onEvent: (Map<String, Any?>) -> Unit = {}): Map<String, Any?> {
        val report = ScanReport(clock)
        val scan = last ?: return failure(report, "Detect the camera first.", emptyList())
        val b = bundle ?: return failure(report, "No Mod Loader v2 build in this app.", emptyList())
        val build = b.build() ?: return failure(report, (scan.mlv2["error"] as? String) ?: "No Mod Loader v2 build in this app.", emptyList())
        val blockers = phoneBlockers(scan.plan)
        if (blockers.isNotEmpty()) return failure(report, blockers.joinToString("; "), emptyList())
        val (device, selection) = selectCamera(report) ?: return failure(report, report.message ?: "No camera", emptyList())
        if (device.name != scan.device) return failure(report, "Another camera is plugged in: detect it first.", emptyList())
        current = device
        unplugged = false
        try {
            if (!host.hasPermission(device)) return failure(report, "USB access is not granted: detect the camera first.", emptyList())
            val link = claimAndHold(device, selection, report)
                ?: return failure(report, "Could not open the camera's USB interface: ${report.openError}", emptyList())
            // start_install(): "Scanning camera and verifying tools...", read-only.
            onEvent(mapOf("step" to "scan", "status" to "running", "message" to "Scanning camera and verifying tools..."))
            val scanAllow = MemAllowList()
            val scanBot = MscBulkOnly(link, log = report::log, onCommand = report::count, session = GateSession.scan(scanAllow))
            val scanExt = SonyExtTransport(scanBot, clock)
            val scanPmca = PmcaIdentity(scanBot, scanExt)
            val plan = try {
                val detect = MacDetect({ scanPmca.detectMscCamera() }) {
                    session(scanPmca, scanExt, report, GateSession.scan(scanAllow), scanAllow)
                }.detectCamera(scan.mlv2)
                MacPlan.plan(b.selection(), b.catalog(), detect, scan.mlv2)
            } catch (e: MscTransportException) {
                synchronized(lock) { if (held?.second === link) dropHeld() }
                return failure(report, "USB exchange failed: ${e.message}. Nothing was written.", emptyList())
            }
            val again = phoneBlockers(plan)
            if (again.isNotEmpty()) return failure(report, again.joinToString("; "), emptyList())
            if (planFiles(plan) != planFiles(scan.plan)) {
                return failure(report, "The camera changed since it was read: detect it again. Nothing was written.", emptyList())
            }
            val allow = MemAllowList()
            val bot = MscBulkOnly(link, log = report::log, onCommand = report::count, session = GateSession.install(allow))
            val ext = SonyExtTransport(bot, clock)
            val pmca = PmcaIdentity(bot, ext)
            val sync = MacSync(
                session = { session(pmca, ext, report, GateSession.install(allow), allow) },
                build = build,
                readMod = b::modBytes,
                receiptsDir = b.receiptsDir(),
                clock = clock,
                now = now,
                progress = { step, status, message ->
                    report.log("[$step] $message")
                    onEvent(mapOf("step" to step, "status" to status, "message" to message))
                },
                chunks = { path, done, total -> onEvent(mapOf("step" to "upload", "path" to path, "done" to done, "total" to total)) },
            )
            last = null
            return try {
                val receipt = sync.executeInstall(plan, scan.mlv2, confirmed)
                linkedMapOf(
                    "success" to true,
                    "message" to "Installed",
                    "receipt" to receipt.filterKeys { it != "receipt_path" },
                    "receipt_path" to receipt["receipt_path"],
                    "logs" to sync.logs.toList(),
                    "commandsSent" to report.commandsSent,
                    "log" to report.log,
                )
            } catch (e: Exception) {
                val message = when {
                    e is MscTransportException && unplugged -> "The camera was unplugged during the install. Restart the camera: everything was in RAM."
                    e is MscTransportException -> "USB exchange failed: ${e.message}. Restart the camera: everything was in RAM."
                    e is MacFailure -> e.message ?: e.type
                    e is DebuggerStatusException || e is DebuggerProtocolException -> e.message ?: e.javaClass.simpleName
                    else -> describe(e)
                }
                if (e is MscTransportException) synchronized(lock) { if (held?.second === link) dropHeld() }
                report.log("Install stopped: $message")
                failure(report, message, sync.logs.toList())
            }
        } finally {
            current = null
        }
    }

    /** connect_device() on the Mac: PMCA's listDevices() again, then a fresh Debugger (ids from 1). */
    private fun session(
        pmca: PmcaIdentity,
        ext: SonyExtTransport,
        report: ScanReport,
        gateSession: GateSession,
        allow: MemAllowList,
    ): Pair<DebuggerClient, MemAllowList> {
        pmca.listDevices() ?: throw MacFailure(
            "RuntimeError",
            "Expected one existing MSC/MTP camera; found 0. No mode switch attempted.",
        )
        return DebuggerClient(ext::debuggerExchange, report::log, gateSession) to allow
    }

    /** The files a plan adds, updates and removes, with their SHA-256: what the user confirmed. */
    private fun planFiles(plan: Map<String, Any?>): List<Any?> =
        listOf("mods_to_add", "mods_to_update", "mods_to_remove").map { key ->
            (plan[key] as? List<*>).orEmpty().map { item ->
                val m = item as? Map<*, *>
                m?.get("filename") to m?.get("sha256")
            }
        }

    /** What stops the phone where the Mac would go on: Senser steps, nothing to do. */
    private fun phoneBlockers(plan: Map<String, Any?>): List<String> = buildList {
        (plan["blocking_errors"] as? List<*>).orEmpty().forEach { add(it.toString()) }
        if (plan["needs_debugger_bootstrap"] == true) {
            add("The one-time USB debugger setup is done from a computer, with the Mod Manager.")
        }
        if (isEmpty() && plan["has_changes"] != true) {
            add("Nothing to install: Menu Touch Full is already on the camera and Mod Loader v2 is running.")
        }
    }

    private fun failure(report: ScanReport, message: String, logs: List<String>): Map<String, Any?> = linkedMapOf(
        "success" to false,
        "message" to message,
        "receipt" to null,
        "receipt_path" to null,
        "logs" to logs,
        "commandsSent" to report.commandsSent,
        "log" to report.log,
    )

    private fun permitted(device: DeviceInfo, report: ScanReport): Boolean {
        val permission = gate.await(device)
        report.log("USB permission: $permission")
        when (permission) {
            PermissionOutcome.ALREADY_GRANTED, PermissionOutcome.GRANTED -> return true
            PermissionOutcome.DENIED -> report.finish(Stage.PERMISSION_DENIED, "USB access was refused.")
            PermissionOutcome.TIMED_OUT -> report.finish(Stage.PERMISSION_DENIED, "No answer to the USB permission dialog.")
            PermissionOutcome.UNPLUGGED -> report.finish(Stage.UNPLUGGED, "The camera was unplugged.")
        }
        return false
    }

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

    private fun transportFailure(report: ScanReport, link: UsbLink): ScanReport {
        synchronized(lock) { if (held?.second === link) dropHeld() }
        report.log("Interface released after the failure.")
        return if (unplugged) {
            report.finish(Stage.UNPLUGGED, "The camera was unplugged during the scan.")
        } else {
            report.finish(Stage.TRANSPORT_ERROR, "The USB exchange failed. Unplug and replug the camera.")
        }
    }

    companion object {
        /** The phone's selection: the Mac's Guided Setup with only Menu Touch Full ON. */
        val TOUCH_MOD_SELECTION: Map<String, Any?> = linkedMapOf(
            "runtime_mods" to linkedMapOf("menu_touch_full" to true),
            "pmca_tweaks" to linkedMapOf<String, Any?>(),
        )
    }
}

enum class Stage(val wire: String) {
    NO_CAMERA("no_camera"),
    UNSUPPORTED_MODE("unsupported_mode"),
    PERMISSION_DENIED("permission_denied"),
    UNPLUGGED("unplugged"),
    OPEN_FAILED("open_failed"),
    NOT_READ("not_read"),
    TRANSPORT_ERROR("transport_error"),
    DONE("done"),
}

/** What scanCamera() and peekCamera() return: the Mac's dicts plus the phone's USB facts and raw log. */
class ScanReport(private val clock: Clock) {
    private val started = clock.nowMs()
    private val lines = mutableListOf<String>()
    private val commands = linkedMapOf<String, Int>()

    var stage: Stage = Stage.NO_CAMERA
    var message: String? = null
    var usbVendorId: Int? = null
    var usbProductId: Int? = null
    var usbDevices: List<String> = emptyList()
    var interfaceHeld = false
    var storageVolumes: List<String> = emptyList()
    var openError: String? = null

    /** detect_camera()'s dict. */
    var detect: Map<String, Any?>? = null

    /** validate_mlv2_build() of the build the app carries. */
    var mlv2Status: Map<String, Any?>? = null

    /** plan_install() for Menu Touch Full ON. */
    var plan: Map<String, Any?>? = null
    var installBlockers: List<String> = listOf("The camera was not read")

    val log: List<String> get() = lines.toList()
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

    fun toMap(): Map<String, Any?> = linkedMapOf(
        "stage" to stage.wire,
        "message" to message,
        "usbVendorId" to usbVendorId,
        "usbProductId" to usbProductId,
        "usbDevices" to usbDevices,
        "interfaceHeld" to interfaceHeld,
        "storageVolumes" to storageVolumes,
        "detect" to detect,
        "mlv2Status" to mlv2Status,
        "plan" to plan,
        "installReady" to (stage == Stage.DONE && detect?.get("connected") == true && plan != null && installBlockers.isEmpty()),
        "installBlockers" to installBlockers,
        "commandsSent" to commandsSent,
        "log" to log,
    )
}

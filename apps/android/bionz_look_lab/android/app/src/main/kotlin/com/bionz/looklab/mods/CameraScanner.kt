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
     * Runs [block] with the phone kept awake: an install is hundreds of USB
     * round trips and must not stall when the screen turns off.
     */
    fun <T> keepAwake(block: () -> T): T = block()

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
     * The selection the scan's own plan uses (the Mac's starting toggles):
     * {"runtime_mods": {id: on}, "pmca_tweaks": {}}. The owner's selection
     * goes to [CameraScanner.plan] and [CameraScanner.install].
     */
    fun selection(): Map<String, Any?> = CameraScanner.TOUCH_MOD_SELECTION

    /**
     * The model and firmware this catalog is for ("ILCE-6400", "2.00"):
     * nothing is written unless the camera's identity was read positively
     * and matches (USB_MODS_PARITY.md section 8). Null: no check.
     */
    fun expectedIdentity(): Pair<String, String>? = null

    /**
     * The bundle for the camera whose identity was just read: the Mod
     * Manager's target for this model (and firmware, when it was read), with
     * [build] when the target has several (null: the owner's choice). Null
     * when there is no catalog for this camera. Default: this one.
     */
    fun forCamera(model: String, firmware: String, build: String? = null): PhoneBundle? = this

    /** The cameras the phone has a catalog for, (model, firmware): for the refusal text. */
    fun cameras(): List<Pair<String, String>> = listOfNotNull(expectedIdentity())

    /**
     * How to read which internal build this camera has ([CameraBuild]); null
     * when its target has one build.
     */
    fun buildProbe(): CameraBuild.Probe? = null

    /** The Mod Manager target this catalog is for ("ilce_6400"), when known. */
    fun targetId(): String? = null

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
 *   log), then plan_install() for the starting selection; whether the phone
 *   can install on this camera at all.
 * - [plan]: plan_install() of the owner's selection (catalog and custom
 *   mods), shown before the confirm.
 * - [install]: the GUI's start_install() of that plan (see [MacSync]).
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

    /**
     * detect_camera() of the last scan, for [plan] and [install], with the
     * identity read before it and the catalog chosen for it ([bundle], null
     * when the phone has none for this camera).
     */
    private class LastScan(
        val device: String,
        val detect: Map<String, Any?>,
        val mlv2: Map<String, Any?>,
        val identity: Map<String, String>?,
        val bundle: PhoneBundle?,
        /** The build read with [CameraBuild], when the target has several. */
        val build: CameraBuild.Reading?,
    )

    /** The plan the owner was shown for a selection ([plan]): the only one [install] runs, with its catalog. */
    private class Preview(
        val device: String,
        val selection: Map<String, Any?>,
        val plan: Map<String, Any?>,
        val bundle: PhoneBundle,
    )

    @Volatile
    private var last: LastScan? = null

    @Volatile
    private var preview: Preview? = null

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
        if (last?.device == deviceName) {
            last = null
            preview = null
        }
    }

    fun release() = synchronized(lock) { dropHeld() }

    private fun dropHeld() {
        held?.second?.close()
        held = null
    }

    /**
     * Passive check: device list, early claim when allowed; no command, no
     * dialog. Only a camera the device filter names (the ILCE-6400's Mass
     * Storage PIDs) is claimed early: another Sony storage device is left to
     * Android.
     */
    fun peek(): ScanReport {
        val report = ScanReport(clock)
        report.log("Passive check: nothing is sent to the camera.")
        val (device, selection) = selectCamera(report) ?: return report
        when {
            device.productId !in UsbSelection.KNOWN_PIDS ->
                report.log("Sony device ${"%04x".format(device.productId)} is not a known camera PID: not claimed.")
            mountedCards().isNotEmpty() && !isHeld(device.name) ->
                report.log("Android has a card mounted (${mountedCards().joinToString()}): not claimed.")
            host.hasPermission(device) -> claimAndHold(device, selection, report)
            else -> report.log("USB permission not granted yet: the interface is not claimed.")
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
        preview = null
        report.log("Read-only scan, as the Mac's detect_camera(): no write in this session.")
        val (device, selection) = selectCamera(report) ?: return report
        // Only the camera PIDs of the device filter, as the passive check: another Sony device keeps its driver.
        if (device.productId !in UsbSelection.KNOWN_PIDS) {
            return report.finish(
                Stage.UNKNOWN_DEVICE,
                "Sony USB device ${"%04x".format(device.productId)} is not a known camera Mass Storage mode (ILCE-6400, ILCE-6400A): not opened.",
            )
        }
        // A card Android mounted from the camera: taking the interface would pull it from under Android.
        if (mountedCards().isNotEmpty() && !isHeld(device.name)) {
            logVolumes(report)
            return report.finish(Stage.CARD_MOUNTED, cardMountedMessage())
        }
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
                // detect_camera() reads the identity first: read it once here, pick the Mod Manager's
                // target for this camera (the Mac's user picks it), then give detect_camera() the same
                // answer, so the commands are the Mac's, in its order.
                val identity: Result<Map<String, String>> = try {
                    Result.success(pmca.detectMscCamera())
                } catch (e: MscTransportException) {
                    throw e
                } catch (e: Exception) {
                    Result.failure(e)
                }
                val read = identity.getOrNull()
                val model = read?.get("model_name").orEmpty()
                val firmware = read?.get("firmware_version").orEmpty()
                val target = bundle?.let { base -> if (read == null) base else base.forCamera(model, firmware) }
                val mlv2 = (target ?: bundle)?.mlv2Status()
                    ?: linkedMapOf("available" to false, "error" to "No Mod Loader v2 build in this app")
                val detect = MacDetect({ identity.getOrThrow() }) {
                    session(pmca, ext, report, GateSession.scan(allow), allow)
                }.detectCamera(mlv2)
                report.detect = detect
                report.mlv2Status = mlv2
                // The Sony build, when the target has several: the phone's own READ, after the Mac's frames.
                val probe = target?.buildProbe()
                val build = if (probe != null && read != null && detect["debugger_active"] == true) {
                    CameraBuild.read(DebuggerClient(ext::debuggerExchange, report::log, GateSession.scan(allow)), probe)
                } else {
                    null
                }
                build?.let { report.log("Camera build: ${it.build ?: "unknown"} (${it.problem ?: "fingerprint ${it.hex}"})") }
                val chosen = if (build != null) bundle?.forCamera(model, firmware, build.build) else target
                report.camera = cameraFacts(detect, read, chosen, probe, build)
                if (detect["connected"] != true) {
                    // Not a camera PMCA would take (the Mac's detection): give the device back to Android.
                    synchronized(lock) { if (held?.first?.name == device.name) dropHeld() }
                    report.log("Not a Sony camera in Mass Storage mode: the interface is released.")
                }
                report.log("detect_camera(): state ${detect["state"]}, model ${detect["model_name"]}, firmware ${detect["firmware_version"]}, hooks ${detect["mlv2_hook_state"]}")
                bundle?.let { base ->
                    if (chosen != null) {
                        val catalog = chosen.catalog()
                        report.plan = MacPlan.plan(chosen.selection(), catalog, detect, mlv2)
                        report.installBlockers = cameraBlockers(catalog, detect, mlv2, chosen)
                        report.log("Catalog: ${catalog["target_id"]} (${chosen.expectedIdentity()?.let { "${it.first} firmware ${it.second}" }})")
                    } else {
                        report.installBlockers = listOf(unsupportedCamera(read, base))
                    }
                    last = LastScan(device.name, detect, mlv2, read, chosen, build)
                    report.log("Install from the phone: ${if (report.installBlockers.isEmpty()) "possible" else report.installBlockers.joinToString("; ")}")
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
     * plan_install() of the owner's [selection] on the last scan's
     * detect_camera(), plus "phone_blockers" (what the phone will not do).
     * Nothing is sent to the camera. This is the plan the explanation shows,
     * and the only one [install] runs for that selection.
     */
    fun plan(selection: Map<String, Any?>): Map<String, Any?> {
        val scan = last ?: return refusedPlan("Detect the camera first.")
        val base = bundle ?: return refusedPlan("No Mod Loader v2 build in this app.")
        // The catalog of the camera that was read, for the build that was read.
        val b = scan.bundle ?: return refusedPlan(unsupportedCamera(scan.identity, base))
        val catalog = b.catalog()
        val plan = PhonePlan.keepWhatThePhoneCannotInstall(MacPlan.plan(selection, catalog, scan.detect, scan.mlv2), catalog, selection, scan.detect)
        preview = Preview(scan.device, selection, plan, b)
        val blockers = phoneBlockers(plan, scan.detect, b)
        return LinkedHashMap(plan).apply {
            put("phone_blockers", blockers)
            // Stable codes beside the texts, for the app's plain words (ModsErrors).
            put("blocking_error_codes", ModsErrors.codes(plan["blocking_errors"] as? List<*>))
            put("phone_blocker_codes", ModsErrors.codes(blockers))
        }
    }

    /**
     * The Mac GUI's start_install() for [selection]: detect_camera() and
     * plan_install() again, then execute_install(), confirmed by the user
     * (the Mac's confirmed_permanent). It runs only after [plan] showed the
     * plan for the same selection, and only if the new plan adds, updates
     * and removes the same files; else nothing is written. [onEvent] gets
     * the Mac's progress events and upload chunk counts.
     */
    fun install(
        confirmed: Boolean,
        selection: Map<String, Any?>,
        log: (String) -> Unit = {},
        onEvent: (Map<String, Any?>) -> Unit = {},
    ): Map<String, Any?> {
        val report = ScanReport(clock)
        val scan = last ?: return failure(report, "Detect the camera first.", emptyList())
        if (bundle == null) return failure(report, "No Mod Loader v2 build in this app.", emptyList())
        // The plan shown for this selection, with the catalog it was made from.
        val shown = preview?.takeIf { it.device == scan.device && it.selection == selection }
            ?: return failure(report, "The install plan for these mods was not shown: nothing was written.", emptyList())
        val b = shown.bundle
        val build = b.build() ?: return failure(report, (scan.mlv2["error"] as? String) ?: "No Mod Loader v2 build in this app.", emptyList())
        val blockers = phoneBlockers(shown.plan, scan.detect, b) + nothingToDo(shown.plan)
        if (blockers.isNotEmpty()) return failure(report, blockers.joinToString("; "), emptyList(), code = ModsErrors.code(blockers.first()))
        val (device, msc) = selectCamera(report) ?: return failure(report, report.message ?: "No camera", emptyList())
        if (device.name != scan.device) return failure(report, "Another camera is plugged in: detect it first.", emptyList())
        if (mountedCards().isNotEmpty()) return failure(report, cardMountedMessage(), emptyList())
        report.onLine = log
        current = device
        unplugged = false
        try {
            // Awake from the first USB command to the last.
            return host.keepAwake { installOn(device, msc, scan, shown, b, build, confirmed, selection, report, onEvent) }
        } finally {
            current = null
        }
    }

    private fun installOn(
        device: DeviceInfo,
        msc: Selection.Msc,
        scan: LastScan,
        shown: Preview,
        b: PhoneBundle,
        build: Mlv2BuildFiles,
        confirmed: Boolean,
        selection: Map<String, Any?>,
        report: ScanReport,
        onEvent: (Map<String, Any?>) -> Unit,
    ): Map<String, Any?> {
        run {
            if (!host.hasPermission(device)) return failure(report, "USB access is not granted: detect the camera first.", emptyList())
            val link = claimAndHold(device, msc, report)
                ?: return failure(report, "Could not open the camera's USB interface: ${report.openError}", emptyList())
            // start_install(): "Scanning camera and verifying tools...", read-only.
            onEvent(mapOf("step" to "scan", "status" to "running", "message" to "Scanning camera and verifying tools..."))
            val scanAllow = MemAllowList()
            val scanBot = MscBulkOnly(link, log = report::log, onCommand = report::count, session = GateSession.scan(scanAllow))
            val scanExt = SonyExtTransport(scanBot, clock)
            val scanPmca = PmcaIdentity(scanBot, scanExt)
            val (plan, detect) = try {
                val detect = MacDetect({ scanPmca.detectMscCamera() }) {
                    session(scanPmca, scanExt, report, GateSession.scan(scanAllow), scanAllow)
                }.detectCamera(scan.mlv2)
                val catalog = b.catalog()
                PhonePlan.keepWhatThePhoneCannotInstall(MacPlan.plan(selection, catalog, detect, scan.mlv2), catalog, selection, detect) to detect
            } catch (e: MscTransportException) {
                synchronized(lock) { if (held?.second === link) dropHeld() }
                return failure(report, "USB exchange failed: ${e.message}. Nothing was written.", emptyList())
            }
            val again = phoneBlockers(plan, detect, b) + nothingToDo(plan)
            if (again.isNotEmpty()) return failure(report, again.joinToString("; "), emptyList(), code = ModsErrors.code(again.first()))
            if (planFiles(plan) != planFiles(shown.plan)) {
                return failure(report, "The camera changed since it was read: detect it again. Nothing was written.", emptyList())
            }
            // The build again, before any write: the files were chosen for the build the scan read.
            val probe = b.buildProbe()
            if (probe != null && copiesFiles(plan)) {
                val now = try {
                    CameraBuild.read(DebuggerClient(scanExt::debuggerExchange, report::log, GateSession.scan(scanAllow)), probe)
                } catch (e: MscTransportException) {
                    synchronized(lock) { if (held?.second === link) dropHeld() }
                    return failure(report, "USB exchange failed: ${e.message}. Nothing was written.", emptyList())
                }
                if (now.build == null || now.build != scan.build?.build) {
                    return failure(
                        report,
                        "The camera's build reads as ${now.build ?: "unknown"} now, not ${scan.build?.build ?: "unknown"}: " +
                            "detect it again. Nothing was written.",
                        emptyList(),
                    )
                }
            }
            // The phone's own check, before any write: never remove a mod Mod Loader may have on.
            try {
                PhoneChecks.requireNoModOnBeforeRemoving(
                    DebuggerClient(scanExt::debuggerExchange, report::log, GateSession.scan(scanAllow)),
                    (plan["mods_to_remove"] as? List<*>).orEmpty().map { (it as Map<*, *>)["filename"].toString() },
                )
            } catch (e: MacFailure) {
                return failure(report, e.message ?: e.type, emptyList())
            } catch (e: MscTransportException) {
                synchronized(lock) { if (held?.second === link) dropHeld() }
                return failure(report, "USB exchange failed: ${e.message}. Nothing was written.", emptyList())
            }
            val allow = MemAllowList()
            val bot = MscBulkOnly(link, log = report::log, onCommand = report::count, session = GateSession.install(allow))
            val ext = SonyExtTransport(bot, clock)
            val pmca = PmcaIdentity(bot, ext)
            // The phone's own checks READ on their own client, so the Mac's frames keep their ids.
            val checks = { DebuggerClient(ext::debuggerExchange, report::log, GateSession.install(allow)) }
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
                // Before the Mac's mkdir: its two folders must land in RAM or nowhere.
                beforeStage = { PhoneChecks.requireStageInRam(checks()) },
                // Before the first file is copied, after the Mac's mount fallback: /tmp_bt must be RAM.
                beforeFirstWrite = { PhoneChecks.requireTmpBtInRam(checks()) },
                // Again when the files go: a mod may have been switched on since the check above.
                beforeRemove = { names -> PhoneChecks.requireNoModOnBeforeRemoving(checks(), names, midInstall = true) },
            )
            last = null
            preview = null
            return try {
                val receipt = sync.executeInstall(plan, scan.mlv2, confirmed)
                linkedMapOf(
                    "success" to true,
                    "message" to "Installed",
                    "wrote" to true,
                    // Hot reloads the camera's MENU never picked up: the new file is in place (section 8).
                    "reload_pending" to ((receipt["mlv2_sync"] as? Map<*, *>)?.get("mods_reload_pending") as? List<*>).orEmpty(),
                    "receipt" to receipt.filterKeys { it != "receipt_path" },
                    "receipt_path" to receipt["receipt_path"],
                    "logs" to sync.logs.toList(),
                    "commandsSent" to report.commandsSent,
                    "log" to report.log,
                )
            } catch (e: Exception) {
                val after = if (sync.wrote) "Restart the camera: what was copied is in RAM only." else "Nothing was written."
                // The detach broadcast may not reach a closed app: ask Android whether the camera is still there.
                val gone = unplugged || runCatching { host.devices().none { it.name == device.name } }.getOrDefault(false)
                val message = when {
                    e is MscTransportException && gone ->
                        "The camera was disconnected during the install: restart the camera. " +
                            if (sync.wrote) "What was copied is in RAM only." else "Nothing was written."
                    e is MscTransportException -> "USB exchange failed: ${e.message}. $after"
                    e is MacFailure -> e.message ?: e.type
                    e is DebuggerStatusException || e is DebuggerProtocolException -> e.message ?: e.javaClass.simpleName
                    else -> describe(e)
                }
                if (e is MscTransportException) synchronized(lock) { if (held?.second === link) dropHeld() }
                report.log("Install stopped at ${sync.lastStep ?: "the start"}: $message (a write was sent: ${sync.wrote})")
                failure(report, message, sync.logs.toList(), wrote = sync.wrote, step = sync.lastStep)
            }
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

    /** A plan refused before plan_install() runs: its one blocker, with its code. */
    private fun refusedPlan(message: String): Map<String, Any?> = linkedMapOf(
        "has_changes" to false,
        "blocking_errors" to listOf(message),
        "blocking_error_codes" to listOf(ModsErrors.code(message)),
    )

    private fun copiesFiles(plan: Map<String, Any?>): Boolean =
        listOf("mods_to_add", "mods_to_update").any { (plan[it] as? List<*>).orEmpty().isNotEmpty() }

    /**
     * What the scan knows of the camera, for the app's screens: the identity
     * as read (empty when it was not read: no fallback), the Mod Manager's
     * target for it, and the Sony build with the fingerprint it comes from.
     * "build_status": "single" (the target has one build), "not_read" (no
     * debugger, or the identity was not read), "unknown" (a fingerprint the
     * table does not know, or no fingerprint), "known".
     */
    private fun cameraFacts(
        detect: Map<String, Any?>,
        read: Map<String, String>?,
        chosen: PhoneBundle?,
        probe: CameraBuild.Probe?,
        build: CameraBuild.Reading?,
    ): Map<String, Any?> {
        val model = read?.get("model_name").orEmpty()
        val firmware = read?.get("firmware_version").orEmpty()
        return linkedMapOf(
            "identity_read" to (read != null && model.isNotEmpty() && read["model_code"].orEmpty().isNotEmpty()),
            "model" to model,
            "model_code" to read?.get("model_code").orEmpty(),
            "firmware" to firmware,
            "target" to (chosen?.targetId() ?: DebuggerTargets.find(model, firmware.ifEmpty { null })?.targetId),
            "catalog" to (chosen != null),
            "build" to build?.build,
            "build_status" to when {
                probe == null && chosen != null -> "single"
                build == null -> "not_read"
                build.build == null -> "unknown"
                else -> "known"
            },
            "fingerprint" to build?.hex,
            "fingerprint_source" to probe?.let { "FNV-1a 32 of the first ${CameraBuild.BYTES} bytes of ${CameraBuild.FILE}" },
            "build_problem" to build?.problem,
            "connected" to (detect["connected"] == true),
        )
    }

    /** The files a plan adds, updates and removes, with their SHA-256: what the user confirmed. */
    private fun planFiles(plan: Map<String, Any?>): List<Any?> =
        listOf("mods_to_add", "mods_to_update", "mods_to_remove").map { key ->
            (plan[key] as? List<*>).orEmpty().map { item ->
                val m = item as? Map<*, *>
                m?.get("filename") to m?.get("sha256")
            }
        }

    /**
     * The plan's blocking errors, what the phone leaves to the computer
     * (Senser), and the phone's own refusals: an identity not confirmed, more
     * than /tmp_bt can take.
     */
    private fun phoneBlockers(plan: Map<String, Any?>, detect: Map<String, Any?>, b: PhoneBundle): List<String> = buildList {
        (plan["blocking_errors"] as? List<*>).orEmpty().forEach { add(it.toString()) }
        if (plan["needs_debugger_bootstrap"] == true) add(NEEDS_COMPUTER)
        identityBlocker(detect, b)?.let(::add)
        PhonePlan.roomBlocker(plan, detect, b)?.let(::add)
    }.distinct()

    /**
     * Before any write, the camera's identity read positively (the Mac falls
     * back to "ILCE-6400" when the read fails, and does not read the firmware
     * of a body it does not set up through Senser): a product code, the model
     * and the firmware from the updater's QUERY_VERSION, none empty, equal to
     * the target of the catalog the plan was made from.
     */
    private fun identityBlocker(detect: Map<String, Any?>, b: PhoneBundle): String? {
        val (model, firmware) = b.expectedIdentity() ?: return null
        if (detect["connected"] != true) return null
        val readModel = (detect["model_name"] as? String).orEmpty()
        val code = (detect["model_code"] as? String).orEmpty()
        val readFirmware = (detect["firmware_version"] as? String).orEmpty()
        if (code.isEmpty() || readModel.isEmpty() || readFirmware.isEmpty()) {
            val read = "read: model ${readModel.ifEmpty { "none" }}, product code ${code.ifEmpty { "none" }}, " +
                "firmware ${readFirmware.ifEmpty { "none" }}"
            if (code.isNotEmpty() && readModel.isNotEmpty()) {
                return "Could not confirm the camera model and firmware ($read): the Mod Manager reads the firmware only " +
                    "of bodies it sets up through Senser, not of the $readModel, so the phone cannot confirm it. Nothing was written."
            }
            return "Could not confirm the camera model and firmware ($read; the catalog is for $model firmware $firmware). " +
                "Nothing was written. Unplug the camera, plug it back, and detect it again."
        }
        if (!readModel.equals(model, ignoreCase = true) || readFirmware != firmware) {
            return "This camera reads as $readModel firmware $readFirmware, not the $model firmware $firmware this plan is " +
                "for. Nothing was written. Detect the camera again."
        }
        return null
    }

    /** No catalog for this camera: what the Mod Manager covers, and that nothing is written. */
    private fun unsupportedCamera(identity: Map<String, String>?, base: PhoneBundle): String {
        val model = identity?.get("model_name").orEmpty().ifEmpty { "this camera" }
        val firmware = identity?.get("firmware_version").orEmpty()
        val covered = base.cameras().joinToString(" and ") { "${it.first} firmware ${it.second}" }
        return "The Mod Manager has no mods for $model${if (firmware.isEmpty()) "" else " firmware $firmware"} " +
            "(its catalog covers $covered). Nothing was written."
    }

    /** Removable volumes Android has mounted that look like the camera's card ("Sony USB drive: mounted"). */
    private fun mountedCards(): List<String> = runCatching { host.storageVolumes() }.getOrDefault(emptyList()).filter { v ->
        val state = v.substringAfterLast(": ", "").trim()
        val name = v.substringBeforeLast(": ").lowercase()
        state in MOUNTED_STATES && ("usb" in name || "sony" in name)
    }

    private fun cardMountedMessage(): String =
        "Android has the camera's card mounted (${mountedCards().joinToString()}). Eject it first: pull down the " +
            "notifications, tap the USB drive, then Eject (or Settings > Storage). Never tap \"set it up\": it formats " +
            "the card. Then detect the camera again. Nothing was sent to the camera."

    /** The GUI's "no_changes" answer, as a reason not to open a session. */
    private fun nothingToDo(plan: Map<String, Any?>): List<String> =
        if (plan["has_changes"] == true) emptyList() else listOf(NOTHING_TO_DO)

    /**
     * Whether any install can run on this camera from the phone, whatever
     * the owner switches on: plan_install()'s camera checks (an empty
     * selection), the one-time debugger setup, the Mod Loader v2 build.
     */
    private fun cameraBlockers(
        catalog: Map<String, Any?>,
        detect: Map<String, Any?>,
        mlv2: Map<String, Any?>,
        b: PhoneBundle,
    ): List<String> = buildList {
        val empty = MacPlan.plan(PhoneModSync.selectionOf(emptyList()), catalog, detect, mlv2)
        (empty["blocking_errors"] as? List<*>).orEmpty().forEach { add(it.toString()) }
        if (detect["connected"] == true && detect["debugger_active"] != true) add(NEEDS_COMPUTER)
        identityBlocker(detect, b)?.let(::add)
        if (mlv2["available"] != true) add((mlv2["error"] as? String) ?: "No Mod Loader v2 build in this app.")
    }.distinct()

    /**
     * A failed install: [wrote] says whether any write was sent, [step] where
     * it stopped, [code] which failure it is ([ModsErrors], from the text).
     */
    private fun failure(
        report: ScanReport,
        message: String,
        logs: List<String>,
        wrote: Boolean = false,
        step: String? = null,
        code: String = ModsErrors.code(message),
    ): Map<String, Any?> = linkedMapOf(
        "success" to false,
        "message" to message,
        "code" to code,
        "wrote" to wrote,
        "step" to step,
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
        const val NEEDS_COMPUTER = "The one-time USB debugger setup is done from a computer, with the Mod Manager."
        const val NOTHING_TO_DO = "Nothing to install: the camera already matches the mods switched on."

        /** android.os.Environment.MEDIA_MOUNTED and MEDIA_MOUNTED_READ_ONLY. */
        private val MOUNTED_STATES = setOf("mounted", "mounted_ro")

        /** The scan's starting selection: only Menu Touch Full ON. */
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

    /** A Sony USB device that is not one of the device filter's camera PIDs: not opened. */
    UNKNOWN_DEVICE("unknown_device"),

    /** Android has the camera's card mounted: not claimed until it is ejected. */
    CARD_MOUNTED("card_mounted"),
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

    /** plan_install() for the starting selection ([PhoneBundle.selection]). */
    var plan: Map<String, Any?>? = null
    var installBlockers: List<String> = listOf("The camera was not read")

    /** The camera's identity, Mod Manager target and Sony build ([CameraScanner] cameraFacts). */
    var camera: Map<String, Any?>? = null

    val log: List<String> get() = lines.toList()
    val commandsSent: Map<String, Int> get() = commands.toMap()

    fun count(kind: String) {
        commands[kind] = (commands[kind] ?: 0) + 1
    }

    /** Each line as it is written (the install's log file, so a killed process still leaves one). */
    var onLine: (String) -> Unit = {}

    fun log(line: String) {
        val stamped = "+%5d ms  %s".format(clock.nowMs() - started, line)
        lines += stamped
        onLine(stamped)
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
        "installBlockerCodes" to ModsErrors.codes(installBlockers),
        "camera" to camera,
        "commandsSent" to commandsSent,
        "log" to log,
    )
}

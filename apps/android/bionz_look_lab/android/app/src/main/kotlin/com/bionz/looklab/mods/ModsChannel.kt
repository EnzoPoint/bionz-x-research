package com.bionz.looklab.mods

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbManager
import android.os.Handler
import android.os.Looper
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Method channel com.bionz.looklab/mods. Everything runs on one thread, so
 * a claim and a scan never overlap.
 *
 * - peekCamera() -> Map: passive, lists USB devices and claims the camera's
 *   interface when Android already allows it. Sends nothing to the camera.
 * - scanCamera() -> Map: the Mac's detect_camera() (see [CameraScanner]);
 *   read-only.
 * - planMods({mods}) -> Map: plan_install() of these ids (catalog and
 *   custom:<file>) on the last scan, with the catalog of the camera and the
 *   build that were read, plus "phone_blockers"; no USB.
 * - installMods({mods, acknowledged}) -> Map: the GUI's start_install() of
 *   the plan that planMods() showed for the same ids (see [MacSync]);
 *   acknowledged is the owner's tick for its warnings; installProgress()
 *   gets its events. The receipt goes to <files>/mod-manager/receipts/, in
 *   the Mac's format.
 * - exportReceipts() -> Int: shares the receipts and logs.
 * - Calls usbChanged() on the Dart side when a USB device comes or goes.
 *
 * As soon as the camera is plugged in and USB access is granted, the
 * interface is claimed (force), so Android's storage driver lets go of the
 * camera's card. It stays claimed until the camera is unplugged.
 */
/**
 * The camera's USB side for the whole process, not per activity: an install
 * keeps running, and the claim stays, when the activity is recreated
 * (rotation, folding); the new activity's channel then gets its progress.
 */
object ModsUsb {
    val executor: ExecutorService = Executors.newSingleThreadExecutor()
    val busy = AtomicBoolean(false)

    /** When the interface goes back to Android (the app closed for good, the last work ended). */
    val keeper = ClaimKeeper()

    /** The channel of the activity on screen, for progress events. */
    @Volatile
    var current: ModsChannel? = null

    @Volatile
    private var scanner: CameraScanner? = null

    /** Catalog and custom mods, Mod Loader v2, receipts: what the Mac's plan and install get. */
    fun scanner(context: Context): CameraScanner = scanner ?: synchronized(this) {
        scanner ?: CameraScanner(AndroidUsbHost(context.applicationContext), bundle = PhoneMods.get(context)).also { scanner = it }
    }
}

class ModsChannel(context: Context, messenger: BinaryMessenger) {

    private val context = context.applicationContext

    /** The Mac's data_dir layout: <files>/mod-manager/receipts/install-receipt-*.json. */
    private val dataDir = File(this.context.filesDir, PhoneMods.DATA_DIR)
    private val scanner = ModsUsb.scanner(this.context)
    private val executor = ModsUsb.executor
    private val busy = ModsUsb.busy
    private val main = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, CHANNEL)

    private val usbEvents = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context, intent: Intent) {
            val device = intent.usbDevice() ?: return
            when (intent.action) {
                UsbManager.ACTION_USB_DEVICE_DETACHED -> scanner.onDetached(device.deviceName)
                UsbManager.ACTION_USB_DEVICE_ATTACHED -> claimEarly()
                else -> return
            }
            channel.invokeMethod("usbChanged", null)
        }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "peekCamera" -> run(result) { scanner.peek().toMap() }
                "scanCamera" -> run(result) { scanner.scan().toMap() }
                "planMods" -> {
                    val selection = PhoneModSync.selectionOf(call.argument<List<String>>("mods").orEmpty())
                    run(result) { scanner.plan(selection) }
                }
                "installMods" -> {
                    val selection = PhoneModSync.selectionOf(call.argument<List<String>>("mods").orEmpty())
                    // The owner's own tick for the plan's warnings: the Mac's confirmed_permanent.
                    val acknowledged = call.argument<Boolean>("acknowledged") == true
                    run(result) { install(selection, acknowledged) }
                }
                "exportReceipts" -> result.success(exportReceipts())
                else -> result.notImplemented()
            }
        }
        val filter = IntentFilter().apply {
            addAction(UsbManager.ACTION_USB_DEVICE_ATTACHED)
            addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
        }
        AndroidUsbHost.registerNotExported(this.context, usbEvents, filter)
        ModsUsb.current = this
        ModsUsb.keeper.activityAttached()
    }

    /**
     * The activity was opened by plugging the camera in (USB_DEVICE_ATTACHED
     * through the device filter): Android granted USB access, claim now.
     */
    fun handleIntent(intent: Intent?) {
        if (intent?.action != UsbManager.ACTION_USB_DEVICE_ATTACHED) return
        claimEarly()
        channel.invokeMethod("usbChanged", null)
    }

    private fun claimEarly() {
        executor.execute {
            try {
                scanner.peek()
            } catch (_: Throwable) {
                // The next peek or scan reports the problem.
            }
        }
    }

    /** start_install() of the plan the owner confirmed in the app. */
    /**
     * start_install() of the plan the owner confirmed in the app, in the
     * foreground ([ModsInstallService]), its raw log written line by line to
     * <files>/mod-manager/phone-logs/install-log-*.txt as it goes, so a killed
     * process still leaves one. (The Mac writes no receipt for a failed
     * install; the receipt of a good one goes to mod-manager/receipts.)
     */
    private fun install(selection: Map<String, Any?>, acknowledged: Boolean): Map<String, Any?> {
        val logFile = logFile()
        ModsInstallService.start(context)
        try {
            logFile?.let { f -> f.bufferedWriter().use { writer -> return runInstall(selection, acknowledged, writer) } }
            return runInstall(selection, acknowledged, null)
        } finally {
            ModsInstallService.stop(context)
        }
    }

    private fun runInstall(selection: Map<String, Any?>, acknowledged: Boolean, writer: java.io.Writer?): Map<String, Any?> =
        scanner.install(
            confirmed = acknowledged,
            selection = selection,
            log = { line ->
                writer?.let {
                    runCatching {
                        it.write(line)
                        it.write("\n")
                        it.flush()
                    }
                }
            },
        ) { event ->
            // To the activity on screen now, which may not be the one that started the install.
            main.post { ModsUsb.current?.channel?.invokeMethod("installProgress", event) }
        }

    private fun logFile(): File? = try {
        val dir = File(dataDir, "phone-logs").apply { mkdirs() }
        File(dir, "install-log-${SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US).format(Date())}.txt")
    } catch (_: Exception) {
        null
    }

    /**
     * Export receipts: every receipt (mod-manager/receipts, Mac format), the
     * phone's failed-install logs and the step-B receipts (mods-receipts),
     * through Android's share sheet. Returns how many files were offered.
     */
    private fun exportReceipts(): Int {
        val files = listOf(File(dataDir, "receipts"), File(dataDir, "phone-logs"), File(context.filesDir, "mods-receipts"))
            .flatMap { dir -> dir.listFiles()?.filter { it.isFile }.orEmpty() }
            .sortedBy { it.name }
        if (files.isEmpty()) return 0
        val uris = ArrayList(files.map { FileProvider.getUriForFile(context, "${context.packageName}.cameralog", it) })
        val send = Intent(Intent.ACTION_SEND_MULTIPLE).apply {
            type = "application/json"
            putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
            putExtra(Intent.EXTRA_SUBJECT, "BIONZ Mod Manager receipts")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        context.startActivity(
            Intent.createChooser(send, "Export receipts").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION),
        )
        return files.size
    }

    private fun run(result: MethodChannel.Result, work: () -> Map<String, Any?>) {
        if (!busy.compareAndSet(false, true)) {
            result.error("BUSY", "A camera operation is already running", null)
            return
        }
        ModsUsb.keeper.workStarted()
        executor.execute {
            try {
                val map = work()
                main.post { reply { result.success(map) } }
            } catch (t: Throwable) {
                main.post { reply { result.error("SCAN_FAILED", t.message ?: t.javaClass.simpleName, null) } }
            } finally {
                busy.set(false)
                // The app closed for good while this ran: the interface goes back to Android now.
                if (ModsUsb.keeper.workEnded()) scanner.release()
            }
        }
    }

    /** A reply to a call from an engine that is gone (the activity was recreated) is dropped. */
    private fun reply(send: () -> Unit) {
        try {
            send()
        } catch (_: IllegalStateException) {
        }
    }

    /**
     * The activity goes away. The shared executor and scanner stay: an
     * install in progress finishes. When the activity is finishing for good
     * (not recreated) and nothing runs, the interface goes back to Android.
     */
    fun dispose(finishing: Boolean = true) {
        channel.setMethodCallHandler(null)
        try {
            context.unregisterReceiver(usbEvents)
        } catch (_: IllegalArgumentException) {
            // Already unregistered.
        }
        if (ModsUsb.current === this) ModsUsb.current = null
        if (!finishing) {
            ModsUsb.keeper.activityRecreated()
        } else if (ModsUsb.keeper.activityClosed()) {
            // Nothing runs: release now. Else the running work releases it when it ends.
            executor.execute { scanner.release() }
        }
    }

    companion object {
        const val CHANNEL = "com.bionz.looklab/mods"
    }
}

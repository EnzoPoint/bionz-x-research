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
import java.io.IOException
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Method channel com.bionz.looklab/mods. Everything runs on one thread, so
 * a claim and a scan never overlap.
 *
 * - peekCamera() -> Map: passive, lists USB devices and claims the camera's
 *   interface when Android already allows it. Sends nothing to the camera.
 * - scanCamera() -> Map: the Mac's detect_camera() and plan_install() (see
 *   [CameraScanner]); read-only.
 * - installTouchMod() -> Map: the Mac's execute_install() of that plan (see
 *   [MacSync]); installProgress() gets its events. The receipt goes to
 *   <files>/mod-manager/receipts/, in the Mac's format.
 * - exportReceipts() -> Int: shares the receipts and logs.
 * - Calls usbChanged() on the Dart side when a USB device comes or goes.
 *
 * As soon as the camera is plugged in and USB access is granted, the
 * interface is claimed (force), so Android's storage driver lets go of the
 * camera's card. It stays claimed until the camera is unplugged.
 */
class ModsChannel(context: Context, messenger: BinaryMessenger) {

    private val context = context.applicationContext

    /** Release files packaged by tool/fetch_mlv2_release.py (android/app/src/main/assets/mlv2/). */
    private val artifacts = ArtifactSource { name ->
        try {
            this.context.assets.open("mlv2/$name").use { it.readBytes() }
        } catch (_: IOException) {
            null
        }
    }

    /** The Mac's data_dir layout: <files>/mod-manager/receipts/install-receipt-*.json. */
    private val dataDir = File(this.context.filesDir, "mod-manager")
    private val bundle = AssetPhoneBundle(
        catalogJson = {
            try {
                this.context.assets.open("flutter_assets/assets/mods/catalog.json").use { it.readBytes().toString(Charsets.UTF_8) }
            } catch (_: IOException) {
                null
            }
        },
        source = artifacts,
        receipts = File(dataDir, "receipts"),
    )
    private val scanner = CameraScanner(AndroidUsbHost(this.context), bundle = bundle)
    private val executor = Executors.newSingleThreadExecutor()
    private val busy = AtomicBoolean(false)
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
                "installTouchMod" -> run(result) { install() }
                "exportReceipts" -> result.success(exportReceipts())
                else -> result.notImplemented()
            }
        }
        val filter = IntentFilter().apply {
            addAction(UsbManager.ACTION_USB_DEVICE_ATTACHED)
            addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
        }
        AndroidUsbHost.registerNotExported(this.context, usbEvents, filter)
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

    /** execute_install() of the last scan's plan; the user confirmed in the app first. */
    private fun install(): Map<String, Any?> {
        val outcome = scanner.install(confirmed = true) { event ->
            main.post { channel.invokeMethod("installProgress", event) }
        }
        if (outcome["success"] != true) {
            // The Mac writes no receipt for a failed install; the phone keeps its raw log beside the receipts.
            saveText(File(dataDir, "phone-logs"), "install-log", ".txt", (outcome["log"] as? List<*>).orEmpty().joinToString("\n"))
        }
        return outcome
    }

    private fun saveText(dir: File, prefix: String, suffix: String, text: String): String? = try {
        dir.mkdirs()
        val file = File(dir, "$prefix-${SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US).format(Date())}$suffix")
        file.writeText(text)
        file.absolutePath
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
        executor.execute {
            try {
                val map = work()
                main.post { result.success(map) }
            } catch (t: Throwable) {
                main.post { result.error("SCAN_FAILED", t.message ?: t.javaClass.simpleName, null) }
            } finally {
                busy.set(false)
            }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        try {
            context.unregisterReceiver(usbEvents)
        } catch (_: IllegalArgumentException) {
            // Already unregistered.
        }
        executor.execute { scanner.release() }
        executor.shutdown()
    }

    companion object {
        const val CHANNEL = "com.bionz.looklab/mods"
    }
}

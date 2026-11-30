package com.bionz.looklab.mods

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbManager
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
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
 * - scanCamera() -> Map: the read-only scan (see [CameraScanner]).
 * - installTouchMod({fallbackModel}) -> Map: Mod Loader v2 + MenuTouchFull
 *   into the camera's RAM (see [ModInstaller]); installProgress() is called on
 *   the Dart side as it goes. A JSON receipt (no serial) is kept in the app's
 *   files, mods-receipts/.
 * - installMods({mods, push, remove, acknowledged, fallbackModel}) -> Map:
 *   Mod Loader v2 once, then the plan of the mods switched on (catalog and
 *   custom, see [PhoneModSync]); same progress and receipt. A refusal before
 *   any USB command answers success false, step check_files.
 * - Calls usbChanged() on the Dart side when a USB device comes or goes.
 *
 * As soon as the camera is plugged in and USB access is granted, the
 * interface is claimed (force), so Android's storage driver lets go of the
 * camera's card. It stays claimed until the camera is unplugged.
 */
class ModsChannel(context: Context, messenger: BinaryMessenger) {

    private val context = context.applicationContext

    /** Release files packaged by tool/fetch_mlv2_release.sh (android/app/src/main/assets/mlv2/). */
    private val artifacts = ArtifactSource { name ->
        try {
            this.context.assets.open("mlv2/$name").use { it.readBytes() }
        } catch (_: IOException) {
            null
        }
    }
    private val scanner = CameraScanner(
        AndroidUsbHost(this.context),
        artifactProblems = { VerifiedArtifacts.problems(artifacts) },
        extraModFiles = { PhoneMods.customNames(this.context) },
    )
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
                "peekCamera" -> run(result, scanner::peek)
                "scanCamera" -> run(result, scanner::scan)
                "installTouchMod" -> install(result, call.argument<String>("fallbackModel"))
                "installMods" -> {
                    val ids = call.argument<List<String>>("mods").orEmpty()
                    val push = call.argument<List<String>>("push").orEmpty().toSet()
                    val remove = call.argument<List<String>>("remove").orEmpty().toSet()
                    val acknowledged = call.argument<Boolean>("acknowledged") == true
                    install(result, call.argument<String>("fallbackModel")) {
                        PhoneMods.get(context).request(ids, push, remove, acknowledged)
                    }
                }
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

    private fun run(result: MethodChannel.Result, read: () -> ScanReport) {
        if (!busy.compareAndSet(false, true)) {
            result.error("BUSY", "A camera scan is already running", null)
            return
        }
        executor.execute {
            try {
                val map = read().toMap()
                main.post { result.success(map) }
            } catch (t: Throwable) {
                main.post { result.error("SCAN_FAILED", t.message ?: t.javaClass.simpleName, null) }
            } finally {
                busy.set(false)
            }
        }
    }

    private fun install(result: MethodChannel.Result, fallbackModel: String?, sync: (() -> ModSyncRequest)? = null) {
        if (!busy.compareAndSet(false, true)) {
            result.error("BUSY", "A camera operation is already running", null)
            return
        }
        executor.execute {
            try {
                val request = try {
                    sync?.invoke()
                } catch (e: InstallRefused) {
                    val message = e.message ?: "Refused"
                    main.post { result.success(refusedBeforeUsb(message)) }
                    return@execute
                }
                val outcome = scanner.install(artifacts, fallbackModel, sync = request) { p: InstallProgress ->
                    main.post {
                        channel.invokeMethod(
                            "installProgress",
                            mapOf("step" to p.step.wire, "done" to p.done, "total" to p.total),
                        )
                    }
                }
                val map = outcome.toMap() + ("receipt" to saveReceipt(outcome.toMap()))
                main.post { result.success(map) }
            } catch (t: Throwable) {
                main.post { result.error("INSTALL_FAILED", t.message ?: t.javaClass.simpleName, null) }
            } finally {
                busy.set(false)
            }
        }
    }

    /** The shape of InstallResult.toMap() for a request refused before any USB command. */
    private fun refusedBeforeUsb(message: String): Map<String, Any?> = mapOf(
        "success" to false,
        "step" to InstallStep.CHECK_FILES.wire,
        "message" to message,
        "wrote" to false,
        "cleanup" to "not needed",
        "release" to ReleaseBuild5.TAG,
        "facts" to emptyMap<String, Any?>(),
        "commandsSent" to emptyMap<String, Int>(),
        "log" to listOf("Install refused before any USB command: $message"),
    )

    private fun saveReceipt(map: Map<String, Any?>): String? = try {
        val dir = File(context.filesDir, "mods-receipts").apply { mkdirs() }
        val stamp = SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US).format(Date())
        val file = File(dir, "install-$stamp.json")
        file.writeText(JSONObject(map).toString(2))
        file.absolutePath
    } catch (_: Exception) {
        null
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

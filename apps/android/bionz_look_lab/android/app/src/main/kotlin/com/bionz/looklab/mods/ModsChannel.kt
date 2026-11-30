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
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Method channel com.bionz.looklab/mods. Everything runs on one thread, so
 * a claim and a scan never overlap.
 *
 * - peekCamera() -> Map: passive, lists USB devices and claims the camera's
 *   interface when Android already allows it. Sends nothing to the camera.
 * - scanCamera() -> Map: the read-only scan (see [CameraScanner]).
 * - Calls usbChanged() on the Dart side when a USB device comes or goes.
 *
 * As soon as the camera is plugged in and USB access is granted, the
 * interface is claimed (force), so Android's storage driver lets go of the
 * camera's card. It stays claimed until the camera is unplugged.
 */
class ModsChannel(context: Context, messenger: BinaryMessenger) {

    private val context = context.applicationContext
    private val scanner = CameraScanner(AndroidUsbHost(this.context))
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

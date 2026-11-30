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
 * Method channel com.bionz.looklab/mods. One method in this step:
 * scanCamera() -> Map (see [ScanReport.toMap]). The scan runs on its own
 * thread; an unplug during the scan ends it at once.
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
            if (intent.action != UsbManager.ACTION_USB_DEVICE_DETACHED) return
            intent.usbDevice()?.let { scanner.onDetached(it.deviceName) }
        }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "scanCamera" -> scan(result)
                else -> result.notImplemented()
            }
        }
        AndroidUsbHost.registerNotExported(
            this.context,
            usbEvents,
            IntentFilter(UsbManager.ACTION_USB_DEVICE_DETACHED),
        )
    }

    private fun scan(result: MethodChannel.Result) {
        if (!busy.compareAndSet(false, true)) {
            result.error("BUSY", "A camera scan is already running", null)
            return
        }
        executor.execute {
            try {
                val map = scanner.scan().toMap()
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
        executor.shutdownNow()
    }

    companion object {
        const val CHANNEL = "com.bionz.looklab/mods"
    }
}

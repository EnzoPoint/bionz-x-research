package com.bionz.looklab.mods

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbDeviceConnection
import android.hardware.usb.UsbEndpoint
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbManager
import android.os.Build
import android.os.PowerManager
import android.os.storage.StorageManager
import java.util.concurrent.atomic.AtomicBoolean

/** [UsbHost] on Android's UsbManager. */
class AndroidUsbHost(context: Context) : UsbHost {

    private val context = context.applicationContext
    private val manager = context.getSystemService(Context.USB_SERVICE) as UsbManager

    override fun devices(): List<DeviceInfo> = manager.deviceList.values.map(::describe)

    override fun hasPermission(device: DeviceInfo): Boolean =
        find(device)?.let(manager::hasPermission) ?: false

    override fun requestPermission(device: DeviceInfo, onResult: (Boolean) -> Unit): () -> Unit {
        val usb = find(device)
        if (usb == null) {
            onResult(false)
            return {}
        }
        val registered = AtomicBoolean(true)
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context, intent: Intent) {
                if (intent.action != ACTION_USB_PERMISSION) return
                if (intent.usbDevice()?.deviceName != device.name) return
                onResult(intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false))
            }
        }
        registerNotExported(context, receiver, IntentFilter(ACTION_USB_PERMISSION))
        // Explicit (package set) and mutable, so Android can add the device and the answer.
        val intent = Intent(ACTION_USB_PERMISSION).setPackage(context.packageName)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
        manager.requestPermission(usb, PendingIntent.getBroadcast(context, 0, intent, flags))
        return {
            if (registered.compareAndSet(true, false)) context.unregisterReceiver(receiver)
        }
    }

    override fun open(device: DeviceInfo, selection: Selection.Msc): UsbLink {
        val usb = find(device) ?: throw IllegalStateException("the camera is no longer attached")
        val intf = usb.getInterface(selection.interfaceIndex)
        val endpoints = (0 until intf.endpointCount).map(intf::getEndpoint)
        val bulkIn = endpoints.first { it.address == selection.inEndpoint }
        val bulkOut = endpoints.first { it.address == selection.outEndpoint }
        val connection = manager.openDevice(usb) ?: throw IllegalStateException("openDevice returned nothing")
        // force = true detaches the phone's own storage driver if it took the interface.
        if (!connection.claimInterface(intf, true)) {
            connection.close()
            throw IllegalStateException("claimInterface was refused")
        }
        return AndroidUsbLink(connection, intf, bulkIn, bulkOut)
    }

    override fun storageVolumes(): List<String> {
        val storage = context.getSystemService(StorageManager::class.java) ?: return emptyList()
        return storage.storageVolumes.filter { it.isRemovable }.map { "${it.getDescription(context)}: ${it.state}" }
    }

    /**
     * A partial wake lock: the CPU and the USB host keep running when the
     * screen turns off. The time limit only covers a lock that was never
     * released; an install takes about a minute. WAKE_LOCK is in the manifest.
     */
    override fun <T> keepAwake(block: () -> T): T {
        val power = context.getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return block()
        val lock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, WAKE_LOCK_TAG).apply { setReferenceCounted(false) }
        lock.acquire(KEEP_AWAKE_LIMIT_MS)
        try {
            return block()
        } finally {
            if (lock.isHeld) lock.release()
        }
    }

    private fun find(device: DeviceInfo): UsbDevice? = manager.deviceList[device.name]

    companion object {
        const val ACTION_USB_PERMISSION = "com.bionz.looklab.USB_PERMISSION"
        const val WAKE_LOCK_TAG = "looklab:mods-install"
        const val KEEP_AWAKE_LIMIT_MS = 10 * 60 * 1000L

        fun describe(usb: UsbDevice): DeviceInfo = DeviceInfo(
            name = usb.deviceName,
            vendorId = usb.vendorId,
            productId = usb.productId,
            manufacturerName = usb.manufacturerName,
            productName = usb.productName,
            interfaces = (0 until usb.interfaceCount).map { index ->
                val intf = usb.getInterface(index)
                InterfaceInfo(
                    index = index,
                    id = intf.id,
                    interfaceClass = intf.interfaceClass,
                    subclass = intf.interfaceSubclass,
                    protocol = intf.interfaceProtocol,
                    endpoints = (0 until intf.endpointCount).map { e ->
                        val ep = intf.getEndpoint(e)
                        EndpointInfo(ep.address, ep.type, ep.maxPacketSize)
                    },
                )
            },
        )

        fun registerNotExported(context: Context, receiver: BroadcastReceiver, filter: IntentFilter) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                @Suppress("UnspecifiedRegisterReceiverFlag")
                context.registerReceiver(receiver, filter)
            }
        }
    }
}

internal fun Intent.usbDevice(): UsbDevice? =
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
        getParcelableExtra(UsbManager.EXTRA_DEVICE, UsbDevice::class.java)
    } else {
        @Suppress("DEPRECATION")
        getParcelableExtra(UsbManager.EXTRA_DEVICE)
    }

/** One claimed interface. Safe to close twice and from another thread (unplug). */
private class AndroidUsbLink(
    private val connection: UsbDeviceConnection,
    private val intf: UsbInterface,
    private val bulkIn: UsbEndpoint,
    private val bulkOut: UsbEndpoint,
) : UsbLink {
    private val closed = AtomicBoolean(false)

    override fun bulkOut(data: ByteArray, length: Int, timeoutMs: Int): Int =
        if (closed.get()) -1 else connection.bulkTransfer(bulkOut, data, length, timeoutMs)

    override fun bulkIn(buffer: ByteArray, length: Int, timeoutMs: Int): Int =
        if (closed.get()) -1 else connection.bulkTransfer(bulkIn, buffer, length, timeoutMs)

    override fun clearHalt(inEndpoint: Boolean): Boolean {
        if (closed.get()) return false
        val endpoint = if (inEndpoint) bulkIn else bulkOut
        // Standard request: host to device, recipient endpoint, CLEAR_FEATURE, ENDPOINT_HALT.
        return connection.controlTransfer(
            UsbConstants.USB_DIR_OUT or UsbConstants.USB_TYPE_STANDARD or USB_RECIP_ENDPOINT,
            USB_REQ_CLEAR_FEATURE,
            USB_FEATURE_ENDPOINT_HALT,
            endpoint.address,
            null,
            0,
            1000,
        ) >= 0
    }

    override fun close() {
        if (!closed.compareAndSet(false, true)) return
        connection.releaseInterface(intf)
        connection.close()
    }

    companion object {
        const val USB_RECIP_ENDPOINT = 0x02
        const val USB_REQ_CLEAR_FEATURE = 0x01
        const val USB_FEATURE_ENDPOINT_HALT = 0x00
    }
}

package com.bionz.looklab.mods

/** A USB endpoint as Android describes it (UsbEndpoint), without Android types. */
data class EndpointInfo(val address: Int, val type: Int, val maxPacketSize: Int) {
    val isBulk: Boolean get() = type == USB_ENDPOINT_XFER_BULK
    val isIn: Boolean get() = address and 0x80 != 0

    companion object {
        const val USB_ENDPOINT_XFER_BULK = 2
    }
}

/** A USB interface (UsbInterface). [index] is its position in UsbDevice.getInterface(). */
data class InterfaceInfo(
    val index: Int,
    val id: Int,
    val interfaceClass: Int,
    val subclass: Int,
    val protocol: Int,
    val endpoints: List<EndpointInfo>,
)

/** A USB device (UsbDevice). [name] is its /dev/bus/usb path, the key Android uses. */
data class DeviceInfo(
    val name: String,
    val vendorId: Int,
    val productId: Int,
    val interfaces: List<InterfaceInfo>,
    /** USB string descriptors as Android read them at enumeration, if any. */
    val manufacturerName: String? = null,
    val productName: String? = null,
) {
    fun describe(): String = "%04x:%04x %s".format(vendorId, productId, name) +
        (if (manufacturerName != null || productName != null) " \"${manufacturerName.orEmpty()}\" \"${productName.orEmpty()}\"" else "") +
        interfaces.joinToString("") { i ->
            "\n  interface ${i.id}: class %02x/%02x/%02x, endpoints %s".format(
                i.interfaceClass, i.subclass, i.protocol,
                i.endpoints.joinToString(",") { e -> "%02x%s".format(e.address, if (e.isBulk) "b" else "") },
            )
        }
}

sealed class Selection {
    /** The Mass Storage Bulk-Only interface and its two bulk endpoints. */
    data class Msc(val interfaceIndex: Int, val inEndpoint: Int, val outEndpoint: Int) : Selection()
    data class Refused(val reason: String) : Selection()
}

/**
 * Picks the camera and its interface. Like PMCA's libusb MscContext, a camera is
 * any Sony device whose interface is Mass Storage; only Bulk-Only (protocol 0x50)
 * is supported, which is what the camera exposes. Service (Senser) and updater
 * modes are refused outright: this app never talks to them.
 */
object UsbSelection {
    const val SONY_VID = 0x054C

    /**
     * Camera PIDs to offer the app for (res/xml/sony_camera_filter.xml).
     * 0ca8 is the ILCE-6400's Mass Storage (E0152); the Mac also saw 0ca7 on
     * 30/11. The ILCE-6400A firmware declares the same two pairs (E0506), so
     * both bodies of the Mod Manager's catalog are opened. The interface
     * class decides, not the PID: 0caa (PC Remote) has no Mass Storage
     * interface and is refused by [select].
     */
    val KNOWN_PIDS: Map<Int, String> = mapOf(
        0x0CA8 to "ILCE-6400 Mass Storage",
        0x0CA7 to "ILCE-6400 (0ca7, seen by the Mac)",
    )

    /** PMCA SONY_ID_PRODUCT_SENSER: service mode. */
    val SERVICE_PIDS = setOf(0x02A9, 0x0336)

    /** PMCA SONY_ID_PRODUCT_UPDATER: firmware updater mode. */
    val UPDATER_PIDS = setOf(0x033A, 0x03E2)

    const val USB_CLASS_MASS_STORAGE = 0x08
    const val USB_CLASS_STILL_IMAGE = 0x06
    const val MSC_SUBCLASS_SCSI = 0x06
    const val MSC_PROTOCOL_BULK_ONLY = 0x50

    fun sonyDevices(devices: Collection<DeviceInfo>): List<DeviceInfo> =
        devices.filter { it.vendorId == SONY_VID }.sortedBy { it.name }

    fun select(device: DeviceInfo): Selection {
        if (device.vendorId != SONY_VID) return Selection.Refused("Not a Sony device")
        if (device.productId in SERVICE_PIDS) {
            return Selection.Refused("The camera is in service mode. This app does nothing in that mode: turn the camera off and on.")
        }
        if (device.productId in UPDATER_PIDS) {
            return Selection.Refused("The camera is in firmware update mode. This app does nothing in that mode.")
        }
        val msc = device.interfaces.filter { it.interfaceClass == USB_CLASS_MASS_STORAGE }
        if (msc.isEmpty()) {
            return if (device.interfaces.any { it.interfaceClass == USB_CLASS_STILL_IMAGE }) {
                Selection.Refused("The camera is in PC Remote or MTP mode. Set Menu > USB Connection to Mass Storage.")
            } else {
                Selection.Refused("No Mass Storage interface on this Sony device.")
            }
        }
        val bulkOnly = msc.firstOrNull { it.protocol == MSC_PROTOCOL_BULK_ONLY }
            ?: return Selection.Refused("Mass Storage interface without Bulk-Only transport (protocol 0x50).")
        val bulkIn = bulkOnly.endpoints.firstOrNull { it.isBulk && it.isIn }
        val bulkOut = bulkOnly.endpoints.firstOrNull { it.isBulk && !it.isIn }
        if (bulkIn == null || bulkOut == null) {
            return Selection.Refused("Mass Storage interface is missing a bulk endpoint.")
        }
        return Selection.Msc(bulkOnly.index, bulkIn.address, bulkOut.address)
    }

    /** The first Sony device that has a usable Mass Storage interface, or the reason none does. */
    fun pick(devices: Collection<DeviceInfo>): Pair<DeviceInfo, Selection>? {
        val sony = sonyDevices(devices)
        if (sony.isEmpty()) return null
        val choices = sony.map { it to select(it) }
        return choices.firstOrNull { it.second is Selection.Msc } ?: choices.first()
    }
}

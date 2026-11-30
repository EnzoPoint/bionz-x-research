package com.bionz.looklab

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import java.net.ConnectException
import java.net.Inet4Address
import java.net.NoRouteToHostException
import java.net.SocketException
import java.net.SocketTimeoutException

/**
 * "Test connection" in Settings: one GET /status on the camera through its
 * Wi-Fi, with short timeouts, and a plain reason when it fails.
 *
 * The camera serves one connection at a time and a running sync holds it
 * (a long wait for new photos, or a file transfer). So when the sync is
 * already connected to this address, the answer comes from the sync's own
 * state instead of a second connection that would only wait. Stateless;
 * [run] blocks, so callers run it off the main thread.
 */
object ConnectionCheck {
    const val TIMEOUT_MS = 3000

    /** The camera facts of a /status (CameraStatus.factsMap()) the answer carries. */
    private val FACT_KEYS = listOf(
        "cameraModel", "cameraFirmware", "cameraBuild", "cameraTarget", "cardFolder", "allFolders"
    )

    enum class Reason(val wire: String) {
        NOT_ON_CAMERA_WIFI("notOnCameraWifi"),
        PASSWORD_INVALID("passwordInvalid"),
        NO_ANSWER("noAnswer"),

        /** Reached the camera, but no answer in time: it is serving sync. */
        BUSY("busy"),
        WIFISYNC_OFF("wifiSyncOff"),

        /** The camera answered with an error or something unreadable. */
        CAMERA_ERROR("cameraError"),
        UNKNOWN("unknown"),
    }

    fun run(context: Context, host: String, port: Int): Map<String, Any> {
        fromSyncState(WifiSyncForegroundService.getSnapshot(context), host, port)?.let { return it }

        val cm = context.getSystemService(ConnectivityManager::class.java)
        // Which network is the camera's, by identity: the one the sync holds
        // (requested by name through CameraLink), else a Wi-Fi in the
        // camera's subnet. Internet reachability says nothing about it.
        val held = WifiSyncForegroundService.currentCameraNetwork
        val inCameraSubnet = cm?.let { findWifi(it, subnetPrefix(SyncConfig.DEFAULT_HOST)) }
        val onCameraWifi = held != null || inCameraSubnet != null
        val network = held
            ?: cm?.let { findWifi(it, subnetPrefix(host)) }
            // A custom address (a test machine on the home network) may
            // be reached through any Wi-Fi; the camera's own address never.
            ?: if (host != SyncConfig.DEFAULT_HOST) cm?.let { findWifi(it, null) } else null
        if (network == null) {
            val cfg = SyncConfig.load(context)
            return failure(
                if (!passwordUsable(cfg.psk)) Reason.PASSWORD_INVALID else Reason.NOT_ON_CAMERA_WIFI,
                onCameraWifi
            )
        }
        var client: CameraHttpClient? = null
        return try {
            // Resolved on the camera network, not the phone's default one.
            val address = if (isIpv4Literal(host)) host else network.getByName(host).hostAddress ?: host
            client = CameraHttpClient(
                address,
                port,
                requireBoundNetwork = true,
                connectTimeoutMs = TIMEOUT_MS
            ) { network }
            val status = client.fetchStatus(readTimeoutMs = TIMEOUT_MS)
            mapOf(
                "ok" to true,
                "cameraId" to status.cameraId,
                "channel" to status.apChanspec,
                "widthMhz" to status.apWidth
            ) + status.factsMap()
        } catch (t: Throwable) {
            failure(
                reasonFor(t, client?.connected == true, onCameraWifi, host == SyncConfig.DEFAULT_HOST),
                onCameraWifi
            )
        }
    }

    fun failure(reason: Reason, onCameraWifi: Boolean = false): Map<String, Any> =
        mapOf("ok" to false, "reason" to reason.wire, "onCameraWifi" to onCameraWifi)

    /**
     * Success from the sync's own state when it is connected to [host]:[port]
     * ([state] is WifiSyncForegroundService.getSnapshot), else null.
     */
    fun fromSyncState(state: Map<String, Any?>, host: String, port: Int): Map<String, Any>? {
        if (state["serviceRunning"] != true || state["connectionState"] != "Connected") return null
        if (state["host"] != host || (state["port"] as? Number)?.toInt() != port) return null
        val chanspec = state["chanspec"] as? String ?: ""
        val channel = Regex("""Ch (\d+)""").find(chanspec)?.groupValues?.get(1)?.toInt() ?: 0
        val width = Regex("""\((\d+) MHz\)""").find(chanspec)?.groupValues?.get(1)?.toInt() ?: 0
        return mapOf(
            "ok" to true,
            "syncing" to true,
            "cameraId" to (state["cameraId"] as? String ?: ""),
            "channel" to channel,
            "widthMhz" to width
        ) + FACT_KEYS.mapNotNull { k -> state[k]?.let { k to it } }
    }

    /**
     * Why talking to the camera failed. [connected]: TCP got through, so the
     * camera and its listener are there. [onCameraWifi]: the phone is on the
     * camera's own network. [defaultHost]: the camera's usual address.
     */
    fun reasonFor(t: Throwable, connected: Boolean, onCameraWifi: Boolean, defaultHost: Boolean): Reason {
        if (connected) {
            return when {
                t is CameraHttpException && t.httpCode != 0 -> Reason.CAMERA_ERROR
                t is SocketTimeoutException || t is SocketException || t is CameraHttpException -> Reason.BUSY
                else -> Reason.CAMERA_ERROR
            }
        }
        val offCameraWifi = defaultHost && !onCameraWifi
        return when (t) {
            is CameraHttpException -> when {
                (t.message ?: "").contains("not bound") || offCameraWifi -> Reason.NOT_ON_CAMERA_WIFI
                else -> Reason.NO_ANSWER
            }
            // Nothing listens on the port: on the camera's network, that is
            // WiFiSync switched off.
            is ConnectException -> when {
                (t.message ?: "").contains("refused", ignoreCase = true) && onCameraWifi -> Reason.WIFISYNC_OFF
                offCameraWifi -> Reason.NOT_ON_CAMERA_WIFI
                else -> Reason.NO_ANSWER
            }
            is SocketTimeoutException, is NoRouteToHostException, is SocketException ->
                if (offCameraWifi) Reason.NOT_ON_CAMERA_WIFI else Reason.NO_ANSWER
            else -> Reason.UNKNOWN
        }
    }

    /** A WPA2 passphrase has 8 to 63 characters; anything else cannot join. */
    fun passwordUsable(psk: String): Boolean = psk.length in 8..63

    /** "192.168.122." for "192.168.122.1". */
    fun subnetPrefix(host: String): String {
        val lastDot = host.lastIndexOf('.')
        return if (lastDot > 0) host.substring(0, lastDot + 1) else host
    }

    fun isIpv4Literal(host: String): Boolean {
        val parts = host.split('.')
        return parts.size == 4 && parts.all { p -> p.toIntOrNull()?.let { it in 0..255 } == true }
    }

    /** A Wi-Fi network with an address starting with [prefix] (any Wi-Fi when null). */
    @Suppress("DEPRECATION")
    private fun findWifi(cm: ConnectivityManager, prefix: String?): Network? =
        cm.allNetworks.firstOrNull { network ->
            val caps = cm.getNetworkCapabilities(network)
            caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true &&
                (prefix == null || inSubnet(cm.getLinkProperties(network), prefix))
        }

    private fun inSubnet(lp: LinkProperties?, prefix: String): Boolean =
        lp?.linkAddresses?.any {
            val addr = it.address
            addr is Inet4Address && (addr.hostAddress ?: "").startsWith(prefix)
        } == true
}

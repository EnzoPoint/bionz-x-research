package com.bionz.looklab

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import java.net.ConnectException
import java.net.Inet4Address
import java.net.NoRouteToHostException
import java.net.SocketTimeoutException

/**
 * "Test connection" in Settings: one GET /status on the camera through its
 * Wi-Fi network, with short timeouts, and a plain reason when it fails.
 * Stateless; [run] blocks, so callers run it off the main thread.
 */
object ConnectionCheck {
    const val TIMEOUT_MS = 3000

    enum class Reason(val wire: String) {
        NOT_ON_CAMERA_WIFI("notOnCameraWifi"),
        PASSWORD_INVALID("passwordInvalid"),
        NO_ANSWER("noAnswer"),
        WIFISYNC_OFF("wifiSyncOff"),
        UNKNOWN("unknown"),
    }

    fun run(context: Context, host: String, port: Int): Map<String, Any> {
        // On the camera's own Wi-Fi (its usual 192.168.122.x subnet), so a
        // failure with another address points at the address.
        val onCameraWifi = findCameraNetwork(context, SyncConfig.DEFAULT_HOST, subnetOnly = true) != null
        val network = findCameraNetwork(context, host)
        if (network == null) {
            val cfg = SyncConfig.load(context)
            return failure(
                if (!passwordUsable(cfg.psk)) Reason.PASSWORD_INVALID else Reason.NOT_ON_CAMERA_WIFI,
                onCameraWifi
            )
        }
        return try {
            val status = CameraHttpClient(
                host,
                port,
                requireBoundNetwork = true,
                connectTimeoutMs = TIMEOUT_MS
            ) { network }.fetchStatus(readTimeoutMs = TIMEOUT_MS)
            mapOf(
                "ok" to true,
                "cameraId" to status.cameraId,
                "channel" to status.apChanspec,
                "widthMhz" to status.apWidth
            )
        } catch (t: Throwable) {
            failure(reasonFor(t), onCameraWifi)
        }
    }

    fun failure(reason: Reason, onCameraWifi: Boolean = false): Map<String, Any> =
        mapOf("ok" to false, "reason" to reason.wire, "onCameraWifi" to onCameraWifi)

    /** Why talking to the camera failed, from what the client threw. */
    fun reasonFor(t: Throwable): Reason = when (t) {
        // On the camera's network but nothing listens on the port: the
        // camera's Wi-Fi is up and WiFiSync is not running.
        is ConnectException ->
            if ((t.message ?: "").contains("refused", ignoreCase = true)) Reason.WIFISYNC_OFF
            else Reason.NO_ANSWER
        is SocketTimeoutException, is NoRouteToHostException -> Reason.NO_ANSWER
        is CameraHttpException -> when {
            t.httpCode != 0 -> Reason.WIFISYNC_OFF
            (t.message ?: "").contains("not bound") -> Reason.NOT_ON_CAMERA_WIFI
            else -> Reason.NO_ANSWER
        }
        else -> Reason.UNKNOWN
    }

    /** A WPA2 passphrase has 8 to 63 characters; anything else cannot join. */
    fun passwordUsable(psk: String): Boolean = psk.length in 8..63

    /** "192.168.122." for "192.168.122.1". */
    fun subnetPrefix(host: String): String {
        val lastDot = host.lastIndexOf('.')
        return if (lastDot > 0) host.substring(0, lastDot + 1) else host
    }

    /**
     * The phone's Wi-Fi network that reaches the camera, chosen as the sync
     * service does: one in the camera's subnet first; for the default
     * address, also a Wi-Fi without internet; for a custom address, any
     * Wi-Fi. With [subnetOnly], only a network in the camera's subnet.
     */
    @Suppress("DEPRECATION")
    fun findCameraNetwork(context: Context, host: String, subnetOnly: Boolean = false): Network? {
        val cm = context.getSystemService(ConnectivityManager::class.java) ?: return null
        val prefix = subnetPrefix(host)
        var fallback: Network? = null
        for (network in cm.allNetworks) {
            val caps = cm.getNetworkCapabilities(network) ?: continue
            if (!caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) continue
            if (inSubnet(cm.getLinkProperties(network), prefix)) return network
            if (subnetOnly) continue
            val validated = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
            if (fallback == null && (host != SyncConfig.DEFAULT_HOST || !validated)) {
                fallback = network
            }
        }
        return fallback
    }

    private fun inSubnet(lp: LinkProperties?, prefix: String): Boolean =
        lp?.linkAddresses?.any {
            val addr = it.address
            addr is Inet4Address && (addr.hostAddress ?: "").startsWith(prefix)
        } == true
}

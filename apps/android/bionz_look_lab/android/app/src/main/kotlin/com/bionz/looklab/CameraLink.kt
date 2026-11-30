package com.bionz.looklab

import android.content.Context
import android.net.ConnectivityManager
import android.net.MacAddress
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiNetworkSpecifier
import android.os.Build
import android.os.Handler
import android.os.SystemClock

/**
 * The phone's link to the camera's Wi-Fi: a WifiNetworkSpecifier request,
 * held by the sync service for as long as sync runs.
 *
 * Such a network is local-only: Android does not check it for internet,
 * does not make it the default network and does not mark it "no internet",
 * so the rest of the phone keeps its mobile data. Only the sockets the sync
 * opens on [network] go to the camera.
 *
 * What Android does (AOSP WifiNetworkFactory, checked on the android11,
 * android12, android13 and android14 branches):
 * - The first request shows Android's "connect to device" window.
 * - Android 13 and later skip that window for a request by network name
 *   once the user approved that name for this app (non-open networks:
 *   name and security type). Android 10 to 12 skip it only for a request
 *   that also names the exact access point (BSSID) the user approved, so
 *   there the link asks again by BSSID when it knows it, and otherwise does
 *   not retry on its own.
 * - An approved request that finds nothing gives up after three scans,
 *   10 s apart; [ConnectivityManager.NetworkCallback.onUnavailable] then
 *   comes without any window.
 *
 * So: after a first success, losing the camera (asleep, WiFiSync OFF, out
 * of range) means "searching": the link asks again with a short growing pause (capped at 15 s),
 * silently, and binds the network again when it comes back. Two quick
 * refusals in a row mean Android showed its window again and the user said
 * no: the link stops instead of asking again and again.
 *
 * Not thread-safe: every call and callback runs on the [clock]'s thread
 * (the main thread in the service).
 */
class CameraLink(
    private val requester: LinkRequester,
    private val clock: LinkClock,
    private val approvals: LinkApprovals,
    /** Access points seen in the last scan, by name; null when unreadable. */
    private val visibleAccessPoints: () -> Map<String, Set<String>>?,
    private val sdkInt: Int,
    private val log: (String) -> Unit,
    private val listener: LinkListener
) {
    private var ssid: String? = null
    private var passphrase: String = ""
    private var autoReconnect = true
    private var callback: ConnectivityManager.NetworkCallback? = null
    private var cancelTimer: (() -> Unit)? = null
    private var requestedAt = 0L
    private var backoffMs = FIRST_BACKOFF_MS
    private var quickFails = 0

    var network: Network? = null
        private set

    // Also read by the sync worker thread.
    @Volatile
    var status: LinkStatus = LinkStatus.IDLE
        private set
    private var detail = ""

    /**
     * Starts (or restarts) the link to [ssid]. [userAsked]: the user is in
     * the app (a tap), so Android may show its window; otherwise only a
     * request Android already approved is made.
     */
    fun start(ssid: String, passphrase: String, userAsked: Boolean, autoReconnect: Boolean) {
        stop()
        this.ssid = ssid
        if (!isUsablePassphrase(passphrase)) {
            setStatus(LinkStatus.BAD_PASSWORD)
            return
        }
        this.passphrase = passphrase
        this.autoReconnect = autoReconnect
        backoffMs = FIRST_BACKOFF_MS
        quickFails = 0
        if (userAsked) {
            attempt(interactive = true)
        } else if (canAskSilently(ssid)) {
            attempt(interactive = false)
        } else {
            // Not approved yet and nobody to answer Android's window.
            setStatus(LinkStatus.IDLE)
        }
    }

    /** Releases the request and any pending retry. */
    fun stop() {
        cancelTimer?.invoke()
        cancelTimer = null
        releaseRequest()
        dropNetwork()
        ssid = null
        passphrase = ""
        setStatus(LinkStatus.IDLE)
    }

    private fun canAskSilently(ssid: String): Boolean =
        approvals.isApproved(ssid) && (sdkInt >= ANDROID_13 || approvals.approvedBssid(ssid) != null)

    private fun attempt(interactive: Boolean) {
        val name = ssid ?: return
        cancelTimer?.invoke()
        cancelTimer = null
        // Android 10 to 12: a silent request must name the approved access
        // point, and is only worth making when that access point is in view
        // (otherwise Android may show its window).
        val bssid = if (!interactive && sdkInt < ANDROID_13) approvals.approvedBssid(name) else null
        if (bssid != null) {
            val seen = visibleAccessPoints()?.get(name)
            if (seen == null || bssid !in seen) {
                retryLater()
                return
            }
        }
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                if (callback === this) onConnected(network)
            }

            override fun onLost(network: Network) {
                if (callback === this && this@CameraLink.network == network) onLostNetwork()
            }

            override fun onUnavailable() {
                if (callback === this) onAttemptFailed(timedOut = false)
            }
        }
        callback = cb
        requestedAt = clock.now()
        setStatus(if (interactive) LinkStatus.JOINING else LinkStatus.SEARCHING)
        try {
            requester.request(LinkSpec(name, passphrase, bssid), cb)
        } catch (_: SecurityException) {
            callback = null
            setStatus(LinkStatus.NEEDS_PERMISSION)
            return
        } catch (_: IllegalArgumentException) {
            // The builder refused the name or the password.
            callback = null
            setStatus(LinkStatus.BAD_PASSWORD)
            return
        } catch (t: Throwable) {
            callback = null
            setStatus(LinkStatus.ERROR, t.message ?: t.javaClass.simpleName)
            return
        }
        cancelTimer = clock.schedule(ATTEMPT_TIMEOUT_MS) {
            if (callback === cb && network == null) onAttemptFailed(timedOut = true)
        }
    }

    private fun onConnected(net: Network) {
        cancelTimer?.invoke()
        cancelTimer = null
        val name = ssid ?: return
        network = net
        backoffMs = FIRST_BACKOFF_MS
        quickFails = 0
        approvals.markApproved(name, visibleAccessPoints()?.get(name)?.singleOrNull())
        listener.onNetwork(net)
        setStatus(LinkStatus.CONNECTED)
    }

    private fun onLostNetwork() {
        releaseRequest()
        dropNetwork()
        retryLater()
    }

    private fun onAttemptFailed(timedOut: Boolean) {
        val name = ssid ?: return
        cancelTimer?.invoke()
        cancelTimer = null
        releaseRequest()
        val quick = !timedOut && clock.now() - requestedAt < QUICK_FAIL_MS
        if (autoReconnect && canAskSilently(name)) {
            // Approved before: the camera is just not around. A quick "no"
            // means Android showed its window again and the user refused.
            quickFails = if (quick) quickFails + 1 else 0
            if (quickFails >= MAX_QUICK_FAILS) {
                approvals.forget()
                setStatus(LinkStatus.REFUSED)
                return
            }
            retryLater()
            return
        }
        setStatus(
            if (timedOut) LinkStatus.TIMEOUT else classifyUnavailable(name, visibleAccessPoints())
        )
    }

    /**
     * Asks again silently after 5 s, 10 s, then 15 s at most (the camera may
     * stay awake only about a minute); or says to tap again.
     */
    private fun retryLater() {
        val name = ssid ?: return
        if (!autoReconnect || !canAskSilently(name)) {
            setStatus(LinkStatus.LOST)
            return
        }
        setStatus(LinkStatus.SEARCHING)
        val delay = backoffMs
        backoffMs = minOf(backoffMs * 2, MAX_BACKOFF_MS)
        cancelTimer = clock.schedule(delay) {
            cancelTimer = null
            attempt(interactive = false)
        }
    }

    private fun releaseRequest() {
        val cb = callback ?: return
        callback = null
        try {
            requester.release(cb)
        } catch (_: Throwable) {
        }
    }

    private fun dropNetwork() {
        if (network == null) return
        network = null
        listener.onNetwork(null)
    }

    /** Reports a change once: no repeated lines while it keeps searching. */
    private fun setStatus(next: LinkStatus, nextDetail: String = "") {
        if (next == status && nextDetail == detail) return
        status = next
        detail = nextDetail
        val name = ssid ?: ""
        log(
            when (next) {
                LinkStatus.IDLE -> "Camera Wi-Fi link released"
                LinkStatus.JOINING -> "Asking Android for camera Wi-Fi $name"
                LinkStatus.CONNECTED -> "Camera Wi-Fi $name connected (photos only)"
                LinkStatus.SEARCHING -> "Looking for camera Wi-Fi $name"
                else -> "Camera Wi-Fi $name: ${next.wire}" + if (nextDetail.isEmpty()) "" else " ($nextDetail)"
            }
        )
        listener.onStatus(next, nextDetail)
    }

    companion object {
        const val ANDROID_13 = 33
        const val ATTEMPT_TIMEOUT_MS = 60_000L
        const val FIRST_BACKOFF_MS = 5_000L
        const val MAX_BACKOFF_MS = 15_000L
        const val QUICK_FAIL_MS = 5_000L
        const val MAX_QUICK_FAILS = 2

        /** WPA2 passphrase: 8 to 63 printable ASCII characters. */
        fun isUsablePassphrase(passphrase: String): Boolean =
            passphrase.length in 8..63 && passphrase.all { it.code in 0x20..0x7E }

        /**
         * Android does not say why a request failed. If the last scan shows
         * the camera's name, the window was refused or the password is
         * wrong; if the scan is readable and the name is absent, the camera
         * network is not there.
         */
        fun classifyUnavailable(ssid: String, visible: Map<String, Set<String>>?): LinkStatus =
            if (visible.isNullOrEmpty() || visible.containsKey(ssid)) {
                LinkStatus.NOT_JOINED
            } else {
                LinkStatus.NOT_FOUND
            }
    }
}

/** Link states, sent to Dart as `cameraLink` in the sync snapshot. */
enum class LinkStatus(val wire: String) {
    IDLE("idle"),
    JOINING("joining"),
    CONNECTED("connected"),
    SEARCHING("searching"),
    NOT_FOUND("notFound"),
    NOT_JOINED("notJoined"),
    REFUSED("refused"),
    TIMEOUT("timeout"),
    BAD_PASSWORD("badPassword"),
    NEEDS_PERMISSION("needsPermission"),
    LOST("lost"),
    ERROR("error"),
}

/** One request. The passphrase never appears in [toString]. */
class LinkSpec(val ssid: String, val passphrase: String, val bssid: String?) {
    override fun toString() = "LinkSpec(ssid=$ssid, bssid=$bssid)"
}

interface LinkRequester {
    fun request(spec: LinkSpec, callback: ConnectivityManager.NetworkCallback)
    fun release(callback: ConnectivityManager.NetworkCallback)
}

interface LinkClock {
    fun now(): Long

    /** Runs [task] after [delayMs]; returns a cancel function. */
    fun schedule(delayMs: Long, task: () -> Unit): () -> Unit
}

/** What Android approved for this app, as far as the app knows. */
interface LinkApprovals {
    fun isApproved(ssid: String): Boolean
    fun approvedBssid(ssid: String): String?
    fun markApproved(ssid: String, bssid: String?)
    fun forget()
}

interface LinkListener {
    /** The camera network to bind the sync to, or null when it is gone. */
    fun onNetwork(network: Network?)
    fun onStatus(status: LinkStatus, detail: String)
}

/** The real request: a local-only Wi-Fi network named by the camera's SSID. */
class SpecifierLinkRequester(
    private val connectivityManager: ConnectivityManager,
    private val handler: Handler
) : LinkRequester {
    override fun request(spec: LinkSpec, callback: ConnectivityManager.NetworkCallback) {
        check(Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
        val specifier = WifiNetworkSpecifier.Builder()
            .setSsid(spec.ssid)
            .setWpa2Passphrase(spec.passphrase)
            .apply { spec.bssid?.let { setBssid(MacAddress.fromString(it)) } }
            .build()
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .setNetworkSpecifier(specifier)
            .build()
        connectivityManager.requestNetwork(request, callback, handler)
    }

    override fun release(callback: ConnectivityManager.NetworkCallback) {
        connectivityManager.unregisterNetworkCallback(callback)
    }
}

class HandlerLinkClock(private val handler: Handler) : LinkClock {
    override fun now(): Long = SystemClock.elapsedRealtime()

    override fun schedule(delayMs: Long, task: () -> Unit): () -> Unit {
        val runnable = Runnable { task() }
        handler.postDelayed(runnable, delayMs)
        return { handler.removeCallbacks(runnable) }
    }
}

/** Kept in the app's own preferences; cleared when Android stops approving. */
class PrefsLinkApprovals(context: Context) : LinkApprovals {
    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    override fun isApproved(ssid: String): Boolean = prefs.getString(KEY_SSID, null) == ssid

    override fun approvedBssid(ssid: String): String? =
        if (isApproved(ssid)) prefs.getString(KEY_BSSID, null) else null

    override fun markApproved(ssid: String, bssid: String?) {
        // Keep a known access point when this scan did not show it.
        val keep = bssid ?: approvedBssid(ssid)
        prefs.edit().putString(KEY_SSID, ssid).putString(KEY_BSSID, keep).apply()
    }

    override fun forget() {
        prefs.edit().remove(KEY_SSID).remove(KEY_BSSID).apply()
    }

    private companion object {
        const val PREFS_NAME = "bionz_camera_link"
        const val KEY_SSID = "approvedSsid"
        const val KEY_BSSID = "approvedBssid"
    }
}

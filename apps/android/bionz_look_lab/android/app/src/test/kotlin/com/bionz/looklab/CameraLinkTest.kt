package com.bionz.looklab

import android.net.ConnectivityManager
import android.net.Network
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowNetwork

/**
 * The camera Wi-Fi link's state machine, with fakes for Android's request,
 * the clock, the approvals and the scan: first join, refusal, camera not
 * there, camera lost and back, quick refusals, timeouts, stop.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class CameraLinkTest {
    private val ssid = "A6400-5G-SYNC"
    private val psk = "a6400-wifisync"
    private val bssid = "02:11:22:33:44:55"

    private class FakeRequester : LinkRequester {
        val requests = mutableListOf<LinkSpec>()
        val released = mutableListOf<ConnectivityManager.NetworkCallback>()
        var callback: ConnectivityManager.NetworkCallback? = null
        var failWith: Throwable? = null

        override fun request(spec: LinkSpec, callback: ConnectivityManager.NetworkCallback) {
            failWith?.let { throw it }
            requests += spec
            this.callback = callback
        }

        override fun release(callback: ConnectivityManager.NetworkCallback) {
            released += callback
            if (this.callback === callback) this.callback = null
        }
    }

    private class FakeClock : LinkClock {
        var now = 0L
        private val tasks = mutableListOf<Pair<Long, () -> Unit>>()

        override fun now() = now

        override fun schedule(delayMs: Long, task: () -> Unit): () -> Unit {
            val entry = (now + delayMs) to task
            tasks += entry
            return { tasks.remove(entry) }
        }

        fun advance(ms: Long) {
            val until = now + ms
            while (true) {
                val next = tasks.filter { it.first <= until }.minByOrNull { it.first } ?: break
                tasks.remove(next)
                now = next.first
                next.second()
            }
            now = until
        }

        val pending get() = tasks.size
    }

    private class FakeApprovals : LinkApprovals {
        var ssid: String? = null
        var bssid: String? = null
        override fun isApproved(ssid: String) = this.ssid == ssid
        override fun approvedBssid(ssid: String) = if (isApproved(ssid)) bssid else null
        override fun markApproved(ssid: String, bssid: String?) {
            this.ssid = ssid
            this.bssid = bssid ?: this.bssid
        }

        override fun forget() {
            ssid = null
            bssid = null
        }
    }

    private val requester = FakeRequester()
    private val clock = FakeClock()
    private val approvals = FakeApprovals()
    private var scan: Map<String, Set<String>>? = null
    private val logs = mutableListOf<String>()
    private val statuses = mutableListOf<LinkStatus>()
    private var bound: Network? = null

    private fun link(sdk: Int = 36) = CameraLink(
        requester = requester,
        clock = clock,
        approvals = approvals,
        visibleAccessPoints = { scan },
        sdkInt = sdk,
        log = { logs += it },
        listener = object : LinkListener {
            override fun onNetwork(network: Network?) {
                bound = network
            }

            override fun onStatus(status: LinkStatus, detail: String) {
                statuses += status
            }
        }
    )

    private fun net(id: Int): Network = ShadowNetwork.newInstance(id)

    @Test
    fun firstJoinConnectsBindsAndRemembersTheApproval() {
        val link = link()
        scan = mapOf(ssid to setOf(bssid))
        link.start(ssid, psk, userAsked = true, autoReconnect = true)
        assertEquals(LinkStatus.JOINING, link.status)
        assertEquals(ssid, requester.requests.single().ssid)
        assertNull("Android 13+: by name only", requester.requests.single().bssid)

        val n = net(101)
        requester.callback!!.onAvailable(n)
        assertEquals(LinkStatus.CONNECTED, link.status)
        assertEquals(n, bound)
        assertTrue(approvals.isApproved(ssid))
        assertEquals(bssid, approvals.bssid)
    }

    @Test
    fun refusedFirstWindowSaysSoAndDoesNotAskAgain() {
        val link = link()
        scan = mapOf(ssid to setOf(bssid)) // the camera is there
        link.start(ssid, psk, userAsked = true, autoReconnect = true)
        clock.advance(2_000)
        requester.callback!!.onUnavailable()

        assertEquals(LinkStatus.NOT_JOINED, link.status)
        assertEquals(1, requester.released.size)
        clock.advance(10 * 60_000)
        assertEquals("no second window", 1, requester.requests.size)
    }

    @Test
    fun cameraNotInTheScanIsNotFound() {
        val link = link()
        scan = mapOf("HomeWifi" to setOf("aa:bb:cc:dd:ee:ff"))
        link.start(ssid, psk, userAsked = true, autoReconnect = true)
        clock.advance(30_000)
        requester.callback!!.onUnavailable()
        assertEquals(LinkStatus.NOT_FOUND, link.status)
    }

    @Test
    fun unreadableScanGivesTheCombinedReason() {
        assertEquals(LinkStatus.NOT_JOINED, CameraLink.classifyUnavailable(ssid, null))
        assertEquals(LinkStatus.NOT_JOINED, CameraLink.classifyUnavailable(ssid, emptyMap()))
        assertEquals(
            LinkStatus.NOT_FOUND,
            CameraLink.classifyUnavailable(ssid, mapOf("Other" to setOf(bssid)))
        )
    }

    @Test
    fun cameraLostThenBackReconnectsSilentlyWithBackoff() {
        val link = link()
        link.start(ssid, psk, userAsked = true, autoReconnect = true)
        val first = net(1)
        requester.callback!!.onAvailable(first)

        // Camera asleep or WiFiSync OFF.
        requester.callback!!.onLost(first)
        assertEquals(LinkStatus.SEARCHING, link.status)
        assertNull(bound)
        assertEquals("the old request is released", 1, requester.released.size)
        assertEquals(1, requester.requests.size)

        // First retry after 5 s: Android scans 3 times, finds nothing.
        clock.advance(5_000)
        assertEquals(2, requester.requests.size)
        clock.advance(30_000)
        requester.callback!!.onUnavailable()
        assertEquals(LinkStatus.SEARCHING, link.status)

        // Next pause doubles (10 s); camera back on the third try.
        clock.advance(9_999)
        assertEquals(2, requester.requests.size)
        clock.advance(1)
        assertEquals(3, requester.requests.size)
        val again = net(2)
        requester.callback!!.onAvailable(again)
        assertEquals(LinkStatus.CONNECTED, link.status)
        assertEquals(again, bound)

        // One SEARCHING line for the whole wait, no error in between.
        assertEquals(
            listOf(LinkStatus.JOINING, LinkStatus.CONNECTED, LinkStatus.SEARCHING, LinkStatus.CONNECTED),
            statuses
        )
    }

    @Test
    fun backoffStopsGrowingAtFifteenSeconds() {
        val link = link()
        approvals.markApproved(ssid, null)
        link.start(ssid, psk, userAsked = false, autoReconnect = true)
        repeat(8) {
            clock.advance(30_000)
            requester.callback?.onUnavailable()
            clock.advance(CameraLink.MAX_BACKOFF_MS)
        }
        assertEquals(LinkStatus.SEARCHING, link.status)
        assertTrue(requester.requests.size >= 8)
    }

    @Test
    fun lostThenBackWithinTenSecondsIsRequestedAgainInsideTheCap() {
        val link = link()
        link.start(ssid, psk, userAsked = true, autoReconnect = true)
        val first = net(1)
        requester.callback!!.onAvailable(first)
        requester.callback!!.onLost(first)
        clock.advance(CameraLink.FIRST_BACKOFF_MS)
        assertEquals(2, requester.requests.size)
        val again = net(2)
        requester.callback!!.onAvailable(again)
        assertEquals(LinkStatus.CONNECTED, link.status)
        assertEquals(again, bound)
    }

    @Test
    fun onUnavailableAsksAgainWithinTheCapEvenAfterManyFailures() {
        val link = link()
        approvals.markApproved(ssid, null)
        link.start(ssid, psk, userAsked = false, autoReconnect = true)
        repeat(6) { i ->
            clock.advance(30_000) // Android's three scans
            requester.callback!!.onUnavailable()
            val before = requester.requests.size
            clock.advance(CameraLink.MAX_BACKOFF_MS)
            assertEquals("re-request $i inside the cap", before + 1, requester.requests.size)
        }
        assertEquals(15_000L, CameraLink.MAX_BACKOFF_MS)
        assertEquals("one SEARCHING line, none per retry", 1, logs.count { it.startsWith("Looking for") })
    }

    @Test
    fun twoQuickRefusalsWhileSearchingStopAskingAndForgetTheApproval() {
        val link = link()
        approvals.markApproved(ssid, null)
        link.start(ssid, psk, userAsked = false, autoReconnect = true)
        clock.advance(1_000)
        requester.callback!!.onUnavailable() // window shown again, refused
        assertEquals(LinkStatus.SEARCHING, link.status)
        clock.advance(CameraLink.FIRST_BACKOFF_MS)
        clock.advance(1_000)
        requester.callback!!.onUnavailable()

        assertEquals(LinkStatus.REFUSED, link.status)
        assertFalse(approvals.isApproved(ssid))
        clock.advance(10 * 60_000)
        assertEquals(2, requester.requests.size)
    }

    @Test
    fun aRestartWithoutApprovalWaitsForTheUser() {
        val link = link()
        link.start(ssid, psk, userAsked = false, autoReconnect = true)
        assertEquals(LinkStatus.IDLE, link.status)
        assertTrue(requester.requests.isEmpty())
    }

    @Test
    fun noAnswerInTimeIsATimeout() {
        val link = link()
        link.start(ssid, psk, userAsked = true, autoReconnect = true)
        clock.advance(CameraLink.ATTEMPT_TIMEOUT_MS)
        assertEquals(LinkStatus.TIMEOUT, link.status)
        assertEquals(1, requester.released.size)
    }

    @Test
    fun aPasswordAndroidCannotUseIsNeverRequested() {
        val link = link()
        link.start(ssid, "short", userAsked = true, autoReconnect = true)
        assertEquals(LinkStatus.BAD_PASSWORD, link.status)
        assertTrue(requester.requests.isEmpty())
        assertFalse(CameraLink.isUsablePassphrase("x".repeat(64)))
        assertFalse(CameraLink.isUsablePassphrase("caméra-wifi"))
        assertTrue(CameraLink.isUsablePassphrase(psk))
    }

    @Test
    fun missingPermissionIsReported() {
        val link = link()
        requester.failWith = SecurityException("NEARBY_WIFI_DEVICES")
        link.start(ssid, psk, userAsked = true, autoReconnect = true)
        assertEquals(LinkStatus.NEEDS_PERMISSION, link.status)
    }

    @Test
    fun stopReleasesTheRequestAndThePendingRetry() {
        val link = link()
        link.start(ssid, psk, userAsked = true, autoReconnect = true)
        val n = net(7)
        requester.callback!!.onAvailable(n)
        requester.callback!!.onLost(n)
        assertEquals(1, clock.pending)

        link.stop()
        assertEquals(LinkStatus.IDLE, link.status)
        assertEquals(0, clock.pending)
        clock.advance(10 * 60_000)
        assertEquals(1, requester.requests.size)

        // A stop while connected releases the held request.
        link.start(ssid, psk, userAsked = true, autoReconnect = true)
        val held = requester.callback!!
        held.onAvailable(net(8))
        link.stop()
        assertTrue(requester.released.contains(held))
        assertNull(bound)
    }

    @Test
    fun withoutAutoReconnectALossAsksForATap() {
        val link = link()
        link.start(ssid, psk, userAsked = true, autoReconnect = false)
        val n = net(3)
        requester.callback!!.onAvailable(n)
        requester.callback!!.onLost(n)
        assertEquals(LinkStatus.LOST, link.status)
        clock.advance(10 * 60_000)
        assertEquals(1, requester.requests.size)
    }

    @Test
    fun android12AsksAgainByTheApprovedAccessPointOnlyWhenItIsInView() {
        val link = link(sdk = 31)
        scan = mapOf(ssid to setOf(bssid))
        link.start(ssid, psk, userAsked = true, autoReconnect = true)
        val n = net(4)
        requester.callback!!.onAvailable(n)
        assertEquals(bssid, approvals.bssid)

        requester.callback!!.onLost(n)
        scan = emptyMap()
        clock.advance(CameraLink.FIRST_BACKOFF_MS)
        assertEquals("not in view: no request, no window", 1, requester.requests.size)
        assertEquals(LinkStatus.SEARCHING, link.status)

        scan = mapOf(ssid to setOf(bssid))
        clock.advance(2 * CameraLink.FIRST_BACKOFF_MS)
        assertEquals(2, requester.requests.size)
        assertEquals(bssid, requester.requests.last().bssid)
    }

    @Test
    fun android12WithoutAKnownAccessPointDoesNotRetryOnItsOwn() {
        val link = link(sdk = 30)
        scan = null // no location permission: BSSID unknown
        link.start(ssid, psk, userAsked = true, autoReconnect = true)
        val n = net(5)
        requester.callback!!.onAvailable(n)
        requester.callback!!.onLost(n)
        assertEquals(LinkStatus.LOST, link.status)
        clock.advance(10 * 60_000)
        assertEquals(1, requester.requests.size)
    }

    @Test
    fun thePasswordNeverReachesTheLog() {
        val link = link()
        link.start(ssid, psk, userAsked = true, autoReconnect = true)
        requester.callback!!.onUnavailable()
        link.start(ssid, psk, userAsked = true, autoReconnect = true)
        requester.callback!!.onAvailable(net(9))
        link.stop()
        assertTrue(logs.isNotEmpty())
        assertTrue(logs.none { it.contains(psk) })
        assertFalse(requester.requests.first().toString().contains(psk))
    }
}

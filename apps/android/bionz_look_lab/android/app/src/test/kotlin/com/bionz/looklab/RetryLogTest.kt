package com.bionz.looklab

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test

/** One retry line per reason in the transfer log, not one per try. */
class RetryLogTest {

    @Test
    fun theSameFailureWithOtherPortsAndTimingsIsOneReason() {
        val first = "failed to connect to /192.168.122.1 (port 8765) from /192.168.0.34 " +
            "(port 41234) after 3007ms: isConnected failed: EHOSTUNREACH (No route to host)"
        val next = "failed to connect to /192.168.122.1 (port 8765) from /192.168.0.34 " +
            "(port 52811) after 4012ms: isConnected failed: EHOSTUNREACH (No route to host)"
        assertEquals(
            WifiSyncForegroundService.retryReason(first),
            WifiSyncForegroundService.retryReason(next)
        )
    }

    @Test
    fun anotherFailureIsAnotherReason() {
        assertNotEquals(
            WifiSyncForegroundService.retryReason("Camera Wi-Fi network not bound"),
            WifiSyncForegroundService.retryReason("connect timed out")
        )
    }
}

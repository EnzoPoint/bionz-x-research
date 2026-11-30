package com.bionz.looklab

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.ConnectException
import java.net.NoRouteToHostException
import java.net.SocketTimeoutException

class ConnectionCheckTest {
    @Test
    fun refusedConnectionMeansWifiSyncIsNotRunning() {
        assertEquals(
            ConnectionCheck.Reason.WIFISYNC_OFF,
            ConnectionCheck.reasonFor(ConnectException("failed to connect: ECONNREFUSED (Connection refused)"))
        )
    }

    @Test
    fun silenceMeansTheCameraDoesNotAnswer() {
        assertEquals(
            ConnectionCheck.Reason.NO_ANSWER,
            ConnectionCheck.reasonFor(SocketTimeoutException("connect timed out"))
        )
        assertEquals(
            ConnectionCheck.Reason.NO_ANSWER,
            ConnectionCheck.reasonFor(NoRouteToHostException("Host unreachable"))
        )
        assertEquals(
            ConnectionCheck.Reason.NO_ANSWER,
            ConnectionCheck.reasonFor(ConnectException("Network is unreachable"))
        )
    }

    @Test
    fun anHttpErrorMeansSomethingElseAnswered() {
        assertEquals(
            ConnectionCheck.Reason.WIFISYNC_OFF,
            ConnectionCheck.reasonFor(CameraHttpException("/status failed with HTTP 404", 404))
        )
    }

    @Test
    fun noCameraNetworkMeansNotOnItsWifi() {
        assertEquals(
            ConnectionCheck.Reason.NOT_ON_CAMERA_WIFI,
            ConnectionCheck.reasonFor(CameraHttpException("Camera Wi-Fi network not bound"))
        )
    }

    @Test
    fun anythingElseIsUnknown() {
        assertEquals(
            ConnectionCheck.Reason.UNKNOWN,
            ConnectionCheck.reasonFor(IllegalStateException("bad json"))
        )
    }

    @Test
    fun passwordsOutsideWpa2LengthsCannotWork() {
        assertFalse(ConnectionCheck.passwordUsable("short"))
        assertFalse(ConnectionCheck.passwordUsable("x".repeat(64)))
        assertTrue(ConnectionCheck.passwordUsable("12345678"))
    }

    @Test
    fun subnetPrefixDropsTheLastOctet() {
        assertEquals("192.168.122.", ConnectionCheck.subnetPrefix("192.168.122.1"))
        assertEquals("camera", ConnectionCheck.subnetPrefix("camera"))
    }

    @Test
    fun failuresUseTheWireNames() {
        assertEquals(
            mapOf("ok" to false, "reason" to "wifiSyncOff", "onCameraWifi" to true),
            ConnectionCheck.failure(ConnectionCheck.Reason.WIFISYNC_OFF, onCameraWifi = true)
        )
    }
}

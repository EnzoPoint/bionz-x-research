package com.bionz.looklab

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.ConnectException
import java.net.NoRouteToHostException
import java.net.SocketTimeoutException

class ConnectionCheckTest {
    private fun reason(
        t: Throwable,
        connected: Boolean = false,
        onCameraWifi: Boolean = true,
        defaultHost: Boolean = true
    ) = ConnectionCheck.reasonFor(t, connected, onCameraWifi, defaultHost)

    @Test
    fun aConnectedSyncAnswersFromItsOwnState() {
        val state = mapOf<String, Any?>(
            "serviceRunning" to true,
            "connectionState" to "Connected",
            "host" to "192.168.122.1",
            "port" to 8765,
            "cameraId" to "a6c5b626",
            "chanspec" to "Ch 36 (80 MHz)"
        )
        assertEquals(
            mapOf("ok" to true, "syncing" to true, "cameraId" to "a6c5b626", "channel" to 36, "widthMhz" to 80),
            ConnectionCheck.fromSyncState(state, "192.168.122.1", 8765)
        )
        // Another address, or sync not connected: probe instead.
        assertNull(ConnectionCheck.fromSyncState(state, "10.0.0.5", 8765))
        assertNull(ConnectionCheck.fromSyncState(state + ("connectionState" to "Waiting (2000 ms)"), "192.168.122.1", 8765))
        assertNull(ConnectionCheck.fromSyncState(state + ("serviceRunning" to false), "192.168.122.1", 8765))
    }

    @Test
    fun noAnswerAfterTcpGotThroughIsBusyNotOff() {
        // The camera serves one connection at a time: a reply that does not
        // come while sync holds it is not "check the camera is on".
        assertEquals(ConnectionCheck.Reason.BUSY, reason(SocketTimeoutException("Read timed out"), connected = true))
        assertEquals(
            ConnectionCheck.Reason.BUSY,
            reason(CameraHttpException("Unexpected EOF while reading headers"), connected = true)
        )
        assertEquals(
            ConnectionCheck.Reason.CAMERA_ERROR,
            reason(CameraHttpException("/status failed with HTTP 500", 500), connected = true)
        )
        assertEquals(ConnectionCheck.Reason.CAMERA_ERROR, reason(IllegalStateException("bad json"), connected = true))
    }

    @Test
    fun aWifiThatIsNotTheCamerasIsSaidSoWhateverItsInternet() {
        // Captive portal or outage: a timeout there is "not on the camera's
        // Wi-Fi", not "the camera does not answer".
        assertEquals(
            ConnectionCheck.Reason.NOT_ON_CAMERA_WIFI,
            reason(SocketTimeoutException("connect timed out"), onCameraWifi = false)
        )
        assertEquals(
            ConnectionCheck.Reason.NOT_ON_CAMERA_WIFI,
            reason(ConnectException("ECONNREFUSED (Connection refused)"), onCameraWifi = false)
        )
        assertEquals(
            ConnectionCheck.Reason.NOT_ON_CAMERA_WIFI,
            reason(CameraHttpException("Camera Wi-Fi network not bound"))
        )
    }

    @Test
    fun onTheCameraWifiRefusedMeansWifiSyncOffAndSilenceNoAnswer() {
        assertEquals(
            ConnectionCheck.Reason.WIFISYNC_OFF,
            reason(ConnectException("failed to connect: ECONNREFUSED (Connection refused)"))
        )
        assertEquals(ConnectionCheck.Reason.NO_ANSWER, reason(SocketTimeoutException("connect timed out")))
        assertEquals(ConnectionCheck.Reason.NO_ANSWER, reason(NoRouteToHostException("Host unreachable")))
    }

    @Test
    fun aCustomAddressOffTheCameraIsNotBlamedOnWifiSync() {
        assertEquals(
            ConnectionCheck.Reason.NO_ANSWER,
            reason(ConnectException("Connection refused"), onCameraWifi = false, defaultHost = false)
        )
        assertEquals(
            ConnectionCheck.Reason.NO_ANSWER,
            reason(SocketTimeoutException("connect timed out"), onCameraWifi = false, defaultHost = false)
        )
    }

    @Test
    fun anythingElseIsUnknown() {
        assertEquals(ConnectionCheck.Reason.UNKNOWN, reason(IllegalStateException("odd")))
    }

    @Test
    fun passwordsOutsideWpa2LengthsCannotWork() {
        assertFalse(ConnectionCheck.passwordUsable("short"))
        assertFalse(ConnectionCheck.passwordUsable("x".repeat(64)))
        assertTrue(ConnectionCheck.passwordUsable("12345678"))
    }

    @Test
    fun addressesAreKeptAsIpOrResolvedOnTheCameraNetwork() {
        assertEquals("192.168.122.", ConnectionCheck.subnetPrefix("192.168.122.1"))
        assertTrue(ConnectionCheck.isIpv4Literal("192.168.122.1"))
        assertFalse(ConnectionCheck.isIpv4Literal("camera.local"))
        assertFalse(ConnectionCheck.isIpv4Literal("192.168.1.300"))
    }

    @Test
    fun failuresUseTheWireNames() {
        assertEquals(
            mapOf("ok" to false, "reason" to "busy", "onCameraWifi" to true),
            ConnectionCheck.failure(ConnectionCheck.Reason.BUSY, onCameraWifi = true)
        )
    }

    @Test
    fun theSyncsAnswerCarriesWhatStatusSaidOfTheCamera() {
        val state = mapOf<String, Any?>(
            "serviceRunning" to true,
            "connectionState" to "Connected",
            "host" to "192.168.122.1",
            "port" to 8765,
            "cameraId" to "a6e41f02",
            "chanspec" to "Ch 36 (80 MHz)",
            "cameraModel" to "ILCE-6400",
            "cameraBuild" to "8.2.5.7",
            "cameraTarget" to "ilce_6400_8257",
            "cardFolder" to "102MSDCF"
        )
        val answer = ConnectionCheck.fromSyncState(state, "192.168.122.1", 8765)!!
        assertEquals("ILCE-6400", answer["cameraModel"])
        assertEquals("8.2.5.7", answer["cameraBuild"])
        assertEquals("ilce_6400_8257", answer["cameraTarget"])
        // Only what the sync knows: no invented firmware.
        assertNull(answer["cameraFirmware"])
    }
}

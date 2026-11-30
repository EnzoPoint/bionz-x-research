package com.bionz.looklab.mods

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.concurrent.thread

/** The whole scan against a fake phone USB host and a fake camera. */
class CameraScannerTest {

    private val a6400 = DeviceInfo(
        "/dev/bus/usb/002/004",
        0x054C,
        0x0CA8,
        listOf(
            InterfaceInfo(
                0, 0, 0x08, 0x06, 0x50,
                listOf(EndpointInfo(0x81, 2, 512), EndpointInfo(0x02, 2, 512)),
            ),
        ),
    )

    private class FakeHost(
        var devices: List<DeviceInfo>,
        val camera: FakeSonyCamera = FakeSonyCamera(),
        var granted: Boolean = true,
        /** Answer to the dialog; null = the user never answers. */
        var answer: Boolean? = true,
        var openError: String? = null,
        var volumes: List<String> = listOf("Clé USB Sony: unmountable"),
    ) : UsbHost {
        var requests = 0
        var stoppedListening = 0
        var opened = 0

        override fun devices() = devices
        override fun hasPermission(device: DeviceInfo) = granted

        override fun requestPermission(device: DeviceInfo, onResult: (Boolean) -> Unit): () -> Unit {
            requests++
            answer?.let { a ->
                thread {
                    Thread.sleep(20)
                    onResult(a)
                }
            }
            return { stoppedListening++ }
        }

        override fun open(device: DeviceInfo, selection: Selection.Msc): UsbLink {
            openError?.let { throw IllegalStateException(it) }
            opened++
            camera.closed = false
            return camera
        }

        override fun storageVolumes() = volumes
    }

    private fun scan(host: FakeHost, timeoutMs: Long = 5_000) =
        CameraScanner(host, FakeClock(), timeoutMs).scan()

    @Test
    fun aScanIsTheMacsDetectCamera() {
        val host = FakeHost(listOf(a6400))
        val report = scan(host)
        val map = report.toMap()
        assertEquals(map["log"].toString(), "done", map["stage"])
        val detect = map["detect"].asMap()
        assertEquals("debugger_ready", detect["state"])
        assertEquals("ILCE-6400", detect["model_name"])
        assertEquals("0032858730", detect["model_code"])
        assertEquals("2.00", detect["firmware_version"])
        assertEquals("v2_core_staged", detect["mlv2_hook_state"], )
        assertEquals(1234L, detect["im_pid"])
        assertEquals("4242.17", detect["uptime"])
        assertEquals(listOf<Any?>(), detect["staged_mods"])
        // Firmware through the updater's INIT and QUERY_VERSION only, as the Mac.
        assertEquals(listOf(0x1, 0x20), host.camera.updaterCommands)
        // The Mac's five read-only shell commands, and the three hook reads.
        assertEquals(
            listOf(
                "cat /proc/uptime", "cat /proc/1234/comm", "test -f /tmp_bt/mlv2/core.bin && echo YES",
                "for f in /tmp_bt/mods/*.mod; do [ -f \"\$f\" ] && echo \"\$f\"; done",
                "tail -n 20 /tmp_bt/mods/mod_loader.log 2>/dev/null",
            ),
            host.camera.daemon!!.execs,
        )
        assertEquals(listOf(0x15B30654L, 0x15B30A80L, 0x15B31044L), host.camera.daemon!!.memReads)
        assertFalse("nothing written", host.camera.daemon!!.execs.any { ExecTemplates.recognize(it) == ExecTemplates.Kind.WRITE })
        assertEquals(true, map["interfaceHeld"])
        assertEquals(listOf("Clé USB Sony: unmountable"), map["storageVolumes"])
        // No bundle: no plan, no install.
        assertNull(map["plan"])
        assertEquals(false, map["installReady"])
        assertFalse("serial must not leak", report.log.any { it.contains(FakeSonyCamera.SERIAL_HEX) })
    }

    @Test
    fun debuggerNotRunningIsMscVerifiedLikeTheMac() {
        val host = FakeHost(listOf(a6400), FakeSonyCamera(daemon = null))
        val detect = scan(host).toMap()["detect"].asMap()
        assertEquals("msc_verified", detect["state"])
        assertEquals("ILCE-6400", detect["model_name"])
        assertEquals("2.00", detect["firmware_version"])
        assertEquals(false, detect["debugger_active"])
    }

    @Test
    fun imElfMissingLeavesThePidOutLikeTheMac() {
        val host = FakeHost(listOf(a6400))
        host.camera.daemon!!.processes = "1 init\n1793 a6400_usb_debugd\n"
        val detect = scan(host).toMap()["detect"].asMap()
        assertEquals("debugger_ready", detect["state"])
        assertNull(detect["im_pid"])
        assertEquals("", detect["im_comm"])
        assertTrue(host.camera.daemon!!.memReads.isEmpty())
    }

    @Test
    fun aSonyDeviceThatIsNotACameraGetsNoVendorCommand() {
        val host = FakeHost(listOf(a6400), FakeSonyCamera(inquiryProduct = "Storage Media"))
        val detect = scan(host).toMap()["detect"].asMap()
        assertEquals("offline", detect["state"])
        assertTrue(detect["detail"].toString(), detect["detail"].toString().contains("No Sony camera found"))
        assertTrue(host.camera.cdbs.none { it.startsWith("7a") })
    }

    @Test
    fun noCameraAndWrongModesNeverOpenTheDevice() {
        val none = FakeHost(emptyList())
        assertEquals("no_camera", scan(none).toMap()["stage"])
        val service = FakeHost(listOf(a6400.copy(productId = 0x0336)))
        assertEquals("unsupported_mode", scan(service).toMap()["stage"])
        assertEquals(0, none.opened + service.opened + service.requests)
    }

    @Test
    fun permissionAskedThenGranted() {
        val host = FakeHost(listOf(a6400), granted = false, answer = true)
        assertEquals("done", scan(host).toMap()["stage"])
        assertEquals(1, host.requests)
        assertEquals(1, host.stoppedListening)
    }

    @Test
    fun permissionDeniedOrIgnored() {
        val denied = FakeHost(listOf(a6400), granted = false, answer = false)
        assertEquals("permission_denied", scan(denied).toMap()["stage"])
        val ignored = FakeHost(listOf(a6400), granted = false, answer = null)
        val report = scan(ignored, timeoutMs = 50)
        assertEquals("permission_denied", report.toMap()["stage"])
        assertTrue(report.log.any { it.contains("TIMED_OUT") })
        assertEquals(0, denied.opened + ignored.opened)
        assertEquals(1, ignored.stoppedListening)
    }

    @Test
    fun unplugWhileTheDialogIsOpen() {
        val host = FakeHost(listOf(a6400), granted = false, answer = null)
        val scanner = CameraScanner(host, FakeClock(), 10_000)
        thread {
            Thread.sleep(50)
            scanner.onDetached(a6400.name)
        }
        assertEquals("unplugged", scanner.scan().toMap()["stage"])
        assertEquals(0, host.opened)
    }

    @Test
    fun unplugDuringTheScanEndsItCleanly() {
        val host = FakeHost(listOf(a6400))
        lateinit var scanner: CameraScanner
        var transfers = 0
        host.camera.onTransfer = {
            if (++transfers == 40) scanner.onDetached(a6400.name)
        }
        scanner = CameraScanner(host, FakeClock(), 5_000)
        assertEquals("unplugged", scanner.scan().toMap()["stage"])
        assertTrue(host.camera.closed)
    }

    @Test
    fun openFailureIsReported() {
        val host = FakeHost(listOf(a6400), openError = "claimInterface was refused")
        val map = scan(host).toMap()
        assertEquals("open_failed", map["stage"])
        assertTrue((map["message"] as String).contains("claimInterface"))
    }

    @Test
    fun permissionGateReturnsAtOnceWhenAlreadyGranted() {
        val host = FakeHost(listOf(a6400), granted = true)
        assertEquals(PermissionOutcome.ALREADY_GRANTED, PermissionGate(host).await(a6400))
        assertEquals(0, host.requests)
    }

    @Test
    fun peekClaimsAtOnceWhenAllowedAndSendsNothing() {
        val host = FakeHost(listOf(a6400))
        val scanner = CameraScanner(host, FakeClock())
        val map = scanner.peek().toMap()
        assertEquals("not_read", map["stage"])
        assertEquals(true, map["interfaceHeld"])
        assertEquals(1, host.opened)
        assertTrue("peek sends no command", host.camera.cdbs.isEmpty())
        assertTrue(scanner.isHeld(a6400.name))
        assertEquals("done", scanner.scan().toMap()["stage"])
        assertEquals("done", scanner.scan().toMap()["stage"])
        assertEquals(1, host.opened)
        scanner.onDetached(a6400.name)
        assertTrue(host.camera.closed)
        assertFalse(scanner.isHeld(a6400.name))
    }

    @Test
    fun peekNeverAsksForPermission() {
        val host = FakeHost(listOf(a6400), granted = false)
        val map = CameraScanner(host, FakeClock()).peek().toMap()
        assertEquals("not_read", map["stage"])
        assertEquals(false, map["interfaceHeld"])
        assertEquals(0, host.requests + host.opened)
        assertEquals("no_camera", CameraScanner(FakeHost(emptyList()), FakeClock()).peek().toMap()["stage"])
    }

    @Test
    fun aBrokenExchangeReleasesTheClaimAndTheNextScanStartsClean() {
        val host = FakeHost(listOf(a6400))
        val scanner = CameraScanner(host, FakeClock())
        host.camera.phaseError = true
        assertEquals("transport_error", scanner.scan().toMap()["stage"])
        assertTrue(host.camera.closed)
        assertFalse(scanner.isHeld(a6400.name))
        host.camera.phaseError = false
        assertEquals("done", scanner.scan().toMap()["stage"])
        assertEquals(2, host.opened)
    }

    @Test
    fun releaseAndCameraGoneDropTheClaim() {
        val host = FakeHost(listOf(a6400))
        val scanner = CameraScanner(host, FakeClock())
        scanner.peek()
        scanner.release()
        assertTrue(host.camera.closed)
        scanner.peek()
        assertFalse(host.camera.closed)
        host.devices = emptyList()
        assertEquals("no_camera", scanner.peek().toMap()["stage"])
        assertTrue(host.camera.closed)
    }

    @Test
    fun installNeedsAScanFirstAndWritesNothingOtherwise() {
        val host = FakeHost(listOf(a6400))
        val result = CameraScanner(host, FakeClock()).install(confirmed = true, selection = CameraScanner.TOUCH_MOD_SELECTION)
        assertEquals(false, result["success"])
        assertEquals("Detect the camera first.", result["message"])
        assertEquals("not_read", result["code"])
        assertTrue(host.camera.cdbs.isEmpty())
    }

    /** Only a known camera PID is claimed early; a Sony device that is not a camera goes back to Android. */
    @Test
    fun anotherSonyStorageDeviceIsNotKeptFromAndroid() {
        val stick = a6400.copy(productId = 0x0C10)
        val host = FakeHost(listOf(stick), FakeSonyCamera(inquiryProduct = "Storage Media"))
        val scanner = CameraScanner(host, FakeClock())
        scanner.peek()
        assertEquals("not claimed by a passive check", 0, host.opened)
        assertFalse(scanner.isHeld(stick.name))
        // G: Detect camera keeps to the same PIDs: the device is not even opened.
        val scan = scanner.scan().toMap()
        assertEquals("unknown_device", scan["stage"])
        assertEquals("not opened by Detect camera", 0, host.opened)
        assertFalse(scanner.isHeld(stick.name))
        assertTrue(host.camera.cdbs.isEmpty())
    }

    /** H: the app closes for good while an install runs: the claim goes when the work ends. */
    @Test
    fun theClaimIsReleasedWhenTheLastWorkEndsAfterTheAppClosed() {
        val keeper = ClaimKeeper()
        keeper.workStarted()
        assertFalse("not while the install runs", keeper.activityClosed())
        assertTrue("released when it ends", keeper.workEnded())
        // Recreated (rotation): nothing to release.
        val recreated = ClaimKeeper()
        recreated.workStarted()
        recreated.activityRecreated()
        assertFalse(recreated.workEnded())
        // Closed with nothing running: released at once.
        assertTrue(ClaimKeeper().activityClosed())
        // A new activity after the close keeps the claim.
        val reopened = ClaimKeeper()
        reopened.workStarted()
        reopened.activityClosed()
        reopened.activityAttached()
        assertFalse(reopened.workEnded())
    }
}

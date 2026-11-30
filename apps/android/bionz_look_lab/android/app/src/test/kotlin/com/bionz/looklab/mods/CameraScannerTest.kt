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
    fun fullReadOnlyScanOfAnA6400() {
        val host = FakeHost(listOf(a6400))
        val report = scan(host)
        val map = report.toMap()

        assertEquals("done", map["stage"])
        assertEquals("ILCE-6400", map["model"])
        assertEquals("0032858730", map["productCode"])
        assertEquals("Sony DSC 1.00", map["inquiry"])
        assertNull(map["firmware"])
        assertEquals(true, map["debuggerReachable"])
        assertEquals("A6400_USB_DEBUG_V1, protocol 1", map["debuggerVersion"])
        assertEquals(1793, map["debuggerPid"])
        assertEquals(emptyList<String>(), map["debuggerProblems"])
        assertTrue((map["usbStateNote"] as String).startsWith("Not available"))
        assertEquals(1234, map["imElfPid"])
        assertEquals("4242.17", map["uptimeSeconds"])
        assertEquals("-0x61000", map["viewBias"])
        assertEquals("+0x27b8000", map["testcmdBias"])
        assertEquals(true, map["tmpBtIsRam"])
        assertEquals(true, map["modLoaderStaged"])
        assertEquals(false, map["pocModStaged"])
        assertNull(map["hookState"])
        assertEquals((11..30).joinToString("\n") { "line $it" }, map["modLoaderLogTail"])
        assertEquals(0x0CA8, map["usbProductId"])
        assertTrue((map["usbDevices"] as List<*>).single().toString().contains("class 08/06/50"))

        // Only read-only debugger ops reached the camera, and only allowlisted files.
        val daemon = host.camera.daemon!!
        assertTrue(daemon.ops.toSet().toString(), setOf(1, 2, 6).containsAll(daemon.ops.toSet()))
        assertTrue(daemon.paths.all { ReadablePaths.isAllowed(it) })
        assertEquals(
            setOf(
                "scsi_test_unit_ready", "scsi_inquiry", "sony_model_info_request", "sony_model_info_reply",
                "debugger_request", "debugger_reply",
            ),
            report.commandsSent.keys,
        )
        // The claim is kept while the camera stays plugged in.
        assertFalse(host.camera.closed)
        assertEquals(true, map["interfaceHeld"])
        assertEquals(listOf("Clé USB Sony: unmountable"), map["storageVolumes"])
        assertEquals(1, host.opened)
        assertFalse("serial must not leak", report.log.any { it.contains(FakeSonyCamera.SERIAL_HEX) })
    }

    @Test
    fun stagedPocModIsHashed() {
        val host = FakeHost(listOf(a6400))
        host.camera.daemon!!.files["/tmp_bt/mods/MenuTouchFull.mod"] = ByteArray(3016)
        val map = scan(host).toMap()
        assertEquals(true, map["pocModStaged"])
        assertEquals(false, map["pocModMatchesRelease"])
    }

    @Test
    fun missingLoaderAndPlainTmpBtAreReported() {
        val host = FakeHost(listOf(a6400))
        val daemon = host.camera.daemon!!
        daemon.files.remove("/tmp_bt/mlv2/core.bin")
        daemon.files.remove("/tmp_bt/mods/mod_loader.log")
        daemon.files["/proc/mounts"] = "rootfs / rootfs rw 0 0\n/dev/nflasha7 / ext2 ro 0 0\n".toByteArray()
        val map = scan(host).toMap()
        assertEquals(false, map["modLoaderStaged"])
        assertNull(map["modLoaderLogTail"])
        assertEquals(false, map["tmpBtIsRam"])
        assertNull(map["tmpBtMount"])
    }

    @Test
    fun debuggerNotRunning() {
        val host = FakeHost(listOf(a6400), FakeSonyCamera(daemon = null))
        val map = scan(host).toMap()
        assertEquals("done", map["stage"])
        assertEquals("ILCE-6400", map["model"])
        assertEquals(false, map["debuggerReachable"])
        assertTrue((map["debuggerError"] as String).contains("not running"))
        assertNull(map["imElfPid"])
        assertFalse(host.camera.closed)
    }

    @Test
    fun imElfMissingIsReported() {
        val host = FakeHost(listOf(a6400))
        host.camera.daemon!!.processes = "1 init\n1793 a6400_usb_debugd\n"
        val map = scan(host).toMap()
        assertNull(map["imElfPid"])
        assertEquals("im.elf is not running.", map["imElfNote"])
        assertNull(map["viewBias"])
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
            if (++transfers == 12) scanner.onDetached(a6400.name)
        }
        scanner = CameraScanner(host, FakeClock(), 5_000)
        val map = scanner.scan().toMap()
        assertEquals("unplugged", map["stage"])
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
    fun aSonyStorageDeviceThatIsNotACameraGetsNoVendorCommand() {
        val host = FakeHost(listOf(a6400), FakeSonyCamera(inquiryProduct = "Storage Media"))
        assertEquals("not_a_camera", scan(host).toMap()["stage"])
        assertEquals(listOf("000000000000", "120000002400"), host.camera.cdbs)
    }

    @Test
    fun permissionGateReturnsAtOnceWhenAlreadyGranted() {
        val host = FakeHost(listOf(a6400), granted = true)
        assertEquals(PermissionOutcome.ALREADY_GRANTED, PermissionGate(host).await(a6400))
        assertEquals(0, host.requests)
    }

    @Test
    fun aBrokenModelReplyFallsBackToAModelLikeUsbProductName() {
        val named = a6400.copy(productName = "ILCE-6400")
        val host = FakeHost(listOf(named))
        host.camera.modelReplyOverride = ByteArray(8192) // size 0: unreadable
        val report = CameraScanner(host, FakeClock()).scan()
        val map = report.toMap()
        assertEquals("done", map["stage"])
        assertEquals("ILCE-6400", map["model"])
        assertEquals("usb_product_name", map["modelSource"])
        assertTrue(map["modelError"].toString(), map["modelError"].toString().startsWith("ModelInfoException"))
        assertTrue(report.log.any { it.contains("Model info failed") })
        assertEquals(true, map["debuggerReachable"])

        val dsc = FakeHost(listOf(a6400.copy(productName = "DSC")))
        dsc.camera.modelReplyOverride = ByteArray(8192)
        val noModel = CameraScanner(dsc, FakeClock()).scan()
        assertNull(noModel.toMap()["model"])
        assertTrue(noModel.log.any { it.contains("USB product string is \"DSC\"") })
    }

    @Test
    fun aRunningLoaderIsSeenInItsLogEvenWithoutCoreBin() {
        val host = FakeHost(listOf(a6400))
        val files = host.camera.daemon!!.files
        files.remove("/tmp_bt/mlv2/core.bin")
        files["/tmp_bt/mods/mod_loader.log"] =
            "core_init 00000002\ncore_load edb08afb\nmod_on 07e1d001\n".toByteArray()
        files["/tmp_bt/mods/MenuTouchFull.mod"] = ByteArray(3016)
        val map = scan(host).toMap()
        assertEquals(false, map["modLoaderStaged"])
        assertEquals(true, map["loaderLogSeen"])
        assertEquals(true, map["loaderSeenInLog"])
        assertEquals(1, map["modsSwitchedOn"])
        assertEquals(listOf("MenuTouchFull.mod"), map["stagedModFiles"])
        assertEquals(true, map["pocModStaged"])
        // Every name read is on the allowlist.
        assertTrue(host.camera.daemon!!.paths.all { ReadablePaths.isAllowed(it) })
    }

    @Test
    fun noTraceOfTheLoaderStaysUnknownNotAbsent() {
        val host = FakeHost(listOf(a6400))
        val files = host.camera.daemon!!.files
        files.remove("/tmp_bt/mlv2/core.bin")
        files.remove("/tmp_bt/mods/mod_loader.log")
        val map = scan(host).toMap()
        assertEquals(false, map["loaderLogSeen"])
        assertNull(map["loaderSeenInLog"])
        assertEquals(emptyList<String>(), map["stagedModFiles"])
    }

    @Test
    fun modelSourceIsSonyModelInfoWhenItWorks() {
        assertEquals("sony_model_info", scan(FakeHost(listOf(a6400))).toMap()["modelSource"])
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

        // The scan reuses the claim, and so does the next one.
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
}

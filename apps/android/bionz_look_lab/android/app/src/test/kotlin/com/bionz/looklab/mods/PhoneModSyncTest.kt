package com.bionz.looklab.mods

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * The phone's bundle for the Mac's plan and install: catalog and custom mods
 * in build_catalog()'s shape, their files read again at install time, then
 * several mods in one session on a fake camera through CameraScanner.
 */
class PhoneModSyncTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val a6400 = DeviceInfo(
        "/dev/bus/usb/002/004", 0x054C, 0x0CA8,
        listOf(InterfaceInfo(0, 0, 0x08, 0x06, 0x50, listOf(EndpointInfo(0x81, 2, 512), EndpointInfo(0x02, 2, 512)))),
    )

    // Valid SMOD files from the Mac-made vectors stand in for the catalog files.
    private val touch = ModVectors.bytes(ModVectors.case("smod_vectors.json", "good_v2"))
    private val gate = ModVectors.bytes(ModVectors.case("smod_vectors.json", "good_v2_auto_on_action"))
    private val v1 = ModVectors.bytes(ModVectors.case("smod_vectors.json", "good_v1"))
    private val sensor = ModVectors.bytes(ModVectors.case("smod_vectors.json", "good_v2_reloc_submenu"))

    private fun pin(name: String, b: ByteArray) =
        """"files":[{"build":"8.2.5.7","available":true,"asset":"ilce_6400-8.2.5.7/$name","size":${b.size},"sha256":"${VerifiedArtifacts.sha256(b)}"}]"""
    private fun none(reason: String) = """"files":[{"build":"8.2.5.7","available":false,"reason":"$reason"}]"""
    private val manifest = """{"asset_dir":"mods","targets":[{"target_id":"ilce_6400","model":"ILCE-6400",
        "firmware_version":"2.00","builds":["8.2.5.7"],"loader_release":"test","mods":[
        {"id":"menu_touch_full","filename":"MenuTouchFull.mod","title":"Menu Touch Full (MTF2)",${pin("MenuTouchFull.mod", touch)}},
        {"id":"arrivederci","filename":"Arrivederci.mod","title":"Arrivederci","computer_only":true,"reason":"Computer only for now.","files":[]},
        {"id":"open_gate_32","filename":"OpenGate32.mod","title":"Open Gate 3:2","exclusive_group":"open_gate","requires_ack":true,
         "warning":"Emulator only.",${pin("OpenGate32.mod", gate)}},
        {"id":"open_gate_sensor","filename":"OpenGateSensor.mod","title":"Open Gate Sensor","exclusive_group":"open_gate",
         "requires_ack":true,"warning":"Emulator only.",${pin("OpenGateSensor.mod", sensor)}},
        {"id":"rear_lcd_60fps","filename":"RearLcd60fps.mod","title":"Rear LCD 60fps",${none("Not published for 8.2.5.7.")}}]}]}"""
    private val modFiles = mutableMapOf(
        "ilce_6400-8.2.5.7/MenuTouchFull.mod" to touch,
        "ilce_6400-8.2.5.7/OpenGate32.mod" to gate,
        "ilce_6400-8.2.5.7/OpenGateSensor.mod" to sensor,
    )
    private val catalog by lazy { PhoneModLibrary.parse(manifest).targets.single().catalog() }

    /** The synthetic Mod Loader build of the parity fixtures, pinned like a release. */
    private val buildFiles = ParityFixtures.build()
    private fun a(name: String, b: ByteArray) = Artifact(name, b.size, VerifiedArtifacts.sha256(b))
    private val release = Release(
        "test", a("core.bin", buildFiles.core), a("mlv2.req", buildFiles.request), a("mlv2_guard_arm", buildFiles.guard),
        a("MenuTouchFull.mod", touch), a("build.json", buildFiles.buildJson),
    )
    private val loaderFiles = mapOf(
        "core.bin" to buildFiles.core, "mlv2.req" to buildFiles.request, "mlv2_guard_arm" to buildFiles.guard, "build.json" to buildFiles.buildJson,
    )

    private val storeDir by lazy { tmp.newFolder() }
    private val store by lazy { CustomModStore(storeDir) }
    private val receipts by lazy { tmp.newFolder("receipts") }
    private val bundle by lazy {
        PhoneModSync(catalog, store, { modFiles[it] }, Mlv2Release({ loaderFiles[it] }, release), receipts)
    }

    private class Host(val camera: FakeSonyCamera, val device: DeviceInfo) : UsbHost {
        var devices = listOf(device)
        var volumes = emptyList<String>()
        var opened = 0
        override fun devices() = devices
        override fun storageVolumes() = volumes
        override fun hasPermission(device: DeviceInfo) = true
        override fun requestPermission(device: DeviceInfo, onResult: (Boolean) -> Unit): () -> Unit = {}
        override fun open(device: DeviceInfo, selection: Selection.Msc): UsbLink {
            opened++
            return camera.also { it.closed = false }
        }
    }

    @Suppress("UNCHECKED_CAST")
    private fun names(plan: Map<String, Any?>, key: String) = (plan[key] as List<Map<String, Any?>>).map { it["filename"] as String }

    private fun fakeCamera() = FakeSonyCamera().also { it.daemon!!.files.remove(ExecTemplates.CORE) }

    @Test
    fun theCatalogIsBuildCatalogsShapeWithTheCustomModsLast() {
        store.import("WiFiSyncTest.mod", v1)
        val runtime = bundle.catalog()["runtime_mods"].asList().map { it.asMap() }
        assertEquals(
            listOf("menu_touch_full", "arrivederci", "open_gate_32", "open_gate_sensor", "rear_lcd_60fps", "custom:WiFiSyncTest.mod"),
            runtime.map { it["id"] },
        )
        assertEquals(listOf(true, false, true, true, false, true), runtime.map { it["available"] })
        assertEquals("Computer only for now.", runtime[1]["unavailable_reason"])
        assertEquals(VerifiedArtifacts.sha256(v1), runtime[5]["smod"].asMap()["sha256"])
        assertEquals(true, bundle.mlv2Status()["available"])
    }

    @Test
    fun modFilesAreReadAgainAtInstallTime() {
        val catalog = bundle.catalog()["runtime_mods"].asList().map { it.asMap() }
        assertArrayEquals(touch, bundle.modBytes(catalog[0]))
        modFiles["ilce_6400-8.2.5.7/MenuTouchFull.mod"] = touch.copyOf().also { it[70] = (it[70] + 1).toByte() }
        try {
            bundle.modBytes(catalog[0])
            fail("a changed catalog file was used")
        } catch (e: MacFailure) {
            assertTrue(e.message, e.message!!.contains("SHA-256 differs"))
        }
        store.import("WiFiSyncTest.mod", v1)
        val custom = mapOf("id" to "custom:WiFiSyncTest.mod", "filename" to "WiFiSyncTest.mod")
        assertArrayEquals(v1, bundle.modBytes(custom))
        java.io.File(storeDir, "WiFiSyncTest.mod").writeBytes(v1.copyOf(40))
        try {
            bundle.modBytes(custom)
            fail("a custom file that no longer parses was used")
        } catch (e: MacFailure) {
            assertTrue(e.message!!.contains("Import it again"))
        }
    }

    @Test
    fun severalCatalogAndCustomModsInOneSession() {
        store.import("WiFiSyncTest.mod", v1)
        val camera = fakeCamera()
        camera.daemon!!.files["/tmp_bt/mods/OpenGateSensor.mod"] = sensor
        val scanner = CameraScanner(Host(camera, a6400), FakeClock(), bundle = bundle)
        assertEquals(true, scanner.scan().toMap()["installReady"])
        val selection = PhoneModSync.selectionOf(listOf("menu_touch_full", "open_gate_32", "custom:WiFiSyncTest.mod"))
        val plan = scanner.plan(selection)
        assertEquals(listOf("MenuTouchFull.mod", "OpenGate32.mod", "WiFiSyncTest.mod"), names(plan, "mods_to_add"))
        // A catalog mod the phone can install, in the camera's memory and not switched on, is removed, as on the Mac.
        assertEquals(listOf("OpenGateSensor.mod"), names(plan, "mods_to_remove"))
        assertEquals(true, plan["requires_confirmation"])

        val result = scanner.install(confirmed = true, selection = selection)
        assertEquals(result["message"].toString(), true, result["success"])
        val files = camera.daemon!!.files
        assertArrayEquals(touch, files["/tmp_bt/mods/MenuTouchFull.mod"])
        assertArrayEquals(gate, files["/tmp_bt/mods/OpenGate32.mod"])
        assertArrayEquals(v1, files["/tmp_bt/mods/WiFiSyncTest.mod"])
        assertNull(files["/tmp_bt/mods/OpenGateSensor.mod"])
        val sync = result["receipt"].asMap()["mlv2_sync"].asMap()
        assertEquals(listOf("MenuTouchFull.mod", "OpenGate32.mod", "WiFiSyncTest.mod"), sync["mods_pushed"].asList().map { it.asMap()["filename"] })
        assertEquals(listOf("OpenGateSensor.mod"), sync["mods_removed"])
        assertTrue(java.io.File(result["receipt_path"] as String).isFile)
    }

    @Test
    fun riskyModsNeedTheOwnersAcknowledgement() {
        val camera = fakeCamera()
        val scanner = CameraScanner(Host(camera, a6400), FakeClock(), bundle = bundle)
        scanner.scan()
        val selection = PhoneModSync.selectionOf(listOf("open_gate_32"))
        scanner.plan(selection)
        val result = scanner.install(confirmed = false, selection = selection)
        assertEquals("Explicit user confirmation is required before permanent writes or risky mods.", result["message"])
        assertTrue("nothing written", camera.daemon!!.execs.none { it.startsWith("echo -ne") || it.startsWith("mkdir") })
    }

    @Test
    fun theInstallRunsOnlyThePlanThatWasShown() {
        val camera = fakeCamera()
        val scanner = CameraScanner(Host(camera, a6400), FakeClock(), bundle = bundle)
        scanner.scan()
        scanner.plan(PhoneModSync.selectionOf(listOf("menu_touch_full")))
        val sent = camera.cdbs.size
        val other = scanner.install(confirmed = true, selection = PhoneModSync.selectionOf(listOf("open_gate_32")))
        assertEquals("The install plan for these mods was not shown: nothing was written.", other["message"])
        assertEquals("no USB command", sent, camera.cdbs.size)
    }

    @Test
    fun withoutTheDebuggerThePhoneSendsTheOwnerToTheComputer() {
        val camera = FakeSonyCamera(daemon = null)
        val scanner = CameraScanner(Host(camera, a6400), FakeClock(), bundle = bundle)
        val scan = scanner.scan().toMap()
        assertEquals(false, scan["installReady"])
        assertEquals(listOf(CameraScanner.NEEDS_COMPUTER), scan["installBlockers"])
        val plan = scanner.plan(PhoneModSync.selectionOf(listOf("menu_touch_full")))
        assertEquals(true, plan["needs_debugger_bootstrap"])
        assertEquals(listOf(CameraScanner.NEEDS_COMPUTER), plan["phone_blockers"])
    }

    @Test
    fun withoutModLoaderFilesNothingCanBeInstalled() {
        val noLoader = PhoneModSync(catalog, store, { modFiles[it] }, Mlv2Release({ null }, release), receipts)
        assertEquals(false, noLoader.mlv2Status()["available"])
        val scanner = CameraScanner(Host(fakeCamera(), a6400), FakeClock(), bundle = noLoader)
        val blockers = scanner.scan().toMap()["installBlockers"].asList()
        assertTrue(blockers.toString(), blockers.single().toString().startsWith("Mod Loader v2 release files: core.bin: not in this build"))
    }

    /** One touch-mod install on [camera], after a scan and the plan shown. */
    private fun installTouch(camera: FakeSonyCamera): Map<String, Any?> {
        val scanner = CameraScanner(Host(camera, a6400), FakeClock(), bundle = bundle)
        scanner.scan()
        val selection = PhoneModSync.selectionOf(listOf("menu_touch_full"))
        scanner.plan(selection)
        return scanner.install(confirmed = true, selection = selection)
    }

    private fun filesCopied(camera: FakeSonyCamera) = camera.daemon!!.execs.count { it.startsWith("echo -ne") }

    private val notRam = "rootfs / rootfs rw 0 0\n/dev/nflasha9 /tmp_bt ext2 rw,relatime 0 0\n".toByteArray()

    private fun writesSent(camera: FakeSonyCamera) =
        camera.daemon!!.execs.filter { ExecTemplates.recognize(it) == ExecTemplates.Kind.WRITE }

    @Test
    fun aTmpBtMountedButNotTmpfsGetsNoWriteAtAll() {
        val camera = fakeCamera()
        camera.daemon!!.files["/proc/mounts"] = notRam
        val result = installTouch(camera)
        assertEquals(false, result["success"])
        assertTrue(result["message"].toString(), result["message"].toString().contains("not a RAM disk"))
        assertEquals("not_ram", result["code"])
        // Not even the Mac's mkdir: it would create two folders on that storage.
        assertEquals(emptyList<String>(), writesSent(camera))
        assertEquals(false, result["wrote"])
        assertEquals("[mlv2_sync] Syncing Mod Loader v2 and toggled runtime mods (RAM-only)...", result["step"])
    }

    /** /tmp_bt is not mounted and "/" is writable: the mkdir would create the folders on flash. */
    @Test
    fun aTmpBtFolderOnAWritableRootGetsNoWriteAtAll() {
        val camera = fakeCamera()
        camera.daemon!!.files["/proc/mounts"] = "rootfs / rootfs rw 0 0\n/dev/nflasha7 / ext2 rw,relatime 0 0\n".toByteArray()
        val result = installTouch(camera)
        assertEquals(false, result["success"])
        assertTrue(result["message"].toString(), result["message"].toString().contains("not a RAM disk"))
        assertEquals(emptyList<String>(), writesSent(camera))
        assertEquals(false, result["wrote"])
    }

    /** /tmp_bt is not mounted and "/" is read-only (the camera as it is): the mkdir fails, the Mac's tmpfs mount follows. */
    @Test
    fun aTmpBtFolderOnAReadOnlyRootTakesTheMacsMountFallback() {
        val camera = fakeCamera()
        camera.daemon!!.files["/proc/mounts"] = "rootfs / rootfs rw 0 0\n/dev/nflasha7 / ext2 ro,relatime,errors=continue 0 0\n".toByteArray()
        camera.daemon!!.tmpBtWritable = false
        camera.daemon!!.mountWorks = true
        val result = installTouch(camera)
        assertEquals(result["message"].toString(), true, result["success"])
        assertEquals(listOf(ExecCommand.MakeStage.text, ExecCommand.MountStage.text), writesSent(camera).take(2))
    }

    @Test
    fun theCamerasOwnMountLinesAreRead() {
        // research/reports/a6400_hw_dump.txt: the ILCE-6400's /proc/mounts.
        val camera = "rootfs / rootfs rw 0 0\nproc /proc proc rw,relatime 0 0\n/dev/nflasha7 / ext2 ro,relatime,errors=continue 0 0\n" +
            "/dev/nflasha10 /tmp vfat rw,sync,dirsync,noatime 0 0\n/dev/nflasha2 /setting vfat rw,sync,dirsync,noatime 0 0\n"
        val tmpBt = "none /tmp_bt tmpfs rw,sync,dirsync,noatime,size=1024k 0 0\n"
        assertTrue(PhoneChecks.stageStaysInRam(camera + tmpBt))
        assertTrue(PhoneChecks.tmpBtIsRam(camera + tmpBt))
        assertTrue("Bluetooth off: the mkdir fails on the read-only root", PhoneChecks.stageStaysInRam(camera))
        assertTrue(!PhoneChecks.tmpBtIsRam(camera))
        assertTrue(!PhoneChecks.stageStaysInRam(camera.replace("ext2 ro,", "ext2 rw,")))
        assertTrue(!PhoneChecks.stageStaysInRam(camera + "/dev/nflasha10 /tmp_bt vfat rw 0 0\n"))
        assertTrue("a later mount over the tmpfs wins", !PhoneChecks.tmpBtIsRam(camera + tmpBt + "/dev/nflasha10 /tmp_bt vfat rw 0 0\n"))
        assertTrue("a flash folder inside it", !PhoneChecks.tmpBtIsRam(camera + tmpBt + "/dev/nflasha10 /tmp_bt/mods vfat rw 0 0\n"))
        assertTrue(!PhoneChecks.stageStaysInRam(camera + tmpBt + "/dev/nflasha10 /tmp_bt/mods vfat rw 0 0\n"))
        assertTrue(!PhoneChecks.stageStaysInRam(""))
    }

    @Test
    fun whenTheMountFallbackFailsNothingIsCopied() {
        val camera = fakeCamera()
        camera.daemon!!.tmpBtWritable = false
        camera.daemon!!.mountWorks = false
        camera.daemon!!.files["/proc/mounts"] = noTmpBt
        val result = installTouch(camera)
        assertEquals("/tmp_bt is not writable on camera (enable Bluetooth / disable Airplane Mode and retry).", result["message"])
        assertEquals(0, filesCopied(camera))
        assertTrue(camera.daemon!!.execs.contains(ExecCommand.MountStage.text))
    }

    /** The fallback says OK but /proc/mounts shows no tmpfs on /tmp_bt: the check after it stops before the first file. */
    @Test
    fun aMountFallbackThatIsStillNotTmpfsGetsNoFile() {
        val camera = fakeCamera()
        camera.daemon!!.tmpBtWritable = false
        camera.daemon!!.mountWorks = true
        camera.daemon!!.mountShowsInProcMounts = false
        camera.daemon!!.files["/proc/mounts"] = "rootfs / rootfs rw 0 0\n/dev/nflasha7 / ext2 ro,relatime 0 0\n".toByteArray()
        val result = installTouch(camera)
        assertTrue(result["message"].toString(), result["message"].toString().contains("not a RAM disk"))
        assertEquals(0, filesCopied(camera))
        assertTrue(camera.daemon!!.execs.contains(ExecCommand.MountStage.text))
        assertEquals(true, result["wrote"])
    }

    /** The rule is checked when the file goes, not only before the install starts. */
    @Test
    fun aModSwitchedOnDuringTheInstallIsNotRemoved() {
        val camera = fakeCamera()
        val daemon = camera.daemon!!
        daemon.files["/tmp_bt/mods/OpenGateSensor.mod"] = sensor
        daemon.files[PhoneChecks.LOADER_LOG] = "core_init 00000002\nmod_on 07e1d001\nmod_off 07e1d001\n".toByteArray()
        // While the guard is being copied, the owner switches the mod back on in MENU > Mods.
        daemon.onExec = { command ->
            if (command == ExecCommand.ChmodGuard.text) {
                daemon.files[PhoneChecks.LOADER_LOG] = daemon.files.getValue(PhoneChecks.LOADER_LOG) + "mod_on 07e1d001\n".toByteArray()
            }
        }
        val scanner = CameraScanner(Host(camera, a6400), FakeClock(), bundle = bundle)
        scanner.scan()
        val selection = PhoneModSync.selectionOf(listOf("menu_touch_full"))
        assertEquals(listOf("OpenGateSensor.mod"), names(scanner.plan(selection), "mods_to_remove"))
        val result = scanner.install(confirmed = true, selection = selection)
        assertEquals(false, result["success"])
        assertTrue(result["message"].toString(), result["message"].toString().contains("was not removed"))
        assertTrue("the file is still there", "/tmp_bt/mods/OpenGateSensor.mod" in daemon.files)
        assertTrue("no rm of a mod", daemon.execs.none { it.startsWith("rm -f /tmp_bt/mods/") })
        assertEquals(true, result["wrote"])
        assertNull(result["receipt_path"])
    }

    /** A guard upload that fails must not leave ~680 KiB in the camera's 1 MiB /tmp_bt. */
    @Test
    fun aFailedGuardUploadLeavesNoGuardBehind() {
        val camera = fakeCamera()
        camera.daemon!!.corruptUploadTo = ExecTemplates.GUARD
        val result = installTouch(camera)
        assertEquals(false, result["success"])
        assertTrue(result["message"].toString(), result["message"].toString().contains("Upload read-back mismatch"))
        assertTrue("the guard is removed", ExecTemplates.GUARD !in camera.daemon!!.files)
        assertEquals(ExecCommand.RemoveGuard.text, camera.daemon!!.execs.last())
    }

    @Test
    fun aMountFallbackOnTmpfsGoesOn() {
        val camera = fakeCamera()
        camera.daemon!!.tmpBtWritable = false
        camera.daemon!!.mountWorks = true
        camera.daemon!!.files["/proc/mounts"] = noTmpBt
        val result = installTouch(camera)
        assertEquals(result["message"].toString(), true, result["success"])
    }

    private val noTmpBt = "rootfs / rootfs rw 0 0\n/dev/nflasha7 / ext2 ro,relatime 0 0\n".toByteArray()

    // ---- Open findings of the review of 8d9cbdc4, A to I (USB_MODS_PARITY.md section 8). ----

    private fun scanAndPlan(camera: FakeSonyCamera, ids: List<String>, host: Host = Host(camera, a6400)): Triple<CameraScanner, Map<String, Any?>, Map<String, Any?>> {
        val scanner = CameraScanner(host, FakeClock(), bundle = bundle)
        val scan = scanner.scan().toMap()
        return Triple(scanner, scan, scanner.plan(PhoneModSync.selectionOf(ids)))
    }

    private fun writes(camera: FakeSonyCamera) =
        camera.daemon!!.execs.count { ExecTemplates.recognize(it) == ExecTemplates.Kind.WRITE }

    /** A: a model and firmware read positively, or nothing is written. */
    @Test
    fun anIdentityThatWasNotReadWritesNothing() {
        val camera = fakeCamera()
        camera.busyModelRequests = 100_000
        val (scanner, scan, plan) = scanAndPlan(camera, listOf("menu_touch_full"))
        assertEquals(false, scan["installReady"])
        assertTrue(scan["installBlockers"].toString(), scan["installBlockers"].toString().contains("Could not confirm the camera model and firmware"))
        assertTrue(plan["phone_blockers"].toString().contains("Could not confirm the camera model and firmware"))
        // The codes beside the texts: the app picks its plain words by them.
        assertTrue(scan["installBlockerCodes"].toString(), (scan["installBlockerCodes"] as List<*>).contains("identity"))
        assertTrue(plan["phone_blocker_codes"].toString(), (plan["phone_blocker_codes"] as List<*>).contains("identity"))
        val result = scanner.install(confirmed = true, selection = PhoneModSync.selectionOf(listOf("menu_touch_full")))
        assertEquals(false, result["success"])
        assertEquals("identity", result["code"])
        assertEquals(0, writes(camera))
    }

    @Test
    fun anotherFirmwareWritesNothing() {
        val camera = fakeCamera()
        camera.firmware = 0x0201
        val (scanner, scan, _) = scanAndPlan(camera, listOf("menu_touch_full"))
        assertEquals(false, scan["installReady"])
        assertTrue(scan["installBlockers"].toString(), scan["installBlockers"].toString().contains("firmware 2.01"))
        val result = scanner.install(confirmed = true, selection = PhoneModSync.selectionOf(listOf("menu_touch_full")))
        assertEquals(false, result["success"])
        assertEquals(0, writes(camera))
    }

    /** C: a card Android has mounted from the camera: no claim, no command. */
    @Test
    fun aCardAndroidHasMountedBlocksDetect() {
        val camera = fakeCamera()
        val host = Host(camera, a6400).apply { volumes = listOf("Sony USB drive: mounted") }
        val scan = CameraScanner(host, FakeClock(), bundle = bundle).scan().toMap()
        assertEquals("card_mounted", scan["stage"])
        assertEquals("not claimed", 0, host.opened)
        assertTrue(camera.cdbs.isEmpty())
    }

    @Test
    fun aCardMountedAfterTheScanBlocksInstall() {
        val camera = fakeCamera()
        val host = Host(camera, a6400)
        val (scanner, _, _) = scanAndPlan(camera, listOf("menu_touch_full"), host)
        host.volumes = listOf("Clé USB Sony: mounted")
        val sent = camera.cdbs.size
        val result = scanner.install(confirmed = true, selection = PhoneModSync.selectionOf(listOf("menu_touch_full")))
        assertTrue(result["message"].toString(), result["message"].toString().contains("Android has the camera's card mounted"))
        assertEquals("card_mounted", result["code"])
        assertEquals(sent, camera.cdbs.size)
    }

    /** D: more than /tmp_bt can take: restart the camera first. */
    @Test
    fun moreThanTmpBtCanTakeIsRefused() {
        val camera = fakeCamera()
        camera.daemon!!.files["/tmp_bt/mods/BigFromTheMac.mod"] = ByteArray(950_000)
        val (scanner, _, plan) = scanAndPlan(camera, listOf("menu_touch_full"))
        assertTrue(plan["phone_blockers"].toString(), plan["phone_blockers"].toString().contains("restart the camera first"))
        val result = scanner.install(confirmed = true, selection = PhoneModSync.selectionOf(listOf("menu_touch_full")))
        assertTrue(result["message"].toString().contains("restart the camera first"))
        assertEquals("no_room", result["code"])
        assertTrue(plan["phone_blocker_codes"].toString(), (plan["phone_blocker_codes"] as List<*>).contains("no_room"))
        assertEquals(0, writes(camera))
    }

    /** E: a mod staged from the computer that the phone cannot install is kept. */
    @Test
    fun aModTheComputerStagedIsKept() {
        val camera = fakeCamera()
        camera.daemon!!.files["/tmp_bt/mods/Arrivederci.mod"] = ByteArray(64) { 3 }
        camera.daemon!!.files["/tmp_bt/mods/RearLcd60fps.mod"] = ByteArray(64) { 4 }
        val (scanner, _, plan) = scanAndPlan(camera, listOf("menu_touch_full"))
        assertEquals(emptyList<String>(), names(plan, "mods_to_remove"))
        assertEquals(listOf("Arrivederci.mod", "RearLcd60fps.mod"), plan["phone_kept"])
        val result = scanner.install(confirmed = true, selection = PhoneModSync.selectionOf(listOf("menu_touch_full")))
        assertEquals(result["message"].toString(), true, result["success"])
        assertTrue(camera.daemon!!.files.containsKey("/tmp_bt/mods/Arrivederci.mod"))
        assertTrue(camera.daemon!!.files.containsKey("/tmp_bt/mods/RearLcd60fps.mod"))
    }

    /** F: /tmp_bt is a tmpfs already and cannot take the folders: no tmpfs is mounted over it. */
    @Test
    fun aTmpfsThatIsThereIsNotMountedOver() {
        val camera = fakeCamera()
        camera.daemon!!.tmpBtWritable = false
        camera.daemon!!.mountWorks = true
        val result = installTouch(camera)
        assertEquals(false, result["success"])
        assertTrue(result["message"].toString(), result["message"].toString().contains("Restart the camera"))
        assertTrue("no mount over the RAM disk", ExecCommand.MountStage.text !in camera.daemon!!.execs)
        assertEquals(0, filesCopied(camera))
    }

    /** H: an unplug while the receiver is gone still reads as an unplug. */
    @Test
    fun anUnplugDuringTheInstallSaysSo() {
        val camera = fakeCamera()
        val host = Host(camera, a6400)
        camera.daemon!!.onExec = { text ->
            if (text.startsWith("echo -ne")) {
                camera.unplugged = true
                host.devices = emptyList()
            }
        }
        val (scanner, _, _) = scanAndPlan(camera, listOf("menu_touch_full"), host)
        val result = scanner.install(confirmed = true, selection = PhoneModSync.selectionOf(listOf("menu_touch_full")))
        assertEquals(false, result["success"])
        assertTrue(result["message"].toString(), result["message"].toString().contains("The camera was disconnected during the install"))
        assertTrue(result["message"].toString().contains("restart the camera"))
    }

    /** I: the MENU never opened, but the new file is in place: say so, do not call it a failure. */
    @Test
    fun aHotReloadThatTimesOutKeepsTheNewFile() {
        val camera = FakeSonyCamera()
        val daemon = camera.daemon!!
        daemon.hooks = "v2"
        daemon.files[ExecTemplates.CORE] = buildFiles.core
        daemon.files["/tmp_bt/mods/MenuTouchFull.mod"] = touch.copyOf(touch.size - 1) + byteArrayOf(0)
        val scanner = CameraScanner(Host(camera, a6400), FakeClock(), bundle = bundle)
        scanner.scan()
        val selection = PhoneModSync.selectionOf(listOf("menu_touch_full"))
        assertEquals(listOf("MenuTouchFull.mod"), names(scanner.plan(selection), "mods_to_update"))
        val result = scanner.install(confirmed = true, selection = selection)
        assertEquals(result["message"].toString(), true, result["success"])
        assertEquals(listOf("MenuTouchFull.mod"), result["reload_pending"])
        assertArrayEquals(touch, daemon.files["/tmp_bt/mods/MenuTouchFull.mod"])
        assertEquals(listOf("MenuTouchFull.mod"), result["receipt"].asMap()["mlv2_sync"].asMap()["mods_reload_pending"])
    }

    /** B: the log is written as the install goes, so a killed process still leaves one. */
    @Test
    fun theInstallLogIsWrittenAsItGoes() {
        val camera = fakeCamera()
        val lines = mutableListOf<String>()
        var linesWhenTheGuardWent = -1
        camera.daemon!!.onExec = { text -> if (text.startsWith("echo -ne") && linesWhenTheGuardWent < 0) linesWhenTheGuardWent = lines.size }
        val (scanner, _, _) = scanAndPlan(camera, listOf("menu_touch_full"))
        scanner.install(confirmed = true, selection = PhoneModSync.selectionOf(listOf("menu_touch_full")), log = { lines += it })
        assertTrue("lines written before the first file went", linesWhenTheGuardWent > 0)
        assertTrue(lines.toString(), lines.any { it.contains("[mlv2_sync]") })
    }

    /** The Mac reads each file twice (verify, then upload): the second read must still be the plan's file. */
    @Test
    fun aModFileThatChangesAfterTheVerifyStepIsNotCopied() {
        val camera = fakeCamera()
        var reads = 0
        val changing = object : PhoneBundle by bundle {
            // The verify step gets the pinned file; the upload would get another valid SMOD.
            override fun modBytes(item: Map<String, Any?>): ByteArray = if (reads++ == 0) bundle.modBytes(item) else gate

            // The camera's catalog is this wrapper, not the bundle it wraps.
            override fun forCamera(model: String, firmware: String, build: String?): PhoneBundle = this
        }
        val scanner = CameraScanner(Host(camera, a6400), FakeClock(), bundle = changing)
        scanner.scan()
        val selection = PhoneModSync.selectionOf(listOf("menu_touch_full"))
        scanner.plan(selection)
        val result = scanner.install(confirmed = true, selection = selection)
        assertEquals("SHA-256 mismatch on MenuTouchFull.mod before upload.", result["message"])
        assertTrue("nothing of that mod on the camera", camera.daemon!!.files.keys.none { "MenuTouchFull" in it })
    }

    @Test
    fun severalImElfStopBeforeAnyWrite() {
        val camera = fakeCamera()
        camera.daemon!!.processes = "1 init\n1234 im.elf\n1300 im.elf\n1793 a6400_usb_debugd\n"
        val result = installTouch(camera)
        assertEquals(false, result["success"])
        assertTrue(result["message"].toString(), result["message"].toString().contains("Multiple 'im.elf' processes"))
        assertEquals(false, result["wrote"])
        assertEquals(0, filesCopied(camera))
    }
}

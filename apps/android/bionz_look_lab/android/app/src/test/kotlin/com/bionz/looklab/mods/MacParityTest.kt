package com.bionz.looklab.mods

import com.bionz.looklab.mods.ParityFixtures.canon
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.time.LocalDateTime

/**
 * Each parity item against what the Mac's own code produced on the same
 * inputs (tool/gen_mod_manager_parity.py): PMCA's SCSI identity sequence,
 * detect_camera(), plan_install(), execute_install() / _sync_mlv2_and_mods()
 * frames and receipts, parse_smod(), validate_mlv2_build(), json.dumps().
 */
class MacParityTest {

    @get:Rule
    val tmp = TemporaryFolder()

    @Test
    fun parseSmodMatchesTheMac() {
        for (case in ParityFixtures.list("smod.json")) {
            val name = case["name"]
            val data = (case["hex"] as String).unhex()
            val filename = case["filename"] as String
            val error = case["error"] as String?
            try {
                val result = Smod.parse(data, filename).toMap()
                assertNull("$name: the Mac refused it with: $error", error)
                assertEquals("$name", canon(case["result"]), canon(result))
            } catch (e: SmodError) {
                assertEquals("$name", error, e.message)
            }
        }
    }

    @Test
    fun validateMlv2BuildMatchesTheMac() {
        for (case in ParityFixtures.list("mlv2_build.json")) {
            val files = case["files"].asMap().mapValues { (it.value as String).unhex() }
            val error = case["error"] as String?
            try {
                val result = Mlv2Build.validate(files)
                assertNull("${case["name"]}: the Mac refused it with: $error", error)
                assertEquals("${case["name"]}", canon(case["result"]), canon(result))
            } catch (e: IllegalArgumentException) {
                assertEquals("${case["name"]}", error, e.message)
            }
        }
    }

    @Test
    fun planInstallMatchesTheMac() {
        for (case in ParityFixtures.list("plans.json")) {
            val plan = MacPlan.plan(
                linkedMapOf("runtime_mods" to case["selection"], "pmca_tweaks" to linkedMapOf<String, Any?>()),
                case["catalog"].asMap(),
                case["camera"].asMap(),
                case["mlv2_status"].asMap(),
            )
            assertEquals("${case["name"]}", canon(case["plan"]), canon(plan))
        }
    }

    @Test
    fun pmcaIdentitySequenceMatchesTheMac() {
        val fixture = ParityFixtures.load("identity_scsi.json")
        val replay = ParityFixtures.ScsiReplay(ParityFixtures.scsiSteps(fixture["commands"].asList()))
        val bot = MscBulkOnly(replay, session = GateSession.scan(MemAllowList()))
        val identity = PmcaIdentity(bot, SonyExtTransport(bot, FakeClock())).detectMscCamera()
        replay.assertDone()
        assertEquals(canon(fixture["identity"]), canon(identity))
        assertEquals("2.00", identity["firmware_version"])
    }

    private fun detect(name: String) {
        val f = ParityFixtures.load(name)
        val replay = ParityFixtures.FrameReplay(f["detect_frames"].asList())
        val allow = MemAllowList()
        val detect = MacDetect({ f["identity"].asMap().mapValues { it.value.toString() } }) {
            DebuggerClient(replay, session = GateSession.scan(allow)) to allow
        }.detectCamera(f["mlv2_status"].asMap())
        replay.assertDone()
        assertEquals(name, canon(f["detect"]), canon(detect))
    }

    @Test
    fun detectCameraMatchesTheMacFreshAndInstalled() {
        detect("sync_install.json")
        detect("sync_reload.json")
        detect("sync_guard_fail.json")
        detect("sync_multi.json")
        detect("sync_multi_reload.json")
        detect("sync_remove_on.json")
        detect("sync_custom.json")
        detect("sync_8260.json")
        // The ILCE-6400A: its own hook addresses, its firmware not read (as the Mac).
        detect("a6400a.json")
    }

    private fun sync(name: String) {
        val f = ParityFixtures.load(name)
        val replay = ParityFixtures.FrameReplay(f["frames"].asList())
        val allow = MemAllowList()
        val expected = f["receipt"]?.asMap()
        val stamp = (expected?.get("timestamp") as String?)?.let(LocalDateTime::parse) ?: LocalDateTime.of(2026, 11, 30, 4, 51, 1)
        val receipts = tmp.newFolder("receipts-$name")
        val events = mutableListOf<String>()
        val sync = MacSync(
            session = { DebuggerClient(replay, session = GateSession.install(allow)) to allow },
            build = ParityFixtures.build(),
            readMod = { item -> ParityFixtures.mods().first { VerifiedArtifacts.sha256(it) == item["sha256"] } },
            receiptsDir = receipts,
            clock = FakeClock(),
            now = { stamp },
            progress = { _, _, message -> events += message },
        )
        val error = f["error"] as String?
        try {
            val receipt = sync.executeInstall(f["plan"].asMap(), f["mlv2_status"].asMap(), true)
            assertNull("$name: the Mac failed with: $error", error)
            replay.assertDone()
            // Same receipt, except where the build lives (a Mac folder; the APK on the phone) and the saved path.
            fun normalize(r: Map<String, Any?>): Map<String, Any?> {
                val sync2 = LinkedHashMap(r["mlv2_sync"].asMap())
                sync2["mlv2_build"] = "BUILD"
                val logs = r["logs"].asList().map { line -> if (line.toString().startsWith("[receipt] Receipt saved to ")) "[receipt] Receipt saved to PATH" else line }
                return LinkedHashMap(r).apply {
                    this["mlv2_sync"] = sync2
                    this["logs"] = logs
                    remove("receipt_path")
                }
            }
            assertEquals(name, canon(normalize(expected!!)), canon(normalize(receipt)))
            // The file on disk is json.dumps(receipt, indent=2) + "\n", like the Mac's.
            val file = java.io.File(receipt["receipt_path"] as String)
            assertEquals("install-receipt-" + stamp.format(java.time.format.DateTimeFormatter.ofPattern("yyyyMMdd-HHmmss")) + ".json", file.name)
            val macText = (f["receipt_text"] as String).replace(Regex("\"mlv2_build\": \"[^\"]*\""), "\"mlv2_build\": \"BUILD\"")
            val phoneText = file.readText().replace(Regex("\"mlv2_build\": \"[^\"]*\""), "\"mlv2_build\": \"BUILD\"")
            assertEquals(name, macText, phoneText)
            val macEvents = f["events"].asList().map { it.asMap()["message"].toString() }
            assertEquals(macEvents.dropLast(1), events.dropLast(1))
        } catch (e: MacFailure) {
            assertEquals(name, error, e.message)
            replay.assertDone()
        }
    }

    @Test
    fun executeInstallMatchesTheMacFrameForFrame() {
        sync("sync_install.json")
    }

    @Test
    fun hotReloadOfAnUpdatedModMatchesTheMac() {
        sync("sync_reload.json")
    }

    @Test
    fun aFailedGuardInstallFailsLikeTheMac() {
        sync("sync_guard_fail.json")
    }

    /** Two mods added, a catalog mod left OFF removed, a custom file kept, Mod Loader installed first. */
    @Test
    fun aMultiModSessionMatchesTheMac() {
        sync("sync_multi.json")
    }

    /** Mod Loader running: one mod hot-reloaded (with its MEM checks), one kept, one removed. */
    @Test
    fun aMultiModHotReloadSessionMatchesTheMac() {
        sync("sync_multi_reload.json")
    }

    /** A custom .mod as the Mac lists it (catalog.py's _custom_entry), installed with a catalog mod. */
    @Test
    fun aCustomModSessionMatchesTheMac() {
        sync("sync_custom.json")
    }

    /**
     * End to end at the USB level: the phone's whole scan then install, through
     * CameraScanner and the Bulk-Only transport, must send exactly the Mac's
     * SCSI commands and debugger frames. Detect camera = detect_camera(): PMCA
     * identity, PMCA listDevices() for the debugger session, its frames.
     * Install = the GUI's start_install(): detect_camera() again, then
     * execute_install(): listDevices() and its frames.
     */
    @Test
    fun scanThenInstallIsByteIdenticalToTheMacOverUsb() {
        for (name in listOf("sync_install.json", "sync_multi.json", "sync_multi_reload.json", "sync_custom.json", "sync_8260.json")) {
            scanThenInstall(name)
        }
    }

    private fun scanThenInstall(name: String) {
        val ident = ParityFixtures.load("identity_scsi.json")
        val f = ParityFixtures.load(name)
        val list = ParityFixtures.scsiSteps(ident["list_devices"].asList())
        val detect = ParityFixtures.scsiSteps(ident["commands"].asList()) + list +
            ParityFixtures.debuggerSteps(f["detect_frames"].asList())
        val steps = detect + detect + list + ParityFixtures.debuggerSteps(f["frames"].asList())
        val replay = ParityFixtures.ScsiReplay(steps, ParityFixtures.phoneReads(f))
        val device = DeviceInfo(
            "/dev/bus/usb/002/004", 0x054C, 0x0CA8,
            listOf(InterfaceInfo(0, 0, 0x08, 0x06, 0x50, listOf(EndpointInfo(0x81, 2, 512), EndpointInfo(0x02, 2, 512)))),
        )
        val host = object : UsbHost {
            override fun devices() = listOf(device)
            override fun hasPermission(device: DeviceInfo) = true
            override fun requestPermission(device: DeviceInfo, onResult: (Boolean) -> Unit): () -> Unit = {}
            override fun open(device: DeviceInfo, selection: Selection.Msc): UsbLink = replay
        }
        val stamp = LocalDateTime.parse(f["receipt"].asMap()["timestamp"] as String)
        val probe = ParityFixtures.probe(f)
        val bundle = ParityFixtures.FixtureBundle(
            f["catalog"].asMap(), ParityFixtures.mods(), tmp.newFolder("e2e-$name"), f["selection"].asMap(), probe,
        )
        val scanner = CameraScanner(host, FakeClock(), bundle = bundle, now = { stamp })
        val scan = scanner.scan().toMap()
        assertEquals(scan["log"].toString(), "done", scan["stage"])
        if (probe != null) {
            // The build the phone read beside the Mac's frames.
            val build = f["phone_build"].asMap()
            assertEquals(name, build["build"], scan["camera"].asMap()["build"])
            assertEquals(name, build["fingerprint"], scan["camera"].asMap()["fingerprint"])
        }
        assertEquals(name, canon(f["detect"]), canon(scan["detect"]))
        assertEquals(name, canon(f["plan"]), canon(scan["plan"]))
        assertEquals(name, true, scan["installReady"])
        // The owner's selection: the plan the explanation shows is the Mac's.
        val selection = f["selection"].asMap()
        val shown = scanner.plan(selection)
        // The phone's own keys beside the Mac's plan: its refusals and the codes of both (ModsErrors).
        val phoneOnly = setOf("phone_blockers", "blocking_error_codes", "phone_blocker_codes")
        assertEquals(name, canon(f["plan"]), canon(shown.filterKeys { it !in phoneOnly }))
        assertEquals(name, emptyList<Any?>(), shown["phone_blockers"])
        assertEquals(name, emptyList<Any?>(), shown["phone_blocker_codes"])
        val events = mutableListOf<String>()
        val result = scanner.install(confirmed = true, selection = selection) { events += it["step"].toString() }
        assertEquals(result["message"].toString(), true, result["success"])
        replay.assertDone()
        assertEquals("scan", events.first())
        assertEquals("receipt", events.last())
        // The phone's own READs, beside the Mac's frames: the loader log before any write and again
        // before a removal, /proc/mounts before the Mac's mkdir and again before the first file.
        val removes = (f["plan"].asMap()["mods_to_remove"] as List<*>).isNotEmpty()
        assertEquals(
            name,
            listOfNotNull(CameraBuild.FILE.takeIf { probe != null }, PhoneChecks.LOADER_LOG.takeIf { removes }, PhoneChecks.MOUNTS),
            replay.phoneReads.distinct(),
        )
        // The build is read twice when it picks the files: at the scan, and again before any write.
        if (probe != null) assertEquals(name, 4, replay.phoneReads.count { it == CameraBuild.FILE })
        // The log is read twice when a file goes: before any write (first of all), then after the uploads.
        if (removes) {
            assertEquals(name, PhoneChecks.LOADER_LOG, replay.phoneReads.first())
            assertTrue(name, replay.phoneReads.lastIndexOf(PhoneChecks.LOADER_LOG) > replay.phoneReads.lastIndexOf(PhoneChecks.MOUNTS))
        }
        assertTrue(name, replay.phoneReads.count { it == PhoneChecks.MOUNTS } >= 2)
    }

    /**
     * An ILCE-6400A: the Mac's identity (no firmware read) and detect_camera()
     * frames on its layout, byte for byte; the plan on its own catalog is the
     * Mac's, blocked (no Mod Loader v2 is published for it), and the phone
     * also refuses an identity it could not confirm. No build is read: the
     * 6400A has one.
     */
    @Test
    fun a6400aScanIsTheMacsAndIsLeftToTheComputer() {
        val f = ParityFixtures.load("a6400a.json")
        val ident = f["identity_scsi"].asMap()
        val list = ParityFixtures.scsiSteps(ident["list_devices"].asList())
        val steps = ParityFixtures.scsiSteps(ident["commands"].asList()) + list +
            ParityFixtures.debuggerSteps(f["detect_frames"].asList())
        val replay = ParityFixtures.ScsiReplay(steps)
        val device = DeviceInfo(
            "/dev/bus/usb/002/004", 0x054C, 0x0CA8,
            listOf(InterfaceInfo(0, 0, 0x08, 0x06, 0x50, listOf(EndpointInfo(0x81, 2, 512), EndpointInfo(0x02, 2, 512)))),
        )
        val host = object : UsbHost {
            override fun devices() = listOf(device)
            override fun hasPermission(device: DeviceInfo) = true
            override fun requestPermission(device: DeviceInfo, onResult: (Boolean) -> Unit): () -> Unit = {}
            override fun open(device: DeviceInfo, selection: Selection.Msc): UsbLink = replay
        }
        val bundle = ParityFixtures.FixtureBundle(
            f["catalog"].asMap(), ParityFixtures.mods(), tmp.newFolder("e2e-6400a"), f["selection"].asMap(),
            loader = f["mlv2_status"].asMap(), identity = "ILCE-6400A" to "1.01",
        )
        val scan = CameraScanner(host, FakeClock(), bundle = bundle).scan().toMap()
        assertEquals(scan["log"].toString(), "done", scan["stage"])
        replay.assertDone()
        assertEquals(canon(f["detect"]), canon(scan["detect"]))
        assertEquals(canon(f["plan"]), canon(scan["plan"]))
        assertEquals(emptyList<String>(), replay.phoneReads)
        assertEquals(false, scan["installReady"])
        val blockers = scan["installBlockers"].toString()
        assertTrue(blockers, blockers.contains("Install from the computer for now"))
        assertTrue(blockers, blockers.contains("Could not confirm the camera model and firmware"))
        val camera = scan["camera"].asMap()
        assertEquals("ilce_6400a", camera["target"])
        assertEquals("", camera["firmware"])
    }

    /**
     * The plan removes a staged mod while Mod Loader's log says a mod is on:
     * the Mac goes ahead (its frames are in the fixture); the phone stops after
     * detect_camera() and its log READ, before any write (controller ruling).
     */
    @Test
    fun aRemovalWhileAModIsOnStopsBeforeAnyWrite() {
        val ident = ParityFixtures.load("identity_scsi.json")
        val f = ParityFixtures.load("sync_remove_on.json")
        assertNull("the Mac removes it", f["error"])
        val list = ParityFixtures.scsiSteps(ident["list_devices"].asList())
        val detect = ParityFixtures.scsiSteps(ident["commands"].asList()) + list +
            ParityFixtures.debuggerSteps(f["detect_frames"].asList())
        val replay = ParityFixtures.ScsiReplay(detect + detect, ParityFixtures.phoneReads(f))
        val device = DeviceInfo(
            "/dev/bus/usb/002/004", 0x054C, 0x0CA8,
            listOf(InterfaceInfo(0, 0, 0x08, 0x06, 0x50, listOf(EndpointInfo(0x81, 2, 512), EndpointInfo(0x02, 2, 512)))),
        )
        val host = object : UsbHost {
            override fun devices() = listOf(device)
            override fun hasPermission(device: DeviceInfo) = true
            override fun requestPermission(device: DeviceInfo, onResult: (Boolean) -> Unit): () -> Unit = {}
            override fun open(device: DeviceInfo, selection: Selection.Msc): UsbLink = replay
        }
        val bundle = ParityFixtures.FixtureBundle(f["catalog"].asMap(), ParityFixtures.mods(), tmp.newFolder("on"), f["selection"].asMap())
        val scanner = CameraScanner(host, FakeClock(), bundle = bundle)
        scanner.scan()
        val selection = f["selection"].asMap()
        assertEquals(listOf("OpenGateSensor.mod"), scanner.plan(selection)["mods_to_remove"].asList().map { it.asMap()["filename"] })
        val result = scanner.install(confirmed = true, selection = selection)
        assertEquals(false, result["success"])
        assertTrue(result["message"].toString(), result["message"].toString().contains("switch every mod OFF"))
        replay.assertDone()
        assertEquals(listOf(PhoneChecks.LOADER_LOG), replay.phoneReads.distinct())
        assertNull(result["receipt_path"])
    }

    /** /tmp_bt not on tmpfs: nothing is copied (controller ruling; the Mac does not check). */
    @Test
    fun aTmpBtThatIsNotRamStopsBeforeTheFirstFile() {
        val f = ParityFixtures.load("sync_install.json")
        val ram = ParityFixtures.phoneReads(f)
        val flash = ram + (PhoneChecks.MOUNTS to "rootfs / rootfs rw 0 0\n/dev/nflasha9 /tmp_bt ext2 rw 0 0\n".toByteArray())
        val frames = f["frames"].asList()
        val allow = MemAllowList()
        var writes = 0
        val replay = ParityFixtures.FrameReplay(frames)
        val exchange: (ByteArray) -> ByteArray = { request ->
            ParityFixtures.phoneRead(request, flash) ?: replay(request).also {
                if (DebuggerProtocol.execKind(request) == ExecTemplates.Kind.WRITE) writes++
            }
        }
        val sync = MacSync(
            session = { DebuggerClient(exchange, session = GateSession.install(allow)) to allow },
            build = ParityFixtures.build(),
            readMod = { item -> ParityFixtures.mods().first { VerifiedArtifacts.sha256(it) == item["sha256"] } },
            receiptsDir = tmp.newFolder("flash"),
            clock = FakeClock(),
            beforeFirstWrite = { PhoneChecks.requireTmpBtInRam(DebuggerClient(exchange, session = GateSession.install(allow))) },
        )
        try {
            sync.executeInstall(f["plan"].asMap(), f["mlv2_status"].asMap(), true)
            fail("installed on a /tmp_bt that is not RAM")
        } catch (e: MacFailure) {
            assertTrue(e.message!!.contains("not a RAM disk"))
        }
        assertEquals("only the Mac's mkdir before the check after the mount fallback", 1, writes)
        assertTrue(PhoneChecks.tmpBtIsRam(String(ram.getValue(PhoneChecks.MOUNTS)!!)))

        // With the check before the mkdir too, as CameraScanner runs it: no write at all.
        writes = 0
        val replayBefore = ParityFixtures.FrameReplay(frames)
        val exchangeBefore: (ByteArray) -> ByteArray = { request ->
            ParityFixtures.phoneRead(request, flash) ?: replayBefore(request).also {
                if (DebuggerProtocol.execKind(request) == ExecTemplates.Kind.WRITE) writes++
            }
        }
        val before = MacSync(
            session = { DebuggerClient(exchangeBefore, session = GateSession.install(allow)) to allow },
            build = ParityFixtures.build(),
            readMod = { item -> ParityFixtures.mods().first { VerifiedArtifacts.sha256(it) == item["sha256"] } },
            receiptsDir = tmp.newFolder("flash-before"),
            clock = FakeClock(),
            beforeStage = { PhoneChecks.requireStageInRam(DebuggerClient(exchangeBefore, session = GateSession.install(allow))) },
        )
        try {
            before.executeInstall(f["plan"].asMap(), f["mlv2_status"].asMap(), true)
            fail("mkdir on a /tmp_bt that is not RAM")
        } catch (e: MacFailure) {
            assertTrue(e.message!!.contains("Nothing was written"))
        }
        assertEquals("no write before the check", 0, writes)
        assertEquals(false, before.wrote)
    }

    @Test
    fun theLoaderLogSaysWhichModsAreOn() {
        assertEquals(setOf("07e1d001"), PhoneChecks.modsOn("core_init 00000002\nmod_on 07e1d001\nmod_on 07e2a001\nmod_off 07e2a001\n"))
        assertEquals(emptySet<String>(), PhoneChecks.modsOn("mod_on 07e1d001\nmod_off 07e1d001\nauto_on 00000000\n"))
        assertEquals(setOf("04075000", "040da000"), PhoneChecks.modsOn("auto_on 04075000\nv1_import 040da000\nmod_off_failed 040da000\n"))
    }

    /** The plan the user confirmed is the one that runs: a changed camera writes nothing. */
    @Test
    fun aCameraThatChangedSinceTheScanIsNotWritten() {
        val ident = ParityFixtures.load("identity_scsi.json")
        val fresh = ParityFixtures.load("sync_install.json")
        val installed = ParityFixtures.load("sync_reload.json")
        val list = ParityFixtures.scsiSteps(ident["list_devices"].asList())
        val identity = ParityFixtures.scsiSteps(ident["commands"].asList())
        // Read while fresh; by the time Install is tapped, Mod Loader and an older mod are there.
        val steps = identity + list + ParityFixtures.debuggerSteps(fresh["detect_frames"].asList()) +
            identity + list + ParityFixtures.debuggerSteps(installed["detect_frames"].asList())
        val replay = ParityFixtures.ScsiReplay(steps)
        val device = DeviceInfo(
            "/dev/bus/usb/002/004", 0x054C, 0x0CA8,
            listOf(InterfaceInfo(0, 0, 0x08, 0x06, 0x50, listOf(EndpointInfo(0x81, 2, 512), EndpointInfo(0x02, 2, 512)))),
        )
        val host = object : UsbHost {
            override fun devices() = listOf(device)
            override fun hasPermission(device: DeviceInfo) = true
            override fun requestPermission(device: DeviceInfo, onResult: (Boolean) -> Unit): () -> Unit = {}
            override fun open(device: DeviceInfo, selection: Selection.Msc): UsbLink = replay
        }
        // The catalog carries MenuTouchFull v2: "add" on the fresh camera, "update" once the older one is there.
        val bundle = ParityFixtures.FixtureBundle(installed["catalog"].asMap(), ParityFixtures.mods(), tmp.newFolder("changed"))
        val scanner = CameraScanner(host, FakeClock(), bundle = bundle)
        assertEquals(true, scanner.scan().toMap()["installReady"])
        val selection = installed["selection"].asMap()
        scanner.plan(selection)
        val result = scanner.install(confirmed = true, selection = selection)
        assertEquals(false, result["success"])
        assertEquals("The camera changed since it was read: detect it again. Nothing was written.", result["message"])
        replay.assertDone()
        assertNull(result["receipt_path"])
    }

    @Test
    fun receiptJsonIsPythonJsonDumps() {
        val v = linkedMapOf<String, Any?>(
            "a" to 1L, "b" to listOf<Any?>(), "c" to linkedMapOf<String, Any?>(), "d" to null, "e" to true,
            "f" to "café \"q\" \\ /\n", "g" to listOf(1L, "x"), "h" to -397312L,
        )
        // json.dumps(v, indent=2) in Python 3.
        val python = "{\n  \"a\": 1,\n  \"b\": [],\n  \"c\": {},\n  \"d\": null,\n  \"e\": true,\n" +
            "  \"f\": \"caf\\u00e9 \\\"q\\\" \\\\ /\\n\",\n  \"g\": [\n    1,\n    \"x\"\n  ],\n  \"h\": -397312\n}"
        assertEquals(python, PyJson.dumps(v, 2))
        assertEquals(v.toString(), PyJson.loads(python).toString())
        try {
            PyJson.loads("{\"a\": 1} x")
            fail("trailing garbage accepted")
        } catch (_: IllegalArgumentException) {
        }
        assertTrue(PyJson.dumps(listOf(1L, 2L), null) == "[1, 2]")
    }
}

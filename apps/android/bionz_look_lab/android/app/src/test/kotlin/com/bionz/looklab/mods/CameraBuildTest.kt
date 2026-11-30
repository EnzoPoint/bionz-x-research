package com.bionz.looklab.mods

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/**
 * Every target and build of the Mod Manager on the phone: the build read
 * from libInfraFsys.so's fingerprint picks the files, an unknown one gets no
 * file made for one build, the ILCE-6400A and other bodies are refused with
 * the reason, and the camera facts the app shows.
 */
class CameraBuildTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val device = DeviceInfo(
        "/dev/bus/usb/002/004", 0x054C, 0x0CA8,
        listOf(InterfaceInfo(0, 0, 0x08, 0x06, 0x50, listOf(EndpointInfo(0x81, 2, 512), EndpointInfo(0x02, 2, 512)))),
    )

    // Valid SMOD files from the Mac-made vectors stand in for the catalog files.
    private val touch8257 = ModVectors.bytes(ModVectors.case("smod_vectors.json", "good_v2"))
    private val touch8260 = ModVectors.bytes(ModVectors.case("smod_vectors.json", "good_v1"))
    private val rear8260 = ModVectors.bytes(ModVectors.case("smod_vectors.json", "good_v2_reloc_submenu"))
    private val touch6400a = ModVectors.bytes(ModVectors.case("smod_vectors.json", "good_v2_auto_on_action"))

    // Two synthetic libInfraFsys.so images and their fingerprints.
    private val fsys8257 = ByteArray(5000) { (it * 7 + 1).toByte() }
    private val fsys8260 = ByteArray(5000) { (it * 11 + 3).toByte() }
    private fun fp(b: ByteArray) = "%08x".format(Smod.fnv1a32(b, 0, CameraBuild.BYTES))

    private fun file(build: String, dir: String, name: String, b: ByteArray) =
        """{"build":"$build","available":true,"asset":"$dir/$name","size":${b.size},"sha256":"${VerifiedArtifacts.sha256(b)}"}"""

    private val manifest by lazy {
        """{"asset_dir":"mods","targets":[
        {"target_id":"ilce_6400","model":"ILCE-6400","firmware_version":"2.00","builds":["8.2.5.7","8.2.6.0"],
         "build_probe":{"path":"/usr/lib/libInfraFsys.so","bytes":4096,"fnv1a32":{"${fp(fsys8257)}":"8.2.5.7","${fp(fsys8260)}":"8.2.6.0"}},
         "loader_release":"test","mods":[
          {"id":"menu_touch_full","filename":"MenuTouchFull.mod","title":"Menu Touch Full","files":[
            ${file("8.2.5.7", "ilce_6400-8.2.5.7", "MenuTouchFull.mod", touch8257)},
            ${file("8.2.6.0", "ilce_6400-8.2.6.0", "MenuTouchFull.mod", touch8260)}]},
          {"id":"rear_lcd_60fps","filename":"RearLcd60fps.mod","title":"Rear LCD 60fps","files":[
            {"build":"8.2.5.7","available":false,"reason":"Not published for 8.2.5.7."},
            ${file("8.2.6.0", "ilce_6400-8.2.6.0", "RearLcd60fps.mod", rear8260)}]},
          {"id":"arrivederci","filename":"Arrivederci.mod","title":"Arrivederci","computer_only":true,"reason":"Computer only for now.","files":[]}]},
        {"target_id":"ilce_6400a","model":"ILCE-6400A","firmware_version":"1.01","builds":[""],"build_probe":null,
         "loader_release":null,"loader_reason":"Install from the computer for now: test.","mods":[
          {"id":"menu_touch_full","filename":"MenuTouchFull.mod","title":"Menu Touch Full","files":[
            ${file("", "ilce_6400a", "MenuTouchFull.mod", touch6400a)}]}]}]}"""
    }

    private val modFiles by lazy {
        mapOf(
            "ilce_6400-8.2.5.7/MenuTouchFull.mod" to touch8257,
            "ilce_6400-8.2.6.0/MenuTouchFull.mod" to touch8260,
            "ilce_6400-8.2.6.0/RearLcd60fps.mod" to rear8260,
            "ilce_6400a/MenuTouchFull.mod" to touch6400a,
        )
    }

    private val buildFiles = ParityFixtures.build()
    private fun a(name: String, b: ByteArray) = Artifact(name, b.size, VerifiedArtifacts.sha256(b))
    private val release = Release(
        "test", a("core.bin", buildFiles.core), a("mlv2.req", buildFiles.request), a("mlv2_guard_arm", buildFiles.guard),
        a("MenuTouchFull.mod", touch8257), a("build.json", buildFiles.buildJson),
    )
    private val loaderFiles = mapOf(
        "core.bin" to buildFiles.core, "mlv2.req" to buildFiles.request, "mlv2_guard_arm" to buildFiles.guard, "build.json" to buildFiles.buildJson,
    )

    private val bundles by lazy {
        PhoneModBundles(
            PhoneModLibrary.parse(manifest),
            CustomModStore(tmp.newFolder()),
            { modFiles[it] },
            mapOf("ilce_6400" to Mlv2Release({ loaderFiles[it] }, release)),
            tmp.newFolder("receipts"),
        )
    }

    private class Host(val camera: FakeSonyCamera, val device: DeviceInfo) : UsbHost {
        override fun devices() = listOf(device)
        override fun storageVolumes() = emptyList<String>()
        override fun hasPermission(device: DeviceInfo) = true
        override fun requestPermission(device: DeviceInfo, onResult: (Boolean) -> Unit): () -> Unit = {}
        override fun open(device: DeviceInfo, selection: Selection.Msc): UsbLink = camera.also { it.closed = false }
    }

    private fun camera(fsys: ByteArray? = fsys8260, model: String = "ILCE-6400") = FakeSonyCamera(model = model).also { c ->
        c.daemon!!.files.remove(ExecTemplates.CORE)
        if (fsys != null) c.daemon!!.files[CameraBuild.FILE] = fsys
    }

    private fun scanner(camera: FakeSonyCamera) = CameraScanner(Host(camera, device), FakeClock(), bundle = bundles)

    @Suppress("UNCHECKED_CAST")
    private fun names(plan: Map<String, Any?>, key: String) = (plan[key] as List<Map<String, Any?>>).map { it["filename"] as String }

    private fun writes(camera: FakeSonyCamera) =
        camera.daemon!!.execs.count { ExecTemplates.recognize(it) == ExecTemplates.Kind.WRITE }

    private fun buildReads(camera: FakeSonyCamera) = camera.daemon!!.paths.count { it == CameraBuild.FILE }

    @Test
    fun theFingerprintPicksTheBuildAndItsFiles() {
        val cam = camera(fsys8260)
        val s = scanner(cam)
        val scan = s.scan().toMap()
        val facts = scan["camera"].asMap()
        assertEquals("ILCE-6400", facts["model"])
        assertEquals("2.00", facts["firmware"])
        assertEquals("ilce_6400", facts["target"])
        assertEquals("8.2.6.0", facts["build"])
        assertEquals("known", facts["build_status"])
        assertEquals(fp(fsys8260), facts["fingerprint"])
        assertEquals(true, facts["identity_read"])
        // Exactly 4096 bytes, in two READs (4064 + 32), and no more.
        assertEquals(2, buildReads(cam))
        val selection = PhoneModSync.selectionOf(listOf("menu_touch_full", "rear_lcd_60fps"))
        val plan = s.plan(selection)
        assertEquals(listOf("MenuTouchFull.mod", "RearLcd60fps.mod"), names(plan, "mods_to_add"))
        val result = s.install(confirmed = true, selection = selection)
        assertEquals(result["message"].toString(), true, result["success"])
        assertArrayEquals(touch8260, cam.daemon!!.files["/tmp_bt/mods/MenuTouchFull.mod"])
        assertArrayEquals(rear8260, cam.daemon!!.files["/tmp_bt/mods/RearLcd60fps.mod"])
    }

    @Test
    fun build8257GetsItsOwnTouchModAndNoRearLcd() {
        val cam = camera(fsys8257)
        val s = scanner(cam)
        assertEquals("8.2.5.7", s.scan().toMap()["camera"].asMap()["build"])
        val plan = s.plan(PhoneModSync.selectionOf(listOf("menu_touch_full", "rear_lcd_60fps")))
        assertTrue(plan["blocking_errors"].toString(), plan["blocking_errors"].toString().contains("Not published for 8.2.5.7."))
        val touchOnly = PhoneModSync.selectionOf(listOf("menu_touch_full"))
        s.plan(touchOnly)
        val result = s.install(confirmed = true, selection = touchOnly)
        assertEquals(result["message"].toString(), true, result["success"])
        assertArrayEquals(touch8257, cam.daemon!!.files["/tmp_bt/mods/MenuTouchFull.mod"])
    }

    @Test
    fun anUnknownFingerprintIsNeverGuessed() {
        val cam = camera(ByteArray(5000) { 0x55 })
        val s = scanner(cam)
        val facts = s.scan().toMap()["camera"].asMap()
        assertNull(facts["build"])
        assertEquals("unknown", facts["build_status"])
        assertEquals(fp(ByteArray(5000) { 0x55 }), facts["fingerprint"])
        val selection = PhoneModSync.selectionOf(listOf("menu_touch_full"))
        val plan = s.plan(selection)
        assertTrue(plan["blocking_errors"].toString(), plan["blocking_errors"].toString().contains(PhoneModCatalog.UNKNOWN_BUILD))
        assertEquals(false, s.install(confirmed = true, selection = selection)["success"])
        assertEquals(0, writes(cam))
    }

    @Test
    fun aMissingOrShortLibraryIsAnUnknownBuild() {
        for (fsys in listOf(null, ByteArray(100))) {
            val facts = scanner(camera(fsys)).scan().toMap()["camera"].asMap()
            assertEquals("unknown", facts["build_status"])
            assertNull(facts["build"])
            assertNull(facts["fingerprint"])
        }
    }

    @Test
    fun theBuildIsReadAgainBeforeAnyWrite() {
        val cam = camera(fsys8260)
        val s = scanner(cam)
        s.scan()
        val selection = PhoneModSync.selectionOf(listOf("menu_touch_full"))
        s.plan(selection)
        // Another body of the same model, another build, plugged in under the same name.
        cam.daemon!!.files[CameraBuild.FILE] = fsys8257
        val result = s.install(confirmed = true, selection = selection)
        assertEquals(false, result["success"])
        assertTrue(result["message"].toString(), result["message"].toString().contains("build reads as 8.2.5.7 now, not 8.2.6.0"))
        assertEquals(0, writes(cam))
    }

    @Test
    fun the6400aShowsItsCatalogButIsLeftToTheComputer() {
        val cam = camera(fsys = null, model = "ILCE-6400A")
        val s = scanner(cam)
        val scan = s.scan().toMap()
        val facts = scan["camera"].asMap()
        assertEquals("ILCE-6400A", facts["model"])
        // The Mac does not read the firmware of this body: not positively read.
        assertEquals("", facts["firmware"])
        assertEquals("ilce_6400a", facts["target"])
        assertEquals("single", facts["build_status"])
        assertEquals(0, buildReads(cam))
        val blockers = scan["installBlockers"].toString()
        assertTrue(blockers, blockers.contains("Install from the computer for now"))
        assertTrue(blockers, blockers.contains("Could not confirm the camera model and firmware"))
        val selection = PhoneModSync.selectionOf(listOf("menu_touch_full"))
        assertTrue(s.plan(selection)["phone_blockers"].toString().contains("Install from the computer for now"))
        assertEquals(false, s.install(confirmed = true, selection = selection)["success"])
        assertEquals(0, writes(cam))
    }

    @Test
    fun aBodyTheModManagerHasNoModsForIsRefused() {
        val cam = camera(model = "ZV-E10")
        val scan = scanner(cam).scan().toMap()
        val facts = scan["camera"].asMap()
        assertEquals("zv_e10", facts["target"])
        assertEquals(false, facts["catalog"])
        assertEquals(0, buildReads(cam))
        assertEquals(
            listOf("The Mod Manager has no mods for ZV-E10 firmware 2.00 (its catalog covers ILCE-6400 firmware 2.00 and ILCE-6400A firmware 1.01). Nothing was written."),
            scan["installBlockers"],
        )
    }

    @Test
    fun theGateLetsOnlyTheFirst4096BytesOfTheBuildFileThrough() {
        fun read(path: String, offset: Long, size: Long) =
            DebuggerProtocol.isReadOnlyRequest(DebuggerProtocol.encode(ReadOnlyOp.READ, 7, path.toByteArray(), offset, size))
        assertTrue(read(CameraBuild.FILE, 0, 4064))
        assertTrue(read(CameraBuild.FILE, 4064, 32))
        assertFalse(read(CameraBuild.FILE, 4064, 33))
        assertFalse(read(CameraBuild.FILE, 4096, 1))
        assertFalse(read("/usr/lib/libmpr.so", 0, 32))
        assertFalse(read("/usr/lib/libInfraFsys.so.bak", 0, 32))
    }
}

package com.bionz.looklab.mods

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** From the switched-on mods to one install session on a fake camera. */
class PhoneModSyncTest {
    @get:Rule
    val tmp = TemporaryFolder()

    private val a6400 = DeviceInfo(
        "/dev/bus/usb/002/004", 0x054C, 0x0CA8,
        listOf(InterfaceInfo(0, 0, 0x08, 0x06, 0x50, listOf(EndpointInfo(0x81, 2, 512), EndpointInfo(0x02, 2, 512)))),
    )

    // Valid SMOD v2 files from the Mac-made vectors stand in for the catalog files.
    private val touch = ModVectors.bytes(ModVectors.case("smod_vectors.json", "good_v2"))
    private val arri = ModVectors.bytes(ModVectors.case("smod_vectors.json", "good_v2_reloc_submenu"))
    private val gate = ModVectors.bytes(ModVectors.case("smod_vectors.json", "good_v2_auto_on_action"))
    private val v1 = ModVectors.bytes(ModVectors.case("smod_vectors.json", "good_v1"))

    private fun pin(name: String, b: ByteArray) = """"size":${b.size},"sha256":"${VerifiedArtifacts.sha256(b)}""""
    private val manifest = """{"target_id":"ilce_6400_8257","catalog_target_id":"ilce_6400","model":"ILCE-6400",
        "firmware_version":"2.00","build":"8.2.5.7","loader_release":"test","asset_dir":"mods","mods":[
        {"id":"menu_touch_full","filename":"MenuTouchFull.mod","title":"Menu Touch Full (MTF2)","available":true,${pin("MenuTouchFull.mod", touch)}},
        {"id":"arrivederci","filename":"Arrivederci.mod","title":"Arrivederci","warning":"Turn it OFF before power-off.","requires_ack":true,"available":true,${pin("Arrivederci.mod", arri)}},
        {"id":"rear_lcd_60fps","filename":"RearLcd60fps.mod","title":"Rear LCD 60fps","available":false,"reason":"No RearLcd60fps.mod is published for build 8.2.5.7."},
        {"id":"open_gate_32","filename":"OpenGate32.mod","title":"Open Gate 3:2","exclusive_group":"open_gate","available":true,${pin("OpenGate32.mod", gate)}}]}"""
    private val modFiles = mutableMapOf("MenuTouchFull.mod" to touch, "Arrivederci.mod" to arri, "OpenGate32.mod" to gate)

    // Mod Loader stand-ins, pinned like the real release (no hot-reload marker).
    private val guard = ByteArray(2000) { (it * 7).toByte() }
    private val request = ByteArray(100) { (it + 1).toByte() }
    private val core = ByteArray(1000) { (it * 3).toByte() }
    private val loader = mapOf("mlv2_guard_arm" to guard, "mlv2.req" to request, "core.bin" to core, "MenuTouchFull.mod" to touch)
    private fun a(name: String, b: ByteArray) = Artifact(name, b.size, VerifiedArtifacts.sha256(b))
    private val release = Release("test", a("core.bin", core), a("mlv2.req", request), a("mlv2_guard_arm", guard), a("MenuTouchFull.mod", touch))

    private val storeDir by lazy { tmp.newFolder() }
    private val store by lazy { CustomModStore(storeDir) }
    private val sync by lazy { PhoneModSync(PhoneModCatalog.parse(manifest), store, { modFiles[it] }, { emptyList() }) }

    private class Host(val camera: FakeSonyCamera, val device: DeviceInfo) : UsbHost {
        override fun devices() = listOf(device)
        override fun hasPermission(device: DeviceInfo) = true
        override fun requestPermission(device: DeviceInfo, onResult: (Boolean) -> Unit): () -> Unit = {}
        override fun open(device: DeviceInfo, selection: Selection.Msc): UsbLink = camera.also { it.closed = false }
    }

    private fun camera(staged: Map<String, String> = emptyMap(), debugger: Boolean = true) = mapOf(
        "connected" to true,
        "state" to if (debugger) "debugger_ready" else "msc_verified",
        "model_name" to "ILCE-6400",
        "firmware_version" to "",
        "debugger_active" to debugger,
        "mlv2_hook_state" to if (debugger) "unknown" else "none",
        "staged_mods" to staged.map { (n, s) -> mapOf("filename" to n, "remote_path" to "/tmp_bt/mods/$n", "sha256" to s) },
    )

    @Suppress("UNCHECKED_CAST")
    private fun names(plan: Map<String, Any?>, key: String) = (plan[key] as List<Map<String, Any?>>).map { it["filename"] as String }

    private fun run(fake: FakeSonyCamera, request: ModSyncRequest): Map<String, Any?> =
        CameraScanner(Host(fake, a6400), FakeClock()).install(ArtifactSource { loader[it] }, null, release, request).toMap()

    @Test
    fun previewThenOneSessionForCatalogAndCustomMods() {
        store.import("WiFiSyncTest.mod", v1)
        val ids = listOf("menu_touch_full", "arrivederci", "custom:WiFiSyncTest.mod")
        val preview = sync.plan(ids, camera())
        assertEquals(emptyList<String>(), preview["blocking_errors"])
        assertEquals(listOf("MenuTouchFull.mod", "Arrivederci.mod", "WiFiSyncTest.mod"), names(preview, "mods_to_add"))
        assertEquals(true, preview["requires_confirmation"])
        val fake = FakeSonyCamera()
        val map = run(fake, sync.request(ids, names(preview, "mods_to_add").toSet(), emptySet(), acknowledged = true))
        assertEquals(map["message"].toString(), true, map["success"])
        val files = fake.daemon!!.files
        assertArrayEquals(touch, files["/tmp_bt/mods/MenuTouchFull.mod"])
        assertArrayEquals(arri, files["/tmp_bt/mods/Arrivederci.mod"])
        assertArrayEquals(v1, files["/tmp_bt/mods/WiFiSyncTest.mod"])
        assertEquals(1, fake.daemon!!.execs.count { it.contains("mlv2_guard install") })
        @Suppress("UNCHECKED_CAST")
        val pushed = (map["facts"] as Map<String, Any?>)["mods_pushed"] as List<Map<String, String>>
        assertEquals(listOf("MenuTouchFull.mod", "Arrivederci.mod", "WiFiSyncTest.mod"), pushed.map { it["filename"] })
    }

    @Test
    fun keptRemovedAndExclusiveAsTheMacPlans() {
        val staged = mapOf("MenuTouchFull.mod" to VerifiedArtifacts.sha256(touch), "OpenGate32.mod" to "0".repeat(64))
        val preview = sync.plan(listOf("menu_touch_full", "arrivederci"), camera(staged))
        assertEquals(listOf("MenuTouchFull.mod"), names(preview, "mods_to_keep"))
        assertEquals(listOf("OpenGate32.mod"), names(preview, "mods_to_remove"))
        val fake = FakeSonyCamera()
        fake.daemon!!.files["/tmp_bt/mods/MenuTouchFull.mod"] = touch
        fake.daemon!!.files["/tmp_bt/mods/OpenGate32.mod"] = ByteArray(8)
        val map = run(fake, sync.request(listOf("menu_touch_full", "arrivederci"), setOf("Arrivederci.mod"), setOf("OpenGate32.mod"), true))
        assertEquals(map["message"].toString(), true, map["success"])
        assertNull(fake.daemon!!.files["/tmp_bt/mods/OpenGate32.mod"])
        assertFalse(fake.daemon!!.execs.any { it.contains(".MenuTouchFull.mod.part") })
        val unavailable = sync.plan(listOf("rear_lcd_60fps"), camera())
        assertEquals(listOf("No RearLcd60fps.mod is published for build 8.2.5.7."), unavailable["blocking_errors"])
    }

    @Test
    fun aCatalogFileThatDiffersIsRefusedBeforeTheFirstUsbCommand() {
        modFiles["Arrivederci.mod"] = arri.copyOf().also { it[100] = (it[100] + 1).toByte() }
        val preview = sync.plan(listOf("arrivederci"), camera())
        assertTrue((preview["blocking_errors"] as List<*>).single().toString().contains("SHA-256 differs"))
        val e = runCatching { sync.request(listOf("arrivederci"), setOf("Arrivederci.mod"), emptySet(), true) }.exceptionOrNull()
        assertTrue(e is InstallRefused)
        assertTrue(e!!.message!!.contains("SHA-256 differs"))
    }

    @Test
    fun aCustomModChangedOnDiskIsRefusedBeforeUsb() {
        store.import("WiFiSyncTest.mod", v1)
        java.io.File(storeDir, "WiFiSyncTest.mod").writeBytes(v1.copyOf(50))
        val e = runCatching { sync.request(listOf("custom:WiFiSyncTest.mod"), setOf("WiFiSyncTest.mod"), emptySet(), true) }.exceptionOrNull()
        assertTrue(e is InstallRefused)
    }

    @Test
    fun theSessionDoesNothingTheConfirmedPreviewDidNotSay() {
        val fake = FakeSonyCamera()
        fake.daemon!!.files["/tmp_bt/mods/OpenGate32.mod"] = ByteArray(8)
        // The preview did not know OpenGate32.mod was staged: removing it was not confirmed.
        val map = run(fake, sync.request(listOf("menu_touch_full"), setOf("MenuTouchFull.mod"), emptySet(), true))
        assertEquals(false, map["success"])
        assertEquals(false, map["wrote"])
        assertTrue(map["message"].toString(), map["message"].toString().contains("The camera changed since it was read"))
        assertTrue(fake.daemon!!.execs.isEmpty())
    }

    @Test
    fun riskyModsNeedTheExplicitConfirmation() {
        val fake = FakeSonyCamera()
        val map = run(fake, sync.request(listOf("arrivederci"), setOf("Arrivederci.mod"), emptySet(), acknowledged = false))
        assertEquals("Explicit user confirmation is required before permanent writes or risky mods.", map["message"])
        assertTrue(fake.daemon!!.execs.isEmpty())
    }

    @Test
    fun withoutTheDebuggerThePhoneSendsTheOwnerToTheComputer() {
        val preview = sync.plan(listOf("menu_touch_full"), camera(debugger = false))
        assertEquals(true, preview["needs_debugger_bootstrap"])
        assertEquals(listOf(PhoneModSync.NEEDS_COMPUTER), preview["phone_blockers"])
        val noLoader = PhoneModSync(PhoneModCatalog.parse(manifest), store, { modFiles[it] }, { listOf("core.bin: not in this build") })
        assertEquals(
            listOf("Mod Loader v2 release files: core.bin: not in this build"),
            noLoader.plan(listOf("menu_touch_full"), camera())["blocking_errors"],
        )
    }
}

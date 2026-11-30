package com.bionz.looklab.mods

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * One install session with several mods (ModSyncRequest): Mod Loader once,
 * then each mod of the plan, as the Mac's _sync_mlv2_and_mods() does.
 */
class MultiModInstallTest {

    private val a6400 = DeviceInfo(
        "/dev/bus/usb/002/004", 0x054C, 0x0CA8,
        listOf(InterfaceInfo(0, 0, 0x08, 0x06, 0x50, listOf(EndpointInfo(0x81, 2, 512), EndpointInfo(0x02, 2, 512)))),
    )

    private val guard = ByteArray(2000) { (it * 7).toByte() }
    private val request = ByteArray(100) { (it + 1).toByte() }
    private val touch = ByteArray(800) { (it * 5).toByte() }
    private val modA = ByteArray(1500) { (it * 11).toByte() }
    private val modB = ByteArray(300) { (it * 13 + 1).toByte() }
    private val modC = ByteArray(200) { 9 }

    private fun pin(name: String, bytes: ByteArray) = Artifact(name, bytes.size, VerifiedArtifacts.sha256(bytes))

    /** A core without the hot-reload marker unless [reload]. */
    private fun files(reload: Boolean): Map<String, ByteArray> {
        val core = ByteArray(1000) { (it * 3).toByte() } +
            (if (reload) ModInstaller.RELOAD_MARKER.toByteArray() else ByteArray(0))
        return mapOf("mlv2_guard_arm" to guard, "mlv2.req" to request, "core.bin" to core, "MenuTouchFull.mod" to touch)
    }

    private fun release(files: Map<String, ByteArray>) = Release(
        "test-release", pin("core.bin", files.getValue("core.bin")), pin("mlv2.req", request),
        pin("mlv2_guard_arm", guard), pin("MenuTouchFull.mod", touch),
    )

    private class Host(val camera: FakeSonyCamera, val device: DeviceInfo) : UsbHost {
        override fun devices() = listOf(device)
        override fun hasPermission(device: DeviceInfo) = true
        override fun requestPermission(device: DeviceInfo, onResult: (Boolean) -> Unit): () -> Unit = {}
        override fun open(device: DeviceInfo, selection: Selection.Msc): UsbLink = camera.also { it.closed = false }
    }

    private fun upload(name: String, bytes: ByteArray) = ModUpload(ModFileName(name), bytes)

    private fun install(
        camera: FakeSonyCamera,
        sync: ModSyncRequest,
        reload: Boolean = false,
        progress: MutableList<InstallProgress> = mutableListOf(),
    ): Map<String, Any?> {
        val f = files(reload)
        return CameraScanner(Host(camera, a6400), FakeClock())
            .install(ArtifactSource { f[it] }, null, release(f), sync) { progress += it }
            .toMap()
    }

    private fun summary(execs: List<String>): List<String> {
        val out = mutableListOf<String>()
        for (e in execs) {
            val up = Regex("^echo -ne '.*' (>|>>) (\\S+)$").matchEntire(e)
            val line = if (up != null) "upload ${up.groupValues[2]}" else e
            if (out.lastOrNull() != line) out += line
        }
        return out
    }

    @Suppress("UNCHECKED_CAST")
    private fun facts(map: Map<String, Any?>) = map["facts"] as Map<String, Any?>

    @Test
    fun loaderOnceThenEachModInThePlansOrder() {
        val camera = FakeSonyCamera()
        val progress = mutableListOf<InstallProgress>()
        val sync = ModSyncRequest(listOf(ModFileName("A.mod"), ModFileName("B.mod"))) { staged ->
            assertTrue("nothing staged yet", staged.isEmpty())
            ModSyncPlan(add = listOf(upload("A.mod", modA), upload("B.mod", modB)))
        }
        val map = install(camera, sync, progress = progress)
        assertEquals(map["message"].toString(), true, map["success"])
        val daemon = camera.daemon!!
        val execs = summary(daemon.execs)
        assertEquals(1, execs.count { it == ExecCommand.MakeStage.text })
        assertEquals(1, execs.count { it.startsWith("/tmp_bt/mlv2_guard install") })
        assertEquals(
            listOf(
                "rm -f /tmp_bt/mlv2_guard /tmp_bt/mlv2.req",
                "upload /tmp_bt/mods/.A.mod.part",
                "mv -f /tmp_bt/mods/.A.mod.part /tmp_bt/mods/A.mod",
                "upload /tmp_bt/mods/.B.mod.part",
                "mv -f /tmp_bt/mods/.B.mod.part /tmp_bt/mods/B.mod",
            ),
            execs.takeLast(5),
        )
        assertArrayEquals(modA, daemon.files["/tmp_bt/mods/A.mod"])
        assertArrayEquals(modB, daemon.files["/tmp_bt/mods/B.mod"])
        assertNull("the touch mod is not pushed unless planned", daemon.files["/tmp_bt/mods/MenuTouchFull.mod"])
        val f = facts(map)
        assertEquals(
            listOf(mapOf("filename" to "A.mod", "sha256" to VerifiedArtifacts.sha256(modA)), mapOf("filename" to "B.mod", "sha256" to VerifiedArtifacts.sha256(modB))),
            f["mods_pushed"],
        )
        assertEquals(emptyList<Any>(), f["mods_removed"])
        assertEquals(emptyList<Any>(), f["mods_reloaded"])
        assertTrue(progress.any { it.step == InstallStep.PUSH_MOD && it.done == 2 && it.total == 2 })
        assertTrue(daemon.execs.all { ExecTemplates.recognize(it) })
    }

    @Test
    fun stagedCopiesAreReadThenKeptUpdatedOrRemoved() {
        val camera = FakeSonyCamera()
        val daemon = camera.daemon!!
        daemon.files["/tmp_bt/mods/A.mod"] = modA
        daemon.files["/tmp_bt/mods/C.mod"] = modC
        var seen: Map<String, String>? = null
        val sync = ModSyncRequest(listOf("A.mod", "B.mod", "C.mod").map(::ModFileName)) { staged ->
            seen = staged
            ModSyncPlan(add = listOf(upload("B.mod", modB)), remove = listOf(ModFileName("C.mod")), keep = listOf("A.mod"))
        }
        val map = install(camera, sync)
        assertEquals(map["message"].toString(), true, map["success"])
        assertEquals(mapOf("A.mod" to VerifiedArtifacts.sha256(modA), "C.mod" to VerifiedArtifacts.sha256(modC)), seen)
        assertEquals("rm -f /tmp_bt/mods/C.mod", daemon.execs.last())
        assertNull(daemon.files["/tmp_bt/mods/C.mod"])
        assertFalse("kept mods are not uploaded again", daemon.execs.any { it.contains(".A.mod.part") })
        val f = facts(map)
        assertEquals(listOf("C.mod"), f["mods_removed"])
        assertEquals(listOf("A.mod"), f["mods_kept"])
        assertEquals(2, (f["staged_mods"] as List<*>).size)
    }

    @Test
    fun aPlanRefusalStopsBeforeAnyWrite() {
        val camera = FakeSonyCamera()
        val sync = ModSyncRequest(listOf(ModFileName("A.mod"))) { throw InstallRefused("Too many runtime mods enabled (13 > 12).") }
        val map = install(camera, sync)
        assertEquals(false, map["success"])
        assertEquals(false, map["wrote"])
        assertEquals("Too many runtime mods enabled (13 > 12).", map["message"])
        assertTrue(camera.daemon!!.execs.isEmpty())
    }

    @Test
    fun anUpdateWhileTheLoaderRunsIsAHotReloadThePhoneDoesNotDo() {
        val camera = FakeSonyCamera().also { it.daemon!!.hooks = "v2" }
        val old = ByteArray(1500) { 1 }
        camera.daemon!!.files["/tmp_bt/mods/A.mod"] = old
        val sync = ModSyncRequest(listOf(ModFileName("A.mod"), ModFileName("B.mod"))) {
            ModSyncPlan(add = listOf(upload("B.mod", modB)), update = listOf(upload("A.mod", modA)))
        }
        val map = install(camera, sync, reload = true)
        assertEquals(false, map["success"])
        assertTrue(map["message"].toString(), map["message"].toString().contains("restart the camera"))
        val execs = camera.daemon!!.execs
        assertFalse("no guard install: already v2", execs.any { it.contains("mlv2_guard install") })
        assertFalse("no mod touched", execs.any { it.contains("/tmp_bt/mods/") })
        assertArrayEquals(old, camera.daemon!!.files["/tmp_bt/mods/A.mod"])
        assertEquals(ExecCommand.RemoveGuard.text, execs.last())
    }

    @Test
    fun anUpdateIsPushedWhenTheMacWouldPushIt() {
        // Fresh loader install (hooks stock): the Mac pushes updates.
        val fresh = FakeSonyCamera()
        fresh.daemon!!.files["/tmp_bt/mods/A.mod"] = ByteArray(10) { 1 }
        val sync = ModSyncRequest(listOf(ModFileName("A.mod"))) { ModSyncPlan(add = emptyList(), update = listOf(upload("A.mod", modA))) }
        assertEquals(true, install(fresh, sync, reload = true)["success"])
        assertArrayEquals(modA, fresh.daemon!!.files["/tmp_bt/mods/A.mod"])
        // Loader already running but a core that cannot hot-reload: the Mac pushes too.
        val old = FakeSonyCamera().also { it.daemon!!.hooks = "v2" }
        old.daemon!!.files["/tmp_bt/mods/A.mod"] = ByteArray(10) { 1 }
        assertEquals(true, install(old, sync, reload = false)["success"])
        assertArrayEquals(modA, old.daemon!!.files["/tmp_bt/mods/A.mod"])
    }

    @Test
    fun aRemovalThatLeavesTheFileFailsTheCheck() {
        val camera = FakeSonyCamera()
        camera.daemon!!.files["/tmp_bt/mods/C.mod"] = modC
        camera.daemon!!.ignoreRemovalOf = "/tmp_bt/mods/C.mod"
        val sync = ModSyncRequest(listOf(ModFileName("C.mod"))) { ModSyncPlan(add = emptyList(), remove = listOf(ModFileName("C.mod"))) }
        val map = install(camera, sync)
        assertEquals(false, map["success"])
        assertTrue(map["message"].toString().contains("still in /tmp_bt/mods"))
    }

    @Test
    fun removeModIsATemplateAndNothingMore() {
        assertEquals("rm -f /tmp_bt/mods/WiFiSync-01.mod", ExecCommand.RemoveMod(ModFileName("WiFiSync-01.mod")).text)
        assertTrue(ExecTemplates.recognize("rm -f /tmp_bt/mods/WiFiSync-01.mod"))
        for (bad in listOf(
            "rm -f /tmp_bt/mods/mod_loader.log",
            "rm -f /tmp_bt/mods/a.mod /tmp_bt/mlv2/core.bin",
            "rm -f /tmp_bt/mods/a..mod",
            "rm -rf /tmp_bt/mods/a.mod",
            "rm -f /tmp_bt/mods/.a.mod",
            "rm -f /tmp_bt/mods/*.mod",
        )) {
            assertFalse(bad, ExecTemplates.recognize(bad))
        }
    }

    @Test
    fun theScanHashesKnownAndExtraStagedMods() {
        val camera = FakeSonyCamera()
        camera.daemon!!.files["/tmp_bt/mods/WiFiSyncTest.mod"] = modB
        camera.daemon!!.files["/tmp_bt/mods/Arrivederci.mod"] = modA
        val report = CameraScanner(
            Host(camera, a6400), FakeClock(),
            extraModFiles = { listOf("WiFiSyncTest.mod", "../bad.mod", "not a mod") },
        ).scan().toMap()
        assertEquals(listOf("Arrivederci.mod", "WiFiSyncTest.mod"), report["stagedModFiles"])
        assertEquals(
            mapOf("Arrivederci.mod" to VerifiedArtifacts.sha256(modA), "WiFiSyncTest.mod" to VerifiedArtifacts.sha256(modB)),
            report["stagedModHashes"],
        )
    }
}

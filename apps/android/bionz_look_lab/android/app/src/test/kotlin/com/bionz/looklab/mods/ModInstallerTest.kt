package com.bionz.looklab.mods

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The install on a fake camera that speaks Bulk-Only and runs a fake shell. */
class ModInstallerTest {

    private val a6400 = DeviceInfo(
        "/dev/bus/usb/002/004", 0x054C, 0x0CA8,
        listOf(InterfaceInfo(0, 0, 0x08, 0x06, 0x50, listOf(EndpointInfo(0x81, 2, 512), EndpointInfo(0x02, 2, 512)))),
    )

    // Small stand-ins for the release files, pinned like the real ones.
    private val guard = ByteArray(2000) { (it * 7).toByte() }
    private val request = ByteArray(100) { (it + 1).toByte() }
    private val core = ByteArray(1000) { (it * 3).toByte() }
    private val mod = ByteArray(800) { (it * 5).toByte() }
    private val files = mapOf("mlv2_guard_arm" to guard, "mlv2.req" to request, "core.bin" to core, "MenuTouchFull.mod" to mod)

    private fun pin(name: String, bytes: ByteArray) = Artifact(name, bytes.size, VerifiedArtifacts.sha256(bytes))
    private val release = Release(
        "test-release", pin("core.bin", core), pin("mlv2.req", request), pin("mlv2_guard_arm", guard), pin("MenuTouchFull.mod", mod),
    )

    private class Host(val camera: FakeSonyCamera, val device: DeviceInfo) : UsbHost {
        override fun devices() = listOf(device)
        override fun hasPermission(device: DeviceInfo) = true
        override fun requestPermission(device: DeviceInfo, onResult: (Boolean) -> Unit): () -> Unit = {}
        override fun open(device: DeviceInfo, selection: Selection.Msc): UsbLink = camera.also { it.closed = false }
    }

    private fun install(
        camera: FakeSonyCamera = FakeSonyCamera(),
        source: ArtifactSource = ArtifactSource { files[it] },
        progress: MutableList<InstallProgress> = mutableListOf(),
    ): Pair<InstallResult, FakeDaemon> {
        val result = CameraScanner(Host(camera, a6400), FakeClock()).install(source, null, release) { progress += it }
        return result to camera.daemon!!
    }

    /** The shell commands, with each file's upload chunks folded into one line. */
    private fun summary(execs: List<String>): List<String> {
        val out = mutableListOf<String>()
        for (e in execs) {
            val upload = Regex("^echo -ne '.*' (>|>>) (\\S+)$").matchEntire(e)
            val line = if (upload != null) "upload ${upload.groupValues[2]}" else e
            if (out.lastOrNull() != line) out += line
        }
        return out
    }

    @Test
    fun theFullSequenceInTheMacsOrder() {
        val progress = mutableListOf<InstallProgress>()
        val (result, daemon) = install(progress = progress)
        val map = result.toMap()
        assertEquals(map["message"].toString(), true, map["success"])
        assertEquals(
            listOf(
                "mkdir -p /tmp_bt/mlv2 /tmp_bt/mods 2>/dev/null && echo OK",
                "upload /tmp_bt/mlv2_guard",
                "upload /tmp_bt/mlv2.req",
                "chmod 700 /tmp_bt/mlv2_guard",
                "/tmp_bt/mlv2_guard check /tmp_bt/mlv2.req; echo GUARD_EXIT=\$?",
                "upload /tmp_bt/mlv2/core.bin.tmp",
                "mv -f /tmp_bt/mlv2/core.bin.tmp /tmp_bt/mlv2/core.bin",
                "/tmp_bt/mlv2_guard install /tmp_bt/mlv2.req; echo GUARD_EXIT=\$?",
                "/tmp_bt/mlv2_guard check /tmp_bt/mlv2.req; echo GUARD_EXIT=\$?",
                "rm -f /tmp_bt/mlv2_guard /tmp_bt/mlv2.req",
                "upload /tmp_bt/mods/.MenuTouchFull.mod.part",
                "mv -f /tmp_bt/mods/.MenuTouchFull.mod.part /tmp_bt/mods/MenuTouchFull.mod",
            ),
            summary(daemon.execs),
        )
        // 768-byte chunks, as the Mac sends them.
        assertEquals(3, daemon.execs.count { it.endsWith("/tmp_bt/mlv2_guard") && it.startsWith("echo") })
        assertArrayEquals(core, daemon.files["/tmp_bt/mlv2/core.bin"])
        assertArrayEquals(mod, daemon.files["/tmp_bt/mods/MenuTouchFull.mod"])
        assertNull("guard removed", daemon.files["/tmp_bt/mlv2_guard"])
        assertNull("request removed", daemon.files["/tmp_bt/mlv2.req"])
        assertEquals("v2", daemon.hooks)
        assertEquals("done", map["cleanup"])
        assertEquals(true, map["wrote"])
        @Suppress("UNCHECKED_CAST")
        val facts = map["facts"] as Map<String, Any?>
        assertEquals(1234, facts["im_pid"])
        assertEquals(release.touchMod.sha256, facts["mod_sha256"])
        assertTrue(facts["guard_state_after"].toString().contains("hooks=v2"))
        assertEquals(InstallStep.DONE, progress.last().step)
        assertTrue(progress.any { it.step == InstallStep.PUSH_GUARD && it.done == 3 && it.total == 3 })
        // Only the debugger's read-only ops and allow-listed EXEC reached the camera.
        assertTrue(daemon.ops.toSet().toString(), setOf(1, 2, 3, 6).containsAll(daemon.ops.toSet()))
        assertTrue(daemon.execs.all { ExecTemplates.recognize(it) })
    }

    @Test
    fun alreadyInstalledSkipsTheGuardInstall() {
        val camera = FakeSonyCamera().also { it.daemon!!.hooks = "v2" }
        val (result, daemon) = install(camera)
        assertEquals(true, result.toMap()["success"])
        assertFalse(daemon.execs.any { it.contains("mlv2_guard install") })
        assertTrue(daemon.execs.contains(ExecCommand.RemoveGuard.text))
    }

    @Test
    fun anyHashMismatchIsRefusedBeforeTheFirstUsbCommand() {
        for (name in files.keys) {
            val camera = FakeSonyCamera()
            val changed = files.toMutableMap().also { it[name] = it.getValue(name).copyOf().also { b -> b[10] = (b[10] + 1).toByte() } }
            val (result, daemon) = install(camera, ArtifactSource { changed[it] })
            val map = result.toMap()
            assertEquals(false, map["success"])
            assertEquals("check_files", map["step"])
            assertTrue(map["message"].toString(), map["message"].toString().contains("SHA-256 differs"))
            assertEquals(false, map["wrote"])
            assertTrue("no USB command at all", camera.cdbs.isEmpty())
            assertTrue(daemon.execs.isEmpty())
        }
        val missing = FakeSonyCamera()
        val (result, _) = install(missing, ArtifactSource { if (it == "mlv2_guard_arm") null else files[it] })
        assertTrue(result.toMap()["message"].toString().contains("not in this build"))
        assertTrue(missing.cdbs.isEmpty())
    }

    @Test
    fun aDifferentLayoutOrNoRamDiskIsRefusedBeforeWriting() {
        val moved = FakeSonyCamera()
        moved.daemon!!.files["/proc/1234/maps"] =
            FakeDaemon.MAPS.replace("15585000", "15586000").toByteArray()
        val (layout, d1) = install(moved)
        assertEquals("preflight", layout.toMap()["step"])
        assertTrue(layout.toMap()["message"].toString().contains("8.2.5.7"))
        assertTrue(d1.execs.isEmpty())

        val disk = FakeSonyCamera()
        disk.daemon!!.files["/proc/mounts"] = "/dev/nflasha7 / ext2 ro 0 0\n".toByteArray()
        val (ram, d2) = install(disk)
        assertTrue(ram.toMap()["message"].toString().contains("not in RAM"))
        assertTrue(d2.execs.isEmpty())

        val other = FakeSonyCamera(model = "ILCE-6400A")
        val (model, d3) = install(other)
        assertTrue(model.toMap()["message"].toString().contains("only for the ILCE-6400"))
        assertTrue(d3.execs.isEmpty())
    }

    @Test
    fun aFailedGuardInstallStillRemovesTheGuardAndTheRequest() {
        val camera = FakeSonyCamera()
        camera.daemon!!.guardInstallOutput = "ROLLBACK step=4 failed=-15\nMLV2_RESULT=-15 changed=0\nGUARD_EXIT=1\n"
        val (result, daemon) = install(camera)
        val map = result.toMap()
        assertEquals(false, map["success"])
        assertEquals("cleanup", map["step"])
        assertTrue(map["message"].toString(), map["message"].toString().contains("mlv2_guard install failed"))
        assertEquals(ExecCommand.RemoveGuard.text, daemon.execs.last())
        assertNull(daemon.files["/tmp_bt/mlv2_guard"])
        assertNull(daemon.files["/tmp_bt/mlv2.req"])
        assertFalse("the mod is not pushed after a failure", daemon.execs.any { it.contains("MenuTouchFull") })
        assertEquals("done", map["cleanup"])
    }

    @Test
    fun anUnknownHookStateIsNotPatched() {
        val camera = FakeSonyCamera().also { it.daemon!!.hooks = "unknown" }
        val (result, daemon) = install(camera)
        assertTrue(result.toMap()["message"].toString().contains("unexpected state"))
        assertFalse(daemon.execs.any { it.contains("mlv2_guard install") })
        assertFalse("core not pushed", daemon.execs.any { it.contains("core.bin") })
        assertEquals(ExecCommand.RemoveGuard.text, daemon.execs.last())
    }

    @Test
    fun aReadBackMismatchStopsAndCleansUp() {
        val camera = FakeSonyCamera().also { it.daemon!!.corruptUploadTo = ExecTemplates.CORE_TMP }
        val (result, daemon) = install(camera)
        assertTrue(result.toMap()["message"].toString().contains("read-back mismatch"))
        assertFalse(daemon.execs.contains(ExecCommand.MoveCore.text))
        assertEquals(listOf(ExecCommand.RemoveCoreTmp.text, ExecCommand.RemoveGuard.text), daemon.execs.takeLast(2))
        assertNull(daemon.files[ExecTemplates.CORE_TMP])
        assertEquals("the core already there is left alone", 200, daemon.files[ExecTemplates.CORE]!!.size)

        val modFail = FakeSonyCamera().also { it.daemon!!.corruptUploadTo = "/tmp_bt/mods/.MenuTouchFull.mod.part" }
        val (r2, d2) = install(modFail)
        assertEquals(false, r2.toMap()["success"])
        assertEquals("rm -f /tmp_bt/mods/.MenuTouchFull.mod.part", d2.execs.last())
        assertNull(d2.files["/tmp_bt/mods/MenuTouchFull.mod"])
    }

    @Test
    fun aReadOnlyTmpBtStopsAtOnceWithoutAMount() {
        val camera = FakeSonyCamera().also { it.daemon!!.tmpBtWritable = false }
        val (result, daemon) = install(camera)
        assertTrue(result.toMap()["message"].toString().contains("not writable"))
        assertEquals(listOf(ExecCommand.MakeStage.text), daemon.execs)
    }

    @Test
    fun unplugDuringTheInstallSaysToRestartTheCamera() {
        val camera = FakeSonyCamera()
        val host = Host(camera, a6400)
        val scanner = CameraScanner(host, FakeClock())
        var transfers = 0
        camera.onTransfer = { if (++transfers == 150) scanner.onDetached(a6400.name) }
        val map = scanner.install(ArtifactSource { files[it] }, null, release).toMap()
        assertEquals(false, map["success"])
        assertTrue(map["message"].toString(), map["message"].toString().contains("unplugged"))
        assertTrue(map["message"].toString().contains("Restart the camera"))
    }

    @Test
    fun scanOffersTheInstallOnlyWhenEverythingMatches() {
        val camera = FakeSonyCamera()
        val ready = CameraScanner(Host(camera, a6400), FakeClock(), artifactProblems = { emptyList() }).scan().toMap()
        assertEquals(true, ready["installReady"])
        val noFiles = CameraScanner(Host(FakeSonyCamera(), a6400), FakeClock()).scan().toMap()
        assertEquals(false, noFiles["installReady"])
        assertTrue((noFiles["installBlockers"] as List<*>).contains("Release files are not in this build"))
        val noDebugger = CameraScanner(Host(FakeSonyCamera(daemon = null), a6400), FakeClock(), artifactProblems = { emptyList() })
            .scan().toMap()
        assertEquals(false, noDebugger["installReady"])
    }
}

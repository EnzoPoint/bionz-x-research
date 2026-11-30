package com.bionz.looklab.mods

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/**
 * The phone's shell commands are the Mac's (camera_service.py, push() in
 * camera_debugger.py); MacParityTest checks them byte for byte against the
 * Mac's recorded frames. Here: the classes, and that nothing else passes.
 */
class ExecTemplatesTest {

    private val mod = ModFileName("MenuTouchFull.mod")

    @Test
    fun readOnlyAndWriteTemplates() {
        val readOnly = listOf(
            ExecCommand.CatUptime, ExecCommand.CatComm(152), ExecCommand.TestCore, ExecCommand.ListMods,
            ExecCommand.TailLoaderLog, ExecCommand.PollReload,
        )
        val writes = listOf(
            ExecCommand.MakeStage, ExecCommand.MountStage, ExecCommand.ChmodGuard, ExecCommand.Guard(GuardOp.CHECK),
            ExecCommand.Guard(GuardOp.INSTALL), ExecCommand.Guard(GuardOp.UPGRADE), ExecCommand.MoveCore,
            ExecCommand.MoveMod(mod), ExecCommand.RemoveGuard, ExecCommand.RemoveMod(mod), ExecCommand.RemoveReloadResult,
            ExecCommand.MoveReload,
            ExecCommand.WriteChunk(UploadPath.CORE_TMP, ByteArray(768) { it.toByte() }, true),
            ExecCommand.WriteChunk(UploadPath.RELOAD_PART, "MenuTouchFull.mod\n".toByteArray(), false),
            ExecCommand.WriteChunk(UploadPath.REQUEST, ByteArray(0), false),
        )
        for (c in readOnly) {
            assertEquals(c.text, ExecTemplates.Kind.READ_ONLY, ExecTemplates.recognize(c.text))
            assertTrue(c.readOnly)
        }
        for (c in writes) {
            assertEquals(c.text, ExecTemplates.Kind.WRITE, ExecTemplates.recognize(c.text))
            assertTrue(c.text.length < DebuggerProtocol.MAX_DATA)
        }
        assertEquals("echo -ne '' > /tmp_bt/mlv2.req", ExecCommand.WriteChunk(UploadPath.REQUEST, ByteArray(0), false).text)
        assertEquals("for f in /tmp_bt/mods/*.mod; do [ -f \"\$f\" ] && echo \"\$f\"; done", ExecCommand.ListMods.text)
    }

    @Test
    fun anythingElseIsRefused() {
        val refused = listOf(
            "id", "rm -rf /tmp_bt", "rm -f /tmp_bt/mlv2/core.bin", "cat /dev/mem", "cat /proc/self/maps",
            "dd if=/dev/nflasha5 of=/tmp_bt/x", "echo -ne '\\x41' > /setting/run_once.sh", "echo -ne '\\x41' > /tmp/x",
            "echo -ne '\\x41' > /etc/ld.so.preload", "echo -ne '\\x41' > /tmp_bt/mods/../../setting/x.mod.part",
            "echo -ne 'A' > /tmp_bt/mlv2_guard", "echo -ne '\\x41' > /tmp_bt/mlv2_guard; telnetd",
            "/tmp_bt/mlv2_guard uninstall /tmp_bt/mlv2.req; echo GUARD_EXIT=\$?",
            "mv -f /tmp_bt/mods/.A.mod.part /tmp_bt/mods/B.mod", "chmod 777 /tmp_bt/mlv2_guard",
            "bk.elf w 00e70000 1", "mount -t tmpfs tmpfs /setting", "cat /proc/0/comm", "",
        )
        for (text in refused) assertNull(text, ExecTemplates.recognize(text))
        try {
            ModFileName("../x.mod")
            fail("bad name accepted")
        } catch (_: IllegalArgumentException) {
        }
    }

    private fun exec(c: ExecCommand) = DebuggerProtocol.encodeExec(1, c)

    @Test
    fun theUsbGateFollowsTheSession() {
        val stage = exec(ExecCommand.MakeStage)
        val uptime = exec(ExecCommand.CatUptime)
        val allow = MemAllowList()
        // Read-only sessions: no EXEC at all.
        for (frame in listOf(stage, uptime)) {
            try {
                CommandGate.admit(MscCommands.DEBUGGER, frame, 0)
                fail("EXEC admitted in a read-only session")
            } catch (_: NotImplementedInThisStep) {
            }
        }
        // Scan: the Mac's read-only commands only.
        assertEquals("debugger_exec_request", CommandGate.admit(MscCommands.DEBUGGER, uptime, 0, GateSession.scan(allow)))
        try {
            CommandGate.admit(MscCommands.DEBUGGER, stage, 0, GateSession.scan(allow))
            fail("write admitted in a scan")
        } catch (_: NotImplementedInThisStep) {
        }
        // Install: both.
        assertEquals("debugger_exec_request", CommandGate.admit(MscCommands.DEBUGGER, stage, 0, GateSession.install(allow)))
        // MEM only on the allow-list.
        val mem = DebuggerProtocol.encodeMemory(2, 152, 0x15B30654L, 16)
        try {
            CommandGate.admit(MscCommands.DEBUGGER, mem, 0, GateSession.scan(allow))
            fail("MEM outside the allow-list admitted")
        } catch (_: NotImplementedInThisStep) {
        }
        allow.allow(152, 0x15B30654L, 16)
        assertEquals("debugger_memory_read", CommandGate.admit(MscCommands.DEBUGGER, mem, 0, GateSession.scan(allow)))
        val longer = DebuggerProtocol.encodeMemory(3, 152, 0x15B30654L, 4064)
        try {
            CommandGate.admit(MscCommands.DEBUGGER, longer, 0, GateSession.scan(allow))
            fail("a larger MEM read admitted")
        } catch (_: NotImplementedInThisStep) {
        }
        // A hand-built EXEC frame with any other command, in any session.
        val rogue = stage.copyOf()
        val evil = "rm -rf /tmp_bt".toByteArray()
        java.nio.ByteBuffer.wrap(rogue).order(java.nio.ByteOrder.LITTLE_ENDIAN).putInt(16, evil.size)
        rogue.fill(0, 32, 4096)
        evil.copyInto(rogue, 32)
        try {
            CommandGate.admit(MscCommands.DEBUGGER, rogue, 0, GateSession.install(allow))
            fail("non-template EXEC admitted")
        } catch (_: NotImplementedInThisStep) {
        }
        // STOP and RECOVER stay out everywhere.
        for (op in listOf(9, 255)) {
            val frame = DebuggerProtocol.encode(ReadOnlyOp.INFO, 1).also { it[6] = op.toByte(); it[7] = (op shr 8).toByte() }
            try {
                CommandGate.admit(MscCommands.DEBUGGER, frame, 0, GateSession.install(allow))
                fail("op $op admitted")
            } catch (_: NotImplementedInThisStep) {
            }
        }
    }

    @Test
    fun onlyTheUpdatersInitAndQueryVersion() {
        val c = MscCommands
        // PMCA PacketHeader for INIT (0x1) and QUERY_VERSION (0x20), as in identity_scsi.json.
        assertEquals("0000000000010100000000000000000000000000000000000000000000000000", c.UPDATER_INIT.hex())
        assertEquals("0000000000012000000000000000000000000000000000000000000000000000", c.UPDATER_QUERY_VERSION.hex())
        assertEquals("sony_updater_request", CommandGate.admit(c.UPDATER, c.UPDATER_INIT, 0))
        assertEquals("sony_updater_reply", CommandGate.admit(c.UPDATER, null, 512))
        for (command in listOf(0x10, 0x30, 0x40, 0x100, 0x200)) {
            val packet = c.UPDATER_INIT.copyOf().also { it[6] = command.toByte(); it[7] = (command shr 8).toByte() }
            try {
                CommandGate.admit(c.UPDATER, packet, 0)
                fail("updater command $command admitted")
            } catch (_: NotImplementedInThisStep) {
            }
        }
        assertEquals("scsi_inquiry", CommandGate.admit(c.inquiry(5), null, 5))
        assertEquals("scsi_inquiry", CommandGate.admit(c.inquiry(36), null, 36))
    }
}

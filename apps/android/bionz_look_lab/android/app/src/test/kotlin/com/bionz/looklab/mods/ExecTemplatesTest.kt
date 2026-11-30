package com.bionz.looklab.mods

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/**
 * The install's only commands. Expected strings come from the Mac's code:
 *
 *   'echo -ne ' + shlex.quote(escaped) + ' > ' + shlex.quote(path)  # push()
 *   f"mv -f {shlex.quote(part)} {shlex.quote(dst)}"                 # sync
 */
class ExecTemplatesTest {

    private val mod = ModFileName("MenuTouchFull.mod")

    @Test
    fun templatesMatchTheMacByteForByte() {
        val elf = byteArrayOf(0x7F, 0x45, 0x4C, 0x46)
        assertEquals("echo -ne '\\x7f\\x45\\x4c\\x46' > /tmp_bt/mlv2_guard", ExecCommand.WriteChunk(UploadPath.GUARD, elf, false).text)
        assertEquals(
            "echo -ne '\\x7f\\x45\\x4c\\x46' >> /tmp_bt/mods/.MenuTouchFull.mod.part",
            ExecCommand.WriteChunk(UploadPath.modPart(mod), elf, true).text,
        )
        assertEquals("mv -f /tmp_bt/mods/.MenuTouchFull.mod.part /tmp_bt/mods/MenuTouchFull.mod", ExecCommand.MoveMod(mod).text)
        assertEquals("mkdir -p /tmp_bt/mlv2 /tmp_bt/mods 2>/dev/null && echo OK", ExecCommand.MakeStage.text)
        assertEquals("chmod 700 /tmp_bt/mlv2_guard", ExecCommand.ChmodGuard.text)
        assertEquals("/tmp_bt/mlv2_guard check /tmp_bt/mlv2.req; echo GUARD_EXIT=\$?", ExecCommand.Guard(GuardOp.CHECK).text)
        assertEquals("/tmp_bt/mlv2_guard install /tmp_bt/mlv2.req; echo GUARD_EXIT=\$?", ExecCommand.Guard(GuardOp.INSTALL).text)
        assertEquals("mv -f /tmp_bt/mlv2/core.bin.tmp /tmp_bt/mlv2/core.bin", ExecCommand.MoveCore.text)
        assertEquals("rm -f /tmp_bt/mlv2_guard /tmp_bt/mlv2.req", ExecCommand.RemoveGuard.text)
        assertEquals("echo -ne '' > /tmp_bt/mlv2.req", ExecCommand.WriteChunk(UploadPath.REQUEST, ByteArray(0), false).text)
    }

    @Test
    fun everyTemplateIsRecognizedAndFitsOneFrame() {
        val all = listOf(
            ExecCommand.MakeStage, ExecCommand.ChmodGuard, ExecCommand.Guard(GuardOp.CHECK),
            ExecCommand.Guard(GuardOp.INSTALL), ExecCommand.MoveCore, ExecCommand.MoveMod(mod),
            ExecCommand.RemoveGuard, ExecCommand.RemoveCoreTmp, ExecCommand.RemoveModPart(mod),
            ExecCommand.WriteChunk(UploadPath.CORE_TMP, ByteArray(768) { it.toByte() }, true),
        )
        for (c in all) {
            assertTrue(c.text, ExecTemplates.recognize(c.text))
            assertTrue(DebuggerProtocol.isInstallRequest(DebuggerProtocol.encodeExec(1, c)))
            assertTrue(c.text.length < DebuggerProtocol.MAX_DATA)
        }
    }

    @Test
    fun anythingElseIsRefused() {
        val refused = listOf(
            "id",
            "rm -rf /tmp_bt",
            "rm -f /tmp_bt/mlv2/core.bin",
            "mount -t tmpfs -o size=4096k tmpfs /tmp_bt",
            "cat /dev/mem",
            "dd if=/dev/nflasha5 of=/tmp_bt/x",
            "echo -ne '\\x41' > /setting/run_once.sh",
            "echo -ne '\\x41' > /tmp/x",
            "echo -ne '\\x41' > /etc/ld.so.preload",
            "echo -ne '\\x41' > /tmp_bt/mods/../../setting/x.mod.part",
            "echo -ne 'A' > /tmp_bt/mlv2_guard",
            "echo -ne '\\x41' > /tmp_bt/mlv2_guard; telnetd",
            "/tmp_bt/mlv2_guard upgrade /tmp_bt/mlv2.req; echo GUARD_EXIT=\$?",
            "/tmp_bt/mlv2_guard install /tmp_bt/other.req; echo GUARD_EXIT=\$?",
            "mv -f /tmp_bt/mods/.A.mod.part /tmp_bt/mods/B.mod",
            "chmod 777 /tmp_bt/mlv2_guard",
            "bk.elf w 00e70000 1",
            "",
        )
        for (text in refused) assertFalse(text, ExecTemplates.recognize(text))
        try {
            ModFileName("../x.mod")
            fail("bad name accepted")
        } catch (_: IllegalArgumentException) {
        }
        try {
            ExecCommand.WriteChunk(UploadPath.GUARD, ByteArray(769), false)
            fail("oversized chunk accepted")
        } catch (_: IllegalArgumentException) {
        }
    }

    @Test
    fun theUsbGateAdmitsExecOnlyInAWriteSessionAndOnlyTemplates() {
        val stage = DebuggerProtocol.encodeExec(1, ExecCommand.MakeStage)
        // A scan session never sends EXEC.
        try {
            CommandGate.admit(MscCommands.DEBUGGER, stage, 0)
            fail("EXEC admitted in a read-only session")
        } catch (_: NotImplementedInThisStep) {
        }
        assertEquals("debugger_exec_request", CommandGate.admit(MscCommands.DEBUGGER, stage, 0, allowWrites = true))
        // A hand-built EXEC frame with any other command is refused even for writing.
        val rogue = stage.copyOf()
        val evil = "rm -rf /tmp_bt".toByteArray()
        java.nio.ByteBuffer.wrap(rogue).order(java.nio.ByteOrder.LITTLE_ENDIAN).putInt(16, evil.size)
        rogue.fill(0, 32, 4096)
        evil.copyInto(rogue, 32)
        try {
            CommandGate.admit(MscCommands.DEBUGGER, rogue, 0, allowWrites = true)
            fail("non-template EXEC admitted")
        } catch (_: NotImplementedInThisStep) {
        }
        // MEM, STOP and RECOVER stay refused in every session.
        for (op in listOf(4, 9, 255)) {
            val frame = DebuggerProtocol.encode(ReadOnlyOp.INFO, 1).also { it[6] = op.toByte(); it[7] = (op shr 8).toByte() }
            try {
                CommandGate.admit(MscCommands.DEBUGGER, frame, 0, allowWrites = true)
                fail("op $op admitted")
            } catch (_: NotImplementedInThisStep) {
            }
        }
    }
}

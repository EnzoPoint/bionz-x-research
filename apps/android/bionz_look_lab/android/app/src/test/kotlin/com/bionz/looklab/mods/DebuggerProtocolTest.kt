package com.bionz.looklab.mods

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.security.MessageDigest

/**
 * Byte vectors produced by tools/camera_debugger.py itself (encode/decode and
 * HEADER), with no USB involved:
 *
 *   import hashlib, struct, sys; sys.path.insert(0, '.')
 *   from tools.camera_debugger import *
 *   hashlib.sha256(encode(OP_INFO, 1)).hexdigest()
 *   encode(OP_READ, 4, b'/proc/uptime', 0, MAX_DATA)[:48].hex()
 *   HEADER.pack(MAGIC, 1, OP_PS, 2, 0, 18, 1, 7, 9) + b'1 init\n1793 im.elf'
 *   encode(OP_EXEC, 1, b'id')[:34].hex()   # frames this step must never send
 */
class DebuggerProtocolTest {

    private fun sha256(bytes: ByteArray) =
        MessageDigest.getInstance("SHA-256").digest(bytes).hex()

    private fun unhex(s: String) = ByteArray(s.length / 2) { s.substring(it * 2, it * 2 + 2).toInt(16).toByte() }

    private fun frame(headHex: String) = unhex(headHex).copyOf(DebuggerProtocol.FRAME_SIZE)

    @Test
    fun constantsMatchPython() {
        assertEquals(0x44343641, DebuggerProtocol.MAGIC)
        assertEquals(32, DebuggerProtocol.HEADER_SIZE)
        assertEquals(4096, DebuggerProtocol.FRAME_SIZE)
        assertEquals(4064, DebuggerProtocol.MAX_DATA)
        assertEquals(0x23, DebuggerProtocol.FEATURE)
        assertEquals(listOf(1, 2, 6, 8), ReadOnlyOp.entries.map { it.code })
    }

    @Test
    fun encodeMatchesPythonByteForByte() {
        val info = DebuggerProtocol.encode(ReadOnlyOp.INFO, 1)
        assertEquals("4136344401000100010000000000000000000000000000000000000000000000", info.copyOf(32).hex())
        assertEquals("fa080ce2054cad07f9cb64a3c0e7594dc419876ec6e15b1c371bee7727a9f1dc", sha256(info))
        assertEquals(
            "4a3930cc33dade328e801c7a29c1c671279af7921eca3c9d6c6cc8bf6abcc1e7",
            sha256(DebuggerProtocol.encode(ReadOnlyOp.PS, 2)),
        )
        assertEquals(
            "3ed8087ee9c85ca54a24342fb9f3562f97e6cc7711b83054380e36553d8749f2",
            sha256(DebuggerProtocol.encode(ReadOnlyOp.USB_STATE, 3)),
        )
        val read = DebuggerProtocol.encode(ReadOnlyOp.READ, 4, "/proc/uptime".toByteArray(), 0, 4064)
        assertEquals(
            "413634440100020004000000000000000c0000000000000000000000e00f00002f70726f632f757074696d6500000000",
            read.copyOf(48).hex(),
        )
        assertEquals("3501e59775f53d8b01f49b872009290ddf2de66414e96d5238514f5605ca667b", sha256(read))
        val high = DebuggerProtocol.encode(ReadOnlyOp.READ, 0xFFFFFFFEL, "/proc/1793/comm".toByteArray(), 4064, 1)
        assertEquals("ab3ded82012b3abe2fefcc2dd76b2604df751756b82f11661fb88a2b7c052632", sha256(high))
    }

    @Test
    fun decodeMatchesPython() {
        val ps = frame("41363444010006000200000000000000120000000100000007000000090000003120696e69740a3137393320696d2e656c66")
        val reply = DebuggerProtocol.decode(ps, ReadOnlyOp.PS, 2)
        assertEquals(0, reply.status)
        assertEquals(1, reply.flags)
        assertTrue(reply.truncated)
        assertEquals("1 init\n1793 im.elf", reply.text())
        assertEquals(7L, reply.arg0)
        assertEquals(9L, reply.arg1)

        val enoent = frame("413634440100020005000000feffffff00000000000000000000000000000000")
        assertEquals(-2, DebuggerProtocol.decode(enoent, ReadOnlyOp.READ, 5).status)
    }

    @Test
    fun decodeRejectsStaleMismatchedAndOversizedReplies() {
        val good = DebuggerProtocol.encode(ReadOnlyOp.INFO, 1)
        val cases = listOf(
            good.copyOf(4095),
            DebuggerProtocol.encode(ReadOnlyOp.INFO, 2), // stale id
            DebuggerProtocol.encode(ReadOnlyOp.PS, 1), // other op
            good.copyOf().also { it[0] = 0 }, // magic
            good.copyOf().also { it[4] = 2 }, // version
            good.copyOf().also { it[17] = 0x10 }, // length 4096 > MAX_DATA
            good.copyOf().also { it[20] = 4 }, // unknown flag
        )
        for (raw in cases) {
            try {
                DebuggerProtocol.decode(raw, ReadOnlyOp.INFO, 1)
                fail("accepted a bad reply")
            } catch (_: DebuggerProtocolException) {
            }
        }
    }

    @Test
    fun encodeChecksWireRanges() {
        assertEquals(4096, DebuggerProtocol.encode(ReadOnlyOp.READ, 1, ByteArray(4064)).size)
        for (bad in listOf<() -> Unit>(
            { DebuggerProtocol.encode(ReadOnlyOp.READ, 1, ByteArray(4065)) },
            { DebuggerProtocol.encode(ReadOnlyOp.INFO, 0x1_0000_0000L) },
            { DebuggerProtocol.encode(ReadOnlyOp.INFO, 1, arg0 = -1) },
        )) {
            try {
                bad()
                fail("accepted an out-of-range field")
            } catch (_: IllegalArgumentException) {
            }
        }
    }

    @Test
    fun onlyReadOnlyRequestsPassTheFrameCheck() {
        for (op in ReadOnlyOp.entries) {
            assertTrue(DebuggerProtocol.isReadOnlyRequest(DebuggerProtocol.encode(op, 9)))
        }
        // Python-built frames for EXEC "id", MEM, STOP, RECOVER and RING_DUMP.
        val refused = listOf(
            "41363444010003000100000000000000020000000000000000000000000000006964",
            "413634440100040001000000000000000400000000000000950000000010000004000000",
            "413634440100ff00010000000000000000000000000000000000000000000000",
            "4136344401000900010000000000000000000000000000000000000056434552",
            "4136344401000b000100000000000000000000000000000000000000e00f0000",
        )
        for (hex in refused) assertFalse(hex, DebuggerProtocol.isReadOnlyRequest(frame(hex)))
        val flagged = DebuggerProtocol.encode(ReadOnlyOp.INFO, 1).also { it[20] = 1 }
        assertFalse(DebuggerProtocol.isReadOnlyRequest(flagged))
        assertFalse(DebuggerProtocol.isReadOnlyRequest(ByteArray(4095)))
    }

    private fun reply(op: Int, id: Long, data: ByteArray = ByteArray(0), status: Int = 0, flags: Int = 0): ByteArray {
        val raw = DebuggerProtocol.encode(ReadOnlyOp.fromCode(op)!!, id, data)
        java.nio.ByteBuffer.wrap(raw).order(java.nio.ByteOrder.LITTLE_ENDIAN).putInt(12, status).putInt(20, flags)
        return raw
    }

    private fun header(frame: ByteArray) = java.nio.ByteBuffer.wrap(frame).order(java.nio.ByteOrder.LITTLE_ENDIAN)

    @Test
    fun clientCountsRequestIdsAndRaisesNegativeStatus() {
        val ids = mutableListOf<Long>()
        val client = DebuggerClient({ raw ->
            val h = header(raw)
            val id = h.getInt(8).toLong()
            ids += id
            reply(h.getShort(6).toInt(), id, status = if (id == 2L) -13 else 0)
        })
        client.info()
        try {
            client.info()
            fail("negative status accepted")
        } catch (e: DebuggerStatusException) {
            assertEquals(-13, e.status)
        }
        client.processes()
        assertEquals(listOf(1L, 2L, 3L), ids)
    }

    @Test
    fun readAllAdvancesOffsetsAndReportsTruncation() {
        val source = ByteArray(4064 + 19) { 'x'.code.toByte() }
        val offsets = mutableListOf<Long>()
        val client = DebuggerClient({ raw ->
            val h = header(raw)
            val length = h.getInt(16)
            assertEquals(ReadablePaths.MOD_LOADER_LOG, String(raw, 32, length))
            val offset = h.getInt(24).toLong()
            val size = h.getInt(28)
            offsets += offset
            val from = minOf(offset.toInt(), source.size)
            reply(2, h.getInt(8).toLong(), source.copyOfRange(from, minOf(source.size, from + minOf(size, 127))))
        })
        val (all, longer) = client.readAll(ReadablePaths.MOD_LOADER_LOG, 64 * 1024)
        assertArrayEquals(source, all)
        assertFalse(longer)
        assertEquals(source.size.toLong(), offsets.last())

        val (part, cut) = client.readAll(ReadablePaths.MOD_LOADER_LOG, 100)
        assertEquals(100, part.size)
        assertTrue(cut)
    }

    @Test
    fun aReadOnlyClientRefusesExecPushAndMemory() {
        var calls = 0
        val client = DebuggerClient({ calls++; ByteArray(0) })
        val attempts = listOf<() -> Unit>(
            { client.exec(ExecCommand.MakeStage) },
            { client.push(UploadPath.GUARD, byteArrayOf(1)) },
            { client.memory(149, 0x1000, 4) },
            { client.recover() },
            { client.stop() },
            { RefusedOps.refuse(11) },
        )
        for (attempt in attempts) {
            try {
                attempt()
                fail("a refused operation ran")
            } catch (e: NotImplementedInThisStep) {
                assertTrue(e.message!!.startsWith("Not implemented in this read-only step"))
            }
        }
        assertEquals("no frame may reach the transport", 0, calls)
        assertEquals(setOf(3, 4, 7, 9, 10, 11, 12, 13, 255), RefusedOps.reasons.keys)
    }

    @Test
    fun readPathsAreAllowlisted() {
        val allowed = listOf(
            "/proc/uptime", "/proc/mounts", "/proc/152/comm", "/proc/152/maps",
            "/tmp_bt/mlv2/core.bin", "/tmp_bt/mods/mod_loader.log", "/tmp_bt/mods/MenuTouchFull.mod",
            // Upload read-back (install sessions).
            "/tmp_bt/mlv2_guard", "/tmp_bt/mlv2.req", "/tmp_bt/mlv2/core.bin.tmp", "/tmp_bt/mods/.MenuTouchFull.mod.part",
        )
        for (ok in allowed) {
            assertTrue(ok, ReadablePaths.isAllowed(ok))
            ReadablePaths.check(ok)
        }
        val refused = listOf(
            "/dev/stream", "/dev/mem", "/dev/nflasha5", "/proc/self/maps", "/proc/0/comm", "/proc/152/mem",
            "/proc/152/environ", "/setting/a6400_usb_debugd.log", "/etc/ld.so.preload", "/tmp/x",
            "/tmp_bt/mods/x.bin", "/tmp_bt/mods/.x.bin.part", "/tmp_bt/mlv2/receipt",
            "/tmp_bt/mods/" + "a".repeat(44) + ".mod",
        )
        var calls = 0
        val client = DebuggerClient({ calls++; ByteArray(0) })
        for (path in refused) {
            try {
                client.read(path)
                fail("read of $path allowed")
            } catch (_: NotImplementedInThisStep) {
            }
        }
        for (path in listOf("relative", "/tmp_bt/../dev/mem", "/a\u0000b", "/" + "a".repeat(511))) {
            try {
                client.read(path)
                fail("bad path $path allowed")
            } catch (_: IllegalArgumentException) {
            }
        }
        assertEquals(0, calls)
    }

    @Test
    fun readsTheLoaderLog() {
        val log = "core_init 00000002\ncore_load edb08afb\nmod_on 07e1d001\nmod_on 07e2a001\n" +
            "mod_off 07e2a001\nauto_on 00000000\ntgl_err 00000002\n"
        val parsed = DebuggerText.parseLoaderLog(log)
        assertTrue(parsed.coreLoaded)
        assertEquals(1, parsed.modsOn)
        assertEquals(listOf("tgl_err 00000002"), parsed.problems)
        val empty = DebuggerText.parseLoaderLog("line 1\nline 2\n")
        assertFalse(empty.coreLoaded)
        assertEquals(0, empty.modsOn)
    }

    @Test
    fun parsesInfoAndFindsImElfLikeCameraService() {
        val info = DebuggerText.parseInfo(
            "A6400_USB_DEBUG_V1\nprotocol=2\npid=1793\nuid=0\nfeature=0x23\nops=info,read\n",
        )
        assertEquals("A6400_USB_DEBUG_V1", info.banner)
        assertEquals(2, info.protocol)
        assertEquals(1793, info.pid)
        assertEquals("A6400_USB_DEBUG_V1, protocol 2", info.version)
        assertEquals(1, DebuggerText.parseInfo("A6400_USB_DEBUG_V1\npid=1\n").protocol)

        assertEquals(DebuggerText.ImElf.Found(812), DebuggerText.findImElf("1 init\n812 im.elf\n813 im.elf.x\n"))
        assertEquals(DebuggerText.ImElf.Missing, DebuggerText.findImElf("1 init\n2 kthreadd\n"))
        assertEquals(DebuggerText.ImElf.Several(listOf(5, 6)), DebuggerText.findImElf("5 im.elf\n6 im.elf\n"))
        assertEquals("c\nd", DebuggerText.tail("a\nb\n\nc\nd\n", 2))
    }
}

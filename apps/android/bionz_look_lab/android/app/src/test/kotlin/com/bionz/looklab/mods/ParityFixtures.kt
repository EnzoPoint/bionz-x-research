package com.bionz.looklab.mods

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Fixtures written by tool/gen_mod_manager_parity.py from the Mac Mod Manager's
 * own code (src/test/resources/parity/). Requests and replies are 4096-byte
 * frames trimmed to header + payload.
 */
object ParityFixtures {

    fun load(name: String): Map<String, Any?> {
        val text = ParityFixtures::class.java.classLoader!!.getResource("parity/$name")!!.readText()
        return PyJson.loads(text).asMap()
    }

    fun list(name: String): List<Map<String, Any?>> {
        val text = ParityFixtures::class.java.classLoader!!.getResource("parity/$name")!!.readText()
        return PyJson.loads(text).asList().map { it.asMap() }
    }

    val inputs: Map<String, Any?> by lazy { load("inputs.json") }

    fun build(): Mlv2BuildFiles {
        val b = inputs["build"].asMap()
        fun f(n: String) = (b[n] as String).unhex()
        return Mlv2BuildFiles(f("core.bin"), f("mlv2.req"), f("mlv2_guard_arm"), f("build.json"), "PHONE-BUILD")
    }

    fun pad(trimmed: ByteArray): ByteArray = trimmed.copyOf(DebuggerProtocol.FRAME_SIZE)

    fun trim(frame: ByteArray): ByteArray {
        val length = ByteBuffer.wrap(frame).order(ByteOrder.LITTLE_ENDIAN).getInt(16)
        return frame.copyOf(DebuggerProtocol.HEADER_SIZE + length)
    }

    /** The files the phone's own checks READ on a fixture's camera ([PhoneChecks]); null: not there. */
    fun phoneReads(f: Map<String, Any?>): Map<String, ByteArray?> =
        f["phone_reads"].asMap().mapValues { (it.value as String?)?.unhex() }

    /**
     * The daemon's answer to a READ of one of [files] (the phone's own checks,
     * which the Mac never sends), or null when [request] is something else.
     */
    fun phoneRead(request: ByteArray, files: Map<String, ByteArray?>): ByteArray? {
        val b = ByteBuffer.wrap(request).order(ByteOrder.LITTLE_ENDIAN)
        if (b.getShort(6).toInt() != 2) return null
        val length = b.getInt(16)
        val path = String(request, DebuggerProtocol.HEADER_SIZE, length, Charsets.UTF_8)
        if (path !in files) return null
        val id = b.getInt(8)
        val offset = b.getInt(24)
        val size = b.getInt(28)
        val data = files[path]
        val reply = ByteBuffer.allocate(DebuggerProtocol.FRAME_SIZE).order(ByteOrder.LITTLE_ENDIAN)
        reply.putInt(DebuggerProtocol.MAGIC).putShort(1).putShort(2).putInt(id)
        if (data == null) {
            reply.putInt(-2).putInt(0).putInt(0).putInt(0).putInt(0)
        } else {
            val slice = data.copyOfRange(minOf(offset, data.size), minOf(data.size, offset + size))
            reply.putInt(0).putInt(slice.size).putInt(0).putInt(0).putInt(0).put(slice)
        }
        return reply.array()
    }

    /** A debugger exchange that requires each request to equal the Mac's, byte for byte. */
    class FrameReplay(frames: List<Any?>) : (ByteArray) -> ByteArray {
        private val expected = frames.map { it.asMap() }.map { (it["req"] as String).unhex() to (it["rep"] as String).unhex() }
        var index = 0
            private set

        override fun invoke(request: ByteArray): ByteArray {
            assertTrue("more requests than the Mac sent (#$index)", index < expected.size)
            val (req, rep) = expected[index]
            assertEquals("request #$index", req.hex(), trim(request).hex())
            assertArrayEquals("request #$index is zero padded", pad(req), request)
            index++
            return pad(rep)
        }

        fun assertDone() = assertEquals("every request the Mac sent", expected.size, index)
    }

    /** One SCSI command the Mac's PMCA sent: CDB, data out, read size, reply data. */
    class ScsiStep(val cdb: ByteArray, val out: ByteArray?, val read: Int, val reply: ByteArray?)

    fun scsiSteps(commands: List<Any?>): List<ScsiStep> = commands.map { it.asMap() }.map {
        ScsiStep((it["cdb"] as String).unhex(), (it["out"] as String?)?.unhex(), (it["read"] as Number).toInt(), (it["reply"] as String?)?.unhex())
    }

    /** Debugger frames as the SCSI commands NativeExchange sends for them. */
    fun debuggerSteps(frames: List<Any?>): List<ScsiStep> = frames.map { it.asMap() }.flatMap {
        listOf(
            ScsiStep(MscCommands.DEBUGGER, pad((it["req"] as String).unhex()), 0, null),
            ScsiStep(MscCommands.DEBUGGER, null, DebuggerProtocol.FRAME_SIZE, pad((it["rep"] as String).unhex())),
        )
    }

    /**
     * A camera at the Bulk-Only level that requires each command block, data
     * out and read size to be the Mac's, and answers with the Mac's replies.
     * The phone's own READs of [phoneFiles] (never sent by the Mac) are
     * answered on the side and counted in [phoneReads], without consuming a
     * Mac step.
     */
    class ScsiReplay(private val steps: List<ScsiStep>, private val phoneFiles: Map<String, ByteArray?> = emptyMap()) : UsbLink {
        var index = 0
            private set
        private var tag = 0
        private var pendingIn: ByteArray? = null
        private var phase = 0 // 0 CBW, 1 data out, 2 data in, 3 CSW
        private var current: ScsiStep? = null
        var closed = false

        /** The phone-only READ requests seen, in order (path names). */
        val phoneReads = mutableListOf<String>()
        private var extraReply: ByteArray? = null
        private var extra = false

        override fun bulkOut(data: ByteArray, length: Int, timeoutMs: Int): Int {
            if (phase == 0) {
                val b = ByteBuffer.wrap(data, 0, length).order(ByteOrder.LITTLE_ENDIAN)
                assertEquals(31, length)
                assertEquals(MscBulkOnly.CBW_SIGNATURE, b.int)
                tag = b.int
                val transfer = b.int
                val flags = b.get().toInt() and 0xFF
                b.get()
                val cbLen = b.get().toInt()
                val cdb = data.copyOfRange(15, 15 + cbLen)
                val pending = extraReply
                if (pending != null && cdb.contentEquals(MscCommands.DEBUGGER) && flags and 0x80 != 0) {
                    // The reply to a phone-only READ.
                    extraReply = null
                    extra = true
                    pendingIn = pending
                    phase = 2
                    return length
                }
                val isFrameOut = cdb.contentEquals(MscCommands.DEBUGGER) && flags and 0x80 == 0 && transfer == DebuggerProtocol.FRAME_SIZE
                val step = steps.getOrNull(index)
                if (isFrameOut && (step == null || !step.cdb.contentEquals(cdb) || step.out == null)) {
                    // Not where the Mac sends a frame: only a phone-only READ may come here.
                    current = null
                    phase = 1
                    return length
                }
                assertTrue("more SCSI commands than the Mac sent (#$index: ${cdb.hex()})", step != null)
                step!!
                assertEquals("command #$index", step.cdb.hex(), cdb.hex())
                current = step
                phase = when {
                    transfer == 0 -> 3
                    flags and 0x80 != 0 -> {
                        assertEquals("read size #$index", step.read, transfer)
                        pendingIn = step.reply
                        2
                    }
                    else -> {
                        assertEquals("data out size #$index", step.out?.size, transfer)
                        1
                    }
                }
                return length
            }
            check(phase == 1)
            val out = data.copyOf(length)
            if (current?.out?.contentEquals(out) != true) {
                val reply = phoneRead(out, phoneFiles)
                if (reply != null) {
                    phoneReads += String(out, DebuggerProtocol.HEADER_SIZE, ByteBuffer.wrap(out).order(ByteOrder.LITTLE_ENDIAN).getInt(16))
                    extraReply = reply
                    extra = true
                    phase = 3
                    return length
                }
            }
            assertEquals("data out #$index", current?.out?.hex(), out.hex())
            phase = 3
            return length
        }

        override fun bulkIn(buffer: ByteArray, length: Int, timeoutMs: Int): Int {
            if (phase == 2) {
                val r = pendingIn ?: ByteArray(0)
                r.copyInto(buffer, 0, 0, minOf(length, r.size))
                phase = 3
                return minOf(length, r.size)
            }
            check(phase == 3)
            ByteBuffer.wrap(buffer).order(ByteOrder.LITTLE_ENDIAN).putInt(MscBulkOnly.CSW_SIGNATURE).putInt(tag).putInt(0).put(0)
            phase = 0
            if (extra) extra = false else index++
            return 13
        }

        override fun clearHalt(inEndpoint: Boolean) = true
        override fun close() {
            closed = true
        }

        fun assertDone() = assertEquals("every SCSI command the Mac sent", steps.size, index)
    }

    /** The phone bundle as the generator built the Mac's catalog. */
    class FixtureBundle(
        private val catalog: Map<String, Any?>,
        private val mods: List<ByteArray>,
        private val receipts: File?,
        private val selection: Map<String, Any?> = CameraScanner.TOUCH_MOD_SELECTION,
        /** The fixture's "phone_build": how the phone reads its build ([CameraBuild]). */
        private val probe: CameraBuild.Probe? = null,
        /** A target without Mod Loader v2 (the 6400A): its status instead of the synthetic build. */
        private val loader: Map<String, Any?>? = null,
        private val identity: Pair<String, String> = "ILCE-6400" to "2.00",
    ) : PhoneBundle {
        override fun catalog() = catalog
        override fun selection() = selection
        override fun mlv2Status() = loader ?: ParityFixtures.build().status()
        override fun build() = if (loader == null) ParityFixtures.build() else null
        override fun modBytes(item: Map<String, Any?>): ByteArray =
            mods.first { VerifiedArtifacts.sha256(it) == item["sha256"] }
        override fun receiptsDir() = receipts

        /** The identity check runs in the parity tests too: the fixtures' camera is ILCE-6400 2.00. */
        override fun expectedIdentity() = identity
        override fun buildProbe() = probe
        override fun targetId() = catalog["target_id"] as String?
    }

    /** The probe a fixture's "phone_build" describes: its fingerprint is that build. */
    fun probe(f: Map<String, Any?>): CameraBuild.Probe? = (f["phone_build"] as? Map<*, *>)?.let { b ->
        CameraBuild.Probe(mapOf(b["fingerprint"].toString().toLong(16) to b["build"].toString()))
    }

    fun mods(): List<ByteArray> = listOf("touch_mod", "touch_mod_v2", "rear_mod", "custom_mod", "sensor_mod").map { (inputs[it] as String).unhex() }

    /** Python json.dumps(indent=1) canonical form, to compare dicts. */
    fun canon(v: Any?): String = PyJson.dumps(v, 1)
}

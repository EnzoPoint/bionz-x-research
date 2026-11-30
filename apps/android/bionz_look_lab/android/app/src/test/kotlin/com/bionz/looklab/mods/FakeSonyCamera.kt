package com.bionz.looklab.mods

import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Time that only moves when the code under test sleeps or a test advances it. */
class FakeClock(var now: Long = 1_000) : Clock {
    val sleeps = mutableListOf<Long>()
    override fun nowMs(): Long = now
    override fun sleepMs(ms: Long) {
        sleeps += ms
        now += ms
    }
}

/** The camera-side debugger daemon, answering like dispatch() in a6400_usb_debugd.c. */
class FakeDaemon(
    /** Like the owner's v1 daemon (receipt of 29/11): no usb_state, ping or dmesg. */
    var info: String = "A6400_USB_DEBUG_V1\npid=1793\nuid=0\neuid=0\ngid=0\nfeature=0x23\n" +
        "ops=info,read,exec,vmem,processes,threads,exit\nexec_timeout_ms=5000\nmax_data=4064\n",
    var processes: String = "1 init\n412 syslogd\n1234 im.elf\n1793 a6400_usb_debugd\n",
    val files: MutableMap<String, ByteArray> = mutableMapOf(
        "/proc/1234/comm" to "im.elf\n".toByteArray(),
        "/proc/1234/maps" to MAPS.toByteArray(),
        "/proc/mounts" to MOUNTS.toByteArray(),
        "/proc/uptime" to "4242.17 3999.01\n".toByteArray(),
        "/tmp_bt/mlv2/core.bin" to ByteArray(200) { it.toByte() },
        "/tmp_bt/mods/mod_loader.log" to (1..30).joinToString("") { "line $it\n" }.toByteArray(),
    ),
) {
    /** Op codes received, in order. */
    val ops = mutableListOf<Int>()
    val paths = mutableListOf<String>()

    // A tiny camera shell for the install: only the allow-listed templates
    // can reach it (the USB gate refuses the rest), it records each one.
    val execs = mutableListOf<String>()
    var hooks = "stock"
    var tmpBtWritable = true
    var mountWorks = false
    var guardInstallOutput: String? = null
    var corruptUploadTo: String? = null
    /** A path `rm -f` reports removed but leaves in place. */
    var ignoreRemovalOf: String? = null
    var uptime = 4242.17
    val memReads = mutableListOf<Long>()

    /** Runs before each shell command is answered (the camera's own life during an install). */
    var onExec: (String) -> Unit = {}

    /** The mount fallback, when it works, shows in /proc/mounts as the camera's kernel lists it. */
    var mountShowsInProcMounts = true

    /** The three ILCE-6400 hooks at reference + view bias (-0x61000): stock or v2 bytes. */
    private fun hookBytes(address: Long, size: Int): ByteArray {
        val defs = Mlv2Layouts.ALL.getValue("ilce_6400").hooks
        val idx = defs.indexOfFirst { (it.second - 0x61000L) == address }
        if (idx < 0) return ByteArray(size)
        if (hooks != "v2") return STOCK[idx].copyOf(size)
        val entries = listOf(0x05662B01L, 0x05662B51L, 0x05662B61L)
        val branch = Mlv2Layouts.expectedBranches(entries, 0x27B8000L)[idx]
        return (branch + TAILS[idx]).copyOf(size)
    }

    fun handle(request: ByteArray): ByteArray {
        val q = ByteBuffer.wrap(request).order(ByteOrder.LITTLE_ENDIAN)
        val op = q.getShort(6).toInt() and 0xFFFF
        val id = q.getInt(8)
        val length = q.getInt(16)
        val arg0 = q.getInt(24)
        val arg1 = q.getInt(28)
        ops += op
        return when (op) {
            1 -> frame(op, id, info.toByteArray())
            6 -> frame(op, id, processes.toByteArray())
            2 -> {
                val path = String(request, 32, length)
                paths += path
                if (path == "/proc/uptime") {
                    val text = "%.2f 3999.01\n".format(java.util.Locale.US, uptime).toByteArray()
                    uptime += 0.5
                    return frame(op, id, text.copyOfRange(minOf(arg0, text.size), minOf(text.size, arg0 + arg1)))
                }
                val data = files[path] ?: return frame(op, id, status = -2)
                val from = minOf(arg0, data.size)
                frame(op, id, data.copyOfRange(from, minOf(data.size, from + arg1)))
            }
            3 -> exec(op, id, String(request, 32, length))
            4 -> {
                val size = ByteBuffer.wrap(request, 32, 4).order(ByteOrder.LITTLE_ENDIAN).int
                memReads += arg1.toLong() and 0xFFFFFFFFL
                frame(op, id, hookBytes(arg1.toLong() and 0xFFFFFFFFL, size))
            }
            13 -> frame(op, id, status = -38)
            else -> frame(op, id, status = -38) // ENOSYS, like the v1 daemon for unknown ops
        }
    }

    private fun exec(op: Int, id: Int, text: String): ByteArray {
        execs += text
        onExec(text)
        fun out(body: String, status: Int = 0) = frame(op, id, body.toByteArray(), status = status)
        val guardState = "STATE hooks=$hooks v1_build=-1 shim=${if (hooks == "v2") "shim" else "zero"}"
        val chunk = Regex("^echo -ne '((?:\\\\x[0-9a-f]{2})*)' (>|>>) (\\S+)$").matchEntire(text)
        return when {
            text == ExecCommand.CatUptime.text -> {
                val t = "%.2f 3999.01\n".format(java.util.Locale.US, uptime)
                uptime += 30.5
                out(t)
            }
            text.startsWith("cat /proc/") && text.endsWith("/comm") -> {
                val pid = text.removePrefix("cat /proc/").removeSuffix("/comm")
                out(processes.lines().firstOrNull { it.startsWith("$pid ") }?.substringAfter(' ')?.plus("\n") ?: "")
            }
            text == ExecCommand.TestCore.text -> if (ExecTemplates.CORE in files) out("YES\n") else out("", 1)
            text == ExecCommand.ListMods.text -> out(
                files.keys.filter { it.startsWith("/tmp_bt/mods/") && it.endsWith(".mod") && !it.substringAfterLast('/').startsWith(".") }
                    .sorted().joinToString("") { "$it\n" },
            )
            text == ExecCommand.TailLoaderLog.text -> out(
                files["/tmp_bt/mods/mod_loader.log"]?.toString(Charsets.UTF_8)?.lines()?.filter { it.isNotEmpty() }?.takeLast(20)
                    ?.joinToString("\n", postfix = "\n") ?: "",
            )
            text == ExecCommand.MakeStage.text -> if (tmpBtWritable) out("OK\n") else out("", 1)
            text == ExecCommand.MountStage.text -> if (mountWorks) {
                if (mountShowsInProcMounts) {
                    files["/proc/mounts"] = (files["/proc/mounts"] ?: ByteArray(0)) + "tmpfs /tmp_bt tmpfs rw,relatime,size=4096k 0 0\n".toByteArray()
                }
                out("OK\n")
            } else {
                out("", 1)
            }
            chunk != null -> {
                val hex = chunk.groupValues[1].split("\\x").filter { it.isNotEmpty() }
                var bytes = ByteArray(hex.size) { hex[it].toInt(16).toByte() }
                val path = chunk.groupValues[3]
                if (path == corruptUploadTo && bytes.isNotEmpty()) bytes = bytes.copyOf().also { it[0] = (it[0] + 1).toByte() }
                files[path] = if (chunk.groupValues[2] == ">>") (files[path] ?: ByteArray(0)) + bytes else bytes
                out("")
            }
            text == ExecCommand.ChmodGuard.text -> if (ExecTemplates.GUARD in files) out("") else out("chmod: not found\n", 1)
            text == ExecCommand.Guard(GuardOp.CHECK).text ->
                if (ExecTemplates.GUARD !in files) out("sh: not found\n", 127)
                else out("TARGET pid=1234\nFREEZE threads=21\n$guardState\nRESUME count=21 result=0\nMLV2_RESULT=0 changed=0\nGUARD_EXIT=0\n")
            text == ExecCommand.Guard(GuardOp.INSTALL).text -> {
                guardInstallOutput?.let { return out(it) }
                hooks = "v2"
                out("TARGET pid=1234\n$guardState\nINSTALLED shim=05662800\nMLV2_RESULT=0 changed=1\nGUARD_EXIT=0\n")
            }
            // Mod Loader answers a reload request only when the camera's MENU opens: never, unless a test says so.
            text == ExecCommand.PollReload.text -> out(
                (files[ExecTemplates.RELOAD_RESULT]?.toString(Charsets.UTF_8) ?: "") +
                    if (ExecTemplates.RELOAD_REQ in files) "PENDING\n" else "",
            )
            text.startsWith("mv -f ") -> {
                val (from, to) = text.removePrefix("mv -f ").split(" ")
                val data = files.remove(from) ?: return out("mv: can't rename\n", 1)
                files[to] = data
                out("")
            }
            text.startsWith("rm -f ") -> {
                text.removePrefix("rm -f ").split(" ").filter { it != ignoreRemovalOf }.forEach { files.remove(it) }
                out("")
            }
            else -> out("sh: unexpected\n", 127)
        }
    }

    companion object {
        val STOCK = listOf(
            "044600af51b100f5c23303f52b731960".unhex(),
            "2de9f04f9bb006af044607f120004ff0".unhex(),
            "00f5c23303f52c732de9f043".unhex(),
        )
        val TAILS = listOf("00bf00bf00bf00bf".unhex(), "00bf00bf00bf4ff0".unhex(), "2de9f043".unhex())

        /** Owner's camera on 29/11: view bias -0x61000, testcmd bias +0x27b8000. */
        val MAPS = "00008000-01e3c000 r-xp 00000000 1f:07 512 /usr/bin/im.elf\n" +
            "05660000-0566a000 rw-p 00000000 00:00 0\n" +
            "07e18000-07e2a000 r-xp 00000000 1f:07 640 /usr/lib/libtestcmd.so\n" +
            "07e2a000-07e2b000 rw-p 00012000 1f:07 640 /usr/lib/libtestcmd.so\n" +
            "15585000-15d70000 r-xp 00000000 1f:07 700 /usr/lib/viewUnified2.so\n" +
            "15d70000-15d90000 rw-p 007eb000 1f:07 700 /usr/lib/viewUnified2.so\n"
        val MOUNTS = "rootfs / rootfs rw 0 0\n/dev/nflasha7 / ext2 ro,relatime 0 0\n" +
            "tmpfs /tmp_bt tmpfs rw,relatime,size=1024k 0 0\n"

        fun frame(op: Int, id: Int, data: ByteArray = ByteArray(0), status: Int = 0, flags: Int = 0): ByteArray =
            ByteBuffer.allocate(DebuggerProtocol.FRAME_SIZE).order(ByteOrder.LITTLE_ENDIAN)
                .putInt(DebuggerProtocol.MAGIC).putShort(1).putShort(op.toShort()).putInt(id)
                .putInt(status).putInt(data.size).putInt(flags).putInt(0).putInt(0).put(data)
                .array()
    }
}

/**
 * A Sony camera in Mass Storage mode at the USB Bulk-Only level: CBW, data,
 * CSW, REQUEST SENSE, INQUIRY, Sony GetModelInfo (feature 1) and the debugger
 * feature 0x23. Every command block it receives is recorded.
 */
class FakeSonyCamera(
    var daemon: FakeDaemon? = FakeDaemon(),
    var model: String = "ILCE-6400",
    var inquiryProduct: String = "DSC",
) : UsbLink {
    val cdbs = mutableListOf<String>()
    val halts = mutableListOf<Boolean>()
    var closed = false

    // Fault injection.
    var busyDebuggerWrites = 0
    var busyDebuggerReads = 0
    var busyModelRequests = 0
    var busyModelReads = 0
    var stallNextDataIn = false
    var phaseError = false
    var tagSkew = 0
    var unplugged = false
    var noCard = false
    var modelReplyOverride: ByteArray? = null
    var onTransfer: () -> Unit = {}

    private enum class Phase { CBW, DATA_OUT, DATA_IN, CSW }

    private var phase = Phase.CBW
    private var tag = 0
    private var cdb = ByteArray(0)
    private var dataIn: ByteArray? = null
    private var status = 0
    private var sense = Sense.OK
    private var daemonReply: ByteArray? = null
    private var modelArmed = false
    private var updaterCommand = 0
    val updaterCommands = mutableListOf<Int>()
    var firmware = 0x0200

    /** PMCA SonyUpdaterCamera reply: header (responseId 1 = ERR_OK) + InitResponse or QueryVersionResponse. */
    private fun updaterReply(command: Int): ByteArray {
        val body = if (command == 1) {
            ByteBuffer.allocate(20).order(ByteOrder.LITTLE_ENDIAN).putInt(0x10000).putInt(0x10000).putInt(1000).array()
        } else {
            ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN).putShort((firmware and 0xFF).toShort()).putShort((firmware shr 8).toShort())
                .putShort((firmware and 0xFF).toShort()).putShort((firmware shr 8).toShort()).array()
        }
        return ByteBuffer.allocate(512).order(ByteOrder.LITTLE_ENDIAN).putInt(body.size).putShort(0x100).putShort(command.toShort())
            .putShort(1).putShort(0).put(ByteArray(20)).put(body).array()
    }

    override fun bulkOut(data: ByteArray, length: Int, timeoutMs: Int): Int {
        onTransfer()
        if (unplugged || closed) return -1
        return when (phase) {
            Phase.CBW -> {
                val b = ByteBuffer.wrap(data, 0, length).order(ByteOrder.LITTLE_ENDIAN)
                check(length == 31 && b.int == MscBulkOnly.CBW_SIGNATURE) { "bad CBW" }
                tag = b.int
                val transfer = b.int
                val flags = b.get().toInt() and 0xFF
                b.get() // LUN
                val cbLength = b.get().toInt()
                cdb = data.copyOfRange(15, 15 + cbLength)
                cdbs += cdb.hex()
                phase = when {
                    transfer == 0 -> Phase.CSW.also { commandNoData() }
                    flags and 0x80 != 0 -> Phase.DATA_IN.also { commandIn() }
                    else -> Phase.DATA_OUT
                }
                length
            }
            Phase.DATA_OUT -> {
                commandOut(data.copyOf(length))
                phase = Phase.CSW
                length
            }
            else -> error("OUT transfer during $phase")
        }
    }

    override fun bulkIn(buffer: ByteArray, length: Int, timeoutMs: Int): Int {
        onTransfer()
        if (unplugged || closed) return -1
        return when (phase) {
            Phase.DATA_IN -> {
                phase = Phase.CSW
                if (stallNextDataIn) {
                    stallNextDataIn = false
                    return -1
                }
                val data = dataIn ?: ByteArray(0)
                val n = minOf(length, data.size)
                data.copyInto(buffer, 0, 0, n)
                n
            }
            Phase.CSW -> {
                phase = Phase.CBW
                ByteBuffer.wrap(buffer).order(ByteOrder.LITTLE_ENDIAN)
                    .putInt(MscBulkOnly.CSW_SIGNATURE).putInt(tag + tagSkew).putInt(0)
                    .put(if (phaseError) 2 else status.toByte())
                13
            }
            else -> error("IN transfer during $phase")
        }
    }

    override fun clearHalt(inEndpoint: Boolean): Boolean {
        halts += inEndpoint
        return true
    }

    override fun close() {
        closed = true
    }

    private fun fail(with: Sense) {
        status = 1
        sense = with
        dataIn = null
    }

    private fun ok(data: ByteArray?) {
        status = 0
        dataIn = data
    }

    private fun commandNoData() {
        if (cdb.all { it.toInt() == 0 } && noCard) fail(Sense(0x2, 0x3A, 0x0)) else ok(null)
    }

    private fun feature(): Int = ByteBuffer.wrap(cdb, 1, 4).order(ByteOrder.LITTLE_ENDIAN).int

    private fun commandIn() {
        when (cdb[0].toInt() and 0xFF) {
            0x12 -> ok(inquiry().copyOf(cdb[4].toInt() and 0xFF))
            0x03 -> ok(ByteArray(18).also {
                it[0] = 0x70
                it[2] = sense.key.toByte()
                it[7] = 10
                it[12] = sense.asc.toByte()
                it[13] = sense.ascq.toByte()
            }).also { sense = Sense.OK }
            0x7A -> when (feature()) {
                1 -> when {
                    !modelArmed -> fail(Sense.ILLEGAL_COMMAND)
                    busyModelReads > 0 -> { busyModelReads--; fail(Sense.SONY_BUSY) }
                    else -> { modelArmed = false; ok(modelReplyOverride ?: modelReply(model)) }
                }
                DebuggerProtocol.FEATURE -> when {
                    daemon == null -> fail(Sense.ILLEGAL_COMMAND)
                    busyDebuggerReads > 0 -> { busyDebuggerReads--; fail(Sense.SONY_BUSY) }
                    else -> ok(daemonReply.also { daemonReply = null })
                }
                0 -> ok(updaterReply(updaterCommand))
                else -> fail(Sense.ILLEGAL_COMMAND)
            }
            else -> fail(Sense.ILLEGAL_COMMAND)
        }
    }

    private fun commandOut(data: ByteArray) {
        if (cdb[0].toInt() and 0xFF != 0x7A) return fail(Sense.ILLEGAL_COMMAND)
        when (feature()) {
            0 -> {
                updaterCommand = ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN).getShort(6).toInt()
                updaterCommands += updaterCommand
                ok(null)
            }
            1 -> if (busyModelRequests > 0) {
                busyModelRequests--
                fail(Sense.SONY_BUSY)
            } else {
                modelArmed = true
                ok(null)
            }
            DebuggerProtocol.FEATURE -> {
                val d = daemon ?: return fail(Sense.ILLEGAL_COMMAND)
                if (busyDebuggerWrites > 0) {
                    busyDebuggerWrites--
                    return fail(Sense.SONY_BUSY)
                }
                daemonReply = d.handle(data)
                ok(null)
            }
            else -> fail(Sense.ILLEGAL_COMMAND)
        }
    }

    private fun inquiry(): ByteArray = ByteArray(36).also {
        it[4] = 31
        "Sony    ".toByteArray().copyInto(it, 8)
        inquiryProduct.padEnd(16).toByteArray().copyInto(it, 16)
        "1.00".toByteArray().copyInto(it, 32)
    }

    companion object {
        const val SERIAL_HEX = "deadbeef"

        /** GetModelInfo reply: header(size, cmd 1, dir 1), plist, 4 bytes, model, code[5], serial[4]. */
        fun modelReply(model: String): ByteArray {
            val plist = "<plist/>".toByteArray()
            val payload = ByteBuffer.allocate(4 + plist.size + 4 + 1 + model.length + 5 + 4)
                .order(ByteOrder.LITTLE_ENDIAN)
                .putInt(plist.size).put(plist).putInt(0)
                .put(model.length.toByte()).put(model.toByteArray())
                .put(byteArrayOf(0x00, 0x32, 0x85.toByte(), 0x87.toByte(), 0x30))
                .put(byteArrayOf(0xDE.toByte(), 0xAD.toByte(), 0xBE.toByte(), 0xEF.toByte()))
                .array()
            return ByteBuffer.allocate(MscCommands.MODEL_INFO_SIZE).order(ByteOrder.LITTLE_ENDIAN)
                .putInt(payload.size).putShort(1).putShort(1).putLong(0).put(payload).array()
        }
    }
}

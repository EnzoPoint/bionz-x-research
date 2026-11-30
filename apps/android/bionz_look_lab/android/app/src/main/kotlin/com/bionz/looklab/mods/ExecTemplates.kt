package com.bionz.looklab.mods

/**
 * The only shell commands the phone can run on the camera: exactly the ones the
 * Mac Mod Manager sends (camera_service.py), with the same text byte for byte
 * (shlex.quote leaves these paths bare). Everything stays under /tmp_bt or
 * reads /proc. There is no free-form shell: a command is an [ExecCommand], and
 * the USB gate re-reads every EXEC frame with [ExecTemplates.recognize].
 *
 * Read-only ones (detection, camera_service.py:481-528 and the reload poll)
 * may run in a scan; the others only in an install session.
 */
sealed class ExecCommand(val text: String, val readOnly: Boolean) {

    // Read-only: _inspect_debugger_state(), _find_im_pid(), the reload poll.
    object CatUptime : ExecCommand("cat /proc/uptime", true)
    class CatComm(pid: Int) : ExecCommand("cat /proc/$pid/comm", true) {
        init {
            require(pid > 0) { "Invalid pid" }
        }
    }
    object TestCore : ExecCommand("test -f /tmp_bt/mlv2/core.bin && echo YES", true)
    object ListMods : ExecCommand("for f in /tmp_bt/mods/*.mod; do [ -f \"\$f\" ] && echo \"\$f\"; done", true)
    object TailLoaderLog : ExecCommand("tail -n 20 /tmp_bt/mods/mod_loader.log 2>/dev/null", true)
    object PollReload : ExecCommand(
        "cat ${ExecTemplates.RELOAD_RESULT} 2>/dev/null; test -f ${ExecTemplates.RELOAD_REQ} && echo PENDING",
        true,
    )

    // Writes, all under /tmp_bt: _sync_mlv2_and_mods() and camera_debugger.push().
    object MakeStage : ExecCommand("mkdir -p /tmp_bt/mlv2 /tmp_bt/mods 2>/dev/null && echo OK", false)

    /** The Mac's fallback when /tmp_bt is not writable: a 4 MiB RAM tmpfs (camera_service.py:1155-1159). */
    object MountStage : ExecCommand(
        "mount -t tmpfs -o size=4096k tmpfs /tmp_bt 2>/dev/null && mkdir -p /tmp_bt/mlv2 /tmp_bt/mods 2>/dev/null && echo OK",
        false,
    )

    /** One upload chunk, at most 768 bytes, as camera_debugger.push() writes it. */
    class WriteChunk(val path: UploadPath, chunk: ByteArray, append: Boolean) : ExecCommand(
        "echo -ne " + (if (chunk.isEmpty()) "''" else "'" + escape(chunk) + "'") +
            (if (append) " >> " else " > ") + path.path,
        false,
    ) {
        init {
            require(chunk.size <= ExecTemplates.CHUNK) { "Upload chunk larger than ${ExecTemplates.CHUNK} bytes" }
        }
    }

    object ChmodGuard : ExecCommand("chmod 700 ${ExecTemplates.GUARD}", false)
    class Guard(op: GuardOp) : ExecCommand("${ExecTemplates.GUARD} ${op.word} ${ExecTemplates.REQUEST}; echo GUARD_EXIT=\$?", false)
    object MoveCore : ExecCommand("mv -f ${ExecTemplates.CORE_TMP} ${ExecTemplates.CORE}", false)
    class MoveMod(name: ModFileName) : ExecCommand("mv -f ${name.partPath} ${name.path}", false)
    object RemoveGuard : ExecCommand("rm -f ${ExecTemplates.GUARD} ${ExecTemplates.REQUEST}", false)
    class RemoveMod(name: ModFileName) : ExecCommand("rm -f ${name.path}", false)
    object RemoveReloadResult : ExecCommand("rm -f ${ExecTemplates.RELOAD_RESULT}", false)
    object MoveReload : ExecCommand("mv -f ${ExecTemplates.RELOAD_REQ}.part ${ExecTemplates.RELOAD_REQ}", false)

    override fun toString(): String = if (this is WriteChunk) "echo -ne <chunk> to ${path.path}" else text

    companion object {
        fun escape(chunk: ByteArray): String =
            chunk.joinToString("") { "\\x%02x".format(it.toInt() and 0xFF) }
    }
}

/** The guard's operations, as the Mac uses them (stock -> install, v1 -> upgrade). */
enum class GuardOp(val word: String) { CHECK("check"), INSTALL("install"), UPGRADE("upgrade") }

/** A .mod file name as smod.validate_mod_filename() accepts it. */
class ModFileName(val name: String) {
    init {
        try {
            Smod.validateModFilename(name)
        } catch (e: SmodError) {
            throw IllegalArgumentException(e.message)
        }
    }

    val path: String get() = "/tmp_bt/mods/$name"
    val partPath: String get() = "/tmp_bt/mods/.$name.part"
}

/** Where uploads may go: the Mac's push() targets. */
class UploadPath private constructor(val path: String) {
    companion object {
        val GUARD = UploadPath(ExecTemplates.GUARD)
        val REQUEST = UploadPath(ExecTemplates.REQUEST)
        val CORE_TMP = UploadPath(ExecTemplates.CORE_TMP)
        val RELOAD_PART = UploadPath(ExecTemplates.RELOAD_REQ + ".part")
        fun modPart(name: ModFileName) = UploadPath(name.partPath)

        fun isUploadPath(path: String): Boolean =
            path == ExecTemplates.GUARD || path == ExecTemplates.REQUEST || path == ExecTemplates.CORE_TMP ||
                path == RELOAD_PART.path || MOD_PART.matches(path)

        private val MOD_PART = Regex("^/tmp_bt/mods/\\.[A-Za-z0-9][A-Za-z0-9._-]{0,42}\\.mod\\.part$")
    }
}

object ExecTemplates {
    const val GUARD = "/tmp_bt/mlv2_guard"
    const val REQUEST = "/tmp_bt/mlv2.req"
    const val CORE_TMP = "/tmp_bt/mlv2/core.bin.tmp"
    const val CORE = "/tmp_bt/mlv2/core.bin"
    const val RELOAD_REQ = "/tmp_bt/mlv2/reload"
    const val RELOAD_RESULT = "/tmp_bt/mlv2/reload.result"
    const val CHUNK = 768

    enum class Kind { READ_ONLY, WRITE }

    private const val NAME = "[A-Za-z0-9][A-Za-z0-9._-]{0,42}\\.mod"
    private val fixedReadOnly = setOf(
        ExecCommand.CatUptime.text, ExecCommand.TestCore.text, ExecCommand.ListMods.text,
        ExecCommand.TailLoaderLog.text, ExecCommand.PollReload.text,
    )
    private val fixedWrite = setOf(
        ExecCommand.MakeStage.text, ExecCommand.MountStage.text, ExecCommand.ChmodGuard.text,
        ExecCommand.MoveCore.text, ExecCommand.RemoveGuard.text, ExecCommand.RemoveReloadResult.text,
        ExecCommand.MoveReload.text,
    )
    private val catComm = Regex("^cat /proc/[1-9][0-9]{0,9}/comm$")
    private val upload = Regex(
        "^echo -ne (''|'(?:\\\\x[0-9a-f]{2}){1,$CHUNK}') (>|>>) " +
            "(/tmp_bt/mlv2_guard|/tmp_bt/mlv2\\.req|/tmp_bt/mlv2/core\\.bin\\.tmp|/tmp_bt/mlv2/reload\\.part|/tmp_bt/mods/\\.$NAME\\.part)$",
    )
    private val guard = Regex("^/tmp_bt/mlv2_guard (check|install|upgrade) /tmp_bt/mlv2\\.req; echo GUARD_EXIT=\\$\\?$")
    private val moveMod = Regex("^mv -f /tmp_bt/mods/\\.($NAME)\\.part /tmp_bt/mods/($NAME)$")
    private val removeMod = Regex("^rm -f /tmp_bt/mods/$NAME$")

    /** The template class of [text], or null when it is not exactly one of them. */
    fun recognize(text: String): Kind? = when {
        ".." in text -> null
        text in fixedReadOnly || catComm.matches(text) -> Kind.READ_ONLY
        text in fixedWrite || upload.matches(text) || guard.matches(text) || removeMod.matches(text) -> Kind.WRITE
        else -> moveMod.matchEntire(text)?.takeIf { it.groupValues[1] == it.groupValues[2] }?.let { Kind.WRITE }
    }
}

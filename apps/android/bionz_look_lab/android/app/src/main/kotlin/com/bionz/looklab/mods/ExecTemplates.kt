package com.bionz.looklab.mods

/**
 * The only shell commands the phone can run on the camera: a fixed list of
 * templates, all limited to /tmp_bt (RAM), the same text the Mac's
 * CameraService._sync_mlv2_and_mods() sends (paths here only use
 * characters shlex.quote leaves bare, so the strings match byte for byte).
 * There is no free-form shell: a command is an [ExecCommand], and the USB
 * gate re-reads every EXEC frame with [ExecTemplates.recognize].
 */
sealed class ExecCommand(val text: String) {

    /** "mkdir -p /tmp_bt/mlv2 /tmp_bt/mods" (no tmpfs mount fallback). */
    object MakeStage : ExecCommand("mkdir -p /tmp_bt/mlv2 /tmp_bt/mods 2>/dev/null && echo OK")

    /** One upload chunk, at most 768 bytes, as camera_debugger.push() writes it. */
    class WriteChunk(val path: UploadPath, chunk: ByteArray, append: Boolean) : ExecCommand(
        "echo -ne '" + escape(chunk) + "'" + (if (append) " >> " else " > ") + path.path,
    ) {
        init {
            require(chunk.size <= ExecTemplates.CHUNK) { "Upload chunk larger than ${ExecTemplates.CHUNK} bytes" }
        }
    }

    object ChmodGuard : ExecCommand("chmod 700 ${ExecTemplates.GUARD}")

    class Guard(op: GuardOp) : ExecCommand("${ExecTemplates.GUARD} ${op.word} ${ExecTemplates.REQUEST}; echo GUARD_EXIT=\$?")

    object MoveCore : ExecCommand("mv -f ${ExecTemplates.CORE_TMP} ${ExecTemplates.CORE}")

    class MoveMod(name: ModFileName) : ExecCommand("mv -f ${name.partPath} ${name.path}")

    /** Always run after the guard was pushed, success or not. */
    object RemoveGuard : ExecCommand("rm -f ${ExecTemplates.GUARD} ${ExecTemplates.REQUEST}")

    /** Cleanup of a partial core upload. */
    object RemoveCoreTmp : ExecCommand("rm -f ${ExecTemplates.CORE_TMP}")

    /** Cleanup of a partial mod upload. */
    class RemoveModPart(name: ModFileName) : ExecCommand("rm -f ${name.partPath}")

    /** A staged mod switched off (plan_install's mods_to_remove), the Mac's `rm -f <dst>`. */
    class RemoveMod(name: ModFileName) : ExecCommand("rm -f ${name.path}")

    override fun toString(): String = if (this is WriteChunk) "echo -ne <chunk> to ${path.path}" else text

    companion object {
        fun escape(chunk: ByteArray): String =
            chunk.joinToString("") { "\\x%02x".format(it.toInt() and 0xFF) }
    }
}

/** The guard's three operations; "upgrade" (v1 hooks) is left to the Mac. */
enum class GuardOp(val word: String) { CHECK("check"), INSTALL("install") }

/** A .mod file name as smod.py validates it: no path, no "..", at most 47 characters. */
class ModFileName(val name: String) {
    init {
        require(PATTERN.matches(name) && ".." !in name) { "Invalid mod file name" }
    }

    val path: String get() = "/tmp_bt/mods/$name"
    val partPath: String get() = "/tmp_bt/mods/.$name.part"

    companion object {
        val PATTERN = Regex("^[A-Za-z0-9][A-Za-z0-9._-]{0,42}\\.mod$")
    }
}

/** Where uploads may go: the guard, its request, the core's temporary name, a mod's .part file. */
class UploadPath private constructor(val path: String) {
    companion object {
        val GUARD = UploadPath(ExecTemplates.GUARD)
        val REQUEST = UploadPath(ExecTemplates.REQUEST)
        val CORE_TMP = UploadPath(ExecTemplates.CORE_TMP)
        fun modPart(name: ModFileName) = UploadPath(name.partPath)

        fun isUploadPath(path: String): Boolean =
            path == ExecTemplates.GUARD || path == ExecTemplates.REQUEST || path == ExecTemplates.CORE_TMP ||
                MOD_PART.matches(path)

        private val MOD_PART = Regex("^/tmp_bt/mods/\\.[A-Za-z0-9][A-Za-z0-9._-]{0,42}\\.mod\\.part$")
    }
}

object ExecTemplates {
    const val GUARD = "/tmp_bt/mlv2_guard"
    const val REQUEST = "/tmp_bt/mlv2.req"
    const val CORE_TMP = "/tmp_bt/mlv2/core.bin.tmp"
    const val CORE = "/tmp_bt/mlv2/core.bin"
    const val CHUNK = 768

    private const val NAME = "[A-Za-z0-9][A-Za-z0-9._-]{0,42}\\.mod"
    private val fixed = setOf(
        ExecCommand.MakeStage.text,
        ExecCommand.ChmodGuard.text,
        ExecCommand.MoveCore.text,
        ExecCommand.RemoveGuard.text,
        ExecCommand.RemoveCoreTmp.text,
    )
    private val upload = Regex(
        "^echo -ne '((?:\\\\x[0-9a-f]{2}){0,$CHUNK})' (>|>>) " +
            "(/tmp_bt/mlv2_guard|/tmp_bt/mlv2\\.req|/tmp_bt/mlv2/core\\.bin\\.tmp|/tmp_bt/mods/\\.$NAME\\.part)$",
    )
    private val guard = Regex("^/tmp_bt/mlv2_guard (check|install) /tmp_bt/mlv2\\.req; echo GUARD_EXIT=\\$\\?$")
    private val moveMod = Regex("^mv -f /tmp_bt/mods/\\.($NAME)\\.part /tmp_bt/mods/($NAME)$")
    private val removePart = Regex("^rm -f /tmp_bt/mods/\\.$NAME\\.part$")
    private val removeMod = Regex("^rm -f /tmp_bt/mods/$NAME$")

    /** True only for the exact text of one template. */
    fun recognize(text: String): Boolean {
        if (text in fixed) return true
        if (upload.matches(text) || guard.matches(text) || removePart.matches(text) || removeMod.matches(text)) {
            return ".." !in text
        }
        val move = moveMod.matchEntire(text) ?: return false
        return move.groupValues[1] == move.groupValues[2] && ".." !in text
    }
}

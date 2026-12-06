package com.bionz.looklab.video

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream

/**
 * Where a clip is read from: a card in a USB-C reader, the camera mounted over
 * USB (both through Android's Storage Access Framework), or WiFiSync's clip
 * routes. Read only by construction: there is no method that writes, renames or
 * deletes, so a copy can never touch the camera's card.
 */
interface ClipSource {
    /** Short name for logs and errors ("card", "usb", "wifi"). */
    val kind: String

    /** Every clip this source can see now. */
    fun listClips(): List<RawClip>

    /**
     * The file [name] of [clip] from byte [offset] on. The stream starts exactly at
     * [offset] (a source that cannot seek skips the prefix itself).
     */
    @Throws(IOException::class)
    fun open(clip: RawClip, name: String, offset: Long): InputStream
}

/** Progress of one clip copy, in bytes and files. */
data class CopyProgress(
    val clipId: String,
    val doneBytes: Long,
    val totalBytes: Long,
    val doneFiles: Int,
    val totalFiles: Int,
    val file: String,
)

/**
 * Copies a clip into a folder of the phone, file by file, header files first.
 * Resume: a file already there with the right size is kept; a shorter one is
 * continued from its end (never from zero); a longer one is copied again. Each
 * file is written to "<name>.part" and renamed when complete, so a folder never
 * holds a cut file under its real name.
 */
class ClipCopier(
    private val source: ClipSource,
    private val bufferBytes: Int = 256 * 1024,
) {
    sealed interface Outcome {
        data class Done(val dir: File, val bytes: Long) : Outcome
        data class Paused(val doneBytes: Long) : Outcome
        data class Failed(val file: String, val message: String) : Outcome
    }

    fun copy(
        clip: RawClip,
        destDir: File,
        shouldStop: () -> Boolean = { false },
        onProgress: (CopyProgress) -> Unit = {},
    ): Outcome {
        if (!destDir.isDirectory && !destDir.mkdirs()) {
            return Outcome.Failed("", "cannot create ${destDir.name}")
        }
        val order = clip.transferOrder
        val total = clip.bytes
        var done = 0L
        var files = 0
        val buf = ByteArray(bufferBytes)
        for (f in order) {
            val target = File(destDir, f.name)
            if (target.isFile && target.length() == f.size) {
                done += f.size
                files++
                onProgress(CopyProgress(clip.id, done, total, files, order.size, f.name))
                continue
            }
            if (target.exists()) target.delete()
            val part = File(destDir, f.name + ".part")
            if (part.length() > f.size) part.delete()
            var have = if (part.isFile) part.length() else 0L
            done += have
            try {
                if (have < f.size) {
                    source.open(clip, f.name, have).use { input ->
                        FileOutputStream(part, true).use { out ->
                            while (have < f.size) {
                                if (shouldStop()) return Outcome.Paused(done)
                                val want = minOf(buf.size.toLong(), f.size - have).toInt()
                                val n = input.read(buf, 0, want)
                                if (n < 0) throw IOException("the file ended at $have of ${f.size} bytes")
                                out.write(buf, 0, n)
                                have += n
                                done += n
                                onProgress(CopyProgress(clip.id, done, total, files, order.size, f.name))
                            }
                        }
                    }
                }
                if (!part.renameTo(target)) throw IOException("cannot finish ${f.name}")
                // The card's date, so the phone lists the clip by when it was filmed.
                if (f.modified > 0) target.setLastModified(f.modified)
            } catch (e: IOException) {
                return Outcome.Failed(f.name, e.message ?: e.javaClass.simpleName)
            }
            files++
            onProgress(CopyProgress(clip.id, done, total, files, order.size, f.name))
        }
        return Outcome.Done(destDir, done)
    }
}

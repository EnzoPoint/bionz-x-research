package com.bionz.looklab.video

import android.content.ContentResolver
import android.net.Uri
import android.provider.DocumentsContract
import java.io.FileNotFoundException
import java.io.IOException
import java.io.InputStream

/**
 * A card read through the Storage Access Framework: a card in a USB-C reader, or
 * the camera's card when Android mounts the camera as a USB drive (camera menu
 * "USB Connection": Mass Storage). The user picks a folder once
 * (ACTION_OPEN_DOCUMENT_TREE); the app keeps READ permission only.
 *
 * The folder picked may be the top of the card (the clip folders RAWLIVE,
 * RAWLOOP, RAW1 are found under it) or one clip folder itself (RAWLIVE): both
 * work, so a user who opens RAWLIVE in the picker is not turned away.
 *
 * Read only: this class only queries children and opens files with mode "r". It
 * never calls createDocument, renameDocument, deleteDocument or opens "w"/"rw".
 * Whether Android itself writes to a card when it mounts it (LOST.DIR, Android/)
 * is not verified yet (PLAN-APP-VIDEO-RAW 2.2): the app says so before the first
 * use of the camera cable.
 *
 * [kind] is "card" for a reader, "usb" for the camera itself.
 *
 * [listClips] fails with a code the app explains: "source_missing" (the folder
 * cannot be read now: card or camera unplugged, permission gone),
 * "mtp_no_clips" (the camera is mounted in MTP mode, where Android does not show
 * the clip folders), "no_clip_folder" (no RAWLIVE, RAWLOOP or RAW1 in or at the
 * folder picked).
 */
class SafCardSource(
    private val resolver: ContentResolver,
    private val treeUri: Uri,
    override val kind: String = "card",
) : ClipSource {

    private val docIds = HashMap<String, String>()

    override fun listClips(): List<RawClip> {
        val topId = DocumentsContract.getTreeDocumentId(treeUri)
        val top = document(topId) ?: throw IllegalStateException(SOURCE_MISSING)
        val roots = if (top.isDir && ClipRoot.of(top.name) != null) {
            listOf(top)
        } else {
            children(topId).filter { it.isDir && ClipRoot.of(it.name) != null }
        }
        if (roots.isEmpty()) {
            throw IllegalStateException(if (isMtp(treeUri)) MTP_NO_CLIPS else NO_CLIP_FOLDER)
        }
        val entries = mutableListOf<Pair<String, Long>>()
        val times = HashMap<String, Long>()
        docIds.clear()
        for (root in roots) {
            for (clip in children(root.id)) {
                if (!clip.isDir) continue
                for (f in children(clip.id)) {
                    if (f.isDir) continue
                    val path = "${root.name.uppercase()}/${clip.name.uppercase()}/${f.name.uppercase()}"
                    docIds[path] = f.id
                    entries += path to f.size
                    if (f.modified > 0) times[path] = f.modified
                }
            }
        }
        return ClipLayout.clipsOf(entries, times)
    }

    override fun open(clip: RawClip, name: String, offset: Long): InputStream {
        val id = docIds["${clip.id}/$name"] ?: throw FileNotFoundException("${clip.id}/$name")
        val uri = DocumentsContract.buildDocumentUriUsingTree(treeUri, id)
        val input = resolver.openInputStream(uri) ?: throw IOException("cannot open $name")
        var left = offset
        while (left > 0) {
            val n = input.skip(left)
            if (n <= 0) {
                if (input.read() < 0) {
                    input.close()
                    throw IOException("$name is shorter than $offset bytes")
                }
                left--
            } else {
                left -= n
            }
        }
        return input
    }

    private data class Doc(val id: String, val name: String, val isDir: Boolean, val size: Long, val modified: Long)

    /** The picked folder itself, or null when it cannot be read now. */
    private fun document(id: String): Doc? = try {
        query(DocumentsContract.buildDocumentUriUsingTree(treeUri, id)).firstOrNull()
    } catch (e: Exception) {
        // Unplugged volume (FileNotFoundException, IllegalArgumentException) or permission gone (SecurityException).
        null
    }

    private fun children(parentId: String): List<Doc> =
        query(DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentId))

    private fun query(uri: Uri): List<Doc> {
        val cols = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        val out = mutableListOf<Doc>()
        resolver.query(uri, cols, null, null, null)?.use { c ->
            while (c.moveToNext()) {
                out += Doc(
                    id = c.getString(0),
                    name = c.getString(1) ?: continue,
                    isDir = c.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR,
                    size = if (c.isNull(3)) 0L else c.getLong(3),
                    modified = if (c.isNull(4)) 0L else c.getLong(4),
                )
            }
        }
        return out
    }

    companion object {
        const val SOURCE_MISSING = "source_missing"
        const val MTP_NO_CLIPS = "mtp_no_clips"
        const val NO_CLIP_FOLDER = "no_clip_folder"

        /** Android's MTP provider: a camera in MTP mode, not mounted as a drive. */
        const val MTP_AUTHORITY = "com.android.mtp.documents"

        fun isMtp(tree: Uri): Boolean = tree.authority == MTP_AUTHORITY
    }
}

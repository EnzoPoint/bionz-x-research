package com.bionz.looklab.video

import android.content.ContentResolver
import android.net.Uri
import android.provider.DocumentsContract
import java.io.FileNotFoundException
import java.io.IOException
import java.io.InputStream

/**
 * A card read through the Storage Access Framework: a card in a USB-C reader, or
 * the camera's card when Android mounts the camera as a USB drive. The user picks
 * the card's top folder once (ACTION_OPEN_DOCUMENT_TREE); the app keeps READ
 * permission only.
 *
 * Read only: this class only queries children and opens files with mode "r". It
 * never calls createDocument, renameDocument, deleteDocument or opens "w"/"rw".
 * Whether Android itself writes to a card when it mounts it (LOST.DIR, Android/)
 * is not verified yet (PLAN-APP-VIDEO-RAW 2.2): the app says so before the first
 * use of the camera cable.
 *
 * [kind] is "card" for a reader, "usb" for the camera itself.
 */
class SafCardSource(
    private val resolver: ContentResolver,
    private val treeUri: Uri,
    override val kind: String = "card",
) : ClipSource {

    private val docIds = HashMap<String, String>()

    override fun listClips(): List<RawClip> {
        val top = DocumentsContract.getTreeDocumentId(treeUri)
        val entries = mutableListOf<Pair<String, Long>>()
        docIds.clear()
        for (root in children(top)) {
            if (!root.isDir || ClipRoot.of(root.name) == null) continue
            for (clip in children(root.id)) {
                if (!clip.isDir) continue
                for (f in children(clip.id)) {
                    if (f.isDir) continue
                    val path = "${root.name.uppercase()}/${clip.name.uppercase()}/${f.name.uppercase()}"
                    docIds[path] = f.id
                    entries += path to f.size
                }
            }
        }
        return ClipLayout.clipsOf(entries)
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

    private data class Doc(val id: String, val name: String, val isDir: Boolean, val size: Long)

    private fun children(parentId: String): List<Doc> {
        val uri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentId)
        val cols = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
        )
        val out = mutableListOf<Doc>()
        resolver.query(uri, cols, null, null, null)?.use { c ->
            while (c.moveToNext()) {
                out += Doc(
                    id = c.getString(0),
                    name = c.getString(1) ?: continue,
                    isDir = c.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR,
                    size = if (c.isNull(3)) 0L else c.getLong(3),
                )
            }
        }
        return out
    }
}

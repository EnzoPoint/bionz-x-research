package com.bionz.looklab

import java.io.File
import java.io.IOException
import java.io.OutputStream

// Where received photos are saved: the phone's gallery (MediaStore, the default)
// or a folder chosen in Settings (Storage Access Framework). Plain Kotlin, no
// Android types, so the copy, fallback and ack rules are unit tested on the JVM
// (PhotoStorageTest). The Android side is in SaveFolder.kt.

/** A place a verified photo can be copied to. */
fun interface PhotoDestination {
    /**
     * Copies [file] in under [name] and returns where it now is (a path or a
     * content URI). Throws when it could not; nothing half-written is left
     * under [name].
     */
    fun save(file: File, name: String): String
}

/**
 * A folder of documents, as Android's DocumentsContract offers it. Documents
 * are named by an id (their content URI on Android); every call throws when
 * the folder cannot do it.
 */
interface DocumentFolder {
    /** Creates an empty file named [displayName]; returns its id. */
    fun create(displayName: String): String

    /** Writes the document from the start; the data is on storage once closed. */
    fun openForWrite(doc: String): OutputStream

    /** The size the folder reports, or null when it does not say. */
    fun size(doc: String): Long?

    /** Renames [doc]; returns its id afterwards. Never replaces another file. */
    fun rename(doc: String, displayName: String): String

    fun delete(doc: String)
}

/**
 * Copies a photo into a [DocumentFolder]. The copy is written under a hidden
 * temporary name and only renamed to [name] once complete, as MediaStore's
 * IS_PENDING does in the gallery; anything left half-written is deleted.
 */
class FolderDestination(private val folder: DocumentFolder) : PhotoDestination {
    override fun save(file: File, name: String): String {
        val expected = file.length()
        val temp = folder.create(".$name.part")
        var saved: String? = null
        try {
            val copied = folder.openForWrite(temp).use { out ->
                file.inputStream().use { it.copyTo(out, COPY_BUFFER) }
            }
            if (copied != expected) throw IOException("Copied $copied of $expected bytes of $name")
            folder.size(temp)?.let { kept ->
                if (kept != expected) throw IOException("Folder kept $kept of $expected bytes of $name")
            }
            saved = folder.rename(temp, name)
            return saved
        } finally {
            if (saved == null) {
                try {
                    folder.delete(temp)
                } catch (_: Exception) {
                    // The folder is gone: nothing more to clean.
                }
            }
        }
    }

    private companion object {
        const val COPY_BUFFER = 256 * 1024
    }
}

/** Where a photo was saved; [inChosenFolder] is false after a fallback to the gallery. */
data class SavedPhoto(val location: String, val inChosenFolder: Boolean)

/**
 * The folder chosen in Settings first, the phone's gallery when the folder
 * fails (permission revoked, SD card removed, full). [onFolderResult] gets
 * null when the folder took the photo, else the folder's error.
 */
class PhotoSaver(
    private val folder: PhotoDestination,
    private val gallery: PhotoDestination,
    private val onFolderResult: (Exception?) -> Unit
) {
    /** Throws only when neither the folder nor the gallery could save the photo. */
    fun save(file: File, name: String): SavedPhoto {
        try {
            val location = folder.save(file, name)
            onFolderResult(null)
            return SavedPhoto(location, inChosenFolder = true)
        } catch (e: Exception) {
            onFolderResult(e)
        }
        return SavedPhoto(gallery.save(file, name), inChosenFolder = false)
    }
}

/**
 * The end of a verified download, in the one order that loses nothing: the
 * photo is saved in its final place (the chosen folder or the gallery), then
 * acked, then recorded. The sync service calls it for every downloaded photo.
 *
 * - Saved nowhere: [save] throws, nothing is acked, recorded or removed, and
 *   [staged] stays. The camera offers the photo again; the next start's
 *   recovery saves this copy if it is still there.
 * - Ack refused (HTTP 409: the camera's record is not this copy): the saved
 *   copy is removed ([discard]) and [staged] deleted, so it comes again.
 * - Ack failed otherwise (no answer, a cut answer): the photo is saved and may
 *   be acked, so it is recorded anyway; the next pass acks it as a photo the
 *   phone keeps instead of saving it a second time.
 *
 * [record] takes over [staged] (it frees it once done). Failures are rethrown.
 */
fun saveAckRecord(
    staged: File,
    save: () -> SavedPhoto,
    ack: () -> Unit,
    record: (SavedPhoto) -> Unit,
    discard: (SavedPhoto) -> Unit
): SavedPhoto {
    val saved = save()
    try {
        ack()
    } catch (e: Exception) {
        if (e is CameraHttpException && e.httpCode == HTTP_CONFLICT) {
            discard(saved)
            staged.delete()
            throw e
        }
        record(saved)
        throw e
    }
    record(saved)
    return saved
}

/** WiFiSync's answer to an ack whose size or CRC-32 is not the file's. */
private const val HTTP_CONFLICT = 409

/**
 * A folder from the Android folder picker, read from its tree document id. The
 * phone's own storage ("primary:Pictures/BIONZ Look Lab") shows as its path; a
 * removable volume ("1A2B-3C4D:DCIM") as its id plus path.
 */
data class FolderPlace(val volumeId: String?, val path: List<String>) {
    val onPhone: Boolean get() = volumeId == null

    companion object {
        /** Authority of Android's own storage provider (phone storage, SD cards, USB). */
        const val EXTERNAL_STORAGE = "com.android.externalstorage.documents"

        /** null for other providers (cloud, Downloads), whose ids mean nothing to a person. */
        fun parse(authority: String, treeDocumentId: String): FolderPlace? {
            if (authority != EXTERNAL_STORAGE) return null
            val colon = treeDocumentId.indexOf(':')
            if (colon <= 0) return null
            val volume = treeDocumentId.substring(0, colon)
            val path = treeDocumentId.substring(colon + 1).split('/').filter { it.isNotEmpty() }
            return when (volume) {
                "primary" -> FolderPlace(null, path)
                // The provider's "Documents" shortcut.
                "home" -> FolderPlace(null, listOf("Documents") + path)
                else -> FolderPlace(volume, path)
            }
        }
    }
}

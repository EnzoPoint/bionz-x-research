package com.bionz.looklab

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.os.storage.StorageManager
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.FileNotFoundException
import java.io.IOException
import java.io.OutputStream

// The folder chosen in Settings › Storage, through Android's folder picker
// (Storage Access Framework): photos are copied there instead of the gallery,
// and the folder shows in Google Files like any other. The rules (copy,
// fallback, ack order) are in PhotoStorage.kt.

/** The chosen folder, kept as a persisted tree permission plus its URI. */
class SaveFolderStore(context: Context) {
    private val prefs =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    /** The tree picked in Settings, or null for the phone's gallery (the default). */
    val treeUri: Uri?
        get() = prefs.getString(KEY_TREE, null)?.let(Uri::parse)

    /** A save to the chosen folder failed since it was chosen or last worked. */
    val folderFailed: Boolean
        get() {
            val tree = prefs.getString(KEY_TREE, null) ?: return false
            return prefs.getString(KEY_FAILED_TREE, null) == tree
        }

    fun choose(tree: Uri) {
        prefs.edit().putString(KEY_TREE, tree.toString()).remove(KEY_FAILED_TREE).apply()
    }

    fun clear() {
        prefs.edit().remove(KEY_TREE).remove(KEY_FAILED_TREE).apply()
    }

    /**
     * Notes how a save to [tree] went; the flag only counts for the folder
     * still chosen. Returns true when the folder's state changed.
     */
    fun noteResult(tree: Uri, failed: Boolean): Boolean {
        val key = tree.toString()
        val wasFailed = prefs.getString(KEY_FAILED_TREE, null) == key
        if (wasFailed == failed) return false
        val edit = prefs.edit()
        if (failed) edit.putString(KEY_FAILED_TREE, key) else edit.remove(KEY_FAILED_TREE)
        edit.apply()
        return true
    }

    private companion object {
        const val PREFS_NAME = "bionz_save_folder"
        const val KEY_TREE = "treeUri"
        const val KEY_FAILED_TREE = "failedTreeUri"
    }
}

/** A picked folder through DocumentsContract; document ids are content URIs. */
class TreeDocumentFolder(
    private val resolver: ContentResolver,
    private val tree: Uri
) : DocumentFolder {

    override fun create(displayName: String): String =
        DocumentsContract.createDocument(resolver, SaveFolder.rootDocument(tree), OCTET_STREAM, displayName)
            ?.toString()
            ?: throw IOException("Cannot create $displayName in the chosen folder")

    override fun openForWrite(doc: String): OutputStream {
        val pfd = resolver.openFileDescriptor(Uri.parse(doc), "w")
            ?: throw FileNotFoundException("Cannot write to the chosen folder")
        return object : ParcelFileDescriptor.AutoCloseOutputStream(pfd) {
            override fun close() {
                try {
                    flush()
                    // On storage before the ack, as the app's own .part files.
                    fd.sync()
                } catch (_: IOException) {
                    // A pipe (cloud provider) cannot sync; the size check follows.
                } finally {
                    super.close()
                }
            }
        }
    }

    override fun size(doc: String): Long? =
        resolver.query(Uri.parse(doc), arrayOf(Document.COLUMN_SIZE), null, null, null)?.use { c ->
            if (c.moveToFirst() && !c.isNull(0)) c.getLong(0) else null
        }

    override fun rename(doc: String, displayName: String): String =
        DocumentsContract.renameDocument(resolver, Uri.parse(doc), displayName)?.toString()
            ?: throw IOException("Cannot name $displayName in the chosen folder")

    override fun delete(doc: String) {
        DocumentsContract.deleteDocument(resolver, Uri.parse(doc))
    }

    private companion object {
        const val OCTET_STREAM = "application/octet-stream"
    }
}

object SaveFolder {
    /** Where photos go by default, and when the chosen folder fails. */
    val GALLERY_PATH = listOf("DCIM", "BionzLookLab")
    private const val GALLERY_LOG = "DCIM/BionzLookLab"

    fun rootDocument(tree: Uri): Uri =
        DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))

    /**
     * The saver for the folder chosen in Settings, or null when photos go to
     * the gallery as before. Each fallback and each recovery is logged.
     */
    fun saverFor(context: Context, log: (String) -> Unit): PhotoSaver? {
        val store = SaveFolderStore(context)
        val tree = store.treeUri ?: return null
        return PhotoSaver(
            folder = FolderDestination(TreeDocumentFolder(context.contentResolver, tree)),
            gallery = { file, name -> CameraHttpClient.publishToMediaStore(context, file, name) },
            onFolderResult = { error ->
                val changed = store.noteResult(tree, failed = error != null)
                if (error != null) {
                    log("Folder not available (${error.message ?: error.javaClass.simpleName}): photo saved to $GALLERY_LOG")
                } else if (changed) {
                    log("Chosen folder available again")
                }
            }
        )
    }

    /** Takes [tree] from the folder picker; false when it cannot be written to. */
    fun choose(context: Context, tree: Uri): Boolean {
        val resolver = context.contentResolver
        val flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        try {
            resolver.takePersistableUriPermission(tree, flags)
        } catch (_: SecurityException) {
            return false
        }
        if (!isWritable(context, tree)) {
            release(resolver, tree)
            return false
        }
        val store = SaveFolderStore(context)
        val previous = store.treeUri
        store.choose(tree)
        if (previous != null && previous != tree) release(resolver, previous)
        return true
    }

    /** Back to the gallery (the default). */
    fun forget(context: Context) {
        val store = SaveFolderStore(context)
        store.treeUri?.let { release(context.contentResolver, it) }
        store.clear()
    }

    private fun release(resolver: ContentResolver, tree: Uri) {
        try {
            resolver.releasePersistableUriPermission(
                tree,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
            )
        } catch (_: SecurityException) {
            // Already gone.
        }
    }

    /** The permission is still held and the folder takes new files now. */
    fun isWritable(context: Context, tree: Uri): Boolean = try {
        val held = context.contentResolver.persistedUriPermissions
            .any { it.uri == tree && it.isWritePermission }
        held && context.contentResolver.query(
            rootDocument(tree),
            arrayOf(Document.COLUMN_FLAGS),
            null,
            null,
            null
        )?.use { c ->
            c.moveToFirst() && (c.getInt(0) and Document.FLAG_DIR_SUPPORTS_CREATE) != 0
        } == true
    } catch (_: Exception) {
        // Removed SD card, provider gone.
        false
    }

    /**
     * Where photos are saved, for Settings: the gallery, or the chosen folder
     * named as Files shows it, and whether it can be used now.
     */
    fun location(context: Context): Map<String, Any?> {
        val store = SaveFolderStore(context)
        val tree = store.treeUri ?: return mapOf(
            "custom" to false,
            "volume" to "phone",
            "volumeName" to null,
            "path" to GALLERY_PATH,
            "available" to true
        )
        val authority = tree.authority ?: ""
        val place = FolderPlace.parse(authority, DocumentsContract.getTreeDocumentId(tree))
        val volume: String
        val volumeName: String?
        val path: List<String>
        when {
            place == null -> {
                volume = "other"
                volumeName = providerName(context, authority)
                path = listOfNotNull(displayName(context, rootDocument(tree)))
            }
            place.onPhone -> {
                volume = "phone"
                volumeName = null
                path = place.path
            }
            else -> {
                volume = "removable"
                volumeName = removableName(context, place.volumeId!!)
                path = place.path
            }
        }
        return mapOf(
            "custom" to true,
            "volume" to volume,
            "volumeName" to volumeName,
            "path" to path,
            "available" to (isWritable(context, tree) && !store.folderFailed)
        )
    }

    /** The system's name of a removable volume ("SD card", "USB drive"). */
    private fun removableName(context: Context, volumeId: String): String? = try {
        context.getSystemService(StorageManager::class.java).storageVolumes
            .firstOrNull { it.uuid.equals(volumeId, ignoreCase = true) }
            ?.getDescription(context)
    } catch (_: Exception) {
        null
    }

    /** The app behind another provider ("Drive"); visible thanks to the folder's grant. */
    private fun providerName(context: Context, authority: String): String? = try {
        val pm = context.packageManager
        @Suppress("DEPRECATION")
        pm.resolveContentProvider(authority, 0)?.loadLabel(pm)?.toString()
    } catch (_: Exception) {
        null
    }

    private fun displayName(context: Context, doc: Uri): String? = try {
        context.contentResolver.query(doc, arrayOf(Document.COLUMN_DISPLAY_NAME), null, null, null)
            ?.use { c -> if (c.moveToFirst()) c.getString(0) else null }
    } catch (_: Exception) {
        null
    }

    /** The picker opens on the chosen folder, else on DCIM. */
    fun initialPickerUri(context: Context): Uri {
        val tree = SaveFolderStore(context).treeUri
        return if (tree != null) {
            rootDocument(tree)
        } else {
            DocumentsContract.buildDocumentUri(FolderPlace.EXTERNAL_STORAGE, "primary:DCIM")
        }
    }

    /**
     * Shows where photos are saved in the phone's files app: the folder itself
     * when the app can open it, else the files app. False when none can.
     */
    fun openInFiles(activity: Activity): Boolean {
        val tree = SaveFolderStore(activity).treeUri
        val folder = if (tree != null) {
            DocumentsContract.buildDocumentUri(tree.authority ?: "", DocumentsContract.getTreeDocumentId(tree))
        } else {
            DocumentsContract.buildDocumentUri(
                FolderPlace.EXTERNAL_STORAGE,
                "primary:" + GALLERY_PATH.joinToString("/")
            )
        }
        val candidates = listOf(
            Intent(Intent.ACTION_VIEW).setDataAndType(folder, Document.MIME_TYPE_DIR),
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_APP_FILES)
        )
        for (intent in candidates) {
            try {
                activity.startActivity(intent)
                return true
            } catch (_: ActivityNotFoundException) {
            } catch (_: SecurityException) {
            }
        }
        return false
    }

    /**
     * The document a photo was saved to, when the synced list says it went to
     * a chosen folder: thumbnails, the editor and grading read it from there.
     */
    fun savedDocument(
        context: Context,
        dcfName: String,
        syncStore: SyncStore = lookupStore(context)
    ): Uri? {
        val path = syncStore.localPathOf(dcfName) ?: return null
        return if (path.startsWith("content://")) Uri.parse(path) else null
    }

    @Volatile
    private var store: SyncStore? = null

    private fun lookupStore(context: Context): SyncStore =
        store ?: synchronized(this) {
            store ?: SyncStore(context.applicationContext).also { store = it }
        }
}

/**
 * The Settings › Storage calls of the method channel, and the folder picker's
 * answer. MainActivity hands over the calls and activity results it does not
 * handle itself.
 */
class SaveFolderChannel(private val activity: Activity) {
    private var pendingPick: MethodChannel.Result? = null

    /** False when [call] is not one of the storage calls. */
    fun handle(call: MethodCall, result: MethodChannel.Result): Boolean {
        when (call.method) {
            "getSaveLocation" -> result.success(SaveFolder.location(activity))
            "chooseSaveFolder" -> pick(result)
            "useGalleryForPhotos" -> {
                SaveFolder.forget(activity)
                result.success(SaveFolder.location(activity))
            }
            "openSaveFolder" -> result.success(SaveFolder.openInFiles(activity))
            else -> return false
        }
        return true
    }

    private fun pick(result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.success(null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            putExtra(DocumentsContract.EXTRA_INITIAL_URI, SaveFolder.initialPickerUri(activity))
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
            )
        }
        try {
            activity.startActivityForResult(intent, REQUEST_PICK_FOLDER)
            pendingPick = result
        } catch (_: ActivityNotFoundException) {
            result.error(FOLDER_REFUSED, "No folder picker on this phone", null)
        }
    }

    /** False when [requestCode] is not the folder picker's. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_PICK_FOLDER) return false
        // The activity may have been recreated meanwhile: the choice is kept
        // anyway, and Settings reads it again when the app comes back.
        val result = pendingPick
        pendingPick = null
        val tree = data?.data
        when {
            resultCode != Activity.RESULT_OK || tree == null -> result?.success(null)
            SaveFolder.choose(activity, tree) -> result?.success(SaveFolder.location(activity))
            else -> result?.error(FOLDER_REFUSED, "This folder cannot be written to", null)
        }
        return true
    }

    private companion object {
        const val REQUEST_PICK_FOLDER = 4340
        const val FOLDER_REFUSED = "FOLDER_REFUSED"
    }
}

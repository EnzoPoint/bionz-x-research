package com.bionz.looklab

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.net.Uri
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/**
 * Two photos of the same DCF name from two card folders: each record points at
 * the file actually saved, and the app opens each by the name it was saved
 * under, never by the camera's name alone.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class ShownNameTest {
    private lateinit var context: Context
    private lateinit var store: SyncStore

    @Before
    fun setUp() {
        context = RuntimeEnvironment.getApplication()
        context.deleteDatabase(DB_NAME)
        store = SyncStore(context)
    }

    @After
    fun tearDown() {
        store.close()
        context.deleteDatabase(DB_NAME)
    }

    private fun saved(folder: String, shown: String, path: String, at: Long) = SyncedFileRecord(
        cameraId = "cam",
        dcfName = "DSC00001.JPG",
        seqId = 1,
        sizeBytes = 9_000_000L,
        crc32Hex = if (folder == "100MSDCF") "01020304" else "0a0b0c0d",
        localPath = path,
        syncedAtMs = at,
        folder = folder,
        shownName = shown
    )

    @Test
    fun sameNamePhotosFromTwoFoldersOpenTheirOwnFiles() {
        val first = ManifestEntry(1, "DSC00001.JPG", "JPG", 9_000_000L, 0L, "01020304", "100MSDCF")
        val second = ManifestEntry(2, "DSC00001.JPG", "JPG", 9_000_000L, 0L, "0a0b0c0d", "101MSDCF")
        val firstName = store.publishName("cam", first)
        store.recordSynced(saved("100MSDCF", firstName, "content://folder/doc/100%2FDSC00001.JPG", 1_000L))
        val secondName = store.publishName("cam", second)
        store.recordSynced(saved("101MSDCF", secondName, "content://folder/doc/101%2FDSC00001%20(101).JPG", 2_000L))
        assertEquals("DSC00001.JPG", firstName)
        assertEquals("DSC00001 (101).JPG", secondName)

        // The app lists two photos, each under the name it was saved under.
        val listed = store.recentFiles().map { it.toMap()["dcfName"] }
        assertEquals(listOf("DSC00001 (101).JPG", "DSC00001.JPG"), listed)

        // Thumbnails, the editor and export resolve each name to its own file.
        assertEquals(
            Uri.parse("content://folder/doc/100%2FDSC00001.JPG"),
            SaveFolder.savedDocument(context, firstName, store)
        )
        assertEquals(
            Uri.parse("content://folder/doc/101%2FDSC00001%20(101).JPG"),
            SaveFolder.savedDocument(context, secondName, store)
        )
    }

    @Test
    fun aVersion3DatabaseKeepsItsRowsUnderTheirSavedNames() {
        store.close()
        context.deleteDatabase(DB_NAME)
        val file = context.getDatabasePath(DB_NAME)
        file.parentFile?.mkdirs()
        SQLiteDatabase.openOrCreateDatabase(file, null).use { db ->
            db.execSQL(
                "CREATE TABLE synced_files (camera_id TEXT NOT NULL, folder TEXT NOT NULL DEFAULT '', " +
                    "dcf_name TEXT NOT NULL, seq_id INTEGER NOT NULL, size_bytes INTEGER NOT NULL, " +
                    "crc32 TEXT NOT NULL, local_path TEXT NOT NULL, synced_at_ms INTEGER NOT NULL, " +
                    "hidden INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (camera_id, dcf_name, folder))"
            )
            db.execSQL("CREATE TABLE watermarks (camera_id TEXT PRIMARY KEY, ack_seq INTEGER NOT NULL)")
            db.execSQL(
                "INSERT INTO synced_files VALUES ('cam', '100MSDCF', 'DSC00009.ARW', 9, 24000000, " +
                    "'01020304', 'content://folder/doc/DSC00009.ARW', 5000, 0)"
            )
            db.version = 3
        }

        store = SyncStore(context)

        val row = store.recentFiles().single()
        assertEquals("DSC00009.ARW", row.shownName)
        assertEquals("DSC00009.ARW", row.toMap()["dcfName"])
        assertEquals("content://folder/doc/DSC00009.ARW", store.localPathOf("DSC00009.ARW"))
    }

    private companion object {
        const val DB_NAME = "bionz_wifisync.db"
    }
}

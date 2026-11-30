package com.bionz.looklab

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class SyncStoreTest {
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

    private fun record(cameraId: String, name: String, atMs: Long) = SyncedFileRecord(
        cameraId = cameraId,
        dcfName = name,
        seqId = 1,
        sizeBytes = 24_000_000L,
        crc32Hex = "01020304",
        localPath = "DCIM/BionzLookLab/$name",
        syncedAtMs = atMs
    )

    /** The camera offering the file [record] saved, with the same size and CRC-32. */
    private fun offered(name: String) =
        ManifestEntry(1, name, "ARW", 24_000_000L, 0L, "01020304")

    @Test
    fun aStoreOpenedForOneCallIsClosedAfterIt() {
        store.recordSynced(record("cam", "DSC00001.ARW", 1_000L))
        var db: SQLiteDatabase? = null

        val history = SyncStore.open(context) {
            db = it.readableDatabase
            it.cameraHistory()
        }

        assertEquals(listOf("cam"), history.map { it["cameraId"] })
        assertFalse("closed after the call", db!!.isOpen)

        try {
            SyncStore.open(context) {
                db = it.readableDatabase
                throw IllegalStateException("query failed")
            }
            fail("the error must reach the caller")
        } catch (_: IllegalStateException) {
        }
        assertFalse("closed after a failed call too", db!!.isOpen)
    }

    @Test
    fun forgettingACameraHidesItsPhotosButTheyStayReceived() {
        store.recordSynced(record("old", "DSC00001.ARW", 1_000L))
        store.recordSynced(record("new", "DSC00002.ARW", 2_000L))

        assertEquals(1, store.forgetCamera("old"))

        assertTrue(store.isSynced("old", offered("DSC00001.ARW")))
        assertEquals(listOf("DSC00002.ARW"), store.recentFiles().map { it.dcfName })
        assertEquals(1, store.totalCount())
        assertEquals(listOf("new"), store.cameraHistory().map { it["cameraId"] })
    }

    @Test
    fun clearingTheHistoryKeepsEveryPhotoReceived() {
        store.recordSynced(record("old", "DSC00001.ARW", 1_000L))
        store.recordSynced(record("new", "DSC00002.ARW", 2_000L))

        assertEquals(2, store.clearHistory())

        assertTrue(store.isSynced("old", offered("DSC00001.ARW")))
        assertTrue(store.isSynced("new", offered("DSC00002.ARW")))
        assertEquals(0, store.totalCount())
        assertTrue(store.recentFiles().isEmpty())
        assertTrue(store.cameraHistory().isEmpty())
    }

    @Test
    fun recentFilesCanBeReadForOneCamera() {
        store.recordSynced(record("a", "DSC00001.ARW", 1_000L))
        store.recordSynced(record("b", "DSC00002.ARW", 2_000L))
        store.recordSynced(record("a", "DSC00003.ARW", 3_000L))

        assertEquals(
            listOf("DSC00003.ARW", "DSC00001.ARW"),
            store.recentFiles(cameraId = "a").map { it.dcfName }
        )
        assertEquals(listOf("DSC00003.ARW"), store.recentFiles(limit = 1).map { it.dcfName })
    }

    @Test
    fun aVersion1DatabaseGainsTheHiddenColumnAndKeepsItsRows() {
        store.close()
        context.deleteDatabase(DB_NAME)
        val file = context.getDatabasePath(DB_NAME)
        file.parentFile?.mkdirs()
        SQLiteDatabase.openOrCreateDatabase(file, null).use { db ->
            db.execSQL(
                "CREATE TABLE synced_files (camera_id TEXT NOT NULL, dcf_name TEXT NOT NULL, " +
                    "seq_id INTEGER NOT NULL, size_bytes INTEGER NOT NULL, crc32 TEXT NOT NULL, " +
                    "local_path TEXT NOT NULL, synced_at_ms INTEGER NOT NULL, " +
                    "PRIMARY KEY (camera_id, dcf_name))"
            )
            db.execSQL("CREATE TABLE watermarks (camera_id TEXT PRIMARY KEY, ack_seq INTEGER NOT NULL)")
            db.execSQL(
                "INSERT INTO synced_files VALUES " +
                    "('cam', 'DSC00009.ARW', 9, 24000000, '01020304', 'DCIM/BionzLookLab/DSC00009.ARW', 5000)"
            )
            db.execSQL("INSERT INTO watermarks VALUES ('cam', 9)")
            db.version = 1
        }

        store = SyncStore(context)

        assertEquals(listOf("DSC00009.ARW"), store.recentFiles().map { it.dcfName })
        assertEquals(9, store.getWatermark("cam"))
        store.forgetCamera("cam")
        assertTrue(store.isSynced("cam", offered("DSC00009.ARW")))
        assertEquals(0, store.totalCount())
    }

    private companion object {
        const val DB_NAME = "bionz_wifisync.db"
    }
}

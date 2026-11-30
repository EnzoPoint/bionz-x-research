package com.bionz.looklab

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/**
 * Two DCF folders can hold the same file name (File Number Reset, a new folder,
 * folder=auto). A name alone must never make the sync ack a photo it did not
 * download: the camera would drop it.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class SyncFolderKeyTest {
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

    private fun entry(
        seq: Int,
        name: String,
        folder: String,
        size: Long = SIZE,
        crc: String = CRC
    ) = ManifestEntry(seq, name, "JPG", size, 0L, crc, folder)

    private fun record(name: String, folder: String, size: Long = SIZE, crc: String = CRC) =
        SyncedFileRecord(
            cameraId = CAM,
            dcfName = name,
            seqId = 1,
            sizeBytes = size,
            crc32Hex = crc,
            localPath = "DCIM/BionzLookLab/$name",
            syncedAtMs = 1_000L,
            folder = folder
        )

    @Test
    fun theSameNameInAnotherFolderIsAnotherPhoto() {
        store.recordSynced(record("DSC00001.JPG", "101MSDCF"))

        assertTrue(store.isSynced(CAM, entry(1, "DSC00001.JPG", "101MSDCF")))
        assertFalse(store.isSynced(CAM, entry(2, "DSC00001.JPG", "102MSDCF")))
        // Even with the same size and CRC-32: the folder is known on both sides.
        assertFalse(store.isSynced(CAM, entry(2, "DSC00001.JPG", "102MSDCF", crc = CRC)))

        store.recordSynced(record("DSC00001.JPG", "102MSDCF", crc = "0a0b0c0d"))
        assertEquals(2, store.totalCount())
    }

    @Test
    fun aLegacyRowWithAnotherSizeOrCrcIsDownloaded() {
        store.recordSynced(record("DSC00001.JPG", folder = ""))

        assertFalse(store.isSynced(CAM, entry(1, "DSC00001.JPG", "102MSDCF", size = SIZE + 1)))
        assertFalse(store.isSynced(CAM, entry(1, "DSC00001.JPG", "102MSDCF", crc = "0a0b0c0d")))
        // A CRC-32 the camera has not computed yet proves nothing.
        assertFalse(store.isSynced(CAM, entry(1, "DSC00001.JPG", "102MSDCF", crc = "")))
        assertFalse(store.isSynced(CAM, entry(1, "DSC00001.JPG", "102MSDCF", crc = "null")))
        // An older camera (no folder) after a File Number Reset.
        assertFalse(store.isSynced(CAM, entry(1, "DSC00001.JPG", "", crc = "0a0b0c0d")))
    }

    @Test
    fun aLegacyRowWithTheSameSizeAndCrcIsAckedWithoutADownload() {
        store.recordSynced(record("DSC00001.JPG", folder = ""))

        assertTrue(store.isSynced(CAM, entry(1, "DSC00001.JPG", "102MSDCF")))
        assertTrue(store.isSynced(CAM, entry(1, "DSC00001.JPG", "")))
        assertTrue(store.isSynced(CAM, entry(1, "DSC00001.JPG", "", crc = CRC.uppercase())))
        assertFalse(store.isSynced("other-camera", entry(1, "DSC00001.JPG", "")))
    }

    @Test
    fun aVersion2DatabaseKeepsItsRowsWithAnUnknownFolder() {
        store.close()
        context.deleteDatabase(DB_NAME)
        val file = context.getDatabasePath(DB_NAME)
        file.parentFile?.mkdirs()
        SQLiteDatabase.openOrCreateDatabase(file, null).use { db ->
            db.execSQL(
                "CREATE TABLE synced_files (camera_id TEXT NOT NULL, dcf_name TEXT NOT NULL, " +
                    "seq_id INTEGER NOT NULL, size_bytes INTEGER NOT NULL, crc32 TEXT NOT NULL, " +
                    "local_path TEXT NOT NULL, synced_at_ms INTEGER NOT NULL, " +
                    "hidden INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (camera_id, dcf_name))"
            )
            db.execSQL("CREATE TABLE watermarks (camera_id TEXT PRIMARY KEY, ack_seq INTEGER NOT NULL)")
            db.execSQL(
                "INSERT INTO synced_files VALUES " +
                    "('$CAM', 'DSC00001.JPG', 7, $SIZE, '$CRC', 'DCIM/BionzLookLab/DSC00001.JPG', 5000, 0), " +
                    "('$CAM', 'DSC00002.JPG', 8, $SIZE, '$CRC', 'DCIM/BionzLookLab/DSC00002.JPG', 6000, 1)"
            )
            db.execSQL("INSERT INTO watermarks VALUES ('$CAM', 8)")
            db.version = 2
        }

        store = SyncStore(context)

        assertEquals(8, store.getWatermark(CAM))
        val kept = store.recentFiles()
        assertEquals(listOf("DSC00001.JPG"), kept.map { it.dcfName })
        assertEquals(listOf(""), kept.map { it.folder })
        assertEquals(1, store.totalCount()) // the hidden row stays hidden
        assertTrue(store.isSynced(CAM, entry(1, "DSC00002.JPG", "100MSDCF")))
        // A new photo of the same name no longer replaces the old row.
        store.recordSynced(record("DSC00001.JPG", "102MSDCF", crc = "0a0b0c0d"))
        assertEquals(2, store.totalCount())
    }

    @Test
    fun aManifestWithoutFolderGivesAnEmptyFolder() {
        val old = CameraHttpClient.manifestEntryOf(
            JSONObject("""{"seq_id":3,"name":"DSC00001.JPG","ext":"JPG","size":5,"mtime":9,"crc32":"0A0B0C0D"}""")
        )
        assertEquals(ManifestEntry(3, "DSC00001.JPG", "JPG", 5L, 9L, "0a0b0c0d", ""), old)

        val withFolder = CameraHttpClient.manifestEntryOf(
            JSONObject("""{"seq_id":4,"name":"DSC00001.JPG","folder":"102MSDCF","ext":"JPG","size":5,"mtime":9,"crc32":null}""")
        )
        assertEquals("102MSDCF", withFolder.folder)
        assertEquals(4, withFolder.seqId)
    }

    @Test
    fun aCrcTheCameraDoesNotKnowYetIsEmptyNotNull() {
        // WiFiSync lists "crc32":null until it has read the file. Android's
        // org.json turns optString of a JSON null into the text "null".
        val entry = CameraHttpClient.manifestEntryOf(
            JSONObject("""{"seq_id":4,"name":"DSC00001.ARW","ext":"ARW","size":5,"mtime":9,"crc32":null}""")
        )
        assertEquals("", entry.crc32Hex)
    }

    @Test
    fun aSameNamePhotoOfAnotherFolderGetsItsFolderNumber() {
        store.recordSynced(record("DSC00001.JPG", "101MSDCF"))

        assertEquals("DSC00001 (102).JPG", store.publishName(CAM, entry(2, "DSC00001.JPG", "102MSDCF")))
        // No clash: today's names.
        assertEquals("DSC00002.JPG", store.publishName(CAM, entry(3, "DSC00002.JPG", "102MSDCF")))
        assertEquals("DSC00001.JPG", store.publishName("other-camera", entry(2, "DSC00001.JPG", "102MSDCF")))
    }

    @Test
    fun aNameIsClaimedBeforeItsRowIsSaved() {
        // Both in one pass: the first row is saved after the second download starts.
        assertEquals("DSC00005.JPG", store.publishName(CAM, entry(1, "DSC00005.JPG", "101MSDCF")))
        assertEquals("DSC00005.JPG", store.publishName(CAM, entry(1, "DSC00005.JPG", "101MSDCF")))
        assertEquals("DSC00005 (102).JPG", store.publishName(CAM, entry(2, "DSC00005.JPG", "102MSDCF")))
    }

    @Test
    fun aLegacyPhotoOfTheSameNameAlsoClashes() {
        store.recordSynced(record("DSC00003.JPG", folder = ""))

        assertEquals("DSC00003 (100).JPG", store.publishName(CAM, entry(1, "DSC00003.JPG", "100MSDCF", crc = "0a0b0c0d")))
        // Without a folder there is nothing to add.
        assertEquals("DSC00003.JPG", store.publishName(CAM, entry(1, "DSC00003.JPG", "", crc = "0a0b0c0d")))
        // Date Form folders keep their number; a name without one is used whole.
        assertEquals("DSC00003 (100).JPG", folderTaggedName("DSC00003.JPG", "10090405"))
        assertEquals("DSC00003 (ABCDEFGH).JPG", folderTaggedName("DSC00003.JPG", "ABCDEFGH"))
    }

    /** The data loss itself: the second DSC00001.JPG was acked without a download. */
    @Test
    fun aPassDownloadsTheSameNameFromANewFolderBeforeItsAck() {
        store.recordSynced(record("DSC00001.JPG", "101MSDCF"))
        val io = StoreIo(store)
        val outcome = LiveSyncPass(
            io,
            listOf(entry(1, "DSC00001.JPG", "101MSDCF"), entry(2, "DSC00001.JPG", "102MSDCF", crc = "0a0b0c0d")),
            LiveSyncSession(),
            PreviewPolicy()
        ).run()

        assertEquals(LiveSyncPass.Outcome.DONE, outcome)
        assertEquals(listOf("ack 1", "full 2", "ack 2"), io.calls)
    }

    /** A camera and phone whose dedup rule is the real SyncStore. */
    private class StoreIo(private val store: SyncStore) : LiveSyncIo {
        val calls = ArrayList<String>()

        override fun isSynced(entry: ManifestEntry) = store.isSynced(CAM, entry)
        override fun hasCachedPreview(entry: ManifestEntry) = false
        override fun fetchPreview(entry: ManifestEntry) = PreviewFetch.NotAvailable
        override fun onPreview(entry: ManifestEntry, jpeg: ByteArray) = Unit

        override fun transfer(entry: ManifestEntry, control: TransferControl): TransferEnd {
            calls.add("full ${entry.seqId}")
            ack(entry, entry.sizeBytes, entry.crc32Hex, control.watermarkCap)
            store.recordSynced(
                SyncedFileRecord(
                    CAM, entry.name, entry.seqId, entry.sizeBytes, entry.crc32Hex,
                    "DCIM/BionzLookLab/${entry.name}", 2_000L, entry.folder
                )
            )
            return TransferEnd.Done(DownloadResult(entry.sizeBytes, entry.crc32Hex, 0L))
        }

        override fun ack(entry: ManifestEntry, sizeBytes: Long, crc32Hex: String, watermarkCap: Int) {
            calls.add("ack ${entry.seqId}")
        }

        override fun pollNew(afterSeq: Int): List<ManifestEntry> = emptyList()
        override fun cameraBytesPending() = -1L
        override fun hasLanded(entry: ManifestEntry) = false
        override fun keepGoing() = true
        override fun publish(view: LiveSyncView) = Unit
        override fun log(message: String) = Unit
    }

    private companion object {
        const val DB_NAME = "bionz_wifisync.db"
        const val CAM = "cam"
        const val SIZE = 9_000_000L
        const val CRC = "01020304"
    }
}

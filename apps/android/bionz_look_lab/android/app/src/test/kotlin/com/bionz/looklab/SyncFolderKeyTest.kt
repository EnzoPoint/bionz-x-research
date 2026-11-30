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
        crc: String = CRC,
        mtime: Long = 0L
    ) = ManifestEntry(seq, name, "JPG", size, mtime, crc, folder)

    /** What the camera lists before it has read the file: no CRC-32 yet. */
    private fun unread(seq: Int, name: String, folder: String, size: Long = SIZE, mtime: Long = 0L) =
        entry(seq, name, folder, size, crc = "", mtime = mtime)

    private fun record(
        name: String,
        folder: String,
        size: Long = SIZE,
        crc: String = CRC,
        mtime: Long = 0L
    ) = SyncedFileRecord(
        cameraId = CAM,
        dcfName = name,
        seqId = 1,
        sizeBytes = size,
        crc32Hex = crc,
        localPath = "DCIM/BionzLookLab/$name",
        syncedAtMs = 1_000L,
        folder = folder,
        mtime = mtime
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

    /**
     * camera_id is the same for every body on one firmware, and a formatted or
     * swapped card starts again at 100MSDCF/DSC00001 (File Number: Reset). The
     * folder and the name together are still not the photo.
     */
    @Test
    fun theSameFolderAndNameWithAnotherSizeIsAnotherPhoto() {
        store.recordSynced(record("DSC00001.JPG", "100MSDCF"))

        assertFalse(store.isSynced(CAM, entry(1, "DSC00001.JPG", "100MSDCF", size = SIZE + 1)))
        assertFalse(store.isSynced(CAM, unread(1, "DSC00001.JPG", "100MSDCF", size = SIZE + 1)))
        // No size in the manifest: nothing to compare, so it is downloaded.
        assertFalse(store.isSynced(CAM, unread(1, "DSC00001.JPG", "100MSDCF", size = 0L)))
    }

    @Test
    fun theSameFolderAndNameWithAnotherCrcIsAnotherPhoto() {
        store.recordSynced(record("DSC00001.JPG", "100MSDCF"))

        // Raw files of one camera often have the very same size.
        assertFalse(store.isSynced(CAM, entry(1, "DSC00001.JPG", "100MSDCF", crc = "0a0b0c0d")))
    }

    @Test
    fun theSameFolderNameAndSizeWithAnotherDateIsAnotherPhoto() {
        // Raw files of one camera often have the very same size, and the
        // camera has not read the new one yet: only its date tells them apart.
        store.recordSynced(record("DSC00001.ARW", "100MSDCF", mtime = 1_000L))

        assertFalse(store.isSynced(CAM, unread(1, "DSC00001.ARW", "100MSDCF", mtime = 2_000L)))
        assertTrue(store.isSynced(CAM, unread(1, "DSC00001.ARW", "100MSDCF", mtime = 1_000L)))
        // A manifest without a date: the size decides.
        assertTrue(store.isSynced(CAM, unread(1, "DSC00001.ARW", "100MSDCF")))
    }

    /**
     * The camera lists a photo while it may still be written, then corrects its
     * size and date. Recorded with the first date, the photo would look like
     * another one at the next listing and be downloaded a second time.
     */
    @Test
    fun aPhotoListedWhileStillWrittenIsNotDownloadedTwice() {
        val listedEarly = unread(1, "DSC00001.ARW", "100MSDCF", size = SIZE / 2, mtime = 1_000L)
        store.recordSynced(
            record("DSC00001.ARW", "100MSDCF", size = SIZE, mtime = recordedMtime(listedEarly, savedBytes = SIZE))
        )

        // After an OFF/ON: its final size and date.
        assertTrue(store.isSynced(CAM, unread(7, "DSC00001.ARW", "100MSDCF", size = SIZE, mtime = 1_002L)))
        // Listed complete, the date is kept and still tells two photos apart.
        val listedWhole = unread(2, "DSC00002.ARW", "100MSDCF", mtime = 1_000L)
        assertEquals(1_000L, recordedMtime(listedWhole, savedBytes = SIZE))
    }

    @Test
    fun aVersion4DatabaseKeepsItsRowsWithoutADate() {
        store.close()
        context.deleteDatabase(DB_NAME)
        val file = context.getDatabasePath(DB_NAME)
        file.parentFile?.mkdirs()
        SQLiteDatabase.openOrCreateDatabase(file, null).use { db ->
            db.execSQL(
                "CREATE TABLE synced_files (camera_id TEXT NOT NULL, folder TEXT NOT NULL DEFAULT '', " +
                    "dcf_name TEXT NOT NULL, seq_id INTEGER NOT NULL, size_bytes INTEGER NOT NULL, " +
                    "crc32 TEXT NOT NULL, local_path TEXT NOT NULL, synced_at_ms INTEGER NOT NULL, " +
                    "hidden INTEGER NOT NULL DEFAULT 0, shown_name TEXT NOT NULL DEFAULT '', " +
                    "PRIMARY KEY (camera_id, dcf_name, folder))"
            )
            db.execSQL("CREATE TABLE watermarks (camera_id TEXT PRIMARY KEY, ack_seq INTEGER NOT NULL)")
            db.execSQL(
                "INSERT INTO synced_files VALUES ('$CAM', '100MSDCF', 'DSC00001.JPG', 7, $SIZE, '$CRC', " +
                    "'DCIM/BionzLookLab/DSC00001.JPG', 5000, 0, 'DSC00001.JPG')"
            )
            db.version = 4
        }

        store = SyncStore(context)

        assertEquals(listOf("DSC00001.JPG"), store.recentFiles().map { it.dcfName })
        // No date on the old row: the size decides, whatever date the camera gives.
        assertTrue(store.isSynced(CAM, unread(1, "DSC00001.JPG", "100MSDCF", mtime = 2_000L)))
        assertFalse(store.isSynced(CAM, unread(1, "DSC00001.JPG", "100MSDCF", size = SIZE + 1, mtime = 2_000L)))
        // New rows keep their date.
        store.recordSynced(record("DSC00002.JPG", "100MSDCF", mtime = 3_000L))
        assertFalse(store.isSynced(CAM, unread(2, "DSC00002.JPG", "100MSDCF", mtime = 4_000L)))
    }

    @Test
    fun theSamePhotoOfferedAgainIsAckedWithoutADownload() {
        store.recordSynced(record("DSC00001.JPG", "100MSDCF"))

        // After an OFF/ON the camera lists the card again, CRC-32 not read yet.
        assertTrue(store.isSynced(CAM, unread(1, "DSC00001.JPG", "100MSDCF")))
        assertTrue(store.isSynced(CAM, entry(1, "DSC00001.JPG", "100MSDCF", crc = "null")))
        assertTrue(store.isSynced(CAM, entry(1, "DSC00001.JPG", "100MSDCF")))
        assertTrue(store.isSynced(CAM, entry(1, "DSC00001.JPG", "100MSDCF", crc = CRC.uppercase())))
    }

    /** The data loss itself: a new photo acked because an old one had its folder and name. */
    @Test
    fun aPassDownloadsANewPhotoThatReusesAFolderAndName() {
        store.recordSynced(record("DSC00001.JPG", "100MSDCF"))
        val io = StoreIo(store)
        val outcome = LiveSyncPass(
            io,
            listOf(unread(1, "DSC00001.JPG", "100MSDCF", size = SIZE + 4096)),
            LiveSyncSession(),
            PreviewPolicy()
        ).run()

        assertEquals(LiveSyncPass.Outcome.DONE, outcome)
        assertEquals(listOf("full 1", "ack 1"), io.calls)
    }

    @Test
    fun aLegacyRowWithAnotherSizeCrcOrDateIsDownloaded() {
        store.recordSynced(record("DSC00001.JPG", folder = "", mtime = 1_000L))

        assertFalse(store.isSynced(CAM, entry(1, "DSC00001.JPG", "102MSDCF", size = SIZE + 1)))
        assertFalse(store.isSynced(CAM, entry(1, "DSC00001.JPG", "102MSDCF", crc = "0a0b0c0d")))
        assertFalse(store.isSynced(CAM, unread(1, "DSC00001.JPG", "102MSDCF", mtime = 2_000L)))
        // An older camera (no folder) after a File Number Reset.
        assertFalse(store.isSynced(CAM, entry(1, "DSC00001.JPG", "", crc = "0a0b0c0d")))
        // None of these took the row.
        assertEquals(listOf(""), store.recentFiles().map { it.folder })
    }

    /**
     * Photos saved while the camera sent no folder, then a camera that does:
     * it lists the card without CRC-32, and the whole card must not come
     * again as second copies ("DSC00001 (100).JPG").
     */
    @Test
    fun legacyRowsAreTheSameFilesOnceTheCameraSendsFolders() {
        store.recordSynced(record("DSC00001.JPG", folder = "", mtime = 1_000L))
        store.recordSynced(record("DSC00002.JPG", folder = "")) // saved before dates
        val io = StoreIo(store)
        val outcome = LiveSyncPass(
            io,
            listOf(
                unread(1, "DSC00001.JPG", "100MSDCF", mtime = 1_000L),
                unread(2, "DSC00002.JPG", "100MSDCF", mtime = 5_000L),
                unread(3, "DSC00003.JPG", "100MSDCF", mtime = 6_000L)
            ),
            LiveSyncSession(),
            PreviewPolicy()
        ).run()

        assertEquals(LiveSyncPass.Outcome.DONE, outcome)
        // Acked without a download; only the new photo comes.
        assertEquals(listOf("ack 1", "ack 2", "full 3", "ack 3"), io.calls)
        // The rows took the folder (and the date they lacked): one file each.
        val rows = HashMap<String, Pair<String, Long>>()
        store.readableDatabase.rawQuery("SELECT dcf_name, folder, mtime FROM synced_files", null).use { c ->
            while (c.moveToNext()) rows[c.getString(0)] = c.getString(1) to c.getLong(2)
        }
        assertEquals("100MSDCF" to 1_000L, rows["DSC00001.JPG"])
        assertEquals("100MSDCF" to 5_000L, rows["DSC00002.JPG"])
        assertEquals(3, store.totalCount())
        // A row taken by one folder is not another folder's photo of that name.
        assertFalse(store.isSynced(CAM, unread(4, "DSC00001.JPG", "101MSDCF", mtime = 9_000L)))
        assertFalse(store.isSynced(CAM, unread(4, "DSC00002.JPG", "101MSDCF")))
        assertEquals("DSC00002 (101).JPG", store.publishName(CAM, unread(4, "DSC00002.JPG", "101MSDCF")))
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

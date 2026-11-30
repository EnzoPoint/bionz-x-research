package com.bionz.looklab

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import java.util.Locale

class SyncStore(context: Context) :
    SQLiteOpenHelper(context.applicationContext, DB_NAME, null, DB_VERSION) {

    /** Folders [publishName] has named a photo for, by camera_id and DCF name. */
    private val claimed = HashMap<Pair<String, String>, HashSet<String>>()

    override fun onCreate(db: SQLiteDatabase) {
        createSyncedFiles(db)
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS watermarks (
                camera_id TEXT PRIMARY KEY,
                ack_seq INTEGER NOT NULL
            )
            """.trimIndent()
        )
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        if (oldVersion < 2) {
            // Version 2: forgotten photos are hidden, not deleted, so the app
            // still knows they were received (isSynced).
            db.execSQL("ALTER TABLE synced_files ADD COLUMN hidden INTEGER NOT NULL DEFAULT 0")
        }
        if (oldVersion < 3) {
            // Version 3: a file is keyed by its DCF folder too, since two folders
            // can hold the same name (File Number Reset, a new folder). Rows of
            // version 2 keep an unknown folder ("").
            db.execSQL("ALTER TABLE synced_files RENAME TO synced_files_v2")
            createSyncedFiles(db)
            db.execSQL(
                """
                INSERT INTO synced_files ($COLUMNS)
                SELECT camera_id, '', dcf_name, seq_id, size_bytes, crc32, local_path, synced_at_ms, hidden
                FROM synced_files_v2
                """.trimIndent()
            )
            db.execSQL("DROP TABLE synced_files_v2")
        }
        if (oldVersion < 4) {
            // Version 4: the name a photo was saved under, which differs from
            // its DCF name when another folder's photo has that name. Older
            // rows were saved under their DCF name.
            if (!hasColumn(db, "shown_name")) {
                db.execSQL("ALTER TABLE synced_files ADD COLUMN shown_name TEXT NOT NULL DEFAULT ''")
            }
            db.execSQL("UPDATE synced_files SET shown_name = dcf_name WHERE shown_name = ''")
        }
        if (oldVersion < 5) {
            // Version 5: the file's date on the card, as the manifest gives it
            // (0: unknown, older rows). With the size it tells two photos of
            // the same folder and name apart; see [isSynced].
            if (!hasColumn(db, "mtime")) {
                db.execSQL("ALTER TABLE synced_files ADD COLUMN mtime INTEGER NOT NULL DEFAULT 0")
            }
        }
    }

    /** A table created during this upgrade (version 3) already has the newest columns. */
    private fun hasColumn(db: SQLiteDatabase, name: String): Boolean =
        db.rawQuery("PRAGMA table_info(synced_files)", null).use { c ->
            generateSequence { if (c.moveToNext()) c.getString(1) else null }.any { it == name }
        }

    private fun createSyncedFiles(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS synced_files (
                camera_id TEXT NOT NULL,
                folder TEXT NOT NULL DEFAULT '',
                dcf_name TEXT NOT NULL,
                seq_id INTEGER NOT NULL,
                size_bytes INTEGER NOT NULL,
                crc32 TEXT NOT NULL,
                local_path TEXT NOT NULL,
                synced_at_ms INTEGER NOT NULL,
                hidden INTEGER NOT NULL DEFAULT 0,
                shown_name TEXT NOT NULL DEFAULT '',
                mtime INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (camera_id, dcf_name, folder)
            )
            """.trimIndent()
        )
    }

    /**
     * Whether the phone already keeps the file [entry] offers, hidden photos
     * included; only then may the camera be acked without a download.
     *
     * A row of the same folder and name counts only with the same size, and
     * with the same CRC-32 and the same date wherever both sides know them:
     * camera_id is the same for every body on one firmware, and a formatted or
     * swapped card starts again at the same folder and number (File Number:
     * Reset), so the folder and the name together are still not the photo.
     * After an OFF/ON the camera lists the card again without CRC-32; size and
     * date then decide, and rows saved before version 5 (no date) by size.
     *
     * A row of unknown folder (saved before folders, or from a camera that
     * does not send them) counts with the same name, size and CRC-32, and so
     * does a row of any folder for a camera that sends none. Once the
     * camera sends folders, such a row also counts for an entry of a folder
     * with the same name and size, and the same CRC-32 and date wherever both
     * sides know them (the camera lists a card without CRC-32 at first, so
     * the CRC alone would download the whole card again); the row then takes
     * that folder ([adoptLegacyRow]), so it never counts for a second folder.
     */
    @Synchronized
    fun isSynced(cameraId: String, entry: ManifestEntry): Boolean {
        if (entry.sizeBytes <= 0L) return false
        val crc = entry.crc32Hex.lowercase(Locale.US)
        val crcKnown = KNOWN_CRC.matches(crc)
        if (entry.folder.isNotEmpty()) {
            if (sameFolderRowMatches(cameraId, entry, if (crcKnown) crc else null)) return true
            if (adoptLegacyRow(cameraId, entry, if (crcKnown) crc else null)) return true
        }
        if (!crcKnown) return false
        // A camera that sends no folder (back to such a build included) cannot
        // tell folders apart: a row of any folder with these bytes counts.
        val rowFolder = if (entry.folder.isEmpty()) "" else "AND folder = ''"
        return hasRow(
            "camera_id = ? AND dcf_name = ? $rowFolder AND size_bytes = ? AND crc32 = ?",
            arrayOf(cameraId, entry.name, entry.sizeBytes.toString(), crc)
        )
    }

    /**
     * A row of unknown folder holding [entry]'s file, as far as both sides can
     * tell (same name and size; same CRC-32 and date where both know them),
     * takes [entry]'s folder and date. True when one did.
     */
    private fun adoptLegacyRow(cameraId: String, entry: ManifestEntry, knownCrc: String?): Boolean {
        var rowId = -1L
        readableDatabase.rawQuery(
            "SELECT rowid, crc32, mtime FROM synced_files " +
                "WHERE camera_id = ? AND dcf_name = ? AND folder = '' AND size_bytes = ?",
            arrayOf(cameraId, entry.name, entry.sizeBytes.toString())
        ).use { cursor ->
            while (cursor.moveToNext()) {
                val rowCrc = cursor.getString(1).lowercase(Locale.US)
                val rowMtime = cursor.getLong(2)
                if (knownCrc != null && KNOWN_CRC.matches(rowCrc) && rowCrc != knownCrc) continue
                if (entry.mtime != 0L && rowMtime != 0L && rowMtime != entry.mtime) continue
                rowId = cursor.getLong(0)
                break
            }
        }
        if (rowId < 0L) return false
        writableDatabase.execSQL(
            "UPDATE OR IGNORE synced_files SET folder = ?, " +
                "mtime = CASE WHEN mtime = 0 THEN ? ELSE mtime END WHERE rowid = ?",
            arrayOf<Any>(entry.folder, entry.mtime, rowId)
        )
        return true
    }

    /** The row of [entry]'s folder and name holds the same file, as far as both sides can tell. */
    private fun sameFolderRowMatches(cameraId: String, entry: ManifestEntry, knownCrc: String?): Boolean {
        readableDatabase.rawQuery(
            "SELECT crc32, mtime FROM synced_files " +
                "WHERE camera_id = ? AND dcf_name = ? AND folder = ? AND size_bytes = ? LIMIT 1",
            arrayOf(cameraId, entry.name, entry.folder, entry.sizeBytes.toString())
        ).use { cursor ->
            if (!cursor.moveToFirst()) return false
            val rowCrc = cursor.getString(0).lowercase(Locale.US)
            val rowMtime = cursor.getLong(1)
            if (knownCrc != null && KNOWN_CRC.matches(rowCrc) && rowCrc != knownCrc) return false
            if (entry.mtime != 0L && rowMtime != 0L && rowMtime != entry.mtime) return false
            return true
        }
    }

    /** A row of any folder holds this name with this size and CRC-32. */
    @Synchronized
    fun hasSameFile(cameraId: String, dcfName: String, sizeBytes: Long, crc32Hex: String): Boolean =
        hasRow(
            "camera_id = ? AND dcf_name = ? AND size_bytes = ? AND crc32 = ?",
            arrayOf(cameraId, dcfName, sizeBytes.toString(), crc32Hex.lowercase(Locale.US))
        )

    /**
     * MediaStore name for [entry], claimed before its download: the DCF name,
     * or "DSC00001 (102).JPG" when a photo of the same name from another folder
     * (or of unknown folder) is already saved or being saved for this camera.
     * The claim lets a same-name photo of the same pass see this one before its
     * row is written. Without a folder the DCF name is kept.
     */
    @Synchronized
    fun publishName(cameraId: String, entry: ManifestEntry): String {
        val folders = claimed.getOrPut(cameraId to entry.name) { HashSet() }
        val clash = entry.folder.isNotEmpty() && (
            folders.any { it != entry.folder } ||
                hasRow("camera_id = ? AND dcf_name = ? AND folder != ?", arrayOf(cameraId, entry.name, entry.folder))
            )
        folders.add(entry.folder)
        return if (clash) folderTaggedName(entry.name, entry.folder) else entry.name
    }

    private fun hasRow(where: String, args: Array<String>): Boolean {
        readableDatabase.rawQuery("SELECT 1 FROM synced_files WHERE $where LIMIT 1", args).use { cursor ->
            return cursor.moveToFirst()
        }
    }

    /** Where the newest photo named [dcfName] was saved (a path or a content URI), or null. */
    @Synchronized
    fun localPathOf(dcfName: String): String? {
        // The app's name for a photo is the name it was saved under.
        readableDatabase.rawQuery(
            "SELECT local_path FROM synced_files WHERE shown_name = ? ORDER BY synced_at_ms DESC LIMIT 1",
            arrayOf(dcfName)
        ).use { cursor ->
            return if (cursor.moveToFirst()) cursor.getString(0) else null
        }
    }

    @Synchronized
    fun getWatermark(cameraId: String): Int {
        readableDatabase.rawQuery(
            "SELECT ack_seq FROM watermarks WHERE camera_id = ? LIMIT 1",
            arrayOf(cameraId)
        ).use { cursor ->
            return if (cursor.moveToFirst()) cursor.getInt(0) else 0
        }
    }

    @Synchronized
    fun updateWatermark(cameraId: String, ackSeq: Int) {
        val current = getWatermark(cameraId)
        val merged = maxOf(current, ackSeq)
        val cv = ContentValues().apply {
            put("camera_id", cameraId)
            put("ack_seq", merged)
        }
        writableDatabase.insertWithOnConflict(
            "watermarks",
            null,
            cv,
            SQLiteDatabase.CONFLICT_REPLACE
        )
    }

    @Synchronized
    fun resetWatermark(cameraId: String, ackSeq: Int = 0) {
        val cv = ContentValues().apply {
            put("camera_id", cameraId)
            put("ack_seq", ackSeq)
        }
        writableDatabase.insertWithOnConflict(
            "watermarks",
            null,
            cv,
            SQLiteDatabase.CONFLICT_REPLACE
        )
    }

    @Synchronized
    fun recordSynced(record: SyncedFileRecord) {
        val cv = ContentValues().apply {
            put("camera_id", record.cameraId)
            put("folder", record.folder)
            put("dcf_name", record.dcfName)
            put("seq_id", record.seqId)
            put("size_bytes", record.sizeBytes)
            put("crc32", record.crc32Hex)
            put("local_path", record.localPath)
            put("synced_at_ms", record.syncedAtMs)
            put("shown_name", record.shownName)
            put("mtime", record.mtime)
        }
        writableDatabase.insertWithOnConflict(
            "synced_files",
            null,
            cv,
            SQLiteDatabase.CONFLICT_REPLACE
        )
    }

    @Synchronized
    fun totalCount(): Int {
        readableDatabase.rawQuery("SELECT COUNT(*) FROM synced_files WHERE hidden = 0", null).use { cursor ->
            return if (cursor.moveToFirst()) cursor.getInt(0) else 0
        }
    }

    /** Newest photos the app lists, of one camera or of all when [cameraId] is null. */
    @Synchronized
    fun recentFiles(limit: Int = 50, cameraId: String? = null): List<SyncedFileRecord> {
        val out = ArrayList<SyncedFileRecord>()
        val byCamera = if (cameraId == null) "" else "AND camera_id = ?"
        val args = listOfNotNull(cameraId, limit.toString()).toTypedArray()
        readableDatabase.rawQuery(
            """
            SELECT camera_id, dcf_name, seq_id, size_bytes, crc32, local_path, synced_at_ms, folder, shown_name
            FROM synced_files
            WHERE hidden = 0 $byCamera
            ORDER BY synced_at_ms DESC
            LIMIT ?
            """.trimIndent(),
            args
        ).use { cursor ->
            while (cursor.moveToNext()) {
                out.add(
                    SyncedFileRecord(
                        cameraId = cursor.getString(0),
                        dcfName = cursor.getString(1),
                        seqId = cursor.getInt(2),
                        sizeBytes = cursor.getLong(3),
                        crc32Hex = cursor.getString(4),
                        localPath = cursor.getString(5),
                        syncedAtMs = cursor.getLong(6),
                        folder = cursor.getString(7),
                        shownName = cursor.getString(8).ifEmpty { cursor.getString(1) }
                    )
                )
            }
        }
        return out
    }

    /** One row per camera that has listed photos, most recent first. */
    @Synchronized
    fun cameraHistory(): List<Map<String, Any>> {
        val out = ArrayList<Map<String, Any>>()
        readableDatabase.rawQuery(
            """
            SELECT camera_id, COUNT(*), MAX(synced_at_ms)
            FROM synced_files
            WHERE hidden = 0
            GROUP BY camera_id
            ORDER BY MAX(synced_at_ms) DESC
            """.trimIndent(),
            null
        ).use { cursor ->
            while (cursor.moveToNext()) {
                out.add(
                    mapOf(
                        "cameraId" to cursor.getString(0),
                        "count" to cursor.getInt(1),
                        "lastSyncedAtMs" to cursor.getLong(2)
                    )
                )
            }
        }
        return out
    }

    /**
     * Hides one camera's photos from the app's lists. The rows stay, so
     * isSynced still knows them and a photo the camera offers again is
     * skipped instead of downloaded twice. Files stay in the phone's gallery.
     */
    @Synchronized
    fun forgetCamera(cameraId: String): Int = hide("camera_id = ? AND hidden = 0", arrayOf(cameraId))

    /** Hides every camera's photos; see [forgetCamera]. */
    @Synchronized
    fun clearHistory(): Int = hide("hidden = 0", null)

    private fun hide(where: String, args: Array<String>?): Int {
        val cv = ContentValues().apply { put("hidden", 1) }
        return writableDatabase.update("synced_files", cv, where, args)
    }

    companion object {
        /**
         * Opens the store for [block] and closes it after, also when [block]
         * throws: for a one-off read or write outside the sync service, which
         * keeps its own store open.
         */
        fun <T> open(context: Context, block: (SyncStore) -> T): T {
            val store = SyncStore(context)
            try {
                return block(store)
            } finally {
                store.close()
            }
        }

        private const val DB_NAME = "bionz_wifisync.db"
        private const val DB_VERSION = 5
        private const val COLUMNS =
            "camera_id, folder, dcf_name, seq_id, size_bytes, crc32, local_path, synced_at_ms, hidden"
        private val KNOWN_CRC = Regex("[0-9a-f]{8}")
    }
}

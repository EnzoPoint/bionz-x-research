package com.bionz.looklab

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper

class SyncStore(context: Context) :
    SQLiteOpenHelper(context.applicationContext, DB_NAME, null, DB_VERSION) {

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            """
            CREATE TABLE IF NOT EXISTS synced_files (
                camera_id TEXT NOT NULL,
                dcf_name TEXT NOT NULL,
                seq_id INTEGER NOT NULL,
                size_bytes INTEGER NOT NULL,
                crc32 TEXT NOT NULL,
                local_path TEXT NOT NULL,
                synced_at_ms INTEGER NOT NULL,
                hidden INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (camera_id, dcf_name)
            )
            """.trimIndent()
        )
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
    }

    /** True for every photo ever received, hidden ones included. */
    @Synchronized
    fun isSynced(cameraId: String, dcfName: String): Boolean {
        readableDatabase.rawQuery(
            "SELECT 1 FROM synced_files WHERE camera_id = ? AND dcf_name = ? LIMIT 1",
            arrayOf(cameraId, dcfName)
        ).use { cursor ->
            return cursor.moveToFirst()
        }
    }

    /** Where the newest photo named [dcfName] was saved (a path or a content URI), or null. */
    @Synchronized
    fun localPathOf(dcfName: String): String? {
        readableDatabase.rawQuery(
            "SELECT local_path FROM synced_files WHERE dcf_name = ? ORDER BY synced_at_ms DESC LIMIT 1",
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
            put("dcf_name", record.dcfName)
            put("seq_id", record.seqId)
            put("size_bytes", record.sizeBytes)
            put("crc32", record.crc32Hex)
            put("local_path", record.localPath)
            put("synced_at_ms", record.syncedAtMs)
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
            SELECT camera_id, dcf_name, seq_id, size_bytes, crc32, local_path, synced_at_ms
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
                        syncedAtMs = cursor.getLong(6)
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
        private const val DB_NAME = "bionz_wifisync.db"
        private const val DB_VERSION = 2
    }
}

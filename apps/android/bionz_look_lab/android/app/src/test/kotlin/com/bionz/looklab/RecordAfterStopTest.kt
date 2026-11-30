package com.bionz.looklab

import android.content.Context
import java.io.File
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/**
 * Stop does not abort a download in flight: on a camera Wi-Fi joined by hand
 * the file can finish, and be saved, after the service was destroyed. It must
 * still be recorded, and its staged copy released: the next start saves every
 * staged copy without a record to the gallery, a second time for this one.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class RecordAfterStopTest {
    private lateinit var context: Context

    @Before
    fun setUp() {
        context = RuntimeEnvironment.getApplication()
        context.deleteDatabase(DB_NAME)
    }

    @After
    fun tearDown() {
        context.deleteDatabase(DB_NAME)
        File(context.filesDir, "verified").deleteRecursively()
    }

    @Test
    fun aPhotoSavedAfterTheServiceWasDestroyedIsStillRecorded() {
        val service = Robolectric.buildService(WifiSyncForegroundService::class.java).create().get()
        val entry = ManifestEntry(3, "DSC00003.JPG", "JPG", 5L, 1_000L, "", "100MSDCF")
        val staged = IncomingFiles(context.filesDir).stagedOf("cam", entry).apply {
            parentFile!!.mkdirs()
            writeText("photo")
        }
        // Stop, then the service goes: its executors no longer take work.
        service.onDestroy()

        service.recordReceived(
            cameraId = "cam",
            entry = entry,
            shownName = entry.name,
            dl = DownloadResult(5L, "01020304", 0L),
            savedPath = "DCIM/BionzLookLab/DSC00003.JPG",
            verifiedFile = staged,
            finalMbs = 1.0,
            dlMs = 1L,
            pubMs = 1L
        )

        val store = SyncStore(context)
        try {
            assertTrue("recorded", store.isSynced("cam", entry))
            assertEquals(listOf("DSC00003.JPG"), store.recentFiles().map { it.dcfName })
        } finally {
            store.close()
        }
        assertFalse("no staged copy left for the next start to save again", staged.exists())
    }

    private companion object {
        const val DB_NAME = "bionz_wifisync.db"
    }
}

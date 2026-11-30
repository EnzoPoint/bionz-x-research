package com.bionz.looklab

import android.content.Context
import android.net.Uri
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/** The chosen folder as Settings and the service see it (SaveFolder.kt). */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class SaveFolderTest {
    private lateinit var context: Context
    private lateinit var syncStore: SyncStore

    private val pictures =
        Uri.parse("content://com.android.externalstorage.documents/tree/primary%3APictures%2FBIONZ%20Look%20Lab")
    private val sdCard =
        Uri.parse("content://com.android.externalstorage.documents/tree/1A2B-3C4D%3ADCIM")

    @Before
    fun setUp() {
        context = RuntimeEnvironment.getApplication()
        context.deleteDatabase("bionz_wifisync.db")
        syncStore = SyncStore(context)
        SaveFolderStore(context).clear()
    }

    @After
    fun tearDown() {
        syncStore.close()
        context.deleteDatabase("bionz_wifisync.db")
    }

    @Test
    fun withoutAChosenFolderPhotosGoToTheGalleryAsBefore() {
        assertNull(SaveFolderStore(context).treeUri)
        assertNull(SaveFolder.saverFor(context) {})

        val location = SaveFolder.location(context)
        assertEquals(false, location["custom"])
        assertEquals(listOf("DCIM", "BionzLookLab"), location["path"])
        assertEquals(true, location["available"])
    }

    @Test
    fun aChosenFolderIsKeptUntilTheGalleryIsChosenAgain() {
        val store = SaveFolderStore(context)
        store.choose(pictures)
        assertEquals(pictures, SaveFolderStore(context).treeUri)

        store.clear()
        assertNull(SaveFolderStore(context).treeUri)
    }

    @Test
    fun aFailedSaveShowsUntilTheFolderWorksOrIsChosenAgain() {
        val store = SaveFolderStore(context)
        store.choose(pictures)
        assertFalse(store.folderFailed)

        assertTrue(store.noteResult(pictures, failed = true))
        assertFalse(store.noteResult(pictures, failed = true))
        assertTrue(store.folderFailed)

        assertTrue(store.noteResult(pictures, failed = false))
        assertFalse(store.folderFailed)

        store.noteResult(pictures, failed = true)
        store.choose(pictures)
        assertFalse(store.folderFailed)
    }

    @Test
    fun aFailureOfThePreviousFolderDoesNotMarkTheNewOne() {
        val store = SaveFolderStore(context)
        store.choose(sdCard)
        // The service was still saving to the old folder when another was chosen.
        store.noteResult(pictures, failed = true)
        assertFalse(store.folderFailed)
    }

    @Test
    fun aFolderWithoutItsPermissionIsShownAsNotAvailable() {
        // Chosen, then the permission was revoked (or the SD card removed).
        SaveFolderStore(context).choose(pictures)

        val location = SaveFolder.location(context)
        assertEquals(true, location["custom"])
        assertEquals("phone", location["volume"])
        assertEquals(listOf("Pictures", "BIONZ Look Lab"), location["path"])
        assertEquals(false, location["available"])
    }

    @Test
    fun aFolderOnAnSdCardNamesItsVolume() {
        SaveFolderStore(context).choose(sdCard)

        val location = SaveFolder.location(context)
        assertEquals("removable", location["volume"])
        assertEquals(listOf("DCIM"), location["path"])
    }

    @Test
    fun photosSavedToAFolderAreFoundByName() {
        val doc = "content://com.android.externalstorage.documents/tree/primary%3APictures/document/primary%3APictures%2FDSC01844.ARW"
        syncStore.recordSynced(record("DSC01844.ARW", doc, 2_000L))
        syncStore.recordSynced(record("DSC01843.ARW", "DCIM/BionzLookLab/DSC01843.ARW", 1_000L))

        assertEquals(Uri.parse(doc), SaveFolder.savedDocument(context, "DSC01844.ARW", syncStore))
        // In the gallery: found by name in MediaStore, as before.
        assertNull(SaveFolder.savedDocument(context, "DSC01843.ARW", syncStore))
        assertNull(SaveFolder.savedDocument(context, "DSC09999.ARW", syncStore))
    }

    @Test
    fun theNewestPhotoOfAReusedNameWins() {
        val doc = "content://com.android.externalstorage.documents/tree/x/document/primary%3AX%2FDSC00001.ARW"
        syncStore.recordSynced(record("DSC00001.ARW", doc, 1_000L, camera = "old"))
        syncStore.recordSynced(record("DSC00001.ARW", "DCIM/BionzLookLab/DSC00001.ARW", 2_000L, camera = "new"))

        assertEquals("DCIM/BionzLookLab/DSC00001.ARW", syncStore.localPathOf("DSC00001.ARW"))
        assertNull(SaveFolder.savedDocument(context, "DSC00001.ARW", syncStore))
    }

    private fun record(name: String, path: String, atMs: Long, camera: String = "a6c5b626") =
        SyncedFileRecord(
            cameraId = camera,
            dcfName = name,
            seqId = 1,
            sizeBytes = 24_000_000L,
            crc32Hex = "01020304",
            localPath = path,
            syncedAtMs = atMs
        )
}

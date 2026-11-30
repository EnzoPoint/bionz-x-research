package com.bionz.looklab

import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.io.OutputStream
import java.nio.file.Files
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test

/** The save, fallback, ack and record rules of a received photo (PhotoStorage.kt). */
class PhotoStorageTest {

    /** An in-memory document folder; [failOn] makes one operation throw. */
    private class FakeFolder(var failOn: String? = null) : DocumentFolder {
        val files = LinkedHashMap<String, ByteArray>()
        var reportedSize: ((String) -> Long?)? = null

        private fun check(op: String) {
            if (failOn == op) throw IOException("$op failed")
        }

        override fun create(displayName: String): String {
            check("create")
            var name = displayName
            var n = 1
            while (files.containsKey(name)) name = "$displayName (${n++})"
            files[name] = ByteArray(0)
            return name
        }

        override fun openForWrite(doc: String): OutputStream {
            check("open")
            return object : ByteArrayOutputStream() {
                override fun write(b: ByteArray, off: Int, len: Int) {
                    if (failOn == "write" && size() > 0) throw IOException("card removed")
                    super.write(b, off, len)
                }

                override fun close() {
                    files[doc] = toByteArray()
                }
            }
        }

        override fun size(doc: String): Long? =
            reportedSize?.invoke(doc) ?: files[doc]?.size?.toLong()

        override fun rename(doc: String, displayName: String): String {
            check("rename")
            val bytes = files.remove(doc) ?: throw FileNotFoundException(doc)
            val stem = displayName.substringBeforeLast('.')
            val ext = displayName.substringAfterLast('.')
            var name = displayName
            var n = 1
            while (files.containsKey(name)) name = "$stem (${n++}).$ext"
            files[name] = bytes
            return name
        }

        override fun delete(doc: String) {
            files.remove(doc)
        }
    }

    /** A destination that records what it saved, or throws [error]. */
    private class FakeDestination(val prefix: String, var error: Exception? = null) : PhotoDestination {
        val saved = ArrayList<String>()

        override fun save(file: File, name: String): String {
            error?.let { throw it }
            saved.add(name)
            return "$prefix/$name"
        }
    }

    private lateinit var dir: File
    private lateinit var photo: File

    @Before
    fun setUp() {
        dir = Files.createTempDirectory("photo-storage").toFile()
        // Larger than one copy buffer, so a write can fail half way.
        photo = File(dir, "DSC01844.ARW").apply { writeBytes(ByteArray(600_000) { (it % 251).toByte() }) }
    }

    @After
    fun tearDown() {
        dir.deleteRecursively()
    }

    // ---- Copy into the chosen folder ----

    @Test
    fun aPhotoIsCopiedUnderItsOwnNameOnceComplete() {
        val folder = FakeFolder()

        val location = FolderDestination(folder).save(photo, "DSC01844.ARW")

        assertEquals("DSC01844.ARW", location)
        assertEquals(listOf("DSC01844.ARW"), folder.files.keys.toList())
        assertArrayEquals(photo.readBytes(), folder.files["DSC01844.ARW"])
    }

    @Test
    fun aPhotoNeverReplacesAFileOfTheSameName() {
        val folder = FakeFolder()
        folder.files["DSC01844.ARW"] = byteArrayOf(1, 2, 3)

        val location = FolderDestination(folder).save(photo, "DSC01844.ARW")

        assertEquals("DSC01844 (1).ARW", location)
        assertArrayEquals(byteArrayOf(1, 2, 3), folder.files["DSC01844.ARW"])
    }

    @Test
    fun aWriteThatFailsLeavesNothingInTheFolder() {
        for (op in listOf("open", "write", "rename")) {
            val folder = FakeFolder(failOn = op)
            try {
                FolderDestination(folder).save(photo, "DSC01844.ARW")
                fail("$op: the save must fail")
            } catch (_: IOException) {
            }
            assertTrue("$op left ${folder.files.keys}", folder.files.isEmpty())
        }
    }

    @Test
    fun aShortCopyIsNotKept() {
        val folder = FakeFolder()
        folder.reportedSize = { 1024L }

        try {
            FolderDestination(folder).save(photo, "DSC01844.ARW")
            fail("a short copy must fail")
        } catch (e: IOException) {
            assertTrue(e.message!!.contains("kept 1024"))
        }
        assertTrue(folder.files.isEmpty())
    }

    // ---- Fallback to the gallery ----

    @Test
    fun theChosenFolderGetsThePhotoWhenItWorks() {
        val folder = FakeDestination("tree")
        val gallery = FakeDestination("DCIM/BionzLookLab")
        val results = ArrayList<Exception?>()

        val saved = PhotoSaver(folder, gallery) { results.add(it) }.save(photo, "DSC01844.ARW")

        assertEquals(SavedPhoto("tree/DSC01844.ARW", inChosenFolder = true), saved)
        assertTrue(gallery.saved.isEmpty())
        assertEquals(listOf<Exception?>(null), results)
    }

    @Test
    fun anUnavailableFolderSendsThePhotoToTheGallery() {
        // Permission revoked, SD card removed: the provider refuses the folder.
        for (error in listOf(SecurityException("permission revoked"), FileNotFoundException("no volume"))) {
            val folder = FakeDestination("tree", error)
            val gallery = FakeDestination("DCIM/BionzLookLab")
            val results = ArrayList<Exception?>()

            val saved = PhotoSaver(folder, gallery) { results.add(it) }.save(photo, "DSC01844.ARW")

            assertEquals(SavedPhoto("DCIM/BionzLookLab/DSC01844.ARW", inChosenFolder = false), saved)
            assertEquals(listOf("DSC01844.ARW"), gallery.saved)
            assertEquals(1, results.size)
            assertSame(error, results[0])
        }
    }

    @Test
    fun aFolderThatFailsHalfWayAlsoFallsBack() {
        val folder = FakeFolder(failOn = "write")
        val gallery = FakeDestination("DCIM/BionzLookLab")

        val saved = PhotoSaver(FolderDestination(folder), gallery) {}.save(photo, "DSC01844.ARW")

        assertFalse(saved.inChosenFolder)
        assertTrue(folder.files.isEmpty())
        assertEquals(listOf("DSC01844.ARW"), gallery.saved)
    }

    // ---- Save, then ack, then record (saveAckRecord, the sync's one path) ----

    /** What saveAckRecord did, in order; [ackError] makes the ack throw. */
    private inner class Steps(
        val saver: PhotoSaver = PhotoSaver(FakeDestination("tree"), FakeDestination("DCIM/BionzLookLab")) {},
        var ackError: Exception? = null
    ) {
        val calls = ArrayList<String>()

        fun run(): SavedPhoto = saveAckRecord(
            staged = photo,
            save = { saver.save(photo, "DSC01844.ARW").also { calls.add("save ${it.location}") } },
            ack = {
                calls.add("ack")
                ackError?.let { throw it }
            },
            record = { calls.add("record ${it.location}") },
            discard = { calls.add("discard ${it.location}") }
        )

        /** Runs, and checks the failure that comes out is [expected] itself. */
        fun runFailing(expected: Exception) {
            try {
                run()
                fail("${expected.message}: must be rethrown")
            } catch (e: Exception) {
                assertSame(expected, e)
            }
        }
    }

    @Test
    fun aPhotoIsSavedThenAckedThenRecorded() {
        val steps = Steps()

        val saved = steps.run()

        assertEquals(listOf("save tree/DSC01844.ARW", "ack", "record tree/DSC01844.ARW"), steps.calls)
        assertEquals(SavedPhoto("tree/DSC01844.ARW", inChosenFolder = true), saved)
        assertTrue("the record step owns the staged copy", photo.exists())
    }

    @Test
    fun aFallbackSaveIsStillAckedAndRecorded() {
        val steps = Steps(
            PhotoSaver(
                FakeDestination("tree", SecurityException("permission revoked")),
                FakeDestination("DCIM/BionzLookLab")
            ) {}
        )

        val saved = steps.run()

        assertFalse(saved.inChosenFolder)
        assertEquals(
            listOf("save DCIM/BionzLookLab/DSC01844.ARW", "ack", "record DCIM/BionzLookLab/DSC01844.ARW"),
            steps.calls
        )
    }

    @Test
    fun aPhotoSavedNowhereIsNotAckedAndItsStagedCopyStays() {
        // The gallery write fails too (storage full): the camera keeps the photo.
        val galleryError = IOException("storage full")
        val steps = Steps(
            PhotoSaver(
                FakeDestination("tree", SecurityException("permission revoked")),
                FakeDestination("DCIM/BionzLookLab", galleryError)
            ) {}
        )

        steps.runFailing(galleryError)

        assertEquals("no ack, no record, nothing to remove", emptyList<String>(), steps.calls)
        assertTrue("kept for the next try", photo.exists())
    }

    @Test
    fun aRefusedAckRemovesTheCopyItSavedAndTheStagedOne() {
        // MediaStore saved this copy under another name: that one goes, not
        // the older photo of the name asked for.
        val refused = CameraHttpException("/ack/7 failed with HTTP 409", 409)
        val steps = Steps(
            PhotoSaver(
                FakeDestination("tree", SecurityException("no folder")),
                PhotoDestination { _, _ -> "DCIM/BionzLookLab/DSC01844 (1).ARW" }
            ) {},
            ackError = refused
        )

        steps.runFailing(refused)

        assertEquals(
            listOf(
                "save DCIM/BionzLookLab/DSC01844 (1).ARW",
                "ack",
                "discard DCIM/BionzLookLab/DSC01844 (1).ARW"
            ),
            steps.calls
        )
        assertFalse("downloaded again, not saved from this copy", photo.exists())
    }

    @Test
    fun anAckWithoutAnAnswerStillRecordsTheSavedPhoto() {
        // The camera may have acked it: recorded, so the next pass only acks it.
        for (lost in listOf(
            IOException("Read timed out"),
            CameraHttpException("/ack/7 failed with HTTP 404", 404),
            org.json.JSONException("Unterminated object at character 12")
        )) {
            val steps = Steps(ackError = lost)

            steps.runFailing(lost)

            assertEquals(
                lost.message,
                listOf("save tree/DSC01844.ARW", "ack", "record tree/DSC01844.ARW"),
                steps.calls
            )
            assertTrue("the record step owns the staged copy", photo.exists())
        }
    }

    // ---- How a chosen folder is named ----

    @Test
    fun foldersOnThePhoneShowAsTheirPath() {
        val place = FolderPlace.parse(FolderPlace.EXTERNAL_STORAGE, "primary:Pictures/BIONZ Look Lab")!!
        assertTrue(place.onPhone)
        assertEquals(listOf("Pictures", "BIONZ Look Lab"), place.path)
        assertEquals(emptyList<String>(), FolderPlace.parse(FolderPlace.EXTERNAL_STORAGE, "primary:")!!.path)
        assertEquals(
            listOf("Documents", "Raw"),
            FolderPlace.parse(FolderPlace.EXTERNAL_STORAGE, "home:Raw")!!.path
        )
    }

    @Test
    fun foldersOnAnSdCardKeepTheirVolume() {
        val place = FolderPlace.parse(FolderPlace.EXTERNAL_STORAGE, "1A2B-3C4D:DCIM/Sony")!!
        assertFalse(place.onPhone)
        assertEquals("1A2B-3C4D", place.volumeId)
        assertEquals(listOf("DCIM", "Sony"), place.path)
    }

    @Test
    fun otherProvidersAreNotParsed() {
        assertNull(FolderPlace.parse("com.google.android.apps.docs.storage", "acc=1;doc=encoded=abc"))
        assertNull(FolderPlace.parse(FolderPlace.EXTERNAL_STORAGE, "no-colon"))
    }
}

package com.bionz.looklab

import java.io.File
import java.nio.file.Files
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** Partial and staged files: never shared by two photos of the same name. */
class IncomingFilesTest {
    private lateinit var root: File
    private lateinit var files: IncomingFiles

    private fun jpg(seq: Int, folder: String, size: Long = 9_000_000L, mtime: Long = 1_700_000_000L) =
        ManifestEntry(seq, "DSC00001.JPG", "JPG", size, mtime, "01020304", folder)

    @Before
    fun setUp() {
        root = Files.createTempDirectory("incoming").toFile()
        files = IncomingFiles(root)
    }

    @After
    fun tearDown() {
        root.deleteRecursively()
    }

    @Test
    fun sameNameInTwoFoldersNeverSharesAPartOrAStagedFile() {
        val a = jpg(1, "100MSDCF")
        val b = jpg(2, "101MSDCF")
        assertNotEquals(files.partOf("cam", a), files.partOf("cam", b))
        assertNotEquals(files.stagedOf("cam", a), files.stagedOf("cam", b))
        // The staged copy keeps the camera's name: recovery reads it back.
        assertEquals("DSC00001.JPG", files.stagedOf("cam", b).name)
    }

    @Test
    fun sameFolderAndNameButAnotherFileIsKeptApart() {
        // The camera's numbering started again: same folder, same name.
        val old = jpg(1, "100MSDCF", size = 9_000_000L, mtime = 1_700_000_000L)
        val new = jpg(1, "100MSDCF", size = 8_500_000L, mtime = 1_800_000_000L)
        assertNotEquals(files.partOf("cam", old), files.partOf("cam", new))
        assertNotEquals(files.stagedOf("cam", old), files.stagedOf("cam", new))
        assertNotEquals(
            files.partOf("cam", old),
            files.partOf("cam", jpg(1, "100MSDCF", mtime = 1_800_000_000L))
        )
    }

    @Test
    fun theSameFileKeepsItsPartAcrossCameraSessions() {
        // A camera back from sleep may number its queue from 1 again.
        assertEquals(files.partOf("cam", jpg(57, "100MSDCF")), files.partOf("cam", jpg(3, "100MSDCF")))
        assertEquals(files.partOf("cam", jpg(57, "")), files.partOf("cam", jpg(3, "")))
    }

    @Test
    fun partsOfPhotosNoLongerListedGoTheOlderFlatOnesToo() {
        val listed = jpg(2, "101MSDCF")
        val gone = jpg(1, "100MSDCF")
        for (e in listOf(listed, gone)) {
            files.partOf("cam", e).apply { parentFile.mkdirs(); writeBytes(byteArrayOf(1, 2)) }
        }
        val flat = File(root, "parts/cam/DSC00001.JPG.part").apply { writeBytes(byteArrayOf(3)) }

        files.retainParts("cam", listOf(listed))

        assertTrue(files.partOf("cam", listed).isFile)
        assertFalse(files.partOf("cam", gone).exists())
        assertFalse(flat.exists())
        assertFalse("empty folders go", File(root, "parts/cam/100MSDCF").exists())
    }

    @Test
    fun stagedCopiesReadBackWithTheirFolder() {
        // Listed with the size they ended up with (one byte here).
        val inFolder = files.stagedOf("cam", jpg(2, "101MSDCF", size = 1L)).apply { parentFile.mkdirs(); writeText("x") }
        val noFolder = files.stagedOf("cam", jpg(3, "", size = 1L)).apply { parentFile.mkdirs(); writeText("y") }
        val flat = File(root, "verified/cam/DSC00009.ARW").apply { writeText("z") }

        val staged = files.staged().associateBy { it.file }
        // With its date, so a recovered photo is recorded like a downloaded one.
        assertEquals(StagedFile("cam", "101MSDCF", inFolder, mtime = 1_700_000_000L), staged[inFolder])
        assertEquals("", staged.getValue(noFolder).folder)
        assertEquals(1_700_000_000L, staged.getValue(noFolder).mtime)
        assertEquals("", staged.getValue(flat).folder)
        assertEquals(0L, staged.getValue(flat).mtime)

        files.pruneAfter(inFolder.also { it.delete() })
        assertFalse(File(root, "verified/cam/101MSDCF").exists())
        assertTrue("the camera's folder stays", File(root, "verified/cam").isDirectory)
    }

    /**
     * The camera lists a file that may still be written and corrects its size
     * and date later: a date listed with another size is not the file's.
     */
    @Test
    fun aCopyThatGrewSinceItWasListedHasNoDate() {
        val grown = files.stagedOf("cam", jpg(4, "101MSDCF", size = 3L)).apply { parentFile.mkdirs(); writeText("whole") }

        assertEquals(0L, files.staged().single { it.file == grown }.mtime)
    }

    @Test
    fun namesFromTheCameraCannotLeaveTheirFolder() {
        val evil = ManifestEntry(1, "../../escape", "JPG", 1L, 0L, "", "../..")
        val part = files.partOf("../cam", evil).canonicalFile
        assertTrue(part.path.startsWith(File(root, "parts").canonicalPath + File.separator))
        assertEquals("_", IncomingFiles.safe(".."))
    }
}

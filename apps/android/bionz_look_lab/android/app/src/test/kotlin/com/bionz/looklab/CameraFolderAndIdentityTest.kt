package com.bionz.looklab

import java.io.File
import java.net.ServerSocket
import java.nio.file.Files
import kotlin.concurrent.thread
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/**
 * The card folder is part of a camera file's identity (two folders can hold
 * DSC00001.ARW), and /status says what camera it is when the mod tells.
 */
class CameraFolderAndIdentityTest {

    private lateinit var dir: File

    @Before
    fun setUp() {
        dir = Files.createTempDirectory("folders").toFile()
    }

    @After
    fun tearDown() {
        dir.deleteRecursively()
    }

    @Test
    fun aFileKeyIsItsFolderAndNameOrTheNameAlone() {
        val e = ManifestEntry(1, "DSC00001.JPG", "JPG", 1L, 0L, "", "101MSDCF")
        assertEquals("101MSDCF/DSC00001.JPG", e.key)
        assertEquals("DSC00001.JPG", e.copy(folder = "").key)
        assertEquals(e.key, cameraFileKey("101MSDCF", "DSC00001.JPG"))
    }

    @Test
    fun previewsOfTwoFoldersWithTheSameNameStayApart() {
        val cache = LivePreviewCache(File(dir, "previews"))
        cache.put("100MSDCF/DSC00001.ARW", byteArrayOf(1))
        cache.put("101MSDCF/DSC00001.ARW", byteArrayOf(2))
        assertArrayEquals(byteArrayOf(1), cache.get("100MSDCF/DSC00001.ARW")!!.readBytes())
        assertArrayEquals(byteArrayOf(2), cache.get("101MSDCF/DSC00001.ARW")!!.readBytes())
        assertTrue(cache.has("101MSDCF/DSC00001.ARW"))
        assertFalse(cache.has("102MSDCF/DSC00001.ARW"))
        // The name alone is two photos here: no preview rather than the wrong one.
        assertNull(cache.get("DSC00001.ARW"))

        cache.remove("101MSDCF/DSC00001.ARW")
        assertFalse(File(dir, "previews/101MSDCF").exists())
        // One folder left with that name: the name alone finds it.
        assertArrayEquals(byteArrayOf(1), cache.get("DSC00001.ARW")!!.readBytes())
    }

    @Test
    fun aCameraThatDoesNotSayTheFolderKeepsNameKeyedPreviews() {
        val cache = LivePreviewCache(File(dir, "previews"))
        cache.put("DSC00009.ARW", byteArrayOf(9))
        assertArrayEquals(byteArrayOf(9), cache.get("DSC00009.ARW")!!.readBytes())
        assertNull(cache.get("100MSDCF/DSC00009.ARW"))
    }

    @Test
    fun retainOnlyKeepsTheListedFilesAndDropsEmptiedFolders() {
        val cache = LivePreviewCache(File(dir, "previews"))
        cache.put("100MSDCF/DSC00001.ARW", byteArrayOf(1))
        cache.put("101MSDCF/DSC00001.ARW", byteArrayOf(2))
        cache.put("DSC00002.ARW", byteArrayOf(3))
        cache.retainOnly(listOf("101MSDCF/DSC00001.ARW"))
        assertTrue(cache.has("101MSDCF/DSC00001.ARW"))
        assertFalse(cache.has("100MSDCF/DSC00001.ARW"))
        assertFalse(cache.has("DSC00002.ARW"))
        assertFalse(File(dir, "previews/100MSDCF").exists())
        cache.clear()
        assertTrue(File(dir, "previews").listFiles().isNullOrEmpty())
    }

    @Test
    fun syncedRowsTellTheAppTheirFolderAndCardName() {
        val row = SyncedFileRecord(
            cameraId = "a6e41f02",
            dcfName = "DSC00001.JPG",
            seqId = 2,
            sizeBytes = 5L,
            crc32Hex = "0a0b0c0d",
            localPath = "x",
            syncedAtMs = 1L,
            folder = "101MSDCF",
            shownName = "DSC00001 (101).JPG"
        ).toMap()
        assertEquals("DSC00001 (101).JPG", row["dcfName"])
        assertEquals("DSC00001.JPG", row["cardName"])
        assertEquals("101MSDCF", row["folder"])
    }

    /** One /status answer on loopback, as WiFiSync sends it. */
    private fun statusFrom(json: String): CameraStatus {
        ServerSocket(0).use { server ->
            thread(isDaemon = true) {
                server.accept().use { sock ->
                    val input = sock.getInputStream().bufferedReader(Charsets.US_ASCII)
                    generateSequence { input.readLine() }.takeWhile { it.isNotEmpty() }.toList()
                    val body = json.toByteArray(Charsets.UTF_8)
                    sock.getOutputStream().apply {
                        write("HTTP/1.1 200 OK\r\nContent-Length: ${body.size}\r\nConnection: close\r\n\r\n".toByteArray())
                        write(body)
                        flush()
                    }
                }
            }
            return CameraHttpClient("127.0.0.1", server.localPort, requireBoundNetwork = false) { null }
                .fetchStatus()
        }
    }

    @Test
    fun statusIdentityAndFolderFieldsAreReadWhenTheModSendsThem() {
        val st = statusFrom(
            """{"camera_id":"a6e41f02","fw":"Linux version 2.6.35.14","queue_len":0,""" +
                """"model":"ILCE-6400","firmware":"2.00","build":"8.2.5.7","target":"ilce_6400_8257",""" +
                """"dcim_dir":"102MSDCF","all_folders":1}"""
        )
        assertEquals("a6e41f02", st.cameraId)
        assertEquals(
            mapOf(
                "cameraModel" to "ILCE-6400",
                "cameraFirmware" to "2.00",
                "cameraBuild" to "8.2.5.7",
                "cameraTarget" to "ilce_6400_8257",
                "cardFolder" to "102MSDCF",
                "allFolders" to true,
                "suspendProtection" to ""
            ),
            st.factsMap()
        )
    }

    /** How WiFiSync survives a camera sleep, as /status says it, or nothing. */
    @Test
    fun theSuspendProtectionIsReadAsTheModSaysIt() {
        fun of(fields: String) = statusFrom("""{"camera_id":"a6c5b626","queue_len":0$fields}""").suspendProtection
        assertEquals("hook", of(""","suspend_hook":1,"suspend_protection":"hook""""))
        assertEquals(
            "unavailable for this firmware build",
            of(""","suspend_hook":0,"suspend_protection":"unavailable for this firmware build""""),
        )
        // An older mod: only the hook flag.
        assertEquals("none", of(""","suspend_hook":0"""))
        assertEquals("hook", of(""","suspend_hook":1"""))
        assertEquals("", of(""))
    }

    @Test
    fun aStatusWithoutThemLeavesThemEmpty() {
        val st = statusFrom("""{"camera_id":"a6c5b626","fw":"Linux version 2.6.35.14","queue_len":3}""")
        assertEquals("", st.model)
        assertEquals("", st.build)
        assertEquals("", st.target)
        assertEquals("", st.dcimDir)
        assertFalse(st.allFolders)
    }
}

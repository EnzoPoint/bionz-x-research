package com.bionz.looklab

import java.io.File
import java.net.ServerSocket
import java.net.Socket
import java.nio.file.Files
import java.util.Collections
import java.util.Locale
import java.util.zip.CRC32
import kotlin.concurrent.thread
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test

/**
 * The real HTTP client against a small camera stand-in on loopback: a paused
 * download and one cut by a lost link both resume with a Range request, and
 * the file ends up byte for byte the camera's, each byte written once.
 */
class ResumeDownloadTest {

    /**
     * Serves one file at /file/1 like WiFiSync: Range answered with 206 and
     * Content-Range, X-CRC32 "pending" on a first full stream. [cutAfter]
     * closes the connection after that many body bytes (the camera fell asleep).
     */
    private class Camera(val body: ByteArray) : AutoCloseable {
        private val server = ServerSocket(0)
        val port get() = server.localPort
        val ranges: MutableList<String> = Collections.synchronizedList(ArrayList())
        @Volatile var cutAfter = -1
        @Volatile var ignoreRange = false

        /** X-File-Name, as WiFiSync sends it; null: an answer without it. */
        @Volatile var fileName: String? = null

        /** X-File-Folder, as the multi-folder WiFiSync sends it; null: an answer without it. */
        @Volatile var fileFolder: String? = null
        private val crc = CRC32().apply { update(body) }.value
            .let { String.format(Locale.US, "%08x", it) }

        init {
            thread(isDaemon = true) {
                while (!server.isClosed) {
                    val sock = try {
                        server.accept()
                    } catch (_: Exception) {
                        break
                    }
                    // The phone may close mid-stream (a pause): not the camera's problem.
                    try {
                        sock.use { serve(it) }
                    } catch (_: Exception) {
                    }
                }
            }
        }

        private fun serve(sock: Socket) {
            val input = sock.getInputStream().bufferedReader(Charsets.US_ASCII)
            val lines = generateSequence { input.readLine() }.takeWhile { it.isNotEmpty() }.toList()
            val range = lines.firstOrNull { it.startsWith("Range:", ignoreCase = true) }
                ?.substringAfter("bytes=")?.substringBefore("-")?.toLong()
            ranges.add(range?.toString() ?: "-")
            val start = if (ignoreRange) 0L else range ?: 0L
            val ranged = range != null && !ignoreRange
            val head = buildString {
                append(if (ranged) "HTTP/1.1 206 Partial Content\r\n" else "HTTP/1.1 200 OK\r\n")
                append("Content-Length: ${body.size - start}\r\n")
                append("X-File-Size: ${body.size}\r\n")
                append("X-CRC32: ${if (ranged) crc else "pending"}\r\n")
                fileName?.let { append("X-File-Name: $it\r\n") }
                fileFolder?.let { append("X-File-Folder: $it\r\n") }
                if (ranged) append("Content-Range: bytes $start-${body.size - 1}/${body.size}\r\n")
                append("Connection: close\r\n\r\n")
            }
            val out = sock.getOutputStream()
            out.write(head.toByteArray(Charsets.US_ASCII))
            val end = if (cutAfter >= 0) minOf(body.size.toLong(), start + cutAfter) else body.size.toLong()
            // Small writes, as the camera's: the client sees many chunks.
            var at = start
            while (at < end) {
                val n = minOf(16_384L, end - at).toInt()
                out.write(body, at.toInt(), n)
                out.flush()
                at += n
            }
        }

        override fun close() = server.close()
    }

    private lateinit var dir: File
    private val body = ByteArray(1_000_000) { ((it * 31) xor (it shr 7)).toByte() }
    private val entry = ManifestEntry(1, "DSC00001.ARW", "ARW", body.size.toLong(), 0L, "")

    @Before
    fun setUp() {
        dir = Files.createTempDirectory("resume").toFile()
    }

    @After
    fun tearDown() {
        dir.deleteRecursively()
    }

    private fun client(cam: Camera) = CameraHttpClient("127.0.0.1", cam.port, requireBoundNetwork = false) { null }

    @Test
    fun aPausedDownloadResumesWithRangeAndEndsIdentical() {
        Camera(body).use { cam ->
            val part = File(dir, "DSC00001.ARW.part")
            val client = client(cam)
            var pauses = 0
            var result: DownloadResult? = null
            val seen = ArrayList<Long>()
            // Pause after every 100 kB received, until the file is complete.
            while (result == null) {
                val from = if (part.isFile) part.length() else 0L
                result = client.downloadWithResume(
                    entry, part,
                    onProgress = { rx, _ -> seen.add(rx) },
                    shouldPause = { seen.last() - from >= 100_000L }
                )
                if (result == null) {
                    pauses++
                    assertEquals("flushed at the chunk boundary", seen.last(), part.length())
                }
            }
            assertTrue("paused $pauses times", pauses >= 2)
            assertEquals(cam.ranges.size, pauses + 1)
            assertEquals("-", cam.ranges.first())
            assertTrue("each resume asks from the bytes kept", cam.ranges.drop(1).all { it.toLong() > 0L })
            assertEquals(seen.sorted(), seen)
            assertArrayEquals(body, part.readBytes())
            assertEquals(body.size.toLong(), result!!.sizeBytes)
            assertTrue(result!!.resumedFromBytes > 0L)
        }
    }

    @Test
    fun aDownloadCutByALostLinkResumesFromTheKeptBytes() {
        Camera(body).use { cam ->
            val part = File(dir, "DSC00001.ARW.part")
            val client = client(cam)
            cam.cutAfter = 400_000
            try {
                client.downloadWithResume(entry, part, { _, _ -> })
                fail("the cut should end the download")
            } catch (e: CameraHttpException) {
                assertTrue(e.message!!.startsWith("Short transfer"))
            }
            // What arrived before the cut is kept, a prefix of the file.
            val kept = part.length()
            assertTrue(kept in 1..400_000)
            assertArrayEquals(body.copyOf(kept.toInt()), part.readBytes())

            // The camera is awake again.
            cam.cutAfter = -1
            val dl = client.downloadWithResume(entry, part, { _, _ -> })
            assertNotNull(dl)
            assertEquals(listOf("-", kept.toString()), cam.ranges.toList())
            assertEquals(kept, dl!!.resumedFromBytes)
            assertArrayEquals(body, part.readBytes())
        }
    }

    @Test
    fun aCameraIgnoringRangeIsDownloadedAgainFromTheStart() {
        Camera(body).use { cam ->
            val part = File(dir, "DSC00001.ARW.part")
            val client = client(cam)
            assertNull(client.downloadWithResume(entry, part, { _, _ -> }, shouldPause = { true }))
            assertTrue(part.length() > 0L)
            cam.ignoreRange = true
            val dl = client.downloadWithResume(entry, part, { _, _ -> })
            // A 200 answer: the partial file starts over, nothing is appended twice.
            assertEquals(0L, dl!!.resumedFromBytes)
            assertArrayEquals(body, part.readBytes())
        }
    }

    /**
     * The camera numbers its queue again from 1 after an OFF/ON, so a seq read
     * from an older manifest can mean another photo. Its bytes must never be
     * saved under the listed photo's name.
     */
    @Test
    fun aSeqThatNowMeansAnotherPhotoIsNotDownloaded() {
        Camera(body).use { cam ->
            cam.fileName = "DSC00042.ARW"
            val part = File(dir, "DSC00001.ARW.part")
            try {
                client(cam).downloadWithResume(entry, part, { _, _ -> })
                fail("the bytes of DSC00042.ARW were taken for ${entry.name}")
            } catch (e: CameraHttpException) {
                assertTrue(e.message, e.message!!.contains("DSC00042.ARW"))
            }
            assertEquals("nothing of the other photo is kept", 0L, if (part.isFile) part.length() else 0L)
        }
    }

    @Test
    fun aResumeNeverAppendsAnotherPhotosBytes() {
        Camera(body).use { cam ->
            val part = File(dir, "DSC00001.ARW.part")
            part.writeBytes(body.copyOf(300_000))
            cam.fileName = "DSC00042.ARW"
            try {
                client(cam).downloadWithResume(entry, part, { _, _ -> })
                fail("the bytes of DSC00042.ARW were appended to ${entry.name}")
            } catch (_: CameraHttpException) {
            }
            // The bytes kept are still this photo's: a later attempt resumes them.
            assertArrayEquals(body.copyOf(300_000), part.readBytes())
        }
    }

    @Test
    fun theListedPhotoIsDownloadedWhenTheCameraNamesIt() {
        Camera(body).use { cam ->
            cam.fileName = entry.name
            val part = File(dir, "DSC00001.ARW.part")
            val dl = client(cam).downloadWithResume(entry, part, { _, _ -> })
            assertEquals(body.size.toLong(), dl!!.sizeBytes)
            assertArrayEquals(body, part.readBytes())
        }
    }

    @Test
    fun anotherFoldersPartIsNeverResumedIntoThisPhoto() {
        Camera(body).use { cam ->
            val incoming = IncomingFiles(dir)
            val other = entry.copy(seqId = 1, folder = "100MSDCF", mtime = 1L)
            val mine = entry.copy(seqId = 2, folder = "101MSDCF", mtime = 2L)
            // A leftover partial file of the other folder's DSC00001.ARW.
            incoming.partOf("cam", other).apply {
                parentFile!!.mkdirs()
                writeBytes(ByteArray(300_000) { 7 })
            }
            val part = incoming.partOf("cam", mine)
            part.parentFile!!.mkdirs()
            val dl = client(cam).downloadWithResume(mine, part, { _, _ -> })
            assertEquals("no Range: nothing of this photo was here", listOf("-"), cam.ranges.toList())
            assertEquals(0L, dl!!.resumedFromBytes)
            assertArrayEquals(body, part.readBytes())
        }
    }

    @Test
    fun aSameNamedFileOfAnotherFolderIsRefusedBeforeAByteIsWritten() {
        Camera(body).use { cam ->
            cam.fileName = entry.name
            cam.fileFolder = "100MSDCF"
            val part = File(dir, "DSC00001.ARW.part")
            try {
                client(cam).downloadWithResume(entry.copy(folder = "101MSDCF"), part, onProgress = { _, _ -> })
                fail("a file of another folder must not be taken for the listed one")
            } catch (e: CameraHttpException) {
                assertTrue(e.message!!.contains("100MSDCF/DSC00001.ARW"))
            }
            assertTrue("nothing written", !part.isFile || part.length() == 0L)
        }
    }

    @Test
    fun theListedFolderOrAnAnswerOrListingWithoutOneIsAccepted() {
        for ((listed, served) in listOf("101MSDCF" to "101MSDCF", "" to "100MSDCF", "101MSDCF" to null)) {
            Camera(body).use { cam ->
                cam.fileName = entry.name
                cam.fileFolder = served
                val part = File(dir, "f-$listed-$served.part")
                val result = client(cam).downloadWithResume(entry.copy(folder = listed), part, onProgress = { _, _ -> })
                assertNotNull("$listed / $served", result)
                assertArrayEquals(body, part.readBytes())
            }
        }
    }
}

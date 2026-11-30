package com.bionz.looklab

import java.net.ServerSocket
import java.net.Socket
import kotlin.concurrent.thread
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/**
 * The client keeps every answer but a photo in memory (/status, /manifest,
 * /log, /preview, /ack, /events). A camera, or anything else answering on its
 * address, that sends more than such an answer can be must get a clear error,
 * not fill the phone's memory.
 */
class BodySizeCapTest {

    /**
     * Answers every request with [bodySize] bytes of [fill]. [announce] false
     * sends no Content-Length (the body ends when the connection closes);
     * [announced] overrides the length announced.
     */
    private class Answer(
        val bodySize: Int,
        val fill: Char = 'x',
        val announce: Boolean = true,
        val announced: Long? = null
    ) : AutoCloseable {
        private val server = ServerSocket(0)
        val port get() = server.localPort

        init {
            thread(isDaemon = true) {
                while (!server.isClosed) {
                    val sock = try {
                        server.accept()
                    } catch (_: Exception) {
                        break
                    }
                    // The client may close early, once it has seen enough.
                    try {
                        sock.use { serve(it) }
                    } catch (_: Exception) {
                    }
                }
            }
        }

        private fun serve(sock: Socket) {
            val input = sock.getInputStream().bufferedReader(Charsets.US_ASCII)
            generateSequence { input.readLine() }.takeWhile { it.isNotEmpty() }.toList()
            val out = sock.getOutputStream()
            val head = buildString {
                append("HTTP/1.1 200 OK\r\n")
                if (announce) append("Content-Length: ${announced ?: bodySize.toLong()}\r\n")
                append("Connection: close\r\n\r\n")
            }
            out.write(head.toByteArray(Charsets.US_ASCII))
            val chunk = ByteArray(16_384) { fill.code.toByte() }
            var left = bodySize
            while (left > 0) {
                val n = minOf(chunk.size, left)
                out.write(chunk, 0, n)
                left -= n
            }
            out.flush()
        }

        override fun close() = server.close()
    }

    private fun client(a: Answer) = CameraHttpClient("127.0.0.1", a.port, requireBoundNetwork = false) { null }

    private fun assertRefused(what: String, call: () -> Unit) {
        try {
            call()
            fail("$what: an oversized answer must be refused")
        } catch (e: CameraHttpException) {
            assertTrue(e.message, e.message!!.startsWith(what))
            assertTrue(e.message, e.message!!.contains("limit"))
        }
    }

    @Test
    fun aLogLongerThanItsLimitIsRefused() {
        Answer(CameraHttpClient.MAX_LOG_BYTES + 1).use { a ->
            assertRefused("/log") { client(a).fetchLog() }
        }
    }

    @Test
    fun anUnannouncedManifestIsCutAtItsLimit() {
        // No Content-Length: the client would read until the connection closes.
        Answer(CameraHttpClient.MAX_JSON_BYTES * 2, announce = false).use { a ->
            assertRefused("/manifest") { client(a).fetchManifestAll(0) }
        }
    }

    @Test
    fun aPreviewAnnouncedOverItsLimitIsRefusedBeforeItsBody() {
        // A length no phone could hold: refused from the header alone.
        Answer(16, announced = 3_000_000_000L).use { a ->
            assertRefused("/preview/7") { client(a).fetchPreview(7) }
        }
    }

    @Test
    fun answersWithinTheirLimitsAreRead() {
        Answer(CameraHttpClient.MAX_LOG_BYTES).use { a ->
            assertEquals(CameraHttpClient.MAX_LOG_BYTES, client(a).fetchLog()!!.length)
        }
        Answer(2_000_000, fill = 'j').use { a ->
            // Not a JPEG (no FF D8): read in full, then classified.
            assertEquals(PreviewFetch.NotAvailable, client(a).fetchPreview(7))
        }
    }
}

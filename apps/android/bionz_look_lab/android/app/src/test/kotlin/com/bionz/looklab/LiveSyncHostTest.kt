package com.bionz.looklab

import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

/**
 * End-to-end check of the live pass with the real HTTP client against a WiFiSync
 * host server (mods/wifisync/wifisync_host.c). Skipped unless asked for:
 *
 *   ./gradlew :app:testDebugUnitTest --tests '*LiveSyncHostTest*' \
 *       -DliveSyncHost=127.0.0.1:<port> [-DliveSyncRoot=<the server's --root>]
 *
 * With liveSyncRoot, a new shot is dropped into the folder once the first full
 * file starts, to check that it jumps the backlog and is acked in seq order.
 * Works with a server that has GET /preview and with one that does not.
 */
class LiveSyncHostTest {

    private class HostIo(
        private val client: CameraHttpClient,
        private val out: File,
        private val root: File?
    ) : LiveSyncIo {
        val calls = ArrayList<String>()
        val acks = ArrayList<Int>()
        val previews = LivePreviewCache(File(out, "previews"))
        var injected: File? = null
        private var bytesPending = -1L

        override fun isSynced(entry: ManifestEntry) = File(out, entry.name).isFile
        override fun hasCachedPreview(entry: ManifestEntry) = previews.has(entry.name)

        override fun fetchPreview(entry: ManifestEntry): PreviewFetch {
            val answer = client.fetchPreview(entry.seqId)
            calls.add("preview ${entry.name} ${answer.javaClass.simpleName}")
            return answer
        }

        override fun onPreview(entry: ManifestEntry, jpeg: ByteArray) = previews.put(entry.name, jpeg)

        override fun transfer(
            entry: ManifestEntry,
            ackNow: Boolean,
            progress: (Long) -> LiveSyncView
        ): DownloadResult {
            if (root != null && injected == null) injected = dropNewShot(root)
            calls.add("full ${entry.name}")
            val part = File(out, entry.name + ".part")
            val dl = client.downloadWithResume(entry, part) { rx, _ -> progress(rx) }
            // Loopback is far faster than the camera (about 1 MB/s): give the host
            // time to scan its folder, so the dropped shot arrives mid-backlog.
            if (root != null) Thread.sleep(400)
            check(part.renameTo(File(out, entry.name)))
            if (ackNow) ack(entry, dl.sizeBytes, dl.crc32Hex)
            return dl
        }

        override fun ack(entry: ManifestEntry, sizeBytes: Long, crc32Hex: String) {
            client.postAck(entry.seqId, sizeBytes, crc32Hex)
            calls.add("ack ${entry.name}")
            acks.add(entry.seqId)
        }

        override fun pollNew(afterSeq: Int): List<ManifestEntry>? {
            val st = client.fetchStatus()
            bytesPending = st.bytesPending
            return if (st.queueHead <= afterSeq) emptyList() else client.fetchManifestAll(afterSeq)
        }

        override fun cameraBytesPending() = bytesPending
        override fun hasLanded(entry: ManifestEntry) = File(out, entry.name).isFile
        override fun keepGoing() = true
        override fun publish(view: LiveSyncView) {}
        override fun log(message: String) {
            calls.add("log $message")
        }

        /** Copies the newest RAW of the folder to the next DCF number, atomically. */
        private fun dropNewShot(dir: File): File {
            val photos = dir.listFiles { f -> f.name.matches(Regex("DSC\\d{5}\\.(ARW|JPG)")) }!!
            fun number(f: File) = f.name.substring(3, 8).toInt()
            val source = photos.filter { it.extension == "ARW" }.maxByOrNull(::number)
                ?: photos.maxBy(::number)
            val next = photos.maxOf(::number) + 1
            val target = File(dir, "DSC%05d.%s".format(next, source.extension))
            val tmp = File(dir, ".incoming")
            source.copyTo(tmp, overwrite = true)
            check(tmp.renameTo(target))
            return target
        }
    }

    @Test
    fun syncsTheHostQueueWithPreviewsFirstAndAcksInOrder() {
        val hostPort = System.getProperty("liveSyncHost").orEmpty()
        assumeTrue("set -DliveSyncHost=127.0.0.1:<port> to run", hostPort.isNotBlank())
        val root = System.getProperty("liveSyncRoot").orEmpty().takeIf { it.isNotBlank() }?.let(::File)
        val (host, port) = hostPort.split(":").let { it[0] to it[1].toInt() }
        val client = CameraHttpClient(host, port, requireBoundNetwork = false) { null }
        val out = Files.createTempDirectory("livesync-host").toFile()
        val io = HostIo(client, out, root)
        try {
            val status = client.fetchStatus()
            val entries = client.fetchManifestAll(status.ack)
            assertTrue("the server has nothing queued", entries.isNotEmpty())
            val policy = PreviewPolicy()
            val session = LiveSyncSession()
            val t0 = System.nanoTime()
            val pass = LiveSyncPass(
                io, entries, session, policy, HashMap(),
                pollIntervalNanos = 300_000_000L
            )
            assertEquals(LiveSyncPass.Outcome.DONE, pass.run())
            val seconds = (System.nanoTime() - t0) / 1e9

            // An older host core watches past the folder's last number, so it may never
            // queue the dropped shot; the checks on it then do not apply.
            val newShot = io.injected?.takeIf { shot -> io.calls.contains("full ${shot.name}") }

            // Acks only after verified full files, in seq order, every file acked.
            assertEquals(io.acks.sorted(), io.acks)
            assertEquals(entries.size + (if (newShot != null) 1 else 0), io.acks.size)
            assertEquals(0, client.fetchStatus().queueLen)

            val arws = entries.filter { isArwName(it.name) }
            val previewCalls = io.calls.filter { it.startsWith("preview") }
            if (policy.supported == false) {
                assertEquals("no /preview: asked once, then off", 1, previewCalls.size)
            } else {
                val firstFull = io.calls.indexOfFirst { it.startsWith("full") }
                for (e in arws) {
                    val at = io.calls.indexOfFirst { it.startsWith("preview ${e.name}") }
                    assertTrue("${e.name}: preview before the full files", at in 0 until firstFull)
                    val jpeg = io.previews.get(e.name)?.readBytes()
                    if (jpeg != null) assertEquals(0xD8, jpeg[1].toInt() and 0xFF)
                }
            }
            newShot?.let { shot ->
                val full = io.calls.indexOf("full ${shot.name}")
                val lastBacklogFull = io.calls.indexOfLast { c ->
                    c.startsWith("full") && entries.any { c == "full ${it.name}" }
                }
                assertTrue("the new shot jumps the backlog", full in 0 until lastBacklogFull)
                assertEquals("its ack waits for the backlog", "ack ${shot.name}", io.calls.last { it.startsWith("ack") })
            }
            if (root != null) {
                for (e in entries) assertArrayEquals(File(root, e.name).readBytes(), File(out, e.name).readBytes())
            }
            val bytes = session.bytesDone
            println(
                "LiveSyncHostTest: ${io.acks.size} files, ${bytes / 1024} KiB in %.2f s, previews=%s (%d asked, %d kept), new shot=%s"
                    .format(
                        seconds, policy.supported, previewCalls.size,
                        arws.count { io.previews.has(it.name) },
                        newShot?.name ?: io.injected?.let { "${it.name} not queued by the server" }
                    )
            )
            io.calls.forEach { println("  $it") }
        } finally {
            io.injected?.delete()
            out.deleteRecursively()
        }
    }
}

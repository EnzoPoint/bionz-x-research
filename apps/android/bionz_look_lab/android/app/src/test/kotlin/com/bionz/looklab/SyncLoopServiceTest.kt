package com.bionz.looklab

import android.content.Context
import android.content.Intent
import android.os.Looper
import android.provider.MediaStore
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
import org.robolectric.Shadows.shadowOf
import org.robolectric.android.controller.ServiceController
import org.robolectric.annotation.Config

/**
 * The real sync service against a WiFiSync camera on loopback (its queue and
 * its card): the loop the owner's second test caught (01/12), where a tap on
 * Download with the card routes refused made the phone read /status and the
 * whole manifest about 5 times a second and never ask for the file.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class SyncLoopServiceTest {
    private lateinit var context: Context
    private var controller: ServiceController<WifiSyncForegroundService>? = null
    private val cameraId = "a6400test"

    @Before
    fun setUp() {
        context = RuntimeEnvironment.getApplication()
        wipe()
        Robolectric.setupContentProvider(MediaStoreSavedNameTest.FakeMedia::class.java, MediaStore.AUTHORITY)
        WifiSyncForegroundService.cameraNetworkRequired = false
    }

    @After
    fun tearDown() {
        controller?.let { c ->
            c.get().onStartCommand(intent(WifiSyncForegroundService.ACTION_STOP), 0, 99)
            waitFor(5_000L) { !(WifiSyncForegroundService.getSnapshot(context)["serviceRunning"] as Boolean) }
            c.destroy()
        }
        WifiSyncForegroundService.cameraNetworkRequired = true
        wipe()
    }

    private fun wipe() {
        context.deleteDatabase("bionz_wifisync.db")
        context.deleteDatabase("bionz_card_ledger.db")
        SyncConfig.preferences(context).edit().clear().commit()
        // The card's previews kept for this camera (shown with the camera off): another test's.
        LookLabImageIO.cardPreviews(context).fileFor(cameraId, "102MSDCF", "x").parentFile?.parentFile?.deleteRecursively()
    }

    private fun intent(action: String) = Intent(context, WifiSyncForegroundService::class.java).setAction(action)

    /** Six RAWs in folder 102MSDCF, all of them in the camera's queue (seq 1 to 6). */
    private fun camera(): FakeCatalogCamera {
        val files = LinkedHashMap<String, ByteArray>()
        for (n in 1..6) files["102MSDCF/DSC%05d.ARW".format(n)] = ByteArray(2_000 + n) { (it * n).toByte() }
        val cam = FakeCatalogCamera(files)
        files.keys.forEachIndexed { i, key -> cam.queue[i + 1] = key }
        cam.eventsHoldMs = 1_500L
        return cam
    }

    /**
     * The WiFiSync the phone pins (e88c78fd): no catalog, a queue without
     * folders and, after a camera restart, without CRC-32. Its folder= mode
     * queues the whole folder again after a restart: six RAWs and a JPEG-only
     * shot (seq 1 to 7).
     */
    private fun noCatalogCamera(): FakeCatalogCamera {
        val files = LinkedHashMap<String, ByteArray>()
        for (n in 1..6) files["102MSDCF/DSC%05d.ARW".format(n)] = ByteArray(2_000 + n) { (it * n).toByte() }
        files["102MSDCF/DSC00007.JPG"] = ByteArray(1_500) { it.toByte() }
        val cam = FakeCatalogCamera(files, catalog = false)
        files.keys.forEachIndexed { i, key -> cam.queue[i + 1] = key }
        cam.manifestFolders = false
        cam.manifestCrc = false
        cam.dcimDir = "A:/DCIM/102MSDCF"
        cam.eventsHoldMs = 1_500L
        return cam
    }

    /** A photo already on the phone, saved from [folder] ("" before folders) with the date [mtime] (0: not kept). */
    private fun keep(cam: FakeCatalogCamera, key: String, folder: String, mtime: Long) {
        val name = key.substringAfter('/')
        SyncStore.open(context) {
            it.recordSynced(
                SyncedFileRecord(
                    cameraId = cameraId,
                    dcfName = name,
                    seqId = 0,
                    sizeBytes = cam.files.getValue(key).size.toLong(),
                    crc32Hex = "0a0b0c0d",
                    localPath = "DCIM/BionzLookLab/$name",
                    syncedAtMs = 1_000L,
                    folder = folder,
                    mtime = mtime
                )
            )
        }
    }

    private fun rowKeyOf(cam: FakeCatalogCamera, key: String) =
        CardLedger.rowKey(key.substringBefore('/'), key.substringAfter('/'), cam.files.getValue(key).size.toLong())

    private fun start(cam: FakeCatalogCamera) {
        SyncConfig.save(context, SyncConfig(host = "127.0.0.1", port = cam.port, autoSuggestWifi = false))
        val c = Robolectric.buildService(WifiSyncForegroundService::class.java).create()
        controller = c
        c.get().onStartCommand(intent(WifiSyncForegroundService.ACTION_START), 0, 1)
    }

    /** As the app does for a photo's Download (MainActivity.requestCardFiles). */
    private fun ask(key: String) {
        val n = CardLedger.open(context) { it.request(cameraId, listOf(key), System.currentTimeMillis(), urgent = true) }
        assertEquals("$key is on the phone's card list", 1, n)
        cardChanged()
    }

    /**
     * The card as an earlier run left it in the phone's ledger: every file
     * listed, [keys] asked for with "Download all files".
     */
    private fun askedBefore(cam: FakeCatalogCamera, keys: List<String>) {
        CardLedger.open(context) { l ->
            l.noteContact(cameraId, 1L)
            val entries = cam.files.map { (k, v) -> CardEntry(k.substringBefore('/'), k.substringAfter('/'), "ARW", v.size.toLong()) }
            l.merge(cameraId, entries, 1L) { false }
            l.finishScan(cameraId, entries.mapTo(HashSet()) { CardLedger.rowKey(it.folder, it.name, it.sizeBytes) })
            assertEquals(keys.size, l.request(cameraId, keys, 1L, urgent = false))
        }
    }

    private fun askedInLedger() = CardLedger.open(context) { l -> l.rows(cameraId).count { it.requestedMs > 0L } }

    /** The bar's "Downloading files: done of done + left", as the app gets it. */
    private data class Bar(val done: Int, val left: Int)

    private fun cardSync() = WifiSyncForegroundService.getSnapshot(context)["cardSync"] as Map<*, *>

    private fun bar(): Bar {
        val m = cardSync()
        return Bar((m["filesDone"] as Number).toInt(), (m["filesLeft"] as Number).toInt())
    }

    private fun cancel() {
        CardLedger.open(context) { it.cancelRequests(cameraId) }
        cardChanged()
    }

    private fun cardChanged() {
        controller!!.get().onStartCommand(intent(WifiSyncForegroundService.ACTION_CARD_CHANGED), 0, 2)
    }

    private fun waitFor(timeoutMs: Long, what: () -> Boolean): Boolean {
        val deadline = System.nanoTime() + timeoutMs * 1_000_000L
        while (System.nanoTime() < deadline) {
            shadowOf(Looper.getMainLooper()).idle()
            if (what()) return true
            Thread.sleep(25)
        }
        return what()
    }

    private fun FakeCatalogCamera.count(prefix: String) = synchronized(requests) { requests.count { it.startsWith(prefix) } }

    private fun FakeCatalogCamera.idle() = waitFor(15_000L) { count("GET /events") > 0 }

    /** Requests over [ms] once the loop has nothing to do. */
    private fun FakeCatalogCamera.requestsDuring(ms: Long): List<String> {
        val before = synchronized(requests) { requests.size }
        waitFor(ms) { false }
        return synchronized(requests) { requests.drop(before) }
    }

    @Test
    fun withTheCardRefusedAFileAskedForComesThroughTheQueueAndTheLoopRests() {
        camera().use { cam ->
            cam.refuseCard = true
            start(cam)
            assertTrue("the loop reaches its long poll", cam.idle())
            // Nothing left the queue: the card never answered.
            assertEquals(0, cam.count("POST /ack/"))
            assertEquals(6, cam.queue.size)

            ask("102MSDCF/DSC00003.ARW")
            assertTrue(
                "the file asked for comes by its seq, and is acked",
                waitFor(15_000L) { cam.count("POST /ack/3") == 1 }
            )
            assertEquals(1, cam.count("GET /file/3"))
            assertEquals("only that one", 5, cam.queue.size)

            val idle = cam.requestsDuring(4_000L)
            assertTrue("no manifest read again and again: $idle", idle.count { it.startsWith("GET /manifest") } <= 2)
            assertTrue("a resting loop: ${idle.size} requests in 4 s: $idle", idle.size <= 16)

            // Cancel only wakes the loop: it rests again.
            cancel()
            val afterCancel = cam.requestsDuring(4_000L)
            assertTrue("after Cancel: $afterCancel", afterCancel.count { it.startsWith("GET /manifest") } <= 2)
            assertTrue("after Cancel: ${afterCancel.size} requests in 4 s", afterCancel.size <= 16)
            assertEquals("nothing else downloaded", 1, cam.count("GET /file/"))
        }
    }

    @Test
    fun theQueueIsAckedWithoutDownloadOnlyOnceTheCardHasAnswered() {
        camera().use { cam ->
            start(cam)
            assertTrue(
                "every queued photo leaves the queue (the card serves it)",
                waitFor(20_000L) { cam.queue.isEmpty() }
            )
            val firstCatalog = cam.requests.indexOfFirst { it.startsWith("GET /catalog") }
            val firstAck = cam.requests.indexOfFirst { it.startsWith("POST /ack/") }
            assertTrue("a catalog page answered first: ${cam.requests}", firstCatalog in 0 until firstAck)
            assertEquals("no full file nobody asked for", 0, cam.count("GET /file/") + cam.count("GET /cfile/"))

            // A photo asked for later: the card serves it by name.
            ask("102MSDCF/DSC00002.ARW")
            assertTrue(waitFor(15_000L) { cam.count("GET /cfile/102MSDCF/DSC00002.ARW") >= 1 })
            assertTrue(cam.idle())
            val idle = cam.requestsDuring(4_000L)
            assertTrue("a resting loop: ${idle.size} requests in 4 s: $idle", idle.size <= 16)
        }
    }

    /**
     * The owner's test of 01/12: "Download all files" taken by an earlier
     * build stayed in the ledger, and the next build served it hours later.
     * An app put over another starts with nothing asked for.
     */
    @Test
    fun filesAskedForByAnEarlierInstallNeverComeAtTheNextStart() {
        camera().use { cam ->
            // The build before this one kept no install stamp.
            askedBefore(cam, cam.files.keys.toList())
            start(cam)
            assertTrue(cam.idle())
            assertEquals("no full file", 0, cam.count("GET /file/") + cam.count("GET /cfile/"))
            assertEquals(0, askedInLedger())
        }
    }

    /**
     * The owner's test of 01/12: files asked for came through the camera's
     * queue (/file/<seq>) while the app showed no bar with Pause and Cancel,
     * which followed the card's downloads only. The bar counts them from the
     * ledger whichever way they come, and Cancel stops the queue's
     * downloads after the file in flight, for good.
     */
    @Test
    fun filesAskedForThatComeThroughTheQueueShowInTheBarAndCancelStopsThem() {
        camera().use { cam ->
            cam.fileDelayMs = 700L
            // Asked for by this install (its stamp is kept): before the card
            // has answered, the queue serves them by seq.
            SyncConfig.migrateCardState(context)
            askedBefore(cam, cam.files.keys.toList())
            start(cam)
            assertTrue("a first file came: ${bar()}", waitFor(20_000L) { bar().done >= 1 })
            assertTrue("by the queue", cam.count("GET /file/") >= 1)
            assertEquals("the bar counts every file asked for", 6, bar().let { it.done + it.left })

            cancel()
            val atCancel = cam.count("GET /file/")
            assertEquals("the bar goes at once", Bar(0, 0), bar())
            assertTrue(cam.idle())
            val later = cam.requestsDuring(3_000L)
            assertEquals(
                "no full file after Cancel: $later",
                0,
                later.count { it.startsWith("GET /file/") || it.startsWith("GET /cfile/") }
            )
            assertTrue(
                "the file in flight finished, no other: ${cam.count("GET /file/")} after $atCancel",
                cam.count("GET /file/") <= atCancel + 1
            )
            assertTrue("fewer than asked for", cam.count("GET /file/") < 6)
            assertEquals(0, askedInLedger())
        }
    }

    /**
     * The owner's test of 01/12: the gallery grew (90, then 140...) with
     * nothing saying the card was still being read. The snapshot says it,
     * with the photos found so far, until the read is whole.
     */
    @Test
    fun theSnapshotSaysTheCardIsBeingReadAndThePhotosFoundSoFar() {
        camera().use { cam ->
            start(cam)
            // Two pages of three, 300 ms apart.
            var found = -1
            assertTrue(
                "the read shows with its first page: $found",
                waitFor(20_000L) {
                    val m = cardSync()
                    if (m["reading"] == true) found = maxOf(found, (m["found"] as Number).toInt())
                    found == 3
                }
            )
            assertTrue(cam.idle())
            val m = cardSync()
            assertEquals("the read is whole", false, m["reading"])
            assertEquals(0, (m["found"] as Number).toInt())
            assertEquals("the card's photos, for \"previews: N of 6\"", 6, (m["previewsTotal"] as Number).toInt())
        }
    }

    /**
     * The owner's camera test of 04/12, with the WiFiSync the phone pins (no
     * catalog): after a camera restart its queue listed the card again, the
     * app said "N new photos arriving", downloaded RAW files on its own and
     * offered again photos the phone kept. Now the photos the phone keeps
     * are found and acked, the others come as previews and wait in the
     * queue, and a full file comes only when asked for.
     */
    @Test
    fun withoutACatalogTheQueueBringsPreviewsAndOnlyTheFileAskedFor() {
        noCatalogCamera().use { cam ->
            // Downloaded by name from a catalog build (no date kept), and by an older sync (no folder).
            keep(cam, "102MSDCF/DSC00001.ARW", folder = "102MSDCF", mtime = 0L)
            keep(cam, "102MSDCF/DSC00002.ARW", folder = "", mtime = cam.mtimeOf("102MSDCF/DSC00002.ARW"))
            start(cam)
            assertTrue("the loop reaches its long poll", cam.idle())

            assertEquals("no full file nobody asked for", 0, cam.count("GET /file/"))
            assertEquals("the photos the phone keeps are acked", 1, cam.count("POST /ack/1"))
            assertEquals(1, cam.count("POST /ack/2"))
            assertEquals("nothing else leaves the queue", listOf(3, 4, 5, 6, 7), cam.queue.keys.toList())
            assertEquals("the RAWs' previews: ${cam.requests}", 4, cam.count("GET /preview/"))
            assertEquals("no JPEG preview to ask for without a catalog", 0, cam.count("GET /preview/7"))
            val snap = WifiSyncForegroundService.getSnapshot(context)
            assertEquals(0, snap["cameraCatalog"])
            assertEquals("no tile, no file counted", 0, (snap["cameraQueue"] as List<*>).size)
            assertEquals(Bar(0, 0), bar())
            assertEquals("the previews, counted as the card's", 4, (cardSync()["previewsTotal"] as Number).toInt())
            // The card as the app shows it: the queue's photos, previews kept, sendable.
            val rows = CardLedger.open(context) { l -> l.rows(cameraId) }.associateBy { it.key }
            for (n in 3..6) assertEquals(CardRow.PREVIEW_FETCHED, rows.getValue("102MSDCF/DSC%05d.ARW".format(n)).preview)
            assertEquals(
                (3..6).map { rowKeyOf(cam, "102MSDCF/DSC%05d.ARW".format(it)) }.toSet() + rowKeyOf(cam, "102MSDCF/DSC00007.JPG"),
                WifiSyncForegroundService.queuedRowKeys(cameraId)
            )

            // A photo's Download: that file comes by its seq, and is acked.
            ask("102MSDCF/DSC00005.ARW")
            assertTrue(waitFor(15_000L) { cam.count("POST /ack/5") == 1 })
            assertEquals(1, cam.count("GET /file/"))
            assertEquals(1, cam.count("GET /file/5"))
            assertEquals(listOf(3, 4, 6, 7), cam.queue.keys.toList())
            assertTrue(cam.idle())
            val idle = cam.requestsDuring(4_000L)
            assertTrue("a resting loop: ${idle.size} requests in 4 s: $idle", idle.size <= 16)
            assertEquals("still nothing else downloaded", 1, cam.count("GET /file/"))
        }
    }

    /**
     * The owner's camera test of 04/12: Download on a photo listed from an
     * earlier catalog build showed "downloading one file" for ever, since a
     * WiFiSync without a catalog cannot send a file its queue does not list.
     * Once the camera has looked over its card, such a request is dropped.
     */
    @Test
    fun withoutACatalogAFileAskedFromAnOldCardListIsNoLongerAskedFor() {
        noCatalogCamera().use { cam ->
            // Listed by a catalog build earlier, gone from this queue.
            cam.files["102MSDCF/DSC00009.ARW"] = ByteArray(3_000)
            SyncConfig.migrateCardState(context)
            askedBefore(cam, listOf("102MSDCF/DSC00009.ARW"))
            cam.discovering = true
            start(cam)
            assertTrue(cam.idle())
            assertEquals("the camera still looks over its card: it may come", 1, askedInLedger())
            assertFalse(WifiSyncForegroundService.queuedRowKeys(cameraId)!!.contains(rowKeyOf(cam, "102MSDCF/DSC00009.ARW")))

            cam.discovering = false
            cardChanged()
            assertTrue("no longer asked for", waitFor(15_000L) { askedInLedger() == 0 })
            assertTrue("the bar goes", waitFor(5_000L) { bar() == Bar(0, 0) })
            assertEquals("nothing downloaded", 0, cam.count("GET /file/"))
        }
    }

    /** "Sync now", or a pull on the gallery: the camera is looked at again whole. */
    private fun syncNow() {
        controller!!.get().onStartCommand(intent(WifiSyncForegroundService.ACTION_SYNC_NOW), 0, 3)
    }

    private fun onCard(key: String) = CardLedger.open(context) { l -> l.rows(cameraId).first { it.key == key }.onCard }

    private fun snap(key: String) = (WifiSyncForegroundService.getSnapshot(context)[key] as Number).toLong()

    /**
     * The owner's camera test of 04/12: photos deleted on the camera while it
     * synced (a WiFiSync without a catalog) stayed in the gallery. Its queue
     * keeps them and their /file answers 503 "open_failed": looked at one
     * byte at a time, they leave "on the camera". Nothing is acked, nothing
     * downloaded, the phone's copies stay.
     */
    @Test
    fun withoutACatalogAPhotoDeletedOnTheCameraLeavesTheGallery() {
        noCatalogCamera().use { cam ->
            keep(cam, "102MSDCF/DSC00001.ARW", folder = "102MSDCF", mtime = 0L)
            cam.deleted.add("102MSDCF/DSC00004.ARW")
            start(cam)
            assertTrue(cam.idle())
            // On its own, at the first turn: the queue's files are looked at.
            assertTrue("deleted on the camera: off the card", waitFor(10_000L) { !onCard("102MSDCF/DSC00004.ARW") })
            assertTrue(onCard("102MSDCF/DSC00003.ARW"))
            assertEquals("looked at twice", 2, cam.count("PROBE /file/4"))
            assertEquals("never asked of the camera for a file already on the phone", 0, cam.count("PROBE /file/1"))
            assertEquals("no download", 0, cam.count("GET /file/"))
            assertTrue("nothing acked for it", cam.queue.containsKey(4))
            assertEquals(1, SyncStore.open(context) { it.totalCount() })

            // Deleted while connected: a pull looks again at once.
            cam.deleted.add("102MSDCF/DSC00006.ARW")
            val before = snap("cardCheckedAtMs")
            syncNow()
            assertTrue(waitFor(15_000L) { snap("cardCheckedAtMs") > before })
            assertFalse(onCard("102MSDCF/DSC00006.ARW"))
            assertEquals("the photos that left it this time", 1L, snap("cardGone"))

            // Back on the card (a passing refusal after all): on the camera again.
            cam.deleted.clear()
            val again = snap("cardCheckedAtMs")
            syncNow()
            assertTrue(waitFor(15_000L) { snap("cardCheckedAtMs") > again })
            assertTrue(onCard("102MSDCF/DSC00004.ARW"))
            assertTrue(onCard("102MSDCF/DSC00006.ARW"))
            assertEquals(0, cam.count("GET /file/"))
        }
    }

    /** With a catalog, a pull reads the card again: a photo deleted on the camera leaves the gallery. */
    @Test
    fun withACatalogAPullReadsTheCardAgain() {
        camera().use { cam ->
            start(cam)
            // The card read, the queue acked (the card serves every file by name).
            assertTrue(waitFor(20_000L) { cam.queue.isEmpty() })
            assertTrue(cam.idle())
            assertTrue(onCard("102MSDCF/DSC00006.ARW"))
            cam.files.remove("102MSDCF/DSC00006.ARW")
            val before = snap("cardCheckedAtMs")
            syncNow()
            assertTrue(waitFor(15_000L) { snap("cardCheckedAtMs") > before })
            assertFalse(onCard("102MSDCF/DSC00006.ARW"))
            assertTrue(onCard("102MSDCF/DSC00005.ARW"))
            assertEquals(1L, snap("cardGone"))
        }
    }

    /**
     * A card read that lists nothing (card out, not mounted yet, an older
     * WiFiSync's "no A:/DCIM") emptied the gallery at once. One empty read
     * now keeps the card's files; a second one in a row (a formatted card)
     * marks them gone.
     */
    @Test
    fun oneEmptyCardReadKeepsTheGalleryAndASecondOneConfirms() {
        camera().use { cam ->
            start(cam)
            assertTrue(waitFor(20_000L) { cam.queue.isEmpty() })
            assertTrue(cam.idle())
            assertTrue(onCard("102MSDCF/DSC00006.ARW"))
            cam.files.clear()
            val before = snap("cardCheckedAtMs")
            syncNow()
            assertTrue(waitFor(15_000L) { snap("cardCheckedAtMs") > before })
            assertTrue("one empty read keeps the card's files", onCard("102MSDCF/DSC00006.ARW"))
            assertTrue(onCard("102MSDCF/DSC00001.ARW"))
            assertEquals(0L, snap("cardGone"))
            val again = snap("cardCheckedAtMs")
            syncNow()
            assertTrue(waitFor(15_000L) { snap("cardCheckedAtMs") > again })
            assertFalse("a second empty read confirms", onCard("102MSDCF/DSC00006.ARW"))
            assertEquals(6L, snap("cardGone"))
        }
    }

    @Test
    fun theSnapshotSaysWhenSomethingLastMoved() {
        camera().use { cam ->
            cam.refuseCard = true
            start(cam)
            assertTrue(cam.idle())
            val asked = System.currentTimeMillis()
            ask("102MSDCF/DSC00004.ARW")
            assertTrue(waitFor(15_000L) { cam.count("POST /ack/4") == 1 })
            val moved = (WifiSyncForegroundService.getSnapshot(context)["movedAtMs"] as Number).toLong()
            assertTrue("the download moved at $moved, asked at $asked", moved >= asked)
        }
    }
}

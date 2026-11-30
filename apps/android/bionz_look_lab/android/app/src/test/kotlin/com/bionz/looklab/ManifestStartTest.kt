package com.bionz.looklab

import org.junit.Assert.assertEquals
import org.junit.Test

/** Where the sync reads the camera's manifest from (manifestStart in SyncModels.kt). */
class ManifestStartTest {

    private fun status(ack: Int, head: Int) = CameraStatus(
        cameraId = "a6400001", fw = "", queueHead = head, queueLen = head - ack,
        ack = ack, powerState = 2, apChanspec = 36, apWidth = 80, uptimeMs = 1_000L
    )

    @Test
    fun afterAnOffOnWithALongQueueItStartsFromTheCameraAck() {
        // The phone acked up to seq 30 last session; after OFF/ON the camera
        // re-queues 100 photos as seq 1..100 (folder mode). Reading from 30
        // would skip seq 1..30, and acking 31 would pass them on the camera.
        assertEquals(0, manifestStart(30, status(ack = 0, head = 100)))
    }

    @Test
    fun afterAnOffOnWithAShortQueueItStartsFromTheCameraAck() {
        assertEquals(0, manifestStart(30, status(ack = 0, head = 5)))
    }

    @Test
    fun withinOneSessionTheStoredWatermarkIsKept() {
        assertEquals(12, manifestStart(12, status(ack = 12, head = 40)))
    }

    @Test
    fun aStoredWatermarkBehindTheAckIsKept() {
        // The camera lists from max(since, ack) + 1 anyway: nothing is skipped.
        assertEquals(3, manifestStart(3, status(ack = 7, head = 9)))
    }
}

package com.bionz.looklab

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The rules the sync service applies around a live pass (no Android needed). */
class LiveServiceRulesTest {

    private fun status(
        camera: String = "a6400001",
        uptime: Long,
        head: Int,
        ack: Int
    ) = CameraStatus(
        cameraId = camera, fw = "", queueHead = head, queueLen = head - ack, ack = ack,
        powerState = 2, apChanspec = 36, apWidth = 80, uptimeMs = uptime
    )

    @Test
    fun theSameSessionGoesOnWhileUptimeHeadAndAckMoveForward() {
        val t = CameraSessionTracker()
        assertEquals(CameraSessionTracker.Change.OTHER_CAMERA, t.note(status(uptime = 1_000, head = 7, ack = 0)))
        assertEquals(CameraSessionTracker.Change.SAME, t.note(status(uptime = 9_000, head = 7, ack = 3)))
        assertEquals(CameraSessionTracker.Change.SAME, t.note(status(uptime = 30_000, head = 9, ack = 9)))
    }

    @Test
    fun anOffOnIsANewSession() {
        val t = CameraSessionTracker()
        t.note(status(uptime = 600_000, head = 40, ack = 38))
        // OFF/ON: uptime and seq start again.
        assertEquals(CameraSessionTracker.Change.NEW_SESSION, t.note(status(uptime = 4_000, head = 12, ack = 0)))
    }

    @Test
    fun anOffOnAfterALongAbsenceIsSeenThroughTheAck() {
        val t = CameraSessionTracker()
        t.note(status(uptime = 60_000, head = 10, ack = 10))
        // The phone was away longer than the old uptime and the new queue is
        // longer: only the ack going back tells the session changed.
        assertEquals(CameraSessionTracker.Change.NEW_SESSION, t.note(status(uptime = 900_000, head = 100, ack = 0)))
    }

    @Test
    fun anotherCameraIsSeen() {
        val t = CameraSessionTracker()
        t.note(status(uptime = 60_000, head = 10, ack = 10))
        assertEquals(
            CameraSessionTracker.Change.OTHER_CAMERA,
            t.note(status(camera = "a6c5b626", uptime = 90_000, head = 12, ack = 10))
        )
    }

    private fun viewWith(vararg names: String) = LiveSyncView.EMPTY.copy(
        items = names.mapIndexed { i, n ->
            LiveQueueItem(i + 1, n, 1L, LiveItemState.ON_CAMERA, hasPreview = false, receivedBytes = 0L)
        },
        filesTotal = names.size
    )

    @Test
    fun afterStopALateWriteFromTheOldRunIsDropped() {
        val slot = LiveViewSlot()
        val run = slot.open()
        assertTrue(slot.write(run, viewWith("DSC00001.ARW")))
        // Stop: a download still finishing writes its progress afterwards.
        slot.open()
        assertFalse(slot.write(run, viewWith("DSC00001.ARW")))
        assertTrue("no stale tiles after Stop", slot.view.items.isEmpty())
        assertEquals(0, slot.view.filesTotal)
    }

    @Test
    fun aNewRunWritesAgainAndAListedFileLeavesTheView() {
        val slot = LiveViewSlot()
        slot.open()
        val run = slot.open()
        assertTrue(slot.write(run, viewWith("DSC00001.ARW", "DSC00002.ARW")))
        slot.drop("DSC00001.ARW")
        assertEquals(listOf("DSC00002.ARW"), slot.view.items.map { it.name })
        assertTrue(slot.isCurrent(run))
    }

    @Test
    fun aPhotoListedBeforeOlderOnesStaysInPlaceInTheShownView() {
        val slot = LiveViewSlot()
        val run = slot.open()
        fun tile(seq: Int, state: LiveItemState) =
            LiveQueueItem(seq, "_DSC060$seq.ARW", 10L, state, hasPreview = false, receivedBytes = 0L)
        slot.write(
            run,
            LiveSyncView.EMPTY.copy(
                items = listOf(
                    tile(5, LiveItemState.ON_CAMERA),
                    tile(4, LiveItemState.SAVING),
                    tile(3, LiveItemState.RECEIVING)
                )
            )
        )
        slot.drop("_DSC0604.ARW")
        assertEquals(listOf(5, 4, 3), slot.view.items.map { it.seqId })
        assertEquals(LiveItemState.LANDED, slot.view.items[1].state)
        // The oldest tile goes: the synced list starts right after the tiles.
        slot.drop("_DSC0603.ARW")
        assertEquals(listOf(5, 4), slot.view.items.map { it.seqId })
    }
}

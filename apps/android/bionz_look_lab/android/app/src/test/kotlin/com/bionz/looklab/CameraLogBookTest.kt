package com.bionz.looklab

import java.io.File
import java.nio.file.Files
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** The camera's own log, kept on the phone across camera restarts. */
class CameraLogBookTest {
    private lateinit var dir: File
    private var wall = 1_764_470_000_000L // a fixed phone time

    private fun book(cap: Long = CameraLogBook.CAP_BYTES) = CameraLogBook(dir, { wall }, cap)

    /** The log lines without their phone time, headers as they are. */
    private fun lines(b: CameraLogBook) = b.file.readLines().map {
        if (it.startsWith("-----")) it else it.substring(25)
    }

    @Before
    fun setUp() {
        dir = Files.createTempDirectory("camlog").toFile()
    }

    @After
    fun tearDown() {
        dir.deleteRecursively()
    }

    @Test
    fun overlappingAnswersKeepEachLineOnce() {
        val b = book()
        b.noteStatus("a6c5b626", 10_000)
        assertEquals(3, b.addLines("1000 power 2\n1200 queued 1\n1300 queued 2\n"))
        // The ring's next answer repeats what it still holds.
        assertEquals(1, b.addLines("1200 queued 1\n1300 queued 2\n1400 file_served 1\n"))
        assertEquals(0, b.addLines("1300 queued 2\n1400 file_served 1\n"))
        val kept = lines(b)
        assertEquals("----- 2025-11-30 ", kept[0].take(17))
        assertTrue(kept[0].endsWith("camera a6c5b626 (uptime 10000 ms) -----"))
        assertEquals(listOf("1000 power 2", "1200 queued 1", "1300 queued 2", "1400 file_served 1"), kept.drop(1))
        // Each line carries the phone's time.
        assertTrue(b.file.readLines()[1].matches(Regex("\\d{4}-\\d\\d-\\d\\d \\d\\d:\\d\\d:\\d\\d\\.\\d{3}  1000 power 2")))
    }

    @Test
    fun aRestartedCameraGetsAMarkerAndItsLinesCountAgain() {
        val b = book()
        b.noteStatus("a6c5b626", 50_000)
        b.addLines("1000 power 2\n")
        b.noteStatus("a6c5b626", 61_000)
        b.noteStatus("a6c5b626", 3_000)
        // The same uptime and message after a restart is a new event.
        b.addLines("1000 power 2\n")
        val kept = lines(b)
        assertEquals(4, kept.size)
        assertTrue(kept[2].endsWith("camera restarted (uptime went from 61000 to 3000) -----"))
        assertEquals("1000 power 2", kept[3])
    }

    @Test
    fun anotherCameraGetsItsOwnSection() {
        val b = book()
        b.noteStatus("a6c5b626", 50_000)
        b.noteStatus("a6c5b626", 52_000)
        b.noteStatus("0badcafe", 90_000)
        val headers = lines(b).filter { it.startsWith("-----") }
        assertEquals(2, headers.size)
        assertTrue(headers[1].endsWith("another camera 0badcafe (uptime 90000 ms) -----"))
    }

    @Test
    fun theAppStartingAgainNeitherRepeatsLinesNorMissesARestart() {
        book().apply {
            noteStatus("a6c5b626", 50_000)
            addLines("1000 power 2\n1200 queued 1\n")
        }
        val again = book()
        again.noteStatus("a6c5b626", 55_000)
        assertEquals(0, again.addLines("1000 power 2\n1200 queued 1\n"))
        // The camera restarted while the app was away.
        val third = book()
        third.noteStatus("a6c5b626", 2_000)
        assertTrue(lines(third).last().endsWith("camera restarted (uptime went from 55000 to 2000) -----"))
        assertEquals(1, lines(third).count { it.startsWith("-----") && "restarted" in it })
    }

    @Test
    fun theFileRollsOverAtItsCapKeepingTheNewestWholeLines() {
        val cap = 4_096L
        val b = book(cap)
        b.noteStatus("a6c5b626", 1_000)
        for (i in 1..400) b.addLines("${1000 + i} queued $i\n")
        assertTrue("${b.file.length()} bytes", b.file.length() <= cap)
        val kept = b.file.readLines()
        assertTrue(kept.all { it.matches(Regex("\\d{4}-\\d\\d-\\d\\d \\S+  \\d+ queued \\d+")) })
        assertTrue(kept.last().endsWith("1400 queued 400"))
        assertFalse(kept.any { it.endsWith(" queued 1") })
        assertEquals(50, b.tail(50).size)
    }

    @Test
    fun onlyPrintableCameraTextIsKept() {
        val b = book()
        b.noteStatus("a6c5b626", 1_000)
        assertEquals(1, b.addLines("1000 power 2\n\u0000\u0007garbage\n   \n"))
        assertEquals(listOf("1000 power 2"), lines(b).drop(1))
    }

    @Test
    fun theLogIsReadAtMostEveryTenSeconds() {
        val s = CameraLogSchedule()
        val sec = 1_000_000_000L
        assertTrue(s.due(0))
        assertFalse(s.due(5 * sec))
        assertFalse(s.due(9 * sec))
        assertTrue(s.due(10 * sec))
        assertFalse(s.due(15 * sec))
    }
}

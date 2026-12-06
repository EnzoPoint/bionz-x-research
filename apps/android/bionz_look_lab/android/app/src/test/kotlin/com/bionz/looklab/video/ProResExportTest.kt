package com.bionz.looklab.video

import java.io.IOException
import java.nio.ByteBuffer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The export loop with a fake sink; the native writer has its own host test (tool/test_prores_host.sh). */
class ProResExportTest {

    private class FakeSink(private val failAt: Int = -1) : VideoFrameSink {
        val firstValues = mutableListOf<Int>()
        var finished = false
        var aborted = false
        var closed = false
        override var framesWritten = 0L
        override val bytesWritten get() = framesWritten * 1000

        override fun addRgb48(frame: ByteBuffer, strideValues: Int) {
            if (framesWritten.toInt() == failAt) throw ProResException("disk full")
            firstValues += frame.getShort(0).toInt()
            framesWritten++
        }
        override fun finish() { finished = true }
        override fun abort() { aborted = true }
        override fun close() { closed = true }
    }

    private val settings = ProResSettings(width = 16, height = 16)
    private val source = ProResExport.FrameSource { index, dst -> dst.putShort(0, index.toShort()) }

    @Test
    fun writesEveryFrameInOrderWithProgress() {
        val sink = FakeSink()
        val progress = mutableListOf<Pair<Int, Int>>()
        val out = ProResExport.run(sink, settings, 5, source, onProgress = { d, t -> progress += d to t })
        assertEquals(ProResExport.Outcome.Done(5, 5000), out)
        assertEquals(listOf(0, 1, 2, 3, 4), sink.firstValues)
        assertEquals((1..5).map { it to 5 }, progress)
        assertTrue(sink.finished && sink.closed)
        assertFalse(sink.aborted)
    }

    @Test
    fun cancelStopsAndAbortsWithoutFinishing() {
        val sink = FakeSink()
        var asked = 0
        val out = ProResExport.run(sink, settings, 10, source, isCancelled = { asked++ >= 3 })
        assertEquals(ProResExport.Outcome.Cancelled, out)
        assertEquals(3L, sink.framesWritten)
        assertTrue(sink.aborted && sink.closed)
        assertFalse(sink.finished)
    }

    @Test
    fun errorIsReportedAndPartialFileAborted() {
        val sink = FakeSink(failAt = 2)
        val out = ProResExport.run(sink, settings, 10, source)
        assertEquals(ProResExport.Outcome.Failed("disk full"), out)
        assertTrue(sink.aborted && sink.closed)
        assertFalse(sink.finished)
    }

    @Test
    fun sourceErrorIsReportedToo() {
        val sink = FakeSink()
        val broken = ProResExport.FrameSource { index, _ -> if (index == 1) throw IOException("clip truncated") }
        val out = ProResExport.run(sink, settings, 4, broken)
        assertEquals(ProResExport.Outcome.Failed("clip truncated"), out)
        assertTrue(sink.aborted)
    }

    @Test
    fun settingsRejectWhatTheEncoderCannotTake() {
        fun rejected(block: () -> Unit) = try { block(); false } catch (_: IllegalArgumentException) { true }
        assertTrue(rejected { ProResSettings(width = 1921, height = 1080) })
        assertTrue(rejected { ProResSettings(width = 1920, height = 8) })
        assertTrue(rejected { ProResSettings(width = 1920, height = 1080, fpsNum = 0) })
        assertTrue(rejected { ProResSettings(width = 1920, height = 1080, threads = -1) })
        val ok = ProResSettings(width = 1920, height = 1080)
        assertEquals(24000, ok.fpsNum)
        assertEquals(1001, ok.fpsDen)
        assertEquals(ProResProfile.HQ_422, ok.profile)
        assertEquals(1920 * 1080 * 6, ok.rgb48FrameBytes)
    }
}

package com.bionz.looklab

import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Stop lets the file in flight finish, and never waits on the caller's thread (SyncStop.kt). */
class SyncStopTest {

    /** A worker in the middle of a file until [fileDone] is counted down. */
    private fun busyWorker(fileDone: CountDownLatch) = Thread {
        fileDone.await()
    }.apply { start() }

    @Test
    fun theCallerDoesNotWaitAndTheLinkWaitsForTheFile() {
        val fileDone = CountDownLatch(1)
        val worker = busyWorker(fileDone)
        val released = CountDownLatch(1)

        val t0 = System.nanoTime()
        val waiter = runAfterWorker(worker, graceMs = 60_000L, post = { it.run() }) { released.countDown() }
        val callerMs = (System.nanoTime() - t0) / 1_000_000L

        assertTrue("the caller waited $callerMs ms", callerMs < 500L)
        assertFalse("the link must stay while the file is in flight", released.await(300, TimeUnit.MILLISECONDS))
        fileDone.countDown()
        assertTrue("let go once the file is done", released.await(5, TimeUnit.SECONDS))
        waiter.join(5_000L)
        assertFalse(waiter.isAlive)
    }

    @Test
    fun aFileStillRunningAfterTheGraceIsLeftBehind() {
        val fileDone = CountDownLatch(1)
        val worker = busyWorker(fileDone)
        val released = CountDownLatch(1)
        try {
            runAfterWorker(worker, graceMs = 200L, post = { it.run() }) { released.countDown() }

            assertTrue("let go after the grace", released.await(5, TimeUnit.SECONDS))
            assertTrue("the worker is not waited for any longer", worker.isAlive)
        } finally {
            fileDone.countDown()
        }
    }

    @Test
    fun withoutAWorkerTheLinkGoesAtOnce() {
        val released = CountDownLatch(1)

        runAfterWorker(null, graceMs = 60_000L, post = { it.run() }) { released.countDown() }

        assertTrue(released.await(2, TimeUnit.SECONDS))
    }

    @Test
    fun theLinkIsLetGoThroughPost() {
        // The service posts it to the main thread, where the link lives.
        val posted = ArrayList<Runnable>()
        var ran = 0

        runAfterWorker(null, graceMs = 0L, post = { synchronized(posted) { posted.add(it) } }) { ran++ }.join(2_000L)

        assertEquals(0, ran)
        synchronized(posted) { posted.single() }.run()
        assertEquals(1, ran)
    }
}

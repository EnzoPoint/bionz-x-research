package com.bionz.looklab

// How the sync stops (WifiSyncForegroundService.stopSyncLoop). Plain Kotlin,
// no Android types, so it is unit tested on the JVM (SyncStopTest).

/**
 * Runs [then] through [post] once [worker] has left its loop, or after
 * [graceMs] if it is still running by then; at once without a worker. The
 * caller does not wait: the thread returned does.
 *
 * Stop uses it so that neither the main thread waits for the worker, nor the
 * camera link goes while a file is in flight: closing a download mid-file
 * made the camera restart. The worker ends its current file, then leaves;
 * only then is the link let go ([then]). A file still running after the
 * grace is cut, and its partial file stays for a later resume.
 */
fun runAfterWorker(worker: Thread?, graceMs: Long, post: (Runnable) -> Unit, then: () -> Unit): Thread =
    Thread({
        try {
            worker?.join(graceMs.coerceAtLeast(1L)) // join(0) would wait for ever
        } catch (_: InterruptedException) {
            // Released early: let go now.
        }
        post(Runnable(then))
    }, "WiFiSyncStop").apply {
        isDaemon = true
        start()
    }

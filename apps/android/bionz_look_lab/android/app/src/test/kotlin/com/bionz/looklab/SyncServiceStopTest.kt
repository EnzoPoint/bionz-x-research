package com.bionz.looklab

import android.content.Context
import android.content.Intent
import android.os.Looper
import java.util.concurrent.CountDownLatch
import org.junit.After
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** Stop and destroy on the real service: the main thread never waits for the sync's threads. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class SyncServiceStopTest {
    private lateinit var context: Context

    @Before
    fun setUp() {
        context = RuntimeEnvironment.getApplication()
    }

    @After
    fun tearDown() {
        context.deleteDatabase("bionz_wifisync.db")
    }

    private fun intent(action: String) =
        Intent(context, WifiSyncForegroundService::class.java).setAction(action)

    @Test
    fun onDestroyDoesNotWaitForWorkStillQueued() {
        val service = Robolectric.buildService(WifiSyncForegroundService::class.java).create().get()
        val recordDone = CountDownLatch(1)
        // A record still being written when the service goes.
        service.postProcessExecutor.execute { recordDone.await() }
        try {
            val t0 = System.nanoTime()
            service.onDestroy()
            val ms = (System.nanoTime() - t0) / 1_000_000L

            assertTrue("onDestroy blocked the main thread for $ms ms", ms < 1_000L)
        } finally {
            recordDone.countDown()
        }
    }

    @Test
    fun stopEndsTheServiceOnceTheWorkerHasLeft() {
        val controller = Robolectric.buildService(WifiSyncForegroundService::class.java).create()
        val service = controller.get()
        service.onStartCommand(intent(WifiSyncForegroundService.ACTION_START), 0, 1)

        service.onStartCommand(intent(WifiSyncForegroundService.ACTION_STOP), 0, 2)

        // The worker was only waiting for the camera: it leaves at once, and
        // the service stops on the main thread right after.
        val shadow = shadowOf(service)
        val deadline = System.nanoTime() + 5_000_000_000L
        while (!shadow.isStoppedBySelf && System.nanoTime() < deadline) {
            shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(20)
        }
        assertTrue("the service stopped itself", shadow.isStoppedBySelf)
        assertTrue("its notification is gone", shadow.isForegroundStopped)
        assertFalse(WifiSyncForegroundService.getSnapshot(context)["serviceRunning"] as Boolean)
        controller.destroy()
    }
}

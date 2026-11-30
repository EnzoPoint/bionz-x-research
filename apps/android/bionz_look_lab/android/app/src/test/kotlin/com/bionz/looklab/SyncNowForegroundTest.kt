package com.bionz.looklab

import android.content.Context
import android.content.Intent
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/**
 * "Sync now" is sent with startForegroundService(). When it starts the
 * service, the service must go to the foreground at once: Android stops an
 * app whose service does not call startForeground() within seconds.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class SyncNowForegroundTest {
    private lateinit var context: Context

    @Before
    fun setUp() {
        context = RuntimeEnvironment.getApplication()
    }

    @After
    fun tearDown() {
        context.deleteDatabase("bionz_wifisync.db")
    }

    @Test
    fun syncNowStartingTheServiceGoesToTheForeground() {
        val controller = Robolectric.buildService(WifiSyncForegroundService::class.java).create()
        val service = controller.get()
        try {
            service.onStartCommand(
                Intent(context, WifiSyncForegroundService::class.java)
                    .setAction(WifiSyncForegroundService.ACTION_SYNC_NOW),
                0,
                1
            )

            val shadow = shadowOf(service)
            assertNotNull("startForeground() was called", shadow.lastForegroundNotification)
            assertEquals(WifiSyncForegroundService.NOTIFICATION_ID, shadow.lastForegroundNotificationId)
        } finally {
            service.onStartCommand(
                Intent(context, WifiSyncForegroundService::class.java)
                    .setAction(WifiSyncForegroundService.ACTION_STOP),
                0,
                2
            )
            controller.destroy()
        }
    }
}

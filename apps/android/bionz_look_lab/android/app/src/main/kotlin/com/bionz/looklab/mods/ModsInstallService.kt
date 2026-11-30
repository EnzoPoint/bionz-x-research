package com.bionz.looklab.mods

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/**
 * A foreground service (type connectedDevice) for the length of an install:
 * Android keeps the process running when the app leaves the screen, with an
 * ongoing notification. The install itself runs on the mods executor
 * (ModsUsb); this service only holds the process in the foreground.
 */
class ModsInstallService : Service() {

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val notification = notification(this)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (_: RuntimeException) {
            // Android refused the foreground start (for example no USB permission yet): the install still
            // runs, with the wake lock only.
            stopSelf()
        }
        return START_NOT_STICKY
    }

    companion object {
        private const val CHANNEL_ID = "mods_install"
        private const val NOTIFICATION_ID = 4342

        /** Before the first USB command of an install. */
        fun start(context: Context) {
            val intent = Intent(context, ModsInstallService::class.java)
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent) else context.startService(intent)
            } catch (_: RuntimeException) {
                // Not allowed from the background on this Android: the install runs with the wake lock only.
            }
        }

        /** After the install's last USB command. */
        fun stop(context: Context) {
            context.stopService(Intent(context, ModsInstallService::class.java))
        }

        private fun notification(context: Context): Notification {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && manager.getNotificationChannel(CHANNEL_ID) == null) {
                manager.createNotificationChannel(
                    NotificationChannel(CHANNEL_ID, "Camera mods install", NotificationManager.IMPORTANCE_LOW).apply {
                        description = "Shown while mods are copied to the camera's RAM."
                    },
                )
            }
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }
            return builder
                .setContentTitle("BIONZ Look Lab • Mods")
                .setContentText("Installing mods on the camera. Do not unplug it.")
                .setSmallIcon(android.R.drawable.stat_sys_upload)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .build()
        }
    }
}

package com.bionz.looklab.mods

import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * B: the install runs in a foreground service (type connectedDevice), so
 * Android does not freeze or kill it when the app leaves the screen.
 */
class ModsServiceManifestTest {
    private val manifest = File("src/main/AndroidManifest.xml").readText()

    @Test
    fun theInstallServiceIsAConnectedDeviceForegroundService() {
        val service = Regex("<service[^>]*ModsInstallService[^>]*/?>", RegexOption.DOT_MATCHES_ALL).find(manifest)?.value
        assertTrue("ModsInstallService declared", service != null)
        assertTrue(service!!, "android:foregroundServiceType=\"connectedDevice\"" in service)
        assertTrue(service, "android:exported=\"false\"" in service)
        assertTrue("android.permission.FOREGROUND_SERVICE_CONNECTED_DEVICE" in manifest)
    }
}

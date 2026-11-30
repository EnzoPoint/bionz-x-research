package com.bionz.looklab

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Method-channel calls of the first-run setup: its saved answers (kept in
 * the app's UI preferences, next to the language) and the runtime
 * permissions the manifest declares.
 *
 * Permission states sent to Dart: "granted", "denied" (Android can still
 * show its dialog) or "blocked" (only the app's system settings can change
 * it: refused for good, or notifications switched off).
 */
class OnboardingChannel(
    private val activity: Activity,
    private val prefs: () -> SharedPreferences
) {
    private var pendingRequest: MethodChannel.Result? = null

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
        when (call.method) {
            "getSetupState" -> result.success(
                mapOf(
                    "completed" to prefs().getBoolean(KEY_ONBOARDING_DONE, false),
                    "cameraModel" to prefs().getString(KEY_CAMERA_MODEL, null),
                    "wifiPending" to prefs().getBoolean(KEY_WIFI_PENDING, false),
                    "detectedCamera" to prefs().getString(KEY_DETECTED_CAMERA, null)
                )
            )
            "setOnboardingCompleted" -> {
                val done = args["completed"] as? Boolean ?: true
                prefs().edit().putBoolean(KEY_ONBOARDING_DONE, done).apply()
                result.success(null)
            }
            "setCameraModel" -> {
                val model = (args["model"] as? String)?.takeIf { it.isNotEmpty() }
                val edit = prefs().edit()
                if (model == null) edit.remove(KEY_CAMERA_MODEL) else edit.putString(KEY_CAMERA_MODEL, model)
                edit.apply()
                result.success(null)
            }
            // What the app read from the camera (Wi-Fi and USB), as the app
            // encodes it; kept as is.
            "setDetectedCamera" -> {
                val camera = (args["camera"] as? String)?.takeIf { it.isNotEmpty() }
                val edit = prefs().edit()
                if (camera == null) edit.remove(KEY_DETECTED_CAMERA) else edit.putString(KEY_DETECTED_CAMERA, camera)
                edit.apply()
                result.success(null)
            }
            "setWifiPending" -> {
                prefs().edit().putBoolean(KEY_WIFI_PENDING, args["pending"] as? Boolean ?: false).apply()
                result.success(null)
            }
            "getPermissionStates" -> result.success(permissionStates())
            "requestPermission" -> request(args["kind"] as? String, result)
            "openPermissionSettings" -> result.success(openSettings(args["kind"] as? String))
            "openUrl" -> result.success(openUrl(args["url"] as? String))
            else -> result.notImplemented()
        }
    }

    /** Called by the activity; answers the pending request, if any. */
    fun onRequestPermissionsResult(requestCode: Int) {
        if (requestCode != REQUEST_CODE) return
        pendingRequest?.success(permissionStates())
        pendingRequest = null
    }

    private fun permissionStates(): Map<String, Any> = mapOf(
        "sdk" to Build.VERSION.SDK_INT,
        "notifications" to notificationState(),
        "nearbyWifi" to runtimeState(wifiPermission()),
        // Android 13+ asks for nearby Wi-Fi devices; older versions file
        // Wi-Fi access under location (manifest: maxSdkVersion 32).
        "nearbyWifiKind" to if (Build.VERSION.SDK_INT >= TIRAMISU) "nearby" else "location"
    )

    private fun wifiPermission(): String =
        if (Build.VERSION.SDK_INT >= TIRAMISU) {
            Manifest.permission.NEARBY_WIFI_DEVICES
        } else {
            Manifest.permission.ACCESS_FINE_LOCATION
        }

    private fun notificationsEnabled(): Boolean =
        activity.getSystemService(NotificationManager::class.java)?.areNotificationsEnabled() ?: true

    private fun notificationState(): String {
        // Before Android 13 there is no runtime grant: only the switch in
        // the app's notification settings.
        if (Build.VERSION.SDK_INT < TIRAMISU) {
            return if (notificationsEnabled()) GRANTED else BLOCKED
        }
        val state = runtimeState(Manifest.permission.POST_NOTIFICATIONS)
        return if (state == GRANTED && !notificationsEnabled()) BLOCKED else state
    }

    private fun runtimeState(permission: String): String {
        if (activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) {
            return GRANTED
        }
        // Never asked: Android will show its dialog. Asked and no rationale
        // to show: refused for good, only settings can change it.
        val asked = prefs().getStringSet(KEY_ASKED, emptySet())?.contains(permission) == true
        return if (asked && !activity.shouldShowRequestPermissionRationale(permission)) BLOCKED else DENIED
    }

    private fun request(kind: String?, result: MethodChannel.Result) {
        val permission = when (kind) {
            "notifications" -> if (Build.VERSION.SDK_INT >= TIRAMISU) Manifest.permission.POST_NOTIFICATIONS else null
            "nearbyWifi" -> wifiPermission()
            else -> null
        }
        if (permission == null ||
            activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(permissionStates())
            return
        }
        if (pendingRequest != null) {
            result.error("BUSY", "A permission request is already open", null)
            return
        }
        val asked = prefs().getStringSet(KEY_ASKED, emptySet()).orEmpty().toMutableSet()
        asked.add(permission)
        prefs().edit().putStringSet(KEY_ASKED, asked).apply()
        pendingRequest = result
        activity.requestPermissions(arrayOf(permission), REQUEST_CODE)
    }

    private fun openSettings(kind: String?): Boolean {
        val intent = if (kind == "notifications") {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
        } else {
            Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", activity.packageName, null)
            )
        }
        return start(intent)
    }

    /** Opens a web page in the browser. Only https links are accepted. */
    private fun openUrl(url: String?): Boolean {
        if (url == null || !url.startsWith("https://")) return false
        return start(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addCategory(Intent.CATEGORY_BROWSABLE))
    }

    private fun start(intent: Intent): Boolean = try {
        activity.startActivity(intent)
        true
    } catch (_: ActivityNotFoundException) {
        false
    }

    companion object {
        private const val REQUEST_CODE = 2001
        private const val TIRAMISU = Build.VERSION_CODES.TIRAMISU
        private const val GRANTED = "granted"
        private const val DENIED = "denied"
        private const val BLOCKED = "blocked"
        private const val KEY_ONBOARDING_DONE = "onboardingCompleted"
        private const val KEY_CAMERA_MODEL = "cameraModel"
        private const val KEY_WIFI_PENDING = "wifiPending"
        private const val KEY_DETECTED_CAMERA = "detectedCamera"
        private const val KEY_ASKED = "askedPermissions"
    }
}

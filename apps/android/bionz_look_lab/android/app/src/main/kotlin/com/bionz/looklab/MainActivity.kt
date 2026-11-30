package com.bionz.looklab

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import androidx.core.content.FileProvider
import com.bionz.looklab.mods.ModsCatalogChannel
import com.bionz.looklab.mods.ModsChannel
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicLong

class MainActivity : FlutterActivity() {

    private val mainHandler = Handler(Looper.getMainLooper())
    private val lookExecutor = Executors.newSingleThreadExecutor()

    // Grid thumbnails get their own thread so they never wait behind an
    // editor render or an export running on lookExecutor.
    private val thumbExecutor = Executors.newSingleThreadExecutor()

    // "Test connection" waits on the network (about 3 s at most).
    private val connectionTestExecutor = Executors.newSingleThreadExecutor()

    // Settings › Storage: the folder photos are saved to (SaveFolder.kt).
    private val saveFolder = SaveFolderChannel(this)
    private val previewGen = AtomicLong(0L)

    // First-run setup: its saved answers and the runtime permissions.
    private val setup = OnboardingChannel(this) { uiPreferences() }
    private var eventSink: EventChannel.EventSink? = null
    private var modsChannel: ModsChannel? = null
    private var modsCatalogChannel: ModsCatalogChannel? = null
    private val stateListener: (Map<String, Any>) -> Unit = { snap ->
        mainHandler.post {
            eventSink?.success(snap)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                handleMethod(call, result)
            }

        // Mods (lab): read-only camera scan over USB.
        modsChannel = ModsChannel(this, flutterEngine.dartExecutor.binaryMessenger).also {
            // Opened by plugging the camera in: claim its interface at once.
            it.handleIntent(intent)
        }
        // Mods: catalog files, custom .mod import (file picker) and the install preview.
        modsCatalogChannel = ModsCatalogChannel(this, flutterEngine.dartExecutor.binaryMessenger)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    WifiSyncForegroundService.addListener(stateListener)
                    events?.success(WifiSyncForegroundService.getSnapshot(this@MainActivity))
                }

                override fun onCancel(arguments: Any?) {
                    WifiSyncForegroundService.removeListener(stateListener)
                    eventSink = null
                }
            })
    }

    private fun handleMethod(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startService" -> {
                requestNotificationPermissionIfNeeded()
                val intent = Intent(this, WifiSyncForegroundService::class.java).apply {
                    action = WifiSyncForegroundService.ACTION_START
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    startForegroundService(intent)
                } else {
                    startService(intent)
                }
                result.success(true)
            }
            "joinCameraWifi" -> {
                // Asks Android for the camera network (CameraLink) inside the
                // sync service, which holds it while sync runs. The outcome
                // comes back in the snapshot ("cameraLink").
                requestNotificationPermissionIfNeeded()
                val intent = Intent(this, WifiSyncForegroundService::class.java).apply {
                    action = WifiSyncForegroundService.ACTION_JOIN_WIFI
                }
                startForegroundService(intent)
                result.success(true)
            }
            "stopService" -> {
                val intent = Intent(this, WifiSyncForegroundService::class.java).apply {
                    action = WifiSyncForegroundService.ACTION_STOP
                }
                startService(intent)
                result.success(true)
            }
            "syncNow" -> {
                val intent = Intent(this, WifiSyncForegroundService::class.java).apply {
                    action = WifiSyncForegroundService.ACTION_SYNC_NOW
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    startForegroundService(intent)
                } else {
                    startService(intent)
                }
                result.success(true)
            }
            "getItNow" -> {
                // Only a running sync can act on it: no service started for it.
                val name = call.argument<String>("dcfName").orEmpty()
                if (name.isNotEmpty()) {
                    startService(
                        Intent(this, WifiSyncForegroundService::class.java).apply {
                            action = WifiSyncForegroundService.ACTION_GET_NOW
                            putExtra(WifiSyncForegroundService.EXTRA_DCF_NAME, name)
                        }
                    )
                }
                result.success(true)
            }
            "getCameraLog" -> {
                val lines = call.argument<Int>("lines") ?: 50
                val file = File(WifiSyncForegroundService.cameraLogDir(this), CameraLogBook.FILE_NAME)
                result.success(CameraLogBook.tailOf(file, lines))
            }
            "shareCameraLog" -> {
                val file = File(WifiSyncForegroundService.cameraLogDir(this), CameraLogBook.FILE_NAME)
                if (!file.isFile) {
                    result.success(false)
                } else {
                    val uri = FileProvider.getUriForFile(this, "$packageName.cameralog", file)
                    val send = Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_STREAM, uri)
                        putExtra(Intent.EXTRA_SUBJECT, "BIONZ Look Lab camera log")
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    startActivity(Intent.createChooser(send, null))
                    result.success(true)
                }
            }
            "getConfig" -> {
                result.success(SyncConfig.load(this).toMap())
            }
            "saveConfig" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val current = SyncConfig.load(this)
                val updated = SyncConfig(
                    ssid = (args["ssid"] as? String) ?: current.ssid,
                    psk = (args["psk"] as? String) ?: current.psk,
                    host = (args["host"] as? String) ?: current.host,
                    port = (args["port"] as? Number)?.toInt() ?: current.port,
                    autoSuggestWifi = (args["autoSuggestWifi"] as? Boolean) ?: current.autoSuggestWifi,
                    arwInstantPreview = (args["arwInstantPreview"] as? Boolean) ?: current.arwInstantPreview
                )
                SyncConfig.save(this, updated)
                result.success(updated.toMap())
            }
            "getSnapshot" -> {
                result.success(WifiSyncForegroundService.getSnapshot(this))
            }
            "testConnection" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val cfg = SyncConfig.load(this)
                val host = (args["host"] as? String)?.takeIf { it.isNotBlank() } ?: cfg.host
                val port = (args["port"] as? Number)?.toInt() ?: cfg.port
                val appContext = applicationContext
                connectionTestExecutor.execute {
                    val outcome = try {
                        ConnectionCheck.run(appContext, host, port)
                    } catch (t: Throwable) {
                        ConnectionCheck.failure(ConnectionCheck.Reason.UNKNOWN)
                    }
                    mainHandler.post {
                        // The activity may be gone by now; nobody waits then.
                        try {
                            result.success(outcome)
                        } catch (_: Throwable) {
                        }
                    }
                }
            }
            "isIgnoringBatteryOptimizations" -> {
                val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                result.success(pm.isIgnoringBatteryOptimizations(packageName))
            }
            "requestBatteryOptimizationExemption" -> {
                val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                    data = Uri.parse("package:$packageName")
                }
                startActivity(intent)
                result.success(true)
            }
            "openWifiSettings" -> {
                startActivity(Intent(Settings.ACTION_WIFI_SETTINGS))
                result.success(true)
            }
            "clearLogs" -> {
                WifiSyncForegroundService.clearLogs()
                result.success(true)
            }
            "getCameraHistory" -> {
                result.success(SyncStore.open(this) { it.cameraHistory() })
            }
            "getRecentFiles" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val cameraId = (args["cameraId"] as? String)?.takeIf { it.isNotEmpty() }
                val limit = (args["limit"] as? Number)?.toInt() ?: 50
                result.success(SyncStore.open(this) { it.recentFiles(limit, cameraId) }.map { it.toMap() })
            }
            "forgetCamera" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val cameraId = (args["cameraId"] as? String) ?: ""
                val history = SyncStore.open(this) { store ->
                    if (cameraId.isNotEmpty()) store.forgetCamera(cameraId)
                    store.cameraHistory()
                }
                WifiSyncForegroundService.refreshFromStore(this)
                result.success(history)
            }
            "clearSyncHistory" -> {
                val history = SyncStore.open(this) { store ->
                    store.clearHistory()
                    store.cameraHistory()
                }
                WifiSyncForegroundService.refreshFromStore(this)
                result.success(history)
            }
            "getAppLanguage" -> {
                result.success(uiPreferences().getString(KEY_APP_LANGUAGE, null))
            }
            "setAppLanguage" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val code = (args["code"] as? String)?.takeIf { it.isNotEmpty() }
                val edit = uiPreferences().edit()
                if (code == null) edit.remove(KEY_APP_LANGUAGE) else edit.putString(KEY_APP_LANGUAGE, code)
                edit.apply()
                result.success(null)
            }
            "getSetupState", "setOnboardingCompleted", "setCameraModel", "setWifiPending", "setDetectedCamera",
            "getPermissionStates", "requestPermission", "openPermissionSettings", "openUrl" -> {
                setup.handle(call, result)
            }
            "getLookCatalog" -> {
                result.success(buildLookCatalogMap())
            }
            "saveLookPreset" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val store = LookPresetStore(this)
                store.savePreset(LookPreset.fromMap(args))
                WifiSyncForegroundService.refreshHookLabel(this)
                result.success(buildLookCatalogMap())
            }
            "deleteLookPreset" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val id = (args["id"] as? String) ?: ""
                LookPresetStore(this).deletePreset(id)
                WifiSyncForegroundService.refreshHookLabel(this)
                result.success(buildLookCatalogMap())
            }
            "setAutoApplyPreset" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val id = args["id"] as? String
                LookPresetStore(this).setAutoApplyPresetId(id)
                WifiSyncForegroundService.refreshHookLabel(this)
                result.success(buildLookCatalogMap())
            }
            "getGradedPhotos" -> {
                result.success(LookPresetStore(this).getGradedPhotoNames().toList())
            }
            "loadRawEditorSession" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val dcfName = (args["dcfName"] as? String) ?: ""
                val maxDim = (args["maxDim"] as? Number)?.toInt() ?: 1600
                lookExecutor.execute {
                    val session = try {
                        LookLabImageIO.loadEditorSession(this@MainActivity, dcfName, maxDim)
                    } catch (_: Throwable) {
                        null
                    }
                    mainHandler.post {
                        if (session == null) {
                            result.success(null)
                        } else {
                            result.success(
                                mapOf(
                                    "rgba" to session.rgbaBytes,
                                    "width" to session.width,
                                    "height" to session.height,
                                    "histRgb" to session.histRgb,
                                    "histW" to session.histW,
                                    "histH" to session.histH,
                                    "isLog2" to session.isLog2,
                                    "isTrueRaw" to session.isTrueRaw
                                )
                            )
                        }
                    }
                }
            }
            "loadPhotoThumbnail" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val dcfName = (args["dcfName"] as? String) ?: ""
                thumbExecutor.execute {
                    val bytes = try {
                        LookLabImageIO.loadThumbnailJpeg(this@MainActivity, dcfName)
                    } catch (_: Throwable) {
                        null
                    }
                    mainHandler.post { result.success(bytes) }
                }
            }
            "renderPhotoPreview" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val dcfName = (args["dcfName"] as? String) ?: ""
                val presetMap = args["preset"] as? Map<*, *> ?: emptyMap<String, Any>()
                val preset = LookPreset.fromMap(presetMap)
                val gen = previewGen.incrementAndGet()
                lookExecutor.execute {
                    if (gen != previewGen.get()) {
                        mainHandler.post { result.success(null) }
                        return@execute
                    }
                    val bytes = try {
                        LookLabImageIO.renderPreviewJpeg(this@MainActivity, dcfName, preset)
                    } catch (_: Throwable) {
                        null
                    }
                    mainHandler.post { result.success(bytes) }
                }
            }
            "renderPhotoPreviewWithHistogram" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val dcfName = (args["dcfName"] as? String) ?: ""
                val presetMap = args["preset"] as? Map<*, *> ?: emptyMap<String, Any>()
                val preset = LookPreset.fromMap(presetMap)
                val gen = previewGen.incrementAndGet()
                lookExecutor.execute {
                    if (gen != previewGen.get()) {
                        mainHandler.post { result.success(null) }
                        return@execute
                    }
                    val rendered = try {
                        LookLabImageIO.renderPreviewWithHistogram(
                            this@MainActivity,
                            dcfName,
                            preset
                        )
                    } catch (_: Throwable) {
                        null
                    }
                    mainHandler.post {
                        if (rendered == null) {
                            result.success(null)
                        } else {
                            result.success(
                                mapOf(
                                    "jpeg" to rendered.jpegBytes,
                                    "r" to rendered.histR.toList(),
                                    "g" to rendered.histG.toList(),
                                    "b" to rendered.histB.toList(),
                                    "l" to rendered.histL.toList()
                                )
                            )
                        }
                    }
                }
            }
            "exportGradedPhoto" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val dcfName = (args["dcfName"] as? String) ?: ""
                val presetMap = args["preset"] as? Map<*, *> ?: emptyMap<String, Any>()
                val preset = LookPreset.fromMap(presetMap)
                lookExecutor.execute {
                    try {
                        val res = LookLabImageIO.exportGradedToMediaStore(this@MainActivity, dcfName, preset)
                        mainHandler.post {
                            result.success(
                                mapOf(
                                    "localPath" to res.localPath,
                                    "elapsedMs" to res.elapsedMs,
                                    "width" to res.width,
                                    "height" to res.height
                                )
                            )
                        }
                    } catch (t: Throwable) {
                        mainHandler.post {
                            result.error("EXPORT_FAILED", t.message ?: "Export failed", null)
                        }
                    }
                }
            }
            else -> if (!saveFolder.handle(call, result)) result.notImplemented()
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (!saveFolder.onActivityResult(requestCode, resultCode, data) &&
            modsCatalogChannel?.onActivityResult(requestCode, resultCode, data) != true
        ) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    /** The sync's notification needs this from Android 13; asked on start. */
    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1001)
        }
    }

    // App display choices, kept apart from the sync settings (SyncConfig).
    private fun uiPreferences() = getSharedPreferences(UI_PREFS_NAME, Context.MODE_PRIVATE)

    private fun buildLookCatalogMap(): Map<String, Any?> {
        val store = LookPresetStore(this)
        return mapOf(
            "stocks" to SpektraFilmEngine.stockInfos().map { it.toMap() },
            "papers" to SpektraFilmEngine.paperInfos().map { it.toMap() },
            "presets" to store.listPresets().map { it.toMap() },
            "autoApplyPresetId" to store.getAutoApplyPresetId()
        )
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        modsChannel?.handleIntent(intent)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        setup.onRequestPermissionsResult(requestCode)
    }

    override fun onDestroy() {
        // Recreated (rotation, folding): an install keeps running and the camera stays claimed.
        modsChannel?.dispose(finishing = !isChangingConfigurations)
        modsChannel = null
        modsCatalogChannel?.dispose()
        modsCatalogChannel = null
        WifiSyncForegroundService.removeListener(stateListener)
        lookExecutor.shutdownNow()
        thumbExecutor.shutdownNow()
        connectionTestExecutor.shutdownNow()
        super.onDestroy()
    }

    companion object {
        private const val METHOD_CHANNEL = "com.bionz.looklab/sync"
        private const val EVENT_CHANNEL = "com.bionz.looklab/events"
        private const val UI_PREFS_NAME = "bionz_looklab_ui"
        private const val KEY_APP_LANGUAGE = "appLanguage"
    }
}

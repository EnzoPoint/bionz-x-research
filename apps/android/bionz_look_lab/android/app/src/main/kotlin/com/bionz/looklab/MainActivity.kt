package com.bionz.looklab

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.net.wifi.WifiInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import androidx.core.content.FileProvider
import com.bionz.looklab.mods.ModsCatalogChannel
import com.bionz.looklab.mods.ModsChannel
import com.bionz.looklab.video.RawVideoEngineAdapter
import com.bionz.looklab.video.VideoRawChannel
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

    // Settings › Storage: the folder photos are saved to (SaveFolder.kt).
    private val saveFolder = SaveFolderChannel(this)

    // "Test connection" waits on the network (about 3 s at most).
    private val connectionTestExecutor = Executors.newSingleThreadExecutor()
    private val previewGen = AtomicLong(0L)

    // First-run setup: its saved answers and the runtime permissions.
    private val setup = OnboardingChannel(this) { uiPreferences() }
    private var eventSink: EventChannel.EventSink? = null
    private var modsChannel: ModsChannel? = null
    private var modsCatalogChannel: ModsCatalogChannel? = null
    private var videoRawChannel: VideoRawChannel? = null
    private val stateListener: (Map<String, Any>) -> Unit = { snap ->
        mainHandler.post {
            eventSink?.success(snap)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Requests and Pause of an earlier version are not carried over.
        SyncConfig.migrateCardState(this)
        // A photo deleted in the phone's gallery is "on the camera" again.
        PhoneCopies.watch(this)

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
        // Gallery > Video: RAW clips from a card reader, the camera over USB or WiFiSync (read only).
        // The native RAW video engine fills the Gallery's develop and export slots.
        RawVideoEngineAdapter.install()
        videoRawChannel = VideoRawChannel(this, flutterEngine.dartExecutor.binaryMessenger)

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
            "getCardFiles" -> {
                // The connected (or last) camera's card, as the ledger knows it.
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val cameraId = (args["cameraId"] as? String).orEmpty()
                val appContext = applicationContext
                thumbExecutor.execute {
                    val files = try {
                        val previews = LookLabImageIO.cardPreviews(appContext)
                        // A camera without a catalog sends only what its queue lists.
                        val queued = WifiSyncForegroundService.queuedRowKeys(cameraId)
                        // A file on the phone shows its phone copy (no preview was fetched for it).
                        val saved = SyncStore.open(appContext) { it.savedNames(cameraId) }
                        CardLedger.open(appContext) { it.rows(cameraId) }.map { row ->
                            val phoneName = if (row.downloaded) saved.of(row.folder, row.name, row.sizeBytes) else null
                            row.toMap(previewCached = previews.has(cameraId, row.folder, row.name)) +
                                ("queued" to (queued?.contains(row.rowKey) == true)) +
                                (if (phoneName != null) mapOf("phoneName" to phoneName) else emptyMap())
                        }
                    } catch (e: Throwable) {
                        // The gallery shows no card files: never without a trace.
                        WifiSyncForegroundService.logLine("Card list unreadable on the phone: $e")
                        emptyList()
                    }
                    mainHandler.post { result.success(files) }
                }
            }
            "requestCardFiles" -> {
                // A photo's full file ("urgent": first, never paused), or
                // "Download all files" (Pause holds it, Cancel drops it).
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val cameraId = (args["cameraId"] as? String).orEmpty()
                val keys = (args["keys"] as? List<*>)?.filterIsInstance<String>().orEmpty()
                val urgent = (args["urgent"] as? Boolean) ?: true
                val asked = if (cameraId.isEmpty() || keys.isEmpty()) {
                    0
                } else {
                    CardLedger.open(this) { it.request(cameraId, keys, System.currentTimeMillis(), urgent) }
                }
                if (asked > 0) {
                    WifiSyncForegroundService.refreshCard(this)
                    startForegroundService(cardChanged(start = true))
                }
                result.success(asked)
            }
            "cancelCardRequests" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val cameraId = (args["cameraId"] as? String).orEmpty()
                val n = if (cameraId.isEmpty()) 0 else CardLedger.open(this) { it.cancelRequests(cameraId) }
                // Cancel ends the downloads: the next "Download all files" is not paused.
                SyncConfig.setPaused(this, false)
                WifiSyncForegroundService.refreshCard(this)
                startService(cardChanged(start = false))
                result.success(n)
            }
            "setSyncPaused" -> {
                // Pause: "Download all files" stops after the file in flight; previews still come.
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                SyncConfig.setPaused(this, (args["paused"] as? Boolean) ?: false)
                WifiSyncForegroundService.refreshCard(this)
                startService(cardChanged(start = false))
                result.success(SyncConfig.isPaused(this))
            }
            "loadCardPreview" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val cameraId = (args["cameraId"] as? String).orEmpty()
                val folder = (args["folder"] as? String).orEmpty()
                val name = (args["name"] as? String).orEmpty()
                val maxDim = (args["maxDim"] as? Number)?.toInt() ?: 360
                thumbExecutor.execute {
                    val bytes = try {
                        LookLabImageIO.loadCardPreviewJpeg(this@MainActivity, cameraId, folder, name, maxDim)
                    } catch (_: Throwable) {
                        null
                    }
                    mainHandler.post { result.success(bytes) }
                }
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
                    arwInstantPreview = (args["arwInstantPreview"] as? Boolean) ?: current.arwInstantPreview,
                    connectionMode = (args["connectionMode"] as? String) ?: current.connectionMode
                )
                SyncConfig.save(this, updated)
                result.success(updated.toMap())
            }
            "bleScanCameras" -> {
                if (!ensureBlePermissions()) {
                    result.error("BLE_PERMISSION", "Bluetooth permission required", null)
                    return
                }
                val appContext = applicationContext
                connectionTestExecutor.execute {
                    val cams = BleProvisioner.scanCameras(appContext).map { it.toMap() }
                    mainHandler.post { result.success(cams) }
                }
            }
            "bleSendWifiCredentials" -> {
                if (!ensureBlePermissions()) {
                    result.error("BLE_PERMISSION", "Bluetooth permission required", null)
                    return
                }
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val address = (args["address"] as? String).orEmpty()
                val mode = (args["mode"] as? String) ?: SyncConfig.MODE_STA
                val ssid = (args["ssid"] as? String).orEmpty()
                val psk = (args["psk"] as? String).orEmpty()
                val appContext = applicationContext
                connectionTestExecutor.execute {
                    val res = BleProvisioner.sendWifiCredentials(appContext, address, mode, ssid, psk)
                    mainHandler.post { result.success(res.toMap()) }
                }
            }
            "discoverCameraOnLan" -> {
                val appContext = applicationContext
                connectionTestExecutor.execute {
                    val cams = LanDiscovery.discover(appContext, WifiSyncForegroundService.currentCameraNetwork).map { it.toMap() }
                    mainHandler.post { result.success(cams) }
                }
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
            "openWifiPanel" -> {
                // "Turn on Wi-Fi": apps cannot switch it on themselves since
                // Android 10, so the Wi-Fi panel opens over the app (minSdk
                // is 29). A build without the panel gets the Wi-Fi settings.
                try {
                    startActivity(Intent(Settings.Panel.ACTION_WIFI))
                } catch (_: ActivityNotFoundException) {
                    startActivity(Intent(Settings.ACTION_WIFI_SETTINGS))
                }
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
                                    "isTrueRaw" to session.isTrueRaw,
                                    "isFloat32" to session.isFloat32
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
            "getCurrentWifiInfo" -> {
                val ssid = currentPhoneWifiSsid()
                val prefs = getSharedPreferences("wifisync_wifi_creds", Context.MODE_PRIVATE)
                val psk = if (ssid.isNotEmpty()) (prefs.getString(ssid, "") ?: "") else ""
                result.success(mapOf("ssid" to ssid, "psk" to psk))
            }
            "saveWifiCredential" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<String, Any>()
                val ssid = ((args["ssid"] as? String) ?: "").trim()
                val psk = (args["psk"] as? String) ?: ""
                if (ssid.isNotEmpty()) {
                    getSharedPreferences("wifisync_wifi_creds", Context.MODE_PRIVATE)
                        .edit()
                        .putString(ssid, psk)
                        .apply()
                }
                result.success(null)
            }
            else -> if (!saveFolder.handle(call, result)) result.notImplemented()
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (!saveFolder.onActivityResult(requestCode, resultCode, data) &&
            modsCatalogChannel?.onActivityResult(requestCode, resultCode, data) != true &&
            videoRawChannel?.onActivityResult(requestCode, resultCode, data) != true
        ) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    /** Tells the sync the card's work changed (see WifiSyncForegroundService.ACTION_CARD_CHANGED). */
    private fun cardChanged(start: Boolean) =
        Intent(this, WifiSyncForegroundService::class.java).apply {
            action = WifiSyncForegroundService.ACTION_CARD_CHANGED
            putExtra(WifiSyncForegroundService.EXTRA_START, start)
        }

    private fun currentPhoneWifiSsid(): String {
        return try {
            var raw: String? = null
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                val net = cm?.activeNetwork
                val caps = if (net != null) cm.getNetworkCapabilities(net) else null
                if (caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true) {
                    raw = (caps.transportInfo as? WifiInfo)?.ssid
                }
            }
            if (raw.isNullOrEmpty() || raw == "<unknown ssid>") {
                val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                @Suppress("DEPRECATION")
                raw = wm?.connectionInfo?.ssid
            }
            val cleaned = raw?.trim()?.removePrefix("\"")?.removeSuffix("\"") ?: ""
            if (cleaned == "<unknown ssid>") "" else cleaned
        } catch (_: Throwable) {
            ""
        }
    }

    private fun ensureBlePermissions(): Boolean {
        val needed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            listOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT)
        } else {
            listOf(Manifest.permission.ACCESS_FINE_LOCATION)
        }
        val missing = needed.filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
        if (missing.isEmpty()) return true
        requestPermissions(missing.toTypedArray(), 1002)
        return false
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

    override fun onResume() {
        super.onResume()
        // Back from the gallery, where photos may have been deleted.
        PhoneCopies.checkSoon(this)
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
        // Also read by the sync service, for its notification's language.
        internal const val UI_PREFS_NAME = "bionz_looklab_ui"
        internal const val KEY_APP_LANGUAGE = "appLanguage"
    }
}

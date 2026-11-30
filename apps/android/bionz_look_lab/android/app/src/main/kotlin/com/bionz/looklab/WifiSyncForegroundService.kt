package com.bionz.looklab

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.provider.DocumentsContract
import java.io.File
import java.io.IOException
import java.net.Inet4Address
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArraySet
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock

class WifiSyncForegroundService : Service() {

    private val running = AtomicBoolean(false)
    private val syncSignal = Object()
    private var workerThread: Thread? = null
    // Internal for SyncServiceStopTest.
    internal val postProcessExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "WiFiSyncPostProc")
    }

    // Auto-apply grading (full-resolution RAW decode + film render) runs here,
    // one photo at a time, so it never delays publishing the next photo or
    // telling the app that a photo has arrived.
    private val gradeExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "WiFiSyncGrade")
    }

    // Staged files that a post-process or grade task still owns. A photo is
    // recorded before its grade runs, so drainVerifiedStaging must skip these
    // instead of deleting a file that is still waiting for its look.
    private val stagedInUse: MutableSet<String> = ConcurrentHashMap.newKeySet()

    // Set in onDestroy: grades still queued then are skipped, not run later.
    @Volatile
    private var destroyed = false

    // Bumped by every start and every stop (main thread): a worker keeps going
    // only while its own run is the current one (isCurrentRun).
    @Volatile
    private var runGen = 0

    // Stop is waiting for the worker to leave before the link and the service
    // go (finishStop). Main thread only.
    private var stopping = false

    private lateinit var store: SyncStore
    private lateinit var connectivityManager: ConnectivityManager
    private lateinit var wifiManager: WifiManager
    private lateinit var powerManager: PowerManager
    private var wifiLock: WifiManager.WifiLock? = null
    private var wakeLock: PowerManager.WakeLock? = null

    @Volatile
    private var boundCameraNetwork: Network? = null
        set(value) {
            field = value
            currentCameraNetwork = value
        }
    private var networkCallback: ConnectivityManager.NetworkCallback? = null

    // The camera Wi-Fi requested by the app (WifiNetworkSpecifier), held
    // while sync runs. When set, the sync binds to it and nothing else.
    private val mainHandler = Handler(Looper.getMainLooper())
    private lateinit var cameraLink: CameraLink

    @Volatile
    private var linkNetwork: Network? = null

    // "Sync now": each request gets an id; the worker answers the latest one
    // (how many files are coming) once it has read the camera's manifest.
    private val manualSyncs = java.util.concurrent.atomic.AtomicInteger(0)

    @Volatile
    private var manualAnswered = 0

    // The client of a long poll in progress, cut short by "Sync now".
    @Volatile
    private var waitingClient: CameraHttpClient? = null

    // The camera link is the active mode: the sync binds only to the network
    // it provides, never to another Wi-Fi (the home network would get every
    // request). Off when the user joins the camera Wi-Fi by hand.
    @Volatile
    private var linkMode = false

    // Last retry reason written to the log, so a long wait is one line.
    // Written by the worker and the main thread.
    @Volatile
    private var lastRetryLogged = ""

    // Live camera gallery (see LiveSync.kt). Worker thread only, except [landed],
    // which the post-processing thread fills when a full file is saved and listed.
    private val liveSession = LiveSyncSession()
    private val previewPolicy = PreviewPolicy()

    // "Get it now" on a camera tile (main thread), read by the live pass.
    private val priorityRequests = PriorityRequests()

    // The camera's own log, kept on the phone (CameraLog.kt). Worker thread only.
    private val cameraLog by lazy { CameraLogBook(cameraLogDir(this)) }
    private val logSchedule = CameraLogSchedule()
    private var cameraHasLog = true

    // One Range resume every 5 min at most, across runs (worker thread only).
    private val resumeBudget = ResumeBudget()

    /** Files the camera refuses (/file 503, 404, 410), set aside so the others come. Worker thread only. */
    private val unreadableFiles = UnreadableFiles()
    private var cameraSessions = CameraSessionTracker()
    private val landed: MutableSet<String> = ConcurrentHashMap.newKeySet()
    private val livePreviews by lazy { LookLabImageIO.livePreviews(this) }

    // Partial and verified files on their way in (keyed by folder, size and date).
    private val incoming by lazy { IncomingFiles(filesDir) }

    /** Highest seq seen in this camera session (0: none yet); newer previews come first. */
    private var seenMaxSeq = 0

    private val postTransferHook: PostTransferHook by lazy {
        object : PostTransferHook {
            override val name: String
                get() = currentHookLabel(this@WifiSyncForegroundService)

            override fun onFileVerified(record: SyncedFileRecord, verifiedFile: File?) {
                val preset = LookPresetStore(this@WifiSyncForegroundService).getAutoApplyPreset() ?: return
                try {
                    val res = LookLabImageIO.exportGradedToMediaStore(
                        this@WifiSyncForegroundService,
                        record.shownName,
                        preset,
                        sourceFile = verifiedFile
                    )
                    log("Auto-graded ${record.shownName} [${preset.name}] (${res.elapsedMs} ms) -> ${res.localPath}")
                } catch (t: Throwable) {
                    log("Auto-grade skipped (${record.shownName}): ${t.message}")
                }
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        store = SyncStore(this)
        connectivityManager = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        wifiManager = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
        cameraLink = CameraLink(
            requester = SpecifierLinkRequester(connectivityManager, mainHandler),
            clock = HandlerLinkClock(mainHandler),
            approvals = PrefsLinkApprovals(this),
            visibleAccessPoints = ::visibleAccessPoints,
            sdkInt = Build.VERSION.SDK_INT,
            log = ::log,
            listener = object : LinkListener {
                override fun onNetwork(network: Network?) = onLinkNetwork(network)
                override fun onStatus(status: LinkStatus, detail: String) = onLinkStatus(status, detail)
            }
        )
        livePreviews.clear() // left by a process that was killed mid-sync
        ensureNotificationChannel()
        updateState {
            syncedCount = store.totalCount()
            recentFiles = store.recentFiles()
            hookName = postTransferHook.name
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopSyncLoop()
                // A running sync stops the service once its worker has left.
                if (!stopping) stopService()
                return START_NOT_STICKY
            }
            ACTION_GET_NOW -> {
                // Only a running sync acts on it; it never starts one.
                if (!running.get()) {
                    // A Stop in progress stops the service itself, later.
                    if (!stopping) stopSelf(startId)
                    return START_NOT_STICKY
                }
                // The tile's file key (folder and name, ManifestEntry.key).
                val key = intent.getStringExtra(EXTRA_DCF_NAME)
                if (!key.isNullOrEmpty()) {
                    log("Get it now: $key")
                    priorityRequests.ask(key)
                }
                return START_STICKY
            }
            ACTION_SYNC_NOW -> {
                log("Manual sync trigger")
                val asked = manualSyncs.incrementAndGet()
                updateState { syncNowAsked = asked }
                // An idle long poll would hold the answer for up to 20 s.
                waitingClient?.abortWait()
                wakeWorker()
                if (!running.get()) {
                    // Sent with startForegroundService(): a sync it starts must be
                    // in the foreground at once, or Android stops the app.
                    startInForeground("Searching for A6400 5 GHz AP...")
                    startSyncLoop(userAsked = true)
                }
                return START_STICKY
            }
            ACTION_JOIN_WIFI -> {
                // "Connect to the camera's Wi-Fi": a tap in the app, so
                // Android may show its window. Starts the sync if needed.
                startInForeground("Looking for your camera…")
                if (running.get()) {
                    startLink(SyncConfig.load(this), userAsked = true)
                } else {
                    startSyncLoop(userAsked = true, forceLink = true)
                }
                return START_STICKY
            }
            else -> {
                startInForeground("Searching for A6400 5 GHz AP...")
                // A null intent is a restart by the system: nobody is there
                // to answer Android's window.
                startSyncLoop(userAsked = intent?.action == ACTION_START)
                return START_STICKY
            }
        }
    }

    override fun onDestroy() {
        destroyed = true
        // Destroyed while syncing (by the system): the same stop as Stop.
        stopSyncLoop()
        // Not waited for here, on the main thread: records still queued run on
        // their own thread, grades still queued see [destroyed] and are skipped,
        // and a photo that finishes later is recorded on the worker.
        postProcessExecutor.shutdown()
        gradeExecutor.shutdown()
        super.onDestroy()
    }

    private fun stopService() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun startInForeground(contentText: String) {
        val notif = buildNotification(contentText)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notif,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE or
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            )
        } else {
            startForeground(NOTIFICATION_ID, notif)
        }
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "Camera 5 GHz Background Sync",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Keeps Sony A6400 5 GHz transfer alive while screen is locked."
                    setShowBadge(false)
                }
                nm.createNotificationChannel(ch)
            }
        }
    }

    private fun buildNotification(text: String): Notification {
        val launchIntent = Intent(this, MainActivity::class.java)
        val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val contentPending = PendingIntent.getActivity(this, 0, launchIntent, pendingFlags)

        val stopIntent = Intent(this, WifiSyncForegroundService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPending = PendingIntent.getService(this, 1, stopIntent, pendingFlags)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setContentTitle("BIONZ Look Lab • WiFiSync")
            .setContentText(text)
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(contentPending)
            .addAction(android.R.drawable.ic_media_pause, "Stop", stopPending)
            .build()
    }

    private fun updateNotification(text: String) {
        val nm = getSystemService(NotificationManager::class.java)
        nm.notify(NOTIFICATION_ID, buildNotification(text))
    }

    private fun startSyncLoop(userAsked: Boolean, forceLink: Boolean = false) {
        if (!running.compareAndSet(false, true)) {
            wakeWorker()
            return
        }
        val gen = ++runGen
        stopping = false
        val cfg = SyncConfig.load(this)
        appliedCfg = cfg
        SyncConfig.preferences(this).registerOnSharedPreferenceChangeListener(prefsListener)
        removeWifiSuggestions()
        linkMode = cfg.autoSuggestWifi || forceLink
        registerNetworkCallback()
        if (linkMode) startLink(cfg, userAsked)
        acquireWifiLock()

        updateState {
            serviceRunning = true
            connectionState = "Connecting"
            ssid = cfg.ssid
            host = cfg.host
            port = cfg.port
            lastError = ""
            hookName = postTransferHook.name
        }
        log("Foreground sync started (${cfg.ssid} -> ${cfg.host}:${cfg.port})")

        // A stopped run's worker may still be ending its file: one worker
        // talks to the camera at a time.
        val previous = workerThread
        workerThread = Thread({
            try {
                previous?.join(STOP_GRACE_MS)
            } catch (_: InterruptedException) {
            }
            runSyncLoop(gen)
        }, "WiFiSyncWorker").apply { start() }
    }

    /**
     * Stops the sync without waiting on the main thread and without cutting a
     * file in flight. The worker ends its current file (saved, acked and
     * recorded) and leaves; only then do the camera link, the network binding
     * and the locks go, and the service with them (finishStop). A file still
     * running after [STOP_GRACE_MS] is cut, and its partial file kept.
     */
    private fun stopSyncLoop() {
        if (!running.compareAndSet(true, false)) return
        val gen = ++runGen
        stopping = true
        SyncConfig.preferences(this).unregisterOnSharedPreferenceChangeListener(prefsListener)
        // An idle long poll ends now; a download does not.
        waitingClient?.abortWait()
        wakeWorker()
        updateState {
            serviceRunning = false
            connectionState = "Stopped"
            activeFile = ""
            progress = 0.0
            speedMbps = 0.0
            // A download still running for a few seconds can no longer write it.
            live.open()
        }
        log("Foreground sync stopped")
        if (!destroyed) updateNotification("Stopping…")
        runAfterWorker(workerThread, STOP_GRACE_MS, post = { mainHandler.post(it) }) { finishStop(gen) }
    }

    /** The end of a stop, on the main thread, once the worker has left: see [stopSyncLoop]. */
    private fun finishStop(gen: Int) {
        // Started again meanwhile: the new run keeps the link.
        if (gen != runGen) return
        stopping = false
        cameraLink.stop()
        linkMode = false
        linkNetwork = null
        unregisterNetworkCallback()
        releaseTransferWakeLock()
        releaseWifiLock()
        boundCameraNetwork = null
        livePreviews.clear()
        if (!destroyed) stopService()
    }

    private fun isCurrentRun(gen: Int) = runGen == gen

    // Applies Settings changes to a running service. Registered in startSyncLoop and removed
    // in stopSyncLoop; SharedPreferences keeps listeners weakly, hence the field.
    // Limit: a worker already blocked in waitEvent() on a reachable old host only switches
    // when that long poll returns (up to EVENT_READ_TIMEOUT_MS, about 28 s).
    private val prefsListener = SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
        if (key in CONFIG_KEYS) onConfigChanged()
    }

    @Volatile
    private var appliedCfg: SyncConfig? = null

    private fun onConfigChanged() {
        if (!running.get()) return
        val cfg = SyncConfig.load(this)
        val prev = appliedCfg ?: return
        if (cfg == prev) return
        appliedCfg = cfg
        if (cfg.ssid != prev.ssid || cfg.psk != prev.psk || cfg.autoSuggestWifi != prev.autoSuggestWifi) {
            // Request the camera network again with the new name or password; a
            // link the user started stays up even without "join automatically".
            if (cfg.autoSuggestWifi || cameraLink.status != LinkStatus.IDLE) {
                startLink(cfg, userAsked = false)
            }
            updateState { ssid = cfg.ssid }
        }
        if (cfg.host != prev.host || cfg.port != prev.port) {
            rebindForConfig(cfg)
            updateState {
                host = cfg.host
                port = cfg.port
            }
            log("Endpoint changed -> ${cfg.host}:${cfg.port}")
            wakeWorker()
        }
    }

    // Keeps the current network when it is still valid for the new host; otherwise switches in
    // a single assignment so the worker never sees an unbound gap (a postAck there would fail
    // and the file would be downloaded twice).
    @Suppress("DEPRECATION")
    private fun rebindForConfig(cfg: SyncConfig) {
        if (linkMode) return
        val current = boundCameraNetwork
        if (current != null && isCameraWifiNetwork(current, cfg)) return
        val replacement = connectivityManager.allNetworks.firstOrNull { isCameraWifiNetwork(it, cfg) }
        boundCameraNetwork = replacement
        if (replacement != null) log("Bound Wi-Fi network $replacement")
    }

    private fun wakeWorker() {
        synchronized(syncSignal) {
            syncSignal.notifyAll()
        }
    }

    private fun sleepWithSignal(delayMs: Long) {
        synchronized(syncSignal) {
            try {
                syncSignal.wait(delayMs)
            } catch (_: InterruptedException) {
            }
        }
    }

    /**
     * Earlier versions suggested the camera network to Android. A suggested
     * network is joined as an internet network: Android checks it, can mark
     * it "no internet" and leave it for another Wi-Fi. The app now requests
     * it itself (CameraLink), so it takes back any old suggestion.
     */
    private fun removeWifiSuggestions() {
        try {
            // An empty list removes every suggestion this app made.
            wifiManager.removeNetworkSuggestions(emptyList())
        } catch (_: Throwable) {
        }
    }

    /**
     * Asks Android for the camera network. "Join automatically" (the saved
     * autoSuggestWifi setting) also makes the link come back by itself.
     */
    private fun startLink(cfg: SyncConfig, userAsked: Boolean) {
        linkMode = true
        // A network bound before the link (another Wi-Fi) is let go.
        if (boundCameraNetwork != linkNetwork) boundCameraNetwork = linkNetwork
        cameraLink.start(cfg.ssid, cfg.psk, userAsked, autoReconnect = cfg.autoSuggestWifi)
    }

    /** Access points of the last scan, by name; null without permission. */
    private fun visibleAccessPoints(): Map<String, Set<String>>? = try {
        @Suppress("DEPRECATION")
        wifiManager.scanResults
            .filter { !it.SSID.isNullOrEmpty() && !it.BSSID.isNullOrEmpty() }
            .groupBy({ it.SSID }, { it.BSSID.lowercase(Locale.US) })
            .mapValues { it.value.toSet() }
            .takeIf { it.isNotEmpty() }
    } catch (_: SecurityException) {
        null
    }

    private fun onLinkNetwork(network: Network?) {
        val previous = linkNetwork
        linkNetwork = network
        if (network != null) {
            boundCameraNetwork = network
            lastRetryLogged = ""
            wakeWorker()
        } else if (previous != null && boundCameraNetwork == previous) {
            boundCameraNetwork = null
        }
    }

    private fun onLinkStatus(status: LinkStatus, detail: String) {
        updateState {
            cameraLink = status.wire
            cameraLinkDetail = detail
        }
        if (status == LinkStatus.SEARCHING && running.get()) {
            updateNotification("Looking for your camera…")
        }
    }

    private fun hostSubnetPrefix(host: String): String {
        val lastDot = host.lastIndexOf('.')
        return if (lastDot > 0) host.substring(0, lastDot + 1) else host
    }

    private fun hasMatchingSubnet(lp: LinkProperties?, prefix: String): Boolean {
        if (lp == null || prefix.isEmpty()) return false
        for (la in lp.linkAddresses) {
            val addr = la.address
            if (addr is Inet4Address && (addr.hostAddress ?: "").startsWith(prefix)) {
                return true
            }
        }
        return false
    }

    private fun isCameraWifiNetwork(
        network: Network,
        cfg: SyncConfig,
        lp: LinkProperties? = connectivityManager.getLinkProperties(network),
        caps: NetworkCapabilities? = connectivityManager.getNetworkCapabilities(network)
    ): Boolean {
        if (caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) != true) return false
        val sameSubnet = hasMatchingSubnet(lp, hostSubnetPrefix(cfg.host))
        val validated = caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
        return if (cfg.host == SyncConfig.DEFAULT_HOST) {
            sameSubnet || !validated
        } else {
            sameSubnet || true
        }
    }

    private fun tryBindCameraNetwork(
        network: Network,
        lp: LinkProperties? = connectivityManager.getLinkProperties(network),
        caps: NetworkCapabilities? = connectivityManager.getNetworkCapabilities(network)
    ) {
        // With the camera link on, only the network it provides is bound.
        if (linkMode && network != linkNetwork) return
        // Read the config at call time: the host can change in Settings while the service runs.
        val cfg = SyncConfig.load(this)
        if (!isCameraWifiNetwork(network, cfg, lp, caps)) return
        if (boundCameraNetwork == network) return
        val sameSubnet = hasMatchingSubnet(lp, hostSubnetPrefix(cfg.host))
        val validated = caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true
        boundCameraNetwork = network
        log("Bound Wi-Fi network $network (subnet=$sameSubnet validated=$validated)")
        wakeWorker()
    }

    @Suppress("DEPRECATION")
    private fun bindExistingNetworks() {
        for (net in connectivityManager.allNetworks) {
            tryBindCameraNetwork(net)
            if (boundCameraNetwork != null) break
        }
    }

    private fun registerNetworkCallback() {
        unregisterNetworkCallback()
        bindExistingNetworks()
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .build()
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                tryBindCameraNetwork(network)
            }

            override fun onLinkPropertiesChanged(network: Network, linkProperties: LinkProperties) {
                tryBindCameraNetwork(network, lp = linkProperties)
            }

            override fun onCapabilitiesChanged(network: Network, networkCapabilities: NetworkCapabilities) {
                tryBindCameraNetwork(network, caps = networkCapabilities)
            }

            override fun onLost(network: Network) {
                if (boundCameraNetwork == network && linkNetwork != network) {
                    boundCameraNetwork = null
                    log("Wi-Fi network lost")
                }
            }
        }
        networkCallback = cb
        try {
            connectivityManager.registerNetworkCallback(request, cb)
        } catch (t: Throwable) {
            log("NetworkCallback error: ${t.message}")
        }
    }

    private fun unregisterNetworkCallback() {
        networkCallback?.let { cb ->
            try {
                connectivityManager.unregisterNetworkCallback(cb)
            } catch (_: Throwable) {
            }
        }
        networkCallback = null
    }

    private fun acquireWifiLock() {
        if (wifiLock?.isHeld == true) return
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            WifiManager.WIFI_MODE_FULL_LOW_LATENCY
        } else {
            @Suppress("DEPRECATION")
            WifiManager.WIFI_MODE_FULL_HIGH_PERF
        }
        wifiLock = wifiManager.createWifiLock(mode, "bionz:wifisync").apply {
            setReferenceCounted(false)
            acquire()
        }
    }

    private fun releaseWifiLock() {
        try {
            if (wifiLock?.isHeld == true) wifiLock?.release()
        } catch (_: Throwable) {
        }
    }

    private fun acquireTransferWakeLock() {
        if (wakeLock?.isHeld == true) return
        wakeLock = powerManager.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "bionz:transfer").apply {
            setReferenceCounted(false)
            acquire(10 * 60 * 1000L)
        }
    }

    private fun releaseTransferWakeLock() {
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Throwable) {
        }
    }

    private fun drainVerifiedStaging() {
        for ((camId, folder, vf, mtime) in incoming.staged()) {
            postProcessExecutor.execute {
                // Still owned by a post-process or grade task: leave it.
                if (!stagedInUse.add(vf.path)) return@execute
                var keep = false
                try {
                    // Acked already, or saved nowhere before its ack (saveAckRecord):
                    // saved now unless a row holds these very bytes (the name
                    // alone may be another folder's photo). One not acked yet is
                    // then acked by the pass as a photo the phone keeps.
                    val crcHex = CameraHttpClient.computeFileCrc32Hex(vf)
                    if (!store.hasSameFile(camId, vf.name, vf.length(), crcHex)) {
                        val t0 = System.nanoTime()
                        val shownName = store.publishName(
                            camId,
                            ManifestEntry(0, vf.name, vf.extension, vf.length(), 0L, crcHex, folder)
                        )
                        val savedPath = SaveFolder.saverFor(this, ::log)?.save(vf, shownName)?.location
                            ?: CameraHttpClient.publishToMediaStore(this, vf, shownName)
                        val pubMs = (System.nanoTime() - t0) / 1_000_000L
                        val record = SyncedFileRecord(
                            cameraId = camId,
                            dcfName = vf.name,
                            seqId = 0,
                            sizeBytes = vf.length(),
                            crc32Hex = crcHex,
                            localPath = savedPath,
                            syncedAtMs = System.currentTimeMillis(),
                            folder = folder,
                            shownName = shownName,
                            mtime = mtime
                        )
                        store.recordSynced(record)
                        postTransferHook.onFileVerified(record, vf)
                        updateState {
                            syncedCount = store.totalCount()
                            recentFiles = store.recentFiles()
                            hookName = postTransferHook.name
                        }
                        liveFileLanded(cameraFileKey(folder, vf.name), record.sizeBytes)
                        log("Recovered ${vf.name} (pub=${pubMs}ms) -> $savedPath")
                    }
                } catch (t: Throwable) {
                    // Acked already: kept for the next start rather than lost
                    // (once recorded, that start just deletes it).
                    keep = true
                    log("Recovery failed (${vf.name}): ${t.message}")
                } finally {
                    if (keep) keepStaged(vf) else releaseStaged(vf)
                }
            }
        }
    }

    private fun runSyncLoop(gen: Int) {
        val liveGen = resetLiveSync()
        drainVerifiedStaging()
        var backoffMs = 1000L
        while (isCurrentRun(gen)) {
            // The camera link has no network yet: wait for its callback
            // (onLinkNetwork wakes the worker) instead of trying the camera,
            // with no retry line in the log.
            if (linkMode && linkNetwork == null) {
                updateState {
                    connectionState = "Searching"
                    activeFile = ""
                    progress = 0.0
                    speedMbps = 0.0
                }
                sleepWithSignal(LINK_WAIT_MS)
                continue
            }
            val cfg = SyncConfig.load(this)
            val client = CameraHttpClient(cfg.host, cfg.port, requireBoundNetwork = true) { boundCameraNetwork }
            try {
                val status = client.fetchStatus()
                noteCameraSession(status)
                captureCameraLog(client, status)
                backoffMs = 1000L
                val chLabel = if (status.apChanspec > 0) {
                    "Ch ${status.apChanspec} (${status.apWidth} MHz)"
                } else {
                    "5 GHz"
                }
                updateState {
                    connectionState = "Connected"
                    ssid = cfg.ssid
                    cameraId = status.cameraId
                    cameraFacts = status.factsMap()
                    powerState = status.powerStateLabel()
                    chanspec = chLabel
                    queueLen = status.waitingCount
                    lastError = ""
                }
                lastRetryLogged = ""
                if (isCurrentRun(gen)) updateNotification("Connected (${cfg.ssid}) • ${stateSnapshotSynced()} synced")

                var watermark = store.getWatermark(status.cameraId)
                val start = manifestStart(watermark, status)
                if (start != watermark) {
                    log("Camera queue reset (local watermark=$watermark > ack=${status.ack}, head=${status.queueHead}); syncing from $start")
                    store.resetWatermark(status.cameraId, start)
                    watermark = start
                }
                val entries = client.fetchManifestAll(watermark)
                answerSyncNow(entries, status.cameraId)
                var outcome = LiveSyncPass.Outcome.DONE
                if (entries.isNotEmpty()) {
                    acquireTransferWakeLock()
                    try {
                        outcome = runLivePass(client, status, cfg, entries, liveGen, gen)
                    } finally {
                        releaseTransferWakeLock()
                    }
                    updateState {
                        activeFile = ""
                        progress = 0.0
                        speedMbps = 0.0
                    }
                } else {
                    // Nothing waits on the camera: no tiles, no session bar.
                    liveSession.finish()
                    updateState { live.write(liveGen, LiveSyncView.EMPTY) }
                }
                // The camera started a new session during the pass: read it again
                // now rather than waiting on the long poll.
                if (outcome == LiveSyncPass.Outcome.CAMERA_RESTARTED) continue
                // Stopped: no long poll, the stop is waiting for this worker.
                if (!isCurrentRun(gen)) break

                updateNotification("Idle (${cfg.ssid}) • ${stateSnapshotSynced()} synced")
                // A "Sync now" during the pass: look again rather than wait.
                if (manualSyncs.get() > manualAnswered) continue
                waitingClient = client
                try {
                    client.waitEvent(status.queueHead)
                } catch (e: IOException) {
                    // Cut short by "Sync now": not a connection problem.
                    if (manualSyncs.get() <= manualAnswered) throw e
                } finally {
                    waitingClient = null
                }
            } catch (t: Throwable) {
                releaseTransferWakeLock()
                if (!isCurrentRun(gen)) break
                val msg = t.message ?: t.javaClass.simpleName
                updateState {
                    connectionState = "Waiting ($backoffMs ms)"
                    lastError = msg
                    activeFile = ""
                    progress = 0.0
                    speedMbps = 0.0
                }
                if (cameraLink.status != LinkStatus.SEARCHING) {
                    updateNotification("Waiting for ${cfg.ssid}...")
                }
                // Same reason as last time: no new line every few seconds. The
                // message carries ports and timings that change on every try
                // ("from /192.0.2.34 (port 41234) after 3007ms"), so the
                // reason is compared without its numbers.
                val reason = retryReason(msg)
                if (reason != lastRetryLogged) {
                    lastRetryLogged = reason
                    log("Retry in ${backoffMs}ms: $msg")
                }
                sleepWithSignal(backoffMs)
                backoffMs = minOf(backoffMs * 2L, 10_000L)
            }
        }
    }

    /**
     * Downloads, verifies, saves, acks and records one full file: the photo is
     * in its final place (the chosen folder or the gallery) before the ack, and
     * the record follows the ack. Its preview, if any, was fetched by the live
     * pass beforehand. [onProgress]
     * gets the bytes received, the share of the file and the speed in MB/s.
     *
     * The download goes into a partial file, kept when it pauses for the
     * priority lane ([shouldPause]) or when the link drops, so the next attempt
     * resumes it with a Range request. Returns null when paused.
     */
    private fun transferOneFile(
        client: CameraHttpClient,
        cameraId: String,
        entry: ManifestEntry,
        onProgress: (rx: Long, pct: Double, mbs: Double) -> Unit,
        shouldPause: () -> Boolean,
        watermarkCap: Int
    ): DownloadResult? {
        val partFile = incoming.partOf(cameraId, entry)
        // A folder chosen in Settings (null: the gallery). See SaveFolder.kt.
        val folderSaver = SaveFolder.saverFor(this, ::log)
        // Another folder's photo of the same name gets its folder number.
        val shownName = store.publishName(cameraId, entry)
        val startedNs = System.nanoTime()
        var lastProgressNs = 0L
        var firstRx = -1L
        val kept = if (partFile.isFile) partFile.length() else 0L
        log(
            if (kept > 0L) {
                "Resuming ${entry.name} from $kept of ${entry.sizeBytes} B (seq=${entry.seqId})"
            } else {
                "Downloading ${entry.name} (${entry.sizeBytes} B, seq=${entry.seqId})"
            }
        )

        val progressCb: (Long, Long) -> Unit = { rx, total ->
            val nowNs = System.nanoTime()
            if (firstRx < 0L) firstRx = rx
            if (rx >= total || nowNs - lastProgressNs >= 100_000_000L) {
                lastProgressNs = nowNs
                val elapsedSec = maxOf((nowNs - startedNs) / 1e9, 0.05)
                // This attempt's bytes only: a resumed download starts above 0.
                val mbs = (rx - minOf(firstRx, kept)) / (1024.0 * 1024.0) / elapsedSec
                val pct = if (total > 0L) (rx.toDouble() / total.toDouble()).coerceIn(0.0, 1.0) else 0.0
                onProgress(rx, pct, mbs)
            }
        }

        val dl = client.downloadWithResume(entry, partFile, progressCb, shouldPause) ?: return null
        val dlMs = (System.nanoTime() - startedNs) / 1_000_000L
        val elapsedSec = maxOf(dlMs / 1000.0, 0.01)
        val finalMbs = (dl.sizeBytes - dl.resumedFromBytes) / (1024.0 * 1024.0) / elapsedSec

        // Staged by folder, size and date: a same-name photo never replaces
        // this copy while it is being saved.
        val verifiedFile = incoming.stagedOf(cameraId, entry)
        verifiedFile.parentFile?.mkdirs()
        verifiedFile.delete()
        if (!partFile.renameTo(verifiedFile)) {
            throw IOException("Failed to stage verified file ${entry.name}")
        }

        // Saved in its final place (the chosen folder, the gallery if the folder
        // fails, or the gallery), then acked, then recorded, in both lanes and
        // both ack modes. The rules for each failure are in saveAckRecord.
        var pubMs = 0L
        saveAckRecord(
            staged = verifiedFile,
            save = {
                val pubT0 = System.nanoTime()
                val saved = folderSaver?.save(verifiedFile, shownName)
                    ?: SavedPhoto(CameraHttpClient.publishToMediaStore(this, verifiedFile, shownName), inChosenFolder = false)
                pubMs = (System.nanoTime() - pubT0) / 1_000_000L
                saved
            },
            ack = {
                val nextAck = client.postAck(entry.seqId, dl.sizeBytes, dl.crc32Hex)
                store.updateWatermark(cameraId, minOf(nextAck, watermarkCap))
            },
            record = { saved ->
                recordReceived(cameraId, entry, shownName, dl, saved.location, verifiedFile, finalMbs, dlMs, pubMs)
            },
            discard = { saved -> discardSaved(saved.location, entry.name) }
        )
        return dl
    }

    /**
     * Records a saved photo, shows it, and hands it to the grader (which then
     * frees its staged copy). The photo is already in its final place.
     * Internal for RecordAfterStopTest.
     */
    internal fun recordReceived(
        cameraId: String,
        entry: ManifestEntry,
        shownName: String,
        dl: DownloadResult,
        savedPath: String,
        verifiedFile: File,
        finalMbs: Double,
        dlMs: Long,
        pubMs: Long
    ) {
        val receivedNs = System.nanoTime()
        stagedInUse.add(verifiedFile.path)
        val recordTask = Runnable {
            var handedToGrader = false
            try {
                val record = SyncedFileRecord(
                    cameraId = cameraId,
                    dcfName = entry.name,
                    seqId = entry.seqId,
                    sizeBytes = dl.sizeBytes,
                    crc32Hex = dl.crc32Hex,
                    localPath = savedPath,
                    syncedAtMs = System.currentTimeMillis(),
                    folder = entry.folder,
                    shownName = shownName,
                    mtime = recordedMtime(entry, dl.sizeBytes)
                )
                LookLabImageIO.invalidateCache(shownName)
                store.recordSynced(record)
                // Show and count the photo now; the graded badge follows once
                // its look has been rendered.
                updateState {
                    syncedCount = store.totalCount()
                    recentFiles = store.recentFiles()
                    speedMbps = finalMbs
                }
                liveFileLanded(entry.key, entry.sizeBytes)
                val shownMs = (System.nanoTime() - receivedNs) / 1_000_000L
                try {
                    gradeExecutor.execute {
                        try {
                            if (destroyed) {
                                log("Grade skipped (${entry.name}): service stopped")
                                return@execute
                            }
                            val gradeT0 = System.nanoTime()
                            postTransferHook.onFileVerified(record, verifiedFile)
                            val gradeMs = (System.nanoTime() - gradeT0) / 1_000_000L
                            // Only what grading changes: the graded badge and the hook.
                            updateState {
                                gradedCount += 1
                                hookName = postTransferHook.name
                            }
                            val resumedTag = if (dl.resumedFromBytes > 0L) " (resumed from ${dl.resumedFromBytes})" else ""
                            log("Synced ${entry.name} [${String.format(Locale.US, "%.2f", finalMbs)} MB/s] dl=${dlMs}ms pub=${pubMs}ms shown=${shownMs}ms grade=${gradeMs}ms CRC=${dl.crc32Hex}$resumedTag")
                        } catch (t: Throwable) {
                            log("Grade failed (${entry.name}): ${t.message}")
                        } finally {
                            releaseStaged(verifiedFile)
                        }
                    }
                    handedToGrader = true
                } catch (_: RejectedExecutionException) {
                    log("Grade skipped (${entry.name}): service stopped")
                }
            } catch (t: Throwable) {
                log("Post-process failed (${entry.name}): ${t.message}")
            } finally {
                if (!handedToGrader) releaseStaged(verifiedFile)
            }
        }
        try {
            postProcessExecutor.execute(recordTask)
        } catch (_: RejectedExecutionException) {
            // The service was destroyed while this file finished (Stop does not
            // abort a download): recorded here, on the worker. Left to the next
            // start, its staged copy would be saved to the gallery a second time.
            recordTask.run()
        }
    }

    /** Removes a copy saved before the camera refused its ack (a bad copy). */
    private fun discardSaved(location: String, name: String) {
        try {
            if (location.startsWith("content://")) {
                DocumentsContract.deleteDocument(contentResolver, Uri.parse(location))
            } else {
                CameraHttpClient.deleteFromMediaStore(this, location)
            }
        } catch (t: Throwable) {
            log("Could not remove the refused copy of $name: ${t.message}")
        }
    }

    /** Answers the latest "Sync now" with the number of files the camera will send. */
    private fun answerSyncNow(entries: List<ManifestEntry>, cameraId: String) {
        val asked = manualSyncs.get()
        if (asked <= manualAnswered) return
        manualAnswered = asked
        val coming = entries.count { !store.isSynced(cameraId, it) }
        updateState {
            syncNowAnswered = asked
            syncNowComing = coming
        }
    }

    // ---- Live camera gallery glue (the rules live in LiveSync.kt) ----

    /** A new sync run: fresh state, and the view generation this run may write. */
    private fun resetLiveSync(): Int {
        liveSession.reset()
        previewPolicy.forgetAnswer()
        cameraSessions = CameraSessionTracker()
        priorityRequests.clear()
        unreadableFiles.clear()
        landed.clear()
        seenMaxSeq = 0
        livePreviews.clear()
        var gen = 0
        updateState { gen = live.open() }
        return gen
    }

    /**
     * Notes the camera session behind [st]. Seq restarts at 1 every camera session
     * (camera_id stays the same), so nothing seq-based is kept across sessions; the
     * session's counts are kept unless the camera changed. Returns true when this
     * status starts another session.
     */
    private fun noteCameraSession(st: CameraStatus): Boolean {
        val change = cameraSessions.note(st)
        if (change == CameraSessionTracker.Change.SAME) return false
        cameraHasLog = true
        previewPolicy.forgetAnswer()
        seenMaxSeq = 0
        if (change == CameraSessionTracker.Change.OTHER_CAMERA) {
            liveSession.reset()
            priorityRequests.clear()
        }
        return true
    }

    private fun runLivePass(
        client: CameraHttpClient,
        status: CameraStatus,
        cfg: SyncConfig,
        entries: List<ManifestEntry>,
        liveGen: Int,
        gen: Int
    ): LiveSyncPass.Outcome {
        previewPolicy.enabled = cfg.arwInstantPreview
        // A preview, or a partial file, only lives while its photo is still
        // listed by the camera.
        livePreviews.retainOnly(entries.map { it.key })
        incoming.retainParts(status.cameraId, entries)
        unreadableFiles.retainOnly(entries.map { it.key })
        val pass = LiveSyncPass(
            io = ServiceLiveIo(client, status, liveGen, gen),
            entries = entries,
            session = liveSession,
            previews = previewPolicy,
            freshAfterSeq = if (seenMaxSeq > 0) seenMaxSeq else Int.MAX_VALUE,
            perFileAcks = status.perFileAcks,
            requests = priorityRequests,
            resumes = resumeBudget,
            unreadable = unreadableFiles
        )
        var outcome = LiveSyncPass.Outcome.STOPPED
        try {
            outcome = pass.run()
            return outcome
        } finally {
            if (outcome != LiveSyncPass.Outcome.CAMERA_RESTARTED) {
                seenMaxSeq = maxOf(seenMaxSeq, pass.maxSeq)
            }
        }
    }

    /**
     * Keeps the camera's own log on the phone: its status at every check, its
     * last lines at most every 10 s. Only called between files (status checks),
     * never during a download.
     */
    private fun captureCameraLog(client: CameraHttpClient, st: CameraStatus) {
        try {
            cameraLog.noteStatus(st.cameraId, st.uptimeMs)
            if (!cameraHasLog || !logSchedule.due(System.nanoTime())) return
            val text = client.fetchLog()
            if (text == null) cameraHasLog = false else cameraLog.addLines(text)
        } catch (_: IOException) {
            // A help, not the sync: the next status check reports the link.
        }
    }

    /** The full file [key] (ManifestEntry.key) is saved and listed: its preview and its camera tile go. */
    private fun liveFileLanded(key: String, sizeBytes: Long) {
        livePreviews.remove(key)
        landed.add(landedKey(key, sizeBytes))
        updateState { live.drop(key) }
    }

    /** [key]: ManifestEntry.key, so another folder's photo of the same name is not taken for it. */
    private fun landedKey(key: String, sizeBytes: Long) = "$key:$sizeBytes"

    /**
     * The pass's link to the camera and the phone, for one sync run. Every write
     * to the shown state checks [liveGen] under the state lock, so nothing from
     * this run shows after Stop.
     */
    private inner class ServiceLiveIo(
        private val client: CameraHttpClient,
        status: CameraStatus,
        private val liveGen: Int,
        private val gen: Int
    ) : LiveSyncIo {
        private val cameraId = status.cameraId
        private var bytesPending = status.bytesPending
        private var ringFree = status.ringFree

        override fun isSynced(entry: ManifestEntry) = store.isSynced(cameraId, entry)

        override fun hasCachedPreview(entry: ManifestEntry) = livePreviews.has(entry.key)

        override fun fetchPreview(entry: ManifestEntry) = client.fetchPreview(entry.seqId)

        override fun onPreview(entry: ManifestEntry, jpeg: ByteArray) {
            if (isCurrentRun(gen)) livePreviews.put(entry.key, jpeg)
        }

        override fun keptBytes(entry: ManifestEntry) =
            incoming.partOf(cameraId, entry).let { if (it.isFile) it.length() else 0L }

        override fun transfer(entry: ManifestEntry, control: TransferControl): TransferEnd {
            // A pass can outlast the wake lock's 10 minutes: renew it per file.
            acquireTransferWakeLock()
            // Over the resume budget: the file comes again from its start.
            if (!control.mayResume) incoming.partOf(cameraId, entry).delete()
            val dl = transferOneFile(
                client, cameraId, entry,
                onProgress = { rx, pct, mbs ->
                    val view = control.progress(rx)
                    updateState {
                        if (live.write(liveGen, view)) {
                            activeFile = entry.name
                            this.progress = pct
                            speedMbps = mbs
                        }
                    }
                },
                shouldPause = control::shouldPause,
                watermarkCap = control.watermarkCap
            )
            // Previews may come next: the activity must not show this file as arriving.
            updateState {
                if (live.isCurrent(liveGen)) {
                    activeFile = ""
                    this.progress = 0.0
                }
            }
            if (dl != null && dl.resumedFromBytes > 0L) logResumeCost(entry)
            return if (dl != null) {
                TransferEnd.Done(dl)
            } else {
                TransferEnd.Paused(incoming.partOf(cameraId, entry).length())
            }
        }

        /** What the resume cost the camera, when it says (xfer_precrc_ms). */
        private fun logResumeCost(entry: ManifestEntry) {
            try {
                val cost = client.fetchStatus().xferPrecrcMs
                if (cost >= 0L) log("Resumed ${entry.name}: camera CRC pre-read $cost ms")
            } catch (_: IOException) {
                // Only a measurement: the next status check reports the link.
            }
        }

        override fun ack(entry: ManifestEntry, sizeBytes: Long, crc32Hex: String, watermarkCap: Int) {
            val nextAck = client.postAck(entry.seqId, sizeBytes, crc32Hex)
            store.updateWatermark(cameraId, minOf(nextAck, watermarkCap))
        }

        override fun pollNew(afterSeq: Int): List<ManifestEntry>? {
            val st = client.fetchStatus()
            captureCameraLog(client, st)
            if (noteCameraSession(st)) return null
            bytesPending = st.bytesPending
            ringFree = st.ringFree
            updateState {
                if (live.isCurrent(liveGen)) {
                    queueLen = st.waitingCount
                    powerState = st.powerStateLabel()
                }
            }
            if (st.queueHead <= afterSeq) return emptyList()
            return client.fetchManifestAll(afterSeq)
        }

        override fun cameraBytesPending() = bytesPending

        override fun cameraRingFree() = ringFree

        override fun hasLanded(entry: ManifestEntry) =
            landed.contains(landedKey(entry.key, entry.sizeBytes))

        override fun keepGoing() = isCurrentRun(gen)

        override fun publish(view: LiveSyncView) {
            updateState { live.write(liveGen, view) }
        }

        override fun log(message: String) = this@WifiSyncForegroundService.log(message)
    }

    private fun releaseStaged(file: File) {
        file.delete()
        incoming.pruneAfter(file)
        stagedInUse.remove(file.path)
    }

    /** A staged photo whose save failed after its ack: the next start saves it again. */
    private fun keepStaged(file: File) {
        stagedInUse.remove(file.path)
        log("Kept ${file.name} in app storage; it will be saved at the next start")
    }

    private fun log(message: String) {
        val ts = SimpleDateFormat("HH:mm:ss", Locale.US).format(Date())
        val line = "[$ts] $message"
        updateState {
            logs.add(0, line)
            if (logs.size > 60) logs.removeAt(logs.lastIndex)
        }
    }

    companion object {
        const val ACTION_START = "com.bionz.looklab.START"
        const val ACTION_STOP = "com.bionz.looklab.STOP"
        const val ACTION_SYNC_NOW = "com.bionz.looklab.SYNC_NOW"
        const val ACTION_JOIN_WIFI = "com.bionz.looklab.JOIN_WIFI"
        const val ACTION_GET_NOW = "com.bionz.looklab.GET_NOW"

        /** The camera log's folder, the only one "Share log" can hand out. */
        fun cameraLogDir(context: Context) = File(context.filesDir, "camera-log")
        const val EXTRA_DCF_NAME = "dcfName"

        /** A retry message without its numbers: one log line per reason, not per try. */
        internal fun retryReason(message: String) = message.replace(Regex("\\d+"), "#")

        /**
         * Longest a stop waits for the file in flight before it lets go of the
         * camera link anyway: room for a raw file over a slow link, while a link
         * that died ends the download sooner (CameraHttpClient's 15 s read timeout).
         */
        private const val STOP_GRACE_MS = 60_000L

        /** Longest wait for the camera link before looking again (it wakes the worker). */
        private const val LINK_WAIT_MS = 30_000L
        private const val CHANNEL_ID = "bionz_wifisync_channel"
        internal const val NOTIFICATION_ID = 4339
        private val CONFIG_KEYS = setOf("host", "port", "ssid", "psk", "autoSuggestWifi")

        private val stateLock = ReentrantLock()
        private val listeners = CopyOnWriteArraySet<(Map<String, Any>) -> Unit>()

        /**
         * The camera network the sync is bound to (the one CameraLink
         * requested, when there is one), null while sync is off. Read by
         * "Test connection" so it probes the camera on the same network.
         */
        @Volatile
        var currentCameraNetwork: Network? = null
            private set

        private class MutableLiveState {
            var serviceRunning: Boolean = false
            var connectionState: String = "Stopped"
            var ssid: String = SyncConfig.DEFAULT_SSID
            var host: String = SyncConfig.DEFAULT_HOST
            var port: Int = SyncConfig.DEFAULT_PORT
            var cameraId: String = ""

            /** CameraStatus.factsMap() of the last /status. */
            var cameraFacts: Map<String, Any> = emptyMap()
            var powerState: String = "OFF"
            var chanspec: String = "-"
            var queueLen: Int = 0
            var activeFile: String = ""
            var progress: Double = 0.0
            var speedMbps: Double = 0.0
            var syncedCount: Int = 0
            var gradedCount: Int = 0
            var lastError: String = ""
            var hookName: String = "NoOpPostTransferHook (Transfer-only v1)"
            var syncNowAsked: Int = 0
            var syncNowAnswered: Int = 0
            var syncNowComing: Int = 0
            var cameraLink: String = LinkStatus.IDLE.wire
            var cameraLinkDetail: String = ""
            var recentFiles: List<SyncedFileRecord> = emptyList()

            /** Camera tiles and session progress of the live gallery. */
            val live = LiveViewSlot()
            val logs: ArrayList<String> = ArrayList()

            fun toMap(): Map<String, Any> = mapOf(
                "serviceRunning" to serviceRunning,
                "connectionState" to connectionState,
                "ssid" to ssid,
                "host" to host,
                "port" to port,
                "cameraId" to cameraId,
                "powerState" to powerState,
                "chanspec" to chanspec,
                "queueLen" to queueLen,
                "activeFile" to activeFile,
                "progress" to progress,
                "speedMbps" to speedMbps,
                "syncedCount" to syncedCount,
                "gradedCount" to gradedCount,
                "lastError" to lastError,
                "hookName" to hookName,
                "syncNowAsked" to syncNowAsked,
                "syncNowAnswered" to syncNowAnswered,
                "syncNowComing" to syncNowComing,
                "cameraLink" to cameraLink,
                "cameraLinkDetail" to cameraLinkDetail,
                "recentFiles" to recentFiles.map { it.toMap() },
                "cameraQueue" to live.view.items.map { it.toMap() },
                "liveSession" to live.view.sessionMap(),
                "logs" to logs.toList()
            ) + cameraFacts
        }

        private val liveState = MutableLiveState()

        private fun stateSnapshotSynced(): Int = stateLock.withLock { liveState.syncedCount }

        private fun updateState(block: MutableLiveState.() -> Unit) {
            val snap = stateLock.withLock {
                liveState.block()
                liveState.toMap()
            }
            for (listener in listeners) {
                listener(snap)
            }
        }

        fun getSnapshot(context: Context): Map<String, Any> {
            return stateLock.withLock {
                if (liveState.recentFiles.isEmpty()) {
                    SyncStore.open(context) { store ->
                        liveState.syncedCount = store.totalCount()
                        liveState.recentFiles = store.recentFiles()
                    }
                }
                val cfg = SyncConfig.load(context)
                if (!liveState.serviceRunning) {
                    liveState.ssid = cfg.ssid
                    liveState.host = cfg.host
                    liveState.port = cfg.port
                }
                liveState.hookName = currentHookLabel(context)
                liveState.toMap()
            }
        }

        fun currentHookLabel(context: Context): String {
            val active = LookPresetStore(context).getAutoApplyPreset()
            return if (active != null) {
                "SpektraFilm Auto: ${active.name}"
            } else {
                "SpektraFilm (Auto-Apply OFF)"
            }
        }

        fun refreshHookLabel(context: Context) {
            val label = currentHookLabel(context)
            updateState {
                hookName = label
            }
        }

        fun clearLogs() {
            updateState { logs.clear() }
        }

        /** Re-reads the synced list after records were forgotten. */
        fun refreshFromStore(context: Context) {
            val (total, recent) = SyncStore.open(context) { it.totalCount() to it.recentFiles() }
            updateState {
                syncedCount = total
                recentFiles = recent
            }
        }

        fun addListener(listener: (Map<String, Any>) -> Unit) {
            listeners.add(listener)
        }

        fun removeListener(listener: (Map<String, Any>) -> Unit) {
            listeners.remove(listener)
        }
    }
}

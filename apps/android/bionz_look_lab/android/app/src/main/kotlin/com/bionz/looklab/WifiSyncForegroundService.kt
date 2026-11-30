package com.bionz.looklab

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiManager
import android.net.wifi.WifiNetworkSuggestion
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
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
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock

class WifiSyncForegroundService : Service() {

    private val running = AtomicBoolean(false)
    private val syncSignal = Object()
    private var workerThread: Thread? = null
    private val postProcessExecutor = Executors.newSingleThreadExecutor { r ->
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

    private lateinit var store: SyncStore
    private lateinit var connectivityManager: ConnectivityManager
    private lateinit var wifiManager: WifiManager
    private lateinit var powerManager: PowerManager
    private var wifiLock: WifiManager.WifiLock? = null
    private var wakeLock: PowerManager.WakeLock? = null

    @Volatile
    private var boundCameraNetwork: Network? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null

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

    // One Range resume a minute at most, one pause per file (worker thread only).
    private var resumeBudget = ResumeBudget()
    private var cameraSessions = CameraSessionTracker()
    private val landed: MutableSet<String> = ConcurrentHashMap.newKeySet()
    private val livePreviews by lazy { LookLabImageIO.livePreviews(this) }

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
                        record.dcfName,
                        preset,
                        sourceFile = verifiedFile
                    )
                    log("Auto-graded ${record.dcfName} [${preset.name}] (${res.elapsedMs} ms) -> ${res.localPath}")
                } catch (t: Throwable) {
                    log("Auto-grade skipped (${record.dcfName}): ${t.message}")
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
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    stopForeground(STOP_FOREGROUND_REMOVE)
                } else {
                    @Suppress("DEPRECATION")
                    stopForeground(true)
                }
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_GET_NOW -> {
                // Only a running sync acts on it; it never starts one.
                if (!running.get()) {
                    stopSelf(startId)
                    return START_NOT_STICKY
                }
                val name = intent.getStringExtra(EXTRA_DCF_NAME)
                if (!name.isNullOrEmpty()) {
                    log("Get it now: $name")
                    priorityRequests.ask(name)
                }
                return START_STICKY
            }
            ACTION_SYNC_NOW -> {
                log("Manual sync trigger")
                wakeWorker()
                if (!running.get()) startSyncLoop()
                return START_STICKY
            }
            else -> {
                startInForeground("Searching for A6400 5 GHz AP...")
                startSyncLoop()
                return START_STICKY
            }
        }
    }

    override fun onDestroy() {
        stopSyncLoop()
        destroyed = true
        postProcessExecutor.shutdown()
        gradeExecutor.shutdown()
        // One 5 s budget on the main thread for both executors, not 5 s each.
        val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5)
        try {
            for (executor in listOf(postProcessExecutor, gradeExecutor)) {
                val left = deadline - System.nanoTime()
                if (left <= 0L || !executor.awaitTermination(left, TimeUnit.NANOSECONDS)) break
            }
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        }
        super.onDestroy()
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

    private fun startSyncLoop() {
        if (!running.compareAndSet(false, true)) {
            wakeWorker()
            return
        }
        val cfg = SyncConfig.load(this)
        registerWifiSuggestion(cfg)
        registerNetworkCallback(cfg)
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

        workerThread = Thread({ runSyncLoop() }, "WiFiSyncWorker").apply { start() }
    }

    private fun stopSyncLoop() {
        if (!running.compareAndSet(true, false)) return
        wakeWorker()
        unregisterNetworkCallback()
        try {
            workerThread?.join(1500)
        } catch (_: InterruptedException) {
        }
        workerThread = null
        releaseTransferWakeLock()
        releaseWifiLock()
        boundCameraNetwork = null
        livePreviews.clear()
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

    private fun registerWifiSuggestion(cfg: SyncConfig) {
        if (!cfg.autoSuggestWifi || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        if (cfg.psk.length !in 8..63) {
            log("Skipped WifiNetworkSuggestion: passphrase must be 8..63 chars")
            return
        }
        try {
            val suggestion = WifiNetworkSuggestion.Builder()
                .setSsid(cfg.ssid)
                .setWpa2Passphrase(cfg.psk)
                .setIsAppInteractionRequired(false)
                .build()
            val status = wifiManager.addNetworkSuggestions(listOf(suggestion))
            log("WifiNetworkSuggestion(${cfg.ssid}) rc=$status")
        } catch (t: Throwable) {
            log("WifiNetworkSuggestion error: ${t.message}")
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
        cfg: SyncConfig,
        lp: LinkProperties? = connectivityManager.getLinkProperties(network),
        caps: NetworkCapabilities? = connectivityManager.getNetworkCapabilities(network)
    ) {
        if (!isCameraWifiNetwork(network, cfg, lp, caps)) return
        if (boundCameraNetwork == network) return
        val sameSubnet = hasMatchingSubnet(lp, hostSubnetPrefix(cfg.host))
        val validated = caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true
        boundCameraNetwork = network
        log("Bound Wi-Fi network $network (subnet=$sameSubnet validated=$validated)")
        wakeWorker()
    }

    private fun registerNetworkCallback(cfg: SyncConfig) {
        unregisterNetworkCallback()
        @Suppress("DEPRECATION")
        for (net in connectivityManager.allNetworks) {
            tryBindCameraNetwork(net, cfg)
            if (boundCameraNetwork != null) break
        }
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .build()
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                tryBindCameraNetwork(network, cfg)
            }

            override fun onLinkPropertiesChanged(network: Network, linkProperties: LinkProperties) {
                tryBindCameraNetwork(network, cfg, lp = linkProperties)
            }

            override fun onCapabilitiesChanged(network: Network, networkCapabilities: NetworkCapabilities) {
                tryBindCameraNetwork(network, cfg, caps = networkCapabilities)
            }

            override fun onLost(network: Network) {
                if (boundCameraNetwork == network) {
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
        val root = File(filesDir, "verified")
        val camDirs = root.listFiles() ?: return
        for (camDir in camDirs) {
            if (!camDir.isDirectory) continue
            val camId = camDir.name
            val staged = camDir.listFiles() ?: continue
            for (vf in staged) {
                if (!vf.isFile) continue
                postProcessExecutor.execute {
                    // Still owned by a post-process or grade task: leave it.
                    if (!stagedInUse.add(vf.path)) return@execute
                    try {
                        if (!store.isSynced(camId, vf.name)) {
                            val t0 = System.nanoTime()
                            val savedPath = CameraHttpClient.publishToMediaStore(this, vf, vf.name)
                            val pubMs = (System.nanoTime() - t0) / 1_000_000L
                            val crcHex = CameraHttpClient.computeFileCrc32Hex(vf)
                            val record = SyncedFileRecord(
                                cameraId = camId,
                                dcfName = vf.name,
                                seqId = 0,
                                sizeBytes = vf.length(),
                                crc32Hex = crcHex,
                                localPath = savedPath,
                                syncedAtMs = System.currentTimeMillis()
                            )
                            store.recordSynced(record)
                            postTransferHook.onFileVerified(record, vf)
                            updateState {
                                syncedCount = store.totalCount()
                                recentFiles = store.recentFiles()
                                hookName = postTransferHook.name
                            }
                            liveFileLanded(vf.name, record.sizeBytes)
                            log("Recovered ${vf.name} (pub=${pubMs}ms) -> $savedPath")
                        }
                    } catch (t: Throwable) {
                        log("Recovery failed (${vf.name}): ${t.message}")
                    } finally {
                        releaseStaged(vf)
                    }
                }
            }
        }
    }

    private fun runSyncLoop() {
        val liveGen = resetLiveSync()
        drainVerifiedStaging()
        var backoffMs = 1000L
        while (running.get()) {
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
                    powerState = status.powerStateLabel()
                    chanspec = chLabel
                    queueLen = status.waitingCount
                    lastError = ""
                }
                updateNotification("Connected (${cfg.ssid}) • ${stateSnapshotSynced()} synced")

                var watermark = store.getWatermark(status.cameraId)
                val start = manifestStart(watermark, status)
                if (start != watermark) {
                    log("Camera queue reset (local watermark=$watermark > ack=${status.ack}, head=${status.queueHead}); syncing from $start")
                    store.resetWatermark(status.cameraId, start)
                    watermark = start
                }
                val entries = client.fetchManifestAll(watermark)
                var outcome = LiveSyncPass.Outcome.DONE
                if (entries.isNotEmpty()) {
                    acquireTransferWakeLock()
                    try {
                        outcome = runLivePass(client, status, cfg, entries, liveGen)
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

                updateNotification("Idle (${cfg.ssid}) • ${stateSnapshotSynced()} synced")
                client.waitEvent(status.queueHead)
            } catch (t: Throwable) {
                releaseTransferWakeLock()
                if (!running.get()) break
                val msg = t.message ?: t.javaClass.simpleName
                updateState {
                    connectionState = "Waiting ($backoffMs ms)"
                    lastError = msg
                    activeFile = ""
                    progress = 0.0
                    speedMbps = 0.0
                }
                updateNotification("Waiting for ${cfg.ssid}...")
                log("Retry in ${backoffMs}ms: $msg")
                sleepWithSignal(backoffMs)
                backoffMs = minOf(backoffMs * 2L, 10_000L)
            }
        }
    }

    /**
     * Downloads, verifies, acks and saves one full file, as the sync always did:
     * the ack follows the verified download and the record follows the ack. Its
     * preview, if any, was fetched by the live pass beforehand. [onProgress]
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
        val partFile = partFileOf(cameraId, entry.name)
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

        val verifiedDir = File(filesDir, "verified/$cameraId")
        verifiedDir.mkdirs()
        val verifiedFile = File(verifiedDir, entry.name)
        verifiedFile.delete()
        if (!partFile.renameTo(verifiedFile)) {
            throw IOException("Failed to stage verified file ${entry.name}")
        }

        val nextAck = try {
            client.postAck(entry.seqId, dl.sizeBytes, dl.crc32Hex)
        } catch (e: CameraHttpException) {
            // The camera refused this copy (409): it is downloaded again, and
            // never recovered from the staging folder as synced.
            if (e.httpCode == 409) verifiedFile.delete()
            throw e
        }
        store.updateWatermark(cameraId, minOf(nextAck, watermarkCap))

        val receivedNs = System.nanoTime()
        stagedInUse.add(verifiedFile.path)
        postProcessExecutor.execute {
            var handedToGrader = false
            try {
                val pubT0 = System.nanoTime()
                val savedPath = CameraHttpClient.publishToMediaStore(this, verifiedFile, entry.name)
                val pubMs = (System.nanoTime() - pubT0) / 1_000_000L
                val record = SyncedFileRecord(
                    cameraId = cameraId,
                    dcfName = entry.name,
                    seqId = entry.seqId,
                    sizeBytes = dl.sizeBytes,
                    crc32Hex = dl.crc32Hex,
                    localPath = savedPath,
                    syncedAtMs = System.currentTimeMillis()
                )
                LookLabImageIO.invalidateCache(entry.name)
                store.recordSynced(record)
                // Show and count the photo now; the graded badge follows once
                // its look has been rendered.
                updateState {
                    syncedCount = store.totalCount()
                    recentFiles = store.recentFiles()
                    speedMbps = finalMbs
                }
                liveFileLanded(entry.name, entry.sizeBytes)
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
        return dl
    }

    // ---- Live camera gallery glue (the rules live in LiveSync.kt) ----

    /** A new sync run: fresh state, and the view generation this run may write. */
    private fun resetLiveSync(): Int {
        liveSession.reset()
        previewPolicy.forgetAnswer()
        cameraSessions = CameraSessionTracker()
        priorityRequests.clear()
        resumeBudget = ResumeBudget()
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
        liveGen: Int
    ): LiveSyncPass.Outcome {
        previewPolicy.enabled = cfg.arwInstantPreview
        // A preview, or a partial file, only lives while its photo is still
        // listed by the camera.
        livePreviews.retainOnly(entries.map { it.name })
        retainPartsOnly(status.cameraId, entries)
        val pass = LiveSyncPass(
            io = ServiceLiveIo(client, status, liveGen),
            entries = entries,
            session = liveSession,
            previews = previewPolicy,
            freshAfterSeq = if (seenMaxSeq > 0) seenMaxSeq else Int.MAX_VALUE,
            perFileAcks = status.perFileAcks,
            requests = priorityRequests,
            resumes = resumeBudget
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

    private fun partFileOf(cameraId: String, name: String) =
        File(filesDir, "parts/$cameraId/$name.part")

    /** Deletes the partial files of photos the camera no longer lists. */
    private fun retainPartsOnly(cameraId: String, entries: List<ManifestEntry>) {
        val keep = entries.mapTo(HashSet()) { partFileOf(cameraId, it.name).name }
        File(filesDir, "parts/$cameraId").listFiles()?.forEach { if (it.name !in keep) it.delete() }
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

    /** The full file is saved and listed: its preview and its camera tile go. */
    private fun liveFileLanded(name: String, sizeBytes: Long) {
        livePreviews.remove(name)
        landed.add(landedKey(name, sizeBytes))
        updateState { live.drop(name) }
    }

    private fun landedKey(name: String, sizeBytes: Long) = "$name:$sizeBytes"

    /**
     * The pass's link to the camera and the phone, for one sync run. Every write
     * to the shown state checks [liveGen] under the state lock, so nothing from
     * this run shows after Stop.
     */
    private inner class ServiceLiveIo(
        private val client: CameraHttpClient,
        status: CameraStatus,
        private val liveGen: Int
    ) : LiveSyncIo {
        private val cameraId = status.cameraId
        private var bytesPending = status.bytesPending
        private var ringFree = status.ringFree

        override fun isSynced(entry: ManifestEntry) = store.isSynced(cameraId, entry.name)

        override fun hasCachedPreview(entry: ManifestEntry) = livePreviews.has(entry.name)

        override fun fetchPreview(entry: ManifestEntry) = client.fetchPreview(entry.seqId)

        override fun onPreview(entry: ManifestEntry, jpeg: ByteArray) {
            if (running.get()) livePreviews.put(entry.name, jpeg)
        }

        override fun keptBytes(entry: ManifestEntry) =
            partFileOf(cameraId, entry.name).let { if (it.isFile) it.length() else 0L }

        override fun transfer(entry: ManifestEntry, control: TransferControl): TransferEnd {
            // A pass can outlast the wake lock's 10 minutes: renew it per file.
            acquireTransferWakeLock()
            // Over the resume budget: the file comes again from its start.
            if (!control.mayResume) partFileOf(cameraId, entry.name).delete()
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
                TransferEnd.Paused(partFileOf(cameraId, entry.name).length())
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
            landed.contains(landedKey(entry.name, entry.sizeBytes))

        override fun keepGoing() = running.get()

        override fun publish(view: LiveSyncView) {
            updateState { live.write(liveGen, view) }
        }

        override fun log(message: String) = this@WifiSyncForegroundService.log(message)
    }

    private fun releaseStaged(file: File) {
        file.delete()
        stagedInUse.remove(file.path)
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
        const val ACTION_GET_NOW = "com.bionz.looklab.GET_NOW"

        /** The camera log's folder, the only one "Share log" can hand out. */
        fun cameraLogDir(context: Context) = File(context.filesDir, "camera-log")
        const val EXTRA_DCF_NAME = "dcfName"
        private const val CHANNEL_ID = "bionz_wifisync_channel"
        private const val NOTIFICATION_ID = 4339

        private val stateLock = ReentrantLock()
        private val listeners = CopyOnWriteArraySet<(Map<String, Any>) -> Unit>()

        private class MutableLiveState {
            var serviceRunning: Boolean = false
            var connectionState: String = "Stopped"
            var ssid: String = SyncConfig.DEFAULT_SSID
            var host: String = SyncConfig.DEFAULT_HOST
            var port: Int = SyncConfig.DEFAULT_PORT
            var cameraId: String = ""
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
                "recentFiles" to recentFiles.map { it.toMap() },
                "cameraQueue" to live.view.items.map { it.toMap() },
                "liveSession" to live.view.sessionMap(),
                "logs" to logs.toList()
            )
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
                    val store = SyncStore(context)
                    liveState.syncedCount = store.totalCount()
                    liveState.recentFiles = store.recentFiles()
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
            val store = SyncStore(context)
            val total = store.totalCount()
            val recent = store.recentFiles()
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

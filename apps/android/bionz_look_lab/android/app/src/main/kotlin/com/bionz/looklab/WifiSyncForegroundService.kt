package com.bionz.looklab

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.SharedPreferences
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.Uri
import android.net.wifi.WifiInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.provider.DocumentsContract
import java.io.File
import java.io.IOException
import java.net.Inet4Address
import java.net.SocketTimeoutException
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArraySet
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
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

    // Live camera gallery (see LiveSync.kt). Worker thread only, except [landed],
    // which the post-processing thread fills when a full file is saved and listed.
    private val liveSession = LiveSyncSession()
    private val previewPolicy = PreviewPolicy()

    // "Get it now" on a camera tile (main thread), read by the live pass.
    private val priorityRequests = PriorityRequests()

    // One Range resume every 5 min at most, across runs (worker thread only).
    private val resumeBudget = ResumeBudget()

    /** Files the camera refuses (/file 503, 404, 410), set aside so the others come. Worker thread only. */
    private val unreadableFiles = UnreadableFiles()
    private var cameraSessions = CameraSessionTracker()
    private val landed: MutableSet<String> = ConcurrentHashMap.newKeySet()
    private val livePreviews by lazy { LookLabImageIO.livePreviews(this) }

    // Partial and verified files on their way in (keyed by folder, size and date).
    private val incoming by lazy { IncomingFiles(filesDir) }

    // The camera's card through its catalog (CardSync.kt): the ledger of the
    // card's files, their previews, and the measured download speed.
    private lateinit var ledger: CardLedger
    private val cardPreviews by lazy { LookLabImageIO.cardPreviews(this) }
    private val throughput by lazy { SyncConfig.throughput(this) }

    /**
     * The app changed the card's rows (files asked for, Cancel, Pause): the
     * live pass ends between steps (QueuePolicy.shouldYield) and the next
     * turn reads the rows again. Cleared each time the rows are read, so it
     * ends at most one pass per change.
     */
    private val queueRowsStale = AtomicBoolean(false)

    /** Bumped by everything that moved (a byte, a preview, an ack, a catalog page): the loop guard reads it. */
    private val workDone = AtomicLong(0L)

    /** Turns that started again at once without moving anything (IdleTurns). Worker thread only. */
    private val idleTurns = IdleTurns()

    /** When something last moved, as shown to the app (at most once a second). Worker thread only. */
    private var movedShownMs = 0L

    /** The camera's queue as last read, kept between turns (camera with a catalog). Worker thread only. */
    private val queueListing = QueueListing()

    /** Files asked for in the app: the catalog pass reads the ledger again. */
    private val askedForCatalog = AtomicBoolean(false)

    /** The app changed something of the card (files asked for, Pause, a mode): look again now. */
    private val cardWake = AtomicBoolean(false)

    /** Pause: the backlog waits, new photos and files asked for still come (kept in the settings). */
    @Volatile
    private var pausedNow = false

    /** The camera's catalog was read in this camera session ("Sync now" reads it again). */
    @Volatile
    private var catalogRead = false

    /** When the camera's catalog was last read whole (System.currentTimeMillis); it is read again after [CATALOG_REREAD_MS]. Worker only. */
    private var catalogReadAtMs = 0L

    /** When the queue of a camera without a catalog is looked at for photos deleted on the camera. Worker only. */
    private var presence = QueuePresenceSchedule()

    /** "Sync now" or a pull on the gallery: look at the whole camera again. */
    private val lookAgainAsked = AtomicBoolean(false)

    /** The camera says "catalog":1 but its card routes are off (see [catalogBlock]) or missing. Worker only. */
    private var catalogBroken = false

    /** The last failure came from a camera that answered (shown until a step goes through). Worker only. */
    private var lastFailureReached = false

    /** Card files that could not be downloaded in this run, newest last (the app says so). Worker only. */
    private val failedNames = LinkedHashSet<String>()

    /** The catalog read in progress, kept across busy answers and new photos. Worker thread only. */
    private var cardScan: CatalogScan? = null

    /** A first empty card read waits for a second before it empties the gallery. Worker thread only. */
    private val emptyReads = EmptyReadGuard()

    /**
     * The camera refused its card (403 on a card route): until this
     * System.nanoTime() the card waits and the queue works alone; 0 when
     * no refusal is pending. Worker thread only.
     */
    private var cardRefusedUntil = 0L

    /**
     * A catalog page answered in this camera session, since its last
     * refusal: only then are queue files acked without a download (the card
     * serves them later). Until then the queue works alone. Worker only.
     */
    private var cardProven = false

    /** Counts of the catalog pass, kept across its passes in one run. Worker thread only. */
    private val cardSession = LiveSyncSession()

    /** Card files the camera refuses (/cfile 503, 404, 410), set aside. Worker thread only. */
    private val cardUnreadable = UnreadableFiles()

    /** Highest seq seen in this camera session (0: none yet); newer previews come first. */
    private var seenMaxSeq = 0

    // The camera Wi-Fi requested by the app (WifiNetworkSpecifier), held
    // while sync runs. When set, the sync binds to it and nothing else.
    private val mainHandler = Handler(Looper.getMainLooper())
    private lateinit var cameraLink: CameraLink

    // The phone's Wi-Fi switched on or off: the link waits for it, then asks
    // again by itself (main thread, like the link).
    private val wifiStateReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.getIntExtra(WifiManager.EXTRA_WIFI_STATE, WifiManager.WIFI_STATE_UNKNOWN)) {
                WifiManager.WIFI_STATE_ENABLED -> cameraLink.onWifiChanged(true)
                WifiManager.WIFI_STATE_DISABLING,
                WifiManager.WIFI_STATE_DISABLED -> cameraLink.onWifiChanged(false)
            }
        }
    }

    @Volatile
    private var linkNetwork: Network? = null

    // The camera link is the active mode: the sync binds only to the network
    // it provides, never to another Wi-Fi (the home network would get every
    // request). Off when the user joins the camera Wi-Fi by hand.
    @Volatile
    private var linkMode = false

    // Last retry reason written to the log, so a long wait is one line.
    // Written by the worker and the main thread.
    @Volatile
    private var lastRetryLogged = ""
    // The last "Wi-Fi link" line: when, and on which channels (worker thread only).
    private var lastLinkLogNs = 0L
    private var lastLinkKey = ""

    // "Sync now": each request gets an id; the worker answers the latest one
    // (how many files are coming) once it has read the camera's manifest.
    private val manualSyncs = java.util.concurrent.atomic.AtomicInteger(0)

    @Volatile
    private var manualAnswered = 0

    // The client of a long poll in progress, cut short by "Sync now".
    @Volatile
    private var waitingClient: CameraHttpClient? = null

    // Goes to the foreground; SyncPauseServiceTest replaces it to play Android's refusal.
    internal var goForeground: (Int, Notification, Int) -> Unit = { id, notification, types ->
        startForeground(id, notification, types)
    }

    // How long the camera may be missing before the sync stops (CameraAbsence).
    // Internal for SyncPauseServiceTest.
    internal var cameraGiveUpMs = CameraAbsence.GIVE_UP_MS

    // The camera's own log, kept on the phone (CameraLog.kt). Worker thread only.
    private val cameraLog by lazy { CameraLogBook(cameraLogDir(this)) }
    private val logSchedule = CameraLogSchedule()
    private var cameraHasLog = true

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
        ledger = CardLedger(this)
        SyncConfig.migrateCardState(this)
        pausedNow = SyncConfig.isPaused(this)
        connectivityManager = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        wifiManager = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
        livePreviews.clear() // left by a process that was killed mid-sync
        cameraLink = CameraLink(
            requester = SpecifierLinkRequester(connectivityManager, mainHandler),
            clock = HandlerLinkClock(mainHandler),
            approvals = PrefsLinkApprovals(this),
            visibleAccessPoints = ::visibleAccessPoints,
            wifiOn = { wifiManager.isWifiEnabled },
            sdkInt = Build.VERSION.SDK_INT,
            log = ::log,
            listener = object : LinkListener {
                override fun onNetwork(network: Network?) = onLinkNetwork(network)
                override fun onStatus(status: LinkStatus, detail: String) = onLinkStatus(status, detail)
            }
        )
        // Sent by the system and protected: other apps cannot send it. Android's
        // guide asks for RECEIVER_EXPORTED for system broadcasts.
        val wifiState = IntentFilter(WifiManager.WIFI_STATE_CHANGED_ACTION)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(wifiStateReceiver, wifiState, Context.RECEIVER_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            registerReceiver(wifiStateReceiver, wifiState)
        }
        ensureNotificationChannel()
        PhoneCopies.watch(this)
        updateState {
            syncedCount = store.totalCount()
            recentFiles = store.recentFiles()
            hookName = postTransferHook.name
            paused = pausedNow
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
            ACTION_CARD_CHANGED -> {
                // Files asked for, Cancel, Pause or Resume in the app: the
                // rows are read again (each pass once), nothing more.
                pausedNow = SyncConfig.isPaused(this)
                queueRowsStale.set(true)
                askedForCatalog.set(true)
                updateState {
                    paused = pausedNow
                    cardVersion = CardLedger.version()
                }
                // The bar follows at once: files asked for, or none after Cancel.
                noteRequested(stateLock.withLock { liveState.cameraId })
                if (running.get()) {
                    cardWake.set(true)
                    // An idle long poll would hold the change for up to 20 s.
                    waitingClient?.abortWait()
                    wakeWorker()
                    return START_STICKY
                }
                // Files asked for with the sync off: it starts (a tap in the app).
                if (intent.getBooleanExtra(EXTRA_START, false)) {
                    startInForeground("Searching for A6400 5 GHz AP...")
                    startSyncLoop(userAsked = true)
                    return START_STICKY
                }
                if (!stopping) stopSelf(startId)
                return START_NOT_STICKY
            }
            ACTION_SYNC_NOW -> {
                log("Manual sync trigger")
                // The card is read again too: photos deleted or added meanwhile
                // (without a catalog, every file of its queue is looked at).
                catalogRead = false
                lookAgainAsked.set(true)
                val asked = manualSyncs.incrementAndGet()
                updateState { syncNowAsked = asked }
                // An idle long poll would hold the answer for up to 20 s.
                waitingClient?.abortWait()
                wakeWorker()
                if (!running.get()) {
                    // Sent with startForegroundService(): a sync it starts must be
                    // in the foreground at once, or Android stops the app.
                    if (!startInForeground("Searching for A6400 5 GHz AP...")) return START_NOT_STICKY
                    startSyncLoop(userAsked = true)
                }
                return START_STICKY
            }
            ACTION_JOIN_WIFI -> {
                // "Connect to the camera's Wi-Fi": a tap in the app, so
                // Android may show its window. Starts the sync if needed.
                if (!startInForeground("Looking for your camera…")) return START_NOT_STICKY
                if (running.get()) {
                    startLink(SyncConfig.load(this), userAsked = true)
                } else {
                    startSyncLoop(userAsked = true, forceLink = true)
                }
                return START_STICKY
            }
            else -> {
                // A null intent is a restart by the system (START_STICKY):
                // after Android's daily limit, it refuses the foreground.
                if (!startInForeground("Searching for A6400 5 GHz AP...")) return START_NOT_STICKY
                // Nobody is there to answer Android's window.
                startSyncLoop(userAsked = intent?.action == ACTION_START)
                return START_STICKY
            }
        }
    }

    override fun onDestroy() {
        destroyed = true
        try {
            unregisterReceiver(wifiStateReceiver)
        } catch (_: IllegalArgumentException) {
            // Never registered.
        }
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

    /**
     * Android 15 and later: the dataSync type has used its time, 6 hours in
     * 24 while the app is in the background (reset when the app is opened).
     * The service must stop within seconds, or Android stops the app
     * (ForegroundServiceDidNotStopInTimeException); and until the app is
     * opened, Android refuses it the foreground again.
     */
    override fun onTimeout(startId: Int, fgsType: Int) {
        log("Android's time limit for the sync reached (type $fgsType)")
        pauseForAndroid(SyncPause.ANDROID_LIMIT)
    }

    /**
     * Puts the service in the foreground. False when Android refuses (its
     * daily limit for the service type is used up, or a start from the
     * background): the sync has then stopped and the user is told.
     */
    private fun startInForeground(contentText: String): Boolean {
        try {
            goForeground(NOTIFICATION_ID, buildNotification(contentText), FOREGROUND_TYPES)
            return true
        } catch (e: IllegalStateException) {
            // ForegroundServiceStartNotAllowedException (Android 12 and later).
            log("Android refused the foreground: ${e.message}")
            pauseForAndroid(SyncPause.ofRefusal(e.message))
            return false
        }
    }

    /**
     * Android took the foreground away (onTimeout) or refused it: the sync
     * stops now, within the few seconds Android allows. The camera link and
     * the locks go at once, not after the file in flight: a file cut here
     * keeps its partial file and resumes at the next start.
     */
    private fun pauseForAndroid(pause: SyncPause) {
        notePause(pause)
        stopSyncLoop(graceMs = 0L)
        stopService()
        // Once Android has taken the foreground away, the line may outlive it.
        getSystemService(NotificationManager::class.java).cancel(NOTIFICATION_ID)
    }

    /** The worker found no camera for [cameraGiveUpMs]: the sync stops the usual way. Main thread. */
    private fun pauseForNoCamera(gen: Int) {
        // Stopped or started again meanwhile.
        if (gen != runGen || !running.get()) return
        notePause(SyncPause.NO_CAMERA)
        stopSyncLoop()
    }

    /** Keeps [pause] for the app, even in a later process, and says it in a notification. */
    private fun notePause(pause: SyncPause) {
        log("Sync paused: ${pause.wire}")
        SyncPauseStore.save(this, pause)
        updateState { syncPaused = pause.wire }
        val appLanguage = getSharedPreferences(MainActivity.UI_PREFS_NAME, Context.MODE_PRIVATE)
            .getString(MainActivity.KEY_APP_LANGUAGE, null)
        val text = pause.notice(SyncPause.french(appLanguage, Locale.getDefault().language))
        getSystemService(NotificationManager::class.java).notify(PAUSE_NOTIFICATION_ID, buildPauseNotice(text))
    }

    /** A new run: the last pause is no longer news. */
    private fun clearPause() {
        SyncPauseStore.clear(this)
        getSystemService(NotificationManager::class.java).cancel(PAUSE_NOTIFICATION_ID)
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

    /** Said once the sync has stopped by itself: a tap opens the app, a swipe clears it. */
    private fun buildPauseNotice(text: String): Notification {
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return Notification.Builder(this, CHANNEL_ID)
            .setContentTitle("BIONZ Look Lab • WiFiSync")
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentIntent(open)
            .setAutoCancel(true)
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
        clearPause()
        val cfg = SyncConfig.load(this)
        appliedCfg = cfg
        SyncConfig.preferences(this).registerOnSharedPreferenceChangeListener(prefsListener)
        removeWifiSuggestions()
        val staMode = cfg.connectionMode == SyncConfig.MODE_STA
        linkMode = !staMode && (cfg.autoSuggestWifi || forceLink)
        registerNetworkCallback()
        if (linkMode) startLink(cfg, userAsked)
        acquireWifiLock()

        updateState {
            serviceRunning = true
            syncPaused = ""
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
     * running after [graceMs] is cut, and its partial file kept.
     */
    private fun stopSyncLoop(graceMs: Long = STOP_GRACE_MS) {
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
            cardSync = CardSyncView.EMPTY
        }
        log("Foreground sync stopped")
        if (!destroyed) updateNotification("Stopping…")
        runAfterWorker(workerThread, graceMs, post = { mainHandler.post(it) }) { finishStop(gen) }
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
        // The camera's queue is no longer known: no file of it shows as sendable.
        noteQueued(null)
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
        if (!running.get()) return
        when (status) {
            LinkStatus.SEARCHING -> updateNotification("Looking for your camera…")
            LinkStatus.WIFI_OFF -> updateNotification("Phone Wi-Fi is off")
            else -> {}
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
        // Searching for ever would spend Android's daily time for the service.
        val absence = CameraAbsence(SystemClock::elapsedRealtime, cameraGiveUpMs)
        idleTurns.reset()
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
                if (absence.missing()) {
                    giveUp(gen)
                    return
                }
                sleepWithSignal(LINK_WAIT_MS)
                continue
            }
            val cfg = SyncConfig.load(this)
            val requireBound = if (cfg.connectionMode == SyncConfig.MODE_STA) false else cameraNetworkRequired
            val client = CameraHttpClient(cfg.host, cfg.port, requireBoundNetwork = requireBound) { boundCameraNetwork }
            val workAtStart = workDone.get()
            try {
                val status = client.fetchStatus()
                absence.seen()
                noteCameraSession(status)
                captureCameraLog(client, status)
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
                    // A link failure is over now; a failure of a step the
                    // camera answered stays shown until a step goes through.
                    if (!lastFailureReached) lastError = ""
                }
                if (!lastFailureReached) lastRetryLogged = ""
                if (isCurrentRun(gen)) updateNotification("Connected (${cfg.ssid}) • ${stateSnapshotSynced()} synced")

                // Every camera: previews, full files only when asked. With a
                // catalog whose card has answered in this session, through
                // the card; without one (or until its card answers, or while
                // it refuses it for a while), through the queue alone: nothing
                // leaves the queue that the card may not serve.
                val catalogCamera = status.catalog && !catalogBroken
                val catalogMode = catalogCamera && !cardRefusedNow()
                val liveCard = catalogMode && cardProven
                updateState { catalog = if (catalogCamera) 1 else 0 }

                var watermark = store.getWatermark(status.cameraId)
                val start = manifestStart(watermark, status)
                if (start != watermark) {
                    log("Camera queue reset (local watermark=$watermark > ack=${status.ack}, head=${status.queueHead}); syncing from $start")
                    store.resetWatermark(status.cameraId, start)
                    watermark = start
                }
                // "Sync now" reads the whole queue again.
                if (manualSyncs.get() > manualAnswered) queueListing.forget()
                // The list read lately is kept while nothing new came
                // (QueueListing); a queue without folders: its entries are
                // the watched folder's, so a photo the phone keeps is found
                // by folder, name and size (the camera lists no CRC-32 after
                // a restart).
                val entries = queueListing.entries(status.cameraId, watermark, status.queueHead) { since ->
                    withQueueFolder(client.fetchManifestAll(since), queueFolderOf(status.dcimDir, status.allFolders))
                }
                // The rows are read now: a change made before this point is in them.
                queueRowsStale.set(false)
                val rows = QueueRows(status.cameraId)
                if (catalogCamera) {
                    noteQueued(null)
                } else {
                    noteQueued(status.cameraId to entries)
                    // Once the camera's first look over its card is done, a
                    // file asked for that its queue does not list cannot come.
                    if (!status.discovering) dropUnservable(status.cameraId, entries)
                }
                noteRequested(status.cameraId)
                val policy = queuePolicy(rows, queueOnly = !liveCard)
                answerSyncNow(entries, status.cameraId, policy)
                var outcome = LiveSyncPass.Outcome.DONE
                if (entries.isNotEmpty()) {
                    logCameraLink()
                    acquireTransferWakeLock()
                    try {
                        outcome = runLivePass(client, status, entries, liveGen, gen, rows, policy, liveCard, catalogCamera)
                    } finally {
                        releaseTransferWakeLock()
                    }
                    updateState {
                        activeFile = ""
                        progress = 0.0
                        speedMbps = 0.0
                        requested.inflight(0L)
                    }
                } else {
                    // Nothing waits on the camera: no tiles, no session bar.
                    liveSession.finish()
                    updateState {
                        if (live.write(liveGen, LiveSyncView.EMPTY) && !catalogCamera) cardSync = CardSyncView.EMPTY
                    }
                }
                // The camera started a new session during the pass: read it again
                // now rather than waiting on the long poll.
                if (outcome == LiveSyncPass.Outcome.CAMERA_RESTARTED) {
                    againAfter(workAtStart, gen)
                    continue
                }
                // Stopped: no long poll, the stop is waiting for this worker.
                if (!isCurrentRun(gen)) break
                // The card is read again now and then: photos deleted on the camera leave the gallery.
                if (catalogMode && catalogRead && System.currentTimeMillis() - catalogReadAtMs >= CATALOG_REREAD_MS) {
                    catalogRead = false
                }
                if (catalogMode && !catalogRead && !readCatalog(client, status.cameraId, gen)) {
                    if (!isCurrentRun(gen)) break
                    // New photos came in during the read: the queue first, then
                    // the read goes on from its cursor.
                    if (!catalogBroken) {
                        againAfter(workAtStart, gen)
                        continue
                    }
                }
                if (catalogMode && !catalogBroken) {
                    // The card through its catalog: files asked for, then the
                    // backlog once the queue's new photos are in.
                    val drained = outcome != LiveSyncPass.Outcome.YIELDED
                    val again = when (runCatalogPass(client, status, cfg, drained, gen)) {
                        CatalogPass.Outcome.STOPPED -> break
                        CatalogPass.Outcome.CAMERA_RESTARTED, CatalogPass.Outcome.NEW_ARRIVALS -> true
                        CatalogPass.Outcome.DONE -> !drained
                    }
                    if (again) {
                        againAfter(workAtStart, gen)
                        continue
                    }
                    if (!isCurrentRun(gen)) break
                } else if (outcome == LiveSyncPass.Outcome.YIELDED) {
                    // The rows changed: the next turn reads them again.
                    againAfter(workAtStart, gen)
                    continue
                }
                // Without a catalog: are the queue's photos still on the card?
                if (!catalogCamera) {
                    if (lookAgainAsked.getAndSet(false)) presence.askAll()
                    if (presence.due(System.currentTimeMillis()) && !checkQueuePresence(client, status, rows, entries, gen)) {
                        if (!isCurrentRun(gen)) break
                        againAfter(workAtStart, gen)
                        continue
                    }
                }

                updateNotification("Idle (${cfg.ssid}) • ${stateSnapshotSynced()} synced")
                // A "Sync now" during the pass: look again rather than wait.
                // The iteration went through: a later failure waits from 1 s
                // again, and its error is no longer the last one.
                backoffMs = 1000L
                if (lastFailureReached) {
                    lastFailureReached = false
                    lastRetryLogged = ""
                    updateState { lastError = "" }
                }
                if (manualSyncs.get() > manualAnswered) {
                    againAfter(workAtStart, gen)
                    continue
                }
                // Files asked for, Pause or Resume during the pass: the same.
                if (cardWake.getAndSet(false)) {
                    againAfter(workAtStart, gen)
                    continue
                }
                idleTurns.reset()
                // The long poll holds the camera's one worker: it is only ever
                // open here, after the card's work, and a tap in the app cuts
                // it before anything else is asked of the camera.
                waitingClient = client
                try {
                    client.waitEvent(status.queueHead)
                } catch (e: IOException) {
                    // Cut short by "Sync now" or a change in the app: not a connection problem.
                    if (manualSyncs.get() <= manualAnswered && !cardWake.getAndSet(false)) throw e
                    // The camera drops the closed long poll before it takes the next request.
                    sleepWithSignal(LONG_POLL_CUT_PAUSE_MS)
                } finally {
                    waitingClient = null
                }
            } catch (t: Throwable) {
                releaseTransferWakeLock()
                if (!isCurrentRun(gen)) break
                // The camera refused its card (403): the card waits a while,
                // the queue goes on alone from the next turn. A refusal while
                // the card already waits is an error like any other.
                if (CameraHttpClient.isCardRefused(t) && !cardRefusedNow()) {
                    cardRefused()
                    againAfter(workAtStart, gen)
                    continue
                }
                val msg = t.message ?: t.javaClass.simpleName
                // A camera that answered late or busy may still be on that
                // request: leave it its time, never pile up retries.
                val waitMs = retryWaitMs(t, backoffMs)
                // The camera answered (a refusal, a busy listing, an answer the
                // phone could not use): it is still connected, not "waiting
                // for its Wi-Fi".
                val reached = cameraAnswered(t)
                lastFailureReached = reached
                if (!reached && cfg.connectionMode == SyncConfig.MODE_STA) {
                    val discovered = LanDiscovery.discover(this, boundCameraNetwork, 1200)
                        .firstOrNull { it.ip.isNotEmpty() }
                    if (discovered != null && discovered.ip != cfg.host) {
                        SyncConfig.save(this, cfg.copy(host = discovered.ip, port = discovered.port))
                        log("Discovered camera on LAN at ${discovered.ip}:${discovered.port}")
                        backoffMs = 1000L
                        continue
                    }
                }
                updateState {
                    connectionState = if (reached) "Connected" else "Waiting ($waitMs ms)"
                    lastError = msg
                    activeFile = ""
                    progress = 0.0
                    speedMbps = 0.0
                    requested.inflight(0L)
                }
                // The link's own line ("Looking for…", "Wi-Fi is off") stays.
                if (!reached && cameraLink.status !in setOf(LinkStatus.SEARCHING, LinkStatus.WIFI_OFF)) {
                    updateNotification("Waiting for ${cfg.ssid}...")
                }
                // Same reason as last time: no new line every few seconds. The
                // message carries ports and timings that change on every try
                // ("from /192.0.2.34 (port 41234) after 3007ms"), so the
                // reason is compared without its numbers.
                val reason = retryReason(msg)
                if (reason != lastRetryLogged) {
                    lastRetryLogged = reason
                    log("Retry in ${waitMs}ms: $msg")
                }
                if (absence.missing()) {
                    giveUp(gen)
                    return
                }
                val leaveCameraUntil = System.nanoTime() + (waitMs - backoffMs).coerceAtLeast(0L) * 1_000_000L
                sleepWithSignal(waitMs)
                // Woken early (a tap in the app): the camera's own time still holds.
                while (isCurrentRun(gen)) {
                    val left = (leaveCameraUntil - System.nanoTime()) / 1_000_000L
                    if (left <= 0L) break
                    sleepWithSignal(left)
                }
                backoffMs = minOf(backoffMs * 2L, 10_000L)
            }
        }
    }

    /** No camera for [cameraGiveUpMs]: this worker leaves, and the main thread stops the sync. */
    private fun giveUp(gen: Int) {
        log("No camera for ${cameraGiveUpMs / 60_000L} min: sync stops")
        mainHandler.post { pauseForNoCamera(gen) }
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
        throughput.note(dl.sizeBytes - dl.resumedFromBytes, System.nanoTime() - startedNs)
        updateState { measuredRate = throughput.bytesPerSec }
        val dlMs = (System.nanoTime() - startedNs) / 1_000_000L
        val link = cameraLinkFacts()?.let { " " + WifiLinkReport.short(it) } ?: ""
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
                recordReceived(cameraId, entry, shownName, dl, saved.location, verifiedFile, finalMbs, dlMs, pubMs, link)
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
        pubMs: Long,
        link: String = ""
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
                            log("Synced ${entry.name} [${String.format(Locale.US, "%.2f", finalMbs)} MB/s] dl=${dlMs}ms pub=${pubMs}ms shown=${shownMs}ms grade=${gradeMs}ms CRC=${dl.crc32Hex}$resumedTag$link")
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

    /** Answers the latest "Sync now" with the number of full files that will come (previews are not counted). */
    private fun answerSyncNow(entries: List<ManifestEntry>, cameraId: String, policy: QueuePolicy) {
        val asked = manualSyncs.get()
        if (asked <= manualAnswered) return
        manualAnswered = asked
        val coming = entries.count { !store.isSynced(cameraId, it) && policy.wantsFull(it) }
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
        cardSession.reset()
        cardUnreadable.clear()
        catalogRead = false
        catalogBroken = false
        cardScan = null
        cardRefusedUntil = 0L
        cardProven = false
        queueRowsStale.set(false)
        queueListing.forget()
        movedShownMs = 0L
        failedNames.clear()
        lastFailureReached = false
        queuedOnCamera = null
        presence = QueuePresenceSchedule()
        catalogReadAtMs = 0L
        var gen = 0
        updateState {
            gen = live.open()
            cardSync = CardSyncView.EMPTY
            requested.reset()
            cardReading = false
            cardFound = 0
            catalog = -1
            cardFailed = emptyList()
            movedAtMs = 0L
            cardGone = 0
        }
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
        // Another session may have another card or another mod: read it again.
        catalogRead = false
        catalogBroken = false
        cardScan = null
        cardRefusedUntil = 0L
        cardProven = false
        queueListing.forget()
        showReading()
        if (change == CameraSessionTracker.Change.OTHER_CAMERA) {
            liveSession.reset()
            priorityRequests.clear()
            cardSession.reset()
            cardUnreadable.clear()
        }
        return true
    }

    private fun runLivePass(
        client: CameraHttpClient,
        status: CameraStatus,
        entries: List<ManifestEntry>,
        liveGen: Int,
        gen: Int,
        rows: QueueRows,
        policy: QueuePolicy,
        /** The card routes answer (/cpreview, /cfile): any file's preview by name. */
        cardRoutes: Boolean,
        /** The camera has a catalog (its card routes may still be refused for now). */
        catalogCamera: Boolean
    ): LiveSyncPass.Outcome {
        // Every file gets its preview: any file by /cpreview, the RAWs' by
        // /preview/<seq> when the card routes are off or missing (a camera
        // without a catalog has no preview of a JPEG to send).
        previewPolicy.enabled = true
        previewPolicy.anyFile = cardRoutes
        // A partial file only lives while its photo is still listed by the
        // camera (its queue, or its card as the ledger knows it).
        incoming.retainParts(status.cameraId, entries + rows.partsToKeep())
        unreadableFiles.retainOnly(entries.map { it.key })
        val pass = LiveSyncPass(
            io = ServiceLiveIo(client, status, liveGen, gen, rows, cardRoutes, catalogCamera),
            entries = entries,
            session = liveSession,
            previews = previewPolicy,
            freshAfterSeq = if (seenMaxSeq > 0) seenMaxSeq else Int.MAX_VALUE,
            perFileAcks = status.perFileAcks,
            requests = priorityRequests,
            resumes = resumeBudget,
            unreadable = unreadableFiles,
            policy = policy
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
     * How the live pass treats the queue, with or without a catalog
     * ([rows] is the card as the ledger knows it): previews, and a full file
     * only when asked for, through the queue alone when the card routes are
     * off or missing ([queueOnly]).
     */
    private fun queuePolicy(rows: QueueRows, queueOnly: Boolean): QueuePolicy =
        CatalogQueuePolicy(
            rowOf = rows::rowOf,
            photoHasPreview = rows::photoHasPreview,
            paused = { pausedNow },
            rowsChanged = queueRowsStale::get,
            queueOnly = queueOnly
        )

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
        private val gen: Int,
        /** The card's rows, as the ledger knows them (the queue's new shots added). */
        private val rows: QueueRows,
        /** The card routes answer; false: previews by /preview/<seq> only. */
        private val cardRoutes: Boolean,
        /** The camera has a catalog; false: the previews' counts are the card's (no catalog pass). */
        private val catalogCamera: Boolean
    ) : LiveSyncIo {
        private val cameraId = status.cameraId
        private var bytesPending = status.bytesPending
        private var ringFree = status.ringFree

        // A copy deleted from the phone is "on the camera" again: it may be asked for again.
        override fun isSynced(entry: ManifestEntry) = store.isSynced(cameraId, entry, includeGone = false)

        override fun hasCachedPreview(entry: ManifestEntry): Boolean {
            val r = rows.rowOf(entry)
            return cardPreviews.has(cameraId, r.folder, r.name)
        }

        override fun fetchPreview(entry: ManifestEntry) =
            if (cardRoutes && entry.folder.isNotEmpty()) {
                client.fetchCardPreview(entry.folder, entry.name)
            } else {
                client.fetchPreview(entry.seqId)
            }

        override fun onPreview(entry: ManifestEntry, jpeg: ByteArray) {
            if (!isCurrentRun(gen)) return
            noteWork()
            val r = rows.rowOf(entry)
            putCardPreview(cameraId, r, jpeg)
            rows.update(r.copy(preview = CardRow.PREVIEW_FETCHED))
        }

        override fun skip(entry: ManifestEntry, watermarkCap: Int) {
            // Its size only: the camera reads no file to check a CRC.
            val nextAck = client.postAck(entry.seqId, entry.sizeBytes, "")
            store.updateWatermark(cameraId, minOf(nextAck, watermarkCap))
            queueListing.acked(entry.seqId)
            noteWork()
            // Paced: hundreds of these at a camera's first contact must not
            // keep its one worker busy back to back.
            sleepWithSignal(SKIP_PACE_MS)
            val row = rows.rowOf(entry)
            ledger.setAcked(cameraId, row)
            rows.update(row.copy(acked = true))
            updateState { cardVersion = CardLedger.version() }
        }

        /** The full file is on the phone: noted in the card's ledger, and in the bar when it was asked for. */
        private fun noteOnPhone(entry: ManifestEntry) {
            val row = rows.rowOf(entry)
            ledger.setDownloaded(cameraId, row)
            ledger.setAcked(cameraId, row)
            rows.update(row.copy(downloaded = true, acked = true, requestedMs = 0L))
            updateState { cardVersion = CardLedger.version() }
            noteRequested(cameraId, landed = row.takeIf { it.requestedMs > 0L })
        }

        override fun keptBytes(entry: ManifestEntry) =
            incoming.partOf(cameraId, entry).let { if (it.isFile) it.length() else 0L }

        override fun transfer(entry: ManifestEntry, control: TransferControl): TransferEnd {
            // A pass can outlast the wake lock's 10 minutes: renew it per file.
            acquireTransferWakeLock()
            // Over the resume budget: the file comes again from its start.
            if (!control.mayResume) incoming.partOf(cameraId, entry).delete()
            // A file asked for (the only ones the queue sends in full): the bar moves too.
            val asked = rows.rowOf(entry).requestedMs > 0L
            val dl = transferOneFile(
                client, cameraId, entry,
                onProgress = { rx, pct, mbs ->
                    noteWork()
                    val view = control.progress(rx)
                    updateState {
                        if (live.write(liveGen, view)) {
                            activeFile = entry.name
                            this.progress = pct
                            speedMbps = mbs
                            if (asked) requested.inflight(rx)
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
                    requested.inflight(0L)
                }
            }
            if (dl != null && dl.resumedFromBytes > 0L) logResumeCost(entry)
            if (dl != null) {
                // Acked: no longer in the camera's queue.
                queueListing.acked(entry.seqId)
                noteUnqueued(entry)
                noteOnPhone(entry)
            }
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
            queueListing.acked(entry.seqId)
            noteUnqueued(entry)
            noteWork()
            noteOnPhone(entry)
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
            val fresh = client.fetchManifestAll(afterSeq)
            return withQueueFolder(fresh, queueFolderOf(st.dcimDir, st.allFolders))
        }

        override fun cameraBytesPending() = bytesPending

        override fun cameraRingFree() = ringFree

        override fun hasLanded(entry: ManifestEntry) =
            landed.contains(landedKey(entry.key, entry.sizeBytes))

        override fun keepGoing() = isCurrentRun(gen)

        override fun publish(view: LiveSyncView) {
            updateState {
                // Without a catalog, the previews of the queue are the
                // card's: the same line as a catalog's ("Loading previews").
                if (live.write(liveGen, view) && !catalogCamera) {
                    cardSync = queuePreviewsView(view)
                }
            }
        }

        override fun log(message: String) = this@WifiSyncForegroundService.log(message)
    }

    /** A Wi-Fi network's own WifiInfo (Android 12 and later), or null. */
    private fun wifiInfoOf(network: Network): WifiInfo? {
        val caps = connectivityManager.getNetworkCapabilities(network) ?: return null
        if (!caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) return null
        return caps.transportInfo as? WifiInfo
    }

    /**
     * Android's view of the link to the camera (WifiLinkReport), or null
     * without a bound camera network. From the network's own WifiInfo
     * (Android 12 and later, where the home Wi-Fi may stay connected beside
     * it); before Android 12 the phone has one Wi-Fi link, the camera's.
     */
    @Suppress("DEPRECATION")
    private fun cameraLinkFacts(): WifiLinkFacts? {
        val net = boundCameraNetwork ?: return null
        return try {
            val info = wifiInfoOf(net)
                ?: (if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) wifiManager.connectionInfo else null)
                ?: return null
            WifiLinkFacts(
                frequencyMhz = info.frequency,
                rxMbps = info.rxLinkSpeedMbps,
                txMbps = info.txLinkSpeedMbps,
                rssiDbm = info.rssi,
                standard = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) info.wifiStandard else 0,
                otherWifiMhz = connectivityManager.allNetworks.filter { it != net }.mapNotNull { wifiInfoOf(it)?.frequency }
            )
        } catch (_: Throwable) {
            null // Only a measurement: never in the way of the sync.
        }
    }

    /** One "Wi-Fi link" line per minute at most, and whenever the channels change. */
    private fun logCameraLink() {
        val facts = cameraLinkFacts() ?: return
        val key = "${facts.frequencyMhz} ${facts.otherWifiMhz}"
        val now = System.nanoTime()
        if (key == lastLinkKey && lastLinkLogNs != 0L && now - lastLinkLogNs < 60_000_000_000L) return
        lastLinkKey = key
        lastLinkLogNs = now
        log(WifiLinkReport.describe(facts))
    }

    // ---- The card through its catalog (the rules live in CardSync.kt) ----

    /** [cameraId]'s rule for a file the phone already keeps (SyncStore), by folder, name and size. */
    private fun onPhoneOf(cameraId: String): (CardEntry) -> Boolean = { e ->
        // A copy deleted from the phone since is not on it: the card offers it again.
        store.isSynced(cameraId, ManifestEntry(0, e.name, e.ext, e.sizeBytes, 0L, "", e.folder), includeGone = false)
    }

    /**
     * Reads the whole card's catalog into the ledger, once per camera
     * session, after the queue's new photos. Pages are paced (the camera's
     * worker serves nothing while it lists one), and a later read gives way
     * when new photos arrive; it goes on from its cursor, as it does after a
     * "busy" answer (thrown: the loop waits, then retries). Files the full
     * read no longer lists are marked off the card; the first full read is
     * the baseline of "new photos only", read to its end. A catalog that is
     * not there (HTTP 404, 405, 501) leaves the camera on its queue alone
     * (as one without a catalog) until its next session. Returns true once
     * the read is whole.
     */
    private fun readCatalog(client: CameraHttpClient, cameraId: String, gen: Int): Boolean {
        val now = System.currentTimeMillis()
        ledger.noteContact(cameraId, now)
        val baselineDone = ledger.baselineDone(cameraId)
        val onPhone = onPhoneOf(cameraId)
        val scan = cardScan?.takeIf { it.cameraId == cameraId } ?: CatalogScan(cameraId).also { cardScan = it }
        showReading()
        val head = client.fetchStatus().queueHead
        val whole = try {
            readCatalogPages(
                fetch = { after -> client.fetchCatalogPage(after) },
                scan = scan,
                onPage = { page ->
                    noteWork()
                    // The card answers: a refusal of earlier is over.
                    cardProven = true
                    cardRefusedUntil = 0L
                    ledger.merge(cameraId, page, now, onPhone)
                    updateState { cardVersion = CardLedger.version() }
                },
                onListed = ::showReading,
                between = {
                    sleepWithSignal(CATALOG_PAGE_PAUSE_MS)
                    isCurrentRun(gen) && !(baselineDone && client.fetchStatus().queueHead > head)
                },
                log = ::log
            )
        } catch (e: CameraHttpException) {
            when (e.httpCode) {
                in NO_CATALOG -> {
                    catalogBroken = true
                    cardScan = null
                    showReading()
                    log("Camera catalog unavailable (HTTP ${e.httpCode}): previews through its queue, full files when asked")
                    return false
                }
                // A cursor the camera does not take: the next read starts over.
                400 -> {
                    cardScan = null
                    showReading()
                }
            }
            throw e
        }
        if (!whole) return false
        // A read that met a page it could not trust marks nothing gone, nor
        // does a first empty read of a card the ledger has files on.
        val onCard = if (scan.listed.isEmpty()) ledger.rows(cameraId).count { it.onCard } else 0
        val trusted = emptyReads.mayMarkGone(cameraId, scan.listed.size, onCard)
        val gone = ledger.finishScan(cameraId, scan.listed, markGone = trusted && !scan.suspicious)
        catalogRead = true
        catalogReadAtMs = System.currentTimeMillis()
        noteCardChecked(gone)
        cardScan = null
        showReading()
        updateState { cardVersion = CardLedger.version() }
        log(
            if (trusted) "Card read: ${scan.listed.size} files"
            else "Card read: 0 files, $onCard kept until a second read confirms the card is empty"
        )
        return true
    }

    /**
     * The camera refused its card (403): for [CARD_RETRY_MS] the card waits
     * and the queue works alone (previews by seq, files asked for by seq);
     * then the card's catalog is read again, and only once a page answers
     * does the card take its files back. Nothing is shown: it is the
     * camera's passing state.
     */
    private fun cardRefused() {
        if (cardRefusedUntil == 0L) {
            log("Camera refused its card (HTTP 403): asked again in ${CARD_RETRY_MS / 1000} s; new photos still come")
        }
        cardRefusedUntil = System.nanoTime() + CARD_RETRY_MS * 1_000_000L
        cardProven = false
        // The read is the test of the card: it goes on from its cursor, or starts over.
        catalogRead = false
        showReading()
    }

    private fun cardRefusedNow() = cardRefusedUntil != 0L && System.nanoTime() - cardRefusedUntil < 0L

    /**
     * Tells the app whether the card's catalog is being read, and the photos
     * found so far ("Reading the card: 140 photos found"): from its first
     * page until the read is whole, through the pauses for new photos and a
     * busy camera; not while the camera refuses its card.
     */
    private fun showReading() {
        val scan = cardScan?.takeIf { !cardRefusedNow() }
        val found = scan?.photos?.size ?: 0
        updateState {
            cardReading = scan != null
            cardFound = found
        }
    }

    /**
     * The loop starts its next turn at once. A turn that moved nothing (no
     * byte, preview, ack or catalog page) first waits [IdleTurns], so a
     * pass that keeps giving way can never ask the camera again and again.
     */
    private fun againAfter(workAtStart: Long, gen: Int) {
        val waitMs = idleTurns.again(moved = workDone.get() != workAtStart)
        if (idleTurns.shouldLog()) log("The sync started again ${idleTurns.count} times with nothing to do: waiting between turns")
        if (waitMs > 0L && isCurrentRun(gen)) sleepWithSignal(waitMs)
    }

    /**
     * Something moved (a byte, a preview, an ack, a catalog page): the loop
     * guard sees the turn did work, and the app says "syncing" only while
     * this happens (movedAtMs).
     */
    private fun noteWork() {
        workDone.incrementAndGet()
        val now = System.currentTimeMillis()
        if (now - movedShownMs >= MOVED_SHOWN_EVERY_MS) {
            movedShownMs = now
            updateState { movedAtMs = now }
        }
    }

    /**
     * The bar's count of full files asked for on [cameraId]'s card, read
     * from the ledger: the same whichever way they come (the queue's /file,
     * the card's /cfile), so Pause and Cancel show for both. [landed]: a
     * file asked for has just come.
     */
    private fun noteRequested(cameraId: String, landed: CardRow? = null) {
        if (cameraId.isEmpty()) return
        val (files, bytes) = ledger.requestedTotals(cameraId)
        updateState { requested.update(cameraId, files, bytes, landed?.sizeBytes) }
    }

    /**
     * Which files the queue of [cameraId] lists, for the app: with a camera
     * without a catalog, only those can be downloaded. null: a camera with a
     * catalog (or none). The app reads the card again when it changes.
     */
    private fun noteQueued(listed: Pair<String, List<ManifestEntry>>?) {
        val next = listed?.let { (id, entries) ->
            QueueKeys(id, entries.mapTo(HashSet()) { CardLedger.rowKey(it.folder, it.name, it.sizeBytes) })
        }
        if (next == queuedOnCamera) return
        queuedOnCamera = next
        CardLedger.touch()
        updateState { cardVersion = CardLedger.version() }
    }

    /** [entry] was acked: it left the queue of a camera without a catalog. */
    private fun noteUnqueued(entry: ManifestEntry) {
        val q = queuedOnCamera ?: return
        val key = CardLedger.rowKey(entry.folder, entry.name, entry.sizeBytes)
        if (key in q.rowKeys) queuedOnCamera = q.copy(rowKeys = q.rowKeys - key)
    }

    /**
     * A camera without a catalog: files asked for that its queue does not
     * list (asked from a card list kept from an earlier WiFiSync, or with
     * the camera off) can never come. They are no longer asked for, so
     * nothing shows "downloading" for ever; the app says why.
     */
    private fun dropUnservable(cameraId: String, entries: List<ManifestEntry>) {
        val dropped = unservableRequests(ledger.requestedRows(cameraId), entries)
        if (dropped.isEmpty()) return
        for (r in dropped) ledger.dropRequest(cameraId, r)
        log("No card catalog on this WiFiSync: ${dropped.size} files asked for are not in its queue, no longer asked for (${dropped.take(5).joinToString { it.key }})")
        updateState { cardVersion = CardLedger.version() }
    }

    /**
     * A camera without a catalog: looks at its queued photos not on the
     * phone (one byte of each, QueuePresence.kt), and those the camera can
     * no longer open leave the gallery's "on the camera"; one that opens
     * again comes back. Gives way to a tap in the app and to new photos.
     * Returns false when it stopped before the end (the next turn goes on).
     */
    private fun checkQueuePresence(
        client: CameraHttpClient,
        status: CameraStatus,
        rows: QueueRows,
        entries: List<ManifestEntry>,
        gen: Int
    ): Boolean {
        val cameraId = status.cameraId
        val all = presence.allAsked
        val picked = presence.pick(entries.filter { !rows.rowOf(it).downloaded })
        var nextStatusNs = System.nanoTime() + STATUS_EVERY_NS
        val result = lookAtQueue(
            picked,
            // Not "syncing" for the app: nothing it shows moves.
            probe = { e -> client.probeFile(e.seqId) },
            pace = { sleepWithSignal(SKIP_PACE_MS) },
            confirmPause = { sleepWithSignal(CONFIRM_PAUSE_MS) },
            keepGoing = {
                if (!isCurrentRun(gen) || cardWake.get() || manualSyncs.get() > manualAnswered) {
                    false
                } else if (System.nanoTime() - nextStatusNs < 0L) {
                    true
                } else {
                    // A new photo goes first: the look goes on at the next turn.
                    nextStatusNs = System.nanoTime() + STATUS_EVERY_NS
                    client.fetchStatus().queueHead <= status.queueHead
                }
            }
        )
        val gonePhotos = HashSet<String>()
        for (e in result.gone) {
            val row = rows.rowOf(e)
            if (!row.onCard) continue
            ledger.setOnCard(cameraId, row, false)
            rows.update(row.copy(onCard = false, requestedMs = 0L, urgent = false))
            gonePhotos.add(row.photoKey)
        }
        for (e in result.present) {
            val row = rows.rowOf(e)
            if (row.onCard || !row.servable) continue
            ledger.setOnCard(cameraId, row, true)
            rows.update(row.copy(onCard = true))
        }
        presence.done(System.currentTimeMillis(), result.complete)
        if (gonePhotos.isNotEmpty()) {
            log("No longer on the camera: ${gonePhotos.size} photos (${gonePhotos.take(5).joinToString()})")
            noteRequested(cameraId)
        }
        if (result.complete && all) {
            noteCardChecked(gonePhotos.size)
        } else if (gonePhotos.isNotEmpty() || result.present.isNotEmpty()) {
            updateState { cardVersion = CardLedger.version() }
        }
        return result.complete
    }

    /** The camera was looked at again whole ([gone] photos left it): the app's pull to refresh ends. */
    private fun noteCardChecked(gone: Int) {
        val now = System.currentTimeMillis()
        updateState {
            cardCheckedAtMs = now
            cardGone = gone
            cardVersion = CardLedger.version()
        }
    }

    /** Keeps a card file's preview (capped cache) and notes it in the ledger. */
    private fun putCardPreview(cameraId: String, row: CardRow, jpeg: ByteArray) {
        cardPreviews.put(cameraId, row.folder, row.name, jpeg)
        ledger.setPreview(cameraId, row, CardRow.PREVIEW_FETCHED)
        updateState { cardVersion = CardLedger.version() }
    }

    private fun runCatalogPass(
        client: CameraHttpClient,
        status: CameraStatus,
        cfg: SyncConfig,
        queueDrained: Boolean,
        gen: Int
    ): CatalogPass.Outcome {
        askedForCatalog.set(false)
        val planner = CatalogPlanner({ pausedNow }) {
            cardUnreadable.isWaiting(it.key, System.nanoTime())
        }
        val pass = CatalogPass(
            io = ServiceCatalogIo(client, status, gen),
            planner = planner,
            queueDrained = queueDrained,
            paused = { pausedNow },
            resumes = resumeBudget,
            unreadable = cardUnreadable,
            session = cardSession
        )
        acquireTransferWakeLock()
        try {
            return pass.run()
        } finally {
            releaseTransferWakeLock()
        }
    }

    /**
     * The card's rows for one live pass (camera with a catalog): read once,
     * kept up to date as the pass changes them, and a queue entry the ledger
     * does not know yet (a new shot) added to it. Worker thread only.
     */
    private inner class QueueRows(private val cameraId: String) {
        private val byKey = HashMap<String, CardRow>()
        private val withPreview = HashSet<String>()
        private val onPhone = onPhoneOf(cameraId)

        init {
            for (r in ledger.rows(cameraId)) note(r)
        }

        private fun note(r: CardRow) {
            byKey[r.rowKey] = r
            if (r.preview == CardRow.PREVIEW_FETCHED && cardPreviews.has(cameraId, r.folder, r.name)) {
                withPreview.add(r.photoKey)
            }
        }

        fun rowOf(e: ManifestEntry): CardRow {
            byKey[CardLedger.rowKey(e.folder, e.name, e.sizeBytes)]?.let { return it }
            if (!CatalogFormat.isDcfFolder(e.folder)) {
                // No folder: the card's row of that name and size, else a row
                // kept for this pass only (never stored, never asked for).
                val row = ledger.find(cameraId, "", e.name, e.sizeBytes)
                    ?: CardRow(e.folder, e.name, e.sizeBytes, ext = e.ext)
                byKey[CardLedger.rowKey(e.folder, e.name, e.sizeBytes)] = row
                return row
            }
            val row = ledger.noteQueued(cameraId, e, System.currentTimeMillis(), onPhone)
                ?: return CardRow(e.folder, e.name, e.sizeBytes, ext = e.ext).also {
                    byKey[CardLedger.rowKey(e.folder, e.name, e.sizeBytes)] = it
                }
            note(row)
            updateState { cardVersion = CardLedger.version() }
            return row
        }

        fun photoHasPreview(r: CardRow) = r.photoKey in withPreview

        fun update(r: CardRow) = note(r)

        /** Partial files of the card's files still to come (a catalog download's). */
        fun partsToKeep() = byKey.values.filter { it.onCard && !it.downloaded }.map { it.asManifestEntry() }
    }

    /** The catalog pass's link to the camera and the phone, for one sync run. */
    private inner class ServiceCatalogIo(
        private val client: CameraHttpClient,
        status: CameraStatus,
        private val gen: Int
    ) : CatalogIo {
        private val cameraId = status.cameraId
        private val head = status.queueHead

        override fun loadRows() = ledger.rows(cameraId)

        override fun fetchPreview(row: CardRow) = client.fetchCardPreview(row.folder, row.name)

        override fun onPreview(row: CardRow, jpeg: ByteArray) {
            noteWork()
            if (isCurrentRun(gen)) putCardPreview(cameraId, row, jpeg)
        }

        override fun noPreview(row: CardRow) {
            noteWork()
            ledger.setPreview(cameraId, row, CardRow.PREVIEW_UNAVAILABLE)
        }

        override fun fileFailed(row: CardRow, reason: String) {
            noteWork()
            ledger.dropRequest(cameraId, row)
            noteRequested(cameraId)
            failedNames.remove(row.name)
            failedNames.add(row.name)
            while (failedNames.size > MAX_FAILED_SHOWN) failedNames.remove(failedNames.first())
            this@WifiSyncForegroundService.log("${row.key} cannot be downloaded ($reason): no longer asked for")
            updateState {
                cardFailed = failedNames.toList()
                cardVersion = CardLedger.version()
            }
        }

        override fun keptBytes(row: CardRow) =
            incoming.partOf(cameraId, row.asManifestEntry()).let { if (it.isFile) it.length() else 0L }

        override fun transfer(row: CardRow, control: TransferControl): TransferEnd {
            acquireTransferWakeLock()
            val entry = row.asManifestEntry()
            if (!control.mayResume) incoming.partOf(cameraId, entry).delete()
            val dl = transferCardFile(client, cameraId, entry) { rx, pct, mbs ->
                noteWork()
                control.progress(rx)
                updateState {
                    if (isCurrentRun(gen)) {
                        activeFile = entry.name
                        progress = pct
                        speedMbps = mbs
                        requested.inflight(rx)
                    }
                }
            }
            updateState {
                activeFile = ""
                progress = 0.0
                requested.inflight(0L)
            }
            ledger.setDownloaded(cameraId, row)
            updateState { cardVersion = CardLedger.version() }
            noteRequested(cameraId, landed = row)
            return TransferEnd.Done(dl)
        }

        override fun newArrivals(): Boolean? {
            val st = client.fetchStatus()
            captureCameraLog(client, st)
            if (noteCameraSession(st)) return null
            updateState {
                queueLen = st.waitingCount
                powerState = st.powerStateLabel()
            }
            return st.queueHead > head
        }

        override fun requestsChanged() = askedForCatalog.getAndSet(false)

        override fun keepGoing() = isCurrentRun(gen)

        override fun publish(view: CardSyncView) {
            updateState {
                if (isCurrentRun(gen)) cardSync = view
                cardVersion = CardLedger.version()
            }
        }

        override fun log(message: String) = this@WifiSyncForegroundService.log(message)
    }

    /**
     * Downloads a card file by name (/cfile), verifies it, saves it in its
     * final place and records it, as the queue's downloads do but with no
     * ack: the file is not in the camera's queue (if it comes there later,
     * the live pass acks it as a photo the phone keeps).
     */
    private fun transferCardFile(
        client: CameraHttpClient,
        cameraId: String,
        entry: ManifestEntry,
        onProgress: (rx: Long, pct: Double, mbs: Double) -> Unit
    ): DownloadResult {
        val partFile = incoming.partOf(cameraId, entry)
        val folderSaver = SaveFolder.saverFor(this, ::log)
        val shownName = store.publishName(cameraId, entry)
        val startedNs = System.nanoTime()
        var lastProgressNs = 0L
        val kept = if (partFile.isFile) partFile.length() else 0L
        log(if (kept > 0L) "Resuming ${entry.key} from $kept of ${entry.sizeBytes} B" else "Downloading ${entry.key} (${entry.sizeBytes} B)")
        val dl = client.downloadCardFile(entry, partFile, { rx, total ->
            val nowNs = System.nanoTime()
            if (rx >= total || nowNs - lastProgressNs >= 100_000_000L) {
                lastProgressNs = nowNs
                val elapsedSec = maxOf((nowNs - startedNs) / 1e9, 0.05)
                val mbs = (rx - kept) / (1024.0 * 1024.0) / elapsedSec
                onProgress(rx, if (total > 0L) (rx.toDouble() / total).coerceIn(0.0, 1.0) else 0.0, mbs)
            }
        }) ?: throw IOException("Download of ${entry.key} stopped")
        val nanos = System.nanoTime() - startedNs
        throughput.note(dl.sizeBytes - dl.resumedFromBytes, nanos)
        updateState { measuredRate = throughput.bytesPerSec }
        val dlMs = nanos / 1_000_000L
        val finalMbs = (dl.sizeBytes - dl.resumedFromBytes) / (1024.0 * 1024.0) / maxOf(dlMs / 1000.0, 0.01)
        val verifiedFile = incoming.stagedOf(cameraId, entry)
        verifiedFile.parentFile?.mkdirs()
        verifiedFile.delete()
        if (!partFile.renameTo(verifiedFile)) throw IOException("Failed to stage verified file ${entry.name}")
        var pubMs = 0L
        saveAckRecord(
            staged = verifiedFile,
            save = {
                val t0 = System.nanoTime()
                val saved = folderSaver?.save(verifiedFile, shownName)
                    ?: SavedPhoto(CameraHttpClient.publishToMediaStore(this, verifiedFile, shownName), inChosenFolder = false)
                pubMs = (System.nanoTime() - t0) / 1_000_000L
                saved
            },
            // Not in the camera's queue: nothing to acknowledge.
            ack = {},
            record = { saved ->
                recordReceived(cameraId, entry, shownName, dl, saved.location, verifiedFile, finalMbs, dlMs, pubMs)
            },
            discard = { saved -> discardSaved(saved.location, entry.name) }
        )
        return dl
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

    private fun log(message: String) = logLine(message)

    companion object {
        const val ACTION_START = "com.bionz.looklab.START"
        const val ACTION_STOP = "com.bionz.looklab.STOP"
        const val ACTION_SYNC_NOW = "com.bionz.looklab.SYNC_NOW"
        const val ACTION_GET_NOW = "com.bionz.looklab.GET_NOW"
        const val EXTRA_DCF_NAME = "dcfName"
        const val ACTION_JOIN_WIFI = "com.bionz.looklab.JOIN_WIFI"

        /** The app changed the card's work: files asked for, Cancel, Pause or Resume. */
        const val ACTION_CARD_CHANGED = "com.bionz.looklab.CARD_CHANGED"

        /** With ACTION_CARD_CHANGED: start the sync when it is off (sent with startForegroundService). */
        const val EXTRA_START = "start"

        /** The files a camera without a catalog lists in its queue now (see noteQueued). */
        internal data class QueueKeys(val cameraId: String, val rowKeys: Set<String>)

        @Volatile
        private var queuedOnCamera: QueueKeys? = null

        /**
         * The row keys (CardLedger.rowKey) of the files [cameraId]'s queue
         * lists now, when that camera has no catalog and the sync runs; null
         * otherwise (any file of the card can be asked for).
         */
        fun queuedRowKeys(cameraId: String): Set<String>? = queuedOnCamera?.takeIf { it.cameraId == cameraId }?.rowKeys

        /** Answers that say the camera has no catalog after all. */
        private val NO_CATALOG = setOf(404, 405, 501)

        /**
         * Pause between two catalog pages: the camera's worker serves nothing
         * while it lists one, and pages asked back to back kept it busy.
         */
        private const val CATALOG_PAGE_PAUSE_MS = 300L

        /** How long the card waits after the camera refused it (403) before it is asked again. */
        private const val CARD_RETRY_MS = 120_000L

        /** movedAtMs is written at most this often (a download reports progress 10 times a second). */
        private const val MOVED_SHOWN_EVERY_MS = 1_000L

        /** The sync talks to the camera only over its Wi-Fi network; false in tests (a camera on loopback). */
        @Volatile
        internal var cameraNetworkRequired = true

        /** A retry message without its numbers: one log line per reason, not per try. */
        internal fun retryReason(message: String) = message.replace(Regex("\\d+"), "#")

        /**
         * The wait before the next try after [t]: the loop's [backoffMs], but
         * at least long enough for a camera that answered late, or busy, to
         * be done with the request it was on. It has one worker and a listen
         * backlog of 2, and lists a catalog page for up to 6 s: a read that
         * timed out waits [LATE_ANSWER_WAIT_MS], a 503 [BUSY_WAIT_MS].
         */
        internal fun retryWaitMs(t: Throwable, backoffMs: Long): Long = maxOf(
            backoffMs,
            when {
                t is SocketTimeoutException -> LATE_ANSWER_WAIT_MS
                t is CameraHttpException && t.httpCode == 503 -> BUSY_WAIT_MS
                else -> 0L
            }
        )

        /**
         * The camera answered, so it is reached: an HTTP refusal or busy, or
         * an answer the phone could not use (not a network failure).
         */
        internal fun cameraAnswered(t: Throwable) =
            (t is CameraHttpException && t.httpCode > 0) || t !is IOException

        internal const val LATE_ANSWER_WAIT_MS = 8_000L
        internal const val BUSY_WAIT_MS = 3_000L

        /** After cutting the long poll short, before the next request. */
        private const val LONG_POLL_CUT_PAUSE_MS = 300L

        /** Between two acks without download (a camera's whole queue at first contact), and two looks at a file. */
        private const val SKIP_PACE_MS = 40L

        /** Before a file the camera could not open is looked at again (a passing refusal is not a deletion). */
        private const val CONFIRM_PAUSE_MS = 1_500L

        /** During a look at the whole queue, /status every 2 s: a new photo goes first. */
        private const val STATUS_EVERY_NS = 2_000_000_000L

        /**
         * The camera's catalog is read again after 10 minutes connected, so
         * photos deleted on the camera leave the gallery: a read keeps the
         * camera's one worker busy for a few seconds (pages of up to 200
         * files, 300 ms apart).
         */
        private const val CATALOG_REREAD_MS = 600_000L

        /** Card files that could not be downloaded, named in the app at most. */
        private const val MAX_FAILED_SHOWN = 5

        /** The sync's log lines in logcat. */
        private const val LOG_TAG = "BionzSync"

        /**
         * Longest a stop waits for the file in flight before it lets go of the
         * camera link anyway: room for a raw file over a slow link, while a link
         * that died ends the download sooner (CameraHttpClient's 15 s read timeout).
         */
        private const val STOP_GRACE_MS = 60_000L

        /** Longest wait for the camera link before looking again (it wakes the worker). */
        private const val LINK_WAIT_MS = 30_000L
        /** The camera log's folder, the only one "Share log" can hand out. */
        fun cameraLogDir(context: Context) = File(context.filesDir, "camera-log")

        private const val CHANNEL_ID = "bionz_wifisync_channel"
        internal const val NOTIFICATION_ID = 4339

        /** "Sync paused": kept after the service's own line is gone. */
        internal const val PAUSE_NOTIFICATION_ID = 4340

        // As declared in the manifest. Android 15 and later limit dataSync to
        // 6 hours in 24 in the background (onTimeout).
        private const val FOREGROUND_TYPES =
            ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE or ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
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
            var cameraLink: String = LinkStatus.IDLE.wire
            var cameraLinkDetail: String = ""
            var syncNowAsked: Int = 0
            var syncNowAnswered: Int = 0
            var syncNowComing: Int = 0

            /** SyncPause.wire of the last pause, "" when none (or sync running). */
            var syncPaused: String = ""
            var recentFiles: List<SyncedFileRecord> = emptyList()

            /** The camera serves its card's catalog: 1 yes, 0 no (its queue alone), -1 not known yet. */
            var catalog: Int = -1

            /** Pause: the backlog waits (kept in the settings). */
            var paused: Boolean = false

            /** CardLedger.version(): the app reads the card again when it moves. */
            var cardVersion: Long = 0L

            /** The catalog pass's counts. */
            var cardSync: CardSyncView = CardSyncView.EMPTY

            /** The full files asked for, whichever pass serves them: the counts of files in "cardSync". */
            val requested = RequestTally()

            /** The card's catalog is being read, and the photos it found so far (in "cardSync"). */
            var cardReading: Boolean = false
            var cardFound: Int = 0

            /** The phone's measured download speed, kept between syncs (ThroughputMeter); 0 unknown. */
            var measuredRate: Double = 0.0


            /** Card files that could not be downloaded in this run (their names). */
            var cardFailed: List<String> = emptyList()

            /** When something last moved in this run (epoch ms; 0: nothing yet). */
            var movedAtMs: Long = 0L

            /** When the camera was last looked at again whole (epoch ms; 0: not yet), and the photos that had left it. */
            var cardCheckedAtMs: Long = 0L
            var cardGone: Int = 0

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
                "cameraLink" to cameraLink,
                "cameraLinkDetail" to cameraLinkDetail,
                "syncNowAsked" to syncNowAsked,
                "syncNowAnswered" to syncNowAnswered,
                "syncNowComing" to syncNowComing,
                "syncPaused" to syncPaused,
                "recentFiles" to recentFiles.map { it.toMap() },
                "cameraQueue" to live.view.items.map { it.toMap() },
                "liveSession" to live.view.sessionMap(),
                "cameraCatalog" to catalog,
                "downloadsPaused" to paused,
                "cardVersion" to cardVersion,
                "cardSync" to requested.applyTo(cardSync).copy(reading = cardReading, found = cardFound).toMap(),
                "measuredRate" to measuredRate,
                "cardFailed" to cardFailed,
                "movedAtMs" to movedAtMs,
                "cardCheckedAtMs" to cardCheckedAtMs,
                "cardGone" to cardGone,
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
                    // Paused in an earlier process: still said when the app opens.
                    liveState.syncPaused = SyncPauseStore.load(context)?.wire ?: ""
                }
                liveState.paused = SyncConfig.isPaused(context)
                liveState.cardVersion = CardLedger.version()
                liveState.measuredRate = SyncConfig.throughput(context).bytesPerSec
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

        /** The app changed the ledger itself (files asked for): the snapshot says so. */
        fun refreshCard(context: Context) {
            val paused = SyncConfig.isPaused(context)
            updateState {
                this.paused = paused
                cardVersion = CardLedger.version()
            }
        }

        /** A line of the transfer log, also in logcat so a field test can be read from the phone's logs. */
        fun logLine(message: String) {
            android.util.Log.i(LOG_TAG, message)
            val ts = SimpleDateFormat("HH:mm:ss", Locale.US).format(Date())
            val line = "[$ts] $message"
            updateState {
                logs.add(0, line)
                if (logs.size > 60) logs.removeAt(logs.lastIndex)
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

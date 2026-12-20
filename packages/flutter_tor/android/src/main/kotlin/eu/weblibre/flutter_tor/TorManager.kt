package eu.weblibre.flutter_tor

import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.ServiceConnection
import android.os.IBinder
import android.util.Log
import androidx.annotation.VisibleForTesting
import androidx.localbroadcastmanager.content.LocalBroadcastManager
import eu.weblibre.flutter_tor.generated.TorConfiguration
import eu.weblibre.flutter_tor.generated.TorStatus
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import net.freehaven.tor.control.RawEventListener
import net.freehaven.tor.control.TorControlCommands
import net.freehaven.tor.control.TorControlConnection
import org.torproject.jni.TorService
import java.io.File

/**
 * Core Tor lifecycle manager
 * Handles starting/stopping Tor, control port connection, and event listening
 *
 * Tor runs inside the app's process, and ending it there is not safe: its worker threads
 * outlive it and take the app down with them ("pthread_mutex_lock called on a destroyed
 * mutex", about one stop in four). So it is loaded once and then kept: stopping switches its
 * network off, which closes every connection and the SOCKS port, and starting sends the
 * current settings and switches the network back on. That is why there is one manager per
 * process, which outlives [eu.weblibre.flutter_tor.TorService].
 */
class TorManager @VisibleForTesting internal constructor(
    private val context: Context,
    @Volatile private var logHandler: LogStreamHandler
) {
    companion object {
        const val TAG = "TorManager"
        private const val STATUS_OFF_TIMEOUT_MS = 10_000L

        private var instance: TorManager? = null

        /** The manager of this process, which reports to [logHandler] from now on. */
        @Synchronized
        fun getInstance(context: Context, logHandler: LogStreamHandler): TorManager =
            instance?.also { it.logHandler = logHandler }
                ?: TorManager(context.applicationContext, logHandler).also { instance = it }
    }

    // GeoIP files live alongside other install assets. tor-android owns its own
    // DataDirectory/CacheDirectory under getDir("TorService"), so we don't define one.
    private val installDir = File(context.filesDir, "tor_install")
    private var torServiceConnection: ServiceConnection? = null

    /** Set while Tor is loaded, whether its network is on or off. */
    @Volatile
    @VisibleForTesting
    internal var controlConnection: TorControlConnection? = null

    @Volatile
    private var torService: TorService? = null

    val pluggableTransportManager = PluggableTransportManager.getInstance(context)
    private val geoIpManager = GeoIpManager(context)

    private val scope = CoroutineScope(Dispatchers.IO + SupervisorJob())

    // One for as long as a connection lasts: jtorctl walks its listeners on its own thread,
    // so they are not added or removed while events arrive. SETEVENTS turns the events off.
    private val torEventListener = TorEventListener()

    // A stop that comes during a start waits for it, instead of ending a Tor that is loading.
    private val startStopLock = Mutex()

    var socksPort: Int = -1
        private set

    @Volatile
    private var isRunning = false
    @Volatile
    private var bootstrapProgress = 0

    private val statusLock = Any()

    // Latch awaited by unload() — completed when upstream broadcasts STATUS_OFF.
    @Volatile
    private var stopSignal: CompletableDeferred<Unit>? = null

    // Background bootstrap-progress poller — fallback for when NOTICE/STATUS_CLIENT
    // events are silently dropped by jtorctl/tor (observed intermittently in the wild).
    private var bootstrapPollJob: Job? = null

    // Mirror of upstream TorService's status — its own static `currentStatus` is package-private.
    @Volatile
    private var lastUpstreamStatus: String = TorService.STATUS_OFF

    private val statusReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            val status = intent?.getStringExtra(TorService.EXTRA_STATUS) ?: return
            Log.d(TAG, "TorService broadcast: $status")
            lastUpstreamStatus = status
            if (status == TorService.STATUS_OFF) {
                stopSignal?.complete(Unit)
            }
        }
    }

    private val errorReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            val msg = intent?.getStringExtra(Intent.EXTRA_TEXT) ?: "unknown"
            Log.e(TAG, "TorService error broadcast: $msg")
            logHandler.error("Tor service error: $msg")
        }
    }

    init {
        val lbm = LocalBroadcastManager.getInstance(context)
        lbm.registerReceiver(statusReceiver, IntentFilter(TorService.ACTION_STATUS))
        lbm.registerReceiver(errorReceiver, IntentFilter(TorService.ACTION_ERROR))
    }

    /**
     * Start Tor with the given configuration
     * @param config Tor configuration from Flutter
     * @return SOCKS port (discovered from tor via `getInfo net/listeners/socks`)
     */
    suspend fun start(config: TorConfiguration): Int = withContext(Dispatchers.IO) {
        startStopLock.withLock {
            if (isRunning) {
                Log.w(TAG, "Tor already running")
                return@withLock socksPort
            }

            try {
                logHandler.notice("Starting Tor...")

                installDir.mkdirs()

                val transport = TransportType.fromPigeon(config.transport)
                val transportPorts = if (transport != TransportType.NONE && transport != TransportType.CUSTOM) {
                    logHandler.notice("Starting pluggable transport: $transport")
                    pluggableTransportManager.startTransport(transport)
                } else if (transport == TransportType.CUSTOM) {
                    startCustomTransports(config.bridgeLines)
                } else {
                    emptyMap()
                }

                val geoipFile = geoIpManager.getGeoIpFile(installDir)
                val geoip6File = geoIpManager.getGeoIp6File(installDir)

                val torConfig = TorConfig(config)
                val torrcContent = torConfig.generateTorrc(
                    geoipFile = geoipFile,
                    geoip6File = geoip6File,
                    transportPorts = transportPorts
                )

                Log.d(TAG, "Generated torrc:\n$torrcContent")

                val conn = controlConnection?.also {
                    // Replaces every setting of the last start, or none if Tor refuses one.
                    it.loadConf(torrcContent)
                    // Tor waits longer and longer between its attempts to download the relay
                    // list, and keeps that up after an outage. A reload starts over; it does
                    // not read the torrc again, see TorConfig.
                    it.signal(TorControlCommands.SIGNAL_RELOAD)
                } ?: run {
                    // Tor reads torrc from the location upstream TorService passes via -f.
                    // Note: do NOT write defaults-torrc here. Upstream's setDefaultProxyPorts()
                    // truncates and rewrites it on every start with `SOCKSPort/HTTPTunnelPort auto`.
                    // We neutralise those listeners in enableNetwork() instead.
                    torConfig.writeTorrc(TorService.getTorrc(context), torrcContent)
                    loadTor()
                }

                enableNetwork(conn)

                socksPort
            } catch (e: Exception) {
                Log.e(TAG, "Failed to start Tor", e)
                logHandler.error("Failed to start Tor: ${e.message}")
                withContext(NonCancellable) { switchOff() }
                throw e
            }
        }
    }

    private fun startCustomTransports(bridgeLines: List<String>): Map<String, Int> {
        val transports = bridgeLines
            .mapNotNull { BridgeParser.extractTransportType(it) }
            .distinct()

        val ports = mutableMapOf<String, Int>()

        transports.forEach { transportName ->
            val transportType = when (transportName) {
                "obfs4" -> TransportType.OBFS4
                "snowflake" -> TransportType.SNOWFLAKE
                "meek_lite" -> TransportType.MEEK
                "webtunnel" -> TransportType.WEBTUNNEL
                else -> null
            }

            transportType?.let { type ->
                ports.putAll(pluggableTransportManager.startTransport(type))
            }
        }

        return ports
    }

    /**
     * Load Tor, with its network still off, by binding to upstream's TorService.
     *
     * Bound only, never started: upstream's service is sticky, so Android would bring the app
     * back for a started one after ending the process, also long after the user stopped Tor.
     */
    private suspend fun loadTor(): TorControlConnection = suspendCancellableCoroutine { continuation ->
        lastUpstreamStatus = TorService.STATUS_STARTING

        val connection = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
                Log.d(TAG, "TorService connected")
                val binder = service as? TorService.LocalBinder
                torService = binder?.service

                // Wait for control connection to be available AND for TorService's
                // own controlPortThread to have finished its setup (auth + addRawEventListener
                // + setEvents). TorService.torControlConnection becomes non-null immediately
                // after `new TorControlConnection(...)`, but TorService then calls
                // setEvents([EVENT_STATUS_CLIENT]) — if we race and call our setEvents first,
                // TorService overwrites it and we stop receiving NOTICE/BW/CIRC events.
                // TorService.socksPort is set AFTER its setEvents call, so polling for it
                // gives us a reliable "TorService is done initializing the control port" signal.
                scope.launch {
                    var conn: TorControlConnection? = null
                    var attempts = 0
                    var upstreamSocksPort = -1
                    while ((conn == null || upstreamSocksPort == -1) && attempts < 60) {
                        delay(500)
                        conn = torService?.torControlConnection
                        upstreamSocksPort = torService?.socksPort ?: -1
                        attempts++
                        // Bail early if upstream gave up (typically due to a torrc
                        // parse error caught by `tor --verify-config`).
                        if (lastUpstreamStatus == TorService.STATUS_OFF ||
                            lastUpstreamStatus == TorService.STATUS_STOPPING) {
                            break
                        }
                    }

                    if (conn != null && upstreamSocksPort != -1) {
                        logHandler.notice("Connected to Tor control port")
                        conn.addRawEventListener(torEventListener)
                        controlConnection = conn
                        if (continuation.isActive) {
                            continuation.resume(conn)
                        }
                    } else {
                        val error = Exception(
                            "Failed to get fully-initialized control connection " +
                                "(conn=${conn != null}, torServiceSocksPort=$upstreamSocksPort, " +
                                "upstreamStatus=$lastUpstreamStatus). " +
                                "If upstreamStatus is STOPPING/OFF, tor likely rejected the torrc — check logcat for TorService."
                        )
                        if (continuation.isActive) {
                            continuation.resumeWithException(error)
                        }
                    }
                }
            }

            override fun onServiceDisconnected(name: ComponentName?) {
                Log.w(TAG, "TorService disconnected")
                torService = null
                controlConnection = null
            }
        }

        torServiceConnection = connection

        val intent = Intent(context, org.torproject.jni.TorService::class.java)

        try {
            check(context.bindService(intent, connection, Context.BIND_AUTO_CREATE)) {
                "Could not bind to upstream's TorService"
            }
        } catch (e: Exception) {
            if (continuation.isActive) {
                continuation.resumeWithException(e)
            }
        }
    }

    /**
     * Switch the network of a loaded Tor on, with our own SOCKS port.
     * Order: subscribe events → enable network → discover real SOCKS port.
     */
    private fun enableNetwork(conn: TorControlConnection) {
        // EVENT_STATUS_CLIENT must be included — upstream TorService relies on it
        // internally to detect circuit-established and broadcast STATUS_ON.
        conn.setEvents(listOf(
            TorControlCommands.EVENT_OR_CONN_STATUS,
            TorControlCommands.EVENT_CIRCUIT_STATUS,
            TorControlCommands.EVENT_NOTICE_MSG,
            TorControlCommands.EVENT_WARN_MSG,
            TorControlCommands.EVENT_ERR_MSG,
            TorControlCommands.EVENT_BANDWIDTH_USED,
            TorControlCommands.EVENT_NEW_DESC,
            TorControlCommands.EVENT_ADDRMAP,
            TorControlCommands.EVENT_STATUS_CLIENT
        ))

        // Replace upstream's default SOCKS/HTTP listeners with our own. Upstream's
        // defaults-torrc binds `SOCKSPort 9050|auto` and `HTTPTunnelPort 8118|auto`;
        // a well-known port lets other apps on the device probe / use our SOCKS proxy,
        // so we want a random one. We can't disable these in torrc (tor rejects mixing
        // `SocksPort 0` with other SocksPort lines), so SETCONF here:
        //  - SETCONF replaces the listener list (closes prev, opens new).
        //  - `auto` is a bare-port token; SocksPort defaults to binding 127.0.0.1.
        //  - SETCONF is recorded immediately, but listeners only physically bind
        //    once DisableNetwork=0 (see GoLog: "DisableNetwork is set. ... Shutting
        //    down all existing connections.") — so we read the port back AFTER
        //    enabling network below.
        try {
            conn.setConf("HTTPTunnelPort", "0")
        } catch (e: Exception) {
            Log.w(TAG, "Could not disable HTTPTunnelPort", e)
        }
        conn.setConf("SocksPort", "auto")

        // Set isRunning=true BEFORE enabling network so status is consistent
        // when bootstrap events start arriving.
        synchronized(statusLock) {
            isRunning = true
        }
        logHandler.notice("Tor started successfully")
        sendStatusUpdate()

        Log.d(TAG, "Control connection setup complete, enabling network")
        conn.setConf("DisableNetwork", "0")
        // Tor falls asleep after DormantClientTimeout without use, also while its network
        // is off, and would then wait for a request before it connects.
        conn.signal("ACTIVE")

        // Now that listeners are physically bound, discover the random port tor
        // chose. Poll briefly — binding takes a few hundred ms after enabling net.
        val port = awaitSocksListener(conn)
        if (port <= 0) {
            throw IllegalStateException("Failed to discover SOCKS listener after enabling network")
        }
        synchronized(statusLock) {
            socksPort = port
        }
        Log.d(TAG, "Bound random SOCKS port: $port")
        logHandler.notice("SOCKS port: $port")
        sendStatusUpdate()

        startBootstrapPoller(conn)
    }

    /**
     * Poll `getInfo("status/bootstrap-phase")` until progress reaches 100, the
     * connection is gone, or tor stops. This is a fallback for the intermittent
     * issue where NOTICE / STATUS_CLIENT events are silently not delivered to
     * our raw event listener even though tor accepted SETEVENTS for them.
     *
     * Reply format: `NOTICE BOOTSTRAP PROGRESS=85 TAG=loading_descriptors SUMMARY="..."`
     */
    private fun startBootstrapPoller(conn: TorControlConnection) {
        bootstrapPollJob?.cancel()
        bootstrapPollJob = scope.launch {
            try {
                while (isActive && isRunning && controlConnection === conn) {
                    val progress = try {
                        readBootstrapProgress(conn)
                    } catch (e: Exception) {
                        Log.w(TAG, "bootstrap-phase poll failed", e)
                        -1
                    }
                    updateBootstrapProgress(progress)
                    if (progress == 100) break
                    delay(750)
                }
            } finally {
                Log.d(TAG, "Bootstrap poller exiting")
            }
        }
    }

    /** How far Tor has come, or -1 if it does not say. */
    private fun readBootstrapProgress(conn: TorControlConnection): Int {
        val progress = Regex("""PROGRESS=(\d+)""").find(conn.getInfo("status/bootstrap-phase").orEmpty())
            ?.groupValues?.get(1)?.toIntOrNull() ?: return -1
        // Tor keeps saying 100 from before its network was switched off, while it has yet to
        // connect again.
        return if (progress == 100 && conn.getInfo("status/circuit-established") != "1") 99 else progress
    }

    /** Progress only ever goes up, and a late answer does not count once Tor is off. */
    private fun updateBootstrapProgress(progress: Int) {
        val changed = synchronized(statusLock) {
            (isRunning && progress > bootstrapProgress).also { if (it) bootstrapProgress = progress }
        }
        if (changed) {
            sendStatusUpdate()
            if (progress == 100) {
                logHandler.notice("Tor is ready!")
            }
        }
    }

    private fun awaitSocksListener(conn: TorControlConnection): Int {
        val deadline = System.currentTimeMillis() + 5_000L
        while (System.currentTimeMillis() < deadline) {
            val port = parseSocksPort(conn.getInfo("net/listeners/socks"))
            if (port > 0) return port
            Thread.sleep(100)
        }
        return -1
    }

    /**
     * Parse `net/listeners/socks` reply, e.g. `"127.0.0.1:43251"` or
     * `"127.0.0.1:43251" "127.0.0.1:9050"`. Returns the first numeric port, or -1.
     */
    private fun parseSocksPort(reply: String?): Int {
        if (reply.isNullOrBlank()) return -1
        val match = Regex("""127\.0\.0\.1:(\d+)""").find(reply) ?: return -1
        return match.groupValues[1].toIntOrNull() ?: -1
    }

    /**
     * Stop Tor: closes its connections and its SOCKS port, and keeps it loaded.
     */
    suspend fun stop() = withContext(Dispatchers.IO) {
        startStopLock.withLock {
            Log.d(TAG, "Stopping Tor")
            logHandler.notice("Stopping Tor...")
            switchOff()
            logHandler.notice("Tor stopped")
        }
    }

    /** Stop Tor if its service goes away without [stop]. Does not wait for it. */
    fun release() {
        if (isRunning) {
            scope.launch { stop() }
        }
    }

    /**
     * Switch Tor's network off. Tor is ended only if it does not take the command, or had not
     * come up: then nothing else is sure to stop its traffic.
     */
    private suspend fun switchOff() {
        bootstrapPollJob?.cancel()
        bootstrapPollJob = null

        val networkIsOff = try {
            controlConnection?.run {
                setConf("DisableNetwork", "1")
                setEvents(emptyList())
            } != null
        } catch (e: Exception) {
            Log.e(TAG, "Could not switch Tor's network off", e)
            false
        }
        if (!networkIsOff) unloadTor()

        pluggableTransportManager.stopAll()
        synchronized(statusLock) {
            isRunning = false
            bootstrapProgress = 0
            socksPort = -1
        }
        sendStatusUpdate()
    }

    /**
     * End Tor itself, by unbinding upstream's service.
     */
    private suspend fun unloadTor() {
        controlConnection = null
        torService = null
        val connection = torServiceConnection ?: return
        torServiceConnection = null

        val signal = CompletableDeferred<Unit>().also { stopSignal = it }
        try {
            // DON'T call shutdownTor() here - let upstream's onDestroy() handle it,
            // otherwise we get a broken pipe error.
            context.unbindService(connection)

            // Wait for upstream to broadcast STATUS_OFF, which its onDestroy() does.
            // Without this, the next start() can bind to the service that is going away.
            withTimeoutOrNull(STATUS_OFF_TIMEOUT_MS) { signal.await() }
                ?: Log.w(TAG, "Did not receive STATUS_OFF within ${STATUS_OFF_TIMEOUT_MS}ms — proceeding anyway")
        } catch (e: IllegalArgumentException) {
            Log.w(TAG, "Error unbinding TorService", e)
        } finally {
            stopSignal = null
        }
    }

    /**
     * Request a new Tor identity (new circuit)
     */
    fun requestNewIdentity() {
        scope.launch {
            try {
                controlConnection?.signal(TorControlCommands.SIGNAL_NEWNYM)
                logHandler.notice("Requested new Tor identity")
            } catch (e: Exception) {
                Log.e(TAG, "Failed to request new identity", e)
                logHandler.error("Failed to request new identity: ${e.message}")
            }
        }
    }

    fun getStatus(): TorStatus {
        synchronized(statusLock) {
            val status = TorStatus(
                isRunning = isRunning,
                socksPort = socksPort.takeIf { isRunning && it > 0 }?.toLong(),
                bootstrapProgress = bootstrapProgress.toLong(),
                currentCircuit = null, // TODO: track current circuit
                exitNodeCountry = null // TODO: track exit node country
            )

            Log.d(TAG, "getStatus() returning: isRunning=$isRunning, socksPort=$socksPort, bootstrap=$bootstrapProgress")

            return status
        }
    }

    private fun sendStatusUpdate() {
        logHandler.sendStatusChange(getStatus())
    }

    /**
     * Event listener for Tor control port events
     */
    private inner class TorEventListener : RawEventListener {
        override fun onEvent(eventType: String, eventData: String) {
            Log.d(TAG, "ReceivedData: $eventType: $eventData")

            // Bootstrap progress can arrive in two formats:
            //   - EVENT_NOTICE_MSG: "Bootstrapped 85% (loading_descriptors): ..."
            //   - EVENT_STATUS_CLIENT: "NOTICE BOOTSTRAP PROGRESS=85 TAG=... SUMMARY=..."
            updateBootstrapProgress(extractBootstrapProgress(eventData))

            logHandler.handleTorEvent(eventType, eventData)
        }

        private fun extractBootstrapProgress(eventData: String): Int {
            Regex("""Bootstrapped\s+(\d+)%""").find(eventData)?.let {
                return it.groupValues[1].toIntOrNull() ?: -1
            }
            Regex("""BOOTSTRAP\s+PROGRESS=(\d+)""").find(eventData)?.let {
                return it.groupValues[1].toIntOrNull() ?: -1
            }
            return -1
        }
    }
}

package com.takwan.takvpn

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import org.json.JSONObject
import java.io.File
import java.net.ServerSocket
import java.util.ArrayDeque
import java.util.concurrent.Executors

/**
 * Runs the bundled open-source cores as child processes and exposes each one as
 * a loopback SOCKS5 proxy that sing-box dials:
 *
 *  - warp:    Aether -> Cloudflare WARP (MASQUE / HTTP/3)
 *  - psiphon: Aether --psiphon-only -> psiphon-tunnel-core (libpsiphon.so)
 *  - tor:     Aether --tor-only -> Arti + lyrebird pluggable transports
 *  - geph:    Geph's unmodified official libgeph.so (ISC-licensed), configured
 *             with a local SOCKS5 listener and a private unix-socket control
 *             endpoint; a free account code is created once through Geph's
 *             proof-of-work registration and kept in the app's private files.
 *  - urnetwork: URnetwork's own SDK (MPL-2.0) wrapped by liburnetwork.so (arm64
 *             only, adapted from MLM VPN's urnetwork-core; original developer:
 *             mlmvpn, GPL-3.0); an instant free account is created only after
 *             the user accepts URnetwork's terms, and the core exposes a local
 *             SOCKS5 proxy through URnetwork's provider devices.
 *  - lantern: Lantern's own Radiance client backend (GPL-3.0, arm64 only) as
 *             liblantern.so; Radiance creates a free instant account by itself
 *             and exposes its mixed SOCKS5/HTTP inbound locally.
 *
 * The executables live in the app's private nativeLibraryDir as
 * libaether.so / libpsiphon.so / liblyrebird.so / libgeph.so /
 * liburnetwork.so / liblantern.so (extracted by Android from the APK at
 * install time). The proxy port only starts accepting connections once the
 * core has validated a path out, so a successful SOCKS5 greeting is a real
 * readiness signal.
 *
 * Everything here is intentionally independent of Flutter; MainActivity maps
 * the methods onto the existing "com.takwan.takvpn/native" method channel.
 */
object EmbeddedCores {
    private const val LIB_AETHER = "libaether.so"
    private const val LIB_PSIPHON = "libpsiphon.so"
    private const val LIB_LYREBIRD = "liblyrebird.so"
    private const val LIB_GEPH = GephCore.LIB_GEPH
    private const val LIB_URNETWORK = UrnetworkCore.LIB_URNETWORK
    private const val LIB_LANTERN = LanternCore.LIB_LANTERN
    private const val MAX_LOG_LINES = 120
    private const val MAX_LOG_LINE_CHARS = 320
    private const val GEPH_REGISTRATION_TIMEOUT_MS = 9 * 60_000L
    private const val GEPH_CONNECT_TIMEOUT_MS = 4 * 60_000L
    private const val URNETWORK_CONNECT_TIMEOUT_MS = 16 * 60_000L
    private const val LANTERN_CONNECT_TIMEOUT_MS = 11 * 60_000L
    private const val WARP_CONNECT_TIMEOUT_MS = 75_000L
    private const val PSIPHON_CONNECT_SLACK_MS = 25_000L
    private const val TOR_CONNECT_TIMEOUT_MS = 540_000L
    private const val PROBE_WINDOW_MS = 25_000L

    private val KINDS = setOf("warp", "psiphon", "tor", "geph", "urnetwork", "lantern")
    private val SUPPORTED_ABIS = setOf("arm64-v8a", "armeabi-v7a", "x86_64")
    private val PERCENT_RE = Regex("""(?<!\d)(\d{1,3})\s*%""")
    private val ANSI_RE = Regex("""\u001B\[[0-9;?]*[ -/]*[@-~]""")
    private val LANTERN_LINE_RE = Regex("""^\[lantern]\s*(.*)$""")
    private val LANTERN_SERVERS_RE = Regex("""servers=(\d+)""")
    private val PSIPHON_READY_RE = Regex("""\[\+\]\s*psiphon is ready""", RegexOption.IGNORE_CASE)
    private val TOR_READY_RE = Regex("""\[\+\]\s*tor is ready""", RegexOption.IGNORE_CASE)
    private val TOR_WAY_OPEN_RE = Regex("""the way out is open|got through""", RegexOption.IGNORE_CASE)

    private val mainHandler = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "embedded-cores").apply { isDaemon = true }
    }

    @Volatile private var appContext: Context? = null
    @Volatile private var current: Session? = null
    @Volatile private var gephQueryProcess: Process? = null
    @Volatile private var opGeneration = 0L

    fun attach(context: Context) {
        appContext = context.applicationContext
    }

    /** Called from the platform thread for `embeddedStatus`. */
    fun status(): Map<String, Any?> {
        val session = current
        return mapOf(
            "available" to mapOf(
                "warp" to available("warp"),
                "psiphon" to available("psiphon"),
                "tor" to available("tor"),
                "geph" to available("geph"),
                "urnetwork" to available("urnetwork"),
                "lantern" to available("lantern"),
            ),
            "abi" to primaryAbi(),
            "cpuSupported" to cpuSupported(),
            "phase" to (session?.phase ?: "idle"),
            "kind" to session?.kind,
            "port" to if (session?.phase == "ready") session.port else null,
            "progress" to session?.progress,
            "error" to session?.error,
            "logs" to (session?.logSnapshot() ?: emptyList()),
            "readyAtMs" to session?.readyAtMs,
        )
    }

    /** Starts [kind]; [reply] is invoked on the main thread. */
    fun start(
        kind: String,
        options: JSONObject = JSONObject(),
        reply: (Map<String, Any?>) -> Unit,
    ) {
        worker.execute {
            val result = try {
                startInternal(kind, options)
            } catch (e: Exception) {
                mapOf(
                    "ok" to false,
                    "phase" to "error",
                    "error" to "start_failed:" + e.javaClass.simpleName,
                )
            }
            mainHandler.post { reply(result) }
        }
    }

    /** Stops the running core (if any); [reply] is invoked on the main thread. */
    fun stop(reply: (Map<String, Any?>) -> Unit) {
        worker.execute {
            try {
                opGeneration++
                stopInternal()
            } catch (_: Exception) {
            }
            val result = status() + mapOf("ok" to true)
            mainHandler.post { reply(result) }
        }
    }

    // --- availability -------------------------------------------------------

    private fun cpuSupported(): Boolean =
        Build.SUPPORTED_ABIS.any { it in SUPPORTED_ABIS }

    private fun primaryAbi(): String {
        val supported = Build.SUPPORTED_ABIS
        return supported.firstOrNull { it in SUPPORTED_ABIS }
            ?: supported.firstOrNull()
            ?: ""
    }

    private fun nativeDir(context: Context): File =
        File(context.applicationInfo.nativeLibraryDir)

    private fun available(kind: String): Boolean {
        val context = appContext ?: return false
        if (kind !in KINDS || !cpuSupported()) return false
        val dir = nativeDir(context)
        if (kind == "geph") return File(dir, LIB_GEPH).isFile
        if (kind == "urnetwork") return File(dir, LIB_URNETWORK).isFile
        if (kind == "lantern") return File(dir, LIB_LANTERN).isFile
        if (!File(dir, LIB_AETHER).isFile) return false
        return when (kind) {
            "psiphon" -> File(dir, LIB_PSIPHON).isFile
            "tor" -> File(dir, LIB_LYREBIRD).isFile
            else -> true
        }
    }

    private fun unavailableError(kind: String): String? {
        val context = appContext ?: return "not_attached"
        if (kind !in KINDS) return "unknown_kind"
        if (!cpuSupported()) return "cpu_unsupported"
        val dir = nativeDir(context)
        if (kind == "geph") {
            return if (File(dir, LIB_GEPH).isFile) null else "missing_geph"
        }
        if (kind == "urnetwork") {
            return if (File(dir, LIB_URNETWORK).isFile) null else "missing_urnetwork"
        }
        if (kind == "lantern") {
            return if (File(dir, LIB_LANTERN).isFile) null else "missing_lantern"
        }
        if (!File(dir, LIB_AETHER).isFile) return "missing_core"
        if (kind == "psiphon" && !File(dir, LIB_PSIPHON).isFile) return "missing_psiphon"
        if (kind == "tor" && !File(dir, LIB_LYREBIRD).isFile) return "missing_lyrebird"
        return null
    }

    // --- start / stop -------------------------------------------------------

    private fun startInternal(kind: String, options: JSONObject): Map<String, Any?> {
        val unavailable = unavailableError(kind)
        if (unavailable != null) {
            return mapOf("ok" to false, "phase" to "error", "error" to unavailable)
        }
        val context = appContext ?: return mapOf("ok" to false, "phase" to "error", "error" to "not_attached")
        opGeneration++
        val generation = opGeneration
        stopInternal()
        // stopInternal() does not bump the generation; keep our fresh one.
        if (generation != opGeneration) {
            return mapOf("ok" to false, "phase" to "error", "error" to "superseded")
        }

        val libs = nativeDir(context)
        val stateDir = File(context.filesDir, "embedded/$kind").apply { mkdirs() }
        val port = freePort()

        if (kind == "geph") {
            val session = Session(kind, null, port, stateDir)
            session.lockLogProgress = true
            current = session
            startGephWatcher(session, generation, port, stateDir, libs)
            return mapOf("ok" to true) + status()
        }
        if (kind == "urnetwork") {
            val session = Session(kind, null, port, UrnetworkCore.runDir(context))
            session.lockLogProgress = true
            current = session
            startUrnetworkWatcher(session, generation, port, libs)
            return mapOf("ok" to true) + status()
        }
        if (kind == "lantern") {
            val session = Session(kind, null, port, LanternCore.profileDir(context))
            session.lockLogProgress = true
            current = session
            startLanternWatcher(session, generation, port, libs)
            return mapOf("ok" to true) + status()
        }

        return startAetherKind(kind, context, libs, stateDir, port, options, generation)
    }

    private fun stopInternal() {
        val session = current
        if (session != null) {
            current = null
            session.stopped = true
            session.phase = "idle"
            session.process?.let { killProcess(it) }
        }
        val query = gephQueryProcess
        if (query != null) {
            gephQueryProcess = null
            killProcess(query)
        }
        if (session != null || query != null) {
            // Give pluggable-transport / psiphon helpers a moment to notice the
            // closed pipes before cleaning them up.
            sleepQuiet(220)
        }
        // No new session can be spawned while stopInternal runs (the worker is
        // single-threaded), so it is safe to also remove an orphaned core
        // left behind if the Android process was killed earlier.
        cleanupHelpers(includeAether = true)
    }

    private fun cleanupHelpers(includeAether: Boolean = false) {
        val context = appContext ?: return
        try {
            val myPid = android.os.Process.myPid()
            val myUid = android.os.Process.myUid()
            val uidPattern = Regex("""Uid:\s+$myUid(\s|$)""")
            File("/proc").listFiles()?.forEach { entry ->
                val pid = entry.name.toIntOrNull() ?: return@forEach
                if (pid == myPid) return@forEach
                try {
                    val status = File(entry, "status").readText()
                    if (!uidPattern.containsMatchIn(status)) return@forEach
                    val cmdline = File(entry, "cmdline")
                        .readBytes()
                        .toString(Charsets.UTF_8)
                        .replace('\u0000', ' ')
                    val helper = cmdline.contains(LIB_PSIPHON) ||
                        cmdline.contains(LIB_LYREBIRD)
                    val orphanCore = includeAether &&
                        (cmdline.contains(LIB_AETHER) || cmdline.contains(LIB_GEPH) ||
                            cmdline.contains(LIB_URNETWORK) || cmdline.contains(LIB_LANTERN))
                    if (helper || orphanCore) {
                        android.os.Process.killProcess(pid)
                    }
                } catch (_: Exception) {
                }
            }
        } catch (_: Exception) {
        }
    }

    private fun freePort(): Int = ServerSocket(0).use { it.localPort }

    // --- Aether lifecycle (WARP / Psiphon Turbo / Tor) ----------------------

    private fun startAetherKind(
        kind: String,
        context: Context,
        libs: File,
        stateDir: File,
        port: Int,
        options: JSONObject,
        generation: Long,
    ): Map<String, Any?> {
        val bin = File(libs, LIB_AETHER)
        if (!bin.isFile) {
            return mapOf("ok" to false, "phase" to "error", "error" to "missing_core")
        }
        try {
            if (!bin.canExecute()) bin.setExecutable(true, false)
        } catch (_: Exception) {
        }
        val session = Session(kind, null, port, stateDir)
        session.lockLogProgress = true
        current = session
        startAetherWatcher(session, generation, kind, context, libs, options)
        return mapOf("ok" to true) + status()
    }

    /**
     * The engine reads every setting from AETHER_* environment variables; spawning
     * it with no arguments avoids the CLI flag layer entirely. Inherited proxy
     * variables and stale AETHER_* values are removed by [spawnAether].
     */
    private fun baseAetherEnv(
        context: Context,
        port: Int,
        configPath: String,
        libs: File,
    ): MutableMap<String, String> {
        val env = mutableMapOf<String, String>()
        env["RUST_BACKTRACE"] = "1"
        env["RUST_LOG"] = "info,aether::prober=trace"
        env["AETHER_LOG_LEVEL"] = "info"
        env["AETHER_SOCKS"] = "127.0.0.1:$port"
        env["AETHER_CONFIG"] = configPath
        env["AETHER_NATIVE_LIB_DIR"] = libs.absolutePath
        // Android has no writable /tmp; Rust's temp_dir honours TMPDIR.
        env["TMPDIR"] = context.cacheDir.absolutePath
        return env
    }

    private fun spawnAether(
        context: Context,
        bin: File,
        workDir: File,
        envOverrides: Map<String, String>,
    ): Process {
        val pb = ProcessBuilder(listOf(bin.absolutePath))
            .directory(workDir)
            .redirectErrorStream(true)
        val env = pb.environment()
        val proxyAndLog = setOf(
            "HTTP_PROXY",
            "HTTPS_PROXY",
            "ALL_PROXY",
            "SOCKS_PROXY",
            "NO_PROXY",
            "RUST_LOG",
            "RUST_BACKTRACE",
        )
        env.keys
            .filter { key ->
                val upper = key.uppercase()
                upper.startsWith("AETHER_") || upper in proxyAndLog
            }
            .toList()
            .forEach { env.remove(it) }
        env.putAll(envOverrides)
        return pb.start()
    }

    private fun startAetherWatcher(
        session: Session,
        generation: Long,
        kind: String,
        context: Context,
        libs: File,
        options: JSONObject,
    ) {
        Thread {
            try {
                when (kind) {
                    "warp" -> runWarpLadder(session, generation, context, libs, options)
                    "psiphon" -> runPsiphonLadder(session, generation, context, libs)
                    "tor" -> runTor(session, generation, context, libs, options)
                }
            } catch (e: Exception) {
                if (coreActive(session, generation)) {
                    session.addLine("$kind error: " + (e.message ?: e.javaClass.simpleName))
                    failSession(
                        session,
                        generation,
                        "${kind}_failed:" + (e.message ?: e.javaClass.simpleName),
                    )
                }
            }
        }.apply {
            isDaemon = true
            name = "embedded-$kind-watch"
            start()
        }
    }

    private fun sanitizePeer(raw: String): String? {
        val value = raw.trim()
        return value.takeIf {
            it.isNotEmpty() && Regex("^[A-Za-z0-9_.:\\[\\]-]{3,80}$").matches(it)
        }
    }

    private fun runWarpLadder(
        session: Session,
        generation: Long,
        context: Context,
        libs: File,
        options: JSONObject,
    ) {
        val protocol = options.optString("protocol", "masque").trim().lowercase().let {
            if (it == "masque" || it == "wg" || it == "gool") it else "masque"
        }
        val scan = options.optString("scan", "turbo").trim().lowercase().let {
            when (it) {
                "turbo", "balanced", "thorough", "verified", "ironclad" -> it
                "stealth" -> "verified"
                else -> "turbo"
            }
        }
        val ip = options.optString("ip", "v4").trim().lowercase().let {
            if (it == "v4" || it == "v6" || it == "both") it else "v4"
        }
        val transport = options.optString("transport", "auto").trim().lowercase().let {
            if (it == "h3" || it == "h2") it else "auto"
        }
        val explicitFragment = options.optBoolean("fragment", false)
        val fragmentSize = options.optInt("fragmentSize", 0).takeIf { it in 1..65535 }
        val fragmentDelay = options.optInt("fragmentDelay", 0).takeIf { it in 1..10000 }
        val requestedNoize = options.optString("noize", "").trim().lowercase()
        // MASQUE reads noize.rs (default "firewall"); WireGuard/gool read
        // aethernoize.rs (off | light | balanced | aggressive, default balanced).
        val noize = if (protocol == "masque") {
            "firewall"
        } else if (requestedNoize in setOf("off", "light", "balanced", "aggressive")) {
            requestedNoize
        } else {
            "balanced"
        }
        val ech = options.optString("ech", "").trim().takeIf {
            it == "auto" || Regex("^[A-Za-z0-9+/=_-]{8,4096}$").matches(it)
        }
        val exitLoc = options.optString("exitLoc", "").trim().takeIf {
            Regex("^[A-Za-z0-9!, _-]{1,120}$").matches(it)
        }
        val exitLocSecs = options.optInt("exitLocSecs", 60).coerceIn(5, 3600)
        val keepalive = options.optInt("keepalive", 5).coerceIn(0, 3600)
        val staleSecs = options.optInt("staleSecs", 120).coerceIn(10, 3600)
        val validateSecs = options.optInt("validateSecs", 0).takeIf { it in 1..3600 }
        val reconnectSecs = options.optInt("reconnectSecs", 0).takeIf { it in 1..3600 }
        val quickReconnect = options.optBoolean("quickReconnect", true)
        val peer = sanitizePeer(options.optString("peer", ""))
        val wgPeer = sanitizePeer(options.optString("wgPeer", ""))
        val nat64 = options.optString("nat64", "").trim().takeIf {
            Regex("^[A-Za-z0-9_.:\\[\\]=,-]{1,140}$").matches(it)
        }
        val carrierApplies = protocol == "masque" || protocol == "gool"
        val network = AetherMemory.networkKey(context)
        val remembered = if (carrierApplies && transport == "auto") {
            AetherMemory.getCarrier(context, network, protocol)
        } else {
            null
        }
        val h2Carriers = listOf(
            AetherCarrier.H2,
            AetherCarrier.H2_FRAGMENT,
            AetherCarrier.H2_SEMI_PYTHON,
        )
        val carriers: List<AetherCarrier?> = when {
            !carrierApplies -> listOf(null)
            transport == "h3" -> listOf(AetherCarrier.H3)
            transport == "h2" -> {
                val first = AetherMemory.getCarrier(context, network, protocol)
                if (first != null && first in h2Carriers) {
                    listOf(first) + h2Carriers.filter { it != first }
                } else {
                    h2Carriers
                }
            }
            else -> AetherCarrier.ladder(remembered)
        }
        val total = carriers.size
        var sawProxy = false
        session.addLine(
            "WARP: protocol=$protocol scan=$scan ip=$ip transport=$transport noize=$noize" +
                (if (exitLoc != null) " exitLoc=$exitLoc" else "") +
                (if (remembered != null) " (remembered carrier: ${remembered.label})" else ""),
        )
        for ((index, carrier) in carriers.withIndex()) {
            if (!coreActive(session, generation)) return
            val label = carrier?.label ?: protocol
            val prefix = if (carrierApplies) "WARP [${index + 1}/$total] $label" else "WARP ($protocol)"
            session.addLine("$prefix: starting…")
            val port = freePort()
            session.port = port
            val attemptDir = File(session.dir, "attempt").apply { mkdirs() }
            val configFile = File(attemptDir, "aether.toml")
            val env = baseAetherEnv(context, port, configFile.absolutePath, libs)
            env["AETHER_PROTOCOL"] = protocol
            env["AETHER_SCAN"] = scan
            env["AETHER_IP"] = ip
            env["AETHER_NOIZE"] = noize
            env["AETHER_QUICK_RECONNECT"] = if (quickReconnect) "1" else "0"
            if (carrier != null) {
                val h2 = carrier.transport == "h2"
                env["AETHER_MASQUE_HTTP2"] = if (h2) "1" else "0"
                val useFragment = h2 && (explicitFragment || carrier.fragment)
                env["AETHER_MASQUE_H2_FRAGMENT"] = if (useFragment) "1" else "0"
                if (useFragment) {
                    fragmentSize?.let { env["AETHER_MASQUE_H2_FRAGMENT_SIZE"] = it.toString() }
                    fragmentDelay?.let { env["AETHER_MASQUE_H2_FRAGMENT_DELAY"] = it.toString() }
                }
                if (carrier.semiPython) env.putAll(SEMI_PYTHON_TLS_ENV)
                ech?.let { env["AETHER_ECH"] = it }
            } else if (explicitFragment) {
                env["AETHER_MASQUE_H2_FRAGMENT"] = "1"
                fragmentSize?.let { env["AETHER_MASQUE_H2_FRAGMENT_SIZE"] = it.toString() }
                fragmentDelay?.let { env["AETHER_MASQUE_H2_FRAGMENT_DELAY"] = it.toString() }
                ech?.let { env["AETHER_ECH"] = it }
            } else if (ech != null && protocol == "masque") {
                env["AETHER_ECH"] = ech
            }
            if (protocol == "wg" || protocol == "gool") {
                env["AETHER_WG_KEEPALIVE"] = keepalive.toString()
                env["AETHER_WG_STALE_SECS"] = staleSecs.toString()
            }
            if (protocol == "masque") {
                validateSecs?.let { env["AETHER_MASQUE_VALIDATE_SECS"] = it.toString() }
                reconnectSecs?.let { env["AETHER_MASQUE_RECONNECT_SECS"] = it.toString() }
            }
            if (protocol == "gool" && nat64 != null) env["AETHER_NAT64"] = nat64
            peer?.let { env["AETHER_PEER"] = it }
            wgPeer?.let { env["AETHER_WG_PEER"] = it }
            if (exitLoc != null) {
                env["AETHER_EXIT_LOC"] = exitLoc
                env["AETHER_EXIT_LOC_SECS"] = exitLocSecs.toString()
            }
            val tracker = AetherStageTracker()
            val process = try {
                spawnAether(context, File(libs, LIB_AETHER), attemptDir, env)
            } catch (e: Exception) {
                session.addLine("$prefix: could not start (${e.message ?: e.javaClass.simpleName})")
                continue
            }
            session.process = process
            startAetherLogReader(session, process, "warp", tracker)
            val connectDeadline = SystemClock.elapsedRealtime() + WARP_CONNECT_TIMEOUT_MS
            var reachedConnected = false
            while (coreActive(session, generation) && processAlive(process)) {
                if (tracker.isConnected()) {
                    reachedConnected = true
                    break
                }
                if (SystemClock.elapsedRealtime() >= connectDeadline) break
                sleepQuiet(250)
            }
            if (!coreActive(session, generation)) {
                killProcess(process)
                return
            }
            if (!processAlive(process)) {
                session.addLine("$prefix: engine exited before connecting (${exitCodeOf(process)})")
                logProbeSummary(session)
                cleanupHelpers()
                sleepQuiet(150)
                continue
            }
            if (!reachedConnected) {
                session.addLine(
                    "$prefix: no connected state after ${WARP_CONNECT_TIMEOUT_MS / 1000}s",
                )
                logProbeSummary(session)
                killProcess(process)
                cleanupHelpers()
                sleepQuiet(200)
                continue
            }
            // Stage CONNECTED alone is not proof: require an answering SOCKS port and a
            // real request carried through it before reporting ready.
            session.progress = maxOf(session.progress ?: 0, 85)
            if (!waitSocks(session, process, generation, 8_000L)) {
                session.addLine("$prefix: SOCKS listener did not answer")
                killProcess(process)
                cleanupHelpers()
                sleepQuiet(150)
                continue
            }
            sawProxy = true
            session.progress = maxOf(session.progress ?: 0, 92)
            val probe = SocksProbe.waitForData(port, PROBE_WINDOW_MS) {
                coreActive(session, generation) && processAlive(process)
            }
            if (!probe.ok) {
                session.addLine("$prefix: data check failed — ${probe.detail}")
                killProcess(process)
                cleanupHelpers()
                sleepQuiet(150)
                continue
            }
            if (!coreActive(session, generation)) {
                killProcess(process)
                return
            }
            if (!processAlive(process)) {
                session.addLine("$prefix: engine exited during the data check")
                cleanupHelpers()
                sleepQuiet(150)
                continue
            }
            if (carrier != null) {
                AetherMemory.rememberCarrier(context, network, protocol, carrier)
            }
            session.readyAtMs = System.currentTimeMillis()
            session.phase = "ready"
            session.progress = null
            session.error = null
            session.addLine("$prefix: connected (${probe.detail}).")
            monitorReady(session, generation, process, "WARP")
            return
        }
        if (!coreActive(session, generation)) return
        if (carrierApplies) AetherMemory.forgetCarrier(context, network, protocol)
        session.addLine("WARP: no carrier could connect on this network.")
        failSession(session, generation, if (sawProxy) "warp_probe_failed" else "warp_failed")
    }

    private data class PsiphonRung(val mode: String, val readySecs: Int)

    private val PSIPHON_RUNGS = listOf(
        PsiphonRung("cdn", 75),
        PsiphonRung("direct", 65),
        PsiphonRung("auto", 100),
    )

    /**
     * Psiphon Turbo: domain-fronted CDN first, then straight to Psiphon's servers,
     * then all protocols together. The rung that last carried a tunnel is tried
     * first next time. Each rung gets its own folder so stale dat files from a
     * failed rung cannot poison the next one.
     */
    private fun runPsiphonLadder(
        session: Session,
        generation: Long,
        context: Context,
        libs: File,
    ) {
        val remembered = AetherMemory.psiphonRung(context)
        val rungs = (PSIPHON_RUNGS.filter { it.mode == remembered } + PSIPHON_RUNGS)
            .distinctBy { it.mode }
        session.addLine("Psiphon Turbo: methods ${rungs.joinToString(" → ") { it.mode }}")
        var sawProxy = false
        for ((index, rung) in rungs.withIndex()) {
            if (!coreActive(session, generation)) return
            val prefix = "Psiphon [${index + 1}/${rungs.size}] ${rung.mode}"
            session.addLine("$prefix: starting…")
            if ((session.progress ?: 0) < 10) session.progress = 10
            val port = freePort()
            session.port = port
            val rungDir = File(session.dir, "rung-${rung.mode}")
            runCatching {
                if (rungDir.exists()) rungDir.deleteRecursively()
            }
            rungDir.mkdirs()
            val configFile = File(rungDir, "aether.toml")
            val env = baseAetherEnv(context, port, configFile.absolutePath, libs)
            env["AETHER_PSIPHON"] = "only"
            env["AETHER_PSIPHON_MODE"] = rung.mode
            env["AETHER_PSIPHON_READY_SECS"] = rung.readySecs.toString()
            env["AETHER_PSIPHON_DIR"] = rungDir.absolutePath
            val tracker = AetherStageTracker()
            val process = try {
                spawnAether(context, File(libs, LIB_AETHER), rungDir, env)
            } catch (e: Exception) {
                session.addLine("$prefix: could not start (${e.message ?: e.javaClass.simpleName})")
                continue
            }
            session.process = process
            session.readyMarkerSeen = false
            startAetherLogReader(session, process, "psiphon", tracker)
            val connectDeadline = SystemClock.elapsedRealtime() +
                rung.readySecs * 1000L + PSIPHON_CONNECT_SLACK_MS
            var ready = false
            while (coreActive(session, generation) && processAlive(process)) {
                if (session.readyMarkerSeen) {
                    ready = true
                    break
                }
                if (SystemClock.elapsedRealtime() >= connectDeadline) break
                sleepQuiet(250)
            }
            if (!coreActive(session, generation)) {
                killProcess(process)
                return
            }
            if (!processAlive(process)) {
                session.addLine(
                    "$prefix: engine exited before the tunnel was ready (${exitCodeOf(process)})",
                )
                cleanupHelpers()
                sleepQuiet(150)
                continue
            }
            if (!ready) {
                session.addLine("$prefix: Psiphon did not come up in ${rung.readySecs}s")
                killProcess(process)
                cleanupHelpers()
                sleepQuiet(200)
                continue
            }
            session.progress = maxOf(session.progress ?: 0, 85)
            if (!waitSocks(session, process, generation, 10_000L)) {
                session.addLine("$prefix: SOCKS listener did not answer")
                killProcess(process)
                cleanupHelpers()
                sleepQuiet(150)
                continue
            }
            sawProxy = true
            session.progress = maxOf(session.progress ?: 0, 92)
            val probe = SocksProbe.waitForData(port, PROBE_WINDOW_MS) {
                coreActive(session, generation) && processAlive(process)
            }
            if (!probe.ok) {
                session.addLine("$prefix: data check failed — ${probe.detail}")
                killProcess(process)
                cleanupHelpers()
                sleepQuiet(150)
                continue
            }
            if (!coreActive(session, generation)) {
                killProcess(process)
                return
            }
            if (!processAlive(process)) {
                session.addLine("$prefix: engine exited during the data check")
                cleanupHelpers()
                sleepQuiet(150)
                continue
            }
            AetherMemory.rememberPsiphonRung(context, rung.mode)
            session.readyAtMs = System.currentTimeMillis()
            session.phase = "ready"
            session.progress = null
            session.error = null
            session.addLine("$prefix: connected (${probe.detail}).")
            monitorReady(session, generation, process, "Psiphon Turbo")
            return
        }
        if (!coreActive(session, generation)) return
        session.addLine("Psiphon Turbo: no method could connect on this network.")
        failSession(session, generation, if (sawProxy) "psiphon_probe_failed" else "psiphon_failed")
    }

    private fun runTor(
        session: Session,
        generation: Long,
        context: Context,
        libs: File,
        options: JSONObject,
    ) {
        val rawCountry = options.optString("torCountry", "ir").trim().lowercase()
            .filter { it in 'a'..'z' }
        val country = rawCountry.takeIf { it.length == 2 } ?: "ir"
        val bridgeMode = options.optString("torBridgeMode", "auto").trim().lowercase().let {
            if (it == "off" || it == "manual") it else "auto"
        }
        val manualBridges = options.optString("torBridges", "")
            .split(';', '\n', '\r')
            .map { line ->
                line.trim().let { value ->
                    if (value.startsWith("Bridge ")) value.removePrefix("Bridge ").trim()
                    else if (value.startsWith("bridge ")) value.removePrefix("bridge ").trim()
                    else value
                }
            }
            .filter { it.isNotEmpty() && !it.startsWith("#") }
            .take(32)
        val effectiveBridgeMode = if (bridgeMode == "manual" && manualBridges.isEmpty()) "auto" else bridgeMode
        val directSecs = options.optInt("torDirectSecs", 45).coerceIn(15, 150)
        val stallSecs = options.optInt("torStallSecs", 75).coerceIn(20, 240)
        val bridgeSecs = options.optInt("torBridgeSecs", 180).coerceIn(45, 360)
        val port = freePort()
        session.port = port
        val torDir = File(session.dir, "tor").apply { mkdirs() }
        val configFile = File(session.dir, "aether.toml")
        val env = baseAetherEnv(context, port, configFile.absolutePath, libs)
        env["AETHER_TOR"] = "only"
        env["AETHER_TOR_DIR"] = torDir.absolutePath
        env["AETHER_TOR_DIRECT_SECS"] = directSecs.toString()
        env["AETHER_TOR_STALL_SECS"] = stallSecs.toString()
        env["AETHER_TOR_BRIDGE_SECS"] = bridgeSecs.toString()
        env["AETHER_TOR_COUNTRY"] = country
        when (effectiveBridgeMode) {
            "off" -> env["AETHER_TOR_BRIDGES"] = "off"
            "manual" -> env["AETHER_TOR_BRIDGES"] = manualBridges.joinToString(";")
            // Empty/omitted means auto without forcing bridges: direct first,
            // then BridgeDB / built-in bridges when direct is blocked.
        }
        val tracker = AetherStageTracker()
        val bridgeNote = when (effectiveBridgeMode) {
            "off" -> "no bridges"
            "manual" -> "${manualBridges.size} manual bridge(s)"
            else -> "auto bridges"
        }
        session.addLine("Tor: starting (country=$country; $bridgeNote; direct ${directSecs}s / stall ${stallSecs}s / bridge ${bridgeSecs}s)…")
        session.progress = 6
        val process = try {
            spawnAether(context, File(libs, LIB_AETHER), session.dir, env)
        } catch (e: Exception) {
            session.addLine("Tor: could not start (${e.message ?: e.javaClass.simpleName})")
            failSession(session, generation, "tor_failed")
            return
        }
        session.process = process
        session.readyMarkerSeen = false
        startAetherLogReader(session, process, "tor", tracker)
        val budgetMs = (directSecs + stallSecs + bridgeSecs + 60) * 1000L
        val deadline = SystemClock.elapsedRealtime() + maxOf(TOR_CONNECT_TIMEOUT_MS, budgetMs)
        var ready = false
        while (coreActive(session, generation) && processAlive(process)) {
            if (session.readyMarkerSeen) {
                ready = true
                break
            }
            if (SystemClock.elapsedRealtime() >= deadline) break
            sleepQuiet(300)
        }
        if (!coreActive(session, generation)) {
            killProcess(process)
            return
        }
        if (!processAlive(process)) {
            session.addLine("Tor: engine exited before the tunnel was ready (${exitCodeOf(process)})")
            failSession(session, generation, "tor_failed")
            return
        }
        if (!ready) {
            session.addLine("Tor: timed out waiting for Tor to bootstrap")
            failSession(session, generation, "tor_failed")
            return
        }
        session.progress = maxOf(session.progress ?: 0, 88)
        if (!waitSocks(session, process, generation, 12_000L)) {
            session.addLine("Tor: SOCKS listener did not answer")
            failSession(session, generation, "tor_failed")
            return
        }
        session.progress = maxOf(session.progress ?: 0, 93)
        val probe = SocksProbe.waitForData(port, PROBE_WINDOW_MS) {
            coreActive(session, generation) && processAlive(process)
        }
        if (!probe.ok) {
            session.addLine("Tor: data check failed — ${probe.detail}")
            failSession(session, generation, "tor_probe_failed")
            return
        }
        if (!coreActive(session, generation)) {
            killProcess(process)
            return
        }
        if (!processAlive(process)) {
            failSession(session, generation, "tor_failed")
            return
        }
        session.readyAtMs = System.currentTimeMillis()
        session.phase = "ready"
        session.progress = null
        session.error = null
        session.addLine("Tor: connected (${probe.detail}).")
        monitorReady(session, generation, process, "Tor")
    }

    private fun startAetherLogReader(
        session: Session,
        process: Process,
        kind: String,
        tracker: AetherStageTracker,
    ) {
        Thread {
            try {
                process.inputStream.bufferedReader(Charsets.UTF_8).useLines { lines ->
                    lines.forEach { raw ->
                        val line = AetherLogs.clean(raw)
                        if (line.isEmpty()) return@forEach
                        if (AetherLogs.isNoise(line)) return@forEach
                        val probeReason = AetherLogs.probeFailureReason(line)
                        if (probeReason != null) {
                            recordProbeFailure(session, probeReason)
                            return@forEach
                        }
                        val classified = AetherLogs.classify(line)
                        if (classified != null) {
                            val (stage, label) = classified
                            val changed = tracker.advance(stage, label)
                            if (changed) {
                                session.addLine("Aether: $label")
                                if (session.phase != "ready") {
                                    val pct = warpProgress(stage)
                                    if (pct > (session.progress ?: 0)) session.progress = pct
                                }
                            }
                        }
                        if (kind == "psiphon") {
                            val lower = line.lowercase()
                            if ("starting psiphon" in lower && (session.progress ?: 0) < 15) {
                                session.progress = 15
                            }
                            if ("reached a server" in lower && (session.progress ?: 0) < 55) {
                                session.progress = 55
                            }
                            if (PSIPHON_READY_RE.containsMatchIn(line)) {
                                session.readyMarkerSeen = true
                                if ((session.progress ?: 0) < 85) session.progress = 85
                            }
                        } else if (kind == "tor") {
                            val lower = line.lowercase()
                            when {
                                "bootstrapping tor" in lower -> {
                                    if ((session.progress ?: 0) < 20) session.progress = 20
                                }
                                "trying a way out" in lower -> {
                                    if ((session.progress ?: 0) < 32) session.progress = 32
                                }
                                TOR_WAY_OPEN_RE.containsMatchIn(line) -> {
                                    if ((session.progress ?: 0) < 55) session.progress = 55
                                }
                            }
                            if (TOR_READY_RE.containsMatchIn(line)) {
                                session.readyMarkerSeen = true
                                if ((session.progress ?: 0) < 85) session.progress = 85
                            }
                        }
                        session.addLine(line)
                    }
                }
            } catch (_: Exception) {
            }
        }.apply {
            isDaemon = true
            name = "embedded-$kind-log"
            start()
        }
    }

    private fun warpProgress(stage: AetherLogs.Stage): Int = when (stage) {
        AetherLogs.Stage.IDENTITY -> 8
        AetherLogs.Stage.QUICKCHECK -> 14
        AetherLogs.Stage.SCAN -> 24
        AetherLogs.Stage.SELECTED -> 40
        AetherLogs.Stage.HANDSHAKE -> 52
        AetherLogs.Stage.TUNNEL -> 64
        AetherLogs.Stage.VALIDATE -> 76
        AetherLogs.Stage.CONNECTED -> 85
        AetherLogs.Stage.RECONNECTING -> 40
        else -> 4
    }

    private fun recordProbeFailure(session: Session, reason: String) {
        val key = reason.trim().lowercase().take(60)
        var total: Int
        synchronized(session.probeFailures) {
            session.probeFailures[key] = (session.probeFailures[key] ?: 0) + 1
            session.probeFailureTotal++
            total = session.probeFailureTotal
        }
        if (total == 100 || total == 500 || total == 1500) {
            session.addLine("Aether: $total candidates rejected so far — ${probeSummary(session)}")
        }
    }

    private fun probeSummary(session: Session): String =
        synchronized(session.probeFailures) {
            session.probeFailures.entries.sortedByDescending { it.value }.take(3)
                .joinToString(", ") { "${it.key} ×${it.value}" }
                .ifEmpty { "no details" }
        }

    private fun logProbeSummary(session: Session) {
        if (session.probeFailureTotal > 0) {
            session.addLine(
                "Aether: ${session.probeFailureTotal} candidate(s) rejected — ${probeSummary(session)}",
            )
        }
    }

    private fun waitSocks(
        session: Session,
        process: Process,
        generation: Long,
        timeoutMs: Long,
    ): Boolean {
        val deadline = SystemClock.elapsedRealtime() + timeoutMs
        while (coreActive(session, generation) && processAlive(process)) {
            if (socksReady(session.port)) return true
            if (SystemClock.elapsedRealtime() >= deadline) return false
            sleepQuiet(200)
        }
        return false
    }

    private fun monitorReady(
        session: Session,
        generation: Long,
        process: Process,
        label: String,
    ) {
        while (coreActive(session, generation)) {
            if (!processAlive(process)) {
                session.addLine("$label: core exited (${exitCodeOf(process) ?: "?"})")
                failSession(session, generation, "core_exited:" + (exitCodeOf(process) ?: "?"))
                return
            }
            sleepQuiet(800)
        }
    }

    private fun failSession(session: Session, generation: Long, code: String) {
        if (!coreActive(session, generation)) return
        session.error = code
        session.phase = "error"
        session.process?.let { killProcess(it) }
        cleanupHelpers()
    }

    private fun exitCodeOf(process: Process): Int? =
        runCatching { process.exitValue() }.getOrNull()

    // --- Geph lifecycle -----------------------------------------------------

    private fun gephActive(session: Session, generation: Long): Boolean =
        !session.stopped && current === session && generation == opGeneration

    private fun readGephSecret(accountFile: File): String? {
        return try {
            if (!accountFile.isFile) return null
            GephCore.normalizeSecret(accountFile.readText())
        } catch (_: Exception) {
            null
        }
    }

    /**
     * Creates the free Geph account code once (proof-of-work puzzle solved on the
     * phone by the official engine's dry-run process), persists it privately, then
     * starts the main SOCKS5 Geph process and waits until it has a real session.
     */
    private fun startGephWatcher(session: Session, generation: Long, port: Int, stateDir: File, libs: File) {
        val context = appContext ?: return
        Thread {
            var query: Process? = null
            try {
                val accountFile = File(stateDir, "account.txt")
                var secret = readGephSecret(accountFile)
                if (secret == null) {
                    session.addLine("Geph: no account yet, solving Geph's free proof-of-work puzzle (one time)…")
                    session.progress = 8
                    val querySock = File(stateDir, "query.sock")
                    querySock.delete()
                    val cacheDir = File(stateDir, "cache").apply { mkdirs() }
                    val queryCfg = File(stateDir, "config-query.json")
                    queryCfg.writeText(
                        GephCore.buildConfig(
                            credentialSecret = "",
                            controlSocket = querySock.absolutePath,
                            cacheFile = File(cacheDir, "query-db").absolutePath,
                            socks5 = null,
                            dryRun = true,
                        ).toString(2),
                    )
                    val q = GephCore.startProcess(context, File(libs, LIB_GEPH), queryCfg, stateDir)
                    query = q
                    gephQueryProcess = q
                    startLogReader(session, q, "geph-query-log")
                    val control = GephControl(querySock.absolutePath)
                    val startDeadline = SystemClock.elapsedRealtime() + 25_000L
                    while (gephActive(session, generation) && processAlive(q) &&
                        SystemClock.elapsedRealtime() < startDeadline && !control.reachable()
                    ) {
                        sleepQuiet(250)
                    }
                    if (!gephActive(session, generation)) return@Thread
                    if (!control.reachable()) {
                        failGeph(session, generation, "geph_query_start_failed")
                        return@Thread
                    }
                    val index = control.startRegistration()
                    val deadline = SystemClock.elapsedRealtime() + GEPH_REGISTRATION_TIMEOUT_MS
                    var solved: String? = null
                    while (gephActive(session, generation) && SystemClock.elapsedRealtime() < deadline) {
                        val (progress, fresh) = control.pollRegistration(index)
                        val pct = (10 + (progress.coerceIn(0.0, 1.0) * 55)).toInt()
                        if ((session.progress ?: 0) < pct) session.progress = pct
                        if (fresh != null) {
                            solved = GephCore.normalizeSecret(fresh)
                            if (solved == null) {
                                failGeph(session, generation, "geph_bad_account_code")
                                return@Thread
                            }
                            break
                        }
                        if (!processAlive(q)) break
                        sleepQuiet(1_000)
                    }
                    runCatching { control.stop() }
                    runCatching { killProcess(q) }
                    if (gephQueryProcess === q) gephQueryProcess = null
                    query = null
                    if (!gephActive(session, generation)) return@Thread
                    if (solved == null) {
                        failGeph(session, generation, "geph_registration_failed")
                        return@Thread
                    }
                    accountFile.writeText(solved)
                    session.addLine("Geph: free account created and saved on this phone.")
                    secret = solved
                }
                if (!gephActive(session, generation)) return@Thread

                val credSecret = secret
                session.addLine("Geph: starting tunnel…")
                if ((session.progress ?: 0) < 68) session.progress = 68
                val cacheDir = File(stateDir, "cache").apply { mkdirs() }
                val controlSock = File(stateDir, "ctl.sock")
                controlSock.delete()
                val mainCfg = File(stateDir, "config.json")
                mainCfg.writeText(
                    GephCore.buildConfig(
                        credentialSecret = credSecret,
                        controlSocket = controlSock.absolutePath,
                        cacheFile = File(cacheDir, "db-" + GephCore.cacheTag(credSecret)).absolutePath,
                        socks5 = "127.0.0.1:$port",
                        dryRun = false,
                    ).toString(2),
                )
                val process = GephCore.startProcess(context, File(libs, LIB_GEPH), mainCfg, stateDir)
                if (!gephActive(session, generation)) {
                    killProcess(process)
                    return@Thread
                }
                session.process = process
                startLogReader(session, process, "geph-main-log", gephProgress = true)
                val control = GephControl(controlSock.absolutePath)
                val connectDeadline = SystemClock.elapsedRealtime() + GEPH_CONNECT_TIMEOUT_MS
                var connected = false
                while (gephActive(session, generation) && SystemClock.elapsedRealtime() < connectDeadline) {
                    if (!processAlive(process)) break
                    val info = if (control.reachable()) {
                        runCatching { control.connInfo(3_000) }.getOrNull()
                    } else {
                        null
                    }
                    if (info?.connected == true) {
                        connected = true
                        break
                    }
                    sleepQuiet(450)
                }
                if (!gephActive(session, generation)) return@Thread
                if (!connected) {
                    failGeph(
                        session,
                        generation,
                        if (processAlive(process)) "geph_connect_timeout" else "geph_exited_early",
                    )
                    return@Thread
                }
                // Wait for the loopback SOCKS5 listener to accept before handing it to sing-box.
                var socks = false
                val socksDeadline = SystemClock.elapsedRealtime() + 15_000L
                while (gephActive(session, generation) && processAlive(process) &&
                    SystemClock.elapsedRealtime() < socksDeadline
                ) {
                    if (socksReady(port)) {
                        socks = true
                        break
                    }
                    sleepQuiet(250)
                }
                if (!gephActive(session, generation)) return@Thread
                if (!processAlive(process)) {
                    failGeph(session, generation, "geph_exited_early")
                    return@Thread
                }
                if (!socks) {
                    failGeph(session, generation, "geph_socks_not_ready")
                    return@Thread
                }
                // Prove the local proxy really carries data before declaring ready.
                session.progress = 95
                val probe = SocksProbe.waitForData(port, PROBE_WINDOW_MS) {
                    gephActive(session, generation) && processAlive(process)
                }
                if (!gephActive(session, generation)) return@Thread
                if (!processAlive(process)) {
                    failGeph(session, generation, "geph_exited_early")
                    return@Thread
                }
                if (!probe.ok) {
                    session.addLine("Geph: data check failed — ${probe.detail}")
                    failGeph(session, generation, "geph_data_probe_failed")
                    return@Thread
                }
                session.addLine("Geph: data path verified (${probe.detail}).")
                session.phase = "ready"
                session.progress = null
                session.readyAtMs = System.currentTimeMillis()
                while (gephActive(session, generation)) {
                    if (!processAlive(process)) {
                        session.error = "core_exited:" + (session.exitCode() ?: "?")
                        session.phase = "error"
                        cleanupHelpers()
                        return@Thread
                    }
                    sleepQuiet(1000)
                }
            } catch (e: Exception) {
                runCatching { query?.let { killProcess(it) } }
                if (gephQueryProcess === query) gephQueryProcess = null
                if (gephActive(session, generation)) {
                    session.addLine("Geph error: " + (e.message ?: e.javaClass.simpleName))
                    session.error = "geph_failed:" + (e.message ?: e.javaClass.simpleName)
                    session.phase = "error"
                    session.process?.let { killProcess(it) }
                    cleanupHelpers()
                }
            } finally {
                val q = query
                if (q != null) {
                    runCatching { killProcess(q) }
                    if (gephQueryProcess === q) gephQueryProcess = null
                }
            }
        }.apply {
            isDaemon = true
            name = "embedded-geph-watch"
            start()
        }
    }

    private fun failGeph(session: Session, generation: Long, code: String) {
        if (!gephActive(session, generation)) return
        session.error = code
        session.phase = "error"
        session.process?.let { killProcess(it) }
        cleanupHelpers()
    }

    // --- URnetwork lifecycle ------------------------------------------------

    private fun coreActive(session: Session, generation: Long): Boolean =
        !session.stopped && current === session && generation == opGeneration

    private fun failCore(session: Session, generation: Long, code: String) {
        if (!coreActive(session, generation)) return
        session.error = code
        session.phase = "error"
        session.process?.let { killProcess(it) }
        cleanupHelpers()
    }

    /**
     * Starts the URnetwork core (liburnetwork.so) as a local SOCKS5 proxy. The
     * instant account must already exist (created/restored through
     * UrnetworkCore after the user's consent); readiness needs the listener, at
     * least one connected provider in the window, and an answering SOCKS port.
     */
    private fun startUrnetworkWatcher(session: Session, generation: Long, port: Int, libs: File) {
        val context = appContext ?: return
        Thread {
            try {
                if (!UrnetworkCore.hasAccount(context)) {
                    failCore(session, generation, "urnetwork_no_account")
                    return@Thread
                }
                val bin = File(libs, LIB_URNETWORK)
                if (!bin.isFile) {
                    failCore(session, generation, "missing_urnetwork")
                    return@Thread
                }
                UrnetworkCore.ensureExecutable(bin)
                val runDir = UrnetworkCore.runDir(context)
                session.addLine("URnetwork: starting core…")
                session.progress = 6
                val model = Build.MODEL?.trim()?.takeIf { it.isNotEmpty() } ?: "Android"
                val cmd = mutableListOf(
                    bin.absolutePath,
                    "-state", runDir.absolutePath,
                    "-account", UrnetworkCore.accountFile(context).absolutePath,
                    "-socks", "127.0.0.1:$port",
                    "-desc", "SV VPN – $model",
                    "-memory", "64",
                    "-blocker",
                    "-control",
                    "-dns", UrnetworkCore.systemDns(context),
                )
                UrnetworkCore.cellularCountry(context)?.let { country ->
                    cmd.add("-country")
                    cmd.add(country)
                    session.addLine("URnetwork: requesting providers for the mobile network's country ($country).")
                }
                val pb = ProcessBuilder(cmd)
                    .directory(runDir)
                    .redirectErrorStream(true)
                pb.environment().apply {
                    put("TMPDIR", UrnetworkCore.tmpDir(context).absolutePath)
                    put("HOME", runDir.absolutePath)
                }
                val process = pb.start()
                if (!coreActive(session, generation)) {
                    UrnetworkCore.killHard(process)
                    return@Thread
                }
                session.process = process
                startUrnetworkLogReader(session, process)
                val deadline = SystemClock.elapsedRealtime() + URNETWORK_CONNECT_TIMEOUT_MS
                while (coreActive(session, generation)) {
                    if (!processAlive(process)) {
                        failCore(session, generation, urnetworkExitError(session, process))
                        return@Thread
                    }
                    val providersReady = session.urnetworkProviders > 0 ||
                        session.urnetworkWindowAdded > 0
                    if (session.urnetworkListening && providersReady && socksReady(port)) {
                        break
                    }
                    if (SystemClock.elapsedRealtime() >= deadline) {
                        failCore(session, generation, "urnetwork_timeout")
                        return@Thread
                    }
                    sleepQuiet(300)
                }
                if (!coreActive(session, generation)) return@Thread
                // Verify that the SOCKS proxy carries a real request before ready.
                session.progress = 95
                val probe = SocksProbe.waitForData(port, PROBE_WINDOW_MS) {
                    coreActive(session, generation) && processAlive(process)
                }
                if (!coreActive(session, generation)) return@Thread
                if (!processAlive(process)) {
                    failCore(session, generation, urnetworkExitError(session, process))
                    return@Thread
                }
                if (!probe.ok) {
                    session.addLine("URnetwork: data check failed — ${probe.detail}")
                    failCore(session, generation, "urnetwork_data_probe_failed")
                    return@Thread
                }
                session.addLine("URnetwork: data path verified (${probe.detail}).")
                session.phase = "ready"
                session.progress = null
                session.readyAtMs = System.currentTimeMillis()
                session.addLine("URnetwork: tunnel is ready.")
                while (coreActive(session, generation)) {
                    if (!processAlive(process)) {
                        session.addLine("URnetwork: core exited (${session.exitCode() ?: "?"})")
                        session.error = urnetworkExitError(session, process)
                        session.phase = "error"
                        cleanupHelpers()
                        return@Thread
                    }
                    sleepQuiet(1000)
                }
            } catch (e: Exception) {
                if (coreActive(session, generation)) {
                    session.addLine("URnetwork error: " + (e.message ?: e.javaClass.simpleName))
                    session.error = "urnetwork_failed:" + (e.message ?: e.javaClass.simpleName)
                    session.phase = "error"
                    session.process?.let { killProcess(it) }
                    cleanupHelpers()
                }
            }
        }.apply {
            isDaemon = true
            name = "embedded-urnetwork-watch"
            start()
        }
    }

    private fun urnetworkExitError(session: Session, process: Process): String {
        val code = runCatching { process.exitValue() }.getOrNull() ?: session.exitCode() ?: -1
        return when (code) {
            UrnetworkCore.EXIT_NO_ACCOUNT -> "urnetwork_no_account"
            UrnetworkCore.EXIT_REFUSED ->
                "urnetwork_refused:" + (session.urnetworkRefusedWhy ?: "refused")
            UrnetworkCore.EXIT_LOGGED_OUT -> "urnetwork_logged_out"
            else -> {
                val err = session.urnetworkErrorText?.trim()?.takeIf { it.isNotEmpty() }
                if (err != null) {
                    "urnetwork_failed:" + err.take(MAX_LOG_LINE_CHARS)
                } else {
                    "urnetwork_failed:core_exited:$code"
                }
            }
        }
    }

    private fun startUrnetworkLogReader(session: Session, process: Process) {
        Thread {
            try {
                process.inputStream.bufferedReader(Charsets.UTF_8).useLines { lines ->
                    lines.forEach { raw ->
                        val line = raw.trim()
                        if (!line.startsWith("[ur] ")) return@forEach
                        val payload = line.removePrefix("[ur] ")
                        when {
                            payload.startsWith("listening") -> {
                                session.urnetworkListening = true
                                if ((session.progress ?: 0) < 20) session.progress = 20
                                session.addLine("URnetwork: local SOCKS listener ready; waiting for providers…")
                            }
                            payload.startsWith("error ") -> {
                                val text = payload.removePrefix("error ").trim()
                                if (text.isNotEmpty()) {
                                    session.urnetworkErrorText = text
                                    session.addLine("URnetwork error: $text")
                                }
                            }
                            payload.startsWith("ev ") -> {
                                val json = runCatching {
                                    JSONObject(payload.removePrefix("ev "))
                                }.getOrNull() ?: return@forEach
                                handleUrnetworkEvent(session, json)
                            }
                        }
                    }
                }
            } catch (_: Exception) {
            }
        }.apply {
            isDaemon = true
            name = "embedded-urnetwork-log"
            start()
        }
    }

    private fun handleUrnetworkEvent(session: Session, json: JSONObject) {
        when (json.optString("t")) {
            "stage" -> {
                val stage = json.optString("s")
                val pct = when (stage) {
                    "start" -> 8
                    "register" -> 14
                    "registered" -> 34
                    "device" -> 42
                    "connect" -> 50
                    else -> 0
                }
                if (pct > (session.progress ?: 0)) session.progress = pct
                val text = when (stage) {
                    "start" -> "URnetwork: starting…"
                    "register" -> "URnetwork: registering this phone in the account…"
                    "registered" -> "URnetwork: phone registered; preparing the device…"
                    "account-switch" -> "URnetwork: switching to the restored account…"
                    "device" -> "URnetwork: device ready; connecting to providers…"
                    "connect" -> "URnetwork: looking for providers…"
                    else -> if (stage.isBlank()) null else "URnetwork: stage $stage"
                }
                if (text != null) session.addLine(text)
            }
            "window" -> {
                val added = json.optInt("added", 0)
                val target = json.optInt("target", 0)
                val stall = json.optString("stall")
                val failed = json.optBoolean("failed", false)
                val previous = session.urnetworkWindowAdded
                if (added > 0) session.urnetworkWindowAdded = added
                if (added != previous) {
                    if (added > 0) {
                        val total = if (target > 0) "/$target" else ""
                        session.addLine("URnetwork: $added$total providers added")
                        if (target > 0) {
                            val pct = 55 + (25.0 * added / target).toInt().coerceIn(0, 25)
                            if (pct > (session.progress ?: 0)) session.progress = pct
                        }
                    } else if (stall.isNotBlank() || failed) {
                        val why = if (stall.isNotBlank()) " (stall: ${stall.take(80)})" else ""
                        session.addLine("URnetwork: no providers yet$why")
                    }
                }
            }
            "providers" -> {
                val n = json.optInt("n", 0)
                val previous = session.urnetworkProviders
                session.urnetworkProviders = n
                if (n != previous && n > 0) {
                    val parts = mutableListOf<String>()
                    val countries = json.optJSONArray("countries")
                    if (countries != null) {
                        for (i in 0 until minOf(countries.length(), 4)) {
                            val c = countries.optJSONObject(i) ?: continue
                            val cc = c.optString("cc").uppercase().ifBlank { "?" }
                            val cn = c.optInt("n", 0)
                            if (cn > 0) parts.add("$cc $cn")
                        }
                    }
                    val where = if (parts.isEmpty()) "" else " (" + parts.joinToString(", ") + ")"
                    val plural = if (n == 1) "provider" else "providers"
                    session.addLine("URnetwork: $n connected $plural$where")
                    val pct = 80 + (n / 20).coerceAtMost(14)
                    if (pct > (session.progress ?: 0)) session.progress = pct
                }
            }
            "refused" -> {
                val why = json.optString("why").ifBlank { "refused" }
                session.urnetworkRefusedWhy = why
                val message = json.optString("message").trim()
                session.addLine(
                    "URnetwork: refused ($why)" + if (message.isEmpty()) "" else ": $message",
                )
            }
            "logout" -> {
                val cause = json.optString("cause").trim()
                session.addLine(
                    "URnetwork: sign-in refused" + if (cause.isEmpty()) "" else " ($cause)",
                )
            }
            "limit" -> {
                if (json.optBoolean("exceeded", false) && !session.urnetworkLimitLogged) {
                    session.urnetworkLimitLogged = true
                    session.addLine("URnetwork: account device limit reached; holding for now")
                }
            }
            "contract" -> {
                if (json.optBoolean("insufficient", false) && !session.urnetworkContractLogged) {
                    session.urnetworkContractLogged = true
                    session.addLine("URnetwork: the account's data balance is used up for now")
                }
            }
        }
    }

    // --- Lantern lifecycle --------------------------------------------------

    /**
     * Starts the Lantern core (liblantern.so) as a mixed SOCKS5/HTTP proxy.
     * Radiance creates a free instant account by itself. Readiness requires
     * its `listening` and `proxy ok` contract lines (a TLS handshake through
     * the local proxy) plus an answering SOCKS5 greeting.
     */
    private fun startLanternWatcher(session: Session, generation: Long, port: Int, libs: File) {
        val context = appContext ?: return
        Thread {
            try {
                val bin = File(libs, LIB_LANTERN)
                if (!bin.isFile) {
                    failCore(session, generation, "missing_lantern")
                    return@Thread
                }
                session.addLine("Lantern: starting core…")
                session.progress = 5
                val profile = LanternCore.profileDir(context)
                val process = LanternCore.startProcess(context, bin, port, profile)
                if (!coreActive(session, generation)) {
                    UrnetworkCore.killHard(process)
                    return@Thread
                }
                session.process = process
                startLanternLogReader(session, process)
                val deadline = SystemClock.elapsedRealtime() + LANTERN_CONNECT_TIMEOUT_MS
                while (coreActive(session, generation)) {
                    if (!processAlive(process)) {
                        failCore(session, generation, lanternExitError(session, process))
                        return@Thread
                    }
                    if (session.lanternListening && session.lanternProxyOk && socksReady(port)) {
                        break
                    }
                    if (SystemClock.elapsedRealtime() >= deadline) {
                        failCore(session, generation, "lantern_timeout")
                        return@Thread
                    }
                    sleepQuiet(300)
                }
                if (!coreActive(session, generation)) return@Thread
                session.phase = "ready"
                session.progress = null
                session.readyAtMs = System.currentTimeMillis()
                session.addLine("Lantern: tunnel is ready.")
                while (coreActive(session, generation)) {
                    if (!processAlive(process)) {
                        session.addLine("Lantern: core exited (${session.exitCode() ?: "?"})")
                        session.error = lanternExitError(session, process)
                        session.phase = "error"
                        cleanupHelpers()
                        return@Thread
                    }
                    sleepQuiet(1000)
                }
            } catch (e: Exception) {
                if (coreActive(session, generation)) {
                    session.addLine("Lantern error: " + (e.message ?: e.javaClass.simpleName))
                    session.error = "lantern_failed:" + (e.message ?: e.javaClass.simpleName)
                    session.phase = "error"
                    session.process?.let { killProcess(it) }
                    cleanupHelpers()
                }
            }
        }.apply {
            isDaemon = true
            name = "embedded-lantern-watch"
            start()
        }
    }

    private fun lanternExitError(session: Session, process: Process): String {
        if (session.lanternExhausted) return "lantern_exhausted"
        val err = session.lanternErrorText?.trim()?.takeIf { it.isNotEmpty() }
        if (err != null) return "lantern_failed:" + err.take(MAX_LOG_LINE_CHARS)
        val code = runCatching { process.exitValue() }.getOrNull() ?: session.exitCode() ?: -1
        return "lantern_failed:core_exited:$code"
    }

    private fun startLanternLogReader(session: Session, process: Process) {
        Thread {
            try {
                process.inputStream.bufferedReader(Charsets.UTF_8).useLines { lines ->
                    lines.forEach { raw ->
                        val match = LANTERN_LINE_RE.find(raw.trim()) ?: return@forEach
                        val ev = match.groupValues[1].trim()
                        if (ev.isNotEmpty()) handleLanternEvent(session, ev)
                    }
                }
            } catch (_: Exception) {
            }
        }.apply {
            isDaemon = true
            name = "embedded-lantern-log"
            start()
        }
    }

    private fun handleLanternEvent(session: Session, ev: String) {
        when {
            ev == "listening" -> {
                session.lanternListening = true
                if ((session.progress ?: 0) < 30) session.progress = 30
                session.addLine("Lantern: proxy listener ready; verifying data path…")
            }
            ev == "proxy ok" -> {
                session.lanternProxyOk = true
                if ((session.progress ?: 0) < 95) session.progress = 95
                session.addLine("Lantern: proxy verified (data path works).")
            }
            ev.startsWith("config cached") || ev.startsWith("config fetched") -> {
                val servers = LANTERN_SERVERS_RE.find(ev)?.groupValues?.getOrNull(1)
                    ?.toIntOrNull() ?: 0
                val key = ev.substringBefore(" servers=")
                if (key != session.lanternConfigKey) {
                    session.lanternConfigKey = key
                    session.addLine("Lantern: $ev")
                }
                if (servers > 0 && (session.progress ?: 0) < 20) session.progress = 20
            }
            ev.startsWith("exit ") -> {
                val label = ev.removePrefix("exit ")
                    .split('|')
                    .map { it.trim() }
                    .filter { it.isNotEmpty() }
                    .joinToString(", ")
                if (label.isNotEmpty()) session.addLine("Lantern: exit server $label")
            }
            ev == "exhausted" -> {
                session.lanternExhausted = true
                session.lanternProxyOk = false
                session.addLine("Lantern: every server on the list failed.")
            }
            ev.startsWith("error ") -> {
                val text = ev.removePrefix("error ").trim()
                if (text.isNotEmpty()) {
                    session.lanternErrorText = text
                    session.addLine("Lantern error: $text")
                }
            }
        }
    }

    // --- session plumbing ---------------------------------------------------

    private class Session(
        val kind: String,
        @Volatile var process: Process?,
        @Volatile var port: Int,
        val dir: File,
    ) {
        val logs = ArrayDeque<String>()

        @Volatile var phase: String = "starting"
        @Volatile var error: String? = null
        @Volatile var progress: Int? = null
        @Volatile var readyAtMs: Long = 0L
        @Volatile var stopped: Boolean = false
        @Volatile var lockLogProgress: Boolean = false
        val stage = AetherStageTracker()
        @Volatile var readyMarkerSeen: Boolean = false
        @Volatile var sawPanic: Boolean = false
        val probeFailures = HashMap<String, Int>()
        @Volatile var probeFailureTotal: Int = 0
        @Volatile var urnetworkListening: Boolean = false
        @Volatile var urnetworkProviders: Int = 0
        @Volatile var urnetworkWindowAdded: Int = 0
        @Volatile var urnetworkRefusedWhy: String? = null
        @Volatile var urnetworkErrorText: String? = null
        @Volatile var urnetworkLimitLogged: Boolean = false
        @Volatile var urnetworkContractLogged: Boolean = false
        @Volatile var lanternListening: Boolean = false
        @Volatile var lanternProxyOk: Boolean = false
        @Volatile var lanternExhausted: Boolean = false
        @Volatile var lanternErrorText: String? = null
        @Volatile var lanternConfigKey: String = ""

        fun addLine(raw: String) {
            val line = sanitize(raw)
            if (line.isEmpty()) return
            synchronized(logs) {
                if (logs.size >= MAX_LOG_LINES) logs.removeFirst()
                logs.addLast(line)
            }
            if (lockLogProgress) return
            PERCENT_RE.findAll(line).lastOrNull()?.groupValues?.getOrNull(1)?.toIntOrNull()
                ?.let { value ->
                    if (value in 0..100) progress = value
                }
        }

        fun logSnapshot(): List<String> = synchronized(logs) { logs.toList() }

        fun lastLog(): String = logSnapshot().lastOrNull() ?: ""

        fun exitCode(): Int? = try {
            process?.exitValue()
        } catch (_: IllegalThreadStateException) {
            null
        } catch (_: Exception) {
            null
        }
    }

    private fun startLogReader(
        session: Session,
        process: Process,
        threadName: String = "embedded-${session.kind}-log",
        gephProgress: Boolean = false,
    ) {
        Thread {
            try {
                process.inputStream.bufferedReader().use { reader ->
                    reader.forEachLine { line ->
                        if (gephProgress) {
                            val lower = line.lowercase()
                            val pct = when {
                                "tunnel open" in lower || "session established" in lower -> 95
                                "opening tunnel" in lower -> 88
                                "exit route obtained" in lower -> 80
                                else -> 0
                            }
                            if (pct > 0 && (session.progress ?: 0) < pct) session.progress = pct
                        }
                        session.addLine(line)
                    }
                }
            } catch (_: Exception) {
            }
        }.apply {
            isDaemon = true
            name = threadName
            start()
        }
    }

    private fun socksReady(port: Int): Boolean = SocksProbe.socksGreeting(port, 600)

    private fun processAlive(process: Process): Boolean =
        try {
            process.exitValue()
            false
        } catch (_: IllegalThreadStateException) {
            true
        } catch (_: Exception) {
            true
        }

    private fun killProcess(process: Process) {
        try {
            if (!processAlive(process)) return
            runCatching { process.destroy() }
            val gracefulDeadline = System.currentTimeMillis() + 1200
            while (processAlive(process) && System.currentTimeMillis() < gracefulDeadline) {
                sleepQuiet(40)
            }
            if (processAlive(process)) {
                if (Build.VERSION.SDK_INT >= 26) {
                    // destroyForcibly is API 26+; minSdk is 24.
                    runCatching {
                        Process::class.java.getMethod("destroyForcibly").invoke(process)
                    }
                } else {
                    runCatching { process.destroy() }
                }
                val forcedDeadline = System.currentTimeMillis() + 800
                while (processAlive(process) && System.currentTimeMillis() < forcedDeadline) {
                    sleepQuiet(40)
                }
            }
        } catch (_: Exception) {
        }
    }

    private fun sleepQuiet(ms: Long) {
        try {
            Thread.sleep(ms)
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        }
    }

    private fun sanitize(raw: String): String {
        val noAnsi = ANSI_RE.replace(raw, "")
        val builder = StringBuilder(noAnsi.length)
        for (ch in noAnsi) {
            if (ch == '\t' || ch.code >= 32) builder.append(ch)
        }
        val trimmed = builder.toString().trim()
        return if (trimmed.length > MAX_LOG_LINE_CHARS) {
            trimmed.substring(0, MAX_LOG_LINE_CHARS)
        } else {
            trimmed
        }
    }
}

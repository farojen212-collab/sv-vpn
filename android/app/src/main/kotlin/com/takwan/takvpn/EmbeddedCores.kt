package com.takwan.takvpn

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import org.json.JSONObject
import java.io.File
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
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

    private val KINDS = setOf("warp", "psiphon", "tor", "geph", "urnetwork", "lantern")
    private val SUPPORTED_ABIS = setOf("arm64-v8a", "armeabi-v7a", "x86_64")
    private val PERCENT_RE = Regex("""(?<!\d)(\d{1,3})\s*%""")
    private val ANSI_RE = Regex("""\u001B\[[0-9;?]*[ -/]*[@-~]""")
    private val LANTERN_LINE_RE = Regex("""^\[lantern]\s*(.*)$""")
    private val LANTERN_SERVERS_RE = Regex("""servers=(\d+)""")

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
    fun start(kind: String, reply: (Map<String, Any?>) -> Unit) {
        worker.execute {
            val result = try {
                startInternal(kind)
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

    private fun startInternal(kind: String): Map<String, Any?> {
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

        val bin = File(libs, LIB_AETHER)
        try {
            if (!bin.canExecute()) bin.setExecutable(true, false)
        } catch (_: Exception) {
        }

        val configPath = File(stateDir, "aether.toml").absolutePath
        val args = buildArgs(kind, port, configPath, libs.absolutePath)

        val processBuilder = ProcessBuilder(listOf(bin.absolutePath) + args)
            .directory(stateDir)
            .redirectErrorStream(true)
        val env = processBuilder.environment()
        val proxyVars = setOf(
            "HTTP_PROXY",
            "HTTPS_PROXY",
            "ALL_PROXY",
            "SOCKS_PROXY",
            "NO_PROXY",
            "RUST_LOG",
        )
        env.keys
            .filter { key ->
                val upper = key.uppercase()
                upper.startsWith("AETHER_") || upper in proxyVars
            }
            .forEach { env.remove(it) }
        // Android has no writable /tmp; Rust's temp_dir honours TMPDIR.
        env["TMPDIR"] = context.cacheDir.absolutePath

        val process = try {
            processBuilder.start()
        } catch (e: Exception) {
            return mapOf(
                "ok" to false,
                "phase" to "error",
                "error" to "spawn_failed",
                "logs" to listOfNotNull(e.message?.take(MAX_LOG_LINE_CHARS)),
            )
        }

        val session = Session(kind, process, port, stateDir)
        current = session
        startLogReader(session, process)
        startWatcher(session, generation)
        return mapOf("ok" to true) + status()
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

    private fun buildArgs(kind: String, port: Int, configPath: String, nativeLibDir: String): List<String> {
        val bind = "127.0.0.1:$port"
        return when (kind) {
            "warp" -> listOf(
                "--bind", bind,
                "--config", configPath,
                "--scan", "balanced",
                "--ip", "v4",
                "--protocol", "masque",
                "--h3",
                "--keepalive", "5",
            )
            "psiphon" -> listOf(
                "--bind", bind,
                "--config", configPath,
                "--psiphon-only",
                "--native-lib-dir", nativeLibDir,
            )
            else -> listOf(
                "--bind", bind,
                "--config", configPath,
                "--tor-only",
                "--native-lib-dir", nativeLibDir,
            )
        }
    }

    private fun freePort(): Int = ServerSocket(0).use { it.localPort }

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
                val cmd = listOf(
                    bin.absolutePath,
                    "-state", runDir.absolutePath,
                    "-account", UrnetworkCore.accountFile(context).absolutePath,
                    "-socks", "127.0.0.1:$port",
                    "-desc", "SV VPN",
                    "-memory", "64",
                    "-blocker",
                    "-control",
                    "-dns", UrnetworkCore.systemDns(context),
                )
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
        val port: Int,
        val dir: File,
    ) {
        val logs = ArrayDeque<String>()

        @Volatile var phase: String = "starting"
        @Volatile var error: String? = null
        @Volatile var progress: Int? = null
        @Volatile var readyAtMs: Long = 0L
        @Volatile var stopped: Boolean = false
        @Volatile var lockLogProgress: Boolean = false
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

    private fun startWatcher(session: Session, generation: Long) {
        Thread {
            val timeoutMs = when (session.kind) {
                "psiphon" -> 180_000L
                else -> 300_000L
            }
            val deadline = System.currentTimeMillis() + timeoutMs
            while (!session.stopped && current === session && generation == opGeneration) {
                val process = session.process
                if (process == null || !processAlive(process)) {
                    session.error = "core_exited:" + (session.exitCode() ?: "?")
                    session.phase = "error"
                    cleanupHelpers()
                    return@Thread
                }
                if (socksReady(session.port)) {
                    session.phase = "ready"
                    session.progress = null
                    session.readyAtMs = System.currentTimeMillis()
                    break
                }
                if (System.currentTimeMillis() >= deadline) {
                    session.error = "timeout"
                    session.phase = "error"
                    killProcess(process)
                    sleepQuiet(220)
                    cleanupHelpers()
                    return@Thread
                }
                sleepQuiet(350)
            }
            // Readiness reached: keep an eye on the child until it stops.
            while (!session.stopped && current === session && generation == opGeneration) {
                val process = session.process
                if (process == null || !processAlive(process)) {
                    session.error = "core_exited:" + (session.exitCode() ?: "?")
                    session.phase = "error"
                    cleanupHelpers()
                    return@Thread
                }
                sleepQuiet(1000)
            }
        }.apply {
            isDaemon = true
            name = "embedded-${session.kind}-watch"
            start()
        }
    }

    private fun socksReady(port: Int): Boolean {
        return try {
            Socket().use { socket ->
                socket.connect(InetSocketAddress("127.0.0.1", port), 500)
                socket.soTimeout = 600
                val out = socket.getOutputStream()
                out.write(byteArrayOf(5, 1, 0))
                out.flush()
                val reply = ByteArray(2)
                var read = 0
                while (read < 2) {
                    val n = socket.getInputStream().read(reply, read, 2 - read)
                    if (n < 0) break
                    read += n
                }
                read == 2 && reply[0] == 5.toByte() && reply[1] == 0.toByte()
            }
        } catch (_: Exception) {
            false
        }
    }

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

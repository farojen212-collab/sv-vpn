package com.takwan.takvpn

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import java.io.File
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.ArrayDeque
import java.util.concurrent.Executors

/**
 * Runs the bundled open-source cores from Aether v2.5.0 as child processes
 * and exposes each one as a loopback SOCKS5 proxy that sing-box dials:
 *
 *  - warp:    Aether -> Cloudflare WARP (MASQUE / HTTP/3)
 *  - psiphon: Aether --psiphon-only -> psiphon-tunnel-core (libpsiphon.so)
 *  - tor:     Aether --tor-only -> Arti + lyrebird pluggable transports
 *
 * The executables live in the app's private nativeLibraryDir as
 * libaether.so / libpsiphon.so / liblyrebird.so (extracted by Android from
 * the APK at install time). The proxy port only starts accepting connections
 * once the core has validated a path out, so a successful SOCKS5 greeting is
 * a real readiness signal.
 *
 * Everything here is intentionally independent of Flutter; MainActivity maps
 * the methods onto the existing "com.takwan.takvpn/native" method channel.
 */
object EmbeddedCores {
    private const val LIB_AETHER = "libaether.so"
    private const val LIB_PSIPHON = "libpsiphon.so"
    private const val LIB_LYREBIRD = "liblyrebird.so"
    private const val MAX_LOG_LINES = 120
    private const val MAX_LOG_LINE_CHARS = 320

    private val KINDS = setOf("warp", "psiphon", "tor")
    private val SUPPORTED_ABIS = setOf("arm64-v8a", "armeabi-v7a", "x86_64")
    private val PERCENT_RE = Regex("""(?<!\d)(\d{1,3})\s*%""")
    private val ANSI_RE = Regex("""\u001B\[[0-9;?]*[ -/]*[@-~]""")

    private val mainHandler = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "embedded-cores").apply { isDaemon = true }
    }

    @Volatile private var appContext: Context? = null
    @Volatile private var current: Session? = null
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
        val bin = File(libs, LIB_AETHER)
        try {
            if (!bin.canExecute()) bin.setExecutable(true, false)
        } catch (_: Exception) {
        }

        val stateDir = File(context.filesDir, "embedded/$kind").apply { mkdirs() }
        val port = freePort()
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
        startLogReader(session)
        startWatcher(session, generation)
        return mapOf("ok" to true) + status()
    }

    private fun stopInternal() {
        val session = current
        if (session != null) {
            current = null
            session.stopped = true
            session.phase = "idle"
            killProcess(session.process)
            // Give pluggable-transport / psiphon helpers a moment to notice the
            // closed pipes before cleaning them up.
            sleepQuiet(220)
        }
        // No new session can be spawned while stopInternal runs (the worker is
        // single-threaded), so it is safe to also remove an orphaned aether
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
                    val orphanAether = includeAether && cmdline.contains(LIB_AETHER)
                    if (helper || orphanAether) {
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

    // --- session plumbing ---------------------------------------------------

    private class Session(
        val kind: String,
        val process: Process,
        val port: Int,
        val dir: File,
    ) {
        val logs = ArrayDeque<String>()

        @Volatile var phase: String = "starting"
        @Volatile var error: String? = null
        @Volatile var progress: Int? = null
        @Volatile var readyAtMs: Long = 0L
        @Volatile var stopped: Boolean = false

        fun addLine(raw: String) {
            val line = sanitize(raw)
            if (line.isEmpty()) return
            synchronized(logs) {
                if (logs.size >= MAX_LOG_LINES) logs.removeFirst()
                logs.addLast(line)
            }
            PERCENT_RE.findAll(line).lastOrNull()?.groupValues?.getOrNull(1)?.toIntOrNull()
                ?.let { value ->
                    if (value in 0..100) progress = value
                }
        }

        fun logSnapshot(): List<String> = synchronized(logs) { logs.toList() }

        fun lastLog(): String = logSnapshot().lastOrNull() ?: ""

        fun alive(): Boolean = processAlive(process)

        fun exitCode(): Int? = try {
            process.exitValue()
        } catch (_: IllegalThreadStateException) {
            null
        } catch (_: Exception) {
            null
        }
    }

    private fun startLogReader(session: Session) {
        Thread {
            try {
                session.process.inputStream.bufferedReader().use { reader ->
                    reader.forEachLine { line -> session.addLine(line) }
                }
            } catch (_: Exception) {
            }
        }.apply {
            isDaemon = true
            name = "embedded-${session.kind}-log"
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
                if (!session.alive()) {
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
                    killProcess(session.process)
                    sleepQuiet(220)
                    cleanupHelpers()
                    return@Thread
                }
                sleepQuiet(350)
            }
            // Readiness reached: keep an eye on the child until it stops.
            while (!session.stopped && current === session && generation == opGeneration) {
                if (!session.alive()) {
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

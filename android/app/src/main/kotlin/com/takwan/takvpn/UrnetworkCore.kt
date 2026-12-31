package com.takwan.takvpn

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.SystemClock
import android.telephony.TelephonyManager
import android.util.Base64
import org.json.JSONObject
import java.io.BufferedReader
import java.io.File
import java.io.InputStreamReader
import java.net.Inet4Address
import java.net.Inet6Address

/**
 * Minimal URnetwork child-process bridge for SV VPN.
 *
 * The core binary (`liburnetwork.so`) wraps URnetwork's own SDK
 * (github.com/urnetwork/sdk, MPL-2.0, © BringYour, Inc.). The Go wrapper is
 * adapted from MLM VPN's urnetwork-core
 * (https://github.com/mlmvpn/mlmvpn_android, GPL-3.0; original developer:
 * mlmvpn); see android/app/src/main/go/urnetwork-core/README.md.
 *
 * The account is an instant free URnetwork account: `-create` is run only after
 * the user accepts URnetwork's terms in the UI, and the recovery phrase it
 * prints is kept in the app's private SharedPreferences so it can be shown to
 * the user and used to sign in again. The network token is kept in the app's
 * private files (`files/urnetwork/account/jwt`).
 */
internal object UrnetworkCore {
    const val LIB_URNETWORK = "liburnetwork.so"
    const val EXIT_NO_ACCOUNT = 2
    const val EXIT_REFUSED = 3
    const val EXIT_LOGGED_OUT = 4

    private const val PREFS = "takvpn_urnetwork"
    private const val KEY_SEED = "seed"

    fun accountFile(context: Context): File =
        File(context.applicationContext.filesDir, "urnetwork/account/jwt")

    fun apiStateDir(context: Context): File =
        File(context.applicationContext.filesDir, "urnetwork/api").apply { mkdirs() }

    fun runDir(context: Context): File =
        File(context.applicationContext.filesDir, "urnetwork/tile").apply { mkdirs() }

    fun tmpDir(context: Context): File =
        File(context.applicationContext.cacheDir, "urnetwork-tmp").apply { mkdirs() }

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun hasAccount(context: Context): Boolean {
        val file = accountFile(context)
        return file.isFile && file.length() > 0
    }

    fun seed(context: Context): String? =
        prefs(context).getString(KEY_SEED, null)?.trim()?.takeIf { it.isNotEmpty() }

    fun accountName(context: Context): String? {
        val token = runCatching { accountFile(context).readText().trim() }.getOrNull()
        if (token.isNullOrEmpty()) return null
        return runCatching {
            val parts = token.split('.')
            if (parts.size < 2) return@runCatching null
            val payload = Base64.decode(
                parts[1],
                Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING,
            )
            JSONObject(String(payload, Charsets.UTF_8))
                .optString("network_name", "")
                .takeIf { it.isNotBlank() }
        }.getOrNull()
    }

    fun accountInfo(context: Context): Map<String, Any?> = mapOf(
        "hasAccount" to hasAccount(context),
        "name" to accountName(context),
        "seedAvailable" to (seed(context) != null),
    )

    /**
     * The mobile network's country code (lowercase ISO-3166 alpha-2) when this
     * phone is actually on mobile data, including while a VPN is active on top
     * of mobile data; null on Wi-Fi-only/ethernet connections. URnetwork's SDK
     * uses it to pick the fronting list for the local carrier.
     */
    fun cellularCountry(context: Context): String? = runCatching {
        val app = context.applicationContext
        val cm = app.getSystemService(ConnectivityManager::class.java)
        val active = cm?.activeNetwork
        val activeCaps = active?.let { cm.getNetworkCapabilities(it) }
        val hasCell = { caps: NetworkCapabilities? ->
            caps?.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) == true
        }
        var cellular = hasCell(activeCaps)
        if (!cellular && activeCaps?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true) {
            // A VPN hides the underlying network in activeNetwork; inspect all
            // networks to see whether that VPN is running over mobile data.
            runCatching {
                cm.allNetworks.forEach { network ->
                    val caps = cm.getNetworkCapabilities(network)
                    if (caps != null &&
                        !caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) &&
                        hasCell(caps)
                    ) {
                        cellular = true
                    }
                }
            }
        }
        if (!cellular) return@runCatching null
        val tm = app.getSystemService(TelephonyManager::class.java)
        val iso = tm?.networkCountryIso?.trim()?.lowercase().orEmpty()
        if (iso.length == 2 && iso.all { it in 'a'..'z' }) iso else null
    }.getOrNull()

    /** Creates the instant free account. Call only after the user accepted URnetwork's terms. */
    fun createAccount(context: Context): Map<String, Any?> {
        if (hasAccount(context)) {
            return mapOf(
                "ok" to false,
                "error" to "حساب URnetwork از قبل روی این گوشی هست.",
            )
        }
        val out = runOnce(
            context,
            listOf("-create"),
            stdin = null,
            timeoutS = 115,
        )
        if (out.code != 0 || !hasAccount(context)) {
            val message = out.error?.let { readable(it) } ?: "ساخت حساب URnetwork کامل نشد."
            return mapOf("ok" to false, "error" to message)
        }
        val seedPhrase = out.lines
            .firstOrNull { it.startsWith("seed ") }
            ?.removePrefix("seed ")
            ?.trim()
            .orEmpty()
        if (seedPhrase.isNotEmpty()) {
            prefs(context).edit().putString(KEY_SEED, seedPhrase).apply()
        }
        val name = out.lines
            .firstOrNull { it.startsWith("account ") }
            ?.removePrefix("account ")
            ?.trim()
            ?.takeIf { it.isNotEmpty() }
            ?: accountName(context)
            ?: ""
        return mapOf(
            "ok" to true,
            "name" to name,
            "seed" to seedPhrase,
        )
    }

    /** Signs in with the recovery phrase of an account made before. */
    fun restoreAccount(context: Context, phrase: String): Map<String, Any?> {
        val cleaned = phrase.trim()
        if (cleaned.isEmpty()) {
            return mapOf("ok" to false, "error" to "عبارت بازیابی خالی است.")
        }
        val out = runOnce(
            context,
            listOf("-restore"),
            stdin = cleaned,
            timeoutS = 115,
        )
        if (out.code != 0 || !hasAccount(context)) {
            val message = out.error?.let { readable(it) } ?: "ورود با عبارت بازیابی کامل نشد."
            return mapOf("ok" to false, "error" to message)
        }
        prefs(context).edit().putString(KEY_SEED, cleaned).apply()
        val name = out.lines
            .firstOrNull { it.startsWith("account ") }
            ?.removePrefix("account ")
            ?.trim()
            ?.takeIf { it.isNotEmpty() }
            ?: accountName(context)
            ?: ""
        return mapOf("ok" to true, "name" to name)
    }

    private class Once(val code: Int, val lines: List<String>, val error: String?)

    private fun runOnce(
        context: Context,
        args: List<String>,
        stdin: String?,
        timeoutS: Long,
    ): Once {
        val dir = apiStateDir(context)
        val lines = ArrayList<String>()
        var error: String? = null
        var process: Process? = null
        try {
            val bin = File(context.applicationInfo.nativeLibraryDir, LIB_URNETWORK)
            if (!bin.isFile) {
                return Once(-1, emptyList(), "core_missing")
            }
            ensureExecutable(bin)
            val cmd = mutableListOf(
                bin.absolutePath,
                "-state", dir.absolutePath,
                "-account", accountFile(context).absolutePath,
                "-dns", systemDns(context),
            )
            cmd.addAll(args)
            val pb = ProcessBuilder(cmd)
                .directory(dir)
                .redirectErrorStream(true)
            pb.environment().apply {
                put("TMPDIR", tmpDir(context).absolutePath)
                put("HOME", dir.absolutePath)
            }
            val p = pb.start()
            process = p
            try {
                p.outputStream.use { out ->
                    if (stdin != null) {
                        out.write((stdin + "\n").toByteArray(Charsets.UTF_8))
                        out.flush()
                    }
                }
            } catch (_: Exception) {
            }
            val reader = Thread {
                runCatching {
                    BufferedReader(InputStreamReader(p.inputStream, Charsets.UTF_8)).useLines { all ->
                        all.forEach { raw ->
                            val line = raw.trim()
                            if (!line.startsWith("[ur] ")) return@forEach
                            val payload = line.removePrefix("[ur] ")
                            synchronized(lines) { lines.add(payload) }
                            if (payload.startsWith("error ")) {
                                error = payload.removePrefix("error ")
                            }
                        }
                    }
                }
            }.apply {
                isDaemon = true
                name = "urnetwork-account-log"
                start()
            }
            val deadline = SystemClock.elapsedRealtime() + timeoutS * 1000L
            var code = -1
            var finished = false
            while (SystemClock.elapsedRealtime() < deadline) {
                try {
                    code = p.exitValue()
                    finished = true
                    break
                } catch (_: IllegalThreadStateException) {
                    sleepQuiet(100)
                }
            }
            if (!finished) {
                killHard(p)
                reader.join(1500)
                return Once(-1, synchronized(lines) { lines.toList() }, "no answer from URnetwork in ${timeoutS}s")
            }
            reader.join(2000)
            return Once(code, synchronized(lines) { lines.toList() }, error)
        } catch (e: Exception) {
            process?.let { killHard(it) }
            return Once(-1, synchronized(lines) { lines.toList() }, e.message ?: e.javaClass.simpleName)
        }
    }

    /** The core's own words for a failure, in Persian where they are known. */
    fun readable(error: String): String {
        val e = error.lowercase()
        return when {
            e == "core_missing" -> "هستهٔ URnetwork در این نسخه از برنامه پیدا نشد."
            e.contains("no account") -> "حساب URnetwork روی این گوشی نیست."
            e.startsWith("auth") || e.contains("401") || e.contains("403") ->
                "URnetwork ورود این حساب را دیگر نمی‌پذیرد؛ با عبارت بازیابی دوباره وارد شو."
            e.contains("client_limit") -> "حساب URnetwork به سقف تعداد دستگاه‌هایش رسیده است."
            e.contains("upgrade_required") -> "طرح رایگان این حساب URnetwork اجازهٔ دستگاه دیگری نمی‌دهد."
            e.contains("no answer") || e.contains("timeout") || e.contains("deadline") ->
                "سرور URnetwork از اینترنت شما جواب نداد. اتصال اینترنت را بررسی کن و دوباره تلاش کن."
            e.contains("terms") -> "پذیرش قوانین URnetwork لازم است."
            e.contains("empty recovery phrase") -> "عبارت بازیابی خالی است."
            e.contains("recovery phrase was not accepted") -> "عبارت بازیابی پذیرفته نشد."
            else -> "URnetwork: $error"
        }
    }

    /** The active physical network's DNS resolvers, for the core's pure-Go resolver. */
    fun systemDns(context: Context): String {
        val fallback = listOf("8.8.8.8", "1.1.1.1")
        val cm = context.applicationContext
            .getSystemService(ConnectivityManager::class.java) ?: return fallback.joinToString(",")
        val networks = runCatching {
            @Suppress("DEPRECATION")
            val all = cm.allNetworks.toList()
            (listOfNotNull(cm.activeNetwork) + all).distinct().filter { n ->
                val caps = cm.getNetworkCapabilities(n) ?: return@filter false
                !caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) &&
                    caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            }
        }.getOrDefault(emptyList())
        val out = LinkedHashSet<String>()
        for (n in networks) {
            val lp = runCatching { cm.getLinkProperties(n) }.getOrNull() ?: continue
            for (a in lp.dnsServers) {
                when (a) {
                    is Inet4Address -> a.hostAddress?.let { out += it }
                    is Inet6Address -> if (!a.isLinkLocalAddress && a.scopeId == 0) {
                        a.hostAddress?.substringBefore('%')?.let { out += "[$it]:53" }
                    }
                }
            }
            if (out.isNotEmpty()) break
        }
        return out.toList().ifEmpty { fallback }.joinToString(",")
    }

    fun ensureExecutable(bin: File) {
        try {
            if (!bin.canExecute()) bin.setExecutable(true, false)
        } catch (_: Exception) {
        }
    }

    fun killHard(process: Process) {
        try {
            process.destroy()
            val deadline = System.currentTimeMillis() + 700
            while (System.currentTimeMillis() < deadline) {
                try {
                    process.exitValue()
                    return
                } catch (_: IllegalThreadStateException) {
                    sleepQuiet(40)
                }
            }
            if (Build.VERSION.SDK_INT >= 26) {
                runCatching { Process::class.java.getMethod("destroyForcibly").invoke(process) }
            } else {
                runCatching { process.destroy() }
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
}

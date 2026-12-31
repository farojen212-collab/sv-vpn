package com.takwan.takvpn

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.telephony.TelephonyManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.security.MessageDigest

/**
 * Small native bridge used by the Dart side to detect and launch the official
 * companion apps (Orbot, Lantern, Psiphon, Geph, Outline, Argo), open URLs,
 * report the installed app version/ABI and install downloaded APK updates.
 */
class MainActivity : FlutterActivity() {
    private val channelName = "com.takwan.takvpn/native"
    private var nativeChannel: MethodChannel? = null
    private var pendingSharedText: String? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureShareIntent(intent, notify = true)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EmbeddedCores.attach(applicationContext)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        nativeChannel = channel
        channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "consumeSharedText" -> {
                        val text = pendingSharedText
                        pendingSharedText = null
                        result.success(text)
                    }
                    "embeddedStatus" -> result.success(EmbeddedCores.status())
                    "embeddedStart" -> {
                        val kind = call.argument<String>("kind") ?: ""
                        val options = call.argument<Map<String, Any?>>("options")?.let {
                            runCatching { JSONObject(it) }.getOrNull()
                        } ?: JSONObject()
                        EmbeddedCores.start(kind, options) { map -> result.success(map) }
                    }
                    "embeddedStop" -> EmbeddedCores.stop { map -> result.success(map) }
                    "urnetworkAccountInfo" ->
                        result.success(UrnetworkCore.accountInfo(applicationContext))
                    "urnetworkSeed" -> result.success(UrnetworkCore.seed(applicationContext))
                    "urnetworkCreateAccount" -> {
                        Thread {
                            val map = try {
                                UrnetworkCore.createAccount(applicationContext)
                            } catch (e: Exception) {
                                mapOf(
                                    "ok" to false,
                                    "error" to (e.message ?: e.javaClass.simpleName),
                                )
                            }
                            runOnUiThread { result.success(map) }
                        }.apply {
                            isDaemon = true
                            name = "urnetwork-create-account"
                            start()
                        }
                    }
                    "urnetworkRestoreAccount" -> {
                        val phrase = call.argument<String>("phrase") ?: ""
                        Thread {
                            val map = try {
                                UrnetworkCore.restoreAccount(applicationContext, phrase)
                            } catch (e: Exception) {
                                mapOf(
                                    "ok" to false,
                                    "error" to (e.message ?: e.javaClass.simpleName),
                                )
                            }
                            runOnUiThread { result.success(map) }
                        }.apply {
                            isDaemon = true
                            name = "urnetwork-restore-account"
                            start()
                        }
                    }
                    "isInstalled" -> {
                        val pkg = call.argument<String>("package") ?: ""
                        result.success(isPackageInstalled(pkg))
                    }
                    "openApp" -> {
                        val pkg = call.argument<String>("package") ?: ""
                        val alt = call.argument<String>("altPackage")
                        val fallback = call.argument<String>("fallbackPackage") ?: pkg
                        result.success(openApp(pkg, alt, fallback))
                    }
                    "openUrl" -> {
                        val url = call.argument<String>("url") ?: ""
                        result.success(openUrl(url))
                    }
                    "getAppVersion" -> result.success(getAppVersion())
                    "getAbi" -> result.success(getAbi())
                    "listApps" -> {
                        Thread {
                            val apps = try {
                                listApps()
                            } catch (_: Exception) {
                                emptyList<Map<String, String>>()
                            }
                            runOnUiThread { result.success(apps) }
                        }.apply {
                            isDaemon = true
                            name = "list-apps"
                            start()
                        }
                    }
                    "networkInfo" -> result.success(networkInfo())
                    "prepareUpdateFile" -> result.success(prepareUpdateFile())
                    "canInstallPackages" -> result.success(canInstallPackages())
                    "installUpdate" -> {
                        val path = call.argument<String>("path") ?: ""
                        val sha = call.argument<String>("sha256")
                        result.success(installUpdate(path, sha))
                    }
                    "shareText" -> {
                        val text = call.argument<String>("text") ?: ""
                        val subject = call.argument<String>("subject") ?: "SV VPN"
                        result.success(shareText(text, subject))
                    }
                    else -> result.notImplemented()
                }
            }
        // Cold start from a share sheet: keep the text until Dart consumes it.
        captureShareIntent(intent, notify = false)
    }


    /**
     * Launchable apps visible to the launcher query (MAIN/LAUNCHER). Used by
     * the per-app split-tunnelling picker; no QUERY_ALL_PACKAGES permission is
     * requested. SV VPN itself is never listed (its own UID must stay outside
     * the TUN when an embedded core owns the connection).
     */
    private fun listApps(): List<Map<String, String>> {
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val resolved = packageManager.queryIntentActivities(intent, 0)
        val labels = LinkedHashMap<String, String>()
        for (info in resolved) {
            val pkg = info.activityInfo?.packageName ?: continue
            if (pkg == packageName) continue
            val label = runCatching { info.loadLabel(packageManager).toString().trim() }
                .getOrDefault("")
                .ifEmpty { pkg }
            labels.putIfAbsent(pkg, label)
        }
        return labels.entries
            .sortedBy { it.value.lowercase() }
            .map { mapOf("package" to it.key, "label" to it.value) }
    }

    private fun shareText(text: String, subject: String): Boolean {
        if (text.isBlank()) return false
        return try {
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_SUBJECT, subject)
                putExtra(Intent.EXTRA_TEXT, text)
            }
            startActivity(Intent.createChooser(send, subject))
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun extractSharedText(intent: Intent?): String? {
        if (intent == null || intent.action != Intent.ACTION_SEND) return null
        val type = intent.type ?: return null
        if (!type.startsWith("text/")) return null
        val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
        if (text.isNullOrBlank()) return null
        return text
    }

    private fun captureShareIntent(intent: Intent?, notify: Boolean) {
        val text = extractSharedText(intent) ?: return
        pendingSharedText = text
        if (notify) {
            try {
                nativeChannel?.invokeMethod("onSharedText", null)
            } catch (_: Exception) {
            }
        }
    }

    private fun isPackageInstalled(pkg: String): Boolean {
        if (pkg.isEmpty()) return false
        return try {
            packageManager.getPackageInfo(pkg, 0)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun launchPackage(pkg: String): Boolean {
        if (!isPackageInstalled(pkg)) return false
        val intent = packageManager.getLaunchIntentForPackage(pkg)?.apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
        } ?: return false
        return try {
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openStore(pkg: String): Boolean {
        val market = Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$pkg")).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        try {
            startActivity(market)
            return true
        } catch (_: ActivityNotFoundException) {
            // Fall through to the web Play Store page.
        } catch (_: Exception) {
            return false
        }
        return try {
            val web = Intent(
                Intent.ACTION_VIEW,
                Uri.parse("https://play.google.com/store/apps/details?id=$pkg"),
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(web)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openApp(pkg: String, alt: String?, fallback: String): String {
        if (launchPackage(pkg)) return "app"
        if (!alt.isNullOrEmpty() && launchPackage(alt)) return "app"
        return if (openStore(fallback)) "store" else "none"
    }

    private fun openUrl(url: String): Boolean {
        if (url.isEmpty()) return false
        return try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    // --- Internet Radar line snapshot --------------------------------------

    /**
     * What the system already knows about the active network, with no traffic
     * and nothing identifying kept (no SSID, no IP address). Used by the
     * Internet Radar only while our own VPN is not running.
     */
    @Suppress("DEPRECATION")
    private fun networkInfo(): Map<String, Any?> {
        return try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            val activeNetwork = cm.activeNetwork
            val activeCaps = activeNetwork?.let { cm.getNetworkCapabilities(it) }
            val vpn = activeCaps?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true
            // With a VPN active, activeNetwork is the VPN's TUN. Read the
            // phone's real line from the underlying physical network instead,
            // so the Radar's line facts and history stay attached to the
            // actual network. Still no SSID, IP address or identifier is kept.
            val network = if (vpn) {
                cm.allNetworks
                    .filter { it != activeNetwork }
                    .mapNotNull { n ->
                        val c = cm.getNetworkCapabilities(n) ?: return@mapNotNull null
                        if (!c.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) {
                            return@mapNotNull null
                        }
                        if (c.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) {
                            return@mapNotNull null
                        }
                        val physical = c.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                            c.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) ||
                            c.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
                        val score = (if (c.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)) 2 else 0) +
                            (if (physical) 1 else 0)
                        n to score
                    }
                    .maxByOrNull { it.second }
                    ?.first ?: activeNetwork
            } else {
                activeNetwork
            }
            val caps = network?.let { cm.getNetworkCapabilities(it) }
            val lp = network?.let { cm.getLinkProperties(it) }
            val wifi = caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
            val cell = caps?.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) == true
            val ethernet = caps?.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) == true
            val hasV4 = lp?.linkAddresses?.any {
                it.address is java.net.Inet4Address && !it.address.isLoopbackAddress
            } == true
            val hasV6 = lp?.linkAddresses?.any {
                it.address is java.net.Inet6Address &&
                    !it.address.isLoopbackAddress &&
                    !it.address.isLinkLocalAddress
            } == true
            val operator = if (cell) {
                runCatching {
                    val tm = getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
                    operatorName(tm?.networkOperator, tm?.networkOperatorName)
                }.getOrNull()
            } else {
                null
            }
            mapOf(
                "online" to (network != null),
                "netType" to when {
                    network == null -> null
                    wifi -> "wifi"
                    cell -> "cell"
                    ethernet -> "ethernet"
                    else -> "other"
                },
                "operator" to operator,
                "metered" to caps?.let {
                    !it.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
                },
                "validated" to caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED),
                "captive" to caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_CAPTIVE_PORTAL),
                "privateDns" to if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    lp?.isPrivateDnsActive
                } else {
                    null
                },
                "hasV4" to hasV4,
                "hasV6" to hasV6,
                "vpnActive" to vpn,
            )
        } catch (_: Exception) {
            mapOf("online" to false, "vpnActive" to false)
        }
    }

    private fun operatorName(mccMnc: String?, display: String?): String? {
        val code = mccMnc?.trim().orEmpty()
        return when (code) {
            "43211" -> "MCI"
            "43235", "43270" -> "Irancell"
            "43220" -> "Rightel"
            else -> display?.trim()?.takeIf { it.isNotEmpty() }
        }
    }

    // --- App version / ABI -------------------------------------------------

    @Suppress("DEPRECATION")
    private fun rawVersionCode(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            info.versionCode.toLong()
        }

    private companion object {
        /**
         * Up to 1.4.1 releases were built with `--split-per-abi`, where Flutter
         * adds a fixed offset per ABI to versionCode: armeabi-v7a +1000,
         * arm64-v8a +2000, x86 +3000 and x86_64 +4000 (so 1.4.1+1002 was 3002
         * on arm64-v8a, 2002 on armeabi-v7a and 5002 on x86_64).
         *
         * Starting with 1.5.0 a single universal APK is published, built
         * without ABI offsets. Its raw versionCode must be greater than the
         * largest old split code (5002) so Android accepts it as an in-place
         * update over every earlier install, therefore universal codes start
         * at 6000 (1.5.0+6003) and are already absolute.
         */
        const val UNIVERSAL_VERSION_BASE = 6000L
    }

    /**
     * Returns the base versionCode used by `update.json`. Universal codes
     * (>= 6000) are absolute; only legacy split-per-abi codes have the
     * installed APK's ABI offset subtracted.
     */
    private fun installedAbiUnits(): Long {
        val nativeDir = applicationInfo.nativeLibraryDir ?: ""
        val normalized = nativeDir.replace('\\', '/').trimEnd('/')
        val abi = when {
            normalized.endsWith("/x86_64") -> "x86_64"
            normalized.endsWith("/x86") -> "x86"
            normalized.endsWith("/arm64") -> "arm64-v8a"
            normalized.endsWith("/arm") -> "armeabi-v7a"
            else -> getAbi()
        }
        return when (abi) {
            "armeabi-v7a" -> 1L
            "arm64-v8a" -> 2L
            "x86" -> 3L
            "x86_64" -> 4L
            else -> 0L
        }
    }

    private fun baseVersionCode(raw: Long): Long {
        if (raw <= 0L) return raw
        if (raw >= UNIVERSAL_VERSION_BASE) return raw
        val offset = installedAbiUnits() * 1000L
        return if (offset > 0L && raw > offset) raw - offset else raw
    }

    private fun getAppVersion(): Map<String, Any> {
        return try {
            val info = packageManager.getPackageInfo(packageName, 0)
            val raw = rawVersionCode(info)
            mapOf(
                "versionCode" to baseVersionCode(raw).toInt(),
                "rawVersionCode" to raw,
                "versionName" to (info.versionName ?: ""),
            )
        } catch (_: Exception) {
            mapOf("versionCode" to 0, "versionName" to "")
        }
    }

    /** Primary ABI of this device restricted to ABIs the app is built for. */
    private fun getAbi(): String {
        val supported = Build.SUPPORTED_ABIS
        val known = listOf("arm64-v8a", "armeabi-v7a", "x86_64")
        val primary = supported.firstOrNull()
        if (primary != null && known.contains(primary)) return primary
        for (abi in known) {
            if (supported.contains(abi)) return abi
        }
        return primary ?: ""
    }

    // --- In-place APK update ----------------------------------------------

    private fun prepareUpdateFile(): String? {
        return try {
            val dir = File(filesDir, "updates")
            if (!dir.exists() && !dir.mkdirs()) return null
            // Drop stale partial downloads from an earlier attempt.
            dir.listFiles()?.forEach { f ->
                if (f.isFile && f.name.endsWith(".part")) f.delete()
            }
            File(dir, "svvpn-update.apk").absolutePath
        } catch (_: Exception) {
            null
        }
    }

    private fun canInstallPackages(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            packageManager.canRequestPackageInstalls()
        } else {
            true
        }
    }

    private fun sha256(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val read = input.read(buffer)
                if (read <= 0) break
                digest.update(buffer, 0, read)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it.toInt() and 0xFF) }
    }

    @Suppress("DEPRECATION")
    private fun signingFlags(): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            PackageManager.GET_SIGNATURES
        }

    @Suppress("DEPRECATION")
    private fun signatureDigests(info: PackageInfo?): Set<String> {
        if (info == null) return emptySet()
        val signatures: Array<Signature>? = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val signingInfo = info.signingInfo
                when {
                    signingInfo == null -> info.signatures
                    signingInfo.hasMultipleSigners() -> signingInfo.apkContentsSigners
                    else -> signingInfo.signingCertificateHistory
                }
            } else {
                info.signatures
            }
        } catch (_: Exception) {
            null
        }
        if (signatures == null || signatures.isEmpty()) return emptySet()
        val md = MessageDigest.getInstance("SHA-256")
        return signatures.map { sig ->
            md.digest(sig.toByteArray()).joinToString("") { "%02x".format(it.toInt() and 0xFF) }
        }.toSet()
    }

    /**
     * Verifies the downloaded APK (hash, package name, newer version, signer)
     * and launches Android's package installer with a FileProvider URI.
     *
     * Returns: "started", "permission" (unknown-sources settings opened),
     * "hash_mismatch", "invalid_apk", "not_newer", "signature_mismatch" or
     * "error:…".
     */
    private fun installUpdate(path: String, expectedSha: String?): String {
        if (path.isEmpty()) return "error:empty_path"
        val file = File(path)
        if (!file.exists() || !file.isFile || file.length() < 1024L) return "invalid_apk"

        if (!expectedSha.isNullOrEmpty()) {
            val actual = try {
                sha256(file)
            } catch (_: Exception) {
                return "error:hash_read_failed"
            }
            if (!actual.equals(expectedSha.trim(), ignoreCase = true)) return "hash_mismatch"
        }

        val flags = signingFlags()
        val archive = try {
            packageManager.getPackageArchiveInfo(path, flags)
        } catch (_: Exception) {
            null
        } ?: return "invalid_apk"
        if (archive.packageName != packageName) return "invalid_apk"

        val archiveRaw = rawVersionCode(archive)
        val currentRaw = try {
            rawVersionCode(packageManager.getPackageInfo(packageName, 0))
        } catch (_: Exception) {
            -1L
        }
        if (archiveRaw <= 0L || baseVersionCode(archiveRaw) <= baseVersionCode(currentRaw)) {
            return "not_newer"
        }

        // A differently signed APK cannot update this install; catch it early
        // with a clear status instead of letting the installer fail.
        val archiveSigners = signatureDigests(archive)
        if (archiveSigners.isNotEmpty()) {
            val currentSigners = try {
                signatureDigests(packageManager.getPackageInfo(packageName, flags))
            } catch (_: Exception) {
                emptySet()
            }
            if (currentSigners.isNotEmpty() && currentSigners.intersect(archiveSigners).isEmpty()) {
                return "signature_mismatch"
            }
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            return try {
                val intent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName"),
                ).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(intent)
                "permission"
            } catch (_: Exception) {
                "error:permission_settings_unavailable"
            }
        }

        return try {
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            "started"
        } catch (e: Exception) {
            "error:${e.javaClass.simpleName}"
        }
    }
}

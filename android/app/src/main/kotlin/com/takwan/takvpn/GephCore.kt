package com.takwan.takvpn

import android.content.Context
import android.net.LocalSocket
import android.net.LocalSocketAddress
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.File
import java.io.IOException
import java.io.InputStreamReader
import java.security.MessageDigest

/**
 * Minimal Geph 5 (گف) child-process + control bridge for SV VPN.
 *
 * The engine binary is Geph's own unmodified Android build (`libgeph.so`, cut from
 * the official Geph 5.9.5 APK; generally MPL-2.0 with ISC low-level libraries,
 * see licenses/README.md). It runs exactly like the official
 * app's daemon: `libgeph.so --config <json>` and exposes a loopback SOCKS5
 * listener plus a unix-socket JSON-RPC control endpoint.
 *
 * The config shape, broker/broker_keys defaults, proof-of-work account
 * registration flow and the unix-socket control protocol are adapted from
 * MLM VPN's Geph integration (https://github.com/mlmvpn/mlmvpn_android,
 * GPL-3.0, original developer: mlmvpn), rewritten for SV VPN's child-process
 * SOCKS architecture (no local TUN hand-off needed here).
 */

internal fun gephSha256Hex(text: String): String =
    MessageDigest.getInstance("SHA-256").digest(text.toByteArray(Charsets.UTF_8))
        .joinToString("") { "%02x".format(it) }

internal class GephRpcException(message: String) : IOException(message)

internal data class GephConnInfo(val state: String, val sessionCount: Int) {
    val connected: Boolean get() = state == "Connected" && sessionCount > 0

    companion object {
        fun parse(json: Any?): GephConnInfo {
            val o = json as? JSONObject ?: return GephConnInfo("Disconnected", 0)
            val sessions = o.optJSONArray("sessions")?.length() ?: 0
            return GephConnInfo(o.optString("state", "Disconnected"), sessions)
        }
    }
}

/** Unix-socket JSON-RPC 2.0 control client (newline-delimited, one request per connection). */
internal class GephControl(private val socketPath: String) {

    @Throws(IOException::class)
    fun call(method: String, params: JSONArray = JSONArray(), timeoutMs: Int = 10_000): Any? {
        LocalSocket().use { socket ->
            socket.connect(LocalSocketAddress(socketPath, LocalSocketAddress.Namespace.FILESYSTEM))
            socket.soTimeout = timeoutMs
            val request = JSONObject()
                .put("jsonrpc", "2.0")
                .put("method", method)
                .put("params", params)
                .put("id", 1)
            socket.outputStream.write((request.toString() + "\n").toByteArray(Charsets.UTF_8))
            socket.outputStream.flush()
            val line = BufferedReader(InputStreamReader(socket.inputStream, Charsets.UTF_8)).readLine()
                ?: throw IOException("the engine closed the control connection")
            val answer = JSONObject(line)
            answer.optJSONObject("error")?.let { throw GephRpcException(it.optString("message", "error")) }
            return answer.opt("result")?.takeIf { it != JSONObject.NULL }
        }
    }

    fun reachable(): Boolean = runCatching {
        LocalSocket().use { it.connect(LocalSocketAddress(socketPath, LocalSocketAddress.Namespace.FILESYSTEM)) }
    }.isSuccess

    fun connInfo(timeoutMs: Int = 4_000): GephConnInfo =
        GephConnInfo.parse(unwrapOk(call("conn_info", timeoutMs = timeoutMs)))

    fun startRegistration(): Int =
        (unwrapOk(call("start_registration", timeoutMs = 30_000)) as? Number)?.toInt()
            ?: throw IOException("no registration index")

    /** (progress 0..1, the new account code once the puzzle is solved). */
    fun pollRegistration(index: Int): Pair<Double, String?> {
        val o = unwrapOk(call("poll_registration", JSONArray().put(index), 10_000)) as? JSONObject
            ?: return 0.0 to null
        return o.optDouble("progress", 0.0) to
            o.optString("secret").takeIf { it.isNotBlank() && it != "null" }
    }

    fun stop() {
        runCatching { call("stop", timeoutMs = 2_000) }
    }

    companion object {
        fun unwrapOk(value: Any?): Any? {
            if (value is JSONObject && value.length() == 1 && value.has("Ok")) {
                return value.opt("Ok")?.takeIf { it != JSONObject.NULL }
            }
            if (value is JSONObject && value.length() == 1 && value.has("Err")) {
                throw GephRpcException(value.opt("Err").toString())
            }
            return value
        }
    }
}

internal object GephCore {
    const val LIB_GEPH = "libgeph.so"

    /** Digits only: people paste codes with spaces or dashes between the groups. */
    fun normalizeSecret(input: String): String? =
        input.filter { it.isDigit() || it in "۰۱۲۳۴۵۶۷۸۹" }
            .map { c -> if (c in '۰'..'۹') '0' + (c - '۰') else c }
            .joinToString("")
            .takeIf { it.length in 16..40 }

    /**
     * The geph5-client config, built field by field. The engine's Config struct uses
     * `deny_unknown_fields`: every key here is one it accepts, and nothing extra is written.
     * Derived from MLM VPN's GephConfig.kt (GPL-3.0, https://github.com/mlmvpn).
     */
    fun buildConfig(
        credentialSecret: String,
        controlSocket: String,
        cacheFile: String,
        socks5: String?,
        dryRun: Boolean,
    ): JSONObject = JSONObject().apply {
        put("socks5_listen", socks5 ?: JSONObject.NULL)
        put("http_proxy_listen", JSONObject.NULL)
        put("pac_listen", JSONObject.NULL)
        // Never a TCP control port: the unix socket lives in our private data dir.
        put("control_listen", JSONObject.NULL)
        put("control_listen_unix", controlSocket)
        put("exit_constraint", "auto")
        put("allow_direct", false)
        put("cache", cacheFile)
        put("broker", broker())
        put("tunneled_broker", JSONObject().put("direct", "https://broker.geph.io"))
        put("broker_keys", brokerKeys())
        put("port_forward", JSONArray())
        put("spoof_dns", false)
        put("passthrough_china", false)
        put("allow_lan", false)
        put("dry_run", dryRun)
        put("credentials", JSONObject().put("secret", credentialSecret))
        put(
            "sess_metadata",
            JSONObject().put("filter", JSONObject().put("nsfw", false).put("ads", false)),
        )
        put("task_limit", JSONObject.NULL)
    }

    /** Broker routes, verbatim from upstream geph5 default-config.yaml (via MLM VPN). */
    private fun broker(): JSONObject = JSONObject().put(
        "priority_race",
        JSONObject()
            .put(
                "2500",
                JSONObject().put(
                    "aws_lambda",
                    JSONObject()
                        .put("function_name", "geph-lambda-bouncer")
                        .put("region", "us-east-1")
                        .put(
                            "obfs_key",
                            "855MJGAMB58MCPJBB97NADJ36D64WM2T:C4TN2M1H68VNMRVCCH57GDV2C5VN6V3RB8QMWP235D0P4RT2ACV7GVTRCHX3EC37",
                        ),
                ),
            )
            .put(
                "1500",
                JSONObject().put(
                    "fronted",
                    JSONObject()
                        .put("front", "https://kubernetes.io/")
                        .put("host", "svitania-naidallszei-2.netlify.app")
                        .put("override_dns", JSONArray().put("75.2.60.5:443")),
                ),
            )
            .put(
                "500",
                JSONObject().put(
                    "fronted",
                    JSONObject()
                        .put("front", "https://kubernetes.io/")
                        .put("host", "svitania-naidallszei-2.netlify.app"),
                ),
            )
            .put(
                "0",
                JSONObject().put(
                    "fronted",
                    JSONObject()
                        .put("front", "https://www.cdn77.com/")
                        .put("host", "1826209743.rsc.cdn77.org"),
                ),
            ),
    )

    private fun brokerKeys(): JSONObject = JSONObject()
        .put("master", "88c1d2d4197bed815b01a22cadfc6c35aa246dddb553682037a118aebfaa3954")
        .put("mizaru_free", "0558216cbab7a9c46f298f4c26e171add9af87d0694988b8a8fe52ee932aa754")
        .put("mizaru_plus", "cf6f58868c6d9459b3a63bc2bd86165631b3e916bad7f62b578cd9614e0bcb3b")
        .put(
            "mizaru_bw",
            "3082010a0282010100d0ae53a794ea37bf2e100cb3a872177ec6c11e8375fdcbf92960ce0293465674eb1426a1841b7622a58979a5ff3f8aa2301a621545e9b90bb39d1a6bfda19d6ca1aae74a3192ddfd2b9558eb652c3c2c22f42bdde272852fb67d93cae5846213512c474bf799844aee019bf718f6fa64223be06364459fc8dec66796b141d450d730c4fffe1cac7df8f05591560afa44bcf274f6c0e2303b39c21ab09d19b459ee594512b8341f3d407c026e2509f42c6d89f82f6a3a36fd5c05ad423cd99ad39089403eb9122ea60ef6648afff65438e8e26ce41fa55b9b18741965c77a627bae947bd38fc345e9adab42d6c458f6e194e4232cfd3f04924d5a5e932fe769610203010001",
        )

    /** Credential tag: each account has its own cache file, like the official app. */
    fun cacheTag(secret: String): String =
        gephSha256Hex(JSONObject().put("secret", secret).toString()).take(32)

    fun ensureExecutable(bin: File) {
        try {
            if (!bin.canExecute()) bin.setExecutable(true, false)
        } catch (_: Exception) {
        }
    }

    /** Spawns `libgeph.so --config <file>` in proxy/query mode (no TUN hand-off). */
    fun startProcess(
        context: Context,
        bin: File,
        configFile: File,
        workDir: File,
    ): Process {
        ensureExecutable(bin)
        val pb = ProcessBuilder(listOf(bin.absolutePath, "--config", configFile.absolutePath))
            .directory(workDir)
            .redirectErrorStream(true)
        pb.environment().apply {
            put("RUST_LOG", "geph=info,geph5_client=info")
            put("NO_COLOR", "1")
            put("CLICOLOR", "0")
            put("TERM", "dumb")
            put("HOME", workDir.absolutePath)
            put("TMPDIR", context.cacheDir.absolutePath)
        }
        return pb.start()
    }
}

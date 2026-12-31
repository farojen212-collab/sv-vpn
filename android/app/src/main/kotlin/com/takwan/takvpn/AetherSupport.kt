package com.takwan.takvpn

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.telephony.TelephonyManager
import org.json.JSONObject
import java.security.MessageDigest

/**
 * Support code for the bundled Aether v2.5.0 core: the MASQUE carrier ladder
 * (HTTP/3 -> HTTP/2 -> HTTP/2+fragment -> HTTP/2+semi-python TLS), the
 * per-network carrier memory and the stage parser for the engine's log lines.
 *
 * The carrier ladder, TLS profile and stage rules follow MLM VPN's Aether
 * integration (https://github.com/mlmvpn/mlmvpn_android, GPL-3.0; original
 * developer: mlmvpn). Only the four carriers that need no local Xray helper are
 * used here.
 */
internal enum class AetherCarrier(
    val key: String,
    val transport: String,
    val fragment: Boolean,
    val label: String,
    val semiPython: Boolean = false,
) {
    H3("h3", "h3", false, "HTTP/3 (QUIC)"),
    H2("h2", "h2", false, "HTTP/2 (TCP)"),
    H2_FRAGMENT("h2frag", "h2", true, "HTTP/2 + fragment"),
    H2_SEMI_PYTHON(
        "h2semipy",
        "h2",
        true,
        "HTTP/2 + semi-python + fragment",
        semiPython = true,
    );

    companion object {
        fun byKey(key: String?): AetherCarrier? = values().firstOrNull { it.key == key }

        /** What worked on this network last time first, then the rest in order. */
        fun ladder(remembered: AetherCarrier?): List<AetherCarrier> =
            (listOfNotNull(remembered) + values()).distinct()
    }
}

/** Semi-python ClientHello environment (Aether 2.4+ TLS options). */
internal val SEMI_PYTHON_TLS_ENV: Map<String, String> = mapOf(
    "AETHER_TLS_CIPHERS" to (
        "ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:" +
            "ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:" +
            "ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305:" +
            "ECDHE-ECDSA-AES256-SHA:ECDHE-RSA-AES256-SHA:" +
            "ECDHE-ECDSA-AES128-SHA256:ECDHE-RSA-AES128-SHA256"
        ),
    "AETHER_TLS13_CIPHERS" to "TLS_AES_256_GCM_SHA384:TLS_CHACHA20_POLY1305_SHA256:TLS_AES_128_GCM_SHA256",
    "AETHER_TLS_GROUPS" to "X25519MLKEM768:X25519:P-256:P-384:P-521",
    "AETHER_TLS_SIGALGS" to (
        "mldsa65:mldsa87:mldsa44:ecdsa_secp256r1_sha256:ecdsa_secp384r1_sha384:" +
            "ecdsa_secp521r1_sha512:ed25519:rsa_pss_rsae_sha256:rsa_pss_rsae_sha384:" +
            "rsa_pss_rsae_sha512:rsa_pkcs1_sha256:rsa_pkcs1_sha384:rsa_pkcs1_sha512"
        ),
    "AETHER_DISABLE_GREASE" to "1",
    "AETHER_DISABLE_OCSP_STAPLING" to "1",
    "AETHER_DISABLE_SCT" to "1",
    "AETHER_DISABLE_EXTENSION_PERMUTATION" to "1",
)

internal object AetherMemory {
    private const val CARRIER_PREFS = "aether_carrier"
    private const val PSIPHON_PREFS = "sv_psiphon"

    /**
     * Stable per-network key derived from the active transport and the carrier
     * operator code. Never reads SSID, IP address or any other identifier.
     */
    fun networkKey(context: Context): String = try {
        val cm = context.getSystemService(ConnectivityManager::class.java)
        val caps = cm?.activeNetwork?.let { cm.getNetworkCapabilities(it) }
        val transport = when {
            caps == null -> "none"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cell"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "eth"
            else -> "other"
        }
        val operator = runCatching {
            context.getSystemService(TelephonyManager::class.java)?.networkOperator.orEmpty()
        }.getOrDefault("")
        val raw = "$transport|$operator"
        val digest = MessageDigest.getInstance("SHA-256").digest(raw.toByteArray(Charsets.UTF_8))
        digest.take(8).joinToString("") { "%02x".format(it) }
    } catch (_: Exception) {
        "default"
    }

    private fun slot(network: String, protocol: String) = "$network|$protocol"

    fun getCarrier(context: Context, network: String, protocol: String): AetherCarrier? = runCatching {
        val raw = context.getSharedPreferences(CARRIER_PREFS, Context.MODE_PRIVATE)
            .getString(slot(network, protocol), null) ?: return null
        AetherCarrier.byKey(JSONObject(raw).optString("carrier"))
    }.getOrNull()

    fun rememberCarrier(
        context: Context,
        network: String,
        protocol: String,
        carrier: AetherCarrier,
    ) {
        runCatching {
            context.getSharedPreferences(CARRIER_PREFS, Context.MODE_PRIVATE).edit()
                .putString(
                    slot(network, protocol),
                    JSONObject()
                        .put("carrier", carrier.key)
                        .put("at", System.currentTimeMillis())
                        .toString(),
                )
                .apply()
        }
    }

    fun forgetCarrier(context: Context, network: String, protocol: String) {
        runCatching {
            context.getSharedPreferences(CARRIER_PREFS, Context.MODE_PRIVATE).edit()
                .remove(slot(network, protocol))
                .apply()
        }
    }

    fun psiphonRung(context: Context): String? = runCatching {
        context.getSharedPreferences(PSIPHON_PREFS, Context.MODE_PRIVATE)
            .getString("last_rung", null)
            ?.takeIf { it.isNotBlank() }
    }.getOrNull()

    fun rememberPsiphonRung(context: Context, rung: String) {
        runCatching {
            context.getSharedPreferences(PSIPHON_PREFS, Context.MODE_PRIVATE).edit()
                .putString("last_rung", rung)
                .apply()
        }
    }
}

/**
 * Tracks the furthest progress stage reached by the engine.
 *
 * Aether's log lines do not always arrive in causal order (a late
 * "masque tunnel validated" can land after "socks5 ... listening"), so a
 * non-regression stage may never move the state backwards. Only an explicit
 * loss-of-tunnel / failure line (RECONNECTING, FAILED, CRASHED) moves back and
 * clears the connected stage. Mirrors MLM VPN's stage semantics.
 */
internal class AetherStageTracker {
    @Volatile var stage: AetherLogs.Stage = AetherLogs.Stage.IDLE
        private set

    @Volatile var label: String = ""
        private set

    @Volatile var lastChangeAtMs: Long = 0L
        private set

    @Synchronized
    fun advance(next: AetherLogs.Stage, nextLabel: String): Boolean {
        val current = stage
        if (current == next) {
            label = nextLabel
            return false
        }
        val allowed = current == AetherLogs.Stage.IDLE ||
            current.isRegression ||
            next.isRegression ||
            next.rank >= current.rank
        if (!allowed) return false
        stage = next
        label = nextLabel
        lastChangeAtMs = System.currentTimeMillis()
        return true
    }

    fun isConnected(): Boolean = stage == AetherLogs.Stage.CONNECTED
}

/**
 * Stage parser for Aether's log lines, mirroring MLM VPN's AetherStageParser
 * (GPL-3.0, original developer: mlmvpn).
 */
internal object AetherLogs {
    enum class Stage(val rank: Int, val label: String) {
        IDLE(-1, ""),
        STARTING(0, "starting engine"),
        IDENTITY(1, "setting up Cloudflare identity"),
        QUICKCHECK(2, "checking cached gateway"),
        SCAN(3, "scanning for a working gateway"),
        SELECTED(4, "gateway selected"),
        HANDSHAKE(5, "handshake"),
        TUNNEL(6, "establishing MASQUE tunnel"),
        VALIDATE(7, "validating data plane"),
        CONNECTED(8, "connected — local proxy ready"),
        RECONNECTING(-2, "tunnel dropped — reconnecting"),
        FAILED(-3, "engine reported failure"),
        CRASHED(-4, "engine crashed");

        val isRegression: Boolean
            get() = this == RECONNECTING || this == FAILED || this == CRASHED
    }

    private val STAGE_RULES: List<Triple<Regex, Stage, String>> = listOf(
        Triple(Regex("""no (warp|masque) identity found|provisioning dedicated""", RegexOption.IGNORE_CASE), Stage.IDENTITY, "creating a new Cloudflare identity"),
        Triple(Regex("""enrolling masque key""", RegexOption.IGNORE_CASE), Stage.IDENTITY, "enrolling MASQUE key"),
        Triple(Regex("""loaded existing (warp|masque) identity""", RegexOption.IGNORE_CASE), Stage.IDENTITY, "loaded saved identity"),
        Triple(Regex("""identity ready: device=(\S+)""", RegexOption.IGNORE_CASE), Stage.IDENTITY, "identity ready"),
        Triple(Regex("""verifying cached gateway|verifying cached wireguard endpoint""", RegexOption.IGNORE_CASE), Stage.QUICKCHECK, "checking previous gateway"),
        Triple(Regex("""cached (gateway|endpoint) .* still works""", RegexOption.IGNORE_CASE), Stage.QUICKCHECK, "previous gateway still works — no scan needed"),
        Triple(Regex("""cached (gateway|endpoint) .* no longer works""", RegexOption.IGNORE_CASE), Stage.SCAN, "previous gateway failed — scanning again"),
        Triple(Regex("""candidate ok (\S+):(\d+)""", RegexOption.IGNORE_CASE), Stage.SCAN, "healthy endpoint found"),
        Triple(Regex("""hunting for a working masque gateway""", RegexOption.IGNORE_CASE), Stage.SCAN, "hunting for a working MASQUE gateway"),
        Triple(Regex("""hunting for a working wireguard endpoint""", RegexOption.IGNORE_CASE), Stage.SCAN, "hunting for a working WireGuard endpoint"),
        Triple(Regex("""selected masque gateway (\S+):(\d+)""", RegexOption.IGNORE_CASE), Stage.SELECTED, "MASQUE gateway selected"),
        Triple(Regex("""selected wireguard endpoint (\S+):(\d+)""", RegexOption.IGNORE_CASE), Stage.SELECTED, "WireGuard endpoint selected"),
        Triple(Regex("""using forced peer""", RegexOption.IGNORE_CASE), Stage.SELECTED, "using pinned peer"),
        Triple(Regex("""using cloudflare edge""", RegexOption.IGNORE_CASE), Stage.SELECTED, "connecting to Cloudflare edge"),
        Triple(Regex("""confirming wireguard handshake""", RegexOption.IGNORE_CASE), Stage.HANDSHAKE, "WireGuard handshake"),
        Triple(Regex("""handshake successful""", RegexOption.IGNORE_CASE), Stage.HANDSHAKE, "handshake ok"),
        Triple(Regex("""establishing outer warp tunnel""", RegexOption.IGNORE_CASE), Stage.HANDSHAKE, "establishing outer WARP tunnel"),
        Triple(Regex("""establishing inner warp tunnel""", RegexOption.IGNORE_CASE), Stage.HANDSHAKE, "establishing inner WARP tunnel"),
        Triple(Regex("""masque transport: http/3""", RegexOption.IGNORE_CASE), Stage.TUNNEL, "MASQUE over HTTP/3 (QUIC)"),
        Triple(Regex("""masque transport: http/2""", RegexOption.IGNORE_CASE), Stage.TUNNEL, "MASQUE over HTTP/2 (TCP)"),
        Triple(Regex("""validating masque data-plane""", RegexOption.IGNORE_CASE), Stage.VALIDATE, "validating real data transfer"),
        Triple(Regex("""masque tunnel validated""", RegexOption.IGNORE_CASE), Stage.VALIDATE, "data transfer confirmed"),
        Triple(Regex("""inner endpoint tunneled through outer warp""", RegexOption.IGNORE_CASE), Stage.HANDSHAKE, "inner tunnel carried through outer WARP"),
        Triple(Regex("""socks5 (server )?listening on""", RegexOption.IGNORE_CASE), Stage.CONNECTED, "connected — local proxy is ready"),
        Triple(Regex("""tunnel (closed|ended|exited).*(reconnect)""", RegexOption.IGNORE_CASE), Stage.RECONNECTING, "tunnel dropped — reconnecting"),
        Triple(Regex("""no usable masque gateway found""", RegexOption.IGNORE_CASE), Stage.SCAN, "no working gateway yet — scanning again"),
        Triple(Regex("""found no data-plane endpoint.*trying next profile""", RegexOption.IGNORE_CASE), Stage.SCAN, "this profile carried no data — trying the next one"),
        Triple(Regex("""prober: no clean endpoint found|no clean endpoint found""", RegexOption.IGNORE_CASE), Stage.FAILED, "no clean endpoint found"),
        Triple(Regex("""handshake failed""", RegexOption.IGNORE_CASE), Stage.FAILED, "handshake failed"),
        Triple(Regex("""no valid data from peer|tunnel considered dead|wireguard tunnel stale""", RegexOption.IGNORE_CASE), Stage.RECONNECTING, "no reply from server — reconnecting"),
        Triple(Regex("""no usable.*endpoint found""", RegexOption.IGNORE_CASE), Stage.SCAN, "no working endpoint yet — scanning again"),
        Triple(Regex("""last known-good .* no longer responds|rescanning|scanning fresh""", RegexOption.IGNORE_CASE), Stage.SCAN, "scanning again"),
        Triple(Regex("""tunnel (closed|ended|exited)""", RegexOption.IGNORE_CASE), Stage.RECONNECTING, "tunnel dropped — reconnecting"),
    )

    private val NOISE_RE = Regex(
        """\] (junk(\[\d+\]|_after\[\d+\])? sent|signature i\d sent|sending \d+ junk|obfuscation pre-handshake complete|verify recv \d+ bytes|recv \d+ bytes (from|type=)|tls verification: )""",
    )
    private val PROBE_FAIL_RE = Regex("""\b(?:h2 )?probe \S+ -> (.+)$""", RegexOption.IGNORE_CASE)

    fun isNoise(line: String): Boolean = NOISE_RE.containsMatchIn(line)

    fun probeFailureReason(line: String): String? =
        PROBE_FAIL_RE.find(line)?.groupValues?.get(1)?.trim()?.take(80)

    fun classify(line: String): Pair<Stage, String>? {
        for ((re, stage, label) in STAGE_RULES) {
            if (re.containsMatchIn(line)) return stage to label
        }
        return null
    }

    fun isPanicLine(line: String): Boolean =
        Regex("""panicked at|stack backtrace|RUST_BACKTRACE""", RegexOption.IGNORE_CASE).containsMatchIn(line)

    private val ANSI_RE = Regex("""\u001B\[[0-9;?]*[ -/]*[@-~]""")

    /** Strip ANSI/control characters and cap the line length. */
    fun clean(raw: String, maxChars: Int = 320): String {
        val noAnsi = ANSI_RE.replace(raw, "")
        val builder = StringBuilder(noAnsi.length)
        for (ch in noAnsi) {
            if (ch == '\t' || ch.code >= 32) builder.append(ch)
        }
        val trimmed = builder.toString().trim()
        return if (trimmed.length > maxChars) trimmed.substring(0, maxChars) else trimmed
    }

    /** "selected MASQUE gateway 1.2.3.4:443 (rtt 45ms)" and similar useful details. */
    data class Detail(val server: String? = null, val profile: String? = null)

    fun extractDetail(line: String): Detail {
        val selected = Regex(
            """selected (?:MASQUE gateway|WireGuard endpoint) (\S+?):(\d+)""",
            RegexOption.IGNORE_CASE,
        ).find(line)
        if (selected != null) {
            return Detail(server = "${selected.groupValues[1]}:${selected.groupValues[2]}")
        }
        val edge = Regex("""using cloudflare edge (\S+)""", RegexOption.IGNORE_CASE).find(line)
        if (edge != null) return Detail(server = edge.groupValues[1])
        val profile = Regex(
            """obfuscation profile: (\S+)|aethernoize (?:primary )?profile: (\S+)""",
            RegexOption.IGNORE_CASE,
        ).find(line)
        if (profile != null) {
            return Detail(profile = profile.groupValues[1].ifEmpty { profile.groupValues[2] })
        }
        return Detail()
    }
}

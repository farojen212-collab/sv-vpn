package com.takwan.takvpn

import android.content.Context
import java.io.File

/**
 * Lantern child-process bridge for SV VPN.
 *
 * The binary (`liblantern.so`) wraps Lantern's own client backend
 * (github.com/getlantern/radiance, GPL-3.0) built with the `novpn` tag; see
 * tool/lanternproxy/main.go. Radiance creates a free instant account by itself
 * on first run, keeps its server list/account/device id in the profile
 * directory and exposes its mixed SOCKS5/HTTP inbound on the port given with
 * `-socks`. The app integration approach follows MLM VPN's Lantern engine
 * (https://github.com/mlmvpn/mlmvpn_android, GPL-3.0; original developer:
 * mlmvpn).
 */
internal object LanternCore {
    const val LIB_LANTERN = "liblantern.so"

    fun profileDir(context: Context): File =
        File(context.applicationContext.filesDir, "lantern/profile").apply { mkdirs() }

    fun tmpDir(context: Context): File =
        File(context.applicationContext.cacheDir, "lantern-tmp").apply { mkdirs() }

    fun ensureExecutable(bin: File) {
        try {
            if (!bin.canExecute()) bin.setExecutable(true, false)
        } catch (_: Exception) {
        }
    }

    fun startProcess(
        context: Context,
        bin: File,
        port: Int,
        profile: File,
    ): Process {
        ensureExecutable(bin)
        val args = listOf(
            bin.absolutePath,
            "-socks", "127.0.0.1:$port",
            "-configdir", profile.absolutePath,
            "-control",
            "-smart",
            "-locale", "fa-IR",
        )
        val pb = ProcessBuilder(args)
            .directory(profile)
            .redirectErrorStream(true)
        val env = pb.environment()
        val proxyVars = setOf(
            "HTTP_PROXY",
            "HTTPS_PROXY",
            "ALL_PROXY",
            "SOCKS_PROXY",
            "NO_PROXY",
        )
        env.keys
            .filter { key ->
                val upper = key.uppercase()
                upper.startsWith("RADIANCE_") || upper in proxyVars
            }
            .forEach { env.remove(it) }
        env["TMPDIR"] = tmpDir(context).absolutePath
        env["HOME"] = profile.absolutePath
        // The process needs a controllable stdin for `-control`; keep the pipe open.
        return pb.start()
    }
}

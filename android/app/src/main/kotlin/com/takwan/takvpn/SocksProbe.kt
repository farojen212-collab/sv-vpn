package com.takwan.takvpn

import android.os.SystemClock
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.io.OutputStream
import java.net.InetSocketAddress
import java.net.Socket

/**
 * Real data-path check through one of the cores' loopback SOCKS5 proxies.
 *
 * A successful SOCKS5 greeting only proves that something is listening; several
 * cores bind their listener early, and some proxies accept a CONNECT before the
 * far end actually works. This probes the tunnel itself: a raw SOCKS5 CONNECT to
 * a small plain-HTTP connectivity endpoint followed by an actual GET, with a
 * raw TCP connect as the last resort (for lines that filter port 80). Every call
 * is time-bounded so a dead tunnel cannot stall a connection attempt.
 */
internal object SocksProbe {
    data class Outcome(val ok: Boolean, val via: String, val detail: String)

    private data class HttpTarget(val host: String, val path: String)

    private val HTTP_TARGETS = listOf(
        HttpTarget("connectivitycheck.gstatic.com", "/generate_204"),
        HttpTarget("cp.cloudflare.com", "/generate_204"),
        HttpTarget("www.gstatic.com", "/generate_204"),
    )
    private const val TCP_FALLBACK_HOST = "1.1.1.1"
    private const val TCP_FALLBACK_PORT = 443

    private fun readFully(input: InputStream, count: Int): ByteArray {
        val buffer = ByteArray(count)
        var read = 0
        while (read < count) {
            val n = input.read(buffer, read, count - read)
            if (n < 0) throw java.io.EOFException("short read")
            read += n
        }
        return buffer
    }

    private fun openSocks(port: Int, connectTimeoutMs: Int, ioTimeoutMs: Int): Socket {
        val socket = Socket()
        try {
            socket.tcpNoDelay = true
            socket.connect(InetSocketAddress("127.0.0.1", port), connectTimeoutMs)
            socket.soTimeout = ioTimeoutMs
            val out = socket.getOutputStream()
            val input = socket.getInputStream()
            out.write(byteArrayOf(5, 1, 0))
            out.flush()
            val greeting = readFully(input, 2)
            if (greeting[0] != 5.toByte() || greeting[1] != 0.toByte()) {
                throw IllegalStateException("socks greeting rejected")
            }
            return socket
        } catch (e: Exception) {
            runCatching { socket.close() }
            throw e
        }
    }

    private fun socksConnect(
        port: Int,
        host: String,
        destinationPort: Int,
        connectTimeoutMs: Int,
        ioTimeoutMs: Int,
    ): Socket {
        val socket = openSocks(port, connectTimeoutMs, ioTimeoutMs)
        try {
            val out = socket.getOutputStream()
            val input = socket.getInputStream()
            val hostBytes = host.toByteArray(Charsets.US_ASCII)
            if (hostBytes.isEmpty() || hostBytes.size > 255) {
                throw IllegalArgumentException("bad host name")
            }
            val request = ByteArrayOutputStream()
            request.write(5)
            request.write(1) // CONNECT
            request.write(0)
            request.write(3) // domain name
            request.write(hostBytes.size)
            request.write(hostBytes)
            request.write((destinationPort shr 8) and 0xFF)
            request.write(destinationPort and 0xFF)
            out.write(request.toByteArray())
            out.flush()
            val head = readFully(input, 4)
            if (head[0] != 5.toByte()) throw IllegalStateException("socks bad reply")
            val reply = head[1].toInt() and 0xFF
            if (reply != 0) throw IllegalStateException("socks connect refused ($reply)")
            val addressType = head[3].toInt() and 0xFF
            val addressLength = when (addressType) {
                1 -> 4
                4 -> 16
                3 -> readFully(input, 1)[0].toInt() and 0xFF
                else -> throw IllegalStateException("socks bad address type")
            }
            readFully(input, addressLength + 2)
            return socket
        } catch (e: Exception) {
            runCatching { socket.close() }
            throw e
        }
    }

    /** Just the SOCKS5 greeting (no outbound traffic): is the proxy accepting clients? */
    fun socksGreeting(port: Int, timeoutMs: Int = 700): Boolean = try {
        openSocks(port, timeoutMs, timeoutMs).use { true }
    } catch (_: Exception) {
        false
    }

    fun socksGreeting(port: Int, connectTimeoutMs: Int, ioTimeoutMs: Int): Boolean = try {
        openSocks(port, connectTimeoutMs, ioTimeoutMs).use { true }
    } catch (_: Exception) {
        false
    }

    private fun tryHttp(port: Int, target: HttpTarget, budgetMs: Int): String? {
        val started = SystemClock.elapsedRealtime()
        val timeout = budgetMs.coerceAtLeast(800)
        return try {
            socksConnect(
                port,
                target.host,
                80,
                minOf(2500, timeout),
                minOf(3000, timeout),
            ).use { socket ->
                val remaining = (timeout - (SystemClock.elapsedRealtime() - started))
                    .toInt()
                    .coerceAtLeast(600)
                socket.soTimeout = remaining
                val out: OutputStream = socket.getOutputStream()
                val request = "GET ${target.path} HTTP/1.1\r\n" +
                    "Host: ${target.host}\r\n" +
                    "User-Agent: SVPing/1.0\r\n" +
                    "Accept: */*\r\n" +
                    "Connection: close\r\n\r\n"
                out.write(request.toByteArray(Charsets.US_ASCII))
                out.flush()
                val input = socket.getInputStream()
                val buffer = ByteArrayOutputStream()
                while (buffer.size() < 512) {
                    val b = input.read()
                    if (b < 0) break
                    buffer.write(b)
                    if (b == '\n'.code) break
                }
                val line = buffer.toString("US-ASCII")
                    .substringBefore("\r\n")
                    .substringBefore("\n")
                    .trim()
                if (line.startsWith("HTTP/")) line else null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun tryTcp(port: Int, budgetMs: Int): Boolean = try {
        socksConnect(
            port,
            TCP_FALLBACK_HOST,
            TCP_FALLBACK_PORT,
            minOf(2500, budgetMs),
            minOf(2500, budgetMs),
        ).use { true }
    } catch (_: Exception) {
        false
    }

    /** One bounded probe: a real HTTP request through the proxy, TCP fallback. */
    fun probe(port: Int, budgetMs: Int = 6000): Outcome {
        val deadline = SystemClock.elapsedRealtime() + budgetMs
        var lastDetail = "no answer"
        for (target in HTTP_TARGETS) {
            val left = (deadline - SystemClock.elapsedRealtime()).toInt()
            if (left < 900) break
            val status = tryHttp(port, target, minOf(left, 3200))
            if (status != null) {
                return Outcome(true, "http", "${target.host} answered $status")
            }
            lastDetail = "${target.host} got no HTTP answer"
        }
        val left = (deadline - SystemClock.elapsedRealtime()).toInt()
        if (left >= 700 && tryTcp(port, minOf(left, 2500))) {
            return Outcome(
                true,
                "tcp",
                "TCP connect to $TCP_FALLBACK_HOST:$TCP_FALLBACK_PORT through the proxy",
            )
        }
        return Outcome(false, "none", lastDetail)
    }

    /** Repeats [probe] for up to [totalMs] while [alive] stays true. */
    fun waitForData(port: Int, totalMs: Long, alive: () -> Boolean): Outcome {
        val deadline = SystemClock.elapsedRealtime() + totalMs
        var last = Outcome(false, "none", "no probe attempted")
        var attempts = 0
        while (alive()) {
            val left = deadline - SystemClock.elapsedRealtime()
            if (left <= 400) break
            last = probe(port, minOf(6000L, left).toInt())
            attempts++
            if (last.ok) {
                return Outcome(true, last.via, "${last.detail} (attempt $attempts)")
            }
            val pause = minOf(700L, deadline - SystemClock.elapsedRealtime())
            if (pause > 0) {
                try {
                    Thread.sleep(pause)
                } catch (_: InterruptedException) {
                    Thread.currentThread().interrupt()
                    break
                }
            }
        }
        return Outcome(false, last.via, "${last.detail} (after $attempts attempt(s))")
    }
}

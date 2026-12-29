import java.io.BufferedInputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.ArrayDeque
import java.util.Properties
import java.util.concurrent.TimeUnit
import java.util.zip.GZIPInputStream
import java.util.zip.ZipFile

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Optional explicit signing config, used by CI and available for local release
// builds. Pinning the keystore path avoids relying on AGP's implicit debug
// keystore lookup, which can generate a fresh key on CI and break in-place
// updates. Without this file the build falls back to the default debug key.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) {
        FileInputStream(keystorePropertiesFile).use { load(it) }
    }
}

// Open-source embedded cores from Aether v2.5.0 (Cloudflare WARP, Psiphon and
// Tor/Arti with lyrebird pluggable transports). The binaries are downloaded
// from the pinned GitHub release, verified by SHA-256 and extracted into
// generated jniLibs as libaether.so / libpsiphon.so / liblyrebird.so so Android
// extracts them as executables in nativeLibraryDir (useLegacyPackaging=true).
// They are never committed to git.
val aetherVersion = "v2.5.0"
val aetherBaseUrl = "https://github.com/CluvexStudio/Aether/releases/download/$aetherVersion"
val aetherBundles = listOf(
    Triple("arm64-v8a", "aether-android-arm64.tar.gz", "24e5ada7cab528da4c876c6686c3b67f3500a70e4a146139f18a620800c12c5f"),
    Triple("armeabi-v7a", "aether-android-armv7.tar.gz", "15b30531c8357da2181f693cd4d5cc99f17db03b1b8c0f1f3493b41e73ea4581"),
    Triple("x86_64", "aether-android-x86_64.tar.gz", "5e821701ff77fb083f36101e3a7ed8417a38c407e204e5ff4b270c08221652df"),
)
val aetherCacheDir = rootProject.file("build/aether-cache")
val aetherJniDir = rootProject.file("build/generated/aetherJniLibs")
val aetherExtractMap = mapOf(
    "aether" to "libaether.so",
    "pt/psiphon-tunnel-core" to "libpsiphon.so",
    "pt/lyrebird" to "liblyrebird.so",
)

// Geph 5 (geph5-client) engine: the unmodified official Android binary
// (`libgeph.so`) cut out of the official Geph 5.9.5 APK published by the Geph
// project. The APK is downloaded from the official release mirrors, verified
// by SHA-256 and only its arm64-v8a/armeabi-v7a libgeph.so entries are added
// to generated jniLibs (Geph does not ship an x86_64 Android build). Upstream
// declares the workspace license as ISC in Cargo.toml and MPL-2.0 generally
// in its README; see licenses/README.md for the notices. Never committed.
val gephVersion = "5.9.5"
val gephApkSha256 = "52d6b1441e398a70ce7b8825aea1db28616f673e02d68a7f61a5d4de80bf006a"
val gephApkName = "geph-android-$gephVersion.apk"
val gephCacheDir = rootProject.file("build/geph-cache")
val gephJniDir = rootProject.file("build/generated/gephJniLibs")
val gephAbis = listOf("arm64-v8a", "armeabi-v7a")

// URnetwork core (liburnetwork.so, arm64-v8a only): the wrapper Go program in
// src/main/go/urnetwork-core (adapted from MLM VPN's urnetwork-core; original
// developer: mlmvpn, GPL-3.0) around URnetwork's own SDK (github.com/urnetwork/sdk,
// MPL-2.0). The SDK and its sibling modules are fetched at the pinned commits
// listed in the core's README and built with Go (CGO_ENABLED=0), then placed in
// generated jniLibs. The Go sources of the wrapper are committed; downloaded
// modules and the binary never are.
val urnetworkCoreSrcDir = file("src/main/go/urnetwork-core")
val urnetworkCacheDir = rootProject.file("build/urnetwork-cache")
val urnetworkJniDir = rootProject.file("build/generated/urnetworkJniLibs")
val urnetworkDeps = listOf(
    Triple("sdk", "urnetwork/sdk", "a9197cdc58535131442ee683b1dc32096f0245aa"),
    Triple("connect", "urnetwork/connect", "3514941067d8939b6d661ff9875aa773e97b259b"),
    Triple("glog", "urnetwork/glog", "fe810311aa908259ff133ce502bbf0618dd46a0c"),
    Triple("goidenticons", "urnetwork/goidenticons", "e94d63579c6b9031d8e110d75cb1f0a9d15ea30a"),
    Triple("gvisor", "urnetwork/gvisor", "c0783dba2eeff7b79692a7f122ffee5f8bd837c1"),
)

// Lantern core (liblantern.so, arm64-v8a only): SV VPN's small wrapper around
// Lantern's own client backend, github.com/getlantern/radiance (GPL-3.0), built
// with the `novpn` tag so it exposes Radiance's mixed SOCKS5/HTTP inbound. It
// needs cgo, so the build uses the Android NDK clang. The wrapper source is
// committed in tool/lanternproxy; Radiance is fetched at its pinned commit.
val lanternProxySrc = rootProject.file("../tool/lanternproxy/main.go")
val lanternCacheDir = rootProject.file("build/lantern-cache")
val lanternJniDir = rootProject.file("build/generated/lanternJniLibs")
val lanternCommit = "a70b98570fe123131679c5e298c8be68f0ce3073"
val lanternTags = "novpn,with_gvisor,with_quic,with_dhcp,with_wireguard,with_utls,with_acme"

fun svSha256(file: File): String {
    val md = MessageDigest.getInstance("SHA-256")
    FileInputStream(file).use { input ->
        val buf = ByteArray(1 shl 16)
        while (true) {
            val n = input.read(buf)
            if (n < 0) break
            md.update(buf, 0, n)
        }
    }
    return md.digest().joinToString("") { "%02x".format(it) }
}

fun svTreeSha256(dir: File): String {
    val md = MessageDigest.getInstance("SHA-256")
    dir.walkTopDown()
        .filter { it.isFile }
        .sortedBy { it.relativeTo(dir).invariantSeparatorsPath }
        .forEach { f ->
            md.update(f.relativeTo(dir).invariantSeparatorsPath.toByteArray(Charsets.UTF_8))
            md.update(0)
            md.update(f.readBytes())
        }
    return md.digest().joinToString("") { "%02x".format(it) }
}

fun svDownload(urls: List<String>, dest: File, minBytes: Long, log: org.gradle.api.logging.Logger) {
    dest.parentFile?.mkdirs()
    val part = File(dest.parentFile, dest.name + ".part")
    var lastError = "no mirror reachable"
    for (url in urls) {
        for (attempt in 1..3) {
            if (part.exists()) part.delete()
            try {
                log.lifecycle("Core build: downloading ${dest.name} (attempt $attempt) from $url")
                val conn = (URL(url).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 30_000
                    readTimeout = 120_000
                    instanceFollowRedirects = true
                    setRequestProperty("User-Agent", "sv-vpn-gradle-build")
                    setRequestProperty("Accept-Encoding", "identity")
                }
                val code = conn.responseCode
                if (code != 200) {
                    lastError = "HTTP $code from $url"
                    conn.disconnect()
                    continue
                }
                conn.inputStream.use { input ->
                    FileOutputStream(part).use { output -> input.copyTo(output, 1 shl 16) }
                }
                conn.disconnect()
                if (part.length() < minBytes) {
                    lastError = "file too small (${part.length()} bytes) from $url"
                    part.delete()
                    continue
                }
                if (dest.exists()) dest.delete()
                if (!part.renameTo(dest)) {
                    part.copyTo(dest, overwrite = true)
                    part.delete()
                }
                log.lifecycle("Core build: saved ${dest.name} (${dest.length()} bytes)")
                return
            } catch (e: Exception) {
                lastError = "${e.javaClass.simpleName}: ${e.message} from $url"
                runCatching { part.delete() }
            }
        }
    }
    throw GradleException("Could not download ${dest.name}. Last error: $lastError")
}

fun svRun(cmd: List<String>, cwd: File, env: Map<String, String>, timeoutSeconds: Long, log: org.gradle.api.logging.Logger) {
    log.lifecycle("Core build: running ${cmd.joinToString(" ")}")
    val pb = ProcessBuilder(cmd).directory(cwd).redirectErrorStream(true)
    pb.environment().putAll(env)
    val p = pb.start()
    val tail = ArrayDeque<String>()
    val reader = Thread {
        try {
            p.inputStream.bufferedReader().useLines { lines ->
                lines.forEach { line ->
                    synchronized(tail) {
                        if (tail.size >= 80) tail.removeFirst()
                        tail.addLast(line)
                    }
                    if (line.isNotBlank()) log.lifecycle(line)
                }
            }
        } catch (_: Exception) {
        }
    }.apply {
        isDaemon = true
        start()
    }
    val finished = p.waitFor(timeoutSeconds, TimeUnit.SECONDS)
    if (!finished) {
        p.destroyForcibly()
        reader.join(2000)
        throw GradleException("Core build timed out after ${timeoutSeconds}s: ${cmd.joinToString(" ")}")
    }
    reader.join(2000)
    val code = p.exitValue()
    if (code != 0) {
        val tailText = synchronized(tail) { tail.joinToString("\n") }
        throw GradleException("Core build failed (exit $code): ${cmd.joinToString(" ")}\n$tailText")
    }
}

fun svExtractTarGz(archive: File, dest: File, strip: Boolean, log: org.gradle.api.logging.Logger) {
    if (dest.exists()) dest.deleteRecursively()
    dest.mkdirs()
    val isWindows = System.getProperty("os.name").lowercase().contains("win")
    val cmd = mutableListOf("tar", "-xzf", archive.absolutePath, "-C", dest.absolutePath)
    if (strip) {
        if (isWindows) cmd.addAll(listOf("--strip-components", "1"))
        else cmd.add("--strip-components=1")
    }
    svRun(cmd, dest, emptyMap(), 300, log)
}

fun svFindAndroidNdk(project: Project): File {
    val env = System.getenv()
    val candidates = mutableListOf<File>()
    fun add(path: String?) {
        if (!path.isNullOrBlank()) candidates.add(File(path))
    }
    add(env["ANDROID_NDK_HOME"])
    add(env["ANDROID_NDK_ROOT"])
    val sdkDirs = mutableListOf<File>()
    env["ANDROID_HOME"]?.takeIf { it.isNotBlank() }?.let { sdkDirs.add(File(it)) }
    env["ANDROID_SDK_ROOT"]?.takeIf { it.isNotBlank() }?.let { sdkDirs.add(File(it)) }
    runCatching {
        val props = project.rootProject.file("local.properties")
        if (props.isFile) {
            props.readLines()
                .firstOrNull { it.trim().startsWith("sdk.dir=") }
                ?.substringAfter("=")
                ?.trim()
                ?.replace("\\:", ":")
                ?.replace("\\\\", "\\")
                ?.let { sdkDirs.add(File(it)) }
        }
    }
    for (sdk in sdkDirs.distinctBy { it.absolutePath }) {
        val ndkRoot = File(sdk, "ndk")
        ndkRoot.listFiles()
            ?.filter { it.isDirectory }
            ?.sortedByDescending { it.name }
            ?.forEach { candidates.add(it) }
    }
    fun clangName(suffix: String): String {
        val isWindows = System.getProperty("os.name").lowercase().contains("win")
        return "aarch64-linux-android24-clang$suffix" + if (isWindows) ".cmd" else ""
    }
    return candidates.firstOrNull { ndk ->
        val prebuilt = File(ndk, "toolchains/llvm/prebuilt")
        prebuilt.isDirectory && (prebuilt.listFiles() ?: emptyArray()).any { host ->
            File(host, "bin/${clangName("")}").isFile
        }
    } ?: throw GradleException(
        "Android NDK with aarch64-linux-android24-clang was not found. Set ANDROID_NDK_HOME " +
            "(or install an NDK under ANDROID_HOME/ndk) to build the Lantern core.",
    )
}

android {
    namespace = "com.takwan.takvpn"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.takwan.takvpn"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    sourceSets {
        getByName("main") {
            jniLibs.srcDir(aetherJniDir)
            jniLibs.srcDir(gephJniDir)
            jniLibs.srcDir(urnetworkJniDir)
            jniLibs.srcDir(lanternJniDir)
        }
    }

    // openvpn_flutter runs OpenVPN from a separate native process
    // (libovpnexec.so), and the embedded cores run libaether.so plus helper
    // processes, so native libraries must be extracted on install.
    packaging {
        jniLibs {
            useLegacyPackaging = true
            // Keep the SHA-256 verified Aether/Psiphon/lyrebird binaries byte-for-byte
            // intact; they are executed as helper processes and must not be stripped.
            keepDebugSymbols.add("**/libaether.so")
            keepDebugSymbols.add("**/libpsiphon.so")
            keepDebugSymbols.add("**/liblyrebird.so")
            // Geph's official libgeph.so is run as a child process too; keep it
            // byte-for-byte intact as verified against the official APK.
            keepDebugSymbols.add("**/libgeph.so")
            // Go-built child-process cores must not be stripped by AGP.
            keepDebugSymbols.add("**/liburnetwork.so")
            keepDebugSymbols.add("**/liblantern.so")
        }
    }

    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            // Signed with the pinned release key when android/key.properties is
            // present (CI always provides it); otherwise with the debug key so
            // the APK can be installed directly for personal use. Replace with
            // a private keystore before any public distribution.
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

val prepareAetherCore = tasks.register("prepareAetherCore") {
    group = "build"
    description = "Downloads, verifies (SHA-256) and extracts the bundled Aether cores into generated jniLibs."
    val cacheDir = aetherCacheDir
    val outDir = aetherJniDir
    outputs.dir(outDir)
    outputs.upToDateWhen {
        aetherBundles.all { (abi, _, _) ->
            aetherExtractMap.values.all { name ->
                val f = File(File(outDir, abi), name)
                f.isFile && f.length() > 1_000_000L
            }
        }
    }
    doLast {
        fun sha256Hex(file: File): String {
            val md = MessageDigest.getInstance("SHA-256")
            FileInputStream(file).use { input ->
                val buf = ByteArray(1 shl 16)
                while (true) {
                    val n = input.read(buf)
                    if (n < 0) break
                    md.update(buf, 0, n)
                }
            }
            return md.digest().joinToString("") { "%02x".format(it) }
        }

        fun downloadArchive(fileName: String, expectedSha: String, destination: File) {
            val urls = listOf(
                "$aetherBaseUrl/$fileName",
                "https://gh-proxy.com/$aetherBaseUrl/$fileName",
                "https://ghproxy.net/$aetherBaseUrl/$fileName",
            )
            val part = File(destination.parentFile, "$fileName.part")
            var lastError = "no mirror reachable"
            for (url in urls) {
                for (attempt in 1..3) {
                    if (part.exists()) part.delete()
                    try {
                        logger.lifecycle("Aether: downloading $fileName (attempt $attempt) from $url")
                        val conn = (URL(url).openConnection() as HttpURLConnection).apply {
                            connectTimeout = 20_000
                            readTimeout = 60_000
                            instanceFollowRedirects = true
                            setRequestProperty("User-Agent", "sv-vpn-gradle-build")
                            setRequestProperty("Accept-Encoding", "identity")
                        }
                        val code = conn.responseCode
                        if (code != 200) {
                            lastError = "HTTP $code from $url"
                            conn.disconnect()
                            continue
                        }
                        val md = MessageDigest.getInstance("SHA-256")
                        conn.inputStream.use { input ->
                            FileOutputStream(part).use { output ->
                                val buf = ByteArray(1 shl 16)
                                while (true) {
                                    val n = input.read(buf)
                                    if (n < 0) break
                                    output.write(buf, 0, n)
                                    md.update(buf, 0, n)
                                }
                            }
                        }
                        conn.disconnect()
                        val digest = md.digest().joinToString("") { "%02x".format(it) }
                        if (digest == expectedSha) {
                            if (destination.exists()) destination.delete()
                            if (!part.renameTo(destination)) {
                                part.copyTo(destination, overwrite = true)
                                part.delete()
                            }
                            logger.lifecycle("Aether: verified $fileName (${destination.length()} bytes)")
                            return
                        }
                        lastError = "SHA-256 mismatch (${part.length()} bytes, $digest) from $url"
                        part.delete()
                    } catch (e: Exception) {
                        lastError = "${e.javaClass.simpleName}: ${e.message} from $url"
                        runCatching { part.delete() }
                    }
                }
            }
            throw GradleException(
                "Could not download $fileName. Last error: $lastError. " +
                    "Check the network or place the verified archive in ${destination.parentFile}.",
            )
        }

        fun extractArchive(archive: File, abiDir: File) {
            val extracted = mutableSetOf<String>()
            val header = ByteArray(512)
            val discard = ByteArray(1 shl 16)

            fun readHeader(input: java.io.InputStream): Boolean {
                var off = 0
                while (off < 512) {
                    val n = input.read(header, off, 512 - off)
                    if (n < 0) return false
                    off += n
                }
                return true
            }

            fun skipFully(input: java.io.InputStream, count: Long) {
                var remaining = count
                while (remaining > 0) {
                    val want = minOf(remaining, discard.size.toLong()).toInt()
                    val n = input.read(discard, 0, want)
                    if (n < 0) break
                    remaining -= n
                }
            }

            GZIPInputStream(BufferedInputStream(FileInputStream(archive))).use { input ->
                while (readHeader(input)) {
                    if (header.all { it == 0.toByte() }) break
                    val rawName = String(header, 0, 100, Charsets.US_ASCII).substringBefore('\u0000')
                    val prefix = String(header, 345, 155, Charsets.US_ASCII).substringBefore('\u0000')
                    val size = String(header, 124, 12, Charsets.US_ASCII)
                        .trim('\u0000', ' ', '\t', '\n', '\r')
                        .toLongOrNull(8) ?: 0L
                    val typeFlag = header[156].toInt().toChar()
                    val path = (if (prefix.isNotEmpty()) "$prefix/$rawName" else rawName)
                        .removePrefix("./")
                    val padded = (size + 511L) / 512L * 512L
                    val targetName = aetherExtractMap[path]
                    if (targetName != null && (typeFlag == '0' || typeFlag == '\u0000') && size > 0) {
                        val temp = File(abiDir, "$targetName.tmp")
                        var remaining = size
                        FileOutputStream(temp).use { output ->
                            val buf = ByteArray(1 shl 16)
                            while (remaining > 0) {
                                val want = minOf(remaining, buf.size.toLong()).toInt()
                                val n = input.read(buf, 0, want)
                                if (n < 0) throw GradleException("Truncated entry $path in ${archive.name}")
                                output.write(buf, 0, n)
                                remaining -= n
                            }
                        }
                        skipFully(input, padded - size)
                        val target = File(abiDir, targetName)
                        if (target.exists()) target.delete()
                        if (!temp.renameTo(target)) {
                            temp.copyTo(target, overwrite = true)
                            temp.delete()
                        }
                        target.setExecutable(true, false)
                        extracted += path
                    } else {
                        skipFully(input, padded)
                    }
                }
            }
            val missing = aetherExtractMap.keys - extracted
            if (missing.isNotEmpty()) {
                throw GradleException("Archive ${archive.name} is missing entries: $missing")
            }
        }

        cacheDir.mkdirs()
        outDir.mkdirs()
        for ((abi, fileName, expectedSha) in aetherBundles) {
            val archive = File(cacheDir, fileName)
            if (!archive.isFile || sha256Hex(archive) != expectedSha) {
                if (archive.exists()) archive.delete()
                downloadArchive(fileName, expectedSha, archive)
            }
            val abiDir = File(outDir, abi).apply { mkdirs() }
            extractArchive(archive, abiDir)
            logger.lifecycle("Aether: extracted core binaries for $abi")
        }
    }
}

val prepareGephCore = tasks.register("prepareGephCore") {
    group = "build"
    description = "Downloads the official Geph APK, verifies it (SHA-256) and extracts libgeph.so into generated jniLibs."
    val cacheDir = gephCacheDir
    val outDir = gephJniDir
    val apkFileName = gephApkName
    val expectedSha = gephApkSha256
    val abis = gephAbis
    outputs.dir(outDir)
    outputs.upToDateWhen {
        abis.all { abi ->
            val f = File(File(outDir, abi), "libgeph.so")
            f.isFile && f.length() > 1_000_000L
        }
    }
    doLast {
        fun sha256Of(file: File): String {
            val md = MessageDigest.getInstance("SHA-256")
            FileInputStream(file).use { input ->
                val buf = ByteArray(1 shl 16)
                while (true) {
                    val n = input.read(buf)
                    if (n < 0) break
                    md.update(buf, 0, n)
                }
            }
            return md.digest().joinToString("") { "%02x".format(it) }
        }

        cacheDir.mkdirs()
        outDir.mkdirs()
        val apk = File(cacheDir, apkFileName)
        if (!apk.isFile || sha256Of(apk) != expectedSha) {
            if (apk.exists()) apk.delete()
            // Official Geph release assets are named geph-android.apk (without the
            // version in the file name); the local cache keeps the versioned name.
            val remoteApkName = "geph-android.apk"
            val urls = listOf(
                "https://f001.backblazeb2.com/file/geph4-dl/geph-releases/android-stable/$gephVersion/$remoteApkName",
                "https://sos-ch-dk-2.exo.io/utopia/geph-releases-new/android-stable/$gephVersion/$remoteApkName",
            )
            val part = File(cacheDir, "$apkFileName.part")
            var lastError = "no mirror reachable"
            var verified = false
            download@ for (url in urls) {
                for (attempt in 1..3) {
                    if (part.exists()) part.delete()
                    try {
                        logger.lifecycle("Geph: downloading $apkFileName (attempt $attempt) from $url")
                        val conn = (URL(url).openConnection() as HttpURLConnection).apply {
                            connectTimeout = 20_000
                            readTimeout = 90_000
                            instanceFollowRedirects = true
                            setRequestProperty("User-Agent", "sv-vpn-gradle-build")
                            setRequestProperty("Accept-Encoding", "identity")
                        }
                        val code = conn.responseCode
                        if (code != 200) {
                            lastError = "HTTP $code from $url"
                            conn.disconnect()
                            continue
                        }
                        val md = MessageDigest.getInstance("SHA-256")
                        conn.inputStream.use { input ->
                            FileOutputStream(part).use { output ->
                                val buf = ByteArray(1 shl 16)
                                while (true) {
                                    val n = input.read(buf)
                                    if (n < 0) break
                                    output.write(buf, 0, n)
                                    md.update(buf, 0, n)
                                }
                            }
                        }
                        conn.disconnect()
                        val digest = md.digest().joinToString("") { "%02x".format(it) }
                        if (digest == expectedSha) {
                            if (apk.exists()) apk.delete()
                            if (!part.renameTo(apk)) {
                                part.copyTo(apk, overwrite = true)
                                part.delete()
                            }
                            logger.lifecycle("Geph: verified $apkFileName (${apk.length()} bytes)")
                            verified = true
                            break@download
                        }
                        lastError = "SHA-256 mismatch (${part.length()} bytes, $digest) from $url"
                        part.delete()
                    } catch (e: Exception) {
                        lastError = "${e.javaClass.simpleName}: ${e.message} from $url"
                        runCatching { part.delete() }
                    }
                }
            }
            if (!verified) {
                throw GradleException(
                    "Could not download $apkFileName. Last error: $lastError. " +
                        "Check the network or place the verified APK in $cacheDir.",
                )
            }
        }
        ZipFile(apk).use { zip ->
            for (abi in abis) {
                val entry = zip.getEntry("lib/$abi/libgeph.so")
                    ?: throw GradleException("${apk.name} has no lib/$abi/libgeph.so")
                val abiDir = File(outDir, abi).apply { mkdirs() }
                val target = File(abiDir, "libgeph.so")
                val temp = File(abiDir, "libgeph.so.tmp")
                zip.getInputStream(entry).use { input ->
                    FileOutputStream(temp).use { output -> input.copyTo(output) }
                }
                if (target.exists()) target.delete()
                if (!temp.renameTo(target)) {
                    temp.copyTo(target, overwrite = true)
                    temp.delete()
                }
                if (target.length() < 1_000_000L) {
                    throw GradleException("Extracted libgeph.so for $abi is unexpectedly small")
                }
                target.setExecutable(true, false)
                logger.lifecycle("Geph: extracted libgeph.so for $abi (${target.length()} bytes)")
            }
        }
    }
}

val prepareUrnetworkCore = tasks.register("prepareUrnetworkCore") {
    group = "build"
    description = "Cross-compiles the bundled URnetwork core (arm64-v8a, CGO_ENABLED=0) into generated jniLibs."
    val srcDir = urnetworkCoreSrcDir
    val cacheDir = urnetworkCacheDir
    val outDir = urnetworkJniDir
    val deps = urnetworkDeps
    inputs.dir(srcDir)
    outputs.dir(outDir)
    outputs.upToDateWhen {
        val f = File(File(outDir, "arm64-v8a"), "liburnetwork.so")
        f.isFile && f.length() > 1_000_000L
    }
    doLast {
        val outFile = File(File(outDir, "arm64-v8a").apply { mkdirs() }, "liburnetwork.so")
        val stampFile = File(outFile.parentFile, ".stamp")
        val sourceHash = svTreeSha256(srcDir)
        val inputStamp = sourceHash + "|" + deps.joinToString(",") { "${it.first}:${it.third}" }
        if (outFile.isFile && outFile.length() > 1_000_000L && stampFile.isFile &&
            stampFile.readText().trim() == inputStamp
        ) {
            logger.lifecycle("URnetwork core: up to date (${outFile.length()} bytes)")
            return@doLast
        }
        val tarballDir = File(cacheDir, "tarballs").apply { mkdirs() }
        val workRoot = File(cacheDir, "work").apply { mkdirs() }
        val goCmd = System.getenv("GO")?.takeIf { it.isNotBlank() } ?: "go"
        val baseEnv = System.getenv().toMutableMap()
        baseEnv["GOOS"] = "android"
        baseEnv["GOARCH"] = "arm64"
        baseEnv["CGO_ENABLED"] = "0"
        if (baseEnv["GOFLAGS"].isNullOrBlank()) baseEnv["GOFLAGS"] = "-mod=mod"
        if (baseEnv["GOTOOLCHAIN"].isNullOrBlank()) baseEnv["GOTOOLCHAIN"] = "local"

        for ((name, repo, commit) in deps) {
            val dir = File(workRoot, name)
            val marker = File(workRoot, ".$name.ok")
            val wanted = "$repo@$commit"
            if (dir.isDirectory && marker.isFile && marker.readText().trim() == wanted) {
                continue
            }
            val archive = File(tarballDir, "$name-$commit.tar.gz")
            if (!archive.isFile || archive.length() < 10_000L) {
                val url = "https://codeload.github.com/$repo/tar.gz/$commit"
                svDownload(listOf(url), archive, 10_000L, logger)
            }
            logger.lifecycle("URnetwork core: extracting $name@$commit")
            svExtractTarGz(archive, dir, strip = true, log = logger)
            marker.writeText(wanted)
        }

        val workCore = File(workRoot, "core").apply { mkdirs() }
        // Copy the wrapper sources every build so edits are always picked up.
        srcDir.listFiles()?.filter { it.isFile }?.forEach { f ->
            f.copyTo(File(workCore, f.name), overwrite = true)
        }

        val tmpOut = File(outFile.parentFile, "liburnetwork.so.tmp")
        if (tmpOut.exists()) tmpOut.delete()
        svRun(
            listOf(
                goCmd, "build", "-trimpath",
                "-ldflags", "-s -w -checklinkname=0",
                "-o", tmpOut.absolutePath, ".",
            ),
            workCore, baseEnv, 1800, logger,
        )
        if (!tmpOut.isFile || tmpOut.length() < 1_000_000L) {
            throw GradleException("URnetwork core build produced no usable binary")
        }
        if (outFile.exists()) outFile.delete()
        if (!tmpOut.renameTo(outFile)) {
            tmpOut.copyTo(outFile, overwrite = true)
            tmpOut.delete()
        }
        stampFile.writeText(inputStamp)
        logger.lifecycle("URnetwork core: built liburnetwork.so (${outFile.length()} bytes, sha256 ${svSha256(outFile)})")
    }
}

val prepareLanternCore = tasks.register("prepareLanternCore") {
    group = "build"
    description = "Cross-compiles the bundled Lantern core (Radiance novpn, arm64-v8a, cgo via NDK) into generated jniLibs."
    val srcFile = lanternProxySrc
    val cacheDir = lanternCacheDir
    val outDir = lanternJniDir
    val commit = lanternCommit
    val tags = lanternTags
    inputs.file(srcFile)
    outputs.dir(outDir)
    outputs.upToDateWhen {
        val f = File(File(outDir, "arm64-v8a"), "liblantern.so")
        f.isFile && f.length() > 1_000_000L
    }
    doLast {
        val outFile = File(File(outDir, "arm64-v8a").apply { mkdirs() }, "liblantern.so")
        val stampFile = File(outFile.parentFile, ".stamp")
        val inputStamp = commit + "|" + tags + "|" + svSha256(srcFile)
        if (outFile.isFile && outFile.length() > 1_000_000L && stampFile.isFile &&
            stampFile.readText().trim() == inputStamp
        ) {
            logger.lifecycle("Lantern core: up to date (${outFile.length()} bytes)")
            return@doLast
        }
        val tarballDir = File(cacheDir, "tarballs").apply { mkdirs() }
        val workRoot = File(cacheDir, "work").apply { mkdirs() }
        val radianceDir = File(workRoot, "radiance")
        val marker = File(workRoot, ".radiance.ok")
        val wanted = "getlantern/radiance@$commit"
        if (!radianceDir.isDirectory || !marker.isFile || marker.readText().trim() != wanted) {
            val archive = File(tarballDir, "radiance-$commit.tar.gz")
            if (!archive.isFile || archive.length() < 10_000L) {
                val url = "https://codeload.github.com/getlantern/radiance/tar.gz/$commit"
                svDownload(listOf(url), archive, 10_000L, logger)
            }
            logger.lifecycle("Lantern core: extracting radiance@$commit")
            svExtractTarGz(archive, radianceDir, strip = true, log = logger)
            marker.writeText(wanted)
        }
        val proxyTarget = File(radianceDir, "cmd/lanternproxy/main.go")
        proxyTarget.parentFile.mkdirs()
        srcFile.copyTo(proxyTarget, overwrite = true)

        val ndk = svFindAndroidNdk(project)
        val isWindows = System.getProperty("os.name").lowercase().contains("win")
        val suffix = if (isWindows) ".cmd" else ""
        val prebuilt = File(ndk, "toolchains/llvm/prebuilt")
        val host = (prebuilt.listFiles() ?: emptyArray()).firstOrNull {
            File(it, "bin/aarch64-linux-android24-clang$suffix").isFile
        } ?: throw GradleException("NDK clang not found under $prebuilt")
        val cc = File(host, "bin/aarch64-linux-android24-clang$suffix").absolutePath
        val cxx = File(host, "bin/aarch64-linux-android24-clang++$suffix").absolutePath
        logger.lifecycle("Lantern core: using NDK $ndk")

        val goCmd = System.getenv("GO")?.takeIf { it.isNotBlank() } ?: "go"
        val baseEnv = System.getenv().toMutableMap()
        baseEnv["GOOS"] = "android"
        baseEnv["GOARCH"] = "arm64"
        baseEnv["CGO_ENABLED"] = "1"
        baseEnv["CC"] = cc
        baseEnv["CXX"] = cxx
        if (baseEnv["GOFLAGS"].isNullOrBlank()) baseEnv["GOFLAGS"] = "-mod=mod"
        if (baseEnv["GOTOOLCHAIN"].isNullOrBlank()) baseEnv["GOTOOLCHAIN"] = "local"

        val tmpOut = File(outFile.parentFile, "liblantern.so.tmp")
        if (tmpOut.exists()) tmpOut.delete()
        svRun(
            listOf(
                goCmd, "build", "-tags", tags, "-trimpath",
                "-ldflags", "-s -w -checklinkname=0 -extldflags=-static-libstdc++",
                "-o", tmpOut.absolutePath, "./cmd/lanternproxy",
            ),
            radianceDir, baseEnv, 2400, logger,
        )
        if (!tmpOut.isFile || tmpOut.length() < 1_000_000L) {
            throw GradleException("Lantern core build produced no usable binary")
        }
        if (outFile.exists()) outFile.delete()
        if (!tmpOut.renameTo(outFile)) {
            tmpOut.copyTo(outFile, overwrite = true)
            tmpOut.delete()
        }
        stampFile.writeText(inputStamp)
        logger.lifecycle("Lantern core: built liblantern.so (${outFile.length()} bytes, sha256 ${svSha256(outFile)})")
    }
}

tasks.configureEach {
    if (name == "preBuild" || name.contains("JniLibFolders") || name.contains("NativeLibs")) {
        dependsOn(prepareAetherCore)
        dependsOn(prepareGephCore)
        dependsOn(prepareUrnetworkCore)
        dependsOn(prepareLanternCore)
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // FileProvider for handing downloaded update APKs to the package installer.
    implementation("androidx.core:core:1.17.0")
}

flutter {
    source = "../.."
}

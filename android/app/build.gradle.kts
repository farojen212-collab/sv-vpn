import java.io.BufferedInputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.Properties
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

tasks.configureEach {
    if (name == "preBuild" || name.contains("JniLibFolders") || name.contains("NativeLibs")) {
        dependsOn(prepareAetherCore)
        dependsOn(prepareGephCore)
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

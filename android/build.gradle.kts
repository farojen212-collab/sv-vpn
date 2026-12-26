allprojects {
    repositories {
        // The OpenVPN engine AAR only exists on JitPack; resolve it directly so
        // Maven mirrors that cache the POM/metadata but not the AAR can't shadow it.
        maven {
            url = uri("https://jitpack.io")
            content { includeGroup("com.github.nizwar") }
        }
        // Fast mirrors first: dl.google.com can be unreachable/slow from some
        // networks (including Iran); the official repositories stay as fallback.
        maven { url = uri("https://mirrors.cloud.tencent.com/nexus/repository/maven-public/") }
        maven { url = uri("https://repo.huaweicloud.com/repository/maven/") }
        maven { url = uri("https://maven.aliyun.com/repository/google") }
        maven { url = uri("https://maven.aliyun.com/repository/public") }
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}

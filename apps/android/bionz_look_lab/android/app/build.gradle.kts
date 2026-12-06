plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.bionz.looklab"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.bionz.looklab"
        minSdk = 29
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        ndk {
            abiFilters += listOf("arm64-v8a")
        }
    }

    testOptions {
        unitTests.all {
            // Robolectric's Android 16 runtime reads JDK internals.
            it.jvmArgs("--add-opens=java.base/jdk.internal.access=ALL-UNNAMED")
            // Opt-in end-to-end check against a WiFiSync host server, see LiveSyncHostTest:
            // ./gradlew :app:testDebugUnitTest -DliveSyncHost=127.0.0.1:<port> [-DliveSyncRoot=<dir>]
            for (key in listOf("liveSyncHost", "liveSyncRoot")) {
                it.systemProperty(key, System.getProperty(key) ?: "")
            }
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // FileProvider: "Share log" hands the camera log to the share sheet.
    implementation("androidx.core:core:1.13.1")
    // JVM tests of SyncStore: Robolectric runs the real Android SQLite.
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.17")
    // Real org.json for LiveSyncHostTest (android.jar only has stubs on the JVM).
    testImplementation("org.json:json:20231013")
}

// ProRes export: FFmpeg reduced to prores_ks and the mov muxer (LGPL 2.1, shared
// libraries), built once from the pinned release tarball by tool/build_ffmpeg_prores.sh
// (a stamp makes later runs a no-op). Its prefix must have no spaces, for ndk-build.
val ffmpegProresPrefix: String = System.getProperty("user.home").let { home ->
    if (home.contains(' ')) "/tmp/bionz_looklab_ffmpeg_prores"
    else "$home/.cache/bionz-look-lab/ffmpeg-prores-android"
}
val buildFfmpegProres by tasks.registering(Exec::class) {
    val script = file("../../tool/build_ffmpeg_prores.sh")
    val ndkDir = "${android.sdkDirectory}/ndk/28.2.13676358"
    commandLine("bash", script.absolutePath, "--ndk", ndkDir, "--prefix", ffmpegProresPrefix)
}

// GNU Make in ndk-build rejects spaces in absolute project paths ("a6400 project"),
// so run ndk-build from src/main/cpp with relative paths into src/main/jniLibs.
val buildNativeRawLib by tasks.registering(Exec::class) {
    dependsOn(buildFfmpegProres)
    workingDir = file("src/main/cpp")
    inputs.files(
        file("src/main/cpp/Android.mk"),
        file("src/main/cpp/Application.mk"),
        file("src/main/cpp/arw_decoder.cpp"),
        file("src/main/cpp/raw_video.h"),
        file("src/main/cpp/raw_video.cpp"),
        file("src/main/cpp/raw_video_jni.cpp"),
        fileTree("src/main/cpp/prores"),
        file("../../tool/build_ffmpeg_prores.sh")
    )
    outputs.files(
        listOf("bionz_raw", "bionz_prores", "avformat", "avcodec", "avutil")
            .map { file("src/main/jniLibs/arm64-v8a/lib$it.so") }
    )
    val ndkDir = "${android.sdkDirectory}/ndk/28.2.13676358"
    commandLine(
        "$ndkDir/ndk-build",
        "NDK_PROJECT_PATH=.",
        "APP_BUILD_SCRIPT=Android.mk",
        "NDK_APPLICATION_MK=Application.mk",
        "NDK_OUT=/tmp/bionz_looklab_ndk_out",
        "NDK_LIBS_OUT=../jniLibs",
        "FFMPEG_PREFIX=$ffmpegProresPrefix",
        "-j4"
    )
}

tasks.matching { it.name.startsWith("merge") && it.name.endsWith("JniLibFolders") }.configureEach {
    dependsOn(buildNativeRawLib)
}

// The ARW decoder is plain C++17, so its colour test (src/test/cpp) is built with
// this machine's compiler and runs with the JVM unit tests, no phone needed.
val arwDecoderTestBin = layout.buildDirectory.file("arw-decoder-test/arw_decoder_test")
val buildArwDecoderHostTest by tasks.registering(Exec::class) {
    val src = file("src/test/cpp/arw_decoder_test.cpp")
    val bin = arwDecoderTestBin.get().asFile
    inputs.files(src, file("src/main/cpp/arw_decoder.cpp"))
    outputs.file(bin)
    doFirst { bin.parentFile.mkdirs() }
    commandLine("c++", "-std=c++17", "-O2", "-o", bin.absolutePath, src.absolutePath)
}
val arwDecoderHostTest by tasks.registering(Exec::class) {
    dependsOn(buildArwDecoderHostTest)
    commandLine(arwDecoderTestBin.get().asFile.absolutePath)
}
// The RAW video engine (clip reading, cRAW2, develop, P010, DNG) is plain C++17
// too. Its host test always runs on synthetic clips; real camera clips stay out
// of git and run only when given:
// ./gradlew :app:testDebugUnitTest -DrawVideoSamples=<dir> [-DrawVideoRefs=<dir>]
val rawVideoTestBin = layout.buildDirectory.file("raw-video-test/raw_video_test")
val buildRawVideoHostTest by tasks.registering(Exec::class) {
    val src = file("src/test/cpp/raw_video_test.cpp")
    val bin = rawVideoTestBin.get().asFile
    inputs.files(src, file("src/main/cpp/raw_video.h"), file("src/main/cpp/raw_video.cpp"))
    outputs.file(bin)
    doFirst { bin.parentFile.mkdirs() }
    commandLine("c++", "-std=c++17", "-O2", "-pthread", "-o", bin.absolutePath, src.absolutePath)
}
val rawVideoHostTest by tasks.registering(Exec::class) {
    dependsOn(buildRawVideoHostTest)
    commandLine(rawVideoTestBin.get().asFile.absolutePath)
    environment("RAW_VIDEO_SAMPLES", System.getProperty("rawVideoSamples") ?: "")
    environment("RAW_VIDEO_REFS", System.getProperty("rawVideoRefs") ?: "")
    environment("RAW_VIDEO_FIXTURES", file("src/test/resources/rawvideo").absolutePath)
}
// The same engine with its JNI bridge, built for this machine, so the JVM tests
// run RawClip and the Look Lab engine adapter (video/RawVideoEngineAdapter.kt)
// on real frames. Needs the JDK's jni.h; without it the JVM tests that need
// the library are skipped (they say so).
val rawVideoJniDir = layout.buildDirectory.dir("raw-video-jni")
val buildRawVideoJniHost by tasks.registering(Exec::class) {
    val javaHome = File(System.getProperty("java.home"))
    val jniInclude = File(javaHome, "include")
    val os = System.getProperty("os.name").lowercase()
    val platformInclude = File(jniInclude, if (os.contains("mac")) "darwin" else "linux")
    val lib = rawVideoJniDir.get().file(if (os.contains("mac")) "libbionz_raw.dylib" else "libbionz_raw.so").asFile
    val sources = listOf("raw_video.cpp", "raw_video_jni.cpp").map { file("src/main/cpp/$it") }
    onlyIf { File(jniInclude, "jni.h").isFile }
    inputs.files(sources + file("src/main/cpp/raw_video.h"))
    outputs.file(lib)
    doFirst { lib.parentFile.mkdirs() }
    commandLine(
        listOf("c++", "-std=c++17", "-O2", "-pthread", "-shared", "-fPIC",
            "-I${jniInclude.absolutePath}", "-I${platformInclude.absolutePath}", "-o", lib.absolutePath) +
            sources.map { it.absolutePath }
    )
}
tasks.matching { it.name.startsWith("test") && it.name.endsWith("UnitTest") }.configureEach {
    dependsOn(arwDecoderHostTest, rawVideoHostTest, buildRawVideoJniHost)
    if (this is Test) {
        systemProperty("java.library.path", rawVideoJniDir.get().asFile.absolutePath)
        // Opt-in: the whole real clip (C0016) for RawVideoEngineAdapterTest.
        systemProperty("rawVideoSamples", System.getProperty("rawVideoSamples") ?: "")
        // Opt-in: a clip folder written by the camera sound module's host simulation (rl_son, RLS_DUMP) for ClipAudioTest.
        systemProperty("rlaSample", System.getProperty("rlaSample") ?: "")
        // Opt-in: real RawLive clips reconstructed end to end (RawLiveReconstructionTest).
        for (k in listOf("rawLiveClips", "rawLiveOut", "rawLiveDng")) systemProperty(k, System.getProperty(k) ?: "")
    }
}

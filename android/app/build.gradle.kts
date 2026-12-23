import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseKeyFile = rootProject.file("key.properties")
val releaseKeys = Properties().apply {
    if (releaseKeyFile.exists()) releaseKeyFile.inputStream().use { load(it) }
}

android {
    namespace = "com.muselo.app"
    // Toolchain and min/target SDK changes are documented in docs/RELEASE.md.
    compileSdk = 36
    ndkVersion = "27.0.12077973"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = providers.gradleProperty("applicationIdOverride").orElse("com.muselo.app").get()
        // Flutter 3.47 sets this to 24 (Android 7.0); the original API 21 minimum is no longer supported.
        minSdk = flutter.minSdkVersion
        // Flutter release engines exist for these ABIs. QuickJS also ships
        // x86, but exposing that ABI alone would produce an unlaunchable APK.
        // `flutter build apk --split-per-abi` sets splits.abi to the same three ABIs
        // (and AGP rejects ndk.abiFilters alongside it), so only filter for the
        // universal APK / app bundle.
        if (!providers.gradleProperty("split-per-abi").isPresent) {
            ndk {
                abiFilters += setOf("armeabi-v7a", "arm64-v8a", "x86_64")
            }
        }
        // 原项目为 29（requestLegacyExternalStorage）。targetSdk 过低时系统安装器会提示
        // 「针对旧版 Android 开发，不包含隐私保护功能」，因此升到 35；Android 11+ 上的整盘
        // 文件读写改由「所有文件访问权限」（MANAGE_EXTERNAL_STORAGE）保证。
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildFeatures {
        buildConfig = true
    }

    signingConfigs {
        if (releaseKeyFile.exists()) {
            create("flutterRelease") {
                storeFile = file(releaseKeys.getProperty("storeFile"))
                storePassword = releaseKeys.getProperty("storePassword")
                keyAlias = releaseKeys.getProperty("keyAlias")
                keyPassword = releaseKeys.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("flutterRelease")
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }

    lint {
        // 非 Google Play 分发：targetSdk 不随 Play 要求滚动升级
        disable += "ExpiredTargetSdkVersion"
    }

    packaging {
        resources {
            excludes += setOf(
                "META-INF/DEPENDENCIES", "META-INF/LICENSE*", "META-INF/NOTICE*",
                // 运行时不读的构建元数据：库版本号、Kotlin 模块与内建类型描述、协程调试探针。
                "META-INF/*.version", "META-INF/*.kotlin_module", "META-INF/version-control-info.textproto",
                "META-INF/com/android/build/gradle/app-metadata.properties", "kotlin/**", "DebugProbesKt.bin",
            )
        }
    }
}

tasks.configureEach {
    if (name == "preReleaseBuild") {
        doFirst {
            check(releaseKeyFile.exists()) { "Release signing requires android/key.properties; debug signing is not a release fallback." }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("androidx.core:core:1.16.0")
    implementation("androidx.documentfile:documentfile:1.1.0")
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}

// file_picker only uses Tika to guess the MIME type in saveFile, which Android
// replaces with the native createDocument picker (log viewer).
configurations.configureEach {
    exclude(group = "org.apache.tika")
}

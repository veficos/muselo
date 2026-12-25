import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    // Flutter Gradle 插件必须在 Android、Kotlin 插件之后应用。
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseKeyFile = rootProject.file("key.properties")
val releaseKeys = Properties().apply {
    if (releaseKeyFile.exists()) releaseKeyFile.inputStream().use { load(it) }
}

android {
    namespace = "com.muselo.app"
    // 工具链与 min/target SDK 的调整记录在 docs/RELEASE.md。
    compileSdk = 36
    ndkVersion = "27.0.12077973"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = providers.gradleProperty("applicationIdOverride").orElse("com.muselo.app").get()
        // Flutter 3.47 把下限定为 24（Android 7.0），原项目的 API 21 已不再支持。
        minSdk = flutter.minSdkVersion
        // 只保留有 Flutter release 引擎的 ABI。QuickJS 虽然也带 x86，但单独暴露它会打出无法启动的 APK。
        // `flutter build apk --split-per-abi` 会把 splits.abi 设成同样三个 ABI，且 AGP 不允许它与
        // ndk.abiFilters 并存，所以只在通用 APK / app bundle 构建时加过滤。
        if (!providers.gradleProperty("split-per-abi").isPresent) {
            ndk {
                abiFilters += setOf("armeabi-v7a", "arm64-v8a", "x86_64")
            }
        }
        // 原项目为 29（依赖 requestLegacyExternalStorage）。targetSdk 过低时系统安装器会提示
        // 「针对旧版 Android 开发，不包含隐私保护功能」，故升到 35；Android 11+ 的整盘文件读写
        // 改由「所有文件访问权限」（MANAGE_EXTERNAL_STORAGE）保证。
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
        // 不走 Google Play 分发，targetSdk 不必跟随 Play 的要求逐年升级。
        disable += "ExpiredTargetSdkVersion"
    }

    packaging {
        resources {
            excludes += setOf(
                "META-INF/DEPENDENCIES", "META-INF/LICENSE*", "META-INF/NOTICE*",
                // 运行时不读取的构建元数据：库版本号、Kotlin 模块与内建类型描述、协程调试探针。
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

// file_picker 只在 saveFile 里用 Tika 猜 MIME；Android 上该流程已换成原生 createDocument
// 选择器（日志查看页），因此整体排除 Tika。
configurations.configureEach {
    exclude(group = "org.apache.tika")
}

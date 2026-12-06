import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

// 与主题版共用同一把 release keystore（主题版/壁纸版可互相覆盖安装并保留数据）。
// key.properties 不入库；文件不存在时（如 CI/其他机器）自动回退 debug 签名。
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

// 迁移包开关：release 编译但用 debug（旧）签名，给早先装过 debug 签名包的用户覆盖安装，
// 避免 INSTALL_FAILED_UPDATE_INCOMPATIBLE。默认关闭，普通 release 一律用 release 签名。
// 开启方式：环境变量 ORG_GRADLE_PROJECT_legacyDebugSign=true 或 -PlegacyDebugSign=true
val legacyDebugSign =
    (project.findProperty("legacyDebugSign") as String?)?.toBoolean() == true

android {
    namespace = "com.qlapp.qinglong_app"
    // permission_handler_android 已要求 compileSdk 37（本机 SDK 已装 android-37）
    compileSdk = 37
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    defaultConfig {
        applicationId = "com.qlapp.qinglong_app"
        minSdk = flutter.minSdkVersion
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // ABI 由 Flutter 插件根据 --target-platform 自动配置，
        // 构建命令统一传 android-arm64（见根目录构建脚本/说明）。
        // 不要手动设置 splits/ndk.abiFilters，避免与 Flutter 插件冲突。
    }

    buildTypes {
        release {
            // 启用 R8 代码矮化 + 资源压缩，减小 APK 体积、tree-shaking 优化
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            signingConfig =
                if (legacyDebugSign) {
                    // 迁移包：保持旧 debug 签名，让旧用户能覆盖安装
                    signingConfigs.getByName("debug")
                } else if (keystorePropertiesFile.exists()) {
                    signingConfigs.getByName("release")
                } else {
                    signingConfigs.getByName("debug")
                }
        }
    }

    // 渠道：prod=正式包（构建脚本必须传 --flavor prod，名字不能叫 main——与 main 源集冲突会炸 assets 合并任务）；
    // demo=并装演示包，包名加 .demo 后缀、独立桌面名，与正式应用共存互不覆盖
    flavorDimensions += "channel"
    productFlavors {
        create("prod") {
            dimension = "channel"
            manifestPlaceholders["appLabel"] = "青龙客户端"
        }
        create("demo") {
            dimension = "channel"
            applicationIdSuffix = ".demo"
            versionNameSuffix = "-demo"
            manifestPlaceholders["appLabel"] = "青龙Demo"
        }
    }

    lint {
        abortOnError = false
        checkReleaseBuilds = false
    }
}

// Kotlin 2.4 起 kotlinOptions.jvmTarget 已废弃并报错，改用 compilerOptions DSL
kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_11)
    }
}

dependencies {
    implementation("androidx.appcompat:appcompat:1.6.1")
    // 金标联盟公平调度：ProcessLifecycleOwner 用于监听应用前后台切换
    // 当应用进入后台时，Flutter 端可暂停 Timer.periodic 轮询，避免无意义占用 CPU
    implementation("androidx.lifecycle:lifecycle-process:2.6.2")
}

flutter {
    source = "../.."
}

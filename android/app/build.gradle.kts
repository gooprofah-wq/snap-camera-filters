import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val localProperties = Properties().apply {
    val localPropertiesFile = rootProject.file("local.properties")
    if (localPropertiesFile.exists()) {
        localPropertiesFile.inputStream().use { load(it) }
    }
}

val snapLensGroupId: String =
    localProperties.getProperty("snap.camerakit.lensGroupId") ?: ""
val snapAppId: String =
    localProperties.getProperty("snap.camerakit.appId") ?: ""
val snapStagingToken: String =
    localProperties.getProperty("snap.camerakit.stagingApiToken") ?: ""
val snapProductionToken: String =
    localProperties.getProperty("snap.camerakit.productionApiToken") ?: snapStagingToken

android {
    namespace = "com.snapnadeen.snap_nadeen"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.snapnadeen.snap_nadeen"
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        manifestPlaceholders["cameraKitApiToken"] = snapStagingToken
        manifestPlaceholders["cameraKitStagingApiToken"] = snapStagingToken
        manifestPlaceholders["cameraKitProductionApiToken"] = snapProductionToken
        manifestPlaceholders["cameraKitAppId"] = snapAppId
        manifestPlaceholders["cameraKitLensGroupId"] = snapLensGroupId
    }

    buildTypes {
        debug {
            manifestPlaceholders["cameraKitApiToken"] = snapStagingToken
        }
        release {
            // Use Staging token by default for debug-signed release APKs so Snap servers
            // authenticate immediately; Production token is also passed for runtime switching.
            manifestPlaceholders["cameraKitApiToken"] = snapStagingToken
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

val cameraKitVersion = "1.51.0"
val media3Version = "1.9.2"

dependencies {
    implementation("com.snap.camerakit:camerakit:$cameraKitVersion")
    implementation("com.snap.camerakit:camerakit-kotlin:$cameraKitVersion")
    implementation("com.snap.camerakit:support-camerax:$cameraKitVersion")

    // Media3 Transformer (aligned with video_player_android 1.9.2) for native audio/video mixing
    implementation("androidx.media3:media3-transformer:$media3Version")
    implementation("androidx.media3:media3-effect:$media3Version")
    implementation("androidx.media3:media3-common:$media3Version")
}

flutter {
    source = "../.."
}

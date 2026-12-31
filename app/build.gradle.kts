plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.bwpexperts.cctvtv"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.bwpexperts.cctvtv"
        minSdk = 24
        targetSdk = 35
        versionCode = 26
        versionName = "5.6"
        ndk {
            // 32-bit ARM runs on every Android TV (also 64-bit ones) and keeps the APK small
            abiFilters += listOf("armeabi-v7a")
        }
    }

    // One permanent signing key for every build (kept in GitHub Secrets, never in the repo),
    // so each new APK installs as an update over the old one.
    val ksPath = System.getenv("HOMECCTV_KEYSTORE_PATH")
    val ksPass = System.getenv("HOMECCTV_KEYSTORE_PASSWORD")
    val hasKey = !ksPath.isNullOrBlank() && !ksPass.isNullOrBlank() && file(ksPath).exists()
    signingConfigs {
        create("release") {
            if (hasKey) {
                storeFile = file(ksPath!!)
                storePassword = ksPass
                keyAlias = "homecctv"
                keyPassword = ksPass
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = if (hasKey) signingConfigs.getByName("release") else signingConfigs.getByName("debug")
        }
    }

    packaging {
        // compress the native libraries inside the APK (much smaller download)
        jniLibs.useLegacyPackaging = true
    }

    androidResources {
        noCompress += "tflite"
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = "17"
    }
}

dependencies {
    implementation("org.videolan.android:libvlc-all:3.5.1")
    implementation("androidx.core:core:1.13.1")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    implementation("com.google.zxing:core:3.5.3")
    implementation("com.google.mediapipe:tasks-vision:0.10.14")
}

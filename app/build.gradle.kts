plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.bwpexperts.cctvtv"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.bwpexperts.cctvtv"
        minSdk = 21
        targetSdk = 35
        versionCode = 15
        versionName = "4.2.1"
        ndk {
            abiFilters += listOf("armeabi-v7a", "arm64-v8a")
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
}

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

val site = "https://bot.bwpexperts.com" // the only place where the address of the server is written
val key = System.getenv("KEYSTORE_FILE")

android {
    namespace = "com.bwpexperts.botportal"
    compileSdk = 35
    defaultConfig {
        minSdk = 24
        targetSdk = 35
        versionCode = (System.getenv("BUILD_NUMBER") ?: "1").toInt()
        versionName = "1.0." + (System.getenv("BUILD_NUMBER") ?: "1")
        buildConfigField("String", "SITE", "\"$site\"")
    }
    buildFeatures { buildConfig = true }
    flavorDimensions += "who"
    productFlavors {
        create("user") {
            dimension = "who"
            applicationId = "com.bwpexperts.botportal"
            buildConfigField("String", "START", "\"/portal\"")
            buildConfigField("boolean", "ALERTS", "true")
        }
        create("admin") {
            dimension = "who"
            applicationId = "com.bwpexperts.botportal.admin"
            buildConfigField("String", "START", "\"/admin\"")
            buildConfigField("boolean", "ALERTS", "false")
        }
    }
    signingConfigs {
        if (!key.isNullOrEmpty()) create("own") {
            storeFile = file(key)
            storePassword = System.getenv("KEYSTORE_PASSWORD")
            keyAlias = System.getenv("KEY_ALIAS")
            keyPassword = System.getenv("KEY_PASSWORD")
        }
    }
    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.findByName("own") ?: signingConfigs.getByName("debug")
        }
    }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    kotlinOptions { jvmTarget = "17" }
}

dependencies {
    implementation("androidx.activity:activity-ktx:1.9.3")
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.work:work-runtime-ktx:2.10.0")
}

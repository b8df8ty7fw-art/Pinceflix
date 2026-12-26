plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "com.pinceflix.app"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.pinceflix.app"
        minSdk = 24
        targetSdk = 35
        versionCode = 131
        versionName = "3.77.0"
        resourceConfigurations += listOf("fr")
    }

    signingConfigs {
        create("release") {
            val ksPath = System.getenv("PINCEFLIX_KEYSTORE_PATH") ?: "pinceflix-release.jks"
            val ksFile = file(ksPath)
            if (ksFile.exists()) {
                storeFile = ksFile
                storePassword = System.getenv("PINCEFLIX_KEYSTORE_PASS") ?: "pinceflix2026"
                keyAlias = System.getenv("PINCEFLIX_KEY_ALIAS") ?: "pinceflix"
                keyPassword = System.getenv("PINCEFLIX_KEY_PASS") ?: "pinceflix2026"
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            isShrinkResources = false
            val relCfg = signingConfigs.findByName("release")
            signingConfig = if (relCfg?.storeFile?.exists() == true) relCfg else signingConfigs.getByName("debug")
        }
        debug {
            isMinifyEnabled = false
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    packaging {
        resources {
            excludes += "/META-INF/{AL2.0,LGPL2.1}"
        }
    }
}

dependencies {
    val composeBom = platform("androidx.compose:compose-bom:2025.01.01")
    implementation(composeBom)

    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.activity:activity-compose:1.10.0")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.8.7")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.8.7")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7")

    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-graphics")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")

    // Media3 ExoPlayer + HLS + OkHttp + Jellyfin FFmpeg Audio/Codec Decoder (AC3, E-AC3, DTS, TrueHD, FLAC, MKV!)
    implementation("androidx.media3:media3-exoplayer:1.6.1")
    implementation("androidx.media3:media3-exoplayer-hls:1.6.1")
    implementation("androidx.media3:media3-ui:1.6.1")
    implementation("androidx.media3:media3-datasource-okhttp:1.6.1")
    implementation("org.jellyfin.media3:media3-ffmpeg-decoder:1.6.1+2")

    // Networking, Images & QR Codes
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    implementation("io.coil-kt:coil-compose:2.7.0")
    implementation("com.google.zxing:core:3.5.3")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
}

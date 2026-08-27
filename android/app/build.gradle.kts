plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

val mlangePersonalKey = providers.gradleProperty("MLANGE_PERSONAL_KEY").orElse("").get()

android {
    namespace = "com.zeticai.demo.livetranslatehymt2"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.zeticai.demo.livetranslatehymt2"
        minSdk = 31
        targetSdk = 35
        versionCode = 1
        versionName = "1.0"
        buildConfigField("String", "MLANGE_PERSONAL_KEY", "\"$mlangePersonalKey\"")
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    packaging {
        jniLibs.useLegacyPackaging = true
    }
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2024.12.01"))
    implementation("androidx.activity:activity-compose:1.10.0")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-tooling-preview")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.8.7")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    implementation("com.zeticai.mlange:mlange:1.10.0") {
        // Hy-MT2 uses Melange's LLM runtime. Moonshine supplies the ONNX Runtime
        // needed for its streaming ASR, so do not package a second copy of the
        // generic Melange ONNX backend with the same native library filename.
        exclude(group = "com.zeticai.mlange.backend", module = "ort_runtime")
    }
    implementation("ai.moonshine:moonshine-voice:0.1.5")
    debugImplementation("androidx.compose.ui:ui-tooling")
}

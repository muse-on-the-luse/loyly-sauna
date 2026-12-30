plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "ch.loyly.sauna"
    compileSdk = 36 // connect-client 1.1.0 requires compiling against API 36+

    defaultConfig {
        // NOTE: applicationId can be changed freely before the first Play
        // upload, and never afterwards.
        applicationId = "ch.loyly.sauna"
        minSdk = 30 // Wear OS 3
        targetSdk = 35 // Wear OS Play minimum for new apps/updates
        versionCode = 1
        versionName = "1.0.0"

        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    buildTypes {
        release {
            // No signing config in the repo: create an upload key locally
            // (see README) and sign the AAB before Play submission.
            isMinifyEnabled = false
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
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
    }
    packaging {
        resources {
            excludes += "/META-INF/{AL2.0,LGPL2.1}"
        }
    }
}

dependencies {
    val composeBom = platform("androidx.compose:compose-bom:2024.12.01")
    implementation(composeBom)
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-graphics")
    implementation("androidx.compose.foundation:foundation")
    // Compose for Wear OS (material + foundation: pager, rotary crown)
    implementation("androidx.wear.compose:compose-material:1.4.1")
    implementation("androidx.wear.compose:compose-foundation:1.4.1")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.8.7")
    // Live heart rate during the exercise session
    implementation("androidx.health:health-services-client:1.0.0")
    // HealthServicesManager uses ListenableFuture directly; health-services
    // only brings it in at runtime, so declare it for the compile classpath.
    implementation("com.google.guava:guava:32.1.2-android")
    // Saving the finished workout (ExerciseSessionRecord + HeartRateRecord)
    implementation("androidx.health.connect:connect-client:1.1.0")
    // Ongoing Activity (watch-face / recents chip while a visit runs)
    implementation("androidx.wear:wear-ongoing:1.0.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")

    testImplementation("junit:junit:4.13.2")
}

import java.util.Base64
import java.util.Properties

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
    alias(libs.plugins.ksp)
    alias(libs.plugins.hilt)
    alias(libs.plugins.room)
}

val keys = Properties().apply {
    rootProject.file("keys.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
}

fun key(flavor: String, name: String): String =
    (keys.getProperty("$flavor.$name") ?: keys.getProperty(name) ?: "").trim()

android {
    namespace = "id.nama.hiqeo"
    compileSdk = 36

    defaultConfig {
        applicationId = "id.nama.hiqeo"
        minSdk = 26
        targetSdk = 36
        versionCode = 1
        versionName = "0.1.0"
    }

    buildFeatures {
        compose = true
        buildConfig = true
        resValues = true
    }

    flavorDimensions += "env"
    productFlavors {
        listOf("dev", "staging", "prod").forEach { flavor ->
            create(flavor) {
                dimension = "env"
                // devRelease bisa dipasang di HP untuk menilai kecepatan: APK debug dijalankan ART tanpa kompilasi, jadi jauh lebih lambat.
                if (flavor == "dev") signingConfig = signingConfigs.getByName("debug")
                if (flavor != "prod") {
                    applicationIdSuffix = ".$flavor"
                    versionNameSuffix = "-$flavor"
                }
                resValue("string", "app_name", if (flavor == "prod") "Hiqeo" else "Hiqeo $flavor")
                buildConfigField("String", "HIQEO_API_BASE_URL", "\"${key(flavor, "HIQEO_API_BASE_URL")}\"")
                buildConfigField("String", "GOOGLE_WEB_CLIENT_ID", "\"${key(flavor, "GOOGLE_WEB_CLIENT_ID")}\"")
                buildConfigField("boolean", "ENABLE_APPLE_SIGN_IN", (key(flavor, "ENABLE_APPLE_SIGN_IN") == "true").toString())
                val mapboxToken = key(flavor, "MAPBOX_ACCESS_TOKEN")
                // Token rahasia sk. bisa diekstrak dari APK; hanya token publik pk. yang boleh dibundel.
                require(!mapboxToken.startsWith("sk.")) { "MAPBOX_ACCESS_TOKEN ($flavor) harus token publik pk., bukan sk." }
                buildConfigField("String", "MAPBOX_ACCESS_TOKEN", "\"$mapboxToken\"")
                // Kunci publik Ed25519 (base64url, 32 byte) penerbit entitlement Plus. Kosong: build release menolak semua token.
                val plusPublicKey = key(flavor, "PLUS_PUBLIC_KEY")
                require(plusPublicKey.isEmpty() || Base64.getUrlDecoder().decode(plusPublicKey.trimEnd('=')).size == 32) {
                    "PLUS_PUBLIC_KEY ($flavor) harus kunci publik Ed25519 32 byte dalam base64url."
                }
                buildConfigField("String", "PLUS_PUBLIC_KEY", "\"$plusPublicKey\"")
                // Nilai publik dari google-services.json (tanpa plugin google-services). Kosong berarti push nonaktif.
                listOf("FIREBASE_APP_ID", "FIREBASE_API_KEY", "FIREBASE_PROJECT_ID", "FIREBASE_GCM_SENDER_ID").forEach {
                    buildConfigField("String", it, "\"${key(flavor, it)}\"")
                }
            }
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    testOptions {
        unitTests.isIncludeAndroidResources = true
    }
}

room {
    schemaDirectory("$projectDir/schemas")
}

dependencies {
    implementation(platform(libs.compose.bom))
    implementation(libs.compose.ui)
    implementation(libs.compose.material3)
    implementation(libs.activity.compose)
    implementation(libs.lifecycle.runtime.compose)
    implementation(libs.lifecycle.viewmodel.ktx)
    implementation(libs.lifecycle.process)
    implementation(libs.navigation.compose)

    implementation(libs.hilt.android)
    implementation(libs.hilt.lifecycle.viewmodel.compose)
    implementation(libs.hilt.work)
    ksp(libs.hilt.compiler)
    ksp(libs.hilt.androidx.compiler)

    implementation(libs.work.runtime.ktx)
    implementation(libs.play.services.location)
    implementation(platform(libs.firebase.bom))
    implementation(libs.firebase.messaging)

    implementation(libs.room.runtime)
    implementation(libs.room.ktx)
    ksp(libs.room.compiler)

    implementation(libs.datastore.preferences)
    implementation(libs.tink.android)

    implementation(libs.okhttp)
    implementation(libs.retrofit)
    implementation(libs.retrofit.kotlinx.serialization)
    implementation(libs.kotlinx.serialization.json)

    implementation(libs.credentials)
    implementation(libs.credentials.play.services)
    implementation(libs.googleid)
    implementation(libs.browser)
    implementation(libs.webkit)
    implementation(libs.coil.compose)
    implementation(libs.coil.network.okhttp)
    implementation(libs.exifinterface)
    implementation(libs.media3.exoplayer)
    implementation(libs.media3.ui)
    implementation(libs.media3.transformer)
    implementation(libs.media3.effect)

    implementation(libs.mapbox.maps)
    implementation(libs.haze)

    testImplementation(libs.junit)
    testImplementation(libs.robolectric)
    testImplementation(libs.androidx.test.core)
    testImplementation(libs.okhttp.mockwebserver)
    testImplementation(libs.kotlinx.coroutines.test)
    testImplementation(libs.work.testing)
}

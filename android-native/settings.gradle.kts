import java.util.Properties

pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}
plugins {
    id("org.gradle.toolchains.foojay-resolver-convention") version "1.0.0"
}

// Repo release Mapbox publik; token unduhan opsional (env atau keys.properties), tidak pernah masuk APK.
val mapboxDownloadsToken: String = System.getenv("MAPBOX_DOWNLOADS_TOKEN")?.trim().orEmpty().ifEmpty {
    val file = File(rootDir, "keys.properties")
    if (!file.exists()) "" else Properties().apply { file.inputStream().use { load(it) } }
        .getProperty("MAPBOX_DOWNLOADS_TOKEN").orEmpty().trim()
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
        maven("https://api.mapbox.com/downloads/v2/releases/maven") {
            if (mapboxDownloadsToken.isNotEmpty()) {
                authentication { create<BasicAuthentication>("basic") }
                credentials {
                    username = "mapbox"
                    password = mapboxDownloadsToken
                }
            }
            content { includeGroupByRegex("com\\.mapbox.*") }
        }
    }
}

rootProject.name = "hiqeo-android"
include(":app")

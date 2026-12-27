pluginManagement {
    resolutionStrategy {
        eachPlugin {
            // Resolve the implementation directly when the root requests a
            // version. The marker POM intermittently fails to resolve on CI.
            if (requested.id.id == "org.jetbrains.kotlin.plugin.compose" && requested.version != null) {
                useModule("org.jetbrains.kotlin:compose-compiler-gradle-plugin:${requested.version}")
            }
        }
    }
    repositories {
        google()
        // Decision 1720: Google's Maven Central mirror first. GitHub Actions'
        // shared egress IPs often get HTTP 429 from repo.maven.apache.org, and
        // Gradle fails at once on a 429 instead of trying the next repository.
        // mavenCentral() stays right after it as the fallback.
        maven("https://maven-central.storage-download.googleapis.com/maven2/")
        mavenCentral()
        gradlePluginPortal()
    }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        // Decision 1720: the same mirror first, as for the plugins above.
        maven("https://maven-central.storage-download.googleapis.com/maven2/")
        mavenCentral()
    }
}
rootProject.name = "RailwayGameAndroid"
include(":app")
// Decision 2232: Google Play Asset Delivery on-demand regional asset packs (4 / 100 quota).
include(":pack_hongkong")
include(":pack_kyushu")
include(":pack_kansai")
include(":pack_rovaniemi")
// Decision 2287: Taiwan's 3D landmarks, an install-time pack that comes with the game (5 / 100 quota).
include(":pack_taiwan_3d")

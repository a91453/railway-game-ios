// Decision 1117. Kotlin is the Android Gradle plugin's own (built in since
// 9.0, so no org.jetbrains.kotlin.android); the Compose compiler plugin's
// version is the Kotlin version the build uses.
plugins {
    id("com.android.application") version "9.5.3" apply false
    id("com.android.asset-pack") version "9.5.3" apply false
    id("org.jetbrains.kotlin.plugin.compose") version "2.5.0" apply false
}

package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * Decision 1737: what Google Play's Data safety answers rest on. The app's
 * manifest removes the location, Wi-Fi state and advertising-id permissions
 * MapLibre's library manifest would merge in; every merged manifest the build
 * made holds none of them; the release build keeps its native symbol table.
 */
class PlayComplianceGuardTest {
    private val appDir: File = File(StringsAndWiringTestSources.mainDir().absoluteFile, "../..").canonicalFile

    private val forbidden = listOf(
        "android.permission.ACCESS_FINE_LOCATION",
        "android.permission.ACCESS_COARSE_LOCATION",
        "android.permission.ACCESS_WIFI_STATE",
        "com.google.android.gms.permission.AD_ID",
    )

    private val allowed = setOf(
        "android.permission.INTERNET",
        "android.permission.ACCESS_NETWORK_STATE",
        // Decision 2232: normal (non-dangerous, non-Data-safety) permissions merged by
        // com.google.android.play:asset-delivery:2.3.0 (ExtractionForegroundService + WorkManager).
        "android.permission.FOREGROUND_SERVICE",
        "android.permission.FOREGROUND_SERVICE_DATA_SYNC",
        "android.permission.WAKE_LOCK",
        "android.permission.RECEIVE_BOOT_COMPLETED",
        // Decision 2556: Google Play's own purchase permission, merged by billing-ktx:8.3.0. It is a
        // normal permission: it asks the player nothing and reads nothing about them.
        "com.android.vending.BILLING",
        "io.github.a91453.railwaygame.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION",
    )

    private fun permissionsOf(manifest: String): Set<String> =
        Regex("""<uses-permission(?:-sdk-\d+)?\b[^>]*android:name="([^"]+)"""")
            .findAll(manifest).map { it.groupValues[1] }.toSet()

    @Test
    fun theManifestRemovesEveryForbiddenPermission_andAsksForNoneItself() {
        val manifest = File(StringsAndWiringTestSources.mainDir(), "AndroidManifest.xml").readText()
        assertTrue(manifest.contains("""xmlns:tools="http://schemas.android.com/tools""""))
        for (permission in forbidden) {
            val removal = Regex(
                """<uses-permission\s+android:name="${Regex.escape(permission)}"\s+tools:node="remove"\s*/>""",
            )
            assertTrue("$permission is not removed", removal.containsMatchIn(manifest))
        }
        // Every uses-permission the app's own manifest names is a removal.
        val declarations = Regex("""<uses-permission\b[^>]*>""").findAll(manifest).map { it.value }.toList()
        assertEquals(forbidden.size, declarations.size)
        assertTrue(declarations.all { it.contains("""tools:node="remove"""") })
    }

    @Test
    fun everyMergedManifest_holdsNoForbiddenPermission() {
        val build = File(appDir, "build")
        val merged = listOf("intermediates/merged_manifest", "intermediates/merged_manifests")
            .map { File(build, it) }
            .filter { it.isDirectory }
            .flatMap { dir -> dir.walkTopDown().filter { it.isFile && it.name == "AndroidManifest.xml" }.toList() }
        val reports = File(build, "reports/manifestPermissions").listFiles { f -> f.name.endsWith(".txt") }.orEmpty().toList()
        // The test task depends on the verify tasks (build.gradle.kts), which make both.
        assertTrue("no merged manifest was made under ${build.path}", merged.isNotEmpty())
        assertTrue("no permission report under ${build.path}", reports.map { it.nameWithoutExtension }.containsAll(listOf("debug", "release")))
        for (file in merged) {
            val declared = permissionsOf(file.readText())
            val found = declared.intersect(forbidden.toSet())
            assertTrue("${file.path} holds $found", found.isEmpty())
            val unexpected = declared - allowed
            assertTrue("${file.path} holds unexpected permission(s) $unexpected", unexpected.isEmpty())
        }
        for (report in reports) {
            val declared = report.readLines().filter { it.isNotBlank() }.toSet()
            assertTrue("${report.path} holds a forbidden permission", declared.intersect(forbidden.toSet()).isEmpty())
            val unexpected = declared - allowed
            assertTrue("${report.path} holds unexpected permission(s) $unexpected", unexpected.isEmpty())
            assertTrue("${report.path}: $declared", "android.permission.INTERNET" in declared)
        }
    }

    @Test
    fun theBuildVerifiesMergedManifests_andReleaseKeepsItsSymbolTable() {
        val gradle = File(appDir, "build.gradle.kts").readText()
        assertTrue(gradle.contains("abstract class VerifyMergedManifestPermissions"))
        assertTrue(gradle.contains("SingleArtifact.MERGED_MANIFEST"))
        for (permission in forbidden) assertTrue(permission, gradle.contains("\"$permission\""))
        assertTrue(gradle.contains("abstract val allowed: SetProperty<String>"))
        assertTrue(gradle.contains("\"android.permission.INTERNET\""))
        assertTrue(gradle.contains("\"android.permission.ACCESS_NETWORK_STATE\""))
        assertTrue(gradle.contains("DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION"))
        assertTrue(gradle.contains("not in allowlist"))
        assertTrue(gradle.contains("""val verifyManifestPermissionGuard = tasks.register("verifyManifestPermissionGuard")"""))
        assertTrue(gradle.contains("dependsOn(verifyManifestPermissionGuard)"))
        val release = gradle.substringAfter("getByName(\"release\") {").substringBefore("\n        }\n")
        assertTrue(Regex("""ndk\s*\{[^}]*debugSymbolLevel\s*=\s*"SYMBOL_TABLE"[^}]*}""").containsMatchIn(release))
        // Decision 2232 & 2556: official Play Asset Delivery and Play Billing are allowlisted, each once;
        // Play Services Ads and anything that reads an advertising id remain strictly forbidden.
        val dependencies = Regex("""implementation\("([^"$]+)"\)""").findAll(gradle).map { it.groupValues[1] }.toList()
        for (library in listOf("com.google.android.play:asset-delivery-ktx:", "com.android.billingclient:billing-ktx:")) {
            assertEquals(library, 1, dependencies.count { it.startsWith(library) })
        }
        assertEquals(1, dependencies.count { it.startsWith("com.android.billingclient") })
        assertEquals("only Play's purchase permission is added", 1, Regex("com\\.android\\.vending\\.[A-Z_]+").findAll(gradle).count())
        for (library in listOf("play-services-ads", "play-services-appset", "user-messaging-platform")) {
            assertFalse(library, gradle.contains(library))
        }
    }

    @Test
    fun playAssetDeliveryModules_registerFourOnDemandRegionalPacks_andTaiwansInstallTimeOne_withinQuota() {
        val androidDir = appDir.parentFile!!.canonicalFile
        val settings = File(androidDir, "settings.gradle.kts").readText()
        val appGradle = File(appDir, "build.gradle.kts").readText()
        val expectedModules = listOf(":pack_hongkong", ":pack_kyushu", ":pack_kansai", ":pack_rovaniemi")
        assertEquals(expectedModules, PlayRegionalAssetPack.GRADLE_MODULE_PATHS)
        val installTimeModules = listOf(":pack_taiwan_3d")
        assertEquals(installTimeModules, PlayInstallTimeAssetPack.GRADLE_MODULE_PATHS)
        assertTrue("PAD module count must not exceed Play quota", expectedModules.size <= PlayRegionalAssetPack.PLAY_ASSET_PACK_QUOTA)

        for (module in expectedModules + installTimeModules) {
            assertTrue("settings.gradle.kts missing $module", settings.contains("""include("$module")"""))
            assertTrue("app/build.gradle.kts missing $module in assetPacks", appGradle.contains("\"$module\""))
        }
        assertTrue(
            "app/build.gradle.kts must register all 4 assetPacks",
            appGradle.contains("""assetPacks += listOf(":pack_hongkong", ":pack_kyushu", ":pack_kansai", ":pack_rovaniemi")"""),
        )
        assertTrue("app/build.gradle.kts must register Taiwan's pack", appGradle.contains("""assetPacks += listOf(":pack_taiwan_3d")"""))

        val declaredPacks = Regex("""include\("(:pack_[^"]+)"\)""").findAll(settings).map { it.groupValues[1] }.toList()
        assertEquals(expectedModules + installTimeModules, declaredPacks)
        assertTrue(declaredPacks.size <= PlayRegionalAssetPack.PLAY_ASSET_PACK_QUOTA)

        val seenAssetPaths = HashMap<String, String>()
        // Decision 2287: Taiwan's comes with the game, the others when the player asks.
        val deliveries = PlayRegionalAssetPack.entries.map { it.packName to "on-demand" } +
            PlayInstallTimeAssetPack.entries.map { it.packName to "install-time" }
        for ((packName, delivery) in deliveries) {
            val moduleDir = File(androidDir, packName)
            val buildFile = File(moduleDir, "build.gradle.kts")
            assertTrue("${buildFile.path} missing", buildFile.isFile)
            val text = buildFile.readText()
            assertTrue("$packName must apply com.android.asset-pack", text.contains("""id("com.android.asset-pack")"""))
            assertTrue("$packName packName mismatch", text.contains("""packName.set("$packName")"""))
            assertTrue("$packName must use $delivery delivery", text.contains("""deliveryType.set("$delivery")"""))
            val assetsDir = File(moduleDir, "src/main/assets")
            assertTrue("$packName metadata file missing", File(assetsDir, "${packName}_meta.json").isFile)
            // bundletool forbids different content at the same relative asset path across modules.
            for (file in assetsDir.walkTopDown().filter { it.isFile }) {
                val rel = file.relativeTo(assetsDir).invariantSeparatorsPath
                val previous = seenAssetPaths.put(rel, packName)
                assertTrue("Duplicate asset path $rel in $packName and $previous", previous == null)
            }
        }

        // Pure-Kotlin PAD abstraction stays free of Android/Play imports and public CDN URLs.
        val padContract = StringsAndWiringTestSources.source("PlayAssetPackDeliverySource.kt")
        assertFalse(Regex("""^import (android|com\.)""", RegexOption.MULTILINE).containsMatchIn(padContract))
        assertFalse(padContract.contains("http://"))
        assertFalse(padContract.contains("https://"))

        // GameScreen uses Play Asset Delivery with zero hardcoded public CDN manifest URLs.
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue(screen.contains("PlayAssetDeliveryFactory.create(context)"))
        assertTrue(screen.contains("playAssetDelivery = playAssetDelivery,"))
        assertTrue(screen.contains("sceneManifestUrl = null,") && screen.contains("basemapManifestUrl = null,"))
    }
}

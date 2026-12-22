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
        assertTrue(Regex("""ndk\s*\{\s*debugSymbolLevel\s*=\s*"SYMBOL_TABLE"\s*}""").containsMatchIn(release))
        // No Play library came in with it.
        for (library in listOf("com.android.billingclient", "com.google.android.play:asset-delivery", "play-services-ads")) {
            assertFalse(library, gradle.contains(library))
        }
    }
}

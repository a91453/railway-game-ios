package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * Decision 1739: the release bundle's version and upload key come from outside
 * (the key from the environment only), build-jnilibs.sh can keep the libraries
 * unstripped for Play's native debug symbols, and the release workflow runs by
 * hand only and checks the bundle. Read as text.
 */
class ReleaseBundleWiringTest {
    private val appDir: File = File(StringsAndWiringTestSources.mainDir().absoluteFile, "../..").canonicalFile
    private val gradle: String by lazy { File(appDir, "build.gradle.kts").readText() }

    private val keyVariables = listOf("ANDROID_KEYSTORE_PATH", "ANDROID_KEYSTORE_PASSWORD", "ANDROID_KEY_ALIAS", "ANDROID_KEY_PASSWORD")

    @Test
    fun releaseKeepsItsSymbolTable_andSignsOnlyWithTheEnvironmentsKey() {
        assertTrue(Regex("""debugSymbolLevel\s*=\s*"SYMBOL_TABLE"""").containsMatchIn(gradle))
        for (name in keyVariables) assertTrue("$name is not read", gradle.contains("\"$name\""))
        assertTrue(gradle.contains("providers.environmentVariable(it)"))
        // The key is never a Gradle property (gradle.properties sits in the repository) nor a file of it.
        assertFalse(Regex("""gradleProperty\([^)]*(?i:keystore|password|alias)""").containsMatchIn(gradle))
        for (literal in listOf(".jks\"", ".keystore\"", ".p12\"")) assertFalse(literal, gradle.contains(literal))
        for (field in listOf("storeFile", "storePassword", "keyAlias", "keyPassword")) {
            val assignments = Regex("""\b$field\s*=\s*(.+)""").findAll(gradle).map { it.groupValues[1].trim() }.toList()
            assertEquals("$field is set once", 1, assignments.size)
            assertFalse("$field is a literal", assignments.single().startsWith("\"") || assignments.single().startsWith("file("))
            assertTrue("$field comes from the key read from the environment", assignments.single().startsWith("key."))
        }
        // Half a key stops the build; none leaves release unsigned (decision 1704).
        assertTrue(gradle.contains("Release signing is half set"))
        assertTrue(gradle.contains("signingConfig = signingConfigs.findByName(\"release\")"))
        assertTrue(Regex("""releaseKey\?\.let\s*\{\s*key\s*->\s*create\("release"\)""").containsMatchIn(gradle))
    }

    @Test
    fun theVersionCanBeGivenFromOutside_andDefaultsStay() {
        assertTrue(gradle.contains("versionCode = 1\n"))
        assertTrue(gradle.contains("versionName = \"0.6.0-spike3\"\n"))
        for (name in listOf("\"androidVersionCode\"", "\"ANDROID_VERSION_CODE\"", "\"androidVersionName\"", "\"ANDROID_VERSION_NAME\"")) {
            assertTrue("$name is not read", gradle.contains(name))
        }
        assertTrue(gradle.contains("takeIf { it >= 1 }"))
        assertTrue(gradle.contains("releaseVersionCode?.let { versionCode = it }"))
        assertTrue(gradle.contains("releaseVersionName?.let { versionName = it }"))
        assertTrue(gradle.contains("providers.gradleProperty(\"androidNdkVersion\").orNull?.let { ndkVersion = it }"))
    }

    @Test
    fun buildJniLibsKeepsTheUnstrippedLibrariesBeforeStripping() {
        val script = StringsAndWiringTestSources.repositoryFile("tools/android-probe/build-jnilibs.sh").readText()
        assertTrue(script.startsWith("#!/bin/sh\n"))
        assertTrue(script.contains("set -eu"))
        val keep = script.indexOf("cp \"\$folder/\$name\" \"\$SYMBOLS_DIR/\$abi/\$name\"")
        val strip = script.indexOf("\"\$strip\" --strip-unneeded \"\$out/\$name\"")
        assertTrue("SYMBOLS_DIR does not keep the unstripped library", keep >= 0)
        assertTrue(strip >= 0)
        assertTrue("the library is kept after it is stripped", keep < strip)
        // Only when asked: unset keeps today's build.
        assertTrue(script.contains("[ -z \"\${SYMBOLS_DIR:-}\" ] || cp"))
        assertTrue(script.contains("rm -rf \"\$SYMBOLS_DIR/\$abi\""))
    }

    @Test
    fun theReleaseWorkflowRunsByHandAndChecksTheBundle() {
        val file = StringsAndWiringTestSources.repositoryFile(".github/workflows/android-release-aab.yml")
        assertTrue("${file.path} was not found", file.isFile)
        val text = file.readText()
        // Top-level `on:` holds workflow_dispatch and nothing else.
        val on = text.substringAfter("\non:\n").let { rest ->
            rest.substring(0, Regex("""\n[a-z]""").find(rest)?.range?.first ?: rest.length)
        }
        val triggers = Regex("""^  ([a-z_]+):""", RegexOption.MULTILINE).findAll(on).map { it.groupValues[1] }.toList()
        assertEquals(listOf("workflow_dispatch"), triggers)
        for (event in listOf("pull_request", "push:", "schedule", "workflow_run", "pull_request_target")) {
            assertFalse("the release workflow names $event", text.contains(event))
        }
        assertTrue(text.contains("\npermissions:\n  contents: read\n"))
        assertFalse(text.contains("continue-on-error"))
        assertTrue(text.contains("SYMBOLS_DIR=native-debug-symbols tools/android-probe/build-jnilibs.sh"))
        assertTrue(text.contains(":app:verifyReleaseMergedManifestPermissions"))
        assertTrue(text.contains(":app:bundleRelease"))
        // AGP writes symbols only for libraries it strips itself: the bundle is
        // built from the unstripped ones, with the NDK named.
        assertTrue(text.contains("cp -R native-debug-symbols Android/app/src/main/jniLibs"))
        assertTrue(text.contains("\"-PandroidNdkVersion=\$NDK_VERSION\""))
        assertTrue(text.indexOf("cp -R native-debug-symbols") < text.indexOf(":app:bundleRelease"))
        assertTrue(text.contains("python3 -I tools/android-probe/check-apk-16kb.py --selftest"))
        assertTrue(text.contains("check-apk-16kb.py --require-debug-symbols Android/app/build/outputs/bundle/release/app-release.aab"))
        // The key is written to the runner's temporary folder and removed whatever happened.
        assertTrue(text.contains("\"\$RUNNER_TEMP/release.keystore\""))
        val remove = text.substringAfter("- name: Remove the release key\n").substringBefore("\n      - ")
        assertTrue(remove.contains("if: always()"))
        assertTrue(remove.contains("rm -f \"\$RUNNER_TEMP/release.keystore\""))
        // No checkout keeps its token.
        assertEquals(Regex("""actions/checkout@""").findAll(text).count(), Regex("""persist-credentials: false""").findAll(text).count())
    }

    @Test
    fun theReleaseWorkflowBuildsAndSummarizesRegional3DPacks() {
        val text = StringsAndWiringTestSources.repositoryFile(".github/workflows/android-release-aab.yml").readText()
        val jobStart = text.indexOf("\n  regional-3d-packs:\n")
        val nextJob = text.indexOf("\n  bundle-release:\n")
        assertTrue("regional-3d-packs job missing", jobStart >= 0 && nextJob > jobStart)
        val job = text.substring(jobStart, nextJob)
        assertTrue(job.contains("container: ghcr.io/a91453/railway-game-swift:6.4.4-noble"))
        assertTrue(job.contains("""ANDROID_SCENE3D_REGIONAL_WRITE="${'$'}PWD/regional-scene3d-packs" swift test --filter AndroidScene3DRegionalPacksTests"""))
        for (region in listOf("taipeiNorth", "taiwanSouth", "kansai", "kyushu", "hongKong", "rovaniemi")) {
            assertTrue("regional-3d-packs checks $region", job.contains(region))
        }
        // Every pack the APK does not carry, in the locator's order.
        val regions = RegionalM3daPack.entries.filter { !it.isBundledInApk }.joinToString(" ") { it.regionKey }
        assertTrue(job.contains("regions=\"$regions\""))
        assertTrue(job.contains("test \"\$count\" -eq 12"))
        assertTrue(job.contains("GITHUB_STEP_SUMMARY"))
        assertTrue(job.contains("name: android-release-regional-3d-packs"))
        assertTrue(job.contains("if-no-files-found: error"))
    }
}

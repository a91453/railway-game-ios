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

    /**
     * Decision 1988: GITHUB_ENV reaches every later step, and Gradle stops when it
     * sees some of the four key variables without the rest: no Gradle runs between
     * the key's step and the one that is given all four.
     */
    @Test
    fun theReleaseKeyIsReadOnlyAfterTheUnitTests_andGradleNeverSeesHalfOfIt() {
        val text = StringsAndWiringTestSources.repositoryFile(".github/workflows/android-release-aab.yml").readText()
        val steps = text.substringAfter("\n  bundle-release:\n").split("\n      - ").drop(1)
        fun step(name: String) = steps.indexOfFirst { it.startsWith("name: $name\n") }.also { assertTrue("no step $name", it >= 0) }
        val key = step("Release key")
        val build = step("Build the release bundle")
        assertTrue(step("Run the app's JVM unit tests (neutral brand)") < key)
        assertTrue(key < build)
        assertTrue(steps[key].contains("echo \"ANDROID_KEYSTORE_PATH=\$RUNNER_TEMP/release.keystore\" >> \"\$GITHUB_ENV\""))
        assertEquals(listOf(build), steps.indices.filter { it > key && steps[it].contains("./gradlew") })
        for (name in keyVariables - "ANDROID_KEYSTORE_PATH") {
            assertTrue("$name is not given to the build", steps[build].contains("          $name: \${{"))
        }
        for (before in steps.take(key)) assertFalse(before.lineSequence().first(), before.contains("ANDROID_KEYSTORE_PATH:") || before.contains("secrets."))
    }

    /** Decision 1988: `verifyReleaseVersionForPlay` signs no version code of 1, so the form offers none and refuses it at once. */
    @Test
    fun theReleaseWorkflowAsksForAVersionCode_ofTwoOrMore() {
        val text = StringsAndWiringTestSources.repositoryFile(".github/workflows/android-release-aab.yml").readText()
        val input = text.substringAfter("\n      version_code:\n").substringBefore("\n      require_signing:\n")
        assertTrue(input.contains("required: true"))
        assertFalse(input.contains("default:"))
        assertTrue(text.contains("(( VERSION_CODE < 2 || VERSION_CODE > 2100000000 ))"))
    }

    /** Decision 2551: artifacts here are public, so with `parts_only` on no job that runs sees a secret or the brand. */
    @Test
    fun partsOnlyRunsOnlyTheNeutralJobs() {
        val text = StringsAndWiringTestSources.repositoryFile(".github/workflows/android-release-aab.yml").readText()
        assertTrue(text.substringAfter("\n      parts_only:\n").substringBefore("\npermissions:").contains("default: false"))
        assertTrue(text.substringAfter("\n  bundle-release:\n").substringBefore("\n    steps:\n").contains("\n    if: \${{ !inputs.parts_only }}\n"))
        val neutralJobs = text.substringAfter("\njobs:\n").substringBefore("\n  bundle-release:\n")
        for (word in listOf("secrets.", "apply-brand", "GAME_BRAND_JSON")) assertFalse(word, neutralJobs.contains(word))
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

    @Test
    fun theReleaseWorkflowStagesPlayAssetDeliveryRegionalPacksBeforeBundleRelease() {
        val text = StringsAndWiringTestSources.repositoryFile(".github/workflows/android-release-aab.yml").readText()
        val bundleJob = text.substringAfter("\n  bundle-release:\n")
        assertTrue("bundle-release must wait for regional-3d-packs", bundleJob.contains("needs: [jnilibs, regional-3d-packs]"))
        assertTrue("bundle-release must download regional-3d-packs", bundleJob.contains("name: android-release-regional-3d-packs"))
        assertTrue("bundle-release must self-test stage-pad-packs.py", bundleJob.contains("python3 -I tools/android-probe/stage-pad-packs.py --selftest"))
        val stageIdx = bundleJob.indexOf("python3 -I tools/android-probe/stage-pad-packs.py \\")
        val bundleIdx = bundleJob.indexOf(":app:bundleRelease")
        assertTrue("stage-pad-packs.py must run before bundleRelease", stageIdx in 1 until bundleIdx)
        val script = StringsAndWiringTestSources.repositoryFile("tools/android-probe/stage-pad-packs.py")
        assertTrue("stage-pad-packs.py missing", script.isFile)
        val scriptText = script.readText()
        for (pack in PlayRegionalAssetPack.entries) {
            assertTrue("stage-pad-packs.py missing ${pack.packName}", scriptText.contains("\"${pack.packName}\""))
            assertTrue("stage-pad-packs.py missing ${pack.m3daPack.regionKey}", scriptText.contains("\"${pack.m3daPack.regionKey}\""))
        }
        // Decision 2287: Taiwan's too, both halves in the one module.
        for (pack in PlayInstallTimeAssetPack.entries) {
            val keys = pack.m3daPacks.joinToString(", ") { "\"${it.regionKey}\"" }
            assertTrue("stage-pad-packs.py missing ${pack.packName}", scriptText.contains("(\"${pack.packName}\", ($keys), ())"))
        }
    }

    /** Decision 2605: release AAB packages arm64-v8a only while debug keeps arm64-v8a + x86_64 for CI emulators. */
    @Test
    fun decision2605_releaseShipsArm64Only_whileDebugKeepsBothAbis() {
        val code = gradle.lines().filterNot { it.trim().startsWith("//") }.joinToString("\n")
        val defaults = code.substringAfter("defaultConfig {").substringBefore("\n    }\n")
        assertFalse("defaultConfig must not set abiFilters or AGP unions x86_64 into release", defaults.contains("abiFilters"))

        val buildTypes = code.substringAfter("buildTypes {").substringBefore("\n    }\n\n    compileOptions")
        val debug = buildTypes.substringAfter("getByName(\"debug\") {").substringBefore("\n        }\n")
        assertTrue("debug must keep arm64-v8a and x86_64", debug.contains("""abiFilters += listOf("arm64-v8a", "x86_64")"""))

        val release = buildTypes.substringAfter("getByName(\"release\") {").substringBefore("\n        }\n")
        assertTrue(
            "release must default to arm64-v8a only with opt-in x86_64 flag",
            release.contains("""abiFilters += if (includeX86InRelease) listOf("arm64-v8a", "x86_64") else listOf("arm64-v8a")"""),
        )
        assertTrue(code.contains("providers.gradleProperty(\"androidIncludeX86InRelease\")"))
        assertTrue(code.contains("buildConfig = true"))

        val workflow = StringsAndWiringTestSources.repositoryFile(".github/workflows/android-release-aab.yml").readText()
        assertTrue(workflow.contains("SYMBOLS_DIR=native-debug-symbols tools/android-probe/build-jnilibs.sh arm64-v8a\n"))
        assertFalse("release workflow must not build x86_64 jnilibs", workflow.contains("build-jnilibs.sh arm64-v8a x86_64"))
        assertTrue(workflow.contains("zip -qr \"\$out/native-debug-symbols-unstripped.zip\" arm64-v8a)"))

        val localScript = StringsAndWiringTestSources.repositoryFile("tools/release/android-aab-local.sh").readText()
        assertTrue(localScript.contains("""cp -R "${'$'}symbols/arm64-v8a" "${'$'}jni_libs/""""))
        assertFalse("local release script must not require x86_64", localScript.contains("for abi in arm64-v8a x86_64"))
        assertTrue(localScript.contains("""zip -qr "${'$'}scratch/native-debug-symbols-unstripped.zip" arm64-v8a)"""))

        val emulatorScript = StringsAndWiringTestSources.repositoryFile("tools/release/verify-android-aab-emulator.sh").readText()
        assertTrue(emulatorScript.contains("abi\\.type *= *arm64-v8a"))
        assertTrue(emulatorScript.contains("bundletool build-apks"))
    }
}

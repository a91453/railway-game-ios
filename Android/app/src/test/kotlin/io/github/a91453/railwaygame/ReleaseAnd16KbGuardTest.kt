package io.github.a91453.railwaygame

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * Decision 1704: the release build keeps GameCoreNative (GameCore's JNI library
 * binds it by name), packs the native libraries stored and page-aligned, and
 * every APK the probe builds goes through the 16 KB ELF check. Read as text.
 */
class ReleaseAnd16KbGuardTest {
    private val appDir: File = File(StringsAndWiringTestSources.mainDir().absoluteFile, "../..").canonicalFile

    /** The text of a `name { … }` block, its braces counted, from the first `name {`. */
    private fun block(text: String, name: String): String {
        val start = Regex("""\b${Regex.escape(name)}\s*\{""").find(text)?.range?.last
            ?: error("no $name { … } block")
        var depth = 1
        var index = start + 1
        while (index < text.length && depth > 0) {
            when (text[index]) {
                '{' -> depth++
                '}' -> depth--
            }
            index++
        }
        return text.substring(start + 1, index - 1)
    }

    @Test
    fun proguardRulesKeepGameCoreNativeAndNativeMethods() {
        val rules = File(appDir, "proguard-rules.pro")
        assertTrue("${rules.path} was not found", rules.isFile)
        val text = rules.readText()
        assertTrue(text.contains("-keep class io.github.a91453.railwaygame.GameCoreNative { *; }"))
        assertTrue(Regex("""-keepclasseswithmembernames[^\n]*class \*\s*\{\s*native <methods>;\s*}""").containsMatchIn(text))
        // The class name the rule keeps is the one GameCore's JNI library looks up.
        val jni = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreJNI/GameCoreJNI.c").readText()
        assertTrue(jni.contains("\"io/github/a91453/railwaygame/GameCoreNative\""))
        assertTrue(jni.contains("RegisterNatives"))
        assertTrue(File(StringsAndWiringTestSources.mainDir(), "kotlin/io/github/a91453/railwaygame/GameCoreNative.kt").isFile)
    }

    @Test
    fun releaseBuildTypeNamesTheRulesAndCarriesNoKey() {
        val gradle = File(appDir, "build.gradle.kts").readText()
        val release = block(block(gradle, "buildTypes"), "getByName(\"release\")")
        // Decision 2509: R8 minification and resource shrinking are enabled for release builds.
        assertTrue(release.contains("isMinifyEnabled = true"))
        assertTrue(release.contains("isShrinkResources = true"))
        assertTrue(release.contains("proguardFiles(getDefaultProguardFile(\"proguard-android-optimize.txt\"), \"proguard-rules.pro\")"))
        // No key here: the release key is given from outside at release time
        // (decision 1739 reads it from the environment; ReleaseBundleWiringTest).
        for (secret in listOf(".jks", ".keystore")) {
            assertFalse("build.gradle.kts names $secret", gradle.contains(secret))
        }
        for (field in listOf("storeFile", "storePassword", "keyPassword", "keyAlias")) {
            assertFalse("build.gradle.kts gives $field a literal", Regex("""\b$field\s*=\s*(?:file\()?"""").containsMatchIn(gradle))
        }
        // The libraries stay stored and page-aligned in the APK.
        val packaging = block(block(gradle, "packaging"), "jniLibs")
        assertTrue(packaging.contains("useLegacyPackaging = false"))
    }

    @Test
    fun theProbeChecksBothApksFor16KbPages() {
        val tool = StringsAndWiringTestSources.repositoryFile("tools/android-probe/check-apk-16kb.py")
        assertTrue("${tool.path} was not found", tool.isFile)
        val source = tool.readText()
        assertTrue(source.contains("def selftest("))
        assertTrue(source.contains("PT_GNU_RELRO"))

        val workflow = StringsAndWiringTestSources.repositoryFile(".github/workflows/android-probe.yml").readText()
        val start = workflow.indexOf("\n  apk:")
        assertTrue("no apk job", start >= 0)
        val next = Regex("""\n  [a-z][a-z-]*:\n""").find(workflow, start + 1)?.range?.first ?: workflow.length
        val job = workflow.substring(start, next)
        assertFalse(job.contains("continue-on-error"))
        for (line in listOf(
            "python3 -I tools/android-probe/check-apk-16kb.py --selftest",
            "python3 -I tools/android-probe/check-apk-16kb.py \"\$RUNNER_TEMP/app-debug.apk\"",
            "python3 -I tools/android-probe/check-apk-16kb.py \"\$RUNNER_TEMP/app-debug-opengl.apk\"",
        )) {
            assertTrue("the apk job does not run: $line", job.contains(line))
        }
        // The APKs are checked after both are built.
        assertTrue(job.indexOf("check-apk-16kb.py \"\$RUNNER_TEMP/app-debug-opengl.apk\"") > job.indexOf("cp app/build/outputs/apk/debug/app-debug.apk \"\$RUNNER_TEMP/app-debug-opengl.apk\""))
    }

    @Test
    fun decision2265_aSwiftSourceTheTestsReadRunsThemAgain() {
        val gradle = File(appDir, "build.gradle.kts").readText()
        val inputs = block(gradle, "tasks.withType<Test>().configureEach").substringBefore(".withPropertyName(\"filesTheTestsRead\")")
        for ((folder, patterns) in listOf(
            "GameCore" to """"**/*.swift"""",
            "GameCoreC" to """"**/*.swift", "**/*.h", "**/*.c"""",
            "GameCoreJNI" to """"**/*.h", "**/*.c"""",
            "Map3DTrackLayout" to """"**/*.swift"""",
            "GamePresentation" to """"*.swift", "Translations/*.swift", "Map3DKit/*.swift"""",
        )) {
            val line = "fileTree(repository.resolve(\"Sources/$folder\")) { include($patterns) },"
            assertTrue("the tests' inputs lack $line", inputs.contains(line))
        }
    }
}

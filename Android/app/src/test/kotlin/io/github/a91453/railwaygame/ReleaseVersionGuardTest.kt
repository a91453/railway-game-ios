package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.w3c.dom.Element
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

/**
 * Decision 1986: what Google Play asks of a release. A signed one never carries
 * the development build's version, it targets Android 16 or later, and it keeps
 * its native symbol table; lint stops the build at an error; the backup rules
 * keep every kind of the app's data out of a cloud backup.
 */
class ReleaseVersionGuardTest {
    private val appDir: File = File(StringsAndWiringTestSources.mainDir().absoluteFile, "../..").canonicalFile
    private val gradle: String by lazy { File(appDir, "build.gradle.kts").readText() }

    private fun elements(file: File, tag: String): List<Element> {
        val factory = DocumentBuilderFactory.newInstance().apply { isNamespaceAware = true }
        val nodes = factory.newDocumentBuilder().parse(file).getElementsByTagName(tag)
        return (0 until nodes.length).map { nodes.item(it) as Element }
    }

    @Test
    fun theGuardRefusesDevelopmentVersions_andTakesReleaseOnes() {
        // verifyReleaseVersionGuard ran the build's own rule on these (build.gradle.kts).
        val problems = File(appDir, "build/reports/releaseVersionGuard.txt").readLines().filter { it.isNotEmpty() }
            .associate { it.substringBeforeLast("|") to it.substringAfterLast("|").toInt() }
        assertEquals(
            mapOf(
                "0.6.0-spike3|1" to 2, "0.6.0-spike3|42" to 1, "1.0.0-SPIKE|42" to 1, "1.0.0|1" to 1, "1.0.0|0" to 1, " |42" to 1,
                "1.0.0|2" to 0, "1.0.0-beta1|7" to 0, "1.2.3|2100000000" to 0,
            ),
            problems,
        )
    }

    @Test
    fun theDefaultVersionIsOneTheGuardRefuses() {
        val defaults = gradle.substringAfter("defaultConfig {").substringBefore("\n    }\n")
        assertEquals("0.6.0-spike3", Regex("""\bversionName = "([^"]+)"""").find(defaults)?.groupValues?.get(1))
        assertEquals("1", Regex("""\bversionCode = (\d+)""").find(defaults)?.groupValues?.get(1))
    }

    @Test
    fun theGuardStandsBeforeEveryTaskThatSigns_andOnlyWithTheKey() {
        val wiring = gradle.substringAfter("if (variant.name == \"release\") {").substringBefore("\n        }\n    }\n}\n")
        assertTrue(wiring.contains("tasks.register<VerifyReleaseVersionForPlay>(\"verifyReleaseVersionForPlay\")"))
        // The variant's own version, whichever way it was given.
        assertTrue(wiring.contains("versionCode.set(output.versionCode"))
        assertTrue(wiring.contains("versionName.set(output.versionName"))
        val signed = wiring.substringAfter("if (releaseKey != null) {", "")
        for (task in listOf("packageRelease", "signReleaseBundle", "assembleRelease", "bundleRelease")) {
            assertTrue(task, signed.contains("\"$task\""))
        }
        assertTrue(signed.contains("dependsOn(verifyVersion)"))
        assertFalse(wiring.substringBefore("if (releaseKey != null) {").contains("dependsOn("))
    }

    @Test
    fun everyMergedManifestTargetsWhatPlayAsksFor() {
        val build = File(appDir, "build/intermediates")
        val merged = listOf("merged_manifest", "merged_manifests").map { File(build, it) }.filter { it.isDirectory }
            .flatMap { dir -> dir.walkTopDown().filter { it.isFile && it.name == "AndroidManifest.xml" }.toList() }
        assertTrue("no merged manifest under $build", merged.isNotEmpty())
        for (file in merged) {
            val sdk = elements(file, "uses-sdk").single()
            val target = sdk.getAttributeNS(ANDROID, "targetSdkVersion").toInt()
            assertTrue("${file.path} targets $target", target >= 36)
            assertEquals(file.path, "33", sdk.getAttributeNS(ANDROID, "minSdkVersion"))
        }
    }

    @Test
    fun releaseKeepsItsSymbolTable_andLintStopsAtAnError() {
        val release = gradle.substringAfter("getByName(\"release\") {").substringBefore("\n        }\n")
        assertTrue(Regex("""debugSymbolLevel\s*=\s*"SYMBOL_TABLE"""").containsMatchIn(release))
        val lint = gradle.substringAfter("\n    lint {\n", "").substringBefore("\n    }\n")
        for (setting in listOf("abortOnError", "checkReleaseBuilds")) {
            assertTrue(setting, lint.contains("$setting = true"))
        }
        // No check is turned off for the whole app, and no baseline hides one.
        assertFalse(Regex("""\b(disable|ignore|baseline|checkOnly|quiet|ignoreWarnings)\b""").containsMatchIn(lint))
    }

    @Test
    fun nothingOfTheAppGoesToACloudBackup() {
        val application = elements(File(StringsAndWiringTestSources.mainDir(), "AndroidManifest.xml"), "application").single()
        assertEquals("false", application.getAttributeNS(ANDROID, "allowBackup"))
        assertEquals("@xml/data_extraction_rules", application.getAttributeNS(ANDROID, "dataExtractionRules"))
        val rules = File(StringsAndWiringTestSources.mainDir(), "res/xml/data_extraction_rules.xml")
        val cloud = elements(rules, "cloud-backup").single()
        val excluded = cloud.getElementsByTagName("exclude").let { nodes -> (0 until nodes.length).map { nodes.item(it) as Element } }
        assertEquals(setOf("root", "file", "database", "sharedpref", "external"), excluded.map { it.getAttribute("domain") }.toSet())
        assertTrue(excluded.all { it.getAttribute("path") == "." })
        assertTrue(elements(rules, "include").isEmpty())
        // A move to a new phone still takes the saves along, as before.
        assertTrue(elements(rules, "device-transfer").isEmpty())
    }

    private companion object {
        const val ANDROID = "http://schemas.android.com/apk/res/android"
    }
}

package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.w3c.dom.Element
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

/**
 * Decision 2509: automatic guard verifying that `proguard-rules.pro` and
 * `build.gradle.kts` (release R8 minification + resource shrinking) cover 100%
 * of runtime boundaries:
 * 1. Every `external fun` across the app's Kotlin sources and every `FindClass`
 *    / `RegisterNatives` entry in `Sources/GameCoreJNI/GameCoreJNI.c` (names
 *    and exact JVM JNI descriptors);
 * 2. Every Activity, Service, BroadcastReceiver, and ContentProvider declared
 *    in `AndroidManifest.xml`;
 * 3. Every `@Serializable`, `@Keep`, `Parcelable`, or `Class.forName(...)`
 *    reflection target across the app's Kotlin sources;
 * 4. Filament, MapLibre, Play Asset Delivery, and Play Console crash
 *    deobfuscation (`SourceFile`, `LineNumberTable`) keep rules.
 */
class ProguardRulesGuardTest {
    private val mainDir: File = StringsAndWiringTestSources.mainDir()
    private val appDir: File = File(mainDir.absoluteFile, "../..").canonicalFile
    private val proguardRulesFile: File = File(appDir, "proguard-rules.pro")
    private val gradleFile: File = File(appDir, "build.gradle.kts")
    private val manifestFile: File = File(mainDir, "AndroidManifest.xml")
    private val jniCFile: File = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreJNI/GameCoreJNI.c")

    @Test
    fun allExternalFunDeclarationsAndJniBindingsAreCoveredByProguardRules() {
        val rules = activeProguardRules(proguardRulesFile.readText())
        val kotlinRoot = File(mainDir, "kotlin")
        val externalDecls = scanExternalFunctions(kotlinRoot)
        assertTrue("Expected >= 70 external fun declarations in GameCoreNative, found ${externalDecls.size}", externalDecls.size >= 70)

        val jniC = jniCFile.readText()
        val jniClassTargets = parseJniFindClassTargets(jniC)
        assertTrue("GameCoreJNI.c must look up GameCoreNative", "io.github.a91453.railwaygame.GameCoreNative" in jniClassTargets)

        val jniMethods = parseJniRegisteredMethods(jniC)
        assertEquals(
            "GameCoreNative.kt external fun names must match GameCoreJNI.c RegisterNatives table 1-to-1",
            jniMethods.keys,
            externalDecls.filter { it.ownerFqn == "io.github.a91453.railwaygame.GameCoreNative" }.map { it.name }.toSet(),
        )

        val signatureMismatches = externalDecls
            .filter { it.ownerFqn == "io.github.a91453.railwaygame.GameCoreNative" }
            .mapNotNull { decl ->
                val expected = jniMethods[decl.name]
                if (expected != null && decl.jvmDescriptor != expected) {
                    "${decl.name}: Kotlin=${decl.jvmDescriptor}, JNI=$expected"
                } else {
                    null
                }
            }
        assertEquals("JNI signature mismatches between GameCoreNative.kt and GameCoreJNI.c", emptyList<String>(), signatureMismatches)

        val problems = jniCoverageProblems(rules, externalDecls.map { it.ownerFqn }.toSet() + jniClassTargets)
        assertEquals(emptyList<String>(), problems)
    }

    @Test
    fun allManifestComponentsAreCoveredByProguardRules() {
        val rules = activeProguardRules(proguardRulesFile.readText())
        val namespace = parseNamespace(gradleFile.readText())
        val components = parseManifestComponents(manifestFile.readText(), namespace)
        assertTrue("MainActivity must be declared in AndroidManifest.xml", "io.github.a91453.railwaygame.MainActivity" in components)
        assertTrue("FileProvider must be declared in AndroidManifest.xml", "androidx.core.content.FileProvider" in components)
        assertEquals(emptyList<String>(), manifestCoverageProblems(rules, components))
    }

    @Test
    fun allSerializableParcelableKeepAndReflectionBoundariesAreCoveredByProguardRules() {
        val rules = activeProguardRules(proguardRulesFile.readText())
        val kotlinRoot = File(mainDir, "kotlin")
        val findings = scanSerializationAndReflection(kotlinRoot)
        assertEquals(emptyList<String>(), reflectionAndSerializationProblems(rules, findings))
    }

    @Test
    fun thirdPartyJniSdkAndDeobfuscationRulesAreComplete() {
        val raw = proguardRulesFile.readText()
        val rules = activeProguardRules(raw)
        assertEquals(emptyList<String>(), sdkAndDeobfuscationProblems(rules))
        // Catch stale package names or outdated comments claiming R8 is disabled.
        assertTrue("proguard-rules.pro should not claim isMinifyEnabled = false", !raw.contains("isMinifyEnabled = false"))
        assertTrue("proguard-rules.pro should not reference legacy com.mapbox package", !rules.contains("com.mapbox."))
    }

    @Test
    fun releaseBuildTypeEnablesR8MinificationAndResourceShrinking() {
        assertEquals(emptyList<String>(), releaseGradleR8Problems(gradleFile.readText()))
    }

    @Test
    fun everyGuard_rejectsUncoveredBoundary() {
        val validRules = activeProguardRules(proguardRulesFile.readText())
        val validNamespace = parseNamespace(gradleFile.readText())
        val validComponents = parseManifestComponents(manifestFile.readText(), validNamespace)

        // 1. Missing GameCoreNative keep or extra uncovered external fun class.
        assertTrue(
            "removing GameCoreNative keep must fail",
            jniCoverageProblems(
                validRules.replace("-keep class io.github.a91453.railwaygame.GameCoreNative { *; }", ""),
                setOf("io.github.a91453.railwaygame.GameCoreNative"),
            ).isNotEmpty(),
        )
        assertTrue(
            "uncovered external fun class must fail",
            jniCoverageProblems(
                validRules,
                setOf("io.github.a91453.railwaygame.GameCoreNative", "io.github.a91453.railwaygame.UncoveredNative"),
            ).isNotEmpty(),
        )

        // 2. Uncovered Manifest component (e.g. a new Service or Provider).
        assertEquals(emptyList<String>(), manifestCoverageProblems(validRules, validComponents))
        assertTrue(
            "uncovered manifest service must fail",
            manifestCoverageProblems(
                validRules,
                validComponents + "io.github.a91453.railwaygame.BackgroundSyncService",
            ).isNotEmpty(),
        )

        // 3. Uncovered @Serializable class or Class.forName target.
        assertTrue(
            "uncovered @Serializable class must fail",
            reflectionAndSerializationProblems(
                validRules,
                ReflectionFindings(
                    serializableClasses = setOf("io.github.a91453.railwaygame.UncoveredPayload"),
                    forNameTargets = emptySet(),
                ),
            ).isNotEmpty(),
        )
        assertTrue(
            "uncovered Class.forName target must fail",
            reflectionAndSerializationProblems(
                validRules,
                ReflectionFindings(
                    serializableClasses = emptySet(),
                    forNameTargets = setOf("io.github.a91453.railwaygame.DynamicPlugin"),
                ),
            ).isNotEmpty(),
        )

        // 4. Missing Filament, MapLibre, Play Asset Delivery, Room/WorkManager, or SourceFile/LineNumberTable.
        for (snippet in listOf(
            "com.google.android.filament.**",
            "org.maplibre.android.**",
            "com.google.android.play.core.assetpacks.**",
            "androidx.room.RoomDatabase",
            "androidx.work.impl.WorkDatabase_Impl",
            "androidx.work.ListenableWorker",
            "androidx.startup.Initializer",
            "LineNumberTable",
            "SourceFile",
        )) {
            val mutated = validRules.lines().filterNot { snippet in it }.joinToString("\n")
            assertTrue("removing $snippet must fail", sdkAndDeobfuscationProblems(mutated).isNotEmpty())
        }

        // 5. Disabling minification or resource shrinking in build.gradle.kts.
        val validGradle = gradleFile.readText()
        assertEquals(emptyList<String>(), releaseGradleR8Problems(validGradle))
        assertTrue(
            "isMinifyEnabled = false must fail",
            releaseGradleR8Problems(validGradle.replace("isMinifyEnabled = true", "isMinifyEnabled = false")).isNotEmpty(),
        )
        assertTrue(
            "isShrinkResources = false must fail",
            releaseGradleR8Problems(validGradle.replace("isShrinkResources = true", "isShrinkResources = false")).isNotEmpty(),
        )
    }

    // region Rule matching and validators

    private fun activeProguardRules(raw: String): String =
        raw.lineSequence()
            .map { line -> line.substringBefore('#').trim() }
            .filter { it.isNotEmpty() }
            .joinToString("\n")

    /** Returns true if an active `-keep` rule covers [className] (exact, wildcard `**`, or single-package `*`). */
    private fun isClassKeptByProguard(activeRules: String, className: String): Boolean {
        val keepClassRegex = Regex("""-keep(?:classmembers|classeswithmembers)?(?:\s*,\s*[a-zA-Z]+)*\s+(?:@\S+\s+)?(?:public\s+|final\s+|abstract\s+)*(?:class|interface|enum)\s+([A-Za-z0-9_$.*?]+)""")
        for (match in keepClassRegex.findAll(activeRules)) {
            val header = match.value
            // `-keepclassmembers` alone does not keep a class name from obfuscation; require `-keep` or `-keepclasseswithmembers`.
            if (header.startsWith("-keepclassmembers")) continue
            val pattern = match.groupValues[1]
            if (proguardPatternMatches(pattern, className)) return true
        }
        return false
    }

    private fun proguardPatternMatches(pattern: String, className: String): Boolean {
        if (pattern == className) return true
        val regex = buildString {
            append('^')
            var i = 0
            while (i < pattern.length) {
                when {
                    pattern.startsWith("**", i) -> {
                        append(".*")
                        i += 2
                    }
                    pattern[i] == '*' -> {
                        append("[^.]*")
                        i++
                    }
                    pattern[i] == '?' -> {
                        append('.')
                        i++
                    }
                    else -> {
                        append(Regex.escape(pattern[i].toString()))
                        i++
                    }
                }
            }
            append('$')
        }
        return Regex(regex).matches(className)
    }

    private fun jniCoverageProblems(activeRules: String, requiredClasses: Set<String>): List<String> {
        val problems = mutableListOf<String>()
        for (cls in requiredClasses.sorted()) {
            val explicitFullKeep = Regex("""-keep(?:\s*,\s*[a-zA-Z]+)*\s+(?:public\s+)?class\s+${Regex.escape(cls)}\s*\{\s*\*;\s*}""")
            if (!explicitFullKeep.containsMatchIn(activeRules) && !isClassKeptByProguard(activeRules, cls)) {
                problems += "JNI class $cls is not kept by proguard-rules.pro"
            }
        }
        if (!Regex("""-keepclasseswithmembernames[^\n]*class\s+\*\s*\{\s*native\s+<methods>;\s*}""").containsMatchIn(activeRules)) {
            problems += "Missing global -keepclasseswithmembernames rule for native <methods>"
        }
        return problems
    }

    private fun manifestCoverageProblems(activeRules: String, components: Set<String>): List<String> =
        components.sorted().mapNotNull { component ->
            if (isClassKeptByProguard(activeRules, component)) null
            else "Manifest component $component is not kept by proguard-rules.pro"
        }

    private fun reflectionAndSerializationProblems(activeRules: String, findings: ReflectionFindings): List<String> {
        val problems = mutableListOf<String>()
        for (cls in findings.serializableClasses.sorted()) {
            if (!isClassKeptByProguard(activeRules, cls)) {
                problems += "@Serializable class $cls is not kept by proguard-rules.pro"
            }
        }
        for (cls in findings.forNameTargets.sorted()) {
            if (!isClassKeptByProguard(activeRules, cls)) {
                problems += "Class.forName target $cls is not kept by proguard-rules.pro"
            }
        }
        if (!Regex("""-keep\s+@androidx\.annotation\.Keep\s+class\s+\*""").containsMatchIn(activeRules)) {
            problems += "Missing -keep @androidx.annotation.Keep class * rule"
        }
        if (!Regex("""-keepclassmembers\s+class\s+\*\s*\{\s*@androidx\.annotation\.Keep\s+\*;\s*}""").containsMatchIn(activeRules)) {
            problems += "Missing -keepclassmembers rule for @androidx.annotation.Keep members"
        }
        if (!Regex("""-keepclassmembers\s+class\s+\*\s+implements\s+android\.os\.Parcelable\s*\{[^}]*CREATOR;[^}]*}""").containsMatchIn(activeRules)) {
            problems += "Missing Parcelable CREATOR keep rule"
        }
        return problems
    }

    private fun sdkAndDeobfuscationProblems(activeRules: String): List<String> {
        val problems = mutableListOf<String>()
        // Filament (including Platform -> AndroidPlatform / AndroidPlatform21 reflection and Material$* JNI enums).
        if (!Regex("""-keep\s+class\s+com\.google\.android\.filament\.\*\*\s*\{\s*\*;\s*}""").containsMatchIn(activeRules)) {
            problems += "Missing full Filament keep rule (-keep class com.google.android.filament.** { *; })"
        }
        // MapLibre native methods, GeoJSON models, and @Keep JNI callbacks.
        if (!Regex("""-keep\s+class\s+org\.maplibre\.android\.\*\*\s*\{\s*native\s+<methods>;\s*}""").containsMatchIn(activeRules)) {
            problems += "Missing MapLibre native methods keep rule for org.maplibre.android.**"
        }
        if (!Regex("""-keep\s+class\s+org\.maplibre\.geojson\.\*\*\s*\{\s*\*;\s*}""").containsMatchIn(activeRules)) {
            problems += "Missing MapLibre GeoJSON keep rule for org.maplibre.geojson.**"
        }
        // Play Asset Delivery (ships no consumer proguard.txt in asset-delivery:2.3.0 AAR).
        for (pkg in listOf(
            "com.google.android.play.core.assetpacks.**",
            "com.google.android.play.core.common.**",
            "com.google.android.play.core.listener.**",
        )) {
            if (!Regex("""-keep\s+class\s+${Regex.escape(pkg)}\s*\{\s*\*;\s*}""").containsMatchIn(activeRules)) {
                problems += "Missing Play Asset Delivery keep rule for $pkg"
            }
        }
        // AndroidX Room / WorkManager / App Startup under R8 full mode (decision 2562).
        if (!Regex("""-keep\s+class\s+\*\s+extends\s+androidx\.room\.RoomDatabase\s*\{[^}]*<init>\(\);[^}]*}""").containsMatchIn(activeRules)) {
            problems += "Missing RoomDatabase no-arg constructor keep rule for R8 full mode"
        }
        if (!Regex("""-keep\s+class\s+androidx\.work\.impl\.WorkDatabase_Impl\s*\{\s*\*;\s*}""").containsMatchIn(activeRules)) {
            problems += "Missing WorkDatabase_Impl keep rule for R8 full mode"
        }
        if (!Regex("""-keep\s+class\s+\*\s+extends\s+androidx\.work\.ListenableWorker\s*\{[^}]*<init>\([^)]*WorkerParameters\);[^}]*}""").containsMatchIn(activeRules)) {
            problems += "Missing ListenableWorker constructor keep rule for R8 full mode"
        }
        if (!Regex("""-keep\s+class\s+\*\s+extends\s+androidx\.startup\.Initializer\s*\{[^}]*<init>\(\);[^}]*}""").containsMatchIn(activeRules)) {
            problems += "Missing androidx.startup.Initializer constructor keep rule for R8 full mode"
        }
        // Play Console crash stack trace deobfuscation.
        val keepAttrs = Regex("""-keepattributes\s+([^\n]+)""").findAll(activeRules).map { it.groupValues[1] }.joinToString(",")
        if ("SourceFile" !in keepAttrs) problems += "Missing SourceFile in -keepattributes"
        if ("LineNumberTable" !in keepAttrs) problems += "Missing LineNumberTable in -keepattributes"
        if (!Regex("""-renamesourcefileattribute\s+SourceFile\b""").containsMatchIn(activeRules)) {
            problems += "Missing -renamesourcefileattribute SourceFile"
        }
        return problems
    }

    private fun releaseGradleR8Problems(gradle: String): List<String> {
        val code = stripKotlinComments(gradle)
        val buildTypes = extractBlock(code, "buildTypes") ?: return listOf("Missing buildTypes block")
        val release = extractBlock(buildTypes, "getByName(\"release\")") ?: return listOf("Missing release buildType block")
        return listOfNotNull(
            "release buildType does not enable isMinifyEnabled = true".takeIf { !Regex("""\bisMinifyEnabled\s*=\s*true\b""").containsMatchIn(release) },
            "release buildType does not enable isShrinkResources = true".takeIf { !Regex("""\bisShrinkResources\s*=\s*true\b""").containsMatchIn(release) },
            "release buildType does not configure proguard-android-optimize.txt and proguard-rules.pro".takeIf {
                !release.contains("proguardFiles(getDefaultProguardFile(\"proguard-android-optimize.txt\"), \"proguard-rules.pro\")")
            },
            "release buildType does not preserve SYMBOL_TABLE native debug symbols".takeIf {
                !Regex("""\bdebugSymbolLevel\s*=\s*"SYMBOL_TABLE"""").containsMatchIn(release)
            },
        )
    }

    // endregion

    // region Source parsers

    private data class ExternalFunDecl(
        val ownerFqn: String,
        val name: String,
        val jvmDescriptor: String,
    )

    private data class ReflectionFindings(
        val serializableClasses: Set<String>,
        val forNameTargets: Set<String>,
    )

    private fun stripKotlinComments(source: String): String {
        val out = StringBuilder(source.length)
        var i = 0
        var inString = false
        var inTripleString = false
        while (i < source.length) {
            when {
                !inString && !inTripleString && source.startsWith("/*", i) -> {
                    val end = source.indexOf("*/", i + 2)
                    if (end < 0) break
                    // Preserve newlines so line-oriented regexes keep working.
                    for (j in i until end + 2) if (source[j] == '\n') out.append('\n')
                    i = end + 2
                }
                !inString && !inTripleString && source.startsWith("//", i) -> {
                    val end = source.indexOf('\n', i + 2)
                    if (end < 0) break
                    out.append('\n')
                    i = end + 1
                }
                !inString && source.startsWith("\"\"\"", i) -> {
                    inTripleString = !inTripleString
                    out.append("\"\"\"")
                    i += 3
                }
                !inTripleString && source[i] == '"' -> {
                    val escaped = i > 0 && source[i - 1] == '\\' && (i < 2 || source[i - 2] != '\\')
                    if (!escaped) inString = !inString
                    out.append(source[i])
                    i++
                }
                else -> {
                    out.append(source[i])
                    i++
                }
            }
        }
        return out.toString()
    }

    private fun scanExternalFunctions(kotlinRoot: File): List<ExternalFunDecl> {
        val results = mutableListOf<ExternalFunDecl>()
        val pkgRegex = Regex("""^\s*package\s+([A-Za-z0-9_.]+)""", RegexOption.MULTILINE)
        val ownerRegex = Regex("""\b(?:object|class)\s+([A-Za-z0-9_]+)\b""")
        val extFunRegex = Regex("""\bexternal\s+fun\s+([A-Za-z0-9_]+)\s*\(([^)]*)\)(?:\s*:\s*([A-Za-z0-9_?]+))?""")

        for (file in kotlinRoot.walkTopDown().filter { it.isFile && it.extension == "kt" }) {
            val cleaned = stripKotlinComments(file.readText())
            if ("external fun" !in cleaned) continue
            val pkg = pkgRegex.find(cleaned)?.groupValues?.get(1) ?: ""
            for (match in extFunRegex.findAll(cleaned)) {
                val prefix = cleaned.substring(0, match.range.first)
                val ownerName = ownerRegex.findAll(prefix).lastOrNull()?.groupValues?.get(1)
                    ?: "${file.nameWithoutExtension}Kt"
                val ownerFqn = if (pkg.isNotEmpty()) "$pkg.$ownerName" else ownerName
                val fnName = match.groupValues[1]
                val paramsRaw = match.groupValues[2]
                val retRaw = match.groupValues[3].ifBlank { "Unit" }
                val descriptor = buildJvmDescriptor(paramsRaw, retRaw)
                results += ExternalFunDecl(ownerFqn, fnName, descriptor)
            }
        }
        return results
    }

    private fun buildJvmDescriptor(paramsRaw: String, returnType: String): String {
        val params = paramsRaw.split(",")
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .joinToString("") { param ->
                val kotlinType = param.substringAfter(':').trim().substringBefore('=').trim()
                kotlinTypeToJvmDescriptor(kotlinType)
            }
        return "($params)${kotlinTypeToJvmDescriptor(returnType)}"
    }

    private fun kotlinTypeToJvmDescriptor(rawType: String): String = when (rawType.removeSuffix("?")) {
        "Unit" -> "V"
        "Boolean" -> "Z"
        "Byte" -> "B"
        "Short" -> "S"
        "Char" -> "C"
        "Int" -> "I"
        "Long" -> "J"
        "Float" -> "F"
        "Double" -> "D"
        "BooleanArray" -> "[Z"
        "ByteArray" -> "[B"
        "ShortArray" -> "[S"
        "CharArray" -> "[C"
        "IntArray" -> "[I"
        "LongArray" -> "[J"
        "FloatArray" -> "[F"
        "DoubleArray" -> "[D"
        "String" -> "Ljava/lang/String;"
        "ByteBuffer" -> "Ljava/nio/ByteBuffer;"
        else -> "L${rawType.removeSuffix("?").replace('.', '/')};"
    }

    private fun parseJniFindClassTargets(jniC: String): Set<String> {
        val targets = mutableSetOf<String>()
        val macroMatch = Regex("""#define\s+CLASS_NAME\s+"([^"]+)"""").find(jniC)
        if (macroMatch != null) {
            targets += macroMatch.groupValues[1].replace('/', '.')
        }
        val literalFindClass = Regex("""FindClass\s*\(\s*env\s*,\s*"([^"]+)"\s*\)""")
        for (match in literalFindClass.findAll(jniC)) {
            val raw = match.groupValues[1]
            if (!raw.startsWith("java/")) {
                targets += raw.replace('/', '.')
            }
        }
        return targets
    }

    private fun parseJniRegisteredMethods(jniC: String): Map<String, String> {
        val table = jniC.substringAfter("static const JNINativeMethod methods[] = {").substringBefore("};")
        val entryRegex = Regex("""\{\s*"([^"]+)"\s*,\s*"([^"]+)"\s*,""")
        return entryRegex.findAll(table).associate { it.groupValues[1] to it.groupValues[2] }
    }

    private fun parseNamespace(gradle: String): String =
        Regex("""\bnamespace\s*=\s*"([^"]+)"""").find(gradle)?.groupValues?.get(1)
            ?: error("Could not find android.namespace in build.gradle.kts")

    private fun parseManifestComponents(manifestXml: String, namespace: String): Set<String> {
        val factory = DocumentBuilderFactory.newInstance().apply { isNamespaceAware = true }
        val doc = factory.newDocumentBuilder().parse(manifestXml.byteInputStream())
        val out = mutableSetOf<String>()
        for (tag in listOf("activity", "service", "receiver", "provider")) {
            val nodes = doc.getElementsByTagName(tag)
            for (i in 0 until nodes.length) {
                val element = nodes.item(i) as Element
                val raw = element.getAttributeNS(ANDROID_NS, "name").trim()
                if (raw.isEmpty()) continue
                val fqn = when {
                    raw.startsWith(".") -> "$namespace$raw"
                    "." !in raw -> "$namespace.$raw"
                    else -> raw
                }
                out += fqn
            }
        }
        return out
    }

    private fun scanSerializationAndReflection(kotlinRoot: File): ReflectionFindings {
        val serializable = mutableSetOf<String>()
        val forName = mutableSetOf<String>()
        val pkgRegex = Regex("""^\s*package\s+([A-Za-z0-9_.]+)""", RegexOption.MULTILINE)
        val serializableRegex = Regex("""@Serializable\b(?:\([^)]*\))?\s*(?:(?:public|internal|private|data|sealed|enum|value|abstract|open|final)\s+)*(?:class|object|interface)\s+([A-Za-z0-9_]+)""")
        val forNameRegex = Regex("""Class\.forName\(\s*"([^"]+)"\s*\)""")

        for (file in kotlinRoot.walkTopDown().filter { it.isFile && it.extension == "kt" }) {
            val cleaned = stripKotlinComments(file.readText())
            val pkg = pkgRegex.find(cleaned)?.groupValues?.get(1) ?: ""
            for (match in serializableRegex.findAll(cleaned)) {
                val name = match.groupValues[1]
                serializable += if (pkg.isNotEmpty()) "$pkg.$name" else name
            }
            for (match in forNameRegex.findAll(cleaned)) {
                forName += match.groupValues[1]
            }
        }
        return ReflectionFindings(serializableClasses = serializable, forNameTargets = forName)
    }

    private fun extractBlock(text: String, header: String): String? {
        val start = Regex("""\b${Regex.escape(header)}\s*\{""").find(text)?.range?.last ?: return null
        var depth = 1
        var index = start + 1
        while (index < text.length && depth > 0) {
            when (text[index]) {
                '{' -> depth++
                '}' -> depth--
            }
            index++
        }
        return if (depth == 0) text.substring(start + 1, index - 1) else null
    }

    // endregion

    private companion object {
        const val ANDROID_NS = "http://schemas.android.com/apk/res/android"
    }
}

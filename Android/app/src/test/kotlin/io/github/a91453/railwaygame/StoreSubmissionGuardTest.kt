package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.data.CreditLanguage
import io.github.a91453.railwaygame.data.CreditSectionId
import io.github.a91453.railwaygame.data.DataSourceCreditEntry
import io.github.a91453.railwaygame.data.DataSourceCreditsCatalog
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.w3c.dom.Element
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

/**
 * Decision 2408: what would have Google Play turn the game down, read from the
 * sources before a bundle is made, as iOS's `AppStoreSubmissionGuardTests`
 * does for the App Store. Each check is a function that says what is wrong, so
 * [everyGuard_stopsABreach] can hand each one a breach.
 *
 * What others already hold is left to them: the merged manifest's permissions
 * (decision 1737, `verifyMergedManifestPermissions`), the 16 KB check's place
 * in the probe ([ReleaseAnd16KbGuardTest]), the credits beside iOS's
 * ([DataSourceCreditsParityTest]) and the strings' names and arguments
 * ([StringsAndWiringTest]).
 */
class StoreSubmissionGuardTest {
    private val main = StringsAndWiringTestSources.mainDir()
    private val appDir = File(main.absoluteFile, "../..").canonicalFile
    private val androidDir = appDir.parentFile!!

    private fun parse(xml: String): Element =
        DocumentBuilderFactory.newInstance().apply { isNamespaceAware = true }.newDocumentBuilder().parse(xml.byteInputStream()).documentElement

    private fun Element.all(tag: String): List<Element> = getElementsByTagName(tag).let { nodes -> (0 until nodes.length).map { nodes.item(it) as Element } }

    // region The manifest and the build

    private fun manifestProblems(xml: String): List<String> {
        val manifest = parse(xml)
        val permissions = listOf("uses-permission", "uses-permission-sdk-23").flatMap { manifest.all(it) }
        val removed = REMOVED_PERMISSIONS.mapNotNull { name ->
            val own = permissions.filter { it.getAttributeNS(ANDROID, "name") == name }
            when {
                own.isEmpty() -> "$name is not taken out of the libraries' manifests"
                own.any { it.getAttributeNS(TOOLS, "node") != "remove" } -> "$name is asked for"
                else -> null
            }
        }
        val application = manifest.all("application").single()
        return removed + listOfNotNull(
            "allowBackup is not false".takeIf { application.getAttributeNS(ANDROID, "allowBackup") != "false" },
            "no dataExtractionRules".takeIf { application.getAttributeNS(ANDROID, "dataExtractionRules") != "@xml/data_extraction_rules" },
            "usesCleartextTraffic is not false".takeIf { application.getAttributeNS(ANDROID, "usesCleartextTraffic") != "false" },
            "the app is debuggable".takeIf { application.getAttributeNS(ANDROID, "debuggable") == "true" },
        )
    }

    private fun buildProblems(gradle: String): List<String> {
        val code = gradle.lines().filterNot { it.trim().startsWith("//") }.joinToString("\n")
        val target = Regex("""\btargetSdk\s*=\s*(\d+)""").findAll(code).map { it.groupValues[1].toInt() }.toList()
        return listOfNotNull(
            "targetSdk is $target, not one of $LEAST_TARGET_SDK or more".takeIf { target.size != 1 || target[0] < LEAST_TARGET_SDK },
            "the native libraries are not stored page-aligned".takeIf { !Regex("""useLegacyPackaging\s*=\s*false""").containsMatchIn(code) },
        )
    }

    /** The release's bundle, not the probe's APKs: checked after it is built, before it goes anywhere, and a failure stops the job. */
    private fun releaseWorkflowProblems(workflow: String): List<String> {
        val lines = workflow.lines().map { it.trim() }.filterNot { it.startsWith("#") }
        val check = lines.indexOfFirst { it.startsWith("python3 -I tools/android-probe/check-apk-16kb.py") && it.endsWith("app-release.aab") }
        val built = lines.indexOfLast { it.contains("./gradlew") }
        // The workflow uploads the native libraries and the packs before; the bundle is copied out of the build's folder to be sent.
        val sent = lines.indexOfFirst { it.startsWith("cp ") && it.contains("app-release.aab") }
        return listOfNotNull(
            "the release's bundle does not go through the 16 KB check".takeIf { check < 0 },
            "the 16 KB check does not come after the build".takeIf { check in 0 until built || built < 0 },
            "the bundle goes out before the 16 KB check".takeIf { sent < check || sent < 0 },
        )
    }

    @Test
    fun manifest_asksForNoLocationWifiOrAdvertisingId_andKeepsNoBackup() {
        assertEquals(emptyList<String>(), manifestProblems(File(main, "AndroidManifest.xml").readText()))
        assertTrue(File(main, "res/xml/data_extraction_rules.xml").isFile)
    }

    @Test
    fun theBuild_targetsWhatPlayAsks_andItsBundleIsCheckedFor16KbPages() {
        assertEquals(emptyList<String>(), buildProblems(File(appDir, "build.gradle.kts").readText()))
        val workflow = StringsAndWiringTestSources.repositoryFile(".github/workflows/android-release-aab.yml").readText()
        assertEquals(emptyList<String>(), releaseWorkflowProblems(workflow))
    }

    // endregion

    // region Private paths

    /** A path of someone's own computer, not a part of a web address (`example.org/home/`). */
    private fun privatePathProblems(name: String, text: String): List<String> =
        PRIVATE_PATH.findAll(text).map { "$name: ${it.value}" }.toList()

    @Test
    fun noShippedFile_namesAPathOnSomeonesComputer() {
        val modules = androidDir.listFiles()!!.filter { it.name.startsWith("pack_") }.sorted()
        assertEquals("the asset packs", 5, modules.size)
        val files = (listOf(main) + modules.map { File(it, "src/main") }).flatMap { folder ->
            folder.walkTopDown().filter { it.isFile && it.extension in TEXT_FILES }
        } + (modules + appDir).map { File(it, "build.gradle.kts") }
        assertTrue("found only ${files.size} files", files.size > 500)
        assertEquals(emptyList<String>(), files.flatMap { privatePathProblems(it.path, it.readText()) })
    }

    // endregion

    // region Whose Taiwan's 3D buildings are

    /**
     * Taiwan's 3D buildings are the game's own models. Japan's 3D city models
     * (Project PLATEAU) are of Japan's maps alone, whose credits must name
     * them; the National Land Surveying and Mapping Center is a source of
     * railway lines alone, never of a building. [ofTaiwan]: [text] is about
     * Taiwan whether it says so or not.
     */
    private fun taiwanClaimProblems(where: String, text: String, ofTaiwan: Boolean): List<String> = listOfNotNull(
        // The project's name, not a plateau of land.
        "$where says Taiwan's are PLATEAU's: $text".takeIf { "PLATEAU" in text && (ofTaiwan || TAIWAN.containsMatchIn(text)) },
        "$where says a building is the National Land Surveying and Mapping Center's: $text"
            .takeIf { SURVEYING_CENTRE.containsMatchIn(text) && BUILDING.containsMatchIn(text) },
    )

    private fun DataSourceCreditEntry.texts(): List<String> = (listOf(title, detail, notice) + links.map { it.title }).flatMap { it.all }

    @Test
    fun taiwansBuildings_areCreditedToNoGovernment_andJapansStillToPlateau() {
        val japan = setOf(CreditSectionId.KYUSHU, CreditSectionId.KANSAI)
        val problems = mutableListOf<String>()
        val plateau = mutableSetOf<CreditSectionId>()
        for (section in DataSourceCreditsCatalog.sections) {
            for (credit in section.credits) for (text in credit.texts()) {
                if ("PLATEAU" in text) plateau += section.id
                problems += taiwanClaimProblems("${section.id}/${credit.id}", text, ofTaiwan = section.id !in japan)
            }
        }
        for (language in CreditLanguage.entries) {
            for (region in listOf(null, "taiwan")) {
                problems += taiwanClaimProblems("the corner", DataSourceCreditsCatalog.map3DCorner(region, language), ofTaiwan = true)
            }
            for (region in listOf("fukuoka", "jp-kansai")) assertTrue("$region's corner", "PLATEAU" in DataSourceCreditsCatalog.map3DCorner(region, language))
        }
        assertEquals("Japan's two maps credit PLATEAU, no other does", japan, plateau)
        for (folder in LANGUAGES) for ((name, text) in strings(folder)) problems += taiwanClaimProblems("$folder/$name", text, ofTaiwan = false)
        // Whatever else the app says: the lines of code that name either, comments aside.
        for (file in File(main, "kotlin").walkTopDown().filter { it.extension == "kt" }) {
            for (line in file.readLines().map { it.trim() }) {
                if (line.startsWith("//") || line.startsWith("*") || line.startsWith("/*")) continue
                problems += taiwanClaimProblems(file.name, line, ofTaiwan = false)
            }
        }
        assertEquals(emptyList<String>(), problems)
    }

    // endregion

    // region Licences

    private fun openStreetMapProblems(where: String, text: String): List<String> =
        if (Regex("""©[^·|]*OpenStreetMap""").containsMatchIn(text)) emptyList() else listOf("$where does not credit OpenStreetMap: $text")

    private fun iscProblems(text: String): List<String> {
        val words = text.split(Regex("\\s+")).joinToString(" ")
        return listOf(
            "ISC License",
            "Copyright (c) 2016, Mapbox",
            "Permission to use, copy, modify, and/or distribute this software for any purpose with or without fee is hereby granted, " +
                "provided that the above copyright notice and this permission notice appear in all copies.",
            "THE SOFTWARE IS PROVIDED \"AS IS\" AND THE AUTHOR DISCLAIMS ALL WARRANTIES",
        ).filterNot { it in words }.map { "earcut's licence lacks: $it" }
    }

    @Test
    fun openStreetMap_isCreditedOnEveryMap_2dAnd3d_inEveryLanguage() {
        val problems = mutableListOf<String>()
        for (region in listOf(null, "taiwan", "hongKong", "fukuoka", "jp-kansai", "rovaniemi")) {
            for (language in CreditLanguage.entries) {
                problems += openStreetMapProblems("$region's corner in $language", DataSourceCreditsCatalog.map3DCorner(region, language))
            }
        }
        for (folder in LANGUAGES) problems += openStreetMapProblems(folder, strings(folder).getValue("osm_attribution_description"))
        for (style in listOf("style-light.json", "style-dark.json")) {
            problems += openStreetMapProblems(style, File(main, "assets/basemap/$style").readText())
        }
        assertEquals(emptyList<String>(), problems)
        val credit = DataSourceCreditsCatalog.section(CreditSectionId.GLOBAL).credits.single { it.id == "openStreetMap" }
        for (text in credit.notice.all) assertTrue(text, "ODbL" in text)
        assertTrue(credit.links.map { it.url }.containsAll(listOf(DataSourceCreditsCatalog.OSM_COPYRIGHT_URL, DataSourceCreditsCatalog.ODBL_URL)))
    }

    @Test
    fun earcutsLicence_comesWhole_andThePageOpensIt() {
        assertEquals(emptyList<String>(), iscProblems(StringsAndWiringTestSources.repositoryFile("RailwayGameApp/Resources/Licenses/earcut-ISC.txt").readText()))
        // The build copies it to where the page reads it.
        assertTrue(File(appDir, "build.gradle.kts").readText().contains("RailwayGameApp/Resources/Licenses/earcut-ISC.txt"))
        val opened = DataSourceCreditsCatalog.section(CreditSectionId.OPEN_SOURCE).credits.single { it.id == "earcut" }.licenses
        assertEquals(listOf("licenses/earcut-ISC.txt"), opened.map { it.assetPath })
    }

    // endregion

    // region The three languages

    /** Every text of `res/<folder>/strings*.xml`, a plural's by its quantity. */
    private fun strings(folder: String): Map<String, String> {
        val out = LinkedHashMap<String, String>()
        val files = File(main, "res/$folder").listFiles()!!.filter { it.name.startsWith("strings") && it.extension == "xml" }.sorted()
        val expected = File(main, "res/values").listFiles()!!.filter { it.name.startsWith("strings") && it.extension == "xml" }.map { it.name }.sorted()
        assertTrue("$folder's core files", expected.containsAll(listOf("strings.xml", "strings_achievements.xml", "strings_audio.xml", "strings_finance.xml", "strings_insolvency.xml", "strings_timetable.xml")))
        assertEquals("$folder's files", expected, files.map { it.name })
        for (file in files) {
            val resources = parse(file.readText())
            for (string in resources.all("string")) out[string.getAttribute("name")] = string.textContent
            for (plural in resources.all("plurals")) {
                for (item in plural.all("item")) out["${plural.getAttribute("name")}/${item.getAttribute("quantity")}"] = item.textContent
            }
        }
        return out
    }

    /** What is wrong with [text], said in [folder]'s language where English says [english] (null: nothing to compare). */
    private fun textProblems(folder: String, name: String, text: String, english: String?): List<String> {
        val here = "$folder/$name"
        val problems = mutableListOf<String>()
        if (text.isBlank()) problems += "$here is empty"
        PLACEHOLDER.find(text)?.let { problems += "$here has a placeholder: ${it.value}" }
        val foreign = when (folder) {
            "values" -> Regex("[\\u3000-\\u30FF\\u3400-\\u9FFF\\uFF00-\\uFFEF]").findAll(text).map { it.value }.toSet()
            // The middle dot is Chinese's too; Japan's own shapes are not.
            "values-zh-rTW" -> Regex("[\\u3041-\\u3096\\u30A1-\\u30FA\\u30FC$JAPANS_SHAPES]").findAll(text).map { it.value }.toSet()
            else -> Regex("[$TAIWANS_SHAPES]").findAll(text).map { it.value }.toSet()
        }
        if (foreign.isNotEmpty()) problems += "$here holds another language's $foreign: $text"
        val words = text.replace(Regex("""%\d+\$[^a-zA-Z]*[a-zA-Z]"""), "")
        if (folder != "values" && text == english && name !in PROPER_NAMES && Regex("[A-Za-z]{3}").containsMatchIn(words)) problems += "$here is the English left in place: $text"
        return problems
    }

    @Test
    fun theThreeLanguages_leaveNoPlaceholder_andNoOtherLanguageInPlace() {
        val english = strings("values")
        assertTrue("found only ${english.size} texts", english.size > 800)
        for (folder in LANGUAGES) {
            val table = strings(folder)
            assertEquals(folder, english.keys.map { it.substringBefore('/') }.toSet(), table.keys.map { it.substringBefore('/') }.toSet())
            assertEquals(emptyList<String>(), table.flatMap { (name, text) -> textProblems(folder, name, text, english[name]) })
        }
        for (name in PROPER_NAMES) assertTrue("$name is no text any more", name in english)
    }

    /**
     * Decision 2615: the app on Google Play speaks of Google Play's own
     * services. Another platform's purchase sharing, account or cloud does not
     * exist here, and naming one sends the player looking for it.
     */
    private fun otherPlatformProblems(where: String, text: String): List<String> =
        OTHER_PLATFORM.findAll(text).map { "$where names another platform's ${it.value}: $text" }.toList()

    @Test
    fun noText_namesAnotherPlatformsServices() {
        for (folder in LANGUAGES) {
            assertEquals(emptyList<String>(), strings(folder).flatMap { (name, text) -> otherPlatformProblems("$folder/$name", text) })
        }
    }

    // endregion

    /** A guard that finds nothing wrong with anything would be no guard. */
    @Test
    fun everyGuard_stopsABreach() {
        fun manifest(permissions: String, application: String) =
            """<manifest xmlns:android="$ANDROID" xmlns:tools="$TOOLS">$permissions<application $application/></manifest>"""
        val removed = REMOVED_PERMISSIONS.joinToString("") { """<uses-permission android:name="$it" tools:node="remove"/>""" }
        val kept = """android:allowBackup="false" android:dataExtractionRules="@xml/data_extraction_rules" android:usesCleartextTraffic="false""""
        assertEquals(emptyList<String>(), manifestProblems(manifest(removed, kept)))
        for (name in REMOVED_PERMISSIONS) {
            val entry = """<uses-permission android:name="$name" tools:node="remove"/>"""
            assertEquals(name, 1, manifestProblems(manifest(removed.replace(entry, ""), kept)).size)
            assertEquals(name, 1, manifestProblems(manifest(removed.replace(entry, """<uses-permission android:name="$name"/>"""), kept)).size)
            assertEquals(name, 1, manifestProblems(manifest("""$removed<uses-permission-sdk-23 android:name="$name"/>""", kept)).size)
        }
        assertEquals(1, manifestProblems(manifest(removed, kept.replace("""allowBackup="false"""", """allowBackup="true""""))).size)
        assertEquals(1, manifestProblems(manifest(removed, kept.replace("""usesCleartextTraffic="false"""", """usesCleartextTraffic="true""""))).size)
        assertEquals("a backup and cleartext traffic must be locked explicitly", 3, manifestProblems(manifest(removed, "")).size)
        assertEquals(1, manifestProblems(manifest(removed, """$kept android:debuggable="true"""")).size)

        val build = "targetSdk = 37\nuseLegacyPackaging = false"
        assertEquals(emptyList<String>(), buildProblems(build))
        assertEquals(1, buildProblems(build.replace("37", "35")).size)
        assertEquals(1, buildProblems(build.replace("targetSdk", "// targetSdk")).size)
        assertEquals(1, buildProblems(build.replace("false", "true")).size)

        val check = "python3 -I tools/android-probe/check-apk-16kb.py --require-debug-symbols app-release.aab"
        val bundled = "./gradlew bundleRelease"
        val copy = "cp app/build/app-release.aab out/app-release.aab"
        assertEquals(emptyList<String>(), releaseWorkflowProblems("$bundled\n$check\n$copy"))
        for (breach in listOf("$bundled\n# $check\n$copy", "$check\n$bundled\n$copy", "$bundled\n$copy\n$check", "$bundled\n$check")) {
            assertEquals(breach, 1, releaseWorkflowProblems(breach).size)
        }

        for (path in listOf("/Users/someone/model.glb", "file:///home/someone/x", "\"/Volumes/Disk/x\"", "C:\\Users\\someone")) {
            assertEquals(path, 1, privatePathProblems("bad", path).size)
        }
        assertEquals(emptyList<String>(), privatePathProblems("good", "https://example.org/home/page"))

        for (claim in listOf(
            "Taiwan's buildings: Project PLATEAU", "臺北的白模取自 PLATEAU", "Buildings by the National Land Surveying and Mapping Center",
            "台灣 3D 建物白模：內政部國土測繪中心", "NLSC 3D building models",
        )) {
            assertEquals(claim, 1, taiwanClaimProblems("bad", claim, ofTaiwan = false).size)
        }
        assertEquals(1, taiwanClaimProblems("bad", "© OpenStreetMap · PLATEAU", ofTaiwan = true).size)
        for (fair in listOf("Project PLATEAU: Osaka City (2025)", "Taiwan's Linkou plateau", "內政部國土測繪中心 2026 年臺灣鐵路、高速鐵路、捷運")) {
            assertEquals(emptyList<String>(), taiwanClaimProblems("good", fair, ofTaiwan = false))
        }

        assertEquals(1, openStreetMapProblems("bad", "© Overture Maps · PLATEAU").size)
        assertEquals("no ©", 1, openStreetMapProblems("bad", "OpenStreetMap · PLATEAU").size)
        assertTrue(iscProblems("ISC License\nCopyright (c) 2016, Mapbox").isNotEmpty())

        for (named in listOf("through Family Sharing", "透過家人共享", "ファミリー共有で", "saved in iCloud", "your Apple Account", "your Apple\u00A0ID", "on the App Store", "a TestFlight build", "iPhone", "iPad", "iOS 27")) {
            assertEquals(named, 1, otherPlatformProblems("bad", named).size)
        }
        for (fair in listOf("shared with this Google Account", "這個 Google 帳號", "a pineapple cake shop", "the studios")) {
            assertEquals(emptyList<String>(), otherPlatformProblems("good", fair))
        }

        val breaches = listOf(
            Triple("values", "Map 地圖", "Map 地圖"), Triple("values", "TODO: write this", "TODO: write this"), Triple("values", "", ""),
            Triple("values-zh-rTW", "駅の設定", "Station settings"), Triple("values-zh-rTW", "Station settings", "Station settings"),
            Triple("values-zh-rTW", "車站 %d 座", "%d stations"), Triple("values-zh-rTW", "待翻譯", "Close"), Triple("values-ja", "車站設定與區域", "Station settings"),
            Triple("values-ja", "Station settings", "Station settings"), Triple("values-ja", "{name}の駅", "{name} station"),
        )
        for ((folder, text, english) in breaches) assertTrue("$folder: $text", textProblems(folder, "breach", text, english).isNotEmpty())
        val fine = listOf(
            Triple("values", "%1\$d cars · 5%", "%1\$d cars · 5%"), Triple("values-zh-rTW", "九州・山口，不到 1%", "Kyushu"),
            Triple("values-ja", "台湾の駅 %1\$d", "Taiwan's stations %1\$d"), Triple("values-ja", "%1\$s · %2\$s", "%1\$s · %2\$s"),
        )
        for ((folder, text, english) in fine) assertEquals(emptyList<String>(), textProblems(folder, "fine", text, english))
    }

    private companion object {
        const val ANDROID = "http://schemas.android.com/apk/res/android"
        const val TOOLS = "http://schemas.android.com/tools"

        /** Google Play's floor for new apps and updates since 2026-08-31. */
        const val LEAST_TARGET_SDK = 36

        /** Data safety says none of these is collected. */
        val REMOVED_PERMISSIONS = listOf(
            "android.permission.ACCESS_FINE_LOCATION",
            "android.permission.ACCESS_COARSE_LOCATION",
            "android.permission.ACCESS_WIFI_STATE",
            "com.google.android.gms.permission.AD_ID",
        )

        val TEXT_FILES = setOf("kt", "xml", "json", "txt", "md", "properties")
        val PRIVATE_PATH = Regex("""(?<![A-Za-z0-9.-])(?:/(?:Users|home|Volumes)/|[A-Z]:\\+Users\\)[^\s"']*""")

        val TAIWAN = Regex("Taiwan|Taipei|Taichung|Tainan|Kaohsiung|[台臺][灣湾北中南]|高雄")
        val SURVEYING_CENTRE = Regex("NLSC|National Land Surveying and Mapping|國土測繪|国土測絵")
        val BUILDING = Regex("building|3D|white model|landmark|建物|建築|白模|模型|地標|モデル|ランドマーク", RegexOption.IGNORE_CASE)

        val LANGUAGES = listOf("values", "values-zh-rTW", "values-ja")

        val OTHER_PLATFORM = Regex(
            "Family Sharing|家人共享|家庭共享|ファミリー共有|iCloud|Apple[ \\u00A0](?:Account|ID)|App Store|TestFlight|\\biPhone|\\biPad|\\biOS\\b",
        )

        /** The names of software, the same in every language. */
        val PROPER_NAMES = setOf("credit_openmaptiles_title", "credit_maplibre_title", "credit_filament_title")
        val PLACEHOLDER = Regex(
            """\b(?:TODO|FIXME|TBD|XXX|PLACEHOLDER|REPLACE_ME)\b|lorem ipsum|<#|\$\{|\{\w*\}|%(?=[@A-Za-z])|待翻譯|待補|未翻訳""",
            RegexOption.IGNORE_CASE,
        )

        /** Characters only one of the two writes: the same words' in Taiwan's shape, then in Japan's (台 and 並 are both's). */
        const val TAIWANS_SHAPES = "灣與區數變樂藝實對圖國學會發點廣轉應關單將鐵總觀覽擴壓圍醫營榮驛圓鹽歐價繪氣歸舊舉據輕經繼顯驗檢權縣險廳齊濟雜參殘絲齒兒寫收從縱處稱燒證條狀乘讓觸盡醉隨聲靜攝專戰淺錢雙裝插增藏屬續體帶滯澤擇擔團彈斷遲晝聽傳燈當獨讀惱賣拔濱佛步豐滿譯藥樣來亂龍兩綠勵禮靈齡爐勞樓號這"
        const val JAPANS_SHAPES = "湾区数変楽芸実対図国学会発点広転応関単将鉄総観覧拡圧囲医営栄駅円塩欧価絵気帰旧挙拠軽経継顕験検権県険庁斉済雑参残糸歯児写収従縦処称焼証条状乗譲触尽酔随声静摂専戦浅銭双装挿増蔵属続体帯滞沢択担団弾断遅昼聴伝灯当独読悩売抜浜仏歩豊満訳薬様来乱竜両緑励礼霊齢炉労楼号"
    }
}

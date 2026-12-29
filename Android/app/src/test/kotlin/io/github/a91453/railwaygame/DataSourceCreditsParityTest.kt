package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.data.CreditSectionId
import io.github.a91453.railwaygame.data.DataSourceCreditEntry
import io.github.a91453.railwaygame.data.DataSourceCreditsCatalog
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 1973: iOS's credits (`Sources/GamePresentation/DataSourceCredits*.swift`)
 * read as text beside Android's. Every iOS credit is on Android's page, part
 * of one there, or listed below with why Android has no need of it; the maps
 * outside Taiwan say the same words. A credit added or reworded on iOS turns
 * this red until Android follows.
 */
class DataSourceCreditsParityTest {
    private val catalog = DataSourceCreditsCatalog

    /** iOS credits Android says under another id: the id there. */
    private val saidBy = mapOf(
        // The disclaimer stands at the head of Android's page (strings.xml, sources_disclaimer_*).
        "realBuses" to "tdx",
        "realCoaches" to "tdx",
        "overtureBuildings" to "overture",
        "taiwanBaseMap" to "openMapTiles",
        "mapLibre" to "maplibre",
        "copernicusDEM" to "copernicusDem",
        "slopNewYork" to "mitNotices",
        // Decision 2381: its earcut; its puff is not in this app.
        "map3DGround" to "earcut",
    )

    /**
     * What this app has not got, with the files that would be in its build and
     * the words that would be in its code if it had: both are looked for.
     */
    private class Absent(val what: String, val files: List<String> = emptyList(), val code: List<String> = emptyList())

    /** iOS credits of something this app does not carry (decision 2406: each checked against what it does carry). */
    private val notOnAndroid = mapOf(
        "travelSurvey" to Absent("riders who take a scooter or a car: a new Android game leaves that rule off"),
        "sightVisitors" to Absent("the sights' visitors", files = listOf("taiwan_sight_visitors.json")),
        "appleMaps" to Absent("Apple's base map, which only Apple's devices have"),
        "openFreeMap" to Absent("OpenFreeMap's base map", code = listOf("openfreemap.org")),
        "taiwanStreetLevels" to Absent("Taiwan's surveyed street levels", files = listOf("taiwan_road_levels.dat")),
        "wikidata" to Absent("the city list", code = listOf("wikidata.org")),
        "worldUrbanizationProspects" to Absent("the city list", code = listOf("population.un.org")),
        "temples" to Absent("the temples outside the 3D packs", files = listOf("taiwan_temples.json")),
        "buildingStoreys" to Absent("the storeys of Taiwan's buildings", files = listOf("taiwan_buildings.pmtiles", "taiwan_registry_houses.dat")),
        "noBuildLand" to Absent("the 3D map's airports and open land", files = listOf("taiwan_no_build.json", "taiwan_airfields.json")),
        "taipeiGarbageTrucks" to Absent("the evening garbage truck", files = listOf("garbage-truck.caf"), code = listOf("Map3DGarbageTruck")),
        "proceduralTokyo" to Absent("the 3D city round two stations", files = listOf("BaseMap/city"), code = listOf("Procedural Tokyo")),
        "polyHaven" to Absent("the 3D city round two stations", files = listOf("BaseMap/city"), code = listOf("polyhaven.com")),
        "runningSound" to Absent("the sound of the wheels", files = listOf("run-electric.caf", "run-highspeed.caf")),
        "dieselSound" to Absent("the sound of a diesel engine", files = listOf("run-diesel")),
        "weatherSound" to Absent("the sound of rain and thunder", files = listOf("rain-", "thunder")),
    )

    /** Android's credits with none of their id on iOS, and why; beside them those of [saidBy]. */
    private val onlyOnAndroid = mapOf(
        "filament" to "the 3D map's renderer (iOS: Metal)",
        "androidx" to "the app's interface (iOS: SwiftUI)",
        "swiftRuntime" to "comes with iOS",
        "libcxx" to "comes with iOS",
        "notoSans" to "the flat map's letters, drawn from the app's own fonts",
        "worldPop" to "iOS names it in each map's own credits",
    )

    /** Decision 2406: the other way round, so that neither page can fall behind the other. */
    @Test
    fun everyAndroidCredit_isOnIosPage_orSaysWhyNot() {
        val ios = swift.map { it.id }.toSet()
        val android = catalog.sections.flatMap { it.credits }.map { it.id }
        for (id in android) {
            val places = listOf(id in ios || id in saidBy.values, id in onlyOnAndroid).count { it }
            assertEquals("Android's credit $id: on iOS's page, part of another there, or this platform's own", 1, places)
        }
        assertEquals("no Android credit has this id any more", emptySet<String>(), onlyOnAndroid.keys - android.toSet())
        assertTrue(onlyOnAndroid.values.all { it.isNotBlank() })
        assertTrue(swift.any { "WorldPop" in it.block })
    }

    /** Decision 2406: "not needed" is true only while the thing is not in the app. */
    @Test
    fun whatIsLeftOut_isNotInTheApp() {
        val repository = StringsAndWiringTestSources.repositoryFile("Android").absoluteFile
        val builds = repository.listFiles()!!.map { it.resolve("build.gradle.kts") }.filter { it.isFile } +
            StringsAndWiringTestSources.repositoryFile("tools/android-probe/stage-pad-packs.py")
        assertTrue("found only ${builds.size} builds", builds.size >= 7)
        val build = builds.joinToString("\n") { it.readText() }
        val main = StringsAndWiringTestSources.mainDir()
        val packed = main.resolve("assets").walkTopDown().filter { it.isFile }.map { it.name }.toList()
        val code = main.resolve("kotlin").walkTopDown().filter { it.extension == "kt" }.map { it.readText() }.toList()
        assertTrue(code.size > 100 && "track_lines.geojson" in build)
        for ((id, absent) in notOnAndroid) {
            for (file in absent.files) {
                assertFalse("$id: the build takes $file, so the page must credit it", file in build)
                assertFalse("$id: $file is in the app, so the page must credit it", packed.any { it.startsWith(file) })
            }
            for (word in absent.code) assertFalse("$id: the app's code has $word, so the page must credit it", code.any { word in it })
        }
    }

    /** Decision 2406: what the page left out while the app already carried it. */
    @Test
    fun whatTheAppCarries_isCredited() {
        val android = catalog.sections.flatMap { it.credits }.map { it.id }.toSet()
        val build = StringsAndWiringTestSources.repositoryFile("Android/app/build.gradle.kts").readText()
        val files = mapOf(
            "track_lines.geojson" to listOf("realRailways", "tra", "thsr", "afr", "taichungMetro", "kaohsiungMetro"),
            "tra_branch_runs.json" to listOf("traOpenData"),
            "rail_structures.json" to listOf("nlsc"),
            "tra_ridership.json" to listOf("ridership"),
            // The street's cars, packed from iOS's meshes.
            "TaiwanCars" to listOf("kenney"),
        )
        for ((file, ids) in files) if ("\"$file\"" in build) assertTrue("$file: ${ids - android}", android.containsAll(ids))
        // The freeways' tallest bridges, Taipei's temples and the trains' lit signs.
        assertTrue(android.containsAll(listOf("freewayBridges", "taipeiTempleModels", "platformNameBoards")))
        // Taiwan's 3D buildings are this project's own models: no credit may name a city's official ones for them.
        for (credit in catalog.section(CreditSectionId.TAIWAN).credits) {
            for (text in credit.title.all + credit.detail.all + credit.notice.all) assertFalse("${credit.id}: $text", "PLATEAU" in text)
        }
    }

    private data class SwiftCredit(val file: String, val id: String, val block: String) {
        /** The string literals with no `\(…)` in them, as the page shows them; not the addresses. */
        // `++`: one step for a run of letters, or the long notices overflow the stack.
        val words: List<String> = Regex("\"((?:[^\"\\\\\\n]++|\\\\.)*)\"").findAll(block).map { it.groupValues[1] }
            .filter { "\\(" !in it && it.isNotBlank() }
            .map { it.replace("\\\"", "\"").replace("\\\\", "\\").trim() }
            .filter { !it.startsWith("https://") }
            .toList()
        val addresses: List<String> = Regex("url: \"(https://[^\"]+)\"").findAll(block).map { it.groupValues[1] }.toList()
    }

    private val swift: List<SwiftCredit> = FILES.flatMap { file ->
        val text = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$file").readText()
            .lines().filterNot { it.trim().startsWith("//") }.joinToString("\n")
        // A block ends where the next credit, a `footer:` or a section's helper begins.
        text.split("DataSourceCredit(").drop(1).map { rest ->
            val block = rest.split("footer:", "static func ", "DataSourceSection(").first()
            val id = Regex("id: \"([^\"]+)\"").find(block)!!.groupValues[1]
            SwiftCredit(file, id, block)
        }
    }

    @Test
    fun everyIosCredit_isOnAndroidsPage_orSaysWhyNot() {
        val folder = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/DataSourceCredits.swift").parentFile!!
        val files = folder.listFiles()!!.map { it.name }.filter { it.startsWith("DataSourceCredits") }.sorted()
        assertEquals("a file of credits this test does not read", FILES.sorted(), files - "DataSourceCredits+BundledLicences.swift")

        val android = catalog.sections.flatMap { it.credits }.map { it.id }.toSet()
        val ids = swift.map { it.id } - "independent"
        assertTrue("found only ${ids.size} iOS credits", ids.size >= 90)
        assertEquals("an id twice", ids.size, ids.toSet().size)
        for (id in ids) {
            val places = listOf(id in android, id in saidBy, id in notOnAndroid).count { it }
            assertEquals("iOS's credit $id: on Android's page, part of another there, or not needed", 1, places)
        }
        for ((id, other) in saidBy) assertTrue("$id is said by $other, which is not there", id in ids && other in android)
        assertEquals("no iOS credit has this id any more", emptySet<String>(), notOnAndroid.keys - ids.toSet())
        assertTrue(notOnAndroid.values.all { it.what.isNotBlank() })
        for (language in listOf("values", "values-zh-rTW", "values-ja")) {
            val strings = StringsAndWiringTestSources.mainDir().resolve("res/$language/strings.xml").readText()
            assertTrue(strings.contains("name=\"sources_disclaimer_body\""))
        }
    }

    @Test
    fun theMapsOutsideTaiwan_sayIosWords_entryByEntry() {
        val maps = mapOf(
            CreditSectionId.HONG_KONG to listOf("DataSourceCredits+HongKong.swift"),
            CreditSectionId.KYUSHU to listOf("DataSourceCredits+Fukuoka.swift"),
            CreditSectionId.KANSAI to listOf("DataSourceCredits+Kansai.swift", "DataSourceCredits+KansaiStations.swift"),
            CreditSectionId.ROVANIEMI to listOf("DataSourceCredits+Rovaniemi.swift"),
        )
        for ((section, files) in maps) {
            val credits = catalog.section(section).credits
            val source = files.flatMap { file -> swift.filter { it.file == file } }
            assertEquals(section.name, source.map { it.id }, credits.map { it.id })
            for ((theirs, ours) in source.zip(credits)) assertSameWords(theirs, ours)
        }
    }

    @Test
    fun theOtherSharedCredits_keepIosNotices() {
        // Android's own wording, each with its reason: what the app uses of it is less, or it is several credits in one.
        val ownNotice = setOf("music", "meshy", "tdx")
        val android = catalog.sections.flatMap { it.credits }.associateBy { it.id }
        val taiwan = swift.filter { it.id in android && it.file !in OUTSIDE_TAIWAN && it.id !in ownNotice }
        assertEquals(
            setOf(
                "taipeiMetro", "newTaipeiMetro", "taoyuanMetro", "operators", "openStreetMap", "taiwanCensus",
                "landPrice", "airports", "taiwanWeather", "moiTerrain", "esaWorldCover", "motorSound",
                "realRailways", "tra", "thsr", "afr", "taichungMetro", "kaohsiungMetro", "traOpenData", "nlsc", "ridership",
                "taipeiTempleModels", "freewayBridges", "kenney", "platformNameBoards",
            ),
            taiwan.map { it.id }.toSet(),
        )
        for (credit in taiwan) {
            val ours = android.getValue(credit.id)
            val said = normal(listOf(ours.notice.en, ours.notice.zh).joinToString("\n"))
            val notice = SwiftCredit(credit.file, credit.id, credit.block.substringAfter("notice:").substringBefore("links:"))
            for (words in notice.words) assertTrue("${credit.id} lacks: $words", said.contains(normal(words)))
            for (address in credit.addresses) assertTrue("${credit.id} lacks $address", ours.links.any { it.url == address })
        }
        val tdx = android.getValue("tdx").notice
        for (words in swift.single { it.id == "tdx" }.let { SwiftCredit("", "tdx", it.block.substringAfter("notice:").substringBefore("links:")) }.words) {
            assertTrue("tdx lacks: $words", normal(tdx.en + tdx.zh).contains(normal(words).trimEnd('.')))
        }
    }

    private fun assertSameWords(theirs: SwiftCredit, ours: DataSourceCreditEntry) {
        val texts = listOf(ours.title, ours.detail, ours.notice) + ours.links.map { it.title }
        // Digitraffic's line stays word for word in Chinese too, beside iOS's Chinese for it.
        val said = texts.joinToString("\n") { "${it.en}\n${it.zh}\n${it.ja}" }
            .replace("${DataSourceCreditsCatalog.DIGITRAFFIC_SOURCE_LINE}（來源 Fintraffic／digitraffic.fi，授權 CC 4.0 BY）", "來源 Fintraffic／digitraffic.fi，授權 CC 4.0 BY")
        assertTrue("${theirs.id} has too few words to compare", theirs.words.size >= 6)
        for (words in theirs.words - theirs.id) assertTrue("${theirs.id} lacks: $words", said.contains(words))
        val links = theirs.block.substringAfter("links: [", "")
        assertEquals("${theirs.id} has other links", linkCount(links), ours.links.size)
        for (address in theirs.addresses) assertTrue("${theirs.id} lacks $address", ours.links.any { it.url == address })
    }

    /** The links of a `links: […]`, from after its bracket: what stands between its commas, those inside a link's own brackets and quotes aside. */
    private fun linkCount(links: String): Int {
        var depth = 0
        var quoted = false
        var pieces = 0
        var filled = false
        for (character in links) {
            when {
                character == '"' -> quoted = !quoted
                quoted -> Unit
                character == ']' && depth == 0 -> break
                character == '(' -> depth += 1
                character == ')' -> depth -= 1
                character == ',' && depth == 0 -> { if (filled) pieces += 1; filled = false }
            }
            if (!character.isWhitespace() && character != ',') filled = true
        }
        return if (filled) pieces + 1 else pieces
    }

    /** Straight and curly apostrophes are one. */
    private fun normal(text: String): String = text.replace('’', '\'')

    private companion object {
        val OUTSIDE_TAIWAN = listOf(
            "DataSourceCredits+HongKong.swift",
            "DataSourceCredits+Fukuoka.swift",
            "DataSourceCredits+Kansai.swift",
            "DataSourceCredits+KansaiStations.swift",
            "DataSourceCredits+Rovaniemi.swift",
        )
        val FILES = OUTSIDE_TAIWAN + listOf(
            "DataSourceCredits.swift",
            "DataSourceCredits+TaiwanRailways.swift",
            "DataSourceCredits+People.swift",
            "DataSourceCredits+Map.swift",
            "DataSourceCredits+Map3D.swift",
            "DataSourceCredits+CityViewAndSounds.swift",
        )
    }
}

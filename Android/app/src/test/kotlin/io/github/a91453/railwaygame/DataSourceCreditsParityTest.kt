package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.data.CreditSectionId
import io.github.a91453.railwaygame.data.DataSourceCreditEntry
import io.github.a91453.railwaygame.data.DataSourceCreditsCatalog
import org.junit.Assert.assertEquals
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

    /** iOS credits of something this app does not carry, and what that is. */
    private val notOnAndroid = mapOf(
        "realRailways" to "the layer of real lines and Real Trains",
        "tra" to "TRA's lines for sale",
        "thsr" to "the High Speed Rail's line and demo",
        "afr" to "the Alishan Forest Railway's lines",
        "taichungMetro" to "Taichung Metro's line",
        "kaohsiungMetro" to "Kaohsiung Metro's lines",
        "traOpenData" to "TRA's timetables and level crossings",
        "nlsc" to "the bridges and tunnels of traced track",
        "ridership" to "the riders of the real stations beside yours",
        "travelSurvey" to "riders who take a scooter or a car (a new Android game leaves it off)",
        "sightVisitors" to "the sights panel",
        "appleMaps" to "Apple's base map",
        "openFreeMap" to "OpenFreeMap's base map",
        "taiwanStreetLevels" to "Taiwan's street levels on the 3D map",
        "wikidata" to "the city list",
        "worldUrbanizationProspects" to "the city list",
        "temples" to "the temples outside the 3D packs",
        "taipeiTempleModels" to "the models of Taipei's temples",
        "buildingStoreys" to "Taiwan's real buildings on the 3D map",
        "noBuildLand" to "the 3D map's airports and open land",
        "freewayBridges" to "the 3D map's freeway bridges",
        "kenney" to "Kenney's trees, tanks and cars",
        "taipeiGarbageTrucks" to "the garbage trucks",
        "platformNameBoards" to "the platforms' name boards",
        "proceduralTokyo" to "the 3D city preview",
        "polyHaven" to "the 3D city preview",
        "runningSound" to "the wheels' sound made after the recordings",
        "dieselSound" to "the diesel railcar's sound",
        "weatherSound" to "the rain's and thunder's sound",
    )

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
        assertTrue(notOnAndroid.values.all { it.isNotBlank() })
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

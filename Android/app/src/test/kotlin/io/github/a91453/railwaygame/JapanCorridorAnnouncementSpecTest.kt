package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.JapanCorridorAnnouncementKind.APPROACHING_INTERCHANGE
import io.github.a91453.railwaygame.JapanCorridorAnnouncementKind.APPROACHING_STATION
import io.github.a91453.railwaygame.JapanCorridorAnnouncementKind.SHINKANSEN_THROUGH_BORDER
import io.github.a91453.railwaygame.JapanCorridorAnnouncementKind.TERMINATING_STATION
import io.github.a91453.railwaygame.JapanCorridorDoorSide.LEFT
import io.github.a91453.railwaygame.JapanCorridorDoorSide.RIGHT
import io.github.a91453.railwaygame.JapanCorridorEntrySource.NAGOYA_WAVE1
import io.github.a91453.railwaygame.JapanCorridorEntrySource.OUTSIDE_WAVE
import io.github.a91453.railwaygame.JapanCorridorEntrySource.SHINKANSEN
import io.github.a91453.railwaygame.JapanCorridorEntrySource.TOKYO_WAVE12
import io.github.a91453.railwaygame.JapanCorridorLanguage.EN
import io.github.a91453.railwaygame.JapanCorridorLanguage.JA
import io.github.a91453.railwaygame.JapanCorridorLanguage.ZH_HANT
import io.github.a91453.railwaygame.JapanCorridorRegionID.FUKUOKA
import io.github.a91453.railwaygame.JapanCorridorRegionID.JP_KANSAI
import io.github.a91453.railwaygame.JapanCorridorRegionID.JP_NAGOYA
import io.github.a91453.railwaygame.JapanCorridorRegionID.JP_TOKYO
import io.github.a91453.railwaygame.JapanCorridorTTSRisk.HIGH
import io.github.a91453.railwaygame.JapanCorridorTTSRisk.LOW
import io.github.a91453.railwaygame.JapanCorridorTTSRisk.MEDIUM
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier

/**
 * Decision 2094: Android 1:1 port of iOS decision 1487 (`JapanCorridorAnnouncementSpec`).
 *
 * Part 1 mirrors every test of `Tests/GamePresentationStandaloneTests/JapanCorridorAnnouncementTests.swift`
 * by name and assertion, reading `tools/japan-corridor/tts_announcement_spec.json`,
 * `NagoyaWave1WiringSpec.swift`, `TokyoWave12WiringSpec.swift`,
 * `CabAnnouncerPronunciation.swift` and the Kansai/Fukuoka map packs directly;
 * Part 2 reads `Sources/GamePresentation/JapanCorridorAnnouncementSpec.swift`
 * directly to verify zero drift of every enum, struct, constant, table row and rule.
 */
class JapanCorridorAnnouncementSpecTest {
    private val spec = JapanCorridorAnnouncementSpec.STANDARD

    private fun repository(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()
    private fun all(pattern: String, text: String): List<List<String>> =
        Regex(pattern).findAll(text).map { it.groupValues.drop(1) }.toList()

    private fun indexOf(target: JapanCorridorAnnouncementSpec, key: String): Int {
        val idx = target.entries.indexOfFirst { it.stationKey == key }
        assertTrue("missing $key", idx >= 0)
        return idx
    }

    private fun updateEntry(
        base: JapanCorridorAnnouncementSpec,
        key: String,
        transform: (JapanCorridorPronunciation) -> JapanCorridorPronunciation,
    ): JapanCorridorAnnouncementSpec {
        val idx = indexOf(base, key)
        val updated = base.entries.toMutableList()
        updated[idx] = transform(updated[idx])
        return base.copy(entries = updated)
    }

    // region Part 1: iOS's own tests (`JapanCorridorAnnouncementTests.swift`)

    @Test
    fun jsonMatchesSwiftRowByRow() {
        val decoded = parseAnnouncementJson(repository("tools/japan-corridor/tts_announcement_spec.json"))
        assertEquals(spec.entries.size, decoded.entries.size)
        for ((fromJson, fromKotlin) in decoded.entries.zip(spec.entries)) {
            assertEquals(fromKotlin.stationKey, fromKotlin, fromJson)
        }
        assertEquals(spec.shinkansenOrder, decoded.shinkansenOrder)
        assertEquals(spec.languages, decoded.languages)
        assertEquals(spec.templates, decoded.templates)
        assertEquals(spec.corridors, decoded.corridors)
        assertEquals(spec.areas, decoded.areas)
        assertEquals(spec.tunnels, decoded.tunnels)
        assertEquals(spec.borders, decoded.borders)
        assertEquals(spec.scriptMarkers, decoded.scriptMarkers)
        assertEquals(spec, decoded)
    }

    @Test
    fun counts() {
        val entries = spec.entries
        assertEquals(JapanCorridorAnnouncementSpec.EXPECTED_ENTRIES, entries.size)
        assertEquals(35, entries.count { it.source == SHINKANSEN })
        assertEquals(22, entries.count { it.source == NAGOYA_WAVE1 })
        assertEquals(74, entries.count { it.source == TOKYO_WAVE12 })
        assertEquals(5, entries.count { it.source == OUTSIDE_WAVE })
        assertEquals("jp-tokyo:東京", spec.shinkansenOrder.first())
        assertEquals("fukuoka:博多", spec.shinkansenOrder.last())
        assertEquals(12, spec.templates.size)
    }

    @Test
    fun tableIsConsistent() {
        assertEquals(emptyList<JapanCorridorAnnouncementProblem>(), spec.validate())
    }

    @Test
    fun agreesWithNagoyaAndTokyoWiringSpecs() {
        val snapshot = loadLiveWaveWiringSnapshot()
        assertEquals(emptyList<JapanCorridorAnnouncementProblem>(), spec.validateAgainstWaveWiringSpecs(snapshot))
        val keys = spec.entries.map { it.stationKey }.toSet()
        val nagoya = snapshot.nagoyaKeys.filter { it.risk != LOW }
        assertEquals(22, nagoya.size)
        for (key in nagoya) {
            assertTrue(key.jaName, "jp-nagoya:${key.jaName}" in keys)
        }
        val tokyo = snapshot.tokyoKeys.filter { it.risk != LOW }
        assertEquals(74, tokyo.size)
        for (key in tokyo) {
            assertTrue(key.key, "jp-tokyo:${key.key}" in keys)
        }
    }

    @Test
    fun shinkansenStationsTheMapPacksName() {
        val shinkansen = spec.entries.filter { it.source == SHINKANSEN }.associateBy { it.zhName }
        var compared = 0
        for (pack in listOf("kansai", "fukuoka")) {
            val root = SimpleJson.parse(repository("RailwayGameApp/Resources/MapPacks/$pack/station_names.json")).asObject()
            val systems = root["systems"]!!.asObject()
            for (system in listOf("tokaidoshinkansen", "sanyoshinkansen")) {
                val stations = systems[system]?.asObject() ?: continue
                for ((zh, value) in stations) {
                    val names = value.asObject()
                    val entry = shinkansen[zh]
                    assertNotNull("$pack|$system|$zh", entry)
                    assertEquals(zh, names["ja"]?.asString(), entry!!.jaName)
                    assertEquals(zh, names["en"]?.asString(), entry.enName)
                    compared += 1
                }
            }
        }
        assertTrue(compared > 0)
    }

    @Test
    fun aioi() {
        val key = "jp-sanyo:相生"
        assertEquals("あいおい", spec.spokenText(key, JA))
        assertEquals("香生", spec.spokenText(key, ZH_HANT))
        assertEquals("Aioi", spec.spokenText(key, EN))
    }

    @Test
    fun riskDecidesTheJapaneseForm() {
        assertEquals("博多", spec.spokenText("fukuoka:博多", JA))
        assertEquals("にっぽり", spec.spokenText("jp-tokyo:日暮里", JA))
        assertEquals("おかちまち", spec.spokenText("jp-tokyo:御徒町", JA))
        assertEquals("まいばら", spec.spokenText("jp-kansai:米原", JA))
        assertEquals("ごきそ", spec.spokenText("jp-nagoya:御器所", JA))
        assertEquals("ばくろちょう", spec.spokenText("jp-tokyo:馬喰町", JA))
        assertEquals("高田", spec.spokenText("jp-nagoya:高畑", ZH_HANT))
        assertEquals("Nagoyajo", spec.spokenText("jp-nagoya:名古屋城", EN))
        assertEquals("Gamagori", spec.spokenText("jp-nagoya:蒲郡", EN))
        assertEquals("Shin-Kobe", spec.spokenText("jp-kansai:新神戸", EN))
        assertNull(spec.spokenText("jp-tokyo:神田", JA))
        assertEquals(JA, JapanCorridorLanguage.from(AdvisorLanguage.JAPANESE))
        assertEquals(ZH_HANT, JapanCorridorLanguage.from(AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals(EN, JapanCorridorLanguage.from(AdvisorLanguage.ENGLISH))
    }

    @Test
    fun everyAnnouncementIsInItsOwnScript() {
        val lines = spec.corridors.map { it.name }
        val area = spec.areas[0].name
        val tunnel = spec.tunnels[0].spokenName
        for (entry in spec.entries) {
            for (language in JapanCorridorLanguage.entries) {
                val said = entry.spoken(language)
                for (kind in JapanCorridorAnnouncementKind.entries) {
                    for (door in listOf(LEFT, RIGHT)) {
                        val reference = "${kind.rawValue}|${language.rawValue}|${entry.stationKey}|${door.rawValue}"
                        val text = spec.renderAnnouncement(
                            kind = kind,
                            stationKey = entry.stationKey,
                            language = language,
                            doorSide = door,
                            transferLines = lines,
                            nextCorridorName = area,
                            tunnelName = tunnel,
                        )
                        assertNotNull(reference, text)
                        val rendered = text!!
                        assertTrue(reference, said in rendered)
                        assertTrue(reference, spec.isPure(rendered, language))
                        when (language) {
                            JA -> {
                                assertFalse(reference, rendered.codePoints().anyMatch { JapanCorridorAnnouncementSpec.isLatinLetter(it) })
                                if (entry.jaRisk != LOW) assertFalse(reference, entry.jaName in rendered)
                            }
                            ZH_HANT -> {
                                assertFalse(reference, rendered.codePoints().anyMatch { JapanCorridorAnnouncementSpec.isKana(it) })
                            }
                            EN -> {
                                assertTrue(reference, JapanCorridorAnnouncementSpec.isASCII(rendered))
                            }
                        }
                    }
                }
            }
        }
    }

    @Test
    fun sentences() {
        val lines = spec.corridors.map { it.name }
        assertEquals(
            "まもなく、あいおいです。お出口は左側です。",
            spec.renderAnnouncement(APPROACHING_STATION, "jp-sanyo:相生", JA, doorSide = LEFT),
        )
        assertEquals(
            "列車即將抵達香生。請由右側車門下車。",
            spec.renderAnnouncement(APPROACHING_STATION, "jp-sanyo:相生", ZH_HANT, doorSide = RIGHT),
        )
        assertEquals(
            "We will soon arrive at Aioi. The doors on the left side will open.",
            spec.renderAnnouncement(APPROACHING_STATION, "jp-sanyo:相生", EN, doorSide = LEFT),
        )
        assertEquals(
            "まもなく、新大阪です。東海道新幹線、山陽新幹線は、お乗り換えです。",
            spec.renderAnnouncement(APPROACHING_INTERCHANGE, "jp-kansai:新大阪", JA, transferLines = lines.take(2)),
        )
        assertEquals(
            "We will soon arrive at Shin-Osaka. Please change here for Tokaido Shinkansen line, Sanyo Shinkansen line and Kyushu Shinkansen line.",
            spec.renderAnnouncement(APPROACHING_INTERCHANGE, "jp-kansai:新大阪", EN, transferLines = lines),
        )
        assertEquals(
            "列車即將抵達終點站博多，請記得攜帶您的隨身物品。請由右側車門下車。",
            spec.renderAnnouncement(TERMINATING_STATION, "fukuoka:博多", ZH_HANT, doorSide = RIGHT),
        )
        assertEquals(
            "この列車は、まもなくしんたんなトンネルを通過し、首都圏に入ります。次は、あたみに停まります。",
            spec.throughBorderAnnouncement("portal-tokaido-east", JP_TOKYO, "jp-tokyo:熱海", JA),
        )
        assertEquals(
            "This train will soon pass through the Shin-Tanna Tunnel and enter the Tokyo area. The next stop is Atami.",
            spec.throughBorderAnnouncement("portal-tokaido-east", JP_TOKYO, "jp-tokyo:熱海", EN),
        )
        assertEquals(
            "本列車即將進入東海地區。下一停靠站，岐阜羽島。",
            spec.throughBorderAnnouncement("portal-tokaido-central", JP_NAGOYA, "jp-nagoya:岐阜羽島", ZH_HANT),
        )
    }

    @Test
    fun everyBorderBothWays() {
        val order = spec.shinkansenOrder
        val regions = order.mapNotNull { spec.entry(it)?.regionID }
        assertEquals(order.size, regions.size)
        val regionOrder = JapanCorridorAnnouncementSpec.regions
        for (border in spec.borders) {
            for ((entering, leaving) in listOf(border.fromRegion to border.toRegion, border.toRegion to border.fromRegion)) {
                val a = regionOrder.indexOf(entering)
                val b = regionOrder.indexOf(leaving)
                assertTrue(a >= 0 && b >= 0)
                val walk = if (a > b) order.indices.toList() else order.indices.reversed()
                val first = walk.firstOrNull { regions[it] == entering }?.let { order[it] }
                assertNotNull(border.portalID, first)
                for (language in JapanCorridorLanguage.entries) {
                    assertNotNull(
                        "${border.portalID}|${entering.rawValue}|${language.rawValue}",
                        spec.throughBorderAnnouncement(border.portalID, entering, first!!, language),
                    )
                }
            }
        }
        assertNull(spec.throughBorderAnnouncement("portal-tokaido-east", JP_TOKYO, "jp-nagoya:三島", EN))
        assertNull(spec.throughBorderAnnouncement("portal-hokuriku-south", JP_KANSAI, "jp-kansai:京都", EN))
    }

    @Test
    fun guards() {
        val japaneseOnly = JapanCorridorLocalizedName(ja = "京浜東北線", zhHant = "京浜東北線", en = "Keihin-Tohoku Line")
        assertNull(spec.renderAnnouncement(APPROACHING_INTERCHANGE, "jp-tokyo:新橋", ZH_HANT, transferLines = listOf(japaneseOnly)))
        val chineseInJapanese = JapanCorridorLocalizedName(ja = "東海道新幹線鐵路", zhHant = "東海道新幹線", en = "Tokaido Shinkansen line")
        assertNull(spec.renderAnnouncement(APPROACHING_INTERCHANGE, "jp-tokyo:新橋", JA, transferLines = listOf(chineseInJapanese)))
        val kanjiInEnglish = JapanCorridorLocalizedName(ja = "東海道新幹線", zhHant = "東海道新幹線", en = "東海道 line")
        assertNull(spec.renderAnnouncement(APPROACHING_INTERCHANGE, "jp-tokyo:新橋", EN, transferLines = listOf(kanjiInEnglish)))
        assertNull(spec.renderAnnouncement(APPROACHING_INTERCHANGE, "jp-tokyo:新橋", EN))
        assertNull(spec.renderAnnouncement(SHINKANSEN_THROUGH_BORDER, "jp-tokyo:熱海", EN))
        assertNull(spec.renderAnnouncement(APPROACHING_STATION, "jp-tokyo:神田", JA))
        assertTrue(spec.isPure("まもなく、あいおいです。", JA))
        assertFalse(spec.isPure("まもなく、新神戶です。", JA))
        assertFalse(spec.isPure("列車即將抵達あいおい。", ZH_HANT))
        assertFalse(spec.isPure("We will soon arrive at Ōbu.", EN))
        assertFalse(spec.isPure("We will soon arrive at {station}.", EN))
    }

    @Test
    fun deterministicAndCodable() {
        val lines = spec.corridors.map { it.name }
        for (entry in spec.entries) {
            for (language in JapanCorridorLanguage.entries) {
                val once = spec.renderAnnouncement(APPROACHING_INTERCHANGE, entry.stationKey, language, doorSide = LEFT, transferLines = lines)
                val again = spec.renderAnnouncement(APPROACHING_INTERCHANGE, entry.stationKey, language, doorSide = LEFT, transferLines = lines)
                assertNotNull(entry.stationKey, once)
                assertEquals(entry.stationKey, once, again)
            }
        }
        val decoded = parseAnnouncementJson(repository("tools/japan-corridor/tts_announcement_spec.json"))
        assertEquals(spec, decoded)
        assertEquals(spec.entry("jp-sanyo:相生"), decoded.entry("jp-sanyo:相生"))
    }

    @Test
    fun brokenTablesAreCaught() {
        val snapshot = loadLiveWaveWiringSnapshot()

        val row1 = updateEntry(spec, "jp-sanyo:相生") { it.copy(jaHiragana = "あい生") }
        assertTrue(JapanCorridorAnnouncementProblem.NotReading("jp-sanyo:相生") in row1.validate())

        val row2 = updateEntry(spec, "jp-tokyo:鶯谷") { it.copy(enDisplay = "うぐいすだに") }
        assertTrue(JapanCorridorAnnouncementProblem.EnDisplayNotASCII("jp-tokyo:鶯谷") in row2.validate())
        assertNull(row2.renderAnnouncement(APPROACHING_STATION, "jp-tokyo:鶯谷", EN))

        val row3 = updateEntry(spec, "jp-nagoya:金城ふ頭") { it.copy(zhName = "金城ふ頭") }
        assertTrue(JapanCorridorAnnouncementProblem.ZhHasKana("jp-nagoya:金城ふ頭") in row3.validate())

        val dupTarget = spec.entries[indexOf(spec, "jp-tokyo:日暮里")]
        val row4 = spec.copy(entries = spec.entries + dupTarget)
        assertTrue(JapanCorridorAnnouncementProblem.DuplicateKey("jp-tokyo:日暮里") in row4.validate())

        val row5 = spec.copy(entries = spec.entries.filterNot { it.stationKey == "jp-nagoya:八事" })
        assertTrue(JapanCorridorAnnouncementProblem.MissingWaveEntry("jp-nagoya:八事") in row5.validateAgainstWaveWiringSpecs(snapshot))
        assertTrue(JapanCorridorAnnouncementProblem.CountMismatch("entries 135") in row5.validate())

        val row6 = updateEntry(spec, "jp-tokyo:三田") { it.copy(jaHiragana = "さんだ") }
        assertTrue(JapanCorridorAnnouncementProblem.WaveMismatch("jp-tokyo:三田", "jaHiragana") in row6.validateAgainstWaveWiringSpecs(snapshot))

        val row7 = updateEntry(spec, "jp-tokyo:駒込") { it.copy(jaRisk = HIGH) }
        assertTrue(JapanCorridorAnnouncementProblem.WaveMismatch("jp-tokyo:駒込", "jaRisk") in row7.validateAgainstWaveWiringSpecs(snapshot))

        val row8 = updateEntry(spec, "jp-nagoya:高畑") { it.copy(zhOverride = null) }
        assertTrue(JapanCorridorAnnouncementProblem.Script("zh|jp-nagoya:高畑") in row8.validate())
        assertNull(row8.renderAnnouncement(APPROACHING_STATION, "jp-nagoya:高畑", ZH_HANT))

        val row9 = updateEntry(spec, "fukuoka:小倉") { it.copy(jaHiragana = "おぐら") }
        assertTrue(JapanCorridorAnnouncementProblem.AnnouncerConflict("ja|fukuoka:小倉") in row9.validateAgainstWaveWiringSpecs(snapshot))

        val row10 = updateEntry(spec, "jp-nagoya:浜松") { it.copy(zhName = "浜松") }
        assertTrue(JapanCorridorAnnouncementProblem.PlateauMismatch("jp-nagoya:浜松") in row10.validateAgainstWaveWiringSpecs(snapshot))

        val badBorders = spec.borders.toMutableList()
        badBorders[0] = badBorders[0].copy(toRegion = JP_KANSAI)
        assertTrue(JapanCorridorAnnouncementProblem.Border("portal-kanmon") in spec.copy(borders = badBorders).validate())

        val termIdx = spec.templates.indexOfFirst { it.kind == TERMINATING_STATION && it.language == JA }
        assertTrue(termIdx >= 0)
        val badTemplates = spec.templates.toMutableList()
        badTemplates[termIdx] = badTemplates[termIdx].copy(body = "まもなく、終點、{station}です。")
        val brokenTerm = spec.copy(templates = badTemplates)
        assertTrue(JapanCorridorAnnouncementProblem.Script("ja|まもなく、終點、{station}です。") in brokenTerm.validate())
        assertNull(brokenTerm.renderAnnouncement(TERMINATING_STATION, "fukuoka:博多", JA))
    }

    // endregion

    // region Part 2: Held directly to Swift source files (zero drift)

    private val announcementSwift = repository("Sources/GamePresentation/JapanCorridorAnnouncementSpec.swift")
    private val iosTestsSwift = repository("Tests/GamePresentationStandaloneTests/JapanCorridorAnnouncementTests.swift")

    private fun stripSwift(text: String): String =
        text.lines().joinToString("") { it.substringBefore("//").filterNot(Char::isWhitespace) }

    private fun fnv64(text: String): String {
        var digest = 0xCBF2_9CE4_8422_2325uL
        for (byte in text.encodeToByteArray()) {
            digest = (digest xor byte.toUByte().toULong()) * 0x0000_0100_0000_01B3uL
        }
        return digest.toString(16)
    }

    private fun upper(name: String): String =
        name.replace(Regex("([a-z0-9])([A-Z])"), "$1_$2").replace('-', '_').uppercase()

    private fun swiftCaseName(rawValue: String): String =
        rawValue.replace(Regex("-([a-z])")) { it.groupValues[1].uppercase() }

    @Test
    fun everyIosAnnouncementTestIsHereByItsName() {
        val ios = all("""func test(\w+)\(""", iosTestsSwift).map { (name) -> name.lowercase() }
        val here = javaClass.methods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name.lowercase() }.toSet()
        assertEquals(13, ios.size)
        assertEquals(emptyList<String>(), ios.filter { it !in here })
    }

    @Test
    fun allAnnouncementEnumsStructsAndProblemsMatchSwift() {
        fun parseStringEnum(name: String): List<Pair<String, String>> {
            val block = Regex("""(?ms)^enum $name: String,.*?^}""").find(announcementSwift)!!.value
            return all("""(?m)^ {4}case (\w+)(?: = "([^"]+)")?$""", block)
                .map { (caseName, raw) -> upper(caseName) to (raw.ifEmpty { caseName }) }
        }
        assertEquals(parseStringEnum("JapanCorridorTTSRisk"), JapanCorridorTTSRisk.entries.map { it.name to it.rawValue })
        assertEquals(parseStringEnum("JapanCorridorLanguage"), JapanCorridorLanguage.entries.map { it.name to it.rawValue })
        assertEquals(parseStringEnum("JapanCorridorDoorSide"), JapanCorridorDoorSide.entries.map { it.name to it.rawValue })
        assertEquals(parseStringEnum("JapanCorridorAnnouncementKind"), JapanCorridorAnnouncementKind.entries.map { it.name to it.rawValue })
        assertEquals(parseStringEnum("JapanCorridorEntrySource"), JapanCorridorEntrySource.entries.map { it.name to it.rawValue })

        // Problem cases (20)
        val problemBlock = Regex("""(?ms)^enum JapanCorridorAnnouncementProblem:.*?^}""").find(announcementSwift)!!.value
        val iosProblems = all("""(?m)^ {4}case (\w+)\(""", problemBlock).map { (name) -> name.replaceFirstChar { it.uppercase() } }
        val kotlinProblems = JapanCorridorAnnouncementProblem::class.java.declaredClasses
            .filter { JapanCorridorAnnouncementProblem::class.java.isAssignableFrom(it) }
            .map { it.simpleName }
            .toSet()
        assertEquals(20, iosProblems.size)
        assertEquals(iosProblems.toSet(), kotlinProblems)

        // All 10 data structs match field names in order
        val structs = all("""(?ms)^struct (\w+):[^{]*\{(.*?)^}""", announcementSwift)
        assertEquals(10, structs.size)
        for ((name, body) in structs) {
            val swiftFields = all("""(?m)^ {4}var (\w+): [^{\n]+$""", body).map { it[0] }
            val kotlinFields = Class.forName("${javaClass.packageName}.$name").declaredFields
                .filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }
                .map { it.name }
            assertEquals(name, swiftFields, kotlinFields)
        }
    }

    @Test
    fun allAnnouncementConstantsAndTablesMatchSwiftSourceRowByRow() {
        val parsedSwift = parseAnnouncementSwift(announcementSwift)
        assertEquals(spec.entries.size, parsedSwift.entries.size)
        for ((fromSwift, fromKotlin) in parsedSwift.entries.zip(spec.entries)) {
            assertEquals(fromKotlin.stationKey, fromSwift, fromKotlin)
        }
        assertEquals(parsedSwift, spec)

        // Check static constants directly from Swift
        assertEquals(
            Regex("""static let expectedEntries = (\d+)""").find(announcementSwift)!!.groupValues[1].toInt(),
            JapanCorridorAnnouncementSpec.EXPECTED_ENTRIES,
        )
        assertEquals(
            Regex("""static let expectedZhOverrides = (\d+)""").find(announcementSwift)!!.groupValues[1].toInt(),
            JapanCorridorAnnouncementSpec.EXPECTED_ZH_OVERRIDES,
        )
        val regionsRaw = Regex("""static let regions: \[RegionID] = \[([^\]]+)]""").find(announcementSwift)!!.groupValues[1]
        assertEquals(
            all("""\.(\w+)""", regionsRaw).map { it[0] },
            JapanCorridorAnnouncementSpec.regions.map { swiftCaseName(it.rawValue) },
        )
        val placeholdersRaw = Regex("""static let placeholders = \[([^\]]+)]""").find(announcementSwift)!!.groupValues[1]
        assertEquals(all(""""([^"]+)"""", placeholdersRaw).map { it[0] }, JapanCorridorAnnouncementSpec.placeholders)

        val bySourceRaw = Regex("""static let expectedBySource: \[JapanCorridorEntrySource: Int] = \[([^\]]+)]""")
            .find(announcementSwift)!!.groupValues[1]
        val iosBySource = all("""\.(\w+): (\d+)""", bySourceRaw).associate { (k, v) -> upper(k) to v.toInt() }
        assertEquals(iosBySource, JapanCorridorAnnouncementSpec.expectedBySource.mapKeys { it.key.name })

        val byRiskRaw = Regex("""static let expectedByRisk: \[JapanCorridorTTSRisk: Int] = \[([^\]]+)]""")
            .find(announcementSwift)!!.groupValues[1]
        val iosByRisk = all("""\.(\w+): (\d+)""", byRiskRaw).associate { (k, v) -> upper(k) to v.toInt() }
        assertEquals(iosByRisk, JapanCorridorAnnouncementSpec.expectedByRisk.mapKeys { it.key.name })
    }

    @Test
    fun swiftAnnouncementSourceIsTheOnePorted() {
        val logic = announcementSwift.substringBefore("// MARK: - The table")
        assertEquals("JapanCorridorAnnouncementSpec.swift logic", IOS_ANNOUNCEMENT_LOGIC_DIGEST, fnv64(stripSwift(logic)))
        assertEquals("JapanCorridorAnnouncementSpec.swift full", IOS_ANNOUNCEMENT_FULL_DIGEST, fnv64(stripSwift(announcementSwift)))
    }

    @Test
    fun announcementKotlinFileIsPureAndFloatFree() {
        val code = StringsAndWiringTestSources.source("JapanCorridorAnnouncementSpec.kt")
            .replace(Regex("""(?s)/\*.*?\*/"""), "")
            .replace(Regex("//.*"), "")
        assertFalse(Regex("""\b(Double|Float)\b""").containsMatchIn(code))
        assertFalse(Regex("""\b(android|androidx)\.""").containsMatchIn(code))
    }

    @Test
    fun asciiFoldedHandlesPrecomposedAndDecomposedMacrons() {
        assertEquals("Obu", JapanCorridorAnnouncementSpec.asciiFolded("Ōbu"))
        assertEquals("Obu", JapanCorridorAnnouncementSpec.asciiFolded("O\u0304bu"))
        assertEquals("Kinjo-futo", JapanCorridorAnnouncementSpec.asciiFolded("Kinjō-futō"))
        assertEquals("Shurakuen", JapanCorridorAnnouncementSpec.asciiFolded("Shūrakuen"))
        assertEquals("AIUEOaiueo", JapanCorridorAnnouncementSpec.asciiFolded("ĀĪŪĒŌāīūēō"))
    }

    @Test
    fun remainingValidationProblemsAreCaught() {
        val snapshot = loadLiveWaveWiringSnapshot()

        val keyMismatch = updateEntry(spec, "jp-sanyo:相生") { it.copy(stationKey = "wrong:相生") }
        assertTrue(JapanCorridorAnnouncementProblem.KeyMismatch("wrong:相生") in keyMismatch.validate())

        val emptyField = updateEntry(spec, "jp-sanyo:相生") { it.copy(riskReason = "   ") }
        assertTrue(JapanCorridorAnnouncementProblem.EmptyField("jp-sanyo:相生") in emptyField.validate())

        val nonLatinEn = updateEntry(spec, "jp-sanyo:相生") { it.copy(enName = "相生") }
        assertTrue(JapanCorridorAnnouncementProblem.EnNotLatin("jp-sanyo:相生") in nonLatinEn.validate())

        val unchangedOverride = updateEntry(spec, "jp-sanyo:相生") { it.copy(zhOverride = "相生") }
        assertTrue(JapanCorridorAnnouncementProblem.OverrideUnchanged("jp-sanyo:相生") in unchangedOverride.validate())

        val nameClash = updateEntry(spec, "jp-tokyo:鶯谷") { it.copy(zhName = "御徒町") }
        assertTrue(JapanCorridorAnnouncementProblem.NameClash("jp-tokyo:鶯谷") in nameClash.validate())

        val badOrder = spec.copy(shinkansenOrder = spec.shinkansenOrder.reversed())
        assertTrue(JapanCorridorAnnouncementProblem.Order("regions") in badOrder.validate())

        val badTemplate = spec.copy(
            templates = spec.templates.map {
                if (it.kind == APPROACHING_STATION && it.language == EN) it.copy(body = "No placeholder.") else it
            },
        )
        assertTrue(JapanCorridorAnnouncementProblem.Template("approachingStation|en") in badTemplate.validate())

        val extraWave = spec.copy(
            entries = spec.entries + JapanCorridorPronunciation.of(
                JP_NAGOYA, NAGOYA_WAVE1, zh = "測試站", ja = "テスト駅", en = "Test", kana = "てすとえき",
                HIGH, rows = listOf("XX99"), reason = "synthetic",
            ),
        )
        assertTrue(JapanCorridorAnnouncementProblem.ExtraWaveEntry("jp-nagoya:テスト駅") in extraWave.validateAgainstWaveWiringSpecs(snapshot))

        val outsideCollides = updateEntry(spec, "jp-tokyo:馬喰町") { it.copy(jaName = "日暮里", stationKey = "jp-tokyo:日暮里") }
        assertTrue(JapanCorridorAnnouncementProblem.OutsideWaveCollides("jp-tokyo:日暮里") in outsideCollides.validateAgainstWaveWiringSpecs(snapshot))
    }

    // endregion

    // region Parsers for live Swift sources and JSON fixtures (JVM test only)

    private fun regionFromSwiftCase(caseName: String): JapanCorridorRegionID =
        JapanCorridorRegionID.entries.first { swiftCaseName(it.rawValue) == caseName }

    private fun loadLiveWaveWiringSnapshot(): JapanCorridorWaveWiringSnapshot {
        val nagoyaText = repository("Sources/GamePresentation/NagoyaWave1WiringSpec.swift")
        val tokyoText = repository("Sources/GamePresentation/TokyoWave12WiringSpec.swift")
        val announcerText = repository("Sources/GamePresentation/CabAnnouncerPronunciation.swift")

        // Parse Nagoya Wave 1 stations and aggregate into voice keys as NagoyaWave1Voice.collect does.
        val q = """"((?:[^"\\]|\\.)*)""""
        val nagoyaBody = nagoyaText.substringBefore("static let lines = [")
        val nagoyaRowPattern = Regex("""\.init\($q, $q, $q, $q, $q, \.(low|medium|high), hub: (?:nil|$q)(.*)$""")
        val rankOrder = mapOf(HIGH to 0, MEDIUM to 1, LOW to 2)
        data class NagoyaAgg(
            val zh: String,
            val ja: String,
            val en: String,
            val kana: String,
            val risks: MutableList<JapanCorridorTTSRisk>,
            val codes: MutableList<String>,
            var enAlt: String?,
        )
        val nagoyaGroups = LinkedHashMap<String, NagoyaAgg>()
        for (line in nagoyaBody.lines()) {
            val m = nagoyaRowPattern.find(line) ?: continue
            val code = m.groupValues[1]
            val zh = m.groupValues[2]
            val ja = m.groupValues[3]
            val en = m.groupValues[4]
            val kana = m.groupValues[5]
            val risk = JapanCorridorTTSRisk.fromRawValue(m.groupValues[6])!!
            val tail = m.groupValues[8]
            val enAlt = Regex("""enAlt: $q""").find(tail)?.groupValues?.get(1)
            val agg = nagoyaGroups.getOrPut(ja) { NagoyaAgg(zh, ja, en, kana, mutableListOf(), mutableListOf(), enAlt) }
            agg.risks.add(risk)
            agg.codes.add(code)
            if (agg.enAlt == null && enAlt != null) agg.enAlt = enAlt
        }
        val nagoyaKeys = nagoyaGroups.values.map { agg ->
            JapanCorridorNagoyaWave1VoiceKey(
                zhKey = agg.zh,
                jaName = agg.ja,
                enName = agg.en,
                hiraganaReading = agg.kana,
                risk = agg.risks.minBy { rankOrder.getValue(it) },
                codes = agg.codes.toList(),
                enAlt = agg.enAlt,
            )
        }

        // Parse NagoyaWave1PlateauStation.wave1.
        val plateauBlock = nagoyaText.substringAfter("static let wave1: [NagoyaWave1PlateauStation] = [")
            .substringBefore("\n    ]\n")
        val plateauPattern = Regex("""id: $q, nameJA: $q, nameZH: $q, nameEN: $q, region: \.(\w+),""")
        val plateauStations = plateauPattern.findAll(plateauBlock).map { m ->
            JapanCorridorPlateauStation(
                region = regionFromSwiftCase(m.groupValues[5]),
                nameJA = m.groupValues[2],
                nameZH = m.groupValues[3],
                nameEN = m.groupValues[4],
            )
        }.toList()

        // Parse Tokyo Wave 1+2 stations and aggregate into voice keys as TokyoWave12VoiceKey.collect does.
        val tokyoBody = tokyoText.substringBefore("static let lines = [")
        val tokyoLinePattern = Regex("""id: "([^"]+)", wave:""")
        val tokyoRowPattern = Regex("""\.init\($q, $q, $q, \.(low|medium|high), $q(.*)$""")
        data class TokyoAgg(
            val key: String,
            val reading: String,
            val risk: JapanCorridorTTSRisk,
            val rows: MutableList<String>,
            val zhKeys: MutableList<String>,
            val enNames: MutableList<String>,
        )
        val tokyoGroups = LinkedHashMap<String, TokyoAgg>()
        var currentLineId: String? = null
        for (line in tokyoBody.lines()) {
            tokyoLinePattern.find(line)?.let { currentLineId = it.groupValues[1] }
            val m = tokyoRowPattern.find(line) ?: continue
            val code = m.groupValues[1]
            val ja = m.groupValues[2]
            val kana = m.groupValues[3]
            val risk = JapanCorridorTTSRisk.fromRawValue(m.groupValues[4])!!
            val tail = m.groupValues[6]
            val zhKey = Regex("""zhKey: $q""").find(tail)?.groupValues?.get(1)
            val enName = Regex("""enName: $q""").find(tail)?.groupValues?.get(1)
            val agg = tokyoGroups.getOrPut(ja) { TokyoAgg(ja, kana, risk, mutableListOf(), mutableListOf(), mutableListOf()) }
            agg.rows.add("${currentLineId!!}|$code")
            if (zhKey != null) agg.zhKeys.add(zhKey)
            if (enName != null) agg.enNames.add(enName)
        }
        val tokyoKeys = tokyoGroups.values.map { agg ->
            JapanCorridorTokyoWave12VoiceKey(
                key = agg.key,
                reading = agg.reading,
                risk = agg.risk,
                rows = agg.rows.toList(),
                zhKeys = agg.zhKeys.toList(),
                enNames = agg.enNames.toList(),
            )
        }

        // Parse CabAnnouncerPronunciation.swift tables (with Kansai merged as `withKansai` does).
        val pairPattern = Regex("""$q: $q""")
        val zhTable = pairPattern.findAll(
            announcerText.substringAfter("private static let traditionalChineseOverrides").substringBefore("\n    ]"),
        ).associate { it.groupValues[1] to it.groupValues[2] }
        val kansaiRows = Regex("""\($q, $q, $q, $q, $q\)""").findAll(
            announcerText.substringAfter("private static let kansai:").substringBefore("\n    ]"),
        ).map { listOf(it.groupValues[1], it.groupValues[2], it.groupValues[3], it.groupValues[4], it.groupValues[5]) }.toList()
        val jaTable = pairPattern.findAll(
            announcerText.substringAfter("private static let japaneseOverrides").substringBefore("], japanese: true)"),
        ).associateTo(LinkedHashMap()) { it.groupValues[1] to it.groupValues[2] }
        val enTable = pairPattern.findAll(
            announcerText.substringAfter("private static let englishOverrides").substringBefore("], japanese: false)"),
        ).associateTo(LinkedHashMap()) { it.groupValues[1] to it.groupValues[2] }
        for (row in kansaiRows) {
            val keys = row.take(3)
            for (k in keys) {
                if (k != row[3]) jaTable[k] = row[3]
                if (k != row[4]) enTable[k] = row[4]
            }
        }
        val announcer: (String, JapanCorridorLanguage) -> String = { name, language ->
            val trimmed = name.trim()
            if (trimmed.isEmpty()) {
                ""
            } else {
                when (language) {
                    JA -> jaTable[trimmed] ?: trimmed
                    ZH_HANT -> zhTable[trimmed] ?: trimmed
                    EN -> enTable[trimmed] ?: trimmed
                }
            }
        }
        return JapanCorridorWaveWiringSnapshot(
            nagoyaKeys = nagoyaKeys,
            tokyoKeys = tokyoKeys,
            plateauStations = plateauStations,
            announcerSpoken = announcer,
        )
    }

    private fun parseAnnouncementJson(text: String): JapanCorridorAnnouncementSpec {
        val root = SimpleJson.parse(text).asObject()
        val entries = root["entries"]!!.asArray().map { item ->
            val obj = item.asObject()
            JapanCorridorPronunciation(
                stationKey = obj["stationKey"]!!.asString(),
                regionID = JapanCorridorRegionID.fromRawValue(obj["regionID"]!!.asString())!!,
                source = JapanCorridorEntrySource.fromRawValue(obj["source"]!!.asString())!!,
                zhName = obj["zhName"]!!.asString(),
                jaName = obj["jaName"]!!.asString(),
                enName = obj["enName"]!!.asString(),
                jaHiragana = obj["jaHiragana"]!!.asString(),
                jaRisk = JapanCorridorTTSRisk.fromRawValue(obj["jaRisk"]!!.asString())!!,
                zhOverride = obj["zhOverride"]?.asNullableString(),
                enDisplay = obj["enDisplay"]!!.asString(),
                riskReason = obj["riskReason"]!!.asString(),
                sourceRows = obj["sourceRows"]!!.asArray().map { it.asString() },
            )
        }
        val shinkansenOrder = root["shinkansenOrder"]!!.asArray().map { it.asString() }
        val languages = root["languages"]!!.asArray().map { item ->
            val obj = item.asObject()
            JapanCorridorLanguageRules(
                language = JapanCorridorLanguage.fromRawValue(obj["language"]!!.asString())!!,
                voice = obj["voice"]!!.asString(),
                leftDoor = obj["leftDoor"]!!.asString(),
                rightDoor = obj["rightDoor"]!!.asString(),
                listSeparator = obj["listSeparator"]!!.asString(),
                listFinalSeparator = obj["listFinalSeparator"]!!.asString(),
                sentenceSeparator = obj["sentenceSeparator"]!!.asString(),
            )
        }
        val templates = root["templates"]!!.asArray().map { item ->
            val obj = item.asObject()
            JapanCorridorTemplate(
                kind = JapanCorridorAnnouncementKind.fromRawValue(obj["kind"]!!.asString())!!,
                language = JapanCorridorLanguage.fromRawValue(obj["language"]!!.asString())!!,
                body = obj["body"]!!.asString(),
                bodyWithTunnel = obj["bodyWithTunnel"]?.asNullableString(),
                doorSentence = obj["doorSentence"]?.asNullableString(),
            )
        }
        fun loc(obj: Map<String, JsonNode>) = JapanCorridorLocalizedName(
            ja = obj["ja"]!!.asString(),
            zhHant = obj["zhHant"]!!.asString(),
            en = obj["en"]!!.asString(),
        )
        val corridors = root["corridors"]!!.asArray().map { item ->
            val obj = item.asObject()
            JapanCorridorLine(
                id = obj["id"]!!.asString(),
                systemID = obj["systemID"]!!.asString(),
                name = loc(obj["name"]!!.asObject()),
            )
        }
        val areas = root["areas"]!!.asArray().map { item ->
            val obj = item.asObject()
            JapanCorridorArea(
                regionID = JapanCorridorRegionID.fromRawValue(obj["regionID"]!!.asString())!!,
                name = loc(obj["name"]!!.asObject()),
            )
        }
        val tunnels = root["tunnels"]!!.asArray().map { item ->
            val obj = item.asObject()
            JapanCorridorTunnel(
                id = obj["id"]!!.asString(),
                portalID = obj["portalID"]?.asNullableString(),
                jaName = obj["jaName"]!!.asString(),
                jaSpoken = obj["jaSpoken"]!!.asString(),
                zhName = obj["zhName"]!!.asString(),
                enName = obj["enName"]!!.asString(),
            )
        }
        val borders = root["borders"]!!.asArray().map { item ->
            val obj = item.asObject()
            JapanCorridorBorder(
                portalID = obj["portalID"]!!.asString(),
                fromRegion = JapanCorridorRegionID.fromRawValue(obj["fromRegion"]!!.asString())!!,
                toRegion = JapanCorridorRegionID.fromRawValue(obj["toRegion"]!!.asString())!!,
                tunnelID = obj["tunnelID"]?.asNullableString(),
                corridorID = obj["corridorID"]!!.asString(),
            )
        }
        val markers = root["scriptMarkers"]!!.asObject()
        return JapanCorridorAnnouncementSpec(
            version = root["version"]!!.asInt(),
            decision = root["decision"]!!.asInt(),
            entries = entries,
            shinkansenOrder = shinkansenOrder,
            languages = languages,
            templates = templates,
            corridors = corridors,
            areas = areas,
            tunnels = tunnels,
            borders = borders,
            scriptMarkers = JapanCorridorScriptMarkers(
                zhOnly = markers["zhOnly"]!!.asString(),
                jaOnly = markers["jaOnly"]!!.asString(),
            ),
        )
    }

    /** Parses the Swift `standard*` literal tables directly out of `JapanCorridorAnnouncementSpec.swift`. */
    private fun parseAnnouncementSwift(text: String): JapanCorridorAnnouncementSpec {
        fun tableArgs(name: String): List<List<Pair<String?, Any?>>> {
            val start = text.indexOf("= [", text.indexOf("static let $name:")) + 3
            val end = text.indexOf("\n    ]", start)
            val body = text.substring(start, end)
            val rows = ArrayList<List<Pair<String?, Any?>>>()
            var index = 0
            while (true) {
                val found = body.indexOf(".init(", index)
                if (found < 0) return rows
                val (args, next) = SwiftArgParser.parseArgs(body, found + 6)
                rows.add(args)
                index = next
            }
        }

        fun pos(args: List<Pair<String?, Any?>>): List<Any?> = args.filter { it.first == null }.map { it.second }
        fun lab(args: List<Pair<String?, Any?>>): Map<String, Any?> = args.filter { it.first != null }.associate { it.first!! to it.second }
        fun enumCase(value: Any?): String = (value as SwiftEnumRef).name
        @Suppress("UNCHECKED_CAST")
        fun strList(value: Any?): List<String> = (value as? List<String>) ?: emptyList()
        fun loc(value: Any?): JapanCorridorLocalizedName {
            val m = lab((value as SwiftInitCall).args)
            return JapanCorridorLocalizedName(ja = m["ja"] as String, zhHant = m["zhHant"] as String, en = m["en"] as String)
        }

        val entries = tableArgs("standardEntries").map { args ->
            val p = pos(args)
            val l = lab(args)
            JapanCorridorPronunciation.of(
                regionID = regionFromSwiftCase(enumCase(p[0])),
                source = JapanCorridorEntrySource.entries.first { it.name == upper(enumCase(p[1])) },
                zh = l["zh"] as String,
                ja = l["ja"] as String,
                en = l["en"] as String,
                kana = l["kana"] as String,
                jaRisk = JapanCorridorTTSRisk.fromRawValue(enumCase(p[2]))!!,
                zhOverride = l["zhOverride"] as String?,
                enDisplay = l["enDisplay"] as String?,
                rows = strList(l["rows"]),
                reason = l["reason"] as String,
            )
        }
        val languages = tableArgs("standardLanguages").map { args ->
            val l = lab(args)
            JapanCorridorLanguageRules(
                language = JapanCorridorLanguage.fromRawValue(enumCase(l["language"]))!!,
                voice = l["voice"] as String,
                leftDoor = l["leftDoor"] as String,
                rightDoor = l["rightDoor"] as String,
                listSeparator = l["listSeparator"] as String,
                listFinalSeparator = l["listFinalSeparator"] as String,
                sentenceSeparator = l["sentenceSeparator"] as String,
            )
        }
        val templates = tableArgs("standardTemplates").map { args ->
            val p = pos(args)
            val l = lab(args)
            JapanCorridorTemplate(
                kind = JapanCorridorAnnouncementKind.fromRawValue(enumCase(p[0]))!!,
                language = JapanCorridorLanguage.fromRawValue(enumCase(p[1]))!!,
                body = l["body"] as String,
                bodyWithTunnel = l["bodyWithTunnel"] as String?,
                doorSentence = l["doorSentence"] as String?,
            )
        }
        val corridors = tableArgs("standardCorridors").map { args ->
            val l = lab(args)
            JapanCorridorLine(id = l["id"] as String, systemID = l["systemID"] as String, name = loc(l["name"]))
        }
        val areas = tableArgs("standardAreas").map { args ->
            val l = lab(args)
            JapanCorridorArea(regionID = regionFromSwiftCase(enumCase(l["regionID"])), name = loc(l["name"]))
        }
        val tunnels = tableArgs("standardTunnels").map { args ->
            val l = lab(args)
            JapanCorridorTunnel(
                id = l["id"] as String,
                portalID = l["portalID"] as String?,
                jaName = l["jaName"] as String,
                jaSpoken = l["jaSpoken"] as String,
                zhName = l["zhName"] as String,
                enName = l["enName"] as String,
            )
        }
        val borders = tableArgs("standardBorders").map { args ->
            val l = lab(args)
            JapanCorridorBorder(
                portalID = l["portalID"] as String,
                fromRegion = regionFromSwiftCase(enumCase(l["fromRegion"])),
                toRegion = regionFromSwiftCase(enumCase(l["toRegion"])),
                tunnelID = l["tunnelID"] as String?,
                corridorID = l["corridorID"] as String,
            )
        }
        val q = """"((?:[^"\\]|\\.)*)""""
        val markerMatch = Regex("""static let standardScriptMarkers = JapanCorridorScriptMarkers\(\s*zhOnly: $q,\s*jaOnly: $q""").find(text)!!
        return JapanCorridorAnnouncementSpec(
            version = Regex("""version: (\d+), decision: (\d+)""").find(text)!!.groupValues[1].toInt(),
            decision = Regex("""version: (\d+), decision: (\d+)""").find(text)!!.groupValues[2].toInt(),
            entries = entries,
            shinkansenOrder = entries.filter { it.source == SHINKANSEN }.map { it.stationKey },
            languages = languages,
            templates = templates,
            corridors = corridors,
            areas = areas,
            tunnels = tunnels,
            borders = borders,
            scriptMarkers = JapanCorridorScriptMarkers(
                zhOnly = markerMatch.groupValues[1],
                jaOnly = markerMatch.groupValues[2],
            ),
        )
    }

    private data class SwiftEnumRef(val name: String)
    private data class SwiftInitCall(val args: List<Pair<String?, Any?>>)

    private object SwiftArgParser {
        private fun skipWs(s: String, start: Int): Int {
            var i = start
            while (i < s.length && s[i] in " \t\n\r") i += 1
            return i
        }

        fun parseArgs(s: String, start: Int): Pair<List<Pair<String?, Any?>>, Int> {
            val out = ArrayList<Pair<String?, Any?>>()
            var i = start
            while (true) {
                i = skipWs(s, i)
                if (s[i] == ')') return out to (i + 1)
                var label: String? = null
                val labelMatch = Regex("""(\w+):\s""").matchAt(s, i)
                if (labelMatch != null) {
                    label = labelMatch.groupValues[1]
                    i = labelMatch.range.last + 1
                }
                val (value, next) = parseValue(s, i)
                out.add(label to value)
                i = skipWs(s, next)
                if (s[i] == ',') i += 1
            }
        }

        private fun parseValue(s: String, start: Int): Pair<Any?, Int> {
            val i = skipWs(s, start)
            when {
                s[i] == '"' -> {
                    val sb = StringBuilder()
                    var j = i + 1
                    while (s[j] != '"') {
                        if (s[j] == '\\') {
                            sb.append(s[j + 1])
                            j += 2
                        } else {
                            sb.append(s[j])
                            j += 1
                        }
                    }
                    return sb.toString() to (j + 1)
                }
                s.startsWith("nil", i) -> return null to (i + 3)
                s.startsWith(".init(", i) -> {
                    val (args, next) = parseArgs(s, i + 6)
                    return SwiftInitCall(args) to next
                }
                s[i] == '.' -> {
                    val m = Regex("""\.(\w+)""").matchAt(s, i)!!
                    return SwiftEnumRef(m.groupValues[1]) to (m.range.last + 1)
                }
                s[i] == '[' -> {
                    val items = ArrayList<Any?>()
                    var j = i + 1
                    while (true) {
                        j = skipWs(s, j)
                        if (s[j] == ']') return items to (j + 1)
                        val (v, next) = parseValue(s, j)
                        items.add(v)
                        j = skipWs(s, next)
                        if (s[j] == ',') j += 1
                    }
                }
                else -> {
                    val m = Regex("""-?\d+""").matchAt(s, i)
                        ?: error("Cannot parse Swift literal near: ${s.substring(i, minOf(i + 40, s.length))}")
                    return m.value.toInt() to (m.range.last + 1)
                }
            }
        }
    }

    private sealed interface JsonNode {
        fun asObject(): Map<String, JsonNode> = (this as JsonObj).entries
        fun asArray(): List<JsonNode> = (this as JsonArr).items
        fun asString(): String = (this as JsonStr).value
        fun asNullableString(): String? = when (this) {
            JsonNull -> null
            is JsonStr -> value
            else -> error("Expected string or null, got $this")
        }
        fun asInt(): Int = (this as JsonNum).value.toInt()
    }

    private data class JsonObj(val entries: Map<String, JsonNode>) : JsonNode
    private data class JsonArr(val items: List<JsonNode>) : JsonNode
    private data class JsonStr(val value: String) : JsonNode
    private data class JsonNum(val value: Long) : JsonNode
    private data class JsonBool(val value: Boolean) : JsonNode
    private data object JsonNull : JsonNode

    private class SimpleJson(private val text: String) {
        private var pos = 0

        private fun skipWs() {
            while (pos < text.length && text[pos] in " \t\n\r") pos += 1
        }

        private fun parseValue(): JsonNode {
            skipWs()
            return when (text[pos]) {
                '{' -> parseObject()
                '[' -> parseArray()
                '"' -> JsonStr(parseString())
                't' -> {
                    pos += 4
                    JsonBool(true)
                }
                'f' -> {
                    pos += 5
                    JsonBool(false)
                }
                'n' -> {
                    pos += 4
                    JsonNull
                }
                else -> parseNumber()
            }
        }

        private fun parseObject(): JsonObj {
            pos += 1 // '{'
            val map = LinkedHashMap<String, JsonNode>()
            skipWs()
            if (text[pos] == '}') {
                pos += 1
                return JsonObj(map)
            }
            while (true) {
                skipWs()
                val key = parseString()
                skipWs()
                check(text[pos] == ':')
                pos += 1
                map[key] = parseValue()
                skipWs()
                if (text[pos] == ',') {
                    pos += 1
                } else {
                    check(text[pos] == '}')
                    pos += 1
                    return JsonObj(map)
                }
            }
        }

        private fun parseArray(): JsonArr {
            pos += 1 // '['
            val list = ArrayList<JsonNode>()
            skipWs()
            if (text[pos] == ']') {
                pos += 1
                return JsonArr(list)
            }
            while (true) {
                list.add(parseValue())
                skipWs()
                if (text[pos] == ',') {
                    pos += 1
                } else {
                    check(text[pos] == ']')
                    pos += 1
                    return JsonArr(list)
                }
            }
        }

        private fun parseString(): String {
            check(text[pos] == '"')
            pos += 1
            val sb = StringBuilder()
            while (text[pos] != '"') {
                val ch = text[pos]
                if (ch == '\\') {
                    pos += 1
                    when (val esc = text[pos]) {
                        '"', '\\', '/' -> sb.append(esc)
                        'b' -> sb.append('\b')
                        'f' -> sb.append('\u000C')
                        'n' -> sb.append('\n')
                        'r' -> sb.append('\r')
                        't' -> sb.append('\t')
                        'u' -> {
                            val code = text.substring(pos + 1, pos + 5).toInt(16)
                            sb.append(code.toChar())
                            pos += 4
                        }
                        else -> error("Unknown escape \\$esc")
                    }
                    pos += 1
                } else {
                    sb.append(ch)
                    pos += 1
                }
            }
            pos += 1
            return sb.toString()
        }

        private fun parseNumber(): JsonNum {
            val start = pos
            if (text[pos] == '-') pos += 1
            while (pos < text.length && text[pos] in '0'..'9') pos += 1
            return JsonNum(text.substring(start, pos).toLong())
        }

        companion object {
            fun parse(text: String): JsonNode = SimpleJson(text).parseValue()
        }
    }

    // endregion

    private companion object {
        const val IOS_ANNOUNCEMENT_LOGIC_DIGEST = "740e7686913e63fa"
        const val IOS_ANNOUNCEMENT_FULL_DIGEST = "bdd5d66b22cd672b"
    }
}

package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.KansaiWave3JRStationStatus.EXISTING
import io.github.a91453.railwaygame.KansaiWave3JRStationStatus.NEW
import io.github.a91453.railwaygame.KansaiWave3JRStationStatus.SHARED
import io.github.a91453.railwaygame.KansaiWave3JRTTSRisk.HIGH
import io.github.a91453.railwaygame.KansaiWave3JRTTSRisk.LOW
import io.github.a91453.railwaygame.KansaiWave3JRTTSRisk.MEDIUM
import io.github.a91453.railwaygame.KansaiWave3JRTrackLevel.ELEVATED
import io.github.a91453.railwaygame.KansaiWave3JRTrackLevel.GROUND
import io.github.a91453.railwaygame.KansaiWave3JRTrackLevel.UNDERGROUND
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import java.util.Locale
import kotlin.math.PI
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Decision 2114: Android 1:1 port of iOS decision 1471 (`KansaiWave3JRWiringSpec`).
 *
 * Part 1 mirrors every one of the 23 tests of
 * `Tests/GamePresentationStandaloneTests/KansaiWave3JRWiringTests.swift` by
 * name and assertion, reading `tools/kansai-map/kansai_wave3_spec.json`,
 * `tools/kansai-map/kansai_wave3b_lines.json`,
 * `tools/kansai-map/staged/wave3b/jrwest/jrwest.json`,
 * `tools/kansai-map/WAVE3_README.md`, the seven Kansai map pack JSONs and the
 * adjacent Swift specs (`RealLineSharedCorridor.swift`,
 * `RealLineTrackProfile.swift`, `KansaiWave3AWiringSpec.swift`,
 * `KansaiWave3BWiringSpec.swift`, `KansaiWave3RollingStockSpec.swift`,
 * `CabAnnouncerPronunciation.swift`) directly.
 *
 * Part 2 reads `Sources/GamePresentation/KansaiWave3JRWiringSpec.swift`
 * directly to verify zero drift across every enum, struct, constant, table
 * row, reading and source digest, and systematically breaks every one of the
 * 21 checker problem rules.
 */
class KansaiWave3JRWiringSpecTest {
    // region Repository JSON & live Swift fixtures

    private data class ContractStation(
        val code: String,
        val stationKey: String,
        val canonicalKey: String,
        val ja: String,
        val en: String,
        val kana: String,
        val risk: String,
        val status: String,
        val writtenTextJa: String,
        val lat: Double?,
        val lon: Double?,
    )

    private data class ContractLine(
        val id: String,
        val wave: String,
        val zh: String,
        val stations: List<ContractStation>,
    )

    private data class ContractLevel(val name: String, val tier: Int)

    private data class ContractGame(
        val lines: Map<String, Int>,
        val anchors: Map<String, List<String>>,
        val audioKeys: List<String>,
    )

    private data class Contract(
        val lines: List<ContractLine>,
        val shared: Map<String, List<String>>,
        val separate: List<List<String>>,
        val trackLevels: Map<String, ContractLevel>,
        val undeclared: List<String>,
        val pronunciationPending: List<String>,
        val game: ContractGame,
    ) {
        val rows: Map<String, ContractStation> by lazy {
            val out = LinkedHashMap<String, ContractStation>()
            for (line in lines) {
                for (station in line.stations) out["${line.id}|${station.code}"] = station
            }
            out
        }
    }

    private data class LinesTableTrack(
        val gaugeMm: Int,
        val electrification: String,
        val singleTrack: Boolean,
    )

    private data class LinesTableTrackSection(
        val from: String,
        val to: String,
        val tracks: Int,
    )

    private data class LinesTableSection(
        val system: String,
        val lineID: String,
        val ja: String,
        val zh: String,
        val en: String,
        val track: LinesTableTrack,
        val trackSections: List<LinesTableTrackSection>?,
        val stations: List<List<String>>,
    )

    private data class StagedLine(
        val id: String,
        val peakHeadwaySec: Long,
        val offpeakHeadwaySec: Long,
        val singleTrack: Boolean,
        val dwellSec: List<Long>,
        val segRuns: List<Long>,
    )

    private data class PackStation(val name: String, val lat: Double, val lon: Double)
    private data class PackLine(val id: String, val stations: List<PackStation>)
    private data class Coordinate(val lat: Double, val lon: Double)

    private fun repository(path: String): String =
        StringsAndWiringTestSources.repositoryFile(path).readText()

    private fun all(pattern: String, text: String): List<List<String>> =
        Regex(pattern).findAll(text).map { it.groupValues.drop(1) }.toList()

    private val contract: Contract by lazy { parseContract(repository("tools/kansai-map/kansai_wave3_spec.json")) }
    private val linesTableDecisionAndSections: Pair<Int, Map<String, LinesTableSection>> by lazy {
        parseLinesTable(repository("tools/kansai-map/kansai_wave3b_lines.json"))
    }
    private val linesTable: Map<String, LinesTableSection> get() = linesTableDecisionAndSections.second
    private val packLines: Map<String, PackLine> by lazy { loadPackLines() }

    private fun coordinate(row: String): Coordinate? {
        contract.rows[row]?.let { station ->
            if (station.lat != null && station.lon != null) return Coordinate(station.lat, station.lon)
        }
        val name = KansaiWave3JRKey.name(row)
        val station = packLines[KansaiWave3JRKey.line(row)]?.stations?.firstOrNull { it.name == name } ?: return null
        return Coordinate(station.lat, station.lon)
    }

    private fun metres(a: Coordinate, b: Coordinate): Double {
        val lat1 = a.lat * PI / 180.0
        val lon1 = a.lon * PI / 180.0
        val lat2 = b.lat * PI / 180.0
        val lon2 = b.lon * PI / 180.0
        val h = sin((lat2 - lat1) / 2.0).pow(2) + cos(lat1) * cos(lat2) * sin((lon2 - lon1) / 2.0).pow(2)
        return 2.0 * 6_371_008.8 * asin(sqrt(h))
    }

    private fun roundHalfAwayFromZero(value: Double): Int = Math.round(value).toInt()

    private fun checker(): KansaiWave3JRWiringChecker {
        val onSale = LinkedHashMap<String, List<String>>()
        for (id in KansaiWave3JRWiringSpec.joinedLinesOnSale) {
            val pack = packLines[id]
            assertNotNull(id, pack)
            onSale[id] = pack!!.stations.map { it.name }
        }
        return KansaiWave3JRWiringChecker(onSaleStops = onSale)
    }

    private fun updateLineStation(
        base: KansaiWave3JRWiringChecker,
        lineIndex: Int,
        stationIndex: Int,
        transform: (KansaiWave3JRStation) -> KansaiWave3JRStation,
    ): KansaiWave3JRWiringChecker {
        val updatedLines = base.lines.toMutableList()
        val line = updatedLines[lineIndex]
        val updatedStations = line.stations.toMutableList()
        updatedStations[stationIndex] = transform(updatedStations[stationIndex])
        updatedLines[lineIndex] = line.copy(stations = updatedStations)
        return base.copy(lines = updatedLines)
    }

    // endregion

    // region Part 1: iOS's 23 tests (`KansaiWave3JRWiringTests.swift`)

    @Test
    fun theContractsLinesMatchRowByRow() {
        assertEquals(
            LINE_IDS,
            contract.lines.filter { it.wave == "3B" && it.id.startsWith("jrwest:") }.map { it.id },
        )
        for (line in KansaiWave3JRWiringSpec.lines) {
            val json = contract.lines.firstOrNull { it.id == line.id }
            assertNotNull(line.id, json)
            assertEquals(line.id, "3B", json!!.wave)
            assertEquals(line.id, line.zhName, json.zh)
            assertEquals(line.id, line.stations.size, json.stations.size)
            for ((row, station) in json.stations.zip(line.stations)) {
                val at = line.row(station)
                assertEquals(at, station.code, row.code)
                assertEquals(at, station.zhKey, row.stationKey)
                assertEquals(at, station.jaName, row.ja)
                assertEquals(at, station.enName, row.en)
                assertEquals(at, station.hiraganaReading, row.kana)
                assertEquals(at, station.ttsRisk.rawValue, row.risk)
                assertEquals(at, station.canonicalStationKey, row.canonicalKey)
                assertEquals(at, station.status.rawValue, row.status)
                assertEquals(at, station.writtenTextJa, row.writtenTextJa)
                assertNotNull(at, row.lat)
                assertNotNull(at, row.lon)
            }
        }
    }

    @Test
    fun theLinesTableMatchesRowByRow() {
        assertEquals(1435, linesTableDecisionAndSections.first)
        for (line in KansaiWave3JRWiringSpec.lines) {
            val section = linesTable[line.id]
            assertNotNull(line.id, section)
            assertEquals(line.id, line.zhName, section!!.zh)
            assertEquals(line.id, line.jaName, section.ja)
            assertEquals(line.id, line.enName, section.en)
            assertEquals(line.id, KansaiWave3JRWiringSpec.traction.gauge.millimetres, section.track.gaugeMm)
            assertEquals(line.id, "DC 1500 V overhead", section.track.electrification)
            assertEquals(line.id, line.stations.size, section.stations.size)
            for ((row, station) in section.stations.zip(line.stations)) {
                val at = line.row(station)
                assertEquals(at, 5, row.size)
                assertEquals(at, station.code, row[0])
                assertEquals(at, station.jaName, row[2])
                assertEquals(at, station.zhKey, row[3])
                assertEquals(at, station.enName, row[4])
            }
        }
        // N02 spells Shinobugaoka's small ke as ヶ; the contract and operator write ケ.
        assertEquals("忍ヶ丘", linesTable["jrwest:H"]?.stations?.get(15)?.get(1))
        assertEquals("忍ケ丘", KansaiWave3JRWiringSpec.gakkentoshi.stations[15].jaName)
    }

    @Test
    fun counts() {
        val lines = KansaiWave3JRWiringSpec.lines
        assertEquals(listOf(24, 9, 23), lines.map { it.stations.size })
        val rows = lines.flatMap { it.stations }
        assertEquals(KansaiWave3JRWiringSpec.EXPECTED_ROWS, rows.size)
        assertEquals(KansaiWave3JRWiringSpec.EXPECTED_NEW_STATIONS, rows.count { it.status == NEW })
        assertEquals(6, rows.count { it.status == EXISTING })
        assertEquals(0, rows.count { it.status == SHARED })
        assertEquals(listOf(23, 7, 20), lines.map { line -> line.stations.count { it.status == NEW } })
        assertEquals(50, rows.filter { it.status == NEW }.map { it.canonicalStationKey }.toSet().size)
        // Decision 1369's work order: H 23, HZ 7, G 20.
        val readme = repository("tools/kansai-map/WAVE3_README.md")
        assertTrue("H 23、HZ 7、G 20" in readme)
        assertEquals(listOf("木津", "京橋", "大阪"), lines.mapNotNull { it.stations.firstOrNull()?.zhKey })
        assertEquals(listOf("京橋", "尼崎", "篠山口"), lines.mapNotNull { it.stations.lastOrNull()?.zhKey })
        // None is on sale yet, nor in the map pack.
        for (id in LINE_IDS) {
            assertNull(id, contract.game.lines[id])
            assertNull(id, packLines[id])
        }
    }

    @Test
    fun theCheckerFindsNothingInTheSpec() {
        assertEquals(emptyList<KansaiWave3JRWiringProblem>(), checker().problems())
        assertEquals(emptyList<KansaiWave3JRWiringProblem>(), KansaiWave3JRWiringChecker().problems())
    }

    @Test
    fun theCheckerCatchesBrokenRows() {
        val base = checker()
        val blankReading = updateLineStation(base, 0, 21) { it.copy(hiraganaReading = "") }
        val blankProblems = blankReading.problems()
        assertTrue(KansaiWave3JRWiringProblem.EmptyField("jrwest:H|JR-H39") in blankProblems)
        assertTrue(KansaiWave3JRWiringProblem.NotHiragana("jrwest:H|JR-H39") in blankProblems)

        val katakana = updateLineStation(base, 1, 5) { it.copy(hiraganaReading = "エビエ") }
        assertTrue(KansaiWave3JRWiringProblem.NotHiragana("jrwest:HZ|JR-H46") in katakana.problems())

        val duplicatedLines = base.lines.toMutableList()
        duplicatedLines[2] = duplicatedLines[2].copy(stations = duplicatedLines[2].stations + duplicatedLines[2].stations[5])
        val dupProblems = base.copy(lines = duplicatedLines).problems()
        assertTrue(KansaiWave3JRWiringProblem.DuplicateCode("jrwest:G|JR-G52") in dupProblems)
        assertTrue(KansaiWave3JRWiringProblem.CountMismatch("rows 57") in dupProblems)

        // A row that names another operator's station.
        val wrongBody = updateLineStation(base, 2, 9) { it.copy(canonicalStationKey = "hankyu|寶塚") }
        assertTrue(KansaiWave3JRWiringProblem.Merged("jrwest|寶塚", "hankyu|寶塚") in wrongBody.problems())

        // A station on sale counted as built.
        val existingMarkedNew = updateLineStation(base, 2, 1) { it.copy(status = NEW) }
        val existingProblems = existingMarkedNew.problems()
        assertTrue(KansaiWave3JRWiringProblem.CountMismatch("new 51") in existingProblems)
        assertTrue(KansaiWave3JRWiringProblem.JoinBroken("jrwest:G|JR-G48") in existingProblems)
    }

    @Test
    fun joinsMatchTheContract() {
        val own = LINE_IDS.toSet()
        val touching = contract.shared.filterValues { members -> members.any { KansaiWave3JRKey.line(it) in own } }
        assertEquals(touching.keys, KansaiWave3JRJoin.wave3JR.map { it.canonicalStationKey }.toSet())
        for (join in KansaiWave3JRJoin.wave3JR) {
            assertEquals(join.canonicalStationKey, contract.shared[join.canonicalStationKey], join.members)
            for (member in join.members) {
                if (KansaiWave3JRKey.line(member) in own) continue
                val anchor = contract.game.anchors[member]
                assertNotNull(member, anchor)
                assertEquals(member, KansaiWave3JRKey.name(join.canonicalStationKey), anchor!!.firstOrNull())
                assertNotNull(member, contract.game.lines[KansaiWave3JRKey.line(member)])
            }
        }
        assertEquals(emptyList<String>(), KansaiWave3JRWiringSpec.joinedLinesOnSale.filter { contract.game.lines[it] == null })
    }

    @Test
    fun theCheckerCatchesBrokenJoins() {
        val base = checker()

        // Kitashinchi put in Osaka's station.
        val kitashinchiInOsaka = base.copy(
            joins = base.joins.mapIndexed { idx, join ->
                if (idx == 2) join.copy(members = join.members + "jrwest:HZ|JR-H44") else join
            },
        )
        val mergedProblems = kitashinchiInOsaka.problems()
        assertTrue(KansaiWave3JRWiringProblem.JoinBroken("jrwest:HZ|JR-H44") in mergedProblems)
        assertTrue(KansaiWave3JRWiringProblem.Merged("jrwest|大阪", "jrwest|北新地") in mergedProblems)

        // Amagasaki left out: its rows build nothing and no join names them.
        val missingAmagasaki = base.copy(joins = base.joins.filterIndexed { idx, _ -> idx != 1 })
        val missingProblems = missingAmagasaki.problems()
        assertTrue(KansaiWave3JRWiringProblem.UnjoinedRow("jrwest:HZ|JR-H49") in missingProblems)
        assertTrue(KansaiWave3JRWiringProblem.UnjoinedRow("jrwest:G|JR-G49") in missingProblems)
        assertTrue(KansaiWave3JRWiringProblem.JoinBroken("jrwest|尼崎") in missingProblems)

        // Hanshin's Amagasaki is not JR's.
        val hanshinAmagasaki = base.copy(
            joins = base.joins.mapIndexed { idx, join ->
                if (idx == 1) join.copy(members = join.members + "hanshin:HS|HS09") else join
            },
        )
        assertTrue(KansaiWave3JRWiringProblem.JoinBroken("jrwest|尼崎") in hanshinAmagasaki.problems())
    }

    @Test
    fun levelsMatchTheContractTheGameAndTheOtherWaves() {
        val planned = LinkedHashMap<String, KansaiWave3JRLevel>()
        for ((key, value) in contract.trackLevels) {
            val lvl = KansaiWave3JRTrackLevel.fromContractName(value.name)
            assertNotNull(key, lvl)
            planned[key] = KansaiWave3JRLevel(lvl!!, value.tier)
        }
        val own = LINE_IDS.toSet()
        assertEquals(KansaiWave3JRTrackLevels.contracted, planned.filterKeys { KansaiWave3JRKey.line(it) in own })

        val liveRealTrackLevels = parseRealTrackLevelDeclared(repository("Sources/GamePresentation/RealLineSharedCorridor.swift"))
        for ((key, level) in KansaiWave3JRTrackLevels.neighbours) {
            assertEquals(key, level, planned[key])
            assertNull(key, liveRealTrackLevels[key])
        }

        val liveWave3BProposed = parseLevelMapFromBlock(
            extractBlock(repository("Sources/GamePresentation/KansaiWave3BWiringSpec.swift"), "static let proposed: [String: KansaiWave3BLevel] = ["),
        )
        for ((key, level) in KansaiWave3JRTrackLevels.proposed) {
            assertNull(key, planned[key])
            assertEquals(key, level, liveWave3BProposed[key])
        }
        assertEquals(8, KansaiWave3JRTrackLevels.declared.size)
        assertEquals(
            KansaiWave3JRTrackLevels.undeclared.toSet(),
            contract.undeclared.filter { KansaiWave3JRKey.line(it) in own }.toSet(),
        )

        val liveWave3BNeighbours = parseLevelMapFromBlock(
            extractBlock(repository("Sources/GamePresentation/KansaiWave3BWiringSpec.swift"), "static let neighbours: [String: KansaiWave3BLevel] = ["),
        )
        assertEquals(
            KansaiWave3JRTrackLevels.contracted["jrwest:HZ|北新地"],
            liveWave3BNeighbours["jrwest:HZ|北新地"],
        )

        val liveWave3AUndeclared = parseStringListFromBlock(
            extractBlock(repository("Sources/GamePresentation/KansaiWave3AWiringSpec.swift"), "static let undeclared: [String] = ["),
        )
        assertTrue("jrwest:G|寶塚" in liveWave3AUndeclared)

        for (key in KansaiWave3JRTrackLevels.declared.keys.sorted() + KansaiWave3JRTrackLevels.undeclared) {
            assertNull(key, liveRealTrackLevels[key])
        }
        val existing = KansaiWave3JRTrackLevels.existing
        assertEquals(KansaiWave3JRLevel(ELEVATED, 0), existing["jrwest:A|大阪"])
        assertEquals(KansaiWave3JRLevel(ELEVATED, 0), existing["jrwest:O|大阪"])
        assertEquals(KansaiWave3JRLevel(UNDERGROUND, 0), existing["jrwest:HRK|大阪"])
        assertEquals(KansaiWave3JRLevel(ELEVATED, 0), existing["jrwest:O|京橋"])
        assertEquals(KansaiWave3JRLevel(ELEVATED, 1), existing["keihan:KH|京橋"])
        assertNull(existing["jrwest:A|尼崎"])
        assertNull(existing["jrwest:A|塚本"])
    }

    @Test
    fun kyobashiStandsOnThreeLevels() {
        assertEquals(emptyList<KansaiWave3JRWiringProblem>(), checker().problems())
        assertEquals(KansaiWave3JRLevel(GROUND, 0), KansaiWave3JRTrackLevels.declared["jrwest:H|京橋"])
        assertEquals(KansaiWave3JRLevel(GROUND, 0), KansaiWave3JRTrackLevels.declared["jrwest:HZ|京橋"])
        assertEquals(3, KansaiWave3JRTrackLevels.orders.count { it.station == "京橋" })
        assertFalse(KansaiWave3JRStationBoundary.wave3JR.any { it.theirs == "keihan|京橋" })
        val jr = coordinate("jrwest:HZ|JR-H41Z")
        val keihan = coordinate("keihan:KH|京橋")
        assertNotNull(jr)
        assertNotNull(keihan)
        assertEquals(209, roundHalfAwayFromZero(metres(jr!!, keihan!!)))
    }

    @Test
    fun theCheckerCatchesLevelMistakes() {
        val base = checker()

        // Kitashinchi on a viaduct: decision 1381 has it under the ground.
        val kitashinchiElevated = base.copy(levels = base.levels + ("jrwest:HZ|北新地" to KansaiWave3JRLevel(ELEVATED, 0)))
        assertTrue(KansaiWave3JRWiringProblem.LevelConflict("jrwest:HZ|北新地") in kitashinchiElevated.problems())

        // Takarazuka declared.
        val takarazukaDeclared = base.copy(levels = base.levels + ("jrwest:G|寶塚" to KansaiWave3JRLevel(GROUND, 0)))
        assertTrue(KansaiWave3JRWiringProblem.MustStayUndeclared("jrwest:G|寶塚") in takarazukaDeclared.problems())

        // Kyobashi's JR platforms put over the Loop Line, the Tozai Line's left on the ground.
        val kyobashiInverted = base.copy(levels = base.levels + ("jrwest:H|京橋" to KansaiWave3JRLevel(ELEVATED, 1)))
        val kyobashiProblems = kyobashiInverted.problems()
        assertTrue(KansaiWave3JRWiringProblem.WrongOrder("京橋") in kyobashiProblems)
        assertTrue(KansaiWave3JRWiringProblem.NotAlike("jrwest:H|京橋") in kyobashiProblems)
        assertTrue(KansaiWave3JRWiringProblem.ThroughBroken("jrwest:HZ>jrwest:H@京橋") in kyobashiProblems)

        // The Takarazuka Line's Osaka not beside the Kyoto-Kobe Line's.
        val osakaGround = base.copy(levels = base.levels + ("jrwest:G|大阪" to KansaiWave3JRLevel(GROUND, 0)))
        val osakaProblems = osakaGround.problems()
        assertTrue(KansaiWave3JRWiringProblem.NotAlike("jrwest:G|大阪") in osakaProblems)
        assertTrue(KansaiWave3JRWiringProblem.SharedTrackBroken("jrwest:G on jrwest:A 大阪") in osakaProblems)

        // A key for a station the line does not have.
        val unknownKey = base.copy(levels = base.levels + ("jrwest:HZ|福島" to KansaiWave3JRLevel(UNDERGROUND, 0)))
        assertTrue(KansaiWave3JRWiringProblem.UnknownStation("jrwest:HZ|福島") in unknownKey.problems())

        // Amagasaki's Kyoto-Kobe Line platforms undeclared.
        val missingAmagasakiA = base.copy(levels = base.levels - "jrwest:A|尼崎")
        assertTrue(KansaiWave3JRWiringProblem.MissingLevel("jrwest:A|尼崎") in missingAmagasakiA.problems())

        // The game declaring the Tozai Line's Kyobashi otherwise.
        val existingConflict = base.copy(existingLevels = base.existingLevels + ("jrwest:HZ|京橋" to KansaiWave3JRLevel(UNDERGROUND, 0)))
        assertTrue(KansaiWave3JRWiringProblem.LevelConflict("jrwest:HZ|京橋") in existingConflict.problems())
    }

    @Test
    fun throughRunsMatchTheRollingStockSpec() {
        val stockSwift = repository("Sources/GamePresentation/KansaiWave3RollingStockSpec.swift")
        val own = LINE_IDS.toSet()

        data class SwiftThroughPair(val from: String, val to: String, val at: String, val sharedKey: String?, val via: String?)
        val pairBlock = extractBlock(stockSwift, "static let throughPairs: [KansaiWave3ThroughPair] = [")
        val pairs = Regex(
            """KansaiWave3ThroughPair\(from: "([^"]+)", to: "([^"]+)", at: "([^"]+)", sharedKey: (nil|"[^"]+"),\s*via: (nil|"[^"]+")\)""",
        ).findAll(pairBlock).map { m ->
            SwiftThroughPair(
                from = m.groupValues[1],
                to = m.groupValues[2],
                at = m.groupValues[3],
                sharedKey = m.groupValues[4].takeIf { it != "nil" }?.removeSurrounding("\""),
                via = m.groupValues[5].takeIf { it != "nil" }?.removeSurrounding("\""),
            )
        }.filter { it.from in own || it.to in own }.toList()

        assertEquals(KansaiWave3JRThroughRun.wave3JR.size, pairs.size)
        for (run in KansaiWave3JRThroughRun.wave3JR) {
            val pair = pairs.firstOrNull { it.from == run.from && it.to == run.onto }
            assertNotNull("${run.from}>${run.onto}", pair)
            assertEquals(run.at, pair!!.at)
            assertEquals(run.sharedKey, pair.sharedKey)
            assertNull(pair.via)
        }

        // Parse rolling stock lines and modelTraction directly from Swift.
        val modelTractionBlock = extractBlock(stockSwift, "static let modelTraction: [String: KansaiTraction] = [")
        val modelTraction = Regex("""(\w+)\.key: \.(\w+),""").findAll(modelTractionBlock).associate { m ->
            m.groupValues[1] to tractionFromSwiftCase(m.groupValues[2])
        }
        val linesBlock = extractBlock(stockSwift, "static let lines: [KansaiWave3StockLine] = [")
        val stockLineMatches = Regex(
            """KansaiWave3StockLine\(\s*id: "([^"]+)", chinese: "[^"]+", scope: \.(\w+), traction: \.(\w+),\s*cars: (\d+),""",
        ).findAll(linesBlock).filter { it.groupValues[1] in own }.toList()

        assertEquals(LINE_IDS, stockLineMatches.map { it.groupValues[1] })
        for (match in stockLineMatches) {
            val id = match.groupValues[1]
            val scope = match.groupValues[2]
            val traction = tractionFromSwiftCase(match.groupValues[3])
            val cars = match.groupValues[4].toInt()
            assertEquals(id, KansaiWave3JRWiringSpec.traction, traction)
            assertEquals(id, "wave3B", scope)
            assertEquals(id, 7, cars)
        }

        // Dispatch checks matching KansaiWave3StockValidator: 321 & 207 fit JR lines, third-rail 30000 mismatches both gauge and power.
        assertEquals(KansaiWave3JRWiringSpec.traction, modelTraction["Map3DJRWest321"])
        assertEquals(KansaiWave3JRWiringSpec.traction, modelTraction["Map3DJRWest207"])
        val metro30000 = modelTraction["Map3DOsakaMetro30000"]
        assertNotNull(metro30000)
        assertNotEquals(KansaiWave3JRWiringSpec.traction.gauge, metro30000!!.gauge)
        assertNotEquals(KansaiWave3JRWiringSpec.traction.power, metro30000.power)
    }

    @Test
    fun theCheckerCatchesBrokenThroughRuns() {
        val base = checker()

        // Onward the wrong way.
        val wrongOnward = base.copy(
            through = base.through.mapIndexed { idx, run -> if (idx == 1) run.copy(onwardTo = "篠山口") else run },
        )
        assertTrue(KansaiWave3JRWiringProblem.ThroughBroken("jrwest:HZ>jrwest:G@尼崎") in wrongOnward.problems())

        // Through at a station that is not the Tozai Line's end.
        val nonEnd = base.copy(
            through = base.through.mapIndexed { idx, run -> if (idx == 0) run.copy(at = "北新地") else run },
        )
        assertTrue(KansaiWave3JRWiringProblem.ThroughBroken("jrwest:HZ>jrwest:H@北新地") in nonEnd.problems())

        // Two levels at the through station.
        val splitLevels = base.copy(levels = base.levels + ("jrwest:HZ|尼崎" to KansaiWave3JRLevel(UNDERGROUND, 0)))
        val problems = splitLevels.problems()
        assertTrue(KansaiWave3JRWiringProblem.ThroughBroken("jrwest:HZ>jrwest:G@尼崎") in problems)
        assertTrue(KansaiWave3JRWiringProblem.NotAlike("jrwest:HZ|尼崎") in problems)
    }

    @Test
    fun theTakarazukaLineOnTheKyotoKobeLinesTrack() {
        val shared = KansaiWave3JRSharedTrack.takarazukaOnKyotoKobe
        assertEquals(listOf("尼崎"), shared.corridor.junctionStops)
        assertEquals(4, shared.corridor.tracks)
        assertEquals(listOf("大阪", "塚本", "尼崎"), shared.corridor.calls)

        // Not wired into SharedCorridorSpec.declared yet.
        val corridorSwift = repository("Sources/GamePresentation/RealLineSharedCorridor.swift")
        assertFalse("wired before its decision", Regex("""line:\s*"jrwest:G"""").containsMatchIn(corridorSwift))

        // Decision 1435: four tracks from Osaka to Amagasaki, two beyond.
        val section = linesTable["jrwest:G"]
        assertNotNull(section)
        val tracks = section!!.trackSections
        assertNotNull(tracks)
        assertEquals(listOf("JR-G47", "JR-G49"), tracks!!.map { it.from })
        assertEquals(listOf("JR-G49", "JR-G69"), tracks.map { it.to })
        assertEquals(listOf(4, 2), tracks.map { it.tracks })
        val codes = KansaiWave3JRWiringSpec.takarazuka.stations.map { it.code }
        val fromIdx = codes.indexOf(tracks[0].from)
        val toIdx = codes.indexOf(tracks[0].to)
        assertTrue(fromIdx >= 0 && toIdx >= fromIdx)
        val calls = codes.subList(fromIdx, toIdx + 1).mapNotNull { code ->
            KansaiWave3JRWiringSpec.takarazuka.stations.firstOrNull { it.code == code }?.zhKey
        }
        assertEquals(shared.calls, calls)
        assertEquals(tracks[0].tracks, shared.tracks)

        // The Kyoto-Kobe Line's stops there, one after another.
        val aStops = packLines["jrwest:A"]!!.stations.map { it.name }
        val start = aStops.indexOf("大阪")
        assertTrue(start >= 0)
        assertEquals(shared.calls, aStops.subList(start, start + 3))

        val base = checker()
        val brokenCalls = base.copy(sharedTracks = listOf(base.sharedTracks[0].copy(calls = listOf("大阪", "尼崎"))))
        assertTrue(KansaiWave3JRWiringProblem.SharedTrackBroken("jrwest:G on jrwest:A") in brokenCalls.problems())

        val brokenHost = base.copy(onSaleStops = base.onSaleStops + ("jrwest:A" to listOf("大阪", "尼崎")))
        assertTrue(KansaiWave3JRWiringProblem.SharedTrackBroken("jrwest:G on jrwest:A") in brokenHost.problems())
    }

    @Test
    fun prerequisites() {
        val needs = KansaiWave3JRPrerequisite.wave3JR.associateBy { it.line }
        assertEquals(listOf("jrwest:O"), needs["jrwest:H"]?.joinsOnSale)
        assertEquals(listOf("jrwest:O", "jrwest:A"), needs["jrwest:HZ"]?.joinsOnSale)
        assertEquals(listOf("jrwest:A", "jrwest:O", "jrwest:HRK"), needs["jrwest:G"]?.joinsOnSale)
        assertEquals("jrwest:A", needs["jrwest:G"]?.runsOn)
        assertEquals(listOf("jrwest:H", "jrwest:G"), needs["jrwest:HZ"]?.runsThroughOnto)

        // Every line it needs is on sale.
        for (need in KansaiWave3JRPrerequisite.wave3JR) {
            for (id in need.joinsOnSale + listOfNotNull(need.runsOn)) {
                assertNotNull("${need.line} needs $id", contract.game.lines[id])
            }
        }

        val base = checker()
        val missingJoinNeed = base.copy(
            prerequisites = base.prerequisites.mapIndexed { idx, p -> if (idx == 0) p.copy(joinsOnSale = emptyList()) else p },
        )
        assertTrue(KansaiWave3JRWiringProblem.PrerequisiteBroken("jrwest:H") in missingJoinNeed.problems())

        val wrongEnd = base.copy(
            prerequisites = base.prerequisites.mapIndexed { idx, p -> if (idx == 2) p.copy(to = "新三田") else p },
        )
        assertTrue(KansaiWave3JRWiringProblem.PrerequisiteBroken("jrwest:G") in wrongEnd.problems())

        val missingThroughNeed = base.copy(
            prerequisites = base.prerequisites.mapIndexed { idx, p -> if (idx == 1) p.copy(runsThroughOnto = listOf("jrwest:H")) else p },
        )
        assertTrue(KansaiWave3JRWiringProblem.PrerequisiteBroken("jrwest:HZ") in missingThroughNeed.problems())
    }

    @Test
    fun boundariesCoverTheContractsSeparateGroups() {
        val own = KansaiWave3JRWiringSpec.lines.flatMap { line -> line.stations.map { it.canonicalStationKey } }.toSet()
        val touching = contract.separate.filter { group -> group.any { it in own } }
        assertEquals(KansaiWave3JRStationBoundary.contractSeparateGroups, touching)

        val pairs = KansaiWave3JRStationBoundary.wave3JR.map { setOf(it.ours, it.theirs) }.toSet()
        for (group in KansaiWave3JRStationBoundary.separateGroups) {
            for (ours in group) {
                val isNewJR = ours in own && KansaiWave3JRWiringSpec.lines.any { line ->
                    line.stations.any { it.canonicalStationKey == ours && it.status == NEW }
                }
                if (!isNewJR) continue
                for (theirs in group) {
                    if (theirs == ours) continue
                    assertTrue("$ours / $theirs", setOf(ours, theirs) in pairs)
                }
            }
        }
        for (name in listOf("北新地≠阪急大阪梅田", "北新地≠西梅田", "海老江≠野田阪神", "JR寶塚≠阪急寶塚", "JR塚口≠阪急塚口")) {
            assertTrue(name, KansaiWave3JRStationBoundary.wave3JR.any { it.name == name })
        }
    }

    @Test
    fun boundaryDistancesAreTheRepositorysCoordinates() {
        for (boundary in KansaiWave3JRStationBoundary.wave3JR) {
            val ours = coordinate(boundary.ourRow)
            val theirs = coordinate(boundary.theirRow)
            val candidate = boundary.candidateMetres
            if (candidate != null) {
                assertNotNull(boundary.ourRow, ours)
                assertNotNull(boundary.theirRow, theirs)
                assertEquals(boundary.name, candidate, roundHalfAwayFromZero(metres(ours!!, theirs!!)))
            } else {
                assertTrue("${boundary.name}: measurable", ours == null || theirs == null)
            }
        }
    }

    @Test
    fun everyNearStationIsABoundary() {
        val others = mutableListOf<Pair<String, Coordinate>>()
        for (line in contract.lines) {
            if (line.id in LINE_IDS) continue
            for (row in line.stations) {
                if (row.lat != null && row.lon != null) {
                    others.add(row.canonicalKey to Coordinate(row.lat, row.lon))
                }
            }
        }
        for ((id, line) in packLines) {
            for (station in line.stations) {
                others.add("${KansaiWave3JRKey.system(id)}|${station.name}" to Coordinate(station.lat, station.lon))
            }
        }
        val pairs = KansaiWave3JRStationBoundary.wave3JR.map { setOf(it.ours, it.theirs) }.toSet()
        val reach = KansaiWave3JRWiringSpec.JUNCTION_REACH_METRES.toDouble()
        val near = mutableSetOf<Set<String>>()
        for (line in KansaiWave3JRWiringSpec.lines) {
            for (station in line.stations) {
                val here = coordinate(line.row(station))
                assertNotNull(line.row(station), here)
                for ((body, at) in others) {
                    if (body != station.canonicalStationKey && metres(here!!, at) <= reach) {
                        near.add(setOf(station.canonicalStationKey, body))
                    }
                }
            }
        }
        near.remove(setOf("jrwest|京橋", "keihan|京橋"))
        assertEquals(emptySet<Set<String>>(), near - pairs)
        assertEquals(11, near.size)
    }

    @Test
    fun theCheckerCatchesBoundariesLeftUnsafe() {
        fun replaceSafeguard(
            base: KansaiWave3JRWiringChecker,
            name: String,
            safeguard: KansaiWave3JRStationBoundary.Safeguard,
        ): KansaiWave3JRWiringChecker {
            val idx = base.boundaries.indexOfFirst { it.name == name }
            assertTrue(name, idx >= 0)
            val updated = base.boundaries.toMutableList()
            updated[idx] = updated[idx].copy(safeguard = safeguard)
            return base.copy(boundaries = updated)
        }

        val base = checker()

        // Takarazuka by name alone: one name.
        val takarazuka = replaceSafeguard(base, "JR寶塚≠阪急寶塚", KansaiWave3JRStationBoundary.Safeguard.DistinctNames)
        assertTrue(KansaiWave3JRWiringProblem.UnsafeBoundary("JR寶塚≠阪急寶塚") in takarazuka.problems())

        // Shin-Fukushima said to be out of reach at 298 m.
        val shinFukushima = replaceSafeguard(base, "新福島≠JR福島", KansaiWave3JRStationBoundary.Safeguard.BeyondReach)
        assertTrue(KansaiWave3JRWiringProblem.UnsafeBoundary("新福島≠JR福島") in shinFukushima.problems())

        // Osaka is the Takarazuka Line's end: Hanshin's Osaka-Umeda, 224 m off, is apart only by both being declared.
        val osaka = replaceSafeguard(base, "JR大阪≠阪神大阪梅田", KansaiWave3JRStationBoundary.Safeguard.DistinctNames)
        assertTrue(KansaiWave3JRWiringProblem.UnsafeBoundary("JR大阪≠阪神大阪梅田") in osaka.problems())

        // Kitashinchi undeclared, here and in decision 1381's table.
        val noKitashinchi = base.copy(
            levels = base.levels - "jrwest:HZ|北新地",
            otherWaveLevels = base.otherWaveLevels - "jrwest:HZ|北新地",
        )
        assertTrue(KansaiWave3JRWiringProblem.MissingLevel("jrwest:HZ|北新地") in noKitashinchi.problems())

        // Ebie undeclared and decision 1381's proposal gone.
        val noEbie = base.copy(
            levels = base.levels - "jrwest:HZ|海老江",
            otherWaveLevels = base.otherWaveLevels - "jrwest:HZ|海老江",
        )
        assertTrue(KansaiWave3JRWiringProblem.MissingLevel("jrwest:HZ|海老江") in noEbie.problems())

        // Two stations a group keeps apart put in one.
        val withExtraGroup = base.copy(separateGroups = base.separateGroups + listOf(listOf("jrwest|尼崎", "jrwest|大阪")))
        assertEquals(emptyList<KansaiWave3JRWiringProblem>(), withExtraGroup.problems())
        val mergedGroup = withExtraGroup.copy(
            joins = withExtraGroup.joins.mapIndexed { idx, join ->
                if (idx == 1) join.copy(members = join.members + "jrwest:G|JR-G47") else join
            },
        )
        assertTrue(KansaiWave3JRWiringProblem.Merged("jrwest|尼崎", "jrwest|大阪") in mergedGroup.problems())
    }

    @Test
    fun theGakkentoshiLinesSingleTrack() {
        val single = KansaiWave3JRSingleTrackContract.gakkentoshi
        val stops = KansaiWave3JRWiringSpec.gakkentoshi.stops
        assertEquals(emptyList<KansaiWave3JRTrackProfile.Issue>(), single.profile.issues(stops))
        val legs = single.profile.legs(stops)
        assertNotNull(legs)
        assertEquals(List(8) { 1 } + List(15) { 2 }, legs)
        assertNull(single.profile.uniformTracks)
        assertEquals(listOf("松井山手"), single.profile.cuts(stops).map { it.name })
        assertEquals(listOf("祝園", "JR三山木", "京田邊", "大住", "松井山手"), single.passingStations(stops))
        val blocks = single.blocks(stops)
        assertEquals(listOf(0, 2, 4, 6, 7), blocks.map { it.from })
        assertEquals(listOf(2, 4, 6, 7, 8), blocks.map { it.to })
        assertEquals(listOf(true, false, false, false, false), blocks.map { it.deadEnd })

        // Not wired into RealLineTrackProfile.declared yet.
        val profileSwift = repository("Sources/GamePresentation/RealLineTrackProfile.swift")
        assertFalse(Regex(""""jrwest:H"""").containsMatchIn(profileSwift))

        // Decision 1435's sections, by code.
        val section = linesTable["jrwest:H"]
        assertNotNull(section)
        val codes = KansaiWave3JRWiringSpec.gakkentoshi.stations.associate { it.code to it.zhKey }
        val tracks = section!!.trackSections
        assertNotNull(tracks)
        assertEquals(single.profile.segments.map { it.from }, tracks!!.map { codes[it.from] })
        assertEquals(single.profile.segments.map { it.to }, tracks.map { codes[it.to] })
        assertEquals(single.profile.segments.map { it.tracks }, tracks.map { it.tracks })
        assertTrue(section.track.singleTrack)
        assertNotEquals(1, single.profile.uniformTracks)
    }

    @Test
    fun theSingleStretchsLeastHeadway() {
        val stagedLines = parseStaged(repository("tools/kansai-map/staged/wave3b/jrwest/jrwest.json"))
        val line = stagedLines.firstOrNull { it.id == "H" }
        assertNotNull(line)
        assertTrue(line!!.singleTrack)
        val stops = KansaiWave3JRWiringSpec.gakkentoshi.stops
        val runs = line.segRuns
        val dwell = line.dwellSec.firstOrNull()
        assertNotNull(dwell)
        assertTrue(line.dwellSec.all { it == dwell })
        val single = KansaiWave3JRSingleTrackContract.gakkentoshi
        val least = single.leastHeadway(stops = stops, runs = runs, dwell = dwell!!, turn = dwell)
        assertEquals(690L, least)
        assertTrue(least!! > line.peakHeadwaySec)
        assertTrue(least <= line.offpeakHeadwaySec)
        assertNull(single.leastHeadway(stops = stops, runs = runs.dropLast(1), dwell = dwell, turn = dwell))
    }

    @Test
    fun theCheckerCatchesSingleTrackMistakes() {
        val base = checker()

        // Laid double all the way.
        val allDouble = base.copy(
            singleTrack = base.singleTrack.copy(
                profile = KansaiWave3JRTrackProfile.uniform("jrwest:H", "木津", "京橋", tracks = 2),
            ),
        )
        val doubleProblems = allDouble.problems()
        assertTrue(KansaiWave3JRWiringProblem.DoubleOnSingle("木津-西木津") in doubleProblems)
        assertTrue(KansaiWave3JRWiringProblem.DoubleOnSingle("大住-松井山手") in doubleProblems)
        assertTrue(KansaiWave3JRWiringProblem.DoubleOnSingle("松井山手") in doubleProblems)

        // Single all the way, as the old flag would lay it.
        val allSingle = base.copy(
            singleTrack = base.singleTrack.copy(
                profile = KansaiWave3JRTrackProfile.uniform("jrwest:H", "木津", "京橋", tracks = 1),
            ),
        )
        val singleProblems = allSingle.problems()
        assertTrue(KansaiWave3JRWiringProblem.SingleOnDouble("松井山手-長尾") in singleProblems)
        assertTrue(KansaiWave3JRWiringProblem.SingleOnDouble("鴫野-京橋") in singleProblems)

        // The double track cut short at Kyotanabe.
        val earlyCut = base.copy(
            singleTrack = base.singleTrack.copy(
                profile = KansaiWave3JRTrackProfile(
                    lines = listOf("jrwest:H"),
                    segments = listOf(
                        KansaiWave3JRTrackSegmentSpec(from = "木津", to = "京田邊", tracks = 1),
                        KansaiWave3JRTrackSegmentSpec(from = "京田邊", to = "京橋", tracks = 2),
                    ),
                ),
            ),
        )
        val cutProblems = earlyCut.problems()
        assertTrue(KansaiWave3JRWiringProblem.DoubleOnSingle("京田邊-大住") in cutProblems)
        assertTrue(KansaiWave3JRWiringProblem.DoubleOnSingle("大住-松井山手") in cutProblems)
        assertTrue(KansaiWave3JRWiringProblem.DoubleOnSingle("松井山手") in cutProblems)

        // No loop anywhere on the single stretch.
        val noLoops = base.copy(
            singleTrack = base.singleTrack.copy(
                stationTracks = base.singleTrack.stationTracks.mapValues { 1 },
            ),
        )
        assertTrue(KansaiWave3JRWiringProblem.NoPassingStation("jrwest:H") in noLoops.problems())

        // A loop claimed on the double stretch.
        val loopOnDouble = base.copy(
            singleTrack = base.singleTrack.copy(
                stationTracks = base.singleTrack.stationTracks + ("長尾" to 2),
            ),
        )
        assertTrue(KansaiWave3JRWiringProblem.SingleOnDouble("長尾") in loopOnDouble.problems())
    }

    @Test
    fun everyRiskyStationHasAReading() {
        val table = KansaiWave3JRPronunciationOverrides.japanese
        val entries = KansaiWave3JRPronunciationOverrides.entries
        assertEquals(51, entries.size)
        assertEquals(30, entries.count { it.risk == HIGH })
        assertEquals(21, entries.count { it.risk == MEDIUM })
        assertEquals(62, table.size)
        for ((name, reading) in table) {
            assertTrue(name, KansaiWave3JRPronunciationOverrides.isHiragana(reading))
            assertNull("$name reads as another key", table[reading])
        }
        val pending = contract.pronunciationPending.toSet()
        val recorded = contract.game.audioKeys.toSet()
        for (line in contract.lines) {
            if (line.id !in LINE_IDS) continue
            for (row in line.stations) {
                if (row.risk == "低") {
                    assertNull(row.code, table[row.stationKey])
                } else {
                    assertEquals(row.code, row.writtenTextJa, table[row.stationKey])
                    assertEquals(row.code, row.writtenTextJa, table[row.ja])
                    assertTrue(row.code, row.stationKey in pending || row.stationKey in recorded)
                }
            }
        }
        assertTrue("塚本" in recorded)
        val watched = mapOf(
            "放出" to "はなてん",
            "四條畷" to "しじょうなわて",
            "四条畷" to "しじょうなわて",
            "同志社前" to "どうししゃまえ",
            "住道" to "すみのどう",
            "鴻池新田" to "こうのいけしんでん",
            "海老江" to "えびえ",
            "加島" to "かしま",
            "北伊丹" to "きたいたみ",
            "道場" to "どうじょう",
            "祝園" to "ほうその",
            "御幣島" to "みてじま",
            "生瀨" to "なまぜ",
            "生瀬" to "なまぜ",
            "三田" to "さんだ",
            "德庵" to "とくあん",
            "徳庵" to "とくあん",
        )
        for ((name, reading) in watched) {
            assertEquals(name, reading, table[name])
        }
        for (name in KansaiWave3JRPronunciationOverrides.watched) {
            assertNotNull(name, table[name])
        }
    }

    @Test
    fun readingsAgreeWithTheAnnouncerAndTheOtherWaves() {
        val announcerJa = parseCabAnnouncerJapanese(repository("Sources/GamePresentation/CabAnnouncerPronunciation.swift"))
        val others = parseOtherWavesJapanese()
        val shared = mutableListOf<String>()
        for (line in KansaiWave3JRWiringSpec.lines) {
            for (station in line.stations) {
                for (name in listOf(station.zhKey, station.jaName)) {
                    val spoken = announcerJa[name.trim()] ?: name.trim()
                    assertEquals("${line.row(station)} is read already", name, spoken)
                    if (station.ttsRisk != LOW) {
                        others[name]?.let { other ->
                            assertEquals(name, station.writtenTextJa, other)
                            shared.add(name)
                        }
                    }
                }
            }
        }
        assertEquals(setOf("塚口", "寶塚", "宝塚"), shared.toSet())

        val otherConflict = KansaiWave3JRWiringChecker(
            otherReadings = KansaiWave3JRPronunciationOverrides.otherWavesJapanese + ("塚口" to "つかくち"),
        )
        assertTrue(KansaiWave3JRWiringProblem.ReadingConflict("塚口") in otherConflict.problems())

        val base = KansaiWave3JRWiringChecker()
        val mutatedLines = base.lines.toMutableList()
        val gStations = mutatedLines[2].stations.toMutableList()
        gStations[3] = gStations[3].copy(ttsRisk = MEDIUM)
        gStations.add(KansaiWave3JRStation("JR-G99", "塚口", "塚口", "Tsukaguchi", "つかぐち", HIGH, "jrwest|塚口", EXISTING))
        mutatedLines[2] = mutatedLines[2].copy(stations = gStations)
        assertTrue(KansaiWave3JRWiringProblem.ReadingConflict("塚口") in base.copy(lines = mutatedLines).problems())
    }

    // endregion

    // region Part 2: Direct Swift source parity & exhaustive rule destruction

    private val jrSwift by lazy { repository("Sources/GamePresentation/KansaiWave3JRWiringSpec.swift") }
    private val iosTestsSwift by lazy { repository("Tests/GamePresentationStandaloneTests/KansaiWave3JRWiringTests.swift") }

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
        name.replace(Regex("([a-z0-9])([A-Z])"), "$1_$2").replace('-', '_').uppercase(Locale.ROOT)

    @Test
    fun everyIosWiringTestIsHereByItsName() {
        val ios = all("""func test(\w+)\(""", iosTestsSwift).map { (name) -> name.lowercase(Locale.ROOT) }
        val here = javaClass.methods
            .filter { it.isAnnotationPresent(Test::class.java) }
            .map { it.name.lowercase(Locale.ROOT) }
            .toSet()
        assertEquals(23, ios.size)
        assertEquals(emptyList<String>(), ios.filter { it !in here })
    }

    @Test
    fun allEnumsStructsProblemsAndCheckerFieldsMatchSwift() {
        fun parseStringEnum(name: String): List<Pair<String, String>> {
            val block = Regex("""(?ms)^enum $name: String,.*?^}""").find(jrSwift)!!.value
            return all("""(?m)^ {4}case (\w+)(?: = "([^"]+)")?$""", block)
                .map { (caseName, raw) -> upper(caseName) to raw.ifEmpty { caseName } }
        }
        assertEquals(parseStringEnum("KansaiWave3JRTTSRisk"), KansaiWave3JRTTSRisk.entries.map { it.name to it.rawValue })
        assertEquals(parseStringEnum("KansaiWave3JRStationStatus"), KansaiWave3JRStationStatus.entries.map { it.name to it.rawValue })

        // Problem cases (21)
        val problemBlock = Regex("""(?ms)^enum KansaiWave3JRWiringProblem:.*?^}""").find(jrSwift)!!.value
        val iosProblems = all("""(?m)^ {4}case (\w+)\(""", problemBlock)
            .map { (name) -> name.replaceFirstChar { it.uppercase(Locale.ROOT) } }
        val kotlinProblems = KansaiWave3JRWiringProblem::class.java.declaredClasses
            .filter { KansaiWave3JRWiringProblem::class.java.isAssignableFrom(it) }
            .map { it.simpleName }
            .toSet()
        assertEquals(21, iosProblems.size)
        assertEquals(iosProblems.toSet(), kotlinProblems)

        // Safeguard cases (4)
        val safeguardBlock = Regex("""(?ms)^ {4}enum Safeguard:.*?^ {4}}""").find(jrSwift)!!.value
        val iosSafeguards = all("""(?m)^ {8}case (\w+)""", safeguardBlock)
            .map { (name) -> name.replaceFirstChar { it.uppercase(Locale.ROOT) } }
        val kotlinSafeguards = KansaiWave3JRStationBoundary.Safeguard::class.java.declaredClasses
            .filter { KansaiWave3JRStationBoundary.Safeguard::class.java.isAssignableFrom(it) }
            .map { it.simpleName }
            .toSet()
        assertEquals(4, iosSafeguards.size)
        assertEquals(iosSafeguards.toSet(), kotlinSafeguards)

        // All 11 top-level Swift structs + nested PronunciationOverrides.Entry match stored fields in order.
        val structs = all("""(?ms)^struct (\w+):[^{]*\{(.*?)^}""", jrSwift)
        assertEquals(11, structs.size)
        for ((name, body) in structs) {
            val swiftFields = all("""(?m)^ {4}var (\w+): [^{\n]+$""", body).map { it[0] }
            val kotlinFields = Class.forName("${javaClass.packageName}.$name").declaredFields
                .filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }
                .map { it.name }
            assertEquals(name, swiftFields, kotlinFields)
        }

        val entryBody = Regex("""(?ms)^ {4}struct Entry:[^{]*\{(.*?)^ {4}}""").find(jrSwift)!!.groupValues[1]
        val entrySwiftFields = all("""(?m)^ {8}var (\w+): [^{\n]+$""", entryBody).map { it[0] }
        val entryKotlinFields = KansaiWave3JRPronunciationOverrides.Entry::class.java.declaredFields
            .filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }
            .map { it.name }
        assertEquals("Entry", entrySwiftFields, entryKotlinFields)
    }

    @Test
    fun allTablesConstantsAndReadingsMatchSwiftSourceRowByRow() {
        // 1. Parse the 3 lines & 56 stations directly from Swift.
        val lineDecls = Regex(
            """static let (\w+) = KansaiWave3JRLine\(\s*id: "([^"]+)", zhName: "([^"]+)", jaName: "([^"]+)", enName: "([^"]+)", stations: \[(.*?)\n {8}\]""",
            setOf(RegexOption.DOT_MATCHES_ALL),
        ).findAll(jrSwift).toList()
        assertEquals(3, lineDecls.size)
        val parsedLines = lineDecls.map { m ->
            val stations = Regex(
                """\.init\("([^"]+)", "([^"]+)", "([^"]+)", "([^"]+)", "([^"]+)", \.(\w+), "([^"]+)", \.(\w+)\)""",
            ).findAll(m.groupValues[6]).map { row ->
                KansaiWave3JRStation(
                    code = row.groupValues[1],
                    zhKey = row.groupValues[2],
                    jaName = row.groupValues[3],
                    enName = row.groupValues[4],
                    hiraganaReading = row.groupValues[5],
                    ttsRisk = KansaiWave3JRTTSRisk.valueOf(upper(row.groupValues[6])),
                    canonicalStationKey = row.groupValues[7],
                    status = KansaiWave3JRStationStatus.valueOf(upper(row.groupValues[8])),
                )
            }.toList()
            KansaiWave3JRLine(
                id = m.groupValues[2],
                zhName = m.groupValues[3],
                jaName = m.groupValues[4],
                enName = m.groupValues[5],
                stations = stations,
            )
        }
        assertEquals(parsedLines, KansaiWave3JRWiringSpec.lines)

        // 2. Constants
        assertEquals(
            Regex("""static let expectedRows = (\d+)""").find(jrSwift)!!.groupValues[1].toInt(),
            KansaiWave3JRWiringSpec.EXPECTED_ROWS,
        )
        assertEquals(
            Regex("""static let expectedNewStations = (\d+)""").find(jrSwift)!!.groupValues[1].toInt(),
            KansaiWave3JRWiringSpec.EXPECTED_NEW_STATIONS,
        )
        val newByLineBlock = Regex("""static let expectedNewByLine = \[([^\]]+)]""").find(jrSwift)!!.groupValues[1]
        val swiftNewByLine = Regex(""""([^"]+)": (\d+)""").findAll(newByLineBlock).associate { it.groupValues[1] to it.groupValues[2].toInt() }
        assertEquals(swiftNewByLine, KansaiWave3JRWiringSpec.expectedNewByLine)

        val joinedOnSaleBlock = Regex("""static let joinedLinesOnSale = \[([^\]]+)]""").find(jrSwift)!!.groupValues[1]
        assertEquals(
            Regex(""""([^"]+)"""").findAll(joinedOnSaleBlock).map { it.groupValues[1] }.toList(),
            KansaiWave3JRWiringSpec.joinedLinesOnSale,
        )

        // 3. Joins
        val joinBlock = extractBlock(jrSwift, "static let wave3JR: [KansaiWave3JRJoin] = [")
        val swiftJoins = Regex("""\.init\(canonicalStationKey: "([^"]+)", members: \[([^\]]+)]\)""").findAll(joinBlock).map { m ->
            KansaiWave3JRJoin(
                canonicalStationKey = m.groupValues[1],
                members = Regex(""""([^"]+)"""").findAll(m.groupValues[2]).map { it.groupValues[1] }.toList(),
            )
        }.toList()
        assertEquals(swiftJoins, KansaiWave3JRJoin.wave3JR)

        // 4. Levels, undeclared, alike, orders
        assertEquals(
            parseLevelMapFromBlock(extractBlock(jrSwift, "static let contracted: [String: KansaiWave3JRLevel] = [")),
            KansaiWave3JRTrackLevels.contracted,
        )
        assertEquals(
            parseLevelMapFromBlock(extractBlock(jrSwift, "static let neighbours: [String: KansaiWave3JRLevel] = [")),
            KansaiWave3JRTrackLevels.neighbours,
        )
        assertEquals(
            parseLevelMapFromBlock(extractBlock(jrSwift, "static let proposed: [String: KansaiWave3JRLevel] = [")),
            KansaiWave3JRTrackLevels.proposed,
        )
        assertEquals(
            parseStringListFromBlock(extractBlock(jrSwift, "static let undeclared: [String] = [")),
            KansaiWave3JRTrackLevels.undeclared,
        )
        val alikeBlock = extractBlock(jrSwift, "static let alike: [[String]] = [")
        val swiftAlike = Regex("""\[([^\]]+)]""").findAll(alikeBlock).map { m ->
            Regex(""""([^"]+)"""").findAll(m.groupValues[1]).map { it.groupValues[1] }.toList()
        }.toList()
        assertEquals(swiftAlike, KansaiWave3JRTrackLevels.alike)

        val ordersBlock = extractBlock(jrSwift, "static let orders: [KansaiWave3JRLevelOrder] = [")
        val swiftOrders = Regex("""\.init\(station: "([^"]+)", lower: "([^"]+)", upper: "([^"]+)"\)""").findAll(ordersBlock).map { m ->
            KansaiWave3JRLevelOrder(station = m.groupValues[1], lower = m.groupValues[2], upper = m.groupValues[3])
        }.toList()
        assertEquals(swiftOrders, KansaiWave3JRTrackLevels.orders)

        // 5. Through runs
        val throughBlock = extractBlock(jrSwift, "static let wave3JR: [KansaiWave3JRThroughRun] = [")
        val swiftThrough = Regex(
            """\.init\(from: "([^"]+)", onto: "([^"]+)", at: "([^"]+)", sharedKey: "([^"]+)", onwardTo: "([^"]+)"\)""",
        ).findAll(throughBlock).map { m ->
            KansaiWave3JRThroughRun(
                from = m.groupValues[1],
                onto = m.groupValues[2],
                at = m.groupValues[3],
                sharedKey = m.groupValues[4],
                onwardTo = m.groupValues[5],
            )
        }.toList()
        assertEquals(swiftThrough, KansaiWave3JRThroughRun.wave3JR)

        // 6. Shared track
        val sharedMatch = Regex(
            """static let takarazukaOnKyotoKobe = KansaiWave3JRSharedTrack\(\s*line: "([^"]+)", host: "([^"]+)", calls: \[([^\]]+)], tracks: (\d+)""",
        ).find(jrSwift)!!
        assertEquals(
            KansaiWave3JRSharedTrack(
                line = sharedMatch.groupValues[1],
                host = sharedMatch.groupValues[2],
                calls = Regex(""""([^"]+)"""").findAll(sharedMatch.groupValues[3]).map { it.groupValues[1] }.toList(),
                tracks = sharedMatch.groupValues[4].toInt(),
            ),
            KansaiWave3JRSharedTrack.takarazukaOnKyotoKobe,
        )

        // 7. Prerequisites
        val prereqBlock = extractBlock(jrSwift, "static let wave3JR: [KansaiWave3JRPrerequisite] = [")
        val swiftPrereqs = Regex(
            """\.init\(line: "([^"]+)", from: "([^"]+)", to: "([^"]+)", joinsOnSale: \[([^\]]*)], runsOn: (nil|"[^"]+"),\s*runsThroughOnto: \[([^\]]*)]\)""",
        ).findAll(prereqBlock).map { m ->
            KansaiWave3JRPrerequisite(
                line = m.groupValues[1],
                from = m.groupValues[2],
                to = m.groupValues[3],
                joinsOnSale = Regex(""""([^"]+)"""").findAll(m.groupValues[4]).map { it.groupValues[1] }.toList(),
                runsOn = m.groupValues[5].takeIf { it != "nil" }?.removeSurrounding("\""),
                runsThroughOnto = Regex(""""([^"]+)"""").findAll(m.groupValues[6]).map { it.groupValues[1] }.toList(),
            )
        }.toList()
        assertEquals(swiftPrereqs, KansaiWave3JRPrerequisite.wave3JR)

        // 8. Single track contract
        val stBlock = jrSwift.substringAfter("static let gakkentoshi = KansaiWave3JRSingleTrackContract(").substringBefore("\n    )\n")
        val swiftSegments = Regex("""TrackSegmentSpec\(from: "([^"]+)", to: "([^"]+)", tracks: (\d+)\)""").findAll(stBlock).map { m ->
            KansaiWave3JRTrackSegmentSpec(from = m.groupValues[1], to = m.groupValues[2], tracks = m.groupValues[3].toInt())
        }.toList()
        assertEquals(swiftSegments, KansaiWave3JRSingleTrackContract.gakkentoshi.profile.segments)
        val swiftStationTracks = Regex(""""([^"]+)": (\d+)""").findAll(
            stBlock.substringAfter("stationTracks: [").substringBefore("],"),
        ).associate { it.groupValues[1] to it.groupValues[2].toInt() }
        assertEquals(swiftStationTracks, KansaiWave3JRSingleTrackContract.gakkentoshi.stationTracks)
        assertEquals(
            Regex("""cut: "([^"]+)"""").find(stBlock)!!.groupValues[1],
            KansaiWave3JRSingleTrackContract.gakkentoshi.cut,
        )

        // 9. Watched readings
        val watchedRaw = Regex("""static let watched = \[([^\]]+)]""").find(jrSwift)!!.groupValues[1]
        assertEquals(
            Regex(""""([^"]+)"""").findAll(watchedRaw).map { it.groupValues[1] }.toList(),
            KansaiWave3JRPronunciationOverrides.watched,
        )

        // 10. Boundaries (9 umeda + 10 others = 19) & separate groups (4 contract + 5 written = 9)
        fun parseBoundaries(anchor: String): List<KansaiWave3JRStationBoundary> {
            val block = extractBlock(jrSwift, anchor)
            return Regex(
                """\.init\(\s*name: "([^"]+)", ours: "([^"]+)", theirs: "([^"]+)",\s*ourRow: "([^"]+)", theirRow: "([^"]+)", candidateMetres: (nil|\d+),\s*safeguard: ([^\n]+)\s*\)""",
            ).findAll(block).map { m ->
                val sgText = m.groupValues[7].trim()
                val sg = when {
                    sgText.startsWith(".declaredLevels(") -> {
                        val sm = Regex("""ours: "([^"]+)", theirs: "([^"]+)"""").find(sgText)!!
                        KansaiWave3JRStationBoundary.Safeguard.DeclaredLevels(sm.groupValues[1], sm.groupValues[2])
                    }
                    sgText.startsWith(".bothUndeclared(") -> {
                        val sm = Regex("""ours: "([^"]+)", theirs: "([^"]+)"""").find(sgText)!!
                        KansaiWave3JRStationBoundary.Safeguard.BothUndeclared(sm.groupValues[1], sm.groupValues[2])
                    }
                    sgText == ".beyondReach" -> KansaiWave3JRStationBoundary.Safeguard.BeyondReach
                    sgText == ".distinctNames" -> KansaiWave3JRStationBoundary.Safeguard.DistinctNames
                    else -> error("Unexpected safeguard: $sgText")
                }
                KansaiWave3JRStationBoundary(
                    name = m.groupValues[1],
                    ours = m.groupValues[2],
                    theirs = m.groupValues[3],
                    ourRow = m.groupValues[4],
                    theirRow = m.groupValues[5],
                    candidateMetres = m.groupValues[6].takeIf { it != "nil" }?.toInt(),
                    safeguard = sg,
                )
            }.toList()
        }
        assertEquals(parseBoundaries("static let umeda: [KansaiWave3JRStationBoundary] = ["), KansaiWave3JRStationBoundary.umeda)
        assertEquals(parseBoundaries("static let others: [KansaiWave3JRStationBoundary] = ["), KansaiWave3JRStationBoundary.others)

        fun parseGroups(anchor: String): List<List<String>> =
            Regex("""\[([^\]]+)]""").findAll(extractBlock(jrSwift, anchor)).map { m ->
                Regex(""""([^"]+)"""").findAll(m.groupValues[1]).map { it.groupValues[1] }.toList()
            }.toList()
        assertEquals(
            parseGroups("static let contractSeparateGroups: [[String]] = ["),
            KansaiWave3JRStationBoundary.contractSeparateGroups,
        )
        assertEquals(
            parseGroups("static let writtenSeparateGroups: [[String]] = ["),
            KansaiWave3JRStationBoundary.writtenSeparateGroups,
        )
    }

    @Test
    fun referencedTablesMatchLiveAdjacentSwiftSpecs() {
        // RealTrackLevel.declared
        val liveExisting = parseRealTrackLevelDeclared(repository("Sources/GamePresentation/RealLineSharedCorridor.swift"))
        assertEquals(liveExisting, KansaiWave3JRTrackLevels.existing)

        // Wave 3A + 3B declared levels & undeclared / surveyFirst
        val w3a = repository("Sources/GamePresentation/KansaiWave3AWiringSpec.swift")
        val w3b = repository("Sources/GamePresentation/KansaiWave3BWiringSpec.swift")
        val liveOtherWaves = LinkedHashMap<String, KansaiWave3JRLevel>()
        val w3aDeclared = parseLevelMapFromBlock(extractBlock(w3a, "static let declared: [String: KansaiWave3ALevel] = ["))
        liveOtherWaves.putAll(w3aDeclared)
        val w3bDeclared = LinkedHashMap<String, KansaiWave3JRLevel>().apply {
            putAll(parseLevelMapFromBlock(extractBlock(w3b, "static let contracted: [String: KansaiWave3BLevel] = [")))
            for ((k, v) in parseLevelMapFromBlock(extractBlock(w3b, "static let neighbours: [String: KansaiWave3BLevel] = ["))) {
                putIfAbsent(k, v)
            }
            for ((k, v) in parseLevelMapFromBlock(extractBlock(w3b, "static let proposed: [String: KansaiWave3BLevel] = ["))) {
                putIfAbsent(k, v)
            }
        }
        for ((k, v) in w3bDeclared) {
            val earlier = liveOtherWaves[k]
            if (earlier != null && earlier != v) continue
            liveOtherWaves[k] = v
        }
        assertEquals(liveOtherWaves, KansaiWave3JRTrackLevels.otherWaves)

        val liveOtherUndeclared =
            parseStringListFromBlock(extractBlock(w3a, "static let undeclared: [String] = [")) +
                parseStringListFromBlock(extractBlock(w3b, "static let undeclared: [String] = [")) +
                parseStringListFromBlock(extractBlock(w3b, "static let surveyFirst: [String] = ["))
        assertEquals(liveOtherUndeclared, KansaiWave3JRTrackLevels.otherWavesUndeclared)

        // Wave 3A + 3B readings
        assertEquals(parseOtherWavesJapanese(), KansaiWave3JRPronunciationOverrides.otherWavesJapanese)

        // junctionReachMetres
        val reach = Regex("""static let junctionReachMetres = (\d+)""").find(w3b)!!.groupValues[1].toInt()
        assertEquals(reach, KansaiWave3JRWiringSpec.JUNCTION_REACH_METRES)

        // RailGauge millimetres
        val gaugeSwift = repository("Sources/GameCore/Railway/TrackGauge.swift")
        val gaugeBlock = Regex("""(?ms)public enum RailGauge: Int,.*?^}""").find(gaugeSwift)!!.value
        val swiftGauges = all("""(?m)^ {4}case (\w+) = ([\d_]+)$""", gaugeBlock)
            .map { (name, raw) -> upper(name) to raw.replace("_", "").toInt() }
        assertEquals(swiftGauges, KansaiWave3JRRailGauge.entries.map { it.name to it.millimetres })
    }

    @Test
    fun swiftSourceDigestIsTheOnePorted() {
        assertEquals(
            "KansaiWave3JRWiringSpec.swift",
            IOS_JR_WIRING_SPEC_DIGEST,
            fnv64(stripSwift(jrSwift)),
        )
    }

    @Test
    fun kotlinSpecFileIsPureAndFloatFree() {
        val code = StringsAndWiringTestSources.source("KansaiWave3JRWiringSpec.kt")
            .replace(Regex("""(?s)/\*.*?\*/"""), "")
            .replace(Regex("//.*"), "")
        assertFalse(Regex("""\b(Double|Float)\b""").containsMatchIn(code))
        assertFalse(Regex("""\b(android|androidx)\.""").containsMatchIn(code))
    }

    @Test
    fun everyCheckerProblemVariantAndRuleBranchIsTriggered() {
        val base = checker()
        val observed = mutableSetOf<Class<out KansaiWave3JRWiringProblem>>()

        fun assertHas(problem: KansaiWave3JRWiringProblem, problems: List<KansaiWave3JRWiringProblem>) {
            assertTrue("expected $problem in $problems", problem in problems)
            observed.add(problem::class.java)
        }

        // 1. rowProblems: DuplicateCode, EmptyField, NotHiragana (including edge long-vowel rules), Merged
        val dupLine = base.lines[0].copy(stations = base.lines[0].stations + base.lines[0].stations[0])
        assertHas(KansaiWave3JRWiringProblem.DuplicateCode("jrwest:H|JR-H18"), base.copy(lines = listOf(dupLine, base.lines[1], base.lines[2])).problems())
        assertHas(KansaiWave3JRWiringProblem.EmptyField("jrwest:H|JR-H18"), updateLineStation(base, 0, 0) { it.copy(enName = "   ") }.problems())
        for (badKana in listOf("", "ーきづ", "きづー", "きーーづ", "キヅ", "木津")) {
            assertFalse(badKana, KansaiWave3JRPronunciationOverrides.isHiragana(badKana))
            assertHas(KansaiWave3JRWiringProblem.NotHiragana("jrwest:H|JR-H18"), updateLineStation(base, 0, 0) { it.copy(hiraganaReading = badKana) }.problems())
        }
        assertTrue(KansaiWave3JRPronunciationOverrides.isHiragana("じぇいあーるみやまき"))
        assertHas(
            KansaiWave3JRWiringProblem.Merged("jrwest|木津", "other|木津"),
            updateLineStation(base, 0, 0) { it.copy(canonicalStationKey = "other|木津") }.problems(),
        )

        // 2. countProblems: total rows, new count, new rows sharing a body, per-line new count
        val twoNewSameBody = updateLineStation(base, 0, 1) { it.copy(canonicalStationKey = "jrwest|木津") }
        assertHas(KansaiWave3JRWiringProblem.CountMismatch("new rows sharing a body"), twoNewSameBody.problems())
        val droppedNew = base.copy(lines = listOf(base.lines[0].copy(stations = base.lines[0].stations.drop(1)), base.lines[1], base.lines[2]))
        val droppedProblems = droppedNew.problems()
        assertHas(KansaiWave3JRWiringProblem.CountMismatch("rows 55"), droppedProblems)
        assertHas(KansaiWave3JRWiringProblem.CountMismatch("new 49"), droppedProblems)
        assertHas(KansaiWave3JRWiringProblem.CountMismatch("jrwest:H"), droppedProblems)

        // 3. joinProblems: operator mismatch, empty ours/theirs, external not on sale, unjoinedRow, shared body missing join
        val noTheirs = base.copy(joins = base.joins.mapIndexed { i, j -> if (i == 0) j.copy(members = listOf("jrwest:H|JR-H41")) else j })
        assertHas(KansaiWave3JRWiringProblem.JoinBroken("jrwest|京橋"), noTheirs.problems())
        val nonOnSale = base.copy(joins = base.joins.mapIndexed { i, j -> if (i == 0) j.copy(members = j.members + "jrwest:R|JR-R01") else j })
        assertHas(KansaiWave3JRWiringProblem.JoinBroken("jrwest:R|JR-R01"), nonOnSale.problems())
        val removedJoin = base.copy(joins = base.joins.drop(1))
        val removedJoinProblems = removedJoin.problems()
        assertHas(KansaiWave3JRWiringProblem.UnjoinedRow("jrwest:H|JR-H41"), removedJoinProblems)
        assertHas(KansaiWave3JRWiringProblem.JoinBroken("jrwest|京橋"), removedJoinProblems)

        // 4. levelProblems: LevelConflict (existing + otherWave), MustStayUndeclared (undeclared + otherWaveUndeclared), UnknownStation, MissingLevel, NotAlike, WrongOrder
        assertHas(
            KansaiWave3JRWiringProblem.LevelConflict("jrwest:G|大阪"),
            base.copy(existingLevels = base.existingLevels + ("jrwest:G|大阪" to KansaiWave3JRLevel(GROUND, 0))).problems(),
        )
        assertHas(
            KansaiWave3JRWiringProblem.LevelConflict("jrwest:HZ|北新地"),
            base.copy(levels = base.levels + ("jrwest:HZ|北新地" to KansaiWave3JRLevel(GROUND, 0))).problems(),
        )
        assertHas(
            KansaiWave3JRWiringProblem.MustStayUndeclared("jrwest:G|寶塚"),
            base.copy(levels = base.levels + ("jrwest:G|寶塚" to KansaiWave3JRLevel(GROUND, 0))).problems(),
        )
        assertHas(
            KansaiWave3JRWiringProblem.MustStayUndeclared("hankyu:HK|淡路"),
            base.copy(levels = base.levels + ("hankyu:HK|淡路" to KansaiWave3JRLevel(GROUND, 0))).problems(),
        )
        assertHas(
            KansaiWave3JRWiringProblem.UnknownStation("jrwest:HZ|不存在"),
            base.copy(levels = base.levels + ("jrwest:HZ|不存在" to KansaiWave3JRLevel(UNDERGROUND, 0))).problems(),
        )
        assertHas(
            KansaiWave3JRWiringProblem.MissingLevel("jrwest:A|尼崎"),
            base.copy(levels = base.levels - "jrwest:A|尼崎").problems(),
        )
        assertHas(
            KansaiWave3JRWiringProblem.MissingLevel("jrwest:HRK|大阪"),
            base.copy(existingLevels = base.existingLevels - "jrwest:HRK|大阪").problems(),
        )
        assertHas(
            KansaiWave3JRWiringProblem.NotAlike("jrwest:H|京橋"),
            base.copy(levels = base.levels + ("jrwest:H|京橋" to KansaiWave3JRLevel(UNDERGROUND, 0))).problems(),
        )
        assertHas(
            KansaiWave3JRWiringProblem.WrongOrder("京橋"),
            base.copy(levels = base.levels + ("jrwest:H|京橋" to KansaiWave3JRLevel(ELEVATED, 0))).problems(),
        )

        // 5. throughProblems: unknown line, non-end, missing at in onto, non-neighbour onward, missing join, level mismatch
        assertHas(
            KansaiWave3JRWiringProblem.ThroughBroken("jrwest:X>jrwest:H@京橋"),
            base.copy(through = listOf(base.through[0].copy(from = "jrwest:X"))).problems(),
        )
        assertHas(
            KansaiWave3JRWiringProblem.ThroughBroken("jrwest:HZ>jrwest:H@木津"),
            base.copy(through = listOf(base.through[0].copy(at = "木津"))).problems(),
        )
        assertHas(
            KansaiWave3JRWiringProblem.ThroughBroken("jrwest:HZ>jrwest:H@京橋"),
            base.copy(through = listOf(base.through[0].copy(sharedKey = "jrwest|不存在"))).problems(),
        )

        // 6. sharedTrackProblems: empty calls, bad tracks=3, missing join for call, level mismatch
        assertHas(
            KansaiWave3JRWiringProblem.SharedTrackBroken("jrwest:G on jrwest:A"),
            base.copy(sharedTracks = listOf(base.sharedTracks[0].copy(calls = emptyList()))).problems(),
        )
        assertHas(
            KansaiWave3JRWiringProblem.SharedTrackBroken("jrwest:G on jrwest:A"),
            base.copy(sharedTracks = listOf(base.sharedTracks[0].copy(tracks = 3))).problems(),
        )
        assertHas(
            KansaiWave3JRWiringProblem.SharedTrackBroken("jrwest:G on jrwest:A 大阪"),
            base.copy(levels = base.levels + ("jrwest:G|大阪" to KansaiWave3JRLevel(GROUND, 0))).problems(),
        )

        // 7. prerequisiteProblems: missing prerequisite, bad runsOn
        assertHas(
            KansaiWave3JRWiringProblem.PrerequisiteBroken("jrwest:H"),
            base.copy(prerequisites = base.prerequisites.drop(1)).problems(),
        )
        assertHas(
            KansaiWave3JRWiringProblem.PrerequisiteBroken("jrwest:G"),
            base.copy(prerequisites = base.prerequisites.mapIndexed { i, p -> if (i == 2) p.copy(runsOn = "jrwest:O") else p }).problems(),
        )

        // 8. boundaryProblems: ours == theirs, missing ourRow, DeclaredLevels sameName, BothUndeclared not in undeclared, BeyondReach near, DistinctNames at end, BothUndeclared at end within reach
        val badBoundaryBase = base.boundaries[0]
        assertHas(
            KansaiWave3JRWiringProblem.Merged("jrwest|北新地", "jrwest|北新地"),
            base.copy(boundaries = listOf(badBoundaryBase.copy(theirs = badBoundaryBase.ours))).problems(),
        )
        assertHas(
            KansaiWave3JRWiringProblem.JoinBroken("jrwest:HZ|JR-X99"),
            base.copy(boundaries = listOf(badBoundaryBase.copy(ourRow = "jrwest:HZ|JR-X99"))).problems(),
        )
        assertHas(
            KansaiWave3JRWiringProblem.UnsafeBoundary("同名稱邊界"),
            base.copy(
                boundaries = listOf(
                    badBoundaryBase.copy(
                        name = "同名稱邊界",
                        theirs = "hanshin|北新地",
                        safeguard = KansaiWave3JRStationBoundary.Safeguard.DeclaredLevels("jrwest:HZ|北新地", "hanshin:HS|大阪梅田"),
                    ),
                ),
            ).problems(),
        )
        assertHas(
            KansaiWave3JRWiringProblem.MustStayUndeclared("jrwest:G|新三田"),
            base.copy(
                boundaries = listOf(
                    badBoundaryBase.copy(
                        safeguard = KansaiWave3JRStationBoundary.Safeguard.BothUndeclared("jrwest:G|新三田", "hankyu:HKTB|寶塚"),
                    ),
                ),
            ).problems(),
        )
        assertHas(
            KansaiWave3JRWiringProblem.UnsafeBoundary("端點未宣告"),
            base.copy(
                boundaries = listOf(
                    KansaiWave3JRStationBoundary(
                        name = "端點未宣告",
                        ours = "jrwest|大阪",
                        theirs = "hanshin|大阪梅田",
                        ourRow = "jrwest:G|JR-G47",
                        theirRow = "hanshin:HS|大阪梅田",
                        candidateMetres = 224,
                        safeguard = KansaiWave3JRStationBoundary.Safeguard.BothUndeclared("jrwest:G|寶塚", "hankyu:HKTB|寶塚"),
                    ),
                ),
            ).problems(),
        )

        // 9. separationProblems: duplicate inside separateGroup
        assertHas(
            KansaiWave3JRWiringProblem.Merged("jrwest|大阪", "jrwest|大阪"),
            base.copy(separateGroups = base.separateGroups + listOf(listOf("jrwest|大阪", "jrwest|大阪"))).problems(),
        )

        // 10. readingProblems: otherReadings conflict, chained reading == key
        assertHas(
            KansaiWave3JRWiringProblem.ReadingConflict("放出"),
            base.copy(otherReadings = base.otherReadings + ("放出" to "ほうしゅつ")).problems(),
        )
        val chained = updateLineStation(base, 0, 21) { it.copy(zhKey = "しぎの", jaName = "しぎの", hiraganaReading = "はなてん") }
        assertHas(KansaiWave3JRWiringProblem.ReadingConflict("鴫野"), chained.problems())

        // 11. singleTrackProblems: DoubleOnSingle, SingleOnDouble, UnknownStation, NoPassingStation (unknown line, bad cut, <2 passing)
        assertHas(
            KansaiWave3JRWiringProblem.DoubleOnSingle("木津-西木津"),
            base.copy(singleTrack = base.singleTrack.copy(profile = KansaiWave3JRTrackProfile.uniform("jrwest:H", "木津", "京橋", 2))).problems(),
        )
        assertHas(
            KansaiWave3JRWiringProblem.SingleOnDouble("松井山手-長尾"),
            base.copy(singleTrack = base.singleTrack.copy(profile = KansaiWave3JRTrackProfile.uniform("jrwest:H", "木津", "京橋", 1))).problems(),
        )
        assertHas(
            KansaiWave3JRWiringProblem.UnknownStation("jrwest:H|假站"),
            base.copy(singleTrack = base.singleTrack.copy(stationTracks = base.singleTrack.stationTracks + ("假站" to 2))).problems(),
        )
        assertHas(
            KansaiWave3JRWiringProblem.NoPassingStation("jrwest:UNKNOWN"),
            base.copy(singleTrack = base.singleTrack.copy(line = "jrwest:UNKNOWN")).problems(),
        )
        assertHas(
            KansaiWave3JRWiringProblem.NoPassingStation("jrwest:H"),
            base.copy(singleTrack = base.singleTrack.copy(cut = "不存在")).problems(),
        )

        // Every single one of the 21 KansaiWave3JRWiringProblem sealed variants was hit!
        val allProblemClasses = KansaiWave3JRWiringProblem::class.java.declaredClasses
            .filter { KansaiWave3JRWiringProblem::class.java.isAssignableFrom(it) }
            .toSet()
        assertEquals(21, allProblemClasses.size)
        assertEquals(allProblemClasses, observed)
    }

    // endregion

    // region Parsers for live Swift sources and JSON files

    private fun extractBlock(text: String, anchor: String): String {
        val start = text.indexOf(anchor)
        check(start >= 0) { "Anchor not found: $anchor" }
        var depth = 0
        var i = start + anchor.length - 1 // points at opening '['
        val contentStart = i + 1
        while (i < text.length) {
            when (text[i]) {
                '[' -> depth += 1
                ']' -> {
                    depth -= 1
                    if (depth == 0) return text.substring(contentStart, i)
                }
            }
            i += 1
        }
        error("Unclosed bracket for anchor: $anchor")
    }

    private fun parseRealTrackLevelDeclared(swift: String): Map<String, KansaiWave3JRLevel> {
        val block = extractBlock(swift, "static let declared: [String: (level: RealTrackLevel, tier: Int)] = [")
        return Regex(""""([^"]+)": \(\.(\w+), (-?\d+)\)""").findAll(block).associateTo(LinkedHashMap()) { m ->
            m.groupValues[1] to KansaiWave3JRLevel(
                KansaiWave3JRTrackLevel.valueOf(upper(m.groupValues[2])),
                m.groupValues[3].toInt(),
            )
        }
    }

    private fun parseLevelMapFromBlock(block: String): Map<String, KansaiWave3JRLevel> =
        Regex(""""([^"]+)": \.init\(\.(\w+), (-?\d+)\)""").findAll(block).associateTo(LinkedHashMap()) { m ->
            m.groupValues[1] to KansaiWave3JRLevel(
                KansaiWave3JRTrackLevel.valueOf(upper(m.groupValues[2])),
                m.groupValues[3].toInt(),
            )
        }

    private fun parseStringListFromBlock(block: String): List<String> =
        Regex(""""([^"]+)"""").findAll(block).map { it.groupValues[1] }.toList()

    private fun tractionFromSwiftCase(caseName: String): KansaiWave3JRTraction = when (caseName) {
        "metroThirdRail" -> KansaiWave3JRTraction.METRO_THIRD_RAIL
        "standardOverhead" -> KansaiWave3JRTraction.STANDARD_OVERHEAD
        "capeOverhead" -> KansaiWave3JRTraction.CAPE_OVERHEAD
        else -> error("Unknown KansaiTraction case: $caseName")
    }

    private fun parseOtherWavesJapanese(): Map<String, String> {
        val w3a = repository("Sources/GamePresentation/KansaiWave3AWiringSpec.swift")
        val w3b = repository("Sources/GamePresentation/KansaiWave3BWiringSpec.swift")

        val seenA = mutableSetOf<String>()
        val tableA = LinkedHashMap<String, String>()
        val rowA = Regex("""\.init\("([^"]+)", "([^"]+)", "([^"]+)", "([^"]+)", "([^"]+)", \.(\w+), "([^"]+)", \.(\w+)\)""")
        for (m in rowA.findAll(w3a)) {
            val zh = m.groupValues[2]
            val ja = m.groupValues[3]
            val kana = m.groupValues[5]
            val risk = m.groupValues[6]
            if (risk != "low" && seenA.add(zh)) {
                for (k in listOf(zh, ja)) if (k != kana) tableA[k] = kana
            }
        }

        val seenB = mutableSetOf<String>()
        val tableB = LinkedHashMap<String, String>()
        val rowB = Regex(
            """\.init\(\s*"([^"]+)",\s*"([^"]+)",\s*"([^"]+)",\s*"([^"]+)",\s*"([^"]+)",\s*\.(\w+),\s*"([^"]+)",\s*\.(\w+)(?:,\s*spoken:\s*"([^"]+)")?\s*\)""",
        )
        for (m in rowB.findAll(w3b)) {
            val zh = m.groupValues[2]
            val ja = m.groupValues[3]
            val kana = m.groupValues[5]
            val risk = m.groupValues[6]
            val spoken = m.groupValues[9].ifEmpty { null }
            if ((risk != "low" || spoken != null) && seenB.add(zh)) {
                val reading = spoken ?: if (risk == "low") ja else kana
                for (k in listOf(zh, ja)) if (k != reading) tableB[k] = reading
            }
        }

        val merged = LinkedHashMap(tableA)
        for ((k, v) in tableB) merged.putIfAbsent(k, v)
        return merged
    }

    private fun parseCabAnnouncerJapanese(announcerText: String): Map<String, String> {
        val q = """"((?:[^"\\]|\\.)*)""""
        val pairPattern = Regex("""$q: $q""")
        val kansaiRows = Regex("""\($q, $q, $q, $q, $q\)""").findAll(
            announcerText.substringAfter("private static let kansai:").substringBefore("\n    ]"),
        ).map { listOf(it.groupValues[1], it.groupValues[2], it.groupValues[3], it.groupValues[4], it.groupValues[5]) }.toList()
        val jaTable = pairPattern.findAll(
            announcerText.substringAfter("private static let japaneseOverrides").substringBefore("], japanese: true)"),
        ).associateTo(LinkedHashMap()) { it.groupValues[1] to it.groupValues[2] }
        for (row in kansaiRows) {
            for (k in row.take(3)) {
                if (k != row[3]) jaTable[k] = row[3]
            }
        }
        return jaTable
    }

    private fun parseContract(text: String): Contract {
        val root = SimpleJson.parse(text).asObject()
        val lines = root["lines"]!!.asArray().map { lineNode ->
            val obj = lineNode.asObject()
            ContractLine(
                id = obj["id"]!!.asString(),
                wave = obj["wave"]!!.asString(),
                zh = obj["zh"]!!.asString(),
                stations = obj["stations"]!!.asArray().map { stNode ->
                    val st = stNode.asObject()
                    ContractStation(
                        code = st["code"]!!.asString(),
                        stationKey = st["stationKey"]!!.asString(),
                        canonicalKey = st["canonicalKey"]!!.asString(),
                        ja = st["ja"]!!.asString(),
                        en = st["en"]!!.asString(),
                        kana = st["kana"]!!.asString(),
                        risk = st["risk"]!!.asString(),
                        status = st["status"]!!.asString(),
                        writtenTextJa = st["writtenText_ja"]!!.asString(),
                        lat = st["lat"]?.asNullableDouble(),
                        lon = st["lon"]?.asNullableDouble(),
                    )
                },
            )
        }
        val shared = root["shared"]!!.asObject().mapValuesTo(LinkedHashMap()) { (_, v) ->
            v.asArray().map { it.asString() }
        }
        val separate = root["separate"]!!.asArray().map { grp -> grp.asArray().map { it.asString() } }
        val trackLevels = root["trackLevels"]!!.asObject().mapValuesTo(LinkedHashMap()) { (_, v) ->
            val arr = v.asArray()
            ContractLevel(name = arr[0].asString(), tier = arr[1].asInt())
        }
        val undeclared = root["undeclared"]!!.asArray().map { it.asString() }
        val pending = root["pronunciation"]!!.asObject()["pending"]!!.asArray().map { it.asString() }
        val gameObj = root["game"]!!.asObject()
        val game = ContractGame(
            lines = gameObj["lines"]!!.asObject().mapValuesTo(LinkedHashMap()) { (_, v) -> v.asInt() },
            anchors = gameObj["anchors"]!!.asObject().mapValuesTo(LinkedHashMap()) { (_, v) ->
                v.asArray().map { it.asString() }
            },
            audioKeys = gameObj["audioKeys"]!!.asArray().map { it.asString() },
        )
        return Contract(lines, shared, separate, trackLevels, undeclared, pending, game)
    }

    private fun parseLinesTable(text: String): Pair<Int, Map<String, LinesTableSection>> {
        val root = SimpleJson.parse(text).asObject()
        val decision = root["decision"]!!.asInt()
        val sections = LinkedHashMap<String, LinesTableSection>()
        for (lineNode in root["lines"]!!.asArray()) {
            for (secNode in lineNode.asObject()["sections"]!!.asArray()) {
                val s = secNode.asObject()
                val trackObj = s["track"]!!.asObject()
                val trackSections = s["trackSections"]?.asArray()?.map { tsNode ->
                    val ts = tsNode.asObject()
                    LinesTableTrackSection(
                        from = ts["from"]!!.asString(),
                        to = ts["to"]!!.asString(),
                        tracks = ts["tracks"]!!.asInt(),
                    )
                }
                val section = LinesTableSection(
                    system = s["system"]!!.asString(),
                    lineID = s["lineID"]!!.asString(),
                    ja = s["ja"]!!.asString(),
                    zh = s["zh"]!!.asString(),
                    en = s["en"]!!.asString(),
                    track = LinesTableTrack(
                        gaugeMm = trackObj["gaugeMm"]!!.asInt(),
                        electrification = trackObj["electrification"]!!.asString(),
                        singleTrack = trackObj["singleTrack"]!!.asBoolean(),
                    ),
                    trackSections = trackSections,
                    stations = s["stations"]!!.asArray().map { row -> row.asArray().map { it.asString() } },
                )
                sections["${section.system}:${section.lineID}"] = section
            }
        }
        return decision to sections
    }

    private fun parseStaged(text: String): List<StagedLine> {
        val root = SimpleJson.parse(text).asObject()
        return root["lines"]!!.asArray().map { lineNode ->
            val obj = lineNode.asObject()
            StagedLine(
                id = obj["id"]!!.asString(),
                peakHeadwaySec = obj["peakHeadwaySec"]!!.asLong(),
                offpeakHeadwaySec = obj["offpeakHeadwaySec"]!!.asLong(),
                singleTrack = obj["singleTrack"]!!.asBoolean(),
                dwellSec = obj["dwellSec"]!!.asArray().map { it.asLong() },
                segRuns = obj["segs"]!!.asArray().map { it.asObject()["run"]!!.asLong() },
            )
        }
    }

    private fun loadPackLines(): Map<String, PackLine> {
        val out = LinkedHashMap<String, PackLine>()
        for (system in PACK_SYSTEMS) {
            val root = SimpleJson.parse(repository("RailwayGameApp/Resources/MapPacks/kansai/$system.json")).asObject()
            for (lineNode in root["lines"]!!.asArray()) {
                val obj = lineNode.asObject()
                val id = obj["id"]!!.asString()
                val stations = obj["stations"]!!.asArray().map { stNode ->
                    val st = stNode.asObject()
                    PackStation(
                        name = st["name"]!!.asString(),
                        lat = st["lat"]!!.asDouble(),
                        lon = st["lon"]!!.asDouble(),
                    )
                }
                out["$system:$id"] = PackLine(id = id, stations = stations)
            }
        }
        return out
    }

    private sealed interface JsonNode {
        fun asObject(): Map<String, JsonNode> = (this as JsonObj).entries
        fun asArray(): List<JsonNode> = (this as JsonArr).items
        fun asString(): String = (this as JsonStr).value
        fun asBoolean(): Boolean = (this as JsonBool).value
        fun asInt(): Int = (this as JsonNum).raw.toDouble().toInt()
        fun asLong(): Long = (this as JsonNum).raw.toLong()
        fun asDouble(): Double = (this as JsonNum).raw.toDouble()
        fun asNullableDouble(): Double? = when (this) {
            JsonNull -> null
            is JsonNum -> raw.toDouble()
            else -> error("Expected number or null, got $this")
        }
    }

    private data class JsonObj(val entries: Map<String, JsonNode>) : JsonNode
    private data class JsonArr(val items: List<JsonNode>) : JsonNode
    private data class JsonStr(val value: String) : JsonNode
    private data class JsonNum(val raw: String) : JsonNode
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
            pos += 1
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
            pos += 1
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
            if (pos < text.length && text[pos] == '.') {
                pos += 1
                while (pos < text.length && text[pos] in '0'..'9') pos += 1
            }
            if (pos < text.length && (text[pos] == 'e' || text[pos] == 'E')) {
                pos += 1
                if (pos < text.length && (text[pos] == '+' || text[pos] == '-')) pos += 1
                while (pos < text.length && text[pos] in '0'..'9') pos += 1
            }
            return JsonNum(text.substring(start, pos))
        }

        companion object {
            fun parse(text: String): JsonNode = SimpleJson(text).parseValue()
        }
    }

    // endregion

    private companion object {
        val LINE_IDS = listOf("jrwest:H", "jrwest:HZ", "jrwest:G")
        val PACK_SYSTEMS = listOf("hanshin", "kintetsu", "osakametro", "hankyu", "jrwest", "keihan", "nankai")
        const val IOS_JR_WIRING_SPEC_DIGEST = "bc3261f1db6cb70a"
    }
}

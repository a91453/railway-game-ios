package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import io.github.a91453.railwaygame.KansaiWave3ARealTrackLevel as Level
import io.github.a91453.railwaygame.KansaiWave3BJoin as Join
import io.github.a91453.railwaygame.KansaiWave3BJoin.Kind as Kind
import io.github.a91453.railwaygame.KansaiWave3BKey as Key
import io.github.a91453.railwaygame.KansaiWave3BLevelOrder as Order
import io.github.a91453.railwaygame.KansaiWave3BLineSource as Source
import io.github.a91453.railwaygame.KansaiWave3BPronunciationOverrides as Pronunciation
import io.github.a91453.railwaygame.KansaiWave3BStanding as Standing
import io.github.a91453.railwaygame.KansaiWave3BStationBoundary as Boundary
import io.github.a91453.railwaygame.KansaiWave3BStationBoundary.Safeguard as Safeguard
import io.github.a91453.railwaygame.KansaiWave3BStationBoundaryChecker as Checker
import io.github.a91453.railwaygame.KansaiWave3BStationStatus as Status
import io.github.a91453.railwaygame.KansaiWave3BTTSRisk as Risk
import io.github.a91453.railwaygame.KansaiWave3BTrackLevels as Levels
import io.github.a91453.railwaygame.KansaiWave3BTraction as Traction
import io.github.a91453.railwaygame.KansaiWave3BWiringProblem as Problem
import io.github.a91453.railwaygame.KansaiWave3BWiringSpec as Spec
import io.github.a91453.railwaygame.NambaComplexInterchangeSpec.Axis as Axis
import io.github.a91453.railwaygame.NambaComplexInterchangeSpec.Link as Link
import io.github.a91453.railwaygame.NambaComplexInterchangeSpec.Member as Member
import io.github.a91453.railwaygame.NambaComplexInterchangeSpec.Relation as Relation
import io.github.a91453.railwaygame.SakaisujiHankyuThroughContract.Leg as Leg
import io.github.a91453.railwaygame.SakaisujiHankyuThroughContract.Refusal as Refusal
import io.github.a91453.railwaygame.SakaisujiHankyuThroughContract.Route as Route

/**
 * Decision 2113: the Android copy of iOS's decision 1381. First iOS's own cases
 * (`Tests/GamePresentationStandaloneTests/KansaiWave3BWiringTests.swift`), against the same
 * JSON: decision 1369's contract, the lines on sale and the map pack's stations; then
 * Android's: the Swift file read as text and held to the Kotlin tables, types and
 * constants, and every rule of the checks broken. What reads the files is in
 * KansaiWave3AWiringSpecTest.kt.
 */
class KansaiWave3BWiringSpecTest {
    private val lineIDs = listOf("osakametro:C", "osakametro:Y", "osakametro:K", "osakametro:S", "kintetsu:A", "hanshin:HS", "hanshin:HSN")

    /** The two lines of the batch the contract has. */
    private val contracted = setOf("osakametro:C", "osakametro:Y")

    // The repository's JSON

    private val contract = KansaiWiringSources.json("tools/kansai-map/kansai_wave3_spec.json")
    private val contractLines = contract.rows("lines")

    /** Every row of every line of the contract, by `<line>|<code>`. */
    private val contractRows: Map<String, Map<String, Any?>> =
        contractLines.flatMap { line -> line.rows("stations").map { "${line["id"]}|${it["code"]}" to it } }.toMap()

    @Suppress("UNCHECKED_CAST")
    private val shared = contract["shared"] as Map<String, List<String>>
    private val undeclared = (contract["undeclared"] as List<*>).map { it as String }

    /** The lines on sale, by `<system>:<id>`. */
    private val sections: Map<String, Map<String, Any?>> =
        KansaiWiringSources.json("tools/kansai-map/kansai_lines.json").rows("lines").flatMap { it.rows("sections") }
            .associateBy { "${it["system"]}:${it["lineID"]}" }

    /** A section's stations: code, the source's name, Japanese, Chinese, English. */
    private fun sectionStations(line: String): List<List<String?>> =
        (sections[line]?.get("stations") as List<*>?).orEmpty().map { row -> (row as List<*>).map { it as String? } }

    /** The map pack's stations, by `<line>|<Chinese name>`. */
    private val pack: Map<String, KansaiPlace> by lazy {
        listOf("hanshin", "kintetsu", "osakametro", "hankyu", "jrwest").flatMap { system ->
            KansaiWiringSources.json("RailwayGameApp/Resources/MapPacks/kansai/$system.json").rows("lines").flatMap { line ->
                line.rows("stations").map { "$system:${line["id"]}|${it["name"]}" to checkNotNull(KansaiPlace.of(it)) }
            }
        }.toMap()
    }

    /** The Chinese name of the row [row], wherever the repository has it. */
    private fun zhName(row: String): String? {
        for (line in Spec.LINES) line.stations.firstOrNull { line.row(it) == row }?.let { return it.zhKey }
        contractRows[row]?.let { return it["stationKey"] as String }
        return sectionStations(Key.line(of = row)).firstOrNull { it.size == 5 && it[0] == Key.name(of = row) }?.get(3)
    }

    /** Where a row's station is: the map pack's station of that line and name, else the contract's candidate. */
    private fun place(row: String): KansaiPlace? =
        zhName(row)?.let { pack["${Key.line(of = row)}|$it"] ?: contractRows[row]?.let(KansaiPlace::of) }

    // iOS's tests: rows

    @Test
    fun theContractsLinesMatchRowByRow() {
        val compared = mutableListOf<String>()
        for (line in Spec.LINES) {
            val source = line.source as? Source.Contract ?: continue
            val json = contractLines.single { it["id"] == line.id }
            compared += line.id
            assertEquals(line.id, source.block, json["wave"])
            assertEquals(line.id, json["zh"], line.zhName)
            assertEquals(line.id, json.rows("stations").size, line.stations.size)
            for ((row, station) in json.rows("stations").zip(line.stations)) {
                val here = mapOf(
                    "code" to station.code, "stationKey" to station.zhKey, "ja" to station.jaName, "en" to station.enName,
                    "kana" to station.hiraganaReading, "risk" to station.ttsRisk.rawValue, "canonicalKey" to station.canonicalStationKey,
                    "status" to station.status.rawValue, "writtenText_ja" to station.writtenTextJa,
                )
                assertEquals(line.row(station), row.filterKeys { it in here }, here)
                // Android: the rest of a row is where the station is and how its reading was checked.
                assertEquals(line.row(station), emptySet<String>(), row.keys - here.keys - setOf("lat", "lon", "osmKanaMatch"))
            }
        }
        assertEquals(listOf("osakametro:C", "osakametro:Y"), compared)
        assertEquals(Source.Contract(block = "3B"), Spec.CHUO.source)
        assertEquals(Source.Contract(block = "3C"), Spec.YOTSUBASHI.source)
    }

    /**
     * A line says it is the contract's exactly when the contract has it: the day the
     * contract takes the Sakaisuji or Sennichimae Line, this fails until their rows are
     * held to it like the other two.
     */
    @Test
    fun onlyTheContractsLinesClaimTheContract() {
        val ids = contractLines.map { it["id"] }
        for (line in Spec.LINES) assertEquals("${line.id}: its source and the contract disagree", line.id in ids, line.source is Source.Contract)
        assertEquals(lineIDs, Spec.LINES.map { it.id })
        assertEquals(listOf("osakametro:K", "osakametro:S"), Spec.LINES.filter { it.source == Source.WrittenHere }.map { it.id })
        // The contract's own 3B block: the Chuo Line is this batch's, the three JR lines are not.
        fun wave(name: String) = contractLines.filter { it["wave"] == name }.map { it["id"] }
        assertEquals(listOf("osakametro:C", "jrwest:H", "jrwest:HZ", "jrwest:G"), wave("3B"))
        assertEquals(listOf("osakametro:Y"), wave("3C"))
    }

    /** A station name the contract has on any line reads the same here. */
    @Test
    fun namesTheContractAlsoHasAgree() {
        val labels = contractLines.flatMap { it.rows("stations") }.groupBy { it["stationKey"] }.mapValues { it.value.first() }
        var compared = 0
        for (line in Spec.LINES) {
            for (station in line.stations) {
                val row = labels[station.zhKey] ?: continue
                compared++
                val at = line.row(station)
                assertEquals(at, row["ja"], station.jaName)
                assertEquals(at, row["kana"], station.hiraganaReading)
                assertEquals(at, row["risk"], station.ttsRisk.rawValue)
                assertEquals(at, row["writtenText_ja"], station.writtenTextJa)
                // Operators spell a shared name's English their own way.
                if (line.system == "osakametro") assertEquals(at, row["en"], station.enName)
            }
        }
        assertEquals(40, compared)
        // The lines written here take these from the contract's lines.
        for (name in listOf("天神橋筋六丁目", "南森町", "堺筋本町", "動物園前", "阿波座", "難波", "谷町九丁目")) assertNotNull(name, labels[name])
    }

    @Test
    fun linesOnSaleMatchTheLinesTable() {
        val game = (contract["game"] as Map<*, *>)["lines"] as Map<*, *>
        val onSale = Spec.LINES.filter { it.source == Source.OnSale }
        assertEquals(listOf("kintetsu:A", "hanshin:HS", "hanshin:HSN"), onSale.map { it.id })
        for (line in onSale) {
            assertEquals(line.id, sections.getValue(line.id)["zh"], line.zhName)
            assertEquals(line.id, game[line.id], line.stations.size.toDouble())
            assertEquals(line.id, sectionStations(line.id).size, line.stations.size)
            for ((row, station) in sectionStations(line.id).zip(line.stations)) {
                val at = line.row(station)
                assertEquals(at, 5, row.size)
                assertEquals(at, listOf(row[0], row[2], row[3], row[4]), listOf(station.code, station.jaName, station.zhKey, station.enName))
                assertEquals(at, Status.EXISTING, station.status)
            }
        }
    }

    @Test
    fun tractionMatchesTheLinesTable() {
        val compared = mutableListOf<String>()
        for ((id, traction) in Traction.BY_LINE.toSortedMap()) {
            val track = sections[id]?.get("track") as Map<*, *>? ?: continue
            compared += id
            assertEquals(id, track["gaugeMm"], traction.gaugeMillimetres.toDouble())
            assertEquals(id, track["electrification"], traction.electrification)
        }
        assertEquals(listOf("hankyu:HK", "hanshin:HS", "hanshin:HSN", "kintetsu:A", "osakametro:M"), compared)
        for (line in Spec.LINES) assertEquals(line.id, Traction.BY_LINE[line.id], line.traction)
        assertEquals("DC 1500 V overhead", Traction.OVERHEAD1500.electrification)
        assertEquals("DC 750 V third rail", Traction.THIRD_RAIL750.electrification)
    }

    @Test
    fun counts() {
        val lines = Spec.LINES
        assertEquals(listOf(15, 11, 10, 14, 24, 33, 11), lines.map { it.stations.size })
        // Six routes: Hanshin's is two line ids.
        val byID = lines.associate { it.id to it.stations.size }
        assertEquals(6, Spec.ROUTES.size)
        assertEquals(listOf(15, 11, 10, 14, 24, 44), Spec.ROUTES.map { route -> route.sumOf { byID.getValue(it) } })
        assertEquals(lineIDs, Spec.ROUTES.flatten())
        val rows = lines.flatMap { it.stations }
        assertEquals(118, rows.size)
        assertEquals(Spec.EXPECTED_ROWS, rows.size)
        assertEquals(38, rows.count { it.status == Status.NEW })
        assertEquals(38, Spec.EXPECTED_NEW_STATIONS)
        assertEquals(74, rows.count { it.status == Status.EXISTING })
        assertEquals(6, rows.count { it.status == Status.SHARED })
        assertEquals(listOf(14, 8, 6, 10, 0, 0, 0), lines.map { line -> line.stations.count { it.status == Status.NEW } })
        assertEquals(38, rows.filter { it.status == Status.NEW }.map { it.canonicalStationKey }.toSet().size)
        assertEquals(41, Spec.EXPECTED_FIRST_BUILT)
        // The ends of each line.
        assertEquals(
            listOf("夢洲", "西梅田", "天神橋筋六丁目", "野田阪神", "大阪難波", "大阪梅田", "尼崎"), lines.map { it.stations.first().zhKey },
        )
        assertEquals(
            listOf("長田", "住之江公園", "天下茶屋", "南巽", "近鐵奈良", "元町", "大阪難波"), lines.map { it.stations.last().zhKey },
        )
    }

    @Test
    fun theCheckerFindsNothingInTheSpec() {
        assertEquals(emptyList<Problem>(), Checker().problems())
    }

    // One thing changed in the checker's tables

    private fun line(index: Int, change: (KansaiWave3BLine) -> KansaiWave3BLine) = Checker(lines = Spec.LINES.with(index, change))

    private fun station(line: Int, index: Int, change: (KansaiWave3BStation) -> KansaiWave3BStation) =
        line(line) { it.copy(stations = it.stations.with(index, change)) }

    private fun join(index: Int, change: (Join) -> Join) = Checker(joins = Join.WAVE3_B.with(index, change))

    private fun levels(vararg declared: Pair<String, KansaiWave3BLevel>) = Checker(levels = Levels.declared + declared)

    private fun without(vararg keys: String) = Checker(levels = Levels.declared - keys.toSet())

    private fun boundary(name: String, change: (Boundary) -> Boundary) =
        Checker(boundaries = Boundary.WAVE3_B.with(Boundary.WAVE3_B.indexOfFirst { it.name == name }.also { check(it >= 0) }, change))

    private fun through(change: (SakaisujiHankyuThroughContract) -> SakaisujiHankyuThroughContract) =
        Checker(through = change(SakaisujiHankyuThroughContract.STANDARD))

    private fun leg(index: Int, change: (Leg) -> Leg) = through { it.copy(legs = it.legs.with(index, change)) }

    private fun route(index: Int, change: (Route) -> Route) = through { it.copy(routes = it.routes.with(index, change)) }

    private fun namba(change: (NambaComplexInterchangeSpec) -> NambaComplexInterchangeSpec) =
        Checker(namba = change(NambaComplexInterchangeSpec.NAMBA))

    private fun member(index: Int, change: (Member) -> Member) = namba { it.copy(members = it.members.with(index, change)) }

    private fun link(index: Int, change: (Link) -> Link) = namba { it.copy(links = it.links.with(index, change)) }

    private fun assertFinds(problem: Problem, checker: Checker) = assertTrue("$problem", problem in checker.problems())

    @Test
    fun theCheckerCatchesBrokenRows() {
        val unread = station(2, 9) { it.copy(hiraganaReading = "") }
        assertFinds(Problem.EmptyField("osakametro:K|K20"), unread)
        assertFinds(Problem.NotHiragana("osakametro:K|K20"), unread)
        assertFinds(Problem.NotHiragana("osakametro:C|C09"), station(0, 0) { it.copy(hiraganaReading = "ユメシマ") })
        assertFinds(Problem.DuplicateCode("osakametro:S|S11"), line(3) { it.copy(stations = it.stations + it.stations[0]) })
        // A line on sale builds nothing.
        val built = station(4, 0) { it.copy(status = Status.NEW) }
        assertFinds(Problem.CountMismatch("kintetsu:A|A01"), built)
        assertFinds(Problem.CountMismatch("new 39"), built)
        // One name, two readings.
        assertFinds(Problem.ReadingConflict("鶴橋"), station(3, 8) { it.copy(hiraganaReading = "かくきょう") })
        // A line on another line's power.
        assertFinds(Problem.TractionMismatch("osakametro:S"), line(3) { it.copy(traction = Traction.OVERHEAD1500) })
    }

    // iOS's tests: joins

    @Test
    fun joinsMatchTheContract() {
        val lines = contractLines.map { it["id"] }.toSet()
        for (join in Join.WAVE3_B) {
            val known = join.members.filter { Key.line(of = it) in lines }
            assertEquals(join.canonicalStationKey, if (join.inContract) known else null, shared[join.canonicalStationKey])
            for (member in join.members) {
                val ours = Key.line(of = member) in lineIDs
                val row = contractRows[member]
                if (row == null) {
                    assertTrue(member, ours)
                    continue
                }
                assertEquals(member, join.canonicalStationKey, row["canonicalKey"])
                if (ours) continue
                // The other lines' rows are what the join's kind says.
                val expected = when (join.kind) {
                    Kind.EXISTING_LINE -> "existing"
                    Kind.OTHER_WAVE -> "new"
                    Kind.COUNTED_HERE -> "shared"
                    Kind.WITHIN_BATCH -> error("$member is not a row of the batch")
                }
                assertEquals(member, expected, row["status"])
            }
        }
        val touching = shared.filterValues { members -> members.any { Key.line(of = it) in contracted } }
        assertEquals(Join.WAVE3_B.filter { it.inContract }.map { it.canonicalStationKey }.toSet(), touching.keys)
    }

    @Test
    fun sharedStations() {
        val joins = Join.WAVE3_B.associateBy { it.canonicalStationKey }
        // Hommachi: three lines, the Midosuji Line's station.
        assertEquals(listOf("osakametro:M|M18", "osakametro:C|C16", "osakametro:Y|Y13"), joins["osakametro|本町"]?.members)
        assertEquals(Kind.EXISTING_LINE, joins["osakametro|本町"]?.kind)
        // Namba: the Sennichimae Line joins the contract's two.
        assertEquals(listOf("osakametro:M|M20", "osakametro:Y|Y15", "osakametro:S|S16"), joins["osakametro|難波"]?.members)
        // Tanimachi 4-chome: the Chuo Line's C18 builds and counts it.
        assertEquals(Kind.COUNTED_HERE, joins["osakametro|谷町四丁目"]?.kind)
        assertEquals(Status.NEW, Spec.CHUO.stations[9].status)
        // Nippombashi: the Sakaisuji Line builds it, the Sennichimae Line reuses it.
        assertEquals(Kind.WITHIN_BATCH, joins["osakametro|日本橋"]?.kind)
        assertEquals(Status.NEW, Spec.SAKAISUJI.stations[6].status)
        assertEquals(Status.SHARED, Spec.SENNICHIMAE.stations[6].status)
        // Hanshin's two lines share Amagasaki and Daimotsu.
        assertEquals(listOf("hanshin:HS|HS09", "hanshin:HSN|HS09"), joins["hanshin|尼崎"]?.members)
        assertEquals(listOf("hanshin:HS|HS08", "hanshin:HSN|HS08"), joins["hanshin|大物"]?.members)
        // No join crosses operators.
        for (join in Join.WAVE3_B) {
            val body = Key.bodyOperator(of = join.canonicalStationKey)
            assertTrue(join.canonicalStationKey, join.members.all { Key.system(of = it) == body })
        }
        // A row that builds nothing and no join names.
        val unjoined = Checker(joins = Join.WAVE3_B.filterNot { it.canonicalStationKey == "osakametro|阿波座" })
        assertFinds(Problem.UnjoinedRow("osakametro:S|S13"), unjoined)
        assertFinds(Problem.JoinBroken("osakametro|阿波座"), unjoined)
    }

    // iOS's tests: levels

    @Test
    fun levelsMatchTheContractAndTheGame() {
        val planned = (contract["trackLevels"] as Map<*, *>).entries.associate { (key, value) ->
            val (name, tier) = value as List<*>
            key as String to KansaiWave3BLevel(Level.valueOf((name as String).uppercase()), (tier as Double).toInt())
        }
        assertEquals(planned.filterKeys { Key.line(of = it) in contracted }, Levels.CONTRACTED)
        for ((key, level) in Levels.NEIGHBOURS) {
            assertEquals(key, planned[key], level)
            assertFalse(key, Key.line(of = key) in lineIDs)
        }
        // What is written here is nothing the contract plans or leaves out.
        for (key in Levels.PROPOSED.keys) {
            assertNull(key, planned[key])
            assertFalse(key, key in undeclared)
        }
        val declared = Levels.declared
        assertEquals(27, declared.size)
        assertEquals(Levels.CONTRACTED.size + Levels.NEIGHBOURS.size + Levels.PROPOSED.size, declared.size)

        // Left out: the contract's own, and the crossings not yet measured.
        assertTrue(undeclared.containsAll(Levels.UNDECLARED))
        assertTrue(Levels.UNDECLARED.containsAll(undeclared.filter { Key.line(of = it) in contracted }))
        for (key in Levels.UNDECLARED + Levels.SURVEY_FIRST) {
            assertNull(key, declared[key])
            assertNull(key, Level.DECLARED[key])
        }

        // The lines they meet keep what the game declares today.
        assertEquals(KansaiWave3BLevel(Level.UNDERGROUND, 0), Levels.existing["osakametro:M|難波"])
        assertEquals(KansaiWave3BLevel(Level.UNDERGROUND, 0), Levels.existing["hanshin:HSN|大阪難波"])
        assertEquals(KansaiWave3BLevel(Level.ELEVATED, 0), Levels.existing["kintetsu:A|鶴橋"])
        assertEquals(KansaiWave3BLevel(Level.ELEVATED, 1), Levels.existing["jrwest:O|鶴橋"])
        // Once wired, the batch's declarations are these.
        for ((key, level) in declared) assertTrue(key, Levels.existing[key].let { it == null || it == level })
        // Android: every key of a line of the batch is a level key of its rows.
        val levelKeys = Spec.LINES.flatMap { line -> line.stations.map(line::levelKey) }.toSet()
        assertTrue(levelKeys.containsAll((declared.keys + Levels.SURVEY_FIRST).filter { Key.line(of = it) in lineIDs }))
    }

    @Test
    fun tsuruhashiAndKujoStandOnStoreysOfTheirOwn() {
        val levels = Levels.existing + Levels.declared
        // Tsuruhashi: the Sennichimae Line under the ground, Kintetsu on its viaduct, the Loop Line over it.
        assertEquals(
            listOf(KansaiWave3BLevel(Level.UNDERGROUND, 0), KansaiWave3BLevel(Level.ELEVATED, 0), KansaiWave3BLevel(Level.ELEVATED, 1)),
            listOf("osakametro:S|鶴橋", "kintetsu:A|鶴橋", "jrwest:O|鶴橋").map { levels[it] },
        )
        // Kujo: Hanshin's tunnel under the Chuo Line's viaduct.
        assertEquals(KansaiWave3BLevel(Level.UNDERGROUND, 0), levels["hanshin:HSN|九條"])
        assertEquals(KansaiWave3BLevel(Level.ELEVATED, 0), levels["osakametro:C|九條"])
        assertEquals(listOf("osakametro:S|鶴橋", "kintetsu:A|鶴橋"), Order.WAVE3_B.filter { it.station == "鶴橋" }.map { it.lower })
        assertEquals(listOf("osakametro:C|九條"), Order.WAVE3_B.filter { it.station == "九條" }.map { it.upper })
        for (order in Order.WAVE3_B) {
            assertEquals(order.station, Key.name(of = order.lower))
            assertEquals(order.station, Key.name(of = order.upper))
        }
        // The Sennichimae Line laid on a viaduct at Tsuruhashi.
        val raised = levels("osakametro:S|鶴橋" to KansaiWave3BLevel(Level.ELEVATED, 0))
        assertFinds(Problem.WrongOrder("鶴橋"), raised)
        assertFinds(Problem.UnsafeBoundary("千日前線鶴橋≠近鐵鶴橋"), raised)
        // Both of Kujo's on viaducts.
        val kujo = levels("hanshin:HSN|九條" to KansaiWave3BLevel(Level.ELEVATED, 0))
        assertFinds(Problem.WrongOrder("九條"), kujo)
        assertFinds(Problem.UnsafeBoundary("中央線九條≠阪神九條"), kujo)
        // Hanshin's Kujo not declared.
        assertFinds(Problem.MissingLevel("hanshin:HSN|九條"), without("hanshin:HSN|九條"))
    }

    @Test
    fun theCheckerCatchesLevelMistakes() {
        assertFinds(
            Problem.LevelConflict("osakametro:Y|難波"),
            Checker(existingLevels = Levels.existing + ("osakametro:Y|難波" to KansaiWave3BLevel(Level.UNDERGROUND, 1))),
        )
        for ((key, tier) in listOf("osakametro:C|堺筋本町" to 0, "osakametro:K|堺筋本町" to 1)) {
            assertFinds(Problem.MustStayUndeclared(key), levels(key to KansaiWave3BLevel(Level.UNDERGROUND, tier)))
        }
        assertFinds(Problem.UnknownStation("osakametro:S|梅田"), levels("osakametro:S|梅田" to KansaiWave3BLevel(Level.UNDERGROUND, 0)))
    }

    // iOS's tests: Sakaisuji Line onto Hankyu

    @Test
    fun sakaisujiRunsThroughOntoHankyuAndNoThirdRailLineDoes() {
        val through = SakaisujiHankyuThroughContract.STANDARD
        assertEquals(Traction(gaugeMillimetres = 1435, volts = 1500, collection = Traction.Collection.OVERHEAD_WIRE), through.required)
        assertEquals(through.required, through.traction["osakametro:K"])
        assertEquals(through.required, through.traction["hankyu:HK"])
        assertEquals(emptyList<Refusal>(), through.refusals(running = "osakametro:K", onto = "hankyu:HK"))
        assertTrue(through.mayRunThrough("osakametro:K", onto = "hankyu:HK"))
        assertTrue(through.mayRunThrough("hankyu:HK", onto = "osakametro:K"))

        // A 750 V third rail: neither onto Hankyu nor onto the Sakaisuji Line.
        val thirdRail = listOf(
            Refusal.Voltage(have = 750, need = 1500),
            Refusal.Collection(have = Traction.Collection.THIRD_RAIL, need = Traction.Collection.OVERHEAD_WIRE),
        )
        for (line in listOf("osakametro:M", "osakametro:C", "osakametro:Y", "osakametro:S", "osakametro:T")) {
            assertEquals(line, thirdRail, through.refusals(running = line, onto = "hankyu:HK"))
            assertFalse(line, through.mayRunThrough(line, onto = "osakametro:K"))
            assertFalse(line, through.mayRunThrough("osakametro:K", onto = line))
            assertFalse(line, through.mayRunThrough("hankyu:HK", onto = line))
        }
        // Android: both lines wrong, each said in turn.
        assertEquals(thirdRail + thirdRail, through.refusals(running = "osakametro:C", onto = "osakametro:Y"))

        // The same gauge and power, and no track between them.
        assertEquals(listOf(Refusal.NoConnection("hanshin:HSN", "hankyu:HK")), through.refusals(running = "hanshin:HSN", onto = "hankyu:HK"))
        assertEquals(listOf(Refusal.NoConnection("osakametro:K", "kintetsu:A")), through.refusals(running = "osakametro:K", onto = "kintetsu:A"))
        assertEquals(listOf(Refusal.UnknownLine("nankai:NK")), through.refusals(running = "osakametro:K", onto = "nankai:NK"))
        // Android: the running line is looked up first, and a line has no track onto itself.
        assertEquals(listOf(Refusal.UnknownLine("a")), through.refusals(running = "a", onto = "b"))
        assertEquals(listOf(Refusal.NoConnection("hankyu:HK", "hankyu:HK")), through.refusals(running = "hankyu:HK", onto = "hankyu:HK"))

        // Another gauge.
        val narrow = through.copy(traction = through.traction + ("jrwest:A" to Traction.OVERHEAD1500.copy(gaugeMillimetres = 1067)))
        assertEquals(listOf(Refusal.Gauge(have = 1067, need = 1435)), narrow.refusals(running = "jrwest:A", onto = "hankyu:HK"))
    }

    @Test
    fun theThroughRoutesAndWhoseTrackTheyRunOn() {
        val through = SakaisujiHankyuThroughContract.STANDARD
        assertEquals("osakametro|天神橋筋六丁目", through.boundaryStation)
        assertEquals(through.boundaryStation, Spec.SAKAISUJI.stations.first().canonicalStationKey)
        assertEquals("hankyu|淡路", through.mergeStation)
        assertEquals(listOf("高槻市", "北千里"), through.routes.map { it.destination })
        for (route in through.routes) {
            val at = route.destination
            val path = through.path(toward = at)
            assertEquals(at, 3, path.size)
            // Osaka Metro's track as far as the boundary, Hankyu's beyond.
            assertEquals(at, listOf("osakametro", "hankyu", "hankyu"), path.map { it.trackOwner })
            assertEquals(at, listOf("天下茶屋", "天神橋筋六丁目", "淡路"), path.map { it.from })
            assertEquals(at, path.last().to)
            // The Senri Line is not on the map: nothing can be laid yet.
            assertFalse(at, through.canBeLaid(toward = at))
            assertEquals("阪急千里線（天神橋筋六丁目—淡路）", through.missingLegs(toward = at).first().zhName)
        }
        assertEquals(1, through.missingLegs(toward = "高槻市").size)
        assertEquals(2, through.missingLegs(toward = "北千里").size)
        assertTrue(through.path(toward = "京都河原町").isEmpty())
        assertFalse(through.canBeLaid(toward = "京都河原町"))
        // Android: once the Senri Line is on the map, both can.
        val laid = through.copy(legs = through.legs.map { it.copy(standing = Standing.ON_SALE) })
        assertTrue(laid.routes.all { laid.canBeLaid(toward = it.destination) })

        // On the Sakaisuji Line's own track: its ten stations, northward.
        assertEquals(Spec.SAKAISUJI.stations.map { it.canonicalStationKey }.reversed(), through.legs[0].calls)
        // On the Kyoto Main Line's track: Hankyu's own stations, Awaji to Takatsuki-shi, as
        // the contract and the lines table have them.
        val kyoto = contractLines.single { it["id"] == "hankyu:HK" }.rows("stations")
        val codes = kyoto.map { it["code"] }
        assertEquals("hankyu:HK", through.legs[2].hostLine)
        assertEquals(kyoto.subList(codes.indexOf("HK-63"), codes.indexOf("HK-72") + 1).map { it["canonicalKey"] }, through.legs[2].calls)
        val onSale = sectionStations("hankyu:HK").map { it[3] }
        for (call in through.legs[2].calls) assertTrue(call, Key.name(of = call) in onSale)

        // Awaji is Hankyu's station and nobody declares its level.
        assertTrue("hankyu:HK|淡路" in undeclared)
        assertTrue("hankyu:HK|淡路" in Levels.UNDECLARED)
        assertNull(Level.DECLARED["hankyu:HK|淡路"])
        // No station is built twice.
        val forbidden = through.forbiddenStationBodies
        assertEquals(listOf("hankyu|天神橋筋六丁目", "osakametro|淡路"), forbidden.take(2))
        assertEquals(11, forbidden.size)
        assertTrue(Spec.LINES.flatMap { it.stations }.none { it.canonicalStationKey in forbidden })
        // Tenjimbashisuji 6-chome is one station with the Tanimachi Line's.
        assertEquals(
            listOf("osakametro:T|T18", "osakametro:K|K11"), Join.WAVE3_B.first { it.canonicalStationKey == through.boundaryStation }.members,
        )
    }

    @Test
    fun theCheckerCatchesABrokenThroughContract() {
        // The Sakaisuji Line said to run on a third rail.
        val thirdRail = through { it.copy(traction = it.traction + ("osakametro:K" to Traction.THIRD_RAIL750)) }
        assertFinds(Problem.ThroughBroken("osakametro:K+hankyu:HK"), thirdRail)
        assertFinds(Problem.TractionMismatch("osakametro:K"), thirdRail)
        // A second Awaji, Osaka Metro's.
        assertFinds(Problem.DuplicateStation("osakametro|淡路"), station(2, 1) { it.copy(canonicalStationKey = "osakametro|淡路") })
        // Hankyu's own Tenjimbashisuji 6-chome.
        val hankyus = Join("hankyu|天神橋筋六丁目", listOf("osakametro:K|K11"), Kind.OTHER_WAVE, inContract = false)
        assertFinds(Problem.DuplicateStation("hankyu|天神橋筋六丁目"), Checker(joins = Join.WAVE3_B + hankyus))
        // Awaji given a level.
        assertFinds(Problem.MustStayUndeclared("hankyu:HK|淡路"), levels("hankyu:HK|淡路" to KansaiWave3BLevel(Level.GROUND, 0)))
        // A through train calling at a station of Osaka Metro's on Hankyu's track.
        assertFinds(Problem.DuplicateStation("osakametro|上新庄"), leg(2) { it.copy(calls = it.calls.with(1) { "osakametro|上新庄" }) })
        // A route that skips the Senri Line.
        assertFinds(Problem.ThroughBroken("高槻市"), route(0) { it.copy(legs = listOf(0, 2)) })
        // The boundary no longer the Sakaisuji Line's first station.
        assertFinds(Problem.ThroughBroken("osakametro|扇町"), through { it.copy(boundaryStation = "osakametro|扇町") })
    }

    // iOS's tests: Namba

    @Test
    fun nambasStationsStayApart() {
        val namba = NambaComplexInterchangeSpec.NAMBA
        val bodies = namba.stationBodies
        assertEquals(listOf("osakametro|難波", "hanshin|大阪難波", "kintetsu|大阪難波", "jrwest|JR難波", "nankai|難波"), bodies)

        // Osaka Metro's three lines are one station: the Sennichimae Line crosses under the
        // two that run north and south.
        val metro = namba.members.filter { it.stationBody == "osakametro|難波" }
        assertEquals(listOf("osakametro:M", "osakametro:Y", "osakametro:S"), metro.map { it.line })
        assertTrue(metro.all { it.level == Level.UNDERGROUND })
        assertEquals(listOf(0, 0, -1), metro.map { it.tier })
        assertEquals(listOf(Axis.NORTH_SOUTH, Axis.NORTH_SOUTH, Axis.EAST_WEST), metro.map { it.axis })
        assertEquals(Relation.SAME_STATION, namba.relation(between = "osakametro|難波", and = "osakametro|難波"))
        assertTrue(namba.mayShareAStation("osakametro|難波", "osakametro|難波"))

        // Osaka-Namba is one set of platforms under Hanshin's and Kintetsu's names: the map
        // pack has one coordinate for both.
        assertEquals(Relation.CO_BUILT_THROUGH, namba.relation(between = "hanshin|大阪難波", and = "kintetsu|大阪難波"))
        assertEquals(Relation.CO_BUILT_THROUGH, namba.relation(between = "kintetsu|大阪難波", and = "hanshin|大阪難波"))
        assertTrue(namba.mayShareAStation("hanshin|大阪難波", "kintetsu|大阪難波"))
        assertEquals(Traction.BY_LINE["kintetsu:A"], SakaisujiHankyuThroughContract.STANDARD.traction["hanshin:HSN"])

        // Every other pair is two stations a walk apart.
        val osakaNamba = setOf("hanshin|大阪難波", "kintetsu|大阪難波")
        val pairs = bodies.flatMapIndexed { index, a -> bodies.drop(index + 1).map { a to it } }.filter { it.toList().toSet() != osakaNamba }
        assertEquals(9, pairs.size)
        for ((a, b) in pairs) {
            assertEquals("$a $b", Relation.TRANSFER, namba.relation(between = a, and = b))
            assertFalse("$a $b", namba.mayShareAStation(a, b))
            assertFalse("$a $b", namba.mayShareAStation(b, a))
        }
        assertEquals(10, namba.links.size)
        // A station that is not Namba's.
        assertNull(namba.relation(between = "osakametro|難波", and = "osakametro|梅田"))
        assertFalse(namba.mayShareAStation("osakametro|難波", "osakametro|梅田"))
        // Android: nor is it one with itself, and two with no link are not either.
        assertNull(namba.relation(between = "osakametro|梅田", and = "osakametro|梅田"))
        assertNull(namba.copy(links = emptyList()).relation(between = "hanshin|大阪難波", and = "kintetsu|大阪難波"))

        // JR-Namba is under the ground off the map; Nankai's Namba is on sale on its
        // viaduct, its level kept here until declared in the game.
        val offMap = namba.members.filter { it.standing == Standing.NOT_ON_MAP }
        assertEquals(listOf("jrwest|JR難波"), offMap.map { it.stationBody })
        assertEquals(listOf(Level.UNDERGROUND), offMap.map { it.level })
        for (member in offMap) {
            assertNull(member.line, sections[member.line])
            assertNull(member.levelKey, Level.DECLARED[member.levelKey])
        }
        assertNotNull(sections["nankai:NK"])
        assertNull(Level.DECLARED["nankai:NK|難波"])

        // Distances are the map pack's.
        val hanshin = pack.getValue("hanshin:HSN|大阪難波")
        assertEquals(0.0, hanshin.metresTo(pack.getValue("kintetsu:A|大阪難波")), 1.0)
        assertEquals(255.0, pack.getValue("osakametro:M|難波").metresTo(hanshin), 2.0)
        for (link in namba.links) {
            val pair = setOf(link.a, link.b)
            val expected = when {
                pair == osakaNamba -> 0
                "osakametro|難波" in pair && pair.any { it in osakaNamba } -> 255
                else -> null
            }
            assertEquals("${link.a} ${link.b}", expected, link.candidateMetres)
        }
        assertEquals(emptyList<Problem>(), namba.problems(Spec.LINES, levels = Levels.declared, existingLevels = Levels.existing))
    }

    @Test
    fun theCheckerCatchesNambaMerges() {
        // The Sennichimae Line's Namba made Osaka-Namba, and Hanshin's Osaka-Namba made Namba.
        assertFinds(Problem.Merged("osakametro|難波", "hanshin|大阪難波"), station(3, 5) { it.copy(canonicalStationKey = "hanshin|大阪難波") })
        assertFinds(Problem.Merged("hanshin|大阪難波", "osakametro|難波"), station(6, 10) { it.copy(canonicalStationKey = "osakametro|難波") })
        // Kintetsu's Osaka-Namba joined to Namba.
        val joined = Join("osakametro|難波", listOf("osakametro:Y|Y15", "kintetsu:A|A01"), Kind.EXISTING_LINE, inContract = false)
        assertFinds(Problem.Merged("osakametro|難波", "kintetsu|大阪難波"), Checker(joins = Join.WAVE3_B + joined))
        // Nankai's Namba said to be Osaka Metro's.
        val nankai = NambaComplexInterchangeSpec.NAMBA.links.indexOfFirst { it.a == "osakametro|難波" && it.b == "nankai|難波" }
        assertFinds(Problem.Merged("osakametro|難波", "nankai|難波"), link(nankai) { it.copy(relation = Relation.SAME_STATION) })
        // Nankai's Namba laid under the ground: one name on one side of the ground is one
        // station to the purchase.
        assertFinds(Problem.Merged("osakametro|難波", "nankai|難波"), member(6) { it.copy(level = Level.UNDERGROUND) })
        // The Sennichimae Line on the Midosuji Line's storey.
        assertFinds(Problem.LevelConflict("osakametro:S|難波"), member(2) { it.copy(tier = 0) })
        // Two stations with no link between them.
        val unlinked = namba { spec -> spec.copy(links = spec.links.filterNot { it.a == "jrwest|JR難波" && it.b == "nankai|難波" }) }
        assertFinds(Problem.JoinBroken("jrwest|JR難波+nankai|難波"), unlinked)
        // Osaka-Namba's two names on two storeys.
        assertFinds(Problem.LevelConflict("kintetsu:A|大阪難波"), member(4) { it.copy(tier = 1) })
    }

    // iOS's tests: boundaries

    @Test
    fun boundariesCoverTheContractsSeparateGroups() {
        val separate = (contract["separate"] as List<*>).map { group -> (group as List<*>).map { it as String } }
        val bodies = Spec.LINES.flatMap { it.stations }.map { it.canonicalStationKey }.toSet()
        assertEquals(separate.filter { group -> group.any { it in bodies } }, Boundary.CONTRACT_SEPARATE_GROUPS)
        val groups = Boundary.SEPARATE_GROUPS
        assertEquals(18, groups.size)
        assertEquals(32, Boundary.WAVE3_B.size)
        assertEquals(32, Boundary.WAVE3_B.map { it.name }.toSet().size)
        for (boundary in Boundary.WAVE3_B) {
            assertTrue(boundary.name, groups.any { boundary.ours in it && boundary.theirs in it })
            assertNotEquals(boundary.name, boundary.ours, boundary.theirs)
        }

        // Umeda's six stations and Kitashinchi: each of the batch's two stands against all the others.
        val umeda = separate.first { "osakametro|西梅田" in it }
        assertEquals(7, umeda.size)
        for (station in listOf("osakametro|西梅田", "hanshin|大阪梅田")) {
            val against = Boundary.UMEDA.map { setOf(it.ours, it.theirs) }.filter { station in it }.flatten().toSet()
            assertEquals(station, umeda.toSet(), against)
        }
        // Nishi-Umeda is never Umeda, Osaka-Umeda or Osaka.
        val nishiUmeda = Spec.YOTSUBASHI.stations[0]
        assertEquals("osakametro|西梅田", nishiUmeda.canonicalStationKey)
        assertEquals(Status.NEW, nishiUmeda.status)
        assertTrue(Join.WAVE3_B.none { "osakametro:Y|Y11" in it.members })

        // Sannomiya: Hanshin's and Hankyu's Kobe-Sannomiya and JR's Sannomiya.
        assertTrue(listOf("hanshin|神戶三宮", "hankyu|神戶三宮", "jrwest|三之宮") in groups)
        assertEquals(listOf("hankyu|神戶三宮", "jrwest|三之宮"), Boundary.SANNOMIYA.map { it.theirs })
        // Kintetsu's and JR's Tsuruhashi are one station on two storeys, Hanshin's and
        // Kintetsu's Osaka-Namba one set of platforms: no group holds either pair.
        assertTrue(groups.none { "kintetsu|鶴橋" in it && "jrwest|鶴橋" in it })
        assertTrue(groups.none { "hanshin|大阪難波" in it && "kintetsu|大阪難波" in it })
    }

    @Test
    fun boundaryDistancesAreTheRepositorysCoordinates() {
        val reach = KansaiWiringSources.junctionReachMetres
        assertEquals(reach, Spec.JUNCTION_REACH_METRES)
        val measured = mutableListOf<String>()
        for (boundary in Boundary.WAVE3_B) {
            val ours = place(boundary.ourRow)
            val theirs = boundary.theirRow?.let(::place)
            if (ours == null || theirs == null) {
                // No coordinate on one side: nothing is claimed.
                assertNull(boundary.name, boundary.candidateMetres)
                continue
            }
            val apart = ours.metresTo(theirs)
            assertEquals(boundary.name, checkNotNull(boundary.candidateMetres) { boundary.name }.toDouble(), apart, 2.0)
            measured += boundary.name
            if (boundary.safeguard == Safeguard.BeyondReach) assertTrue(boundary.name, apart > reach)
        }
        val expected = listOf(
            "阪神大阪梅田≠阪急大阪梅田", "阪神大阪梅田≠梅田", "阪神大阪梅田≠JR大阪", "阪神大阪梅田≠東梅田", "阪神大阪梅田≠北新地",
            "阪神神戶三宮≠阪急神戶三宮", "阪神神戶三宮≠JR三之宮", "中央線九條≠阪神九條", "阪神野田≠JR野田", "阪神巨蛋前≠JR大正", "阪神尼崎≠JR尼崎",
        )
        assertEquals(expected, measured)
        // Every row a boundary names is a row the repository has.
        for (boundary in Boundary.WAVE3_B) {
            assertEquals(boundary.name, boundary.ours, "${Key.system(of = boundary.ourRow)}|${zhName(boundary.ourRow)}")
            val theirRow = boundary.theirRow ?: continue
            assertEquals(boundary.name, boundary.theirs, "${Key.system(of = theirRow)}|${zhName(theirRow)}")
        }
    }

    /**
     * The purchase's own rule (iOS's `RealStationIdentity`) on each boundary: two declared
     * stations with different names are two stations, one name on a viaduct and in a tunnel
     * keeps a level each, and one name on one side of the ground is one station.
     */
    @Test
    fun thePurchasesOwnRuleOnTheBoundaries() {
        fun proposed(key: String) = Levels.declared.getValue(key).level
        fun game(line: String, station: String) = checkNotNull(Level.declared(line = line, station = station)) { "$line|$station" }.level

        // Nishi-Umeda, the Yotsubashi Line's first stop, 300 m from Umeda: another station
        // by its names; with Umeda's it would be Umeda.
        val umeda = KansaiStationFace(setOf("梅田", "Umeda"), game("osakametro:M", "梅田"))
        val nishiUmeda = KansaiStationFace(setOf("西梅田", "Nishi-Umeda"), proposed("osakametro:Y|西梅田"), metres = 300)
        assertEquals(KansaiStationRelation.SEPARATE, nishiUmeda.relationTo(umeda))
        assertEquals(KansaiStationRelation.SAME, nishiUmeda.copy(realNames = setOf("梅田")).relationTo(umeda))

        // Nodahanshin, the Sennichimae Line's first stop, beside Hanshin's Noda: names are compared whole.
        val noda = KansaiStationFace(setOf("野田", "Noda"), proposed("hanshin:HS|野田"))
        val nodahanshin = KansaiStationFace(setOf("野田阪神", "Nodahanshin"), proposed("osakametro:S|野田阪神"), metres = 150)
        assertEquals(KansaiStationRelation.SEPARATE, nodahanshin.relationTo(noda))

        // Namba is not Osaka-Namba, 255 m away.
        val osakaNamba = KansaiStationFace(setOf("大阪難波", "Osaka-Namba"), game("kintetsu:A", "大阪難波"))
        val namba = KansaiStationFace(setOf("難波", "なんば", "Namba"), proposed("osakametro:S|難波"), metres = 255)
        assertEquals(KansaiStationRelation.SEPARATE, namba.relationTo(osakaNamba))

        // Kujo, 194 m apart under one name: the Chuo Line's viaduct and Hanshin's tunnel keep a level each.
        val hanshinKujo = KansaiStationFace(setOf("九條", "九条", "Kujo"), proposed("hanshin:HSN|九條"))
        val chuoKujo = KansaiStationFace(setOf("九條", "九条", "Kujo"), proposed("osakametro:C|九條"), metres = 194)
        assertEquals(KansaiStationRelation.OWN_LEVELS, chuoKujo.relationTo(hanshinKujo))

        // Tsuruhashi: the Sennichimae Line's tunnel under Kintetsu's viaduct keeps its
        // level; Kintetsu's and the Loop Line's, both viaducts, are one station.
        val tsuruhashi = setOf("鶴橋", "Tsuruhashi")
        val kintetsuTsuruhashi = KansaiStationFace(tsuruhashi, game("kintetsu:A", "鶴橋"))
        val loopTsuruhashi = KansaiStationFace(tsuruhashi, game("jrwest:O", "鶴橋"), metres = 54)
        val metroTsuruhashi = KansaiStationFace(tsuruhashi, proposed("osakametro:S|鶴橋"), metres = 100)
        assertEquals(KansaiStationRelation.OWN_LEVELS, metroTsuruhashi.relationTo(kintetsuTsuruhashi))
        assertEquals(KansaiStationRelation.SAME, loopTsuruhashi.relationTo(kintetsuTsuruhashi))

        // Sannomiya: Hanshin's tunnel and Hankyu's viaduct under one name keep a level each;
        // JR's Sannomiya is another name.
        val hanshinSannomiya = KansaiStationFace(setOf("神戶三宮", "神戸三宮", "Kobe-Sannomiya"), proposed("hanshin:HS|神戶三宮"))
        val hankyuSannomiya = KansaiStationFace(setOf("神戶三宮", "神戸三宮", "Kobe-sannomiya"), proposed("hankyu:HKKB|神戶三宮"), metres = 244)
        val jrSannomiya = KansaiStationFace(setOf("三之宮", "三ノ宮", "Sannomiya"), proposed("jrwest:A|三之宮"), metres = 126)
        assertEquals(KansaiStationRelation.OWN_LEVELS, hankyuSannomiya.relationTo(hanshinSannomiya))
        assertEquals(KansaiStationRelation.SEPARATE, jrSannomiya.relationTo(hanshinSannomiya))

        // Hanshin's and Hankyu's Osaka-Umeda bear one name: 530 m apart they are two
        // stations, and within the reach they would not be.
        val hankyuUmeda = KansaiStationFace(setOf("大阪梅田", "Osaka-umeda"), game("hankyu:HK", "大阪梅田"))
        val hanshinUmeda = KansaiStationFace(setOf("大阪梅田", "Osaka-Umeda"), game("hanshin:HS", "大阪梅田"), metres = 530)
        assertEquals(KansaiStationRelation.SEPARATE, hanshinUmeda.relationTo(hankyuUmeda))
        assertNotEquals(KansaiStationRelation.SEPARATE, hanshinUmeda.copy(metres = 400).relationTo(hankyuUmeda))

        // Sakuragawa, one name and both under the ground: one station to the purchase,
        // which is why it waits for a survey.
        val sakuragawa = KansaiStationFace(setOf("櫻川", "桜川", "Sakuragawa"), Level.UNDERGROUND)
        assertEquals(KansaiStationRelation.SAME, sakuragawa.copy(metres = 100).relationTo(sakuragawa))
        assertEquals(Safeguard.SurveyFirst, Boundary.WAVE3_B.first { it.name == "千日前線櫻川≠阪神櫻川" }.safeguard)
    }

    @Test
    fun theCheckerCatchesMerges() {
        fun assertMerges(line: Int, index: Int, natural: String, made: String) =
            assertFinds(Problem.Merged(natural, made), station(line, index) { it.copy(canonicalStationKey = made) })
        // Nishi-Umeda made the Midosuji Line's Umeda, and JR's Osaka.
        assertMerges(1, 0, "osakametro|西梅田", "osakametro|梅田")
        assertMerges(1, 0, "osakametro|西梅田", "jrwest|大阪")
        // Hanshin's Osaka-Umeda made Hankyu's.
        assertMerges(5, 0, "hanshin|大阪梅田", "hankyu|大阪梅田")
        // Hanshin's Kobe-Sannomiya made Hankyu's, and JR's Sannomiya.
        assertMerges(5, 31, "hanshin|神戶三宮", "hankyu|神戶三宮")
        assertMerges(5, 31, "hanshin|神戶三宮", "jrwest|三之宮")
        // The Sennichimae Line's Tsuruhashi made Kintetsu's, and the Chuo Line's Kujo Hanshin's.
        assertMerges(3, 8, "osakametro|鶴橋", "kintetsu|鶴橋")
        assertMerges(0, 5, "osakametro|九條", "hanshin|九條")
        // The two Tsuruhashi joined.
        val joined = Join("osakametro|鶴橋", listOf("osakametro:S|S19", "kintetsu:A|A04"), Kind.WITHIN_BATCH, inContract = false)
        assertFinds(Problem.Merged("osakametro|鶴橋", "kintetsu|鶴橋"), Checker(joins = Join.WAVE3_B + joined))
        // Nippombashi made Kintetsu-Nippombashi.
        assertMerges(2, 6, "osakametro|日本橋", "kintetsu|近鐵日本橋")
    }

    @Test
    fun theCheckerCatchesBoundariesLeftUnsafe() {
        // Nishi-Umeda not declared: nothing keeps a first stop from Umeda.
        assertFinds(Problem.MissingLevel("osakametro:Y|西梅田"), without("osakametro:Y|西梅田"))
        // A first stop kept apart by levels alone.
        val own = Safeguard.OwnLevels(ours = "osakametro:Y|西梅田", theirs = "osakametro:M|梅田")
        assertFinds(Problem.UnsafeBoundary("西梅田≠梅田"), boundary("西梅田≠梅田") { it.copy(safeguard = own) })
        // Hanshin's and Hankyu's Osaka-Umeda within the reach.
        val umeda = "阪神大阪梅田≠阪急大阪梅田"
        assertFinds(Problem.UnsafeBoundary(umeda), boundary(umeda) { it.copy(candidateMetres = 400) })
        // Hankyu's Kobe-Sannomiya laid under the ground like Hanshin's.
        assertFinds(Problem.UnsafeBoundary("阪神神戶三宮≠阪急神戶三宮"), levels("hankyu:HKKB|神戶三宮" to KansaiWave3BLevel(Level.UNDERGROUND, 0)))
        // One name said to be two.
        val sakuragawa = "千日前線櫻川≠阪神櫻川"
        assertFinds(Problem.UnsafeBoundary(sakuragawa), boundary(sakuragawa) { it.copy(safeguard = Safeguard.DistinctNames) })
        // Nodahanshin without Ebie declared.
        assertFinds(Problem.MissingLevel("jrwest:HZ|海老江"), without("jrwest:HZ|海老江"))
        // A boundary to a railway the map does not have, given a row.
        val tengachaya = "天下茶屋≠南海天下茶屋"
        assertFinds(Problem.UnsafeBoundary(tengachaya), boundary(tengachaya) { it.copy(theirRow = "nankai:NK|NK05") })
    }

    @Test
    fun safeguardsAtFirstStops() {
        val first = Spec.LINES.map { it.row(it.stations.first()) }
        assertEquals(
            listOf("osakametro:C|C09", "osakametro:Y|Y11", "osakametro:K|K11", "osakametro:S|S11", "kintetsu:A|A01", "hanshin:HS|HS01", "hanshin:HSN|HS09"),
            first,
        )
        val atFirstStops = Boundary.WAVE3_B.filter { it.ourRow in first || it.theirRow in first }
        assertEquals(15, atFirstStops.size)
        for (boundary in atFirstStops) assertTrue(boundary.name, boundary.safeguard.holdsAtAFirstStop)
        // Two stations of one system are kept apart only by declarations.
        val oneSystem = Boundary.WAVE3_B.filter { it.sameOperator }
        for (boundary in oneSystem) assertTrue(boundary.name, boundary.safeguard.isDeclaredLevels)
        assertEquals(listOf("西梅田≠梅田", "西梅田≠東梅田"), oneSystem.map { it.name })
    }

    // iOS's tests: readings

    @Test
    fun everyRiskyStationHasAReading() {
        val table = Pronunciation.japanese
        val entries = Pronunciation.entries
        assertEquals(77, entries.size)
        assertEquals(38, entries.count { it.risk == Risk.HIGH })
        assertEquals(38, entries.count { it.risk == Risk.MEDIUM })
        assertEquals(listOf("宇宙廣場"), entries.filter { it.risk == Risk.LOW }.map { it.zhKey })
        assertEquals(95, table.size)
        // Android: a station on two lines of the batch is the first's.
        assertEquals("osakametro:C", entries.single { it.zhKey == "九條" }.line)

        // Every name at risk, in either language, is given its reading.
        var risky = 0
        for (line in Spec.LINES) {
            for (station in line.stations) {
                if (station.ttsRisk == Risk.LOW) continue
                risky++
                for (name in listOf(station.zhKey, station.jaName)) {
                    assertEquals("${line.row(station)} $name", station.writtenTextJa, table[name])
                    assertTrue(name, Pronunciation.isHiragana(station.writtenTextJa.replace("・", "")))
                }
                assertTrue(line.row(station), Pronunciation.isHiragana(station.hiraganaReading))
            }
        }
        assertEquals(84, risky)
        for ((name, reading) in table) assertNull("$name reads as another key", table[reading])

        // The contract's rows of the batch read as the contract writes them.
        for (row in contractLines.filter { it["id"] in contracted }.flatMap { it.rows("stations") }) {
            val at = row["code"] as String
            val written = row["writtenText_ja"]
            if (written != row["ja"]) {
                assertEquals(at, written, table[row["stationKey"]])
                assertEquals(at, written, table[row["ja"]])
            } else {
                assertNull(at, table[row["stationKey"]])
            }
        }

        val samples = mapOf(
            "夢洲" to "ゆめしま", "弁天町" to "べんてんちょう", "九條" to "くじょう", "九条" to "くじょう", "堺筋本町" to "さかいすじほんまち",
            "天下茶屋" to "てんがちゃや", "日本橋" to "にっぽんばし", "惠美須町" to "えびすちょう", "恵美須町" to "えびすちょう", "鶴橋" to "つるはし",
            "小路" to "しょうじ", "北巽" to "きたたつみ", "瓢簞山" to "ひょうたんやま", "瓢箪山" to "ひょうたんやま", "額田" to "ぬかた", "石切" to "いしきり",
            "菖蒲池" to "あやめいけ", "大和西大寺" to "やまとさいだいじ", "新大宮" to "しんおおみや", "大物" to "だいもつ", "杭瀨" to "くいせ", "杭瀬" to "くいせ",
            "出屋敷" to "でやしき", "鳴尾・武庫川女子大前" to "なるお・むこがわじょしだいまえ", "宇宙廣場" to "こすもすくえあ", "コスモスクエア" to "こすもすくえあ",
        )
        assertEquals(samples, table.filterKeys { it in samples })
        // Gakuen-mae is read right from its name: it has a reading and needs no override.
        val gakuenmae = Spec.KINTETSU_NAMBA_NARA.stations.single { it.zhKey == "學園前" }
        assertEquals("がくえんまえ", gakuenmae.hiraganaReading)
        assertEquals("学園前", gakuenmae.writtenTextJa)
        assertNull(table["學園前"])
    }

    /**
     * The lines on sale are given what iOS's announcer says today, and no name of the batch
     * reads otherwise than the announcer reads it.
     */
    @Test
    fun readingsAgreeWithTheAnnouncer() {
        for (line in Spec.LINES) {
            for (station in line.stations) {
                val at = line.row(station)
                for (name in listOf(station.zhKey, station.jaName)) {
                    val spoken = KansaiWiringSources.spoken(name)
                    assertTrue("$at $name: $spoken", spoken == name || spoken == station.writtenTextJa)
                }
                // Tsuruhashi is rated here for the Sennichimae Line; the announcer has no entry for it yet.
                if (line.source != Source.OnSale || station.ttsRisk == Risk.LOW || station.zhKey == "鶴橋") continue
                assertEquals(at, station.writtenTextJa, KansaiWiringSources.spoken(station.zhKey))
            }
        }
        assertEquals("鶴橋", KansaiWiringSources.spoken("鶴橋"))
    }

    @Test
    fun hiragana() {
        for (text in listOf("どーむまえ", "あまがさきせんたーぷーるまえ")) assertTrue(text, Pronunciation.isHiragana(text))
        for (text in listOf("", "ーまえ", "まえー", "どーーむ", "ドーム前", "なるお・むこがわ")) assertFalse(text, Pronunciation.isHiragana(text))
        // Android: the edges.
        for (text in listOf("ぁ", "\u3096", "あーいーう")) assertTrue(text, Pronunciation.isHiragana(text))
        for (text in listOf("ー", "\u3040", "\u3097", "\u309F", "あ い")) assertFalse(text, Pronunciation.isHiragana(text))
    }

    // Android: held to the Swift file

    private val swift = KansaiSwiftParity(KansaiWiringSources.swift("Sources/GamePresentation/KansaiWave3BWiringSpec.swift"))

    @Test
    fun everySwiftTestIsHere() {
        assertEquals(emptySet<String>(), KansaiWiringSources.missingTests("KansaiWave3BWiringTests", 27, javaClass))
    }

    @Test
    fun everySwiftTypeAndCaseIsHere() {
        swift.assertTypes(types = 30, structs = 15)
        swift.assertCases()
    }

    @Test
    fun everySwiftConstantAndTableIsTheSame() {
        swift.assertConstants(constants = 35, computed = listOf("declared", "existing", "entries", "japanese"))
    }

    /** What no table shows: the rules. See KansaiWave3AWiringSpecTest's own lock for what to do when one is not the same. */
    @Test
    fun theSwiftCodeIsTheOneThisWasPortedFrom() {
        KansaiWiringSources.assertLock("Sources/GamePresentation/KansaiWave3BWiringSpec.swift", "a16c12393689aef9dccedebed8e68bc0309a3e30bde0162af2bdbf90a8d282a2")
        KansaiWiringSources.assertLock("Tests/GamePresentationStandaloneTests/KansaiWave3BWiringTests.swift", "54e7beff8719589ffa8df99e157691a1834994fb79866456687f8c7c5c806e63")
    }

    @Test
    fun theSpecIsWholeNumbersAndComposedText() {
        KansaiWiringSources.assertPlain("KansaiWave3BWiringSpec")
    }

    /** A key with no separator is its own head and its own tail, and only the first one parts it. */
    @Test
    fun keysComeApartAtTheFirstSeparator() {
        assertEquals(listOf("a", "a:b", "a:b", "c|d"), "a:b|c|d".let { listOf(Key.system(of = it), Key.line(of = it), Key.bodyOperator(of = it), Key.name(of = it)) })
        assertEquals(listOf("a", "a", "a", "a"), "a".let { listOf(Key.system(of = it), Key.line(of = it), Key.bodyOperator(of = it), Key.name(of = it)) })
        assertEquals(listOf("", "", "", ""), "|".let { listOf(Key.system(of = it), Key.line(of = it), Key.bodyOperator(of = it), Key.name(of = it)) })
    }

    // Android: every rule broken

    /**
     * Each breakage with everything the checks say of it, in order. The lists are what the
     * Swift checker itself printed for the same breakage: iOS's own tests only ask whether
     * one problem is among them.
     */
    private val breakages: List<Pair<Checker, List<Problem>>> by lazy { rowAndLevelBreakages() + boundaryAndNambaBreakages() }

    private fun rowAndLevelBreakages(): List<Pair<Checker, List<Problem>>> = listOf(
        // A code twice.
        line(3) { it.copy(stations = it.stations + it.stations[0]) } to listOf(
            Problem.DuplicateCode("osakametro:S|S11"), Problem.CountMismatch("rows 119"), Problem.CountMismatch("new 39"),
            Problem.CountMismatch("new rows sharing a body"), Problem.CountMismatch("osakametro:S"), Problem.JoinBroken("osakametro|野田阪神"),
        ),
        // No reading.
        station(2, 9) { it.copy(hiraganaReading = "") } to listOf(Problem.EmptyField("osakametro:K|K20"), Problem.NotHiragana("osakametro:K|K20")),
        // A katakana reading.
        station(0, 0) { it.copy(hiraganaReading = "ユメシマ") } to listOf(Problem.NotHiragana("osakametro:C|C09")),
        // Nothing for the voice to say.
        station(0, 1) { it.copy(spokenJa = " ") } to listOf(Problem.EmptyField("osakametro:C|C10")),
        // A line on sale builds.
        station(4, 0) { it.copy(status = Status.NEW) } to listOf(
            Problem.CountMismatch("kintetsu:A|A01"), Problem.CountMismatch("new 39"), Problem.CountMismatch("kintetsu:A"),
            Problem.CountMismatch("first built 42"),
        ),
        // A line on another line's power.
        line(3) { it.copy(traction = Traction.OVERHEAD1500) } to listOf(Problem.TractionMismatch("osakametro:S")),
        // The Sakaisuji Line on a third rail.
        line(2) { it.copy(traction = Traction.THIRD_RAIL750) } to listOf(Problem.TractionMismatch("osakametro:K")),
        // Two new rows of one body.
        station(0, 3) { it.copy(canonicalStationKey = "osakametro|大阪港") } to listOf(
            Problem.Merged("osakametro|朝潮橋", "osakametro|大阪港"), Problem.CountMismatch("new rows sharing a body"),
            Problem.CountMismatch("first built 40"), Problem.JoinBroken("osakametro|大阪港"),
        ),
        // Tsuruhashi read two ways.
        station(3, 8) { it.copy(hiraganaReading = "かくきょう") } to listOf(Problem.ReadingConflict("鶴橋")),
        // Tsuruhashi at two risks.
        station(3, 8) { it.copy(ttsRisk = Risk.LOW) } to listOf(Problem.ReadingConflict("鶴橋")),
        // Two stations of one Japanese name.
        station(3, 9) { it.copy(jaName = "鶴橋") } to listOf(Problem.ReadingConflict("鶴橋")),
        // Nishi-Umeda made the Midosuji Line's Umeda.
        station(1, 0) { it.copy(canonicalStationKey = "osakametro|梅田") } to listOf(Problem.Merged("osakametro|西梅田", "osakametro|梅田")),
        // Nishi-Umeda made JR's Osaka.
        station(1, 0) { it.copy(canonicalStationKey = "jrwest|大阪") } to listOf(Problem.Merged("osakametro|西梅田", "jrwest|大阪")),
        // Hanshin's Osaka-Umeda made Hankyu's.
        station(5, 0) { it.copy(canonicalStationKey = "hankyu|大阪梅田") } to listOf(Problem.Merged("hanshin|大阪梅田", "hankyu|大阪梅田")),
        // Hanshin's Kobe-Sannomiya made Hankyu's.
        station(5, 31) { it.copy(canonicalStationKey = "hankyu|神戶三宮") } to listOf(Problem.Merged("hanshin|神戶三宮", "hankyu|神戶三宮")),
        // Hanshin's Kobe-Sannomiya made JR's Sannomiya.
        station(5, 31) { it.copy(canonicalStationKey = "jrwest|三之宮") } to listOf(Problem.Merged("hanshin|神戶三宮", "jrwest|三之宮")),
        // The Sennichimae Line's Tsuruhashi made Kintetsu's.
        station(3, 8) { it.copy(canonicalStationKey = "kintetsu|鶴橋") } to listOf(
            Problem.Merged("osakametro|鶴橋", "kintetsu|鶴橋"), Problem.JoinBroken("kintetsu|鶴橋"),
        ),
        // The Chuo Line's Kujo made Hanshin's.
        station(0, 5) { it.copy(canonicalStationKey = "hanshin|九條") } to listOf(
            Problem.Merged("osakametro|九條", "hanshin|九條"), Problem.JoinBroken("hanshin|九條"),
        ),
        // Nippombashi made Kintetsu-Nippombashi.
        station(2, 6) { it.copy(canonicalStationKey = "kintetsu|近鐵日本橋") } to listOf(
            Problem.Merged("osakametro|日本橋", "kintetsu|近鐵日本橋"), Problem.JoinBroken("osakametro:K|K17"),
            Problem.JoinBroken("osakametro|日本橋"), Problem.JoinBroken("kintetsu|近鐵日本橋"), Problem.ThroughBroken("leg 0"),
        ),
        // The Sennichimae Line's Namba made Osaka-Namba.
        station(3, 5) { it.copy(canonicalStationKey = "hanshin|大阪難波") } to listOf(
            Problem.Merged("osakametro|難波", "hanshin|大阪難波"), Problem.JoinBroken("osakametro:S|S16"), Problem.JoinBroken("hanshin|大阪難波"),
            Problem.Merged("osakametro|難波", "osakametro:S|難波"),
        ),
        // Hanshin's Osaka-Namba made Osaka Metro's Namba.
        station(6, 10) { it.copy(canonicalStationKey = "osakametro|難波") } to listOf(
            Problem.Merged("hanshin|大阪難波", "osakametro|難波"), Problem.JoinBroken("osakametro|難波"),
            Problem.Merged("hanshin|大阪難波", "hanshin:HSN|大阪難波"),
        ),
        // A second Awaji, Osaka Metro's.
        station(2, 1) { it.copy(canonicalStationKey = "osakametro|淡路") } to listOf(
            Problem.Merged("osakametro|扇町", "osakametro|淡路"), Problem.ThroughBroken("leg 0"), Problem.DuplicateStation("osakametro|淡路"),
        ),
        // The two Tsuruhashi joined.
        Checker(joins = Join.WAVE3_B + Join("osakametro|鶴橋", listOf("osakametro:S|S19", "kintetsu:A|A04"), Kind.WITHIN_BATCH, inContract = false)) to listOf(
            Problem.JoinBroken("kintetsu:A|A04"), Problem.JoinBroken("osakametro|鶴橋"), Problem.Merged("osakametro|鶴橋", "kintetsu|鶴橋"),
        ),
        // Kintetsu's Osaka-Namba joined to Namba.
        Checker(joins = Join.WAVE3_B + Join("osakametro|難波", listOf("osakametro:Y|Y15", "kintetsu:A|A01"), Kind.EXISTING_LINE, inContract = false)) to listOf(
            Problem.JoinBroken("kintetsu:A|A01"), Problem.JoinBroken("osakametro|難波"), Problem.Merged("osakametro|難波", "kintetsu|大阪難波"),
        ),
        // Hankyu's own Tenjimbashisuji 6-chome.
        Checker(joins = Join.WAVE3_B + Join("hankyu|天神橋筋六丁目", listOf("osakametro:K|K11"), Kind.OTHER_WAVE, inContract = false)) to listOf(
            Problem.JoinBroken("osakametro:K|K11"), Problem.JoinBroken("hankyu|天神橋筋六丁目"), Problem.DuplicateStation("hankyu|天神橋筋六丁目"),
        ),
        // Awaza's join gone.
        Checker(joins = Join.WAVE3_B.filterNot { it.canonicalStationKey == "osakametro|阿波座" }) to listOf(
            Problem.UnjoinedRow("osakametro:S|S13"), Problem.JoinBroken("osakametro|阿波座"),
        ),
        // Amagasaki's join gone: a line on sale needs none, two rows of one body do.
        Checker(joins = Join.WAVE3_B - Join.WAVE3_B[11]) to listOf(Problem.JoinBroken("hanshin|尼崎")),
        // The boundary station's join gone.
        Checker(joins = Join.WAVE3_B - Join.WAVE3_B[7]) to listOf(
            Problem.CountMismatch("first built 40"), Problem.UnjoinedRow("osakametro:K|K11"), Problem.JoinBroken("osakametro|天神橋筋六丁目"),
        ),
        // A join of a row that is not there.
        join(4) { it.copy(members = listOf("osakametro:C|C17", "osakametro:K|K99")) } to listOf(
            Problem.JoinBroken("osakametro:K|K99"), Problem.UnjoinedRow("osakametro:K|K15"), Problem.JoinBroken("osakametro|堺筋本町"),
        ),
        // A join with no row of the batch.
        join(10) { it.copy(members = listOf("osakametro:M|M22")) } to listOf(
            Problem.JoinBroken("osakametro|動物園前"), Problem.UnjoinedRow("osakametro:K|K19"),
        ),
        // Awaza built twice.
        station(3, 2) { it.copy(status = Status.NEW) } to listOf(
            Problem.CountMismatch("new 39"), Problem.CountMismatch("new rows sharing a body"), Problem.CountMismatch("osakametro:S"),
            Problem.JoinBroken("osakametro|阿波座"),
        ),
        // Awaza built by nobody.
        station(0, 6) { it.copy(status = Status.SHARED) } to listOf(
            Problem.CountMismatch("new 37"), Problem.CountMismatch("osakametro:C"), Problem.CountMismatch("first built 40"),
            Problem.JoinBroken("osakametro|阿波座"),
        ),
        // Tanimachi 4-chome built elsewhere.
        station(0, 9) { it.copy(status = Status.SHARED) } to listOf(
            Problem.CountMismatch("new 37"), Problem.CountMismatch("osakametro:C"), Problem.CountMismatch("first built 40"),
            Problem.JoinBroken("osakametro|谷町四丁目"),
        ),
        // Tanimachi 9-chome built here.
        station(3, 7) { it.copy(status = Status.NEW) } to listOf(
            Problem.CountMismatch("new 39"), Problem.CountMismatch("osakametro:S"), Problem.JoinBroken("osakametro|谷町九丁目"),
        ),
        // Hommachi built again.
        station(1, 2) { it.copy(status = Status.NEW) } to listOf(
            Problem.CountMismatch("new 39"), Problem.CountMismatch("osakametro:Y"), Problem.CountMismatch("first built 42"),
            Problem.JoinBroken("osakametro|本町"),
        ),
        // The game declares Namba another way.
        Checker(existingLevels = Levels.existing + ("osakametro:Y|難波" to KansaiWave3BLevel(Level.UNDERGROUND, 1))) to listOf(
            Problem.LevelConflict("osakametro:Y|難波"),
        ),
        // Sakaisuji-Hommachi declared.
        levels("osakametro:C|堺筋本町" to KansaiWave3BLevel(Level.UNDERGROUND, 0)) to listOf(Problem.MustStayUndeclared("osakametro:C|堺筋本町")),
        // A crossing declared before its survey.
        levels("osakametro:K|堺筋本町" to KansaiWave3BLevel(Level.UNDERGROUND, 1)) to listOf(Problem.MustStayUndeclared("osakametro:K|堺筋本町")),
        // The game declares Daikokucho.
        Checker(existingLevels = Levels.existing + ("osakametro:M|大國町" to KansaiWave3BLevel(Level.UNDERGROUND, 0))) to listOf(
            Problem.MustStayUndeclared("osakametro:M|大國町"),
        ),
        // Levels of stations a line does not have: in the keys' order, then the lists'.
        Checker(
            levels = Levels.declared + listOf("osakametro:S|梅田", "hanshin:HS|梅田").associateWith { KansaiWave3BLevel(Level.UNDERGROUND, 0) },
            undeclared = Levels.UNDECLARED + "osakametro:Y|梅田", surveyFirst = Levels.SURVEY_FIRST + "osakametro:K|梅田",
        ) to listOf(
            Problem.UnknownStation("hanshin:HS|梅田"), Problem.UnknownStation("osakametro:S|梅田"), Problem.UnknownStation("osakametro:Y|梅田"),
            Problem.UnknownStation("osakametro:K|梅田"),
        ),
        // The Sennichimae Line on a viaduct at Tsuruhashi.
        levels("osakametro:S|鶴橋" to KansaiWave3BLevel(Level.ELEVATED, 0)) to listOf(
            Problem.WrongOrder("鶴橋"), Problem.UnsafeBoundary("千日前線鶴橋≠近鐵鶴橋"), Problem.UnsafeBoundary("千日前線鶴橋≠JR鶴橋"),
        ),
        // Both of Kujo's on viaducts.
        levels("hanshin:HSN|九條" to KansaiWave3BLevel(Level.ELEVATED, 0)) to listOf(Problem.WrongOrder("九條"), Problem.UnsafeBoundary("中央線九條≠阪神九條")),
        // The Chuo Line's Hommachi over the others': the level goes before the tier.
        levels("osakametro:C|本町" to KansaiWave3BLevel(Level.GROUND, -9)) to listOf(Problem.WrongOrder("本町")),
        // Nippombashi's two on one storey.
        levels("osakametro:S|日本橋" to KansaiWave3BLevel(Level.UNDERGROUND, 0)) to listOf(Problem.WrongOrder("日本橋")),
        // Hanshin's Kujo not declared.
        without("hanshin:HSN|九條") to listOf(Problem.MissingLevel("hanshin:HSN|九條")),
        // The upper of an order not declared.
        without("osakametro:K|日本橋") to listOf(Problem.MissingLevel("osakametro:K|日本橋")),
        // Neither of an order declared: the lower is named.
        without("osakametro:K|日本橋", "osakametro:S|日本橋") to listOf(Problem.MissingLevel("osakametro:S|日本橋")),
        // Nishi-Umeda not declared.
        without("osakametro:Y|西梅田") to listOf(Problem.MissingLevel("osakametro:Y|西梅田")),
        // Nodahanshin without Ebie declared.
        without("jrwest:HZ|海老江") to listOf(Problem.MissingLevel("jrwest:HZ|海老江")),
        // Hankyu's Kobe-Sannomiya under the ground like Hanshin's.
        levels("hankyu:HKKB|神戶三宮" to KansaiWave3BLevel(Level.UNDERGROUND, 0)) to listOf(Problem.UnsafeBoundary("阪神神戶三宮≠阪急神戶三宮")),
        // Hankyu's Kobe-Sannomiya on the ground.
        levels("hankyu:HKKB|神戶三宮" to KansaiWave3BLevel(Level.GROUND, 0)) to listOf(Problem.UnsafeBoundary("阪神神戶三宮≠阪急神戶三宮")),
    )

    private fun boundaryAndNambaBreakages(): List<Pair<Checker, List<Problem>>> = listOf(
        // A first stop kept apart by levels alone.
        boundary("西梅田≠梅田") { it.copy(safeguard = Safeguard.OwnLevels(ours = "osakametro:Y|西梅田", theirs = "osakametro:M|梅田")) } to listOf(
            Problem.UnsafeBoundary("西梅田≠梅田"),
        ),
        // Two stations of one system said to have distinct names.
        boundary("西梅田≠東梅田") { it.copy(safeguard = Safeguard.DistinctNames) } to listOf(Problem.UnsafeBoundary("西梅田≠東梅田")),
        // Two stations of one system beyond the reach.
        boundary("西梅田≠東梅田") { it.copy(safeguard = Safeguard.BeyondReach, candidateMetres = 451) } to emptyList(),
        // Two stations of one system at the reach.
        boundary("西梅田≠東梅田") { it.copy(safeguard = Safeguard.BeyondReach, candidateMetres = 450) } to listOf(Problem.UnsafeBoundary("西梅田≠東梅田")),
        // Hanshin's and Hankyu's Osaka-Umeda within the reach.
        boundary("阪神大阪梅田≠阪急大阪梅田") { it.copy(candidateMetres = 400) } to listOf(Problem.UnsafeBoundary("阪神大阪梅田≠阪急大阪梅田")),
        // Beyond the reach, and nobody measured it.
        boundary("阪神尼崎≠JR尼崎") { it.copy(candidateMetres = null) } to listOf(Problem.UnsafeBoundary("阪神尼崎≠JR尼崎")),
        // Declared levels under one name.
        boundary("阪神神戶三宮≠阪急神戶三宮") { it.copy(safeguard = Safeguard.DeclaredLevels(ours = "hanshin:HS|神戶三宮", theirs = "hankyu:HKKB|神戶三宮")) } to listOf(
            Problem.UnsafeBoundary("阪神神戶三宮≠阪急神戶三宮"),
        ),
        // One name said to be two.
        boundary("千日前線櫻川≠阪神櫻川") { it.copy(safeguard = Safeguard.DistinctNames) } to listOf(Problem.UnsafeBoundary("千日前線櫻川≠阪神櫻川")),
        // A survey still to come that has been made.
        boundary("千日前線今里≠近鐵今里") { it.copy(candidateMetres = 100) } to listOf(Problem.UnsafeBoundary("千日前線今里≠近鐵今里")),
        // A boundary to a railway the map does not have, given a row.
        boundary("天下茶屋≠南海天下茶屋") { it.copy(theirRow = "nankai:NK|NK05") } to listOf(Problem.UnsafeBoundary("天下茶屋≠南海天下茶屋")),
        // A boundary's rows that are not there.
        boundary("野田阪神≠阪神野田") { it.copy(ourRow = "osakametro:S|S99", theirRow = "hanshin:HS|HS99") } to listOf(
            Problem.JoinBroken("osakametro:S|S99"), Problem.JoinBroken("hanshin:HS|HS99"),
        ),
        // A boundary's rows of other stations.
        boundary("野田阪神≠阪神野田") { it.copy(ourRow = "osakametro:S|S12", theirRow = "hanshin:HS|HS04") } to listOf(
            Problem.Merged("osakametro|野田阪神", "osakametro|玉川"), Problem.Merged("hanshin|野田", "hanshin|淀川"),
        ),
        // A boundary of one station.
        boundary("玉川≠JR野田") { it.copy(theirs = "osakametro|玉川") } to listOf(
            Problem.Merged("osakametro|玉川", "osakametro|玉川"), Problem.UnsafeBoundary("玉川≠JR野田"),
        ),
        // Their row a first stop.
        boundary("阪神巨蛋前≠JR大正") { it.copy(theirRow = "hanshin:HS|HS01") } to listOf(
            Problem.Merged("jrwest|大正", "hanshin|大阪梅田"), Problem.UnsafeBoundary("阪神巨蛋前≠JR大正"),
        ),
        // A group that names a station twice.
        Checker(separateGroups = Boundary.SEPARATE_GROUPS.with(1) { it + "osakametro|難波" }) to listOf(
            Problem.Merged("osakametro|難波", "osakametro|難波"),
        ),
        // The Sakaisuji Line said to run on a third rail.
        through { it.copy(traction = it.traction + ("osakametro:K" to Traction.THIRD_RAIL750)) } to listOf(
            Problem.ThroughBroken("osakametro:K+hankyu:HK"), Problem.TractionMismatch("osakametro:K"),
        ),
        // The Sakaisuji Line gone.
        Checker(lines = Spec.LINES - Spec.SAKAISUJI) to listOf(
            Problem.CountMismatch("rows 108"), Problem.CountMismatch("new 32"), Problem.CountMismatch("first built 33"),
            Problem.JoinBroken("osakametro|日本橋"), Problem.JoinBroken("osakametro|天神橋筋六丁目"), Problem.JoinBroken("osakametro|南森町"),
            Problem.JoinBroken("osakametro|動物園前"), Problem.JoinBroken("osakametro:K|K17"), Problem.JoinBroken("osakametro:K|K20"),
            Problem.ThroughBroken("osakametro:K"),
        ),
        // Awaji given a level.
        levels("hankyu:HK|淡路" to KansaiWave3BLevel(Level.GROUND, 0)) to listOf(Problem.MustStayUndeclared("hankyu:HK|淡路")),
        // The game declares Awaji.
        Checker(existingLevels = Levels.existing + ("hankyu:HK|淡路" to KansaiWave3BLevel(Level.GROUND, 0))) to listOf(
            Problem.MustStayUndeclared("hankyu:HK|淡路"),
        ),
        // Awaji no longer left out.
        Checker(undeclared = Levels.UNDECLARED.dropLast(1)) to listOf(Problem.MustStayUndeclared("hankyu:HK|淡路")),
        // Awaji said to be Osaka Metro's.
        through { it.copy(mergeStation = "osakametro|淡路") } to listOf(Problem.DuplicateStation("osakametro|淡路")),
        // The trains come onto the Kyoto Line somewhere else.
        through { it.copy(mergeStation = "hankyu|相川") } to listOf(
            Problem.MustStayUndeclared("hankyu:HK|相川"), Problem.ThroughBroken("高槻市"), Problem.ThroughBroken("北千里"),
        ),
        // The boundary no longer the Sakaisuji Line's first station.
        through { it.copy(boundaryStation = "osakametro|扇町") } to listOf(
            Problem.ThroughBroken("osakametro|扇町"), Problem.JoinBroken("osakametro|扇町"), Problem.ThroughBroken("高槻市"),
            Problem.ThroughBroken("北千里"),
        ),
        // A call at a station of Osaka Metro's on Hankyu's track.
        leg(2) { it.copy(calls = it.calls.with(1) { "osakametro|上新庄" }) } to listOf(Problem.DuplicateStation("osakametro|上新庄")),
        // A call skipped on the Sakaisuji Line.
        leg(0) { it.copy(calls = it.calls - "osakametro|動物園前") } to listOf(Problem.ThroughBroken("leg 0")),
        // A leg that ends short.
        leg(2) { it.copy(calls = it.calls.dropLast(1)) } to listOf(Problem.ThroughBroken("leg 2")),
        // A leg with a line and no calls.
        leg(2) { it.copy(calls = emptyList()) } to listOf(Problem.ThroughBroken("leg 2")),
        // A leg on a line the map is said not to have.
        leg(2) { it.copy(standing = Standing.NOT_ON_MAP) } to listOf(Problem.ThroughBroken("leg 2")),
        // A leg on another railway's line.
        leg(2) { it.copy(hostLine = "hanshin:HS") } to listOf(Problem.ThroughBroken("leg 2")),
        // A leg on sale with no line.
        leg(1) { it.copy(standing = Standing.ON_SALE) } to listOf(Problem.ThroughBroken("leg 1")),
        // Calls where the map has no line.
        leg(3) { it.copy(calls = listOf("hankyu|淡路", "hankyu|北千里")) } to listOf(Problem.ThroughBroken("leg 3")),
        // The Senri Line said to be Osaka Metro's.
        leg(1) { it.copy(trackOwner = "osakametro") } to listOf(Problem.ThroughBroken("高槻市"), Problem.ThroughBroken("北千里")),
        // A route that skips the Senri Line.
        route(0) { it.copy(legs = listOf(0, 2)) } to listOf(Problem.ThroughBroken("高槻市")),
        // A route over a leg that is not there.
        route(1) { it.copy(legs = listOf(0, 1, 4)) } to listOf(Problem.ThroughBroken("北千里")),
        // A route over no leg.
        route(1) { it.copy(legs = emptyList()) } to listOf(Problem.ThroughBroken("北千里")),
        // A route to somewhere else.
        route(0) { it.copy(destination = "茨木市") } to listOf(Problem.ThroughBroken("茨木市")),
        // A route that does not start on the Sakaisuji Line.
        route(0) { it.copy(legs = listOf(1, 2)) } to listOf(Problem.ThroughBroken("高槻市")),
        // Nankai's Namba said to be Osaka Metro's.
        link(4) { it.copy(relation = Relation.SAME_STATION) } to listOf(Problem.Merged("osakametro|難波", "nankai|難波")),
        // Nankai's Namba under the ground.
        member(6) { it.copy(level = Level.UNDERGROUND) } to listOf(
            Problem.LevelConflict("nankai:NK|難波"), Problem.Merged("osakametro|難波", "nankai|難波"),
        ),
        // Nankai's Namba on the ground.
        member(6) { it.copy(level = Level.GROUND) } to listOf(Problem.LevelConflict("nankai:NK|難波"), Problem.Merged("osakametro|難波", "nankai|難波")),
        // The Sennichimae Line on the Midosuji Line's storey.
        member(2) { it.copy(tier = 0) } to listOf(Problem.LevelConflict("osakametro:S|難波")),
        // Osaka-Namba's two names on two storeys.
        member(4) { it.copy(tier = 1) } to listOf(Problem.LevelConflict("kintetsu:A|大阪難波")),
        // Osaka-Namba's two names across each other.
        member(4) { it.copy(axis = Axis.NORTH_SOUTH) } to listOf(Problem.LevelConflict("kintetsu:A|大阪難波")),
        // A member of another operator's station.
        member(3) { it.copy(stationBody = "kintetsu|大阪難波") } to listOf(
            Problem.Merged("kintetsu|大阪難波", "hanshin:HSN|大阪難波"), Problem.JoinBroken("hanshin|大阪難波+kintetsu|大阪難波"),
            Problem.JoinBroken("osakametro|難波+hanshin|大阪難波"), Problem.JoinBroken("hanshin|大阪難波+jrwest|JR難波"),
            Problem.JoinBroken("hanshin|大阪難波+nankai|難波"),
        ),
        // A member nobody declares.
        member(5) { it.copy(standing = Standing.ON_SALE) } to listOf(Problem.MissingLevel("jrwest:Q|JR難波")),
        // Two stations with no link between them.
        namba { it.copy(links = it.links.dropLast(1)) } to listOf(Problem.JoinBroken("jrwest|JR難波+nankai|難波")),
        // Two stations linked twice.
        namba { it.copy(links = it.links + Link("nankai|難波", "jrwest|JR難波", Relation.TRANSFER, null)) } to listOf(
            Problem.JoinBroken("jrwest|JR難波+nankai|難波"),
        ),
        // A link to itself, and one out of the complex.
        namba { it.copy(links = it.links + listOf("nankai|難波", "osakametro|梅田").map { b -> Link("nankai|難波", b, Relation.TRANSFER, null) }) } to listOf(
            Problem.JoinBroken("nankai|難波+nankai|難波"), Problem.JoinBroken("nankai|難波+osakametro|梅田"),
        ),
        // One set of platforms apart.
        link(0) { it.copy(candidateMetres = 5) } to listOf(Problem.UnsafeBoundary("hanshin|大阪難波+kintetsu|大阪難波")),
        // One set of platforms not measured.
        link(0) { it.copy(candidateMetres = null) } to listOf(Problem.UnsafeBoundary("hanshin|大阪難波+kintetsu|大阪難波")),
        // Platforms on two powers said to be one set.
        link(2) { it.copy(relation = Relation.CO_BUILT_THROUGH, candidateMetres = 0) } to listOf(
            Problem.LevelConflict("kintetsu:A|大阪難波"), Problem.TractionMismatch("kintetsu:A"),
        ),
        // Platforms of a line nobody knows the power of.
        namba { it.copy(links = it.links.with(6) { link -> link.copy(relation = Relation.CO_BUILT_THROUGH) }.with(9) { link -> link.copy(relation = Relation.CO_BUILT_THROUGH) }) } to listOf(
            Problem.LevelConflict("nankai:NK|難波"), Problem.TractionMismatch("nankai:NK"), Problem.UnsafeBoundary("hanshin|大阪難波+nankai|難波"),
            Problem.UnsafeBoundary("jrwest|JR難波+nankai|難波"),
        ),
        // No line at all.
        Checker(lines = emptyList()) to listOf(
            Problem.CountMismatch("rows 0"), Problem.CountMismatch("new 0"), Problem.CountMismatch("first built 0"),
            Problem.JoinBroken("osakametro|本町"), Problem.JoinBroken("osakametro|難波"), Problem.JoinBroken("osakametro|大國町"),
            Problem.JoinBroken("osakametro|谷町四丁目"), Problem.JoinBroken("osakametro|堺筋本町"), Problem.JoinBroken("osakametro|阿波座"),
            Problem.JoinBroken("osakametro|日本橋"), Problem.JoinBroken("osakametro|天神橋筋六丁目"), Problem.JoinBroken("osakametro|南森町"),
            Problem.JoinBroken("osakametro|谷町九丁目"), Problem.JoinBroken("osakametro|動物園前"), Problem.JoinBroken("hanshin|尼崎"),
            Problem.JoinBroken("hanshin|大物"), Problem.JoinBroken("osakametro:Y|Y11"), Problem.JoinBroken("hanshin:HS|HS01"),
            Problem.JoinBroken("osakametro:Y|Y15"), Problem.JoinBroken("osakametro:S|S16"), Problem.JoinBroken("hanshin:HSN|HS41"),
            Problem.JoinBroken("kintetsu:A|A01"), Problem.JoinBroken("hanshin:HS|HS32"), Problem.JoinBroken("osakametro:S|S19"),
            Problem.JoinBroken("osakametro:C|C14"), Problem.JoinBroken("osakametro:K|K17"), Problem.JoinBroken("osakametro:K|K20"),
            Problem.JoinBroken("osakametro:S|S11"), Problem.JoinBroken("osakametro:S|S12"), Problem.JoinBroken("hanshin:HS|HS03"),
            Problem.JoinBroken("hanshin:HSN|HS43"), Problem.JoinBroken("osakametro:S|S15"), Problem.JoinBroken("osakametro:S|S20"),
            Problem.JoinBroken("hanshin:HS|HS09"), Problem.ThroughBroken("osakametro:K"),
        ),
    )

    @Test
    fun everyBreakageIsReportedInFull() {
        assertBreakages(breakages.map { (checker, expected) -> expected to checker.problems() })
        val found = breakages.flatMap { it.second }.map { it.javaClass.simpleName }.toSet()
        assertEquals(Problem::class.java.declaredClasses.map { it.simpleName }.toSet(), found)
    }
}

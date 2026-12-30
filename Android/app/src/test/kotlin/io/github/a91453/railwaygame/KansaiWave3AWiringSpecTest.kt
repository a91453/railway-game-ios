package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import java.security.MessageDigest
import java.text.Normalizer
import kotlin.math.PI
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt
import io.github.a91453.railwaygame.KansaiWave3AFleetPlan as Fleet
import io.github.a91453.railwaygame.KansaiWave3AJoin as Join
import io.github.a91453.railwaygame.KansaiWave3AJoin.Kind as Kind
import io.github.a91453.railwaygame.KansaiWave3APronunciationOverrides as Pronunciation
import io.github.a91453.railwaygame.KansaiWave3ARealTrackLevel as Level
import io.github.a91453.railwaygame.KansaiWave3AStationBoundaryChecker as Checker
import io.github.a91453.railwaygame.KansaiWave3AStationStatus as Status
import io.github.a91453.railwaygame.KansaiWave3ATTSRisk as Risk
import io.github.a91453.railwaygame.KansaiWave3ATrackLevels as Levels
import io.github.a91453.railwaygame.KansaiWave3AWiringProblem as Problem
import io.github.a91453.railwaygame.KansaiWave3AWiringSpec as Spec

/**
 * Decision 2113: the Android copy of iOS's decision 1380. First iOS's own cases
 * (`Tests/GamePresentationStandaloneTests/KansaiWave3AWiringTests.swift`), against the same
 * JSON contract; then Android's: the Swift file read as text and held to the Kotlin
 * tables, types and constants, and every rule of the checker broken.
 */
class KansaiWave3AWiringSpecTest {
    private val lineIDs = listOf("kitaosaka:NB", "hankyu:HKKB", "hankyu:HKTB", "osakametro:T")

    private val contract = KansaiWiringSources.json("tools/kansai-map/kansai_wave3_spec.json")
    private val contractLines = contract.rows("lines")

    /** Every row of every line of the contract, by `<line>|<code>`. */
    private val contractRows: Map<String, Map<String, Any?>> =
        contractLines.flatMap { line -> line.rows("stations").map { "${line["id"]}|${it["code"]}" to it } }.toMap()

    @Suppress("UNCHECKED_CAST")
    private val shared = contract["shared"] as Map<String, List<String>>

    private fun ofTheWave(key: String) = lineIDs.any { key.startsWith("$it|") }

    // iOS's tests: rows

    @Test
    fun theFourLinesMatchTheContractRowByRow() {
        val wave = contractLines.filter { it["wave"] == "3A" }
        assertEquals(lineIDs, wave.map { it["id"] })
        assertEquals(lineIDs, Spec.LINES.map { it.id })
        for ((json, line) in wave.zip(Spec.LINES)) {
            assertEquals(json["zh"], line.zhName)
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
    }

    @Test
    fun counts() {
        val lines = Spec.LINES
        assertEquals(listOf(6, 16, 19, 26), lines.map { it.stations.size })
        val rows = lines.flatMap { it.stations }
        assertEquals(67, rows.size)
        assertEquals(59, rows.count { it.status == Status.NEW })
        assertEquals(6, rows.count { it.status == Status.EXISTING })
        assertEquals(2, rows.count { it.status == Status.SHARED })
        assertEquals(listOf(5, 14, 16, 24), lines.map { line -> line.stations.count { it.status == Status.NEW } })
        assertEquals(59, rows.filter { it.status == Status.NEW }.map { it.canonicalStationKey }.toSet().size)
        assertEquals(60, Spec.EXPECTED_FIRST_BUILT)
    }

    @Test
    fun theCheckerFindsNothingInTheSpec() {
        assertEquals(emptyList<Problem>(), Checker().problems())
    }

    // iOS's tests: joins

    @Test
    fun joinsMatchTheContract() {
        val touching = shared.filterValues { members -> members.any(::ofTheWave) }
        assertEquals(Join.WAVE3_A.map { it.canonicalStationKey }.toSet(), touching.keys)
        for (join in Join.WAVE3_A) {
            assertEquals(join.canonicalStationKey, touching[join.canonicalStationKey], join.members)
            for (member in join.members) assertEquals(member, join.canonicalStationKey, contractRows.getValue(member)["canonicalKey"])
        }
    }

    @Test
    fun sharedStationsAlignWithTheLinesOnSale() {
        val joins = Join.WAVE3_A.associateBy { it.canonicalStationKey }
        // Osaka-umeda and Juso: one station with the Kyoto Line's.
        for (key in listOf("hankyu|大阪梅田", "hankyu|十三")) {
            val join = joins.getValue(key)
            assertEquals(Kind.EXISTING_LINE, join.kind)
            assertTrue(join.members.first().startsWith("hankyu:HK|"))
            assertEquals(3, join.members.size)
        }
        // Tennoji: the Midosuji Line's.
        assertEquals(listOf("osakametro:M|M23", "osakametro:T|T27"), joins["osakametro|天王寺"]?.members)
        // Esaka: the Kita-Osaka Kyuko joins the Midosuji Line's station.
        val esaka = joins.getValue("osakametro|江坂")
        assertTrue(esaka.crossesOperators)
        assertEquals(listOf("osakametro:M|M11", "kitaosaka:NB|M11"), esaka.members)
        assertEquals("osakametro|江坂", Spec.KITA_OSAKA_NB.stations.last().canonicalStationKey)
        assertEquals(listOf("osakametro|江坂"), Join.WAVE3_A.filter { it.crossesOperators }.map { it.canonicalStationKey })
        // Hankyu's Nakatsu: the Kobe Line builds it, the Takarazuka Line reuses it.
        assertEquals(Kind.WITHIN_WAVE, joins.getValue("hankyu|中津").kind)
        assertEquals(Status.NEW, Spec.HANKYU_KOBE.stations[1].status)
        assertEquals(Status.SHARED, Spec.HANKYU_TAKARAZUKA.stations[1].status)
        // Tanimachi 4-chome: counted in the Chuo Line's C18.
        assertEquals(Kind.CROSS_WAVE, joins["osakametro|谷町四丁目"]?.kind)
    }

    // iOS's tests: boundaries

    @Test
    fun boundariesMatchTheContract() {
        val keys = Spec.LINES.flatMap { it.stations }.map { it.canonicalStationKey }.toSet()
        val touching = (contract["separate"] as List<*>).map { it as List<*> }.filter { group -> group.any { it in keys } }
        assertEquals(touching, Checker.SEPARATE_GROUPS)
        for (boundary in Checker.BOUNDARIES) assertTrue(boundary.name, touching.any { boundary.ours in it && boundary.theirs in it })
        assertEquals(listOf("東梅田≠梅田", "阪急寶塚≠JR寶塚", "阪急中津≠地鐵中津", "阪急塚口≠JR塚口"), Checker.BOUNDARIES.map { it.name })
    }

    @Test
    fun boundaryDistancesAreTheContractsCoordinates() {
        for (boundary in Checker.BOUNDARIES) {
            val ours = contractRows.getValue(boundary.ourRow)
            val theirs = contractRows.getValue(boundary.theirRow)
            assertEquals(boundary.ours, ours["canonicalKey"])
            assertEquals(boundary.theirs, theirs["canonicalKey"])
            val apart = checkNotNull(KansaiPlace.of(ours)).metresTo(checkNotNull(KansaiPlace.of(theirs)))
            assertEquals(boundary.name, boundary.candidateMetres.toDouble(), apart, 2.0)
            // Only the one inside the junction reach of one operator relies on level declarations.
            if (boundary.safeguard is KansaiWave3AStationBoundary.Safeguard.DeclaredLevels) {
                assertTrue(boundary.sameOperator)
                assertTrue(boundary.candidateMetres < KansaiWiringSources.junctionReachMetres)
            } else {
                assertFalse(boundary.name, boundary.sameOperator)
            }
        }
    }

    /**
     * Higashi-Umeda, declared under the ground with its own names, is another station than
     * Umeda by the purchase's own rule, though within its reach; with Umeda's names it
     * would join it.
     */
    @Test
    fun higashiUmedaStaysApartFromUmeda() {
        val metres = Checker.BOUNDARIES.first().candidateMetres
        val umeda = KansaiStationFace(setOf("梅田", "Umeda"), checkNotNull(Level.declared(line = "osakametro:M", station = "梅田")).level)
        val level = Levels.DECLARED.getValue("osakametro:T|東梅田")
        assertEquals(KansaiWave3ALevel(Level.UNDERGROUND, 0), level)
        val higashi = KansaiStationFace(setOf("東梅田", "Higashi-Umeda"), level.level, metres)
        assertEquals(KansaiStationRelation.SEPARATE, higashi.relationTo(umeda))
        assertEquals(KansaiStationRelation.SAME, higashi.copy(realNames = setOf("梅田")).relationTo(umeda))
    }

    // One thing changed in the checker's tables

    private fun line(index: Int, change: (KansaiWave3ALine) -> KansaiWave3ALine) = Checker(lines = Spec.LINES.with(index, change))

    private fun station(line: Int, index: Int, change: (KansaiWave3AStation) -> KansaiWave3AStation) =
        line(line) { it.copy(stations = it.stations.with(index, change)) }

    private fun join(index: Int, change: (Join) -> Join) = Checker(joins = Join.WAVE3_A.with(index, change))

    private fun assertFinds(problem: Problem, checker: Checker) = assertTrue("$problem", problem in checker.problems())

    @Test
    fun theCheckerCatchesMerges() {
        // Higashi-Umeda made the Midosuji Line's Umeda.
        assertFinds(Problem.Merged("osakametro|東梅田", "osakametro|梅田"), station(3, 9) { it.copy(canonicalStationKey = "osakametro|梅田") })
        // Hankyu's Nakatsu made the Metro's, its Takarazuka and its Tsukaguchi JR's.
        assertFinds(Problem.Merged("hankyu|中津", "osakametro|中津"), station(1, 1) { it.copy(canonicalStationKey = "osakametro|中津") })
        assertFinds(Problem.Merged("hankyu|寶塚", "jrwest|寶塚"), station(2, 18) { it.copy(canonicalStationKey = "jrwest|寶塚") })
        assertFinds(Problem.Merged("hankyu|塚口", "jrwest|塚口"), station(1, 5) { it.copy(canonicalStationKey = "jrwest|塚口") })
        // Hankyu's and JR's Takarazuka joined.
        val joined = Join("hankyu|寶塚", listOf("hankyu:HKTB|HK-56", "jrwest:G|JR-G56"), Kind.CROSS_WAVE, crossesOperators = true)
        assertFinds(Problem.Merged("hankyu|寶塚", "jrwest|寶塚"), Checker(joins = Join.WAVE3_A + joined))
    }

    @Test
    fun theCheckerCatchesLevelMistakes() {
        val higashi = "osakametro:T|東梅田"
        assertFinds(Problem.MissingLevel(higashi), Checker(levels = Levels.DECLARED - higashi, existingLevels = Levels.existing - higashi))
        assertFinds(
            Problem.MustStayUndeclared("hankyu:HKTB|寶塚"),
            Checker(levels = Levels.DECLARED + ("hankyu:HKTB|寶塚" to KansaiWave3ALevel(Level.ELEVATED, 0))),
        )
        assertFinds(
            Problem.LevelConflict("osakametro:T|天王寺"),
            Checker(existingLevels = Levels.existing + ("osakametro:T|天王寺" to KansaiWave3ALevel(Level.UNDERGROUND, 0))),
        )
    }

    @Test
    fun theCheckerCatchesBrokenRows() {
        val unread = station(2, 17) { it.copy(hiraganaReading = "") }
        assertFinds(Problem.EmptyField("hankyu:HKTB|HK-55"), unread)
        assertFinds(Problem.NotHiragana("hankyu:HKTB|HK-55"), unread)
        assertFinds(Problem.NotHiragana("kitaosaka:NB|M06"), station(0, 0) { it.copy(hiraganaReading = "ミノオカヤノ") })
        assertFinds(Problem.DuplicateCode("osakametro:T|T11"), line(3) { it.copy(stations = it.stations + it.stations[0]) })
        assertNotEquals(emptyList<Problem>(), station(1, 0) { it.copy(status = Status.NEW) }.problems())
    }

    // iOS's tests: levels

    @Test
    fun levelsMatchTheContractAndTheGame() {
        val planned = (contract["trackLevels"] as Map<*, *>).entries.associate { (key, value) ->
            val (name, tier) = value as List<*>
            key as String to KansaiWave3ALevel(Level.valueOf((name as String).uppercase()), (tier as Double).toInt())
        }
        assertEquals(planned.filterKeys(::ofTheWave), Levels.DECLARED)
        val undeclared = (contract["undeclared"] as List<*>).map { it as String }
        assertTrue(undeclared.containsAll(Levels.UNDECLARED))
        assertTrue(Levels.UNDECLARED.containsAll(undeclared.filter(::ofTheWave)))
        // The lines they meet keep what the game declares today.
        assertEquals(KansaiWave3ALevel(Level.ELEVATED, 0), Levels.existing["hankyu:HK|大阪梅田"])
        assertEquals(KansaiWave3ALevel(Level.UNDERGROUND, 0), Levels.existing["osakametro:M|梅田"])
        assertEquals(KansaiWave3ALevel(Level.UNDERGROUND, 0), Levels.existing["osakametro:M|天王寺"])
        // Wave 3A's declarations, once wired, are these.
        for ((key, level) in Levels.DECLARED) assertTrue(key, Levels.existing[key].let { it == null || it == level })
        for (key in Levels.UNDECLARED) assertNull(key, Level.DECLARED[key])
        // Android: every row's level key is the one the tables use.
        val levelKeys = Spec.LINES.flatMap { line -> line.stations.map(line::levelKey) }.toSet()
        assertTrue(levelKeys.containsAll(Levels.DECLARED.keys + Levels.UNDECLARED.filter(::ofTheWave)))
    }

    // iOS's tests: readings

    @Test
    fun everyRiskyStationHasAReading() {
        val risky = contractLines.filter { it["wave"] == "3A" }.flatMap { it.rows("stations") }.filter { it["risk"] != "低" }
            .flatMap { listOf(it["stationKey"] to it["kana"], it["ja"] to it["kana"]) }.toMap()
        val table = Pronunciation.japanese
        assertEquals(risky, table)
        assertEquals(61, Pronunciation.entries.size)
        assertEquals(32, Pronunciation.entries.count { it.risk == Risk.HIGH })
        for ((name, reading) in table) {
            assertTrue(name, Pronunciation.isHiragana(reading))
            assertNull("$name reads as another key", table[reading])
        }
        val samples = mapOf(
            "神崎川" to "かんざきがわ", "武庫之莊" to "むこのそう", "武庫之荘" to "むこのそう", "夙川" to "しゅくがわ",
            "服部天神" to "はっとりてんじん", "賣布神社" to "めふじんじゃ", "売布神社" to "めふじんじゃ", "清荒神" to "きよしこうじん",
            "箕面萱野" to "みのおかやの", "野江內代" to "のえうちんだい", "野江内代" to "のえうちんだい", "喜連瓜破" to "きれうりわり",
        )
        assertEquals(samples, table.filterKeys { it in samples })
        // Where the announcer already reads a name, it reads it the same.
        for ((name, reading) in table) {
            val spoken = KansaiWiringSources.spoken(name)
            assertTrue("$name: $spoken", spoken == name || spoken == reading)
        }
    }

    /** Android: the edges of what counts as hiragana. */
    @Test
    fun hiraganaHasEdges() {
        for (text in listOf("ぁ", "\u309F", "ー", "らーめん")) assertTrue(text, Pronunciation.isHiragana(text))
        for (text in listOf("", " ", "\u3040", "\u30A0", "ア", "あ ", "あ・い", "梅", "a")) assertFalse(text, Pronunciation.isHiragana(text))
    }

    // iOS's tests: trains

    @Test
    fun fleetPlan() {
        val plans = Fleet.WAVE3_A
        assertEquals(lineIDs, plans.map { it.line })
        assertEquals(lineIDs, plans.filter { it.status == Fleet.Status.DRAWN }.map { it.line })
        assertEquals(emptyList<Fleet>(), plans.filter { it.status == Fleet.Status.STAND_IN_NOT_MAPPED })
        val byLine = plans.associateBy { it.line }
        fun key(model: String) = KansaiWiringSources.model("$model.key")
        fun assertPlan(line: String, model: String, cars: Int, alternate: String?, runs: Set<String> = emptySet()) {
            assertEquals(Fleet(line, key(model) as String, cars, alternate?.let { key(it) as String }, runs, Fleet.Status.DRAWN), byLine[line])
        }
        // The Kita-Osaka Kyuko's 9000 series, the Midosuji Line's 30000 series its
        // odd-numbered trains, as the Midosuji Line has them the other way round.
        assertPlan("kitaosaka:NB", "Map3DKitaOsaka9000", 10, "Map3DOsakaMetro30000", setOf(key("Map3DKitaOsaka8000") as String))
        val midosuji = checkNotNull(KansaiWiringSources.japanFormation("osakametro", "M"))
        assertEquals(key("Map3DOsakaMetro30000"), midosuji.key)
        assertEquals(key("Map3DKitaOsaka9000"), midosuji.alternate)
        // Hankyu's 1000 series on both lines (with the 8000 series on Kobe and the 9000 on
        // Takarazuka), not the Kyoto Line's 2300.
        assertPlan("hankyu:HKKB", "Map3DHankyu1000", 8, "Map3DHankyu8000")
        assertPlan("hankyu:HKTB", "Map3DHankyu1000", 8, "Map3DHankyu9000")
        assertEquals(key("Map3DHankyu2300"), KansaiWiringSources.japanFormation("hankyu", "HK")?.key)
        // Decision 1464: the Tanimachi Line now runs its own six-car 22 series.
        assertPlan("osakametro:T", "Map3DOsakaMetro22", 6, null)
    }

    /**
     * Each plan against what iOS's `Map3DRealTrains` draws for the line today, read from its
     * source: a line marked drawn has exactly its model, cars, alternate and runs; a line
     * not yet mapped has no formation, and draws boxes.
     */
    @Test
    fun carsMatchWhatTheMapDrawsToday() {
        for (plan in Fleet.WAVE3_A) {
            val (system, id) = plan.line.split(':')
            val formation = KansaiWiringSources.japanFormation(system, id)
            when (plan.status) {
                Fleet.Status.DRAWN ->
                    assertEquals(plan.line, KansaiFormation(plan.modelKey, plan.cars, plan.alternateKey, plan.runKeys), formation)
                Fleet.Status.STAND_IN_NOT_MAPPED -> {
                    assertNull(plan.line, formation)
                    assertNotEquals(plan.line, "", plan.modelKey)
                }
            }
        }
        // A line iOS has no train for reads as none.
        assertNull(KansaiWiringSources.japanFormation("hankyu", "HKX"))
        assertNull(KansaiWiringSources.japanFormation("kitaosaka", "XX"))
    }

    // Android: held to the Swift file

    private val swift = KansaiSwiftParity(KansaiWiringSources.swift("Sources/GamePresentation/KansaiWave3AWiringSpec.swift"))

    @Test
    fun everySwiftTestIsHere() {
        assertEquals(emptySet<String>(), KansaiWiringSources.missingTests("KansaiWave3AWiringTests", 15, javaClass))
    }

    @Test
    fun everySwiftTypeAndCaseIsHere() {
        swift.assertTypes(types = 17, structs = 8)
        swift.assertCases()
    }

    @Test
    fun everySwiftConstantAndTableIsTheSame() {
        swift.assertConstants(constants = 15, computed = listOf("existing", "entries", "japanese"))
    }

    /** What the game declares today, which iOS keeps in another file. */
    @Test
    fun theGamesLevelsAreTheSame() {
        val levels = KansaiSwiftParity(KansaiWiringSources.realTrackLevel, mapOf("RealTrackLevel" to "KansaiWave3ARealTrackLevel"))
        levels.assertCases()
        levels.assertConstants(constants = 1, computed = emptyList())
        assertEquals(Level.DECLARED.size, Levels.existing.size)
        assertEquals(Level.Declared(Level.ELEVATED, 1), Level.declared(line = "jrwest:O", station = "鶴橋"))
        assertNull(Level.declared(line = "jrwest:O", station = "梅田"))
    }

    /**
     * What no table shows: the rules. These are the SHA-256 of the Swift code without its
     * comments and white space: when one is not the same, iOS has changed. Carry the change
     * over first, and only then write the new number here.
     */
    @Test
    fun theSwiftCodeIsTheOneThisWasPortedFrom() {
        KansaiWiringSources.assertLock("Sources/GamePresentation/KansaiWave3AWiringSpec.swift", "42dc3b28560b9f6a899e399f63000d04af1d04c6b6f0f685e8ea5df4d7c13800")
        KansaiWiringSources.assertLock("Tests/GamePresentationStandaloneTests/KansaiWave3AWiringTests.swift", "6e157db6aa47f5ca527a2a42d3b7523eb3928c2c6fee65501dc78e58c0294e5f")
        assertEquals("RealStationIdentity.relation changed", "750273820d4cec36158f2d901b522fe77678fea20cc13ec85bff4444732e6e13", KansaiWiringSources.lock(KansaiWiringSources.stationIdentity))
    }

    @Test
    fun theSpecIsWholeNumbersAndComposedText() {
        KansaiWiringSources.assertPlain("KansaiWave3AWiringSpec")
    }

    // Android: every rule broken

    /**
     * Each breakage with everything the checker says of it, in order. The lists are what the
     * Swift checker itself printed for the same breakage: iOS's own tests only ask whether
     * one problem is among them.
     */
    private val breakages: List<Pair<Checker, List<Problem>>> by lazy {
        listOf(
            // A code twice.
            line(3) { it.copy(stations = it.stations + it.stations[0]) } to listOf(
                Problem.DuplicateCode("osakametro:T|T11"), Problem.CountMismatch("rows 68"), Problem.CountMismatch("new 60"),
                Problem.CountMismatch("new rows sharing a body"), Problem.CountMismatch("osakametro:T"),
            ),
            // No reading.
            station(2, 17) { it.copy(hiraganaReading = "") } to listOf(
                Problem.EmptyField("hankyu:HKTB|HK-55"), Problem.NotHiragana("hankyu:HKTB|HK-55"),
            ),
            // A katakana reading.
            station(0, 0) { it.copy(hiraganaReading = "ミノオカヤノ") } to listOf(Problem.NotHiragana("kitaosaka:NB|M06")),
            // A blank name.
            station(0, 1) { it.copy(zhKey = " ") } to listOf(
                Problem.EmptyField("kitaosaka:NB|M07"), Problem.Merged("kitaosaka| ", "kitaosaka|箕面船場阪大前"),
            ),
            // No English name.
            station(1, 4) { it.copy(enName = "") } to listOf(Problem.EmptyField("hankyu:HKKB|HK-05")),
            // Osaka-umeda built again.
            station(1, 0) { it.copy(status = Status.NEW) } to listOf(
                Problem.CountMismatch("new 60"), Problem.CountMismatch("hankyu:HKKB"), Problem.CountMismatch("first built 61"),
                Problem.JoinBroken("hankyu|大阪梅田"),
            ),
            // Two new rows of one body.
            station(3, 1) { it.copy(canonicalStationKey = "osakametro|大日") } to listOf(
                Problem.CountMismatch("new rows sharing a body"), Problem.CountMismatch("first built 59"),
                Problem.Merged("osakametro|守口", "osakametro|大日"),
            ),
            // Higashi-Umeda made the Midosuji Line's Umeda.
            station(3, 9) { it.copy(canonicalStationKey = "osakametro|梅田") } to listOf(Problem.Merged("osakametro|東梅田", "osakametro|梅田")),
            // Hankyu's Nakatsu made the Metro's.
            station(1, 1) { it.copy(canonicalStationKey = "osakametro|中津") } to listOf(
                Problem.JoinBroken("hankyu:HKKB|HK-02"), Problem.JoinBroken("hankyu|中津"), Problem.Merged("hankyu|中津", "osakametro|中津"),
            ),
            // Hankyu's Takarazuka made JR's.
            station(2, 18) { it.copy(canonicalStationKey = "jrwest|寶塚") } to listOf(Problem.Merged("hankyu|寶塚", "jrwest|寶塚")),
            // Hankyu's Tsukaguchi made JR's.
            station(1, 5) { it.copy(canonicalStationKey = "jrwest|塚口") } to listOf(Problem.Merged("hankyu|塚口", "jrwest|塚口")),
            // Another row made Umeda.
            station(3, 10) { it.copy(canonicalStationKey = "osakametro|梅田") } to listOf(
                Problem.Merged("osakametro|南森町", "osakametro|梅田"), Problem.Merged("osakametro|東梅田", "osakametro|梅田"),
            ),
            // Hankyu's and JR's Takarazuka joined.
            Checker(joins = Join.WAVE3_A + Join("hankyu|寶塚", listOf("hankyu:HKTB|HK-56", "jrwest:G|JR-G56"), Kind.CROSS_WAVE, crossesOperators = true)) to listOf(
                Problem.JoinBroken("hankyu|寶塚"), Problem.Merged("hankyu|寶塚", "jrwest|寶塚"),
            ),
            // Higashi-Umeda joined under Umeda's key.
            Checker(joins = Join.WAVE3_A + Join("osakametro|梅田", listOf("osakametro:M|M16", "osakametro:T|T20"), Kind.EXISTING_LINE, crossesOperators = false)) to listOf(
                Problem.JoinBroken("osakametro:T|T20"), Problem.Merged("osakametro|東梅田", "osakametro|梅田"),
                Problem.Merged("osakametro|梅田", "osakametro|東梅田"),
            ),
            // Esaka's join gone.
            Checker(joins = Join.WAVE3_A - Join.WAVE3_A[2]) to listOf(
                Problem.UnjoinedRow("kitaosaka:NB|M11"), Problem.Merged("kitaosaka|江坂", "osakametro|江坂"),
            ),
            // Esaka said to be one operator's.
            join(2) { it.copy(crossesOperators = false) } to listOf(
                Problem.JoinBroken("osakametro|江坂"), Problem.Merged("kitaosaka|江坂", "osakametro|江坂"),
            ),
            // Tennoji said to cross operators.
            join(3) { it.copy(crossesOperators = true) } to listOf(Problem.JoinBroken("osakametro|天王寺")),
            // Nakatsu's second row not shared.
            station(2, 1) { it.copy(status = Status.EXISTING) } to listOf(Problem.JoinBroken("hankyu|中津")),
            // Nakatsu built twice.
            station(2, 1) { it.copy(status = Status.NEW) } to listOf(
                Problem.CountMismatch("new 60"), Problem.CountMismatch("new rows sharing a body"), Problem.CountMismatch("hankyu:HKTB"),
                Problem.JoinBroken("hankyu|中津"),
            ),
            // Tanimachi 4-chome counted here.
            station(3, 12) { it.copy(status = Status.NEW) } to listOf(
                Problem.CountMismatch("new 60"), Problem.CountMismatch("osakametro:T"), Problem.JoinBroken("osakametro|谷町四丁目"),
            ),
            // A join of a row that is not there.
            join(4) { it.copy(members = listOf("hankyu:HKKB|HK-02", "hankyu:HKTB|HK-99")) } to listOf(
                Problem.JoinBroken("hankyu:HKTB|HK-99"), Problem.UnjoinedRow("hankyu:HKTB|HK-02T"),
            ),
            // A join with no row of the wave.
            join(3) { it.copy(members = listOf("osakametro:M|M23")) } to listOf(
                Problem.JoinBroken("osakametro|天王寺"), Problem.UnjoinedRow("osakametro:T|T27"),
            ),
            // A join of no station body.
            join(3) { it.copy(canonicalStationKey = "") } to listOf(Problem.JoinBroken("osakametro:T|T27"), Problem.JoinBroken("")),
            // Swift's `split` drops the empty piece in front.
            join(3) { it.copy(canonicalStationKey = "|osakametro|天王寺") } to listOf(Problem.JoinBroken("osakametro:T|T27")),
            // Higashi-Umeda not declared.
            Checker(levels = Levels.DECLARED - "osakametro:T|東梅田") to listOf(Problem.MissingLevel("osakametro:T|東梅田")),
            // Umeda not declared.
            Checker(existingLevels = Levels.existing - "osakametro:M|梅田") to listOf(Problem.MissingLevel("osakametro:M|梅田")),
            // Takarazuka declared.
            Checker(levels = Levels.DECLARED + ("hankyu:HKTB|寶塚" to KansaiWave3ALevel(Level.ELEVATED, 0))) to listOf(
                Problem.MustStayUndeclared("hankyu:HKTB|寶塚"),
            ),
            // The game declares JR's Takarazuka and Juso.
            Checker(existingLevels = Levels.existing + mapOf("jrwest:G|寶塚" to KansaiWave3ALevel(Level.GROUND, 0), "hankyu:HK|十三" to KansaiWave3ALevel(Level.GROUND, 0))) to listOf(
                Problem.MustStayUndeclared("jrwest:G|寶塚"), Problem.MustStayUndeclared("hankyu:HK|十三"),
            ),
            // JR's Takarazuka no longer left out.
            Checker(undeclared = Levels.UNDECLARED - "jrwest:G|寶塚") to listOf(Problem.MustStayUndeclared("jrwest:G|寶塚")),
            // The game declares two of the wave's another way: in the keys' order.
            Checker(existingLevels = Levels.existing + mapOf("osakametro:T|天王寺" to KansaiWave3ALevel(Level.UNDERGROUND, 0), "hankyu:HKKB|大阪梅田" to KansaiWave3ALevel(Level.GROUND, 0))) to listOf(
                Problem.LevelConflict("hankyu:HKKB|大阪梅田"), Problem.LevelConflict("osakametro:T|天王寺"),
            ),
            // The game declares one of the wave's the same way.
            Checker(existingLevels = Levels.existing + ("osakametro:T|天王寺" to KansaiWave3ALevel(Level.UNDERGROUND, -1))) to emptyList(),
            // Juso read two ways.
            station(2, 2) { it.copy(hiraganaReading = "とみ") } to listOf(Problem.ReadingConflict("十三")),
            // Two stations of one Japanese name, two readings.
            station(2, 12) { it.copy(jaName = "園田") } to listOf(Problem.ReadingConflict("園田")),
            // A low-risk name's reading is not compared.
            station(2, 0) { it.copy(hiraganaReading = "うめだ") } to emptyList(),
            // Higashi-Umeda gone.
            line(3) { it.copy(stations = it.stations - it.stations[9]) } to listOf(
                Problem.CountMismatch("rows 66"), Problem.CountMismatch("new 58"), Problem.CountMismatch("osakametro:T"),
                Problem.CountMismatch("first built 59"), Problem.JoinBroken("osakametro:T|T20"),
            ),
            // The Tanimachi Line gone.
            Checker(lines = Spec.LINES.dropLast(1)) to listOf(
                Problem.CountMismatch("rows 41"), Problem.CountMismatch("new 35"), Problem.CountMismatch("first built 35"),
                Problem.JoinBroken("osakametro|天王寺"), Problem.JoinBroken("osakametro|谷町四丁目"), Problem.JoinBroken("osakametro:T|T20"),
            ),
            // No line at all.
            Checker(lines = emptyList()) to listOf(
                Problem.CountMismatch("rows 0"), Problem.CountMismatch("new 0"), Problem.CountMismatch("first built 0"),
                Problem.JoinBroken("hankyu|大阪梅田"), Problem.JoinBroken("hankyu|十三"), Problem.JoinBroken("osakametro|江坂"),
                Problem.JoinBroken("osakametro|天王寺"), Problem.JoinBroken("hankyu|中津"), Problem.JoinBroken("osakametro|谷町四丁目"),
                Problem.JoinBroken("osakametro:T|T20"), Problem.JoinBroken("hankyu:HKTB|HK-56"), Problem.JoinBroken("hankyu:HKKB|HK-02"),
                Problem.JoinBroken("hankyu:HKKB|HK-06"),
            ),
            // No table at all.
            Checker(emptyList(), emptyList(), emptyMap(), emptyList(), emptyMap()) to listOf(
                Problem.CountMismatch("rows 0"), Problem.CountMismatch("new 0"), Problem.CountMismatch("first built 0"),
                Problem.JoinBroken("osakametro:T|T20"), Problem.MissingLevel("osakametro:T|東梅田"), Problem.MissingLevel("osakametro:M|梅田"),
                Problem.JoinBroken("hankyu:HKTB|HK-56"), Problem.MustStayUndeclared("hankyu:HKTB|寶塚"),
                Problem.MustStayUndeclared("jrwest:G|寶塚"), Problem.JoinBroken("hankyu:HKKB|HK-02"),
                Problem.JoinBroken("hankyu:HKKB|HK-06"),
            ),
            // A line of another name.
            line(0) { it.copy(id = "kitaosaka") } to listOf(
                Problem.CountMismatch("kitaosaka"), Problem.JoinBroken("osakametro|江坂"), Problem.UnjoinedRow("kitaosaka|M11"),
                Problem.Merged("kitaosaka|江坂", "osakametro|江坂"),
            ),
            // A line of an empty system.
            line(0) { it.copy(id = ":kitaosaka:NB") } to listOf(
                Problem.CountMismatch(":kitaosaka:NB"), Problem.JoinBroken("osakametro|江坂"), Problem.UnjoinedRow(":kitaosaka:NB|M11"),
                Problem.Merged("kitaosaka|江坂", "osakametro|江坂"),
            ),
        )
    }

    @Test
    fun everyBreakageIsReportedInFull() {
        assertBreakages(breakages.map { (checker, expected) -> expected to checker.problems() })
        val found = breakages.flatMap { it.second }.map { it.javaClass.simpleName }.toSet()
        // A name at risk is given its reading by definition, so the two never differ: on iOS neither.
        assertEquals(Problem::class.java.declaredClasses.map { it.simpleName }.toSet() - "WrittenTextMismatch", found)
    }
}

// What this test and KansaiWave3BWiringSpecTest share

internal fun <T> List<T>.with(index: Int, change: (T) -> T): List<T> = mapIndexed { at, item -> if (at == index) change(item) else item }

@Suppress("UNCHECKED_CAST")
internal fun Map<String, Any?>.rows(key: String): List<Map<String, Any?>> = getValue(key) as List<Map<String, Any?>>

/** Every breakage's problems, expected and found, with all that differ named at once. */
internal fun assertBreakages(cases: List<Pair<List<Any>, List<Any>>>) {
    val wrong = cases.withIndex().filter { (_, case) -> case.first != case.second }
    assertEquals("", wrong.joinToString("\n") { (index, case) -> "$index: expected ${case.first}, found ${case.second}" })
}

/** Where the repository says a station is. */
internal data class KansaiPlace(val lat: Double, val lon: Double) {
    /** The great-circle distance, as iOS's tests take it. */
    fun metresTo(other: KansaiPlace): Double {
        fun radians(degrees: Double) = degrees * PI / 180
        val h = sin(radians(other.lat - lat) / 2).pow(2) +
            cos(radians(lat)) * cos(radians(other.lat)) * sin(radians(other.lon - lon) / 2).pow(2)
        return 2 * 6_371_008.8 * asin(sqrt(h))
    }

    companion object {
        /** A JSON row's `lat` and `lon`; `null` where it has none. */
        fun of(row: Map<String, Any?>): KansaiPlace? {
            return KansaiPlace(lat = row["lat"] as? Double ?: return null, lon = row["lon"] as? Double ?: return null)
        }
    }
}

/** iOS's `RealStationIdentity.Relation`: whether the purchase takes two stations near each other as one. */
internal enum class KansaiStationRelation { SAME, OWN_LEVELS, SEPARATE }

/**
 * iOS's `RealStationIdentity.Face`, a station as one line has it, [metres] along a line
 * from the other. The purchase is iOS's; its rule is here only for these tests to ask, and
 * is locked with the Swift code.
 */
internal data class KansaiStationFace(val realNames: Set<String>, val level: Level, val metres: Int = 0) {
    fun relationTo(other: KansaiStationFace): KansaiStationRelation = when {
        kotlin.math.abs(metres - other.metres) > KansaiWiringSources.junctionReachMetres -> KansaiStationRelation.SEPARATE
        realNames.isNotEmpty() && other.realNames.isNotEmpty() && realNames.none { it in other.realNames } -> KansaiStationRelation.SEPARATE
        setOf(level, other.level) == setOf(Level.ELEVATED, Level.UNDERGROUND) -> KansaiStationRelation.OWN_LEVELS
        else -> KansaiStationRelation.SAME
    }
}

/** What iOS's `Map3DRealTrains.Formation` says of a line's trains. */
internal data class KansaiFormation(val key: String, val cars: Int, val alternate: String?, val runKeys: Set<String>)

/**
 * Swift's literals and JSON, read alike: arrays are lists, dictionaries and objects maps,
 * numbers `Double`; a call or a tuple is a [Call], whose arguments with no label go by
 * their place (`#0`), and any other word a [Name].
 */
internal class KansaiLiterals(private val text: String, private var at: Int = 0) {
    data class Name(val path: String) {
        val last: String get() = path.substringAfterLast('.')
    }

    data class Call(val name: Name, val arguments: Map<String, Any?>)

    /** What is left of the line after the value read. */
    val rest: String get() = text.substring(at).substringBefore('\n').trim()

    private fun peek(): Char? {
        while (at < text.length && text[at].isWhitespace()) at++
        return text.getOrNull(at)
    }

    private fun take(char: Char): Boolean = (peek() == char).also { if (it) at++ }

    private fun word(): String {
        peek()
        val start = at
        while (at < text.length && (text[at].isLetterOrDigit() || text[at] in "._-+")) at++
        return text.substring(start, at)
    }

    private fun string(): String {
        val end = text.indexOf('"', at)
        return text.substring(at, end).also { at = end + 1 }.also { check('\\' !in it) { "an escape this reader does not know: $it" } }
    }

    private fun arguments(): Map<String, Any?> = buildMap {
        while (!take(')')) {
            val start = at
            val label = word().takeIf { it.isNotEmpty() && take(':') } ?: "#$size".also { at = start }
            check(label !in this) { "$label twice" }
            put(label, value())
            take(',')
        }
    }

    private fun entries(end: Char): Any {
        val items = mutableListOf<Any?>()
        val entries = mutableMapOf<Any?, Any?>()
        while (!take(end)) {
            val item = value()
            if (take(':')) {
                check(item !in entries) { "$item twice" }
                entries[item] = value()
            } else {
                items += item
            }
            take(',')
        }
        check(items.isEmpty() || entries.isEmpty())
        return if (end == '}') entries else entries.ifEmpty { items }
    }

    fun value(): Any? {
        if (take('"')) return string()
        if (take('[')) return entries(']')
        if (take('{')) return entries('}')
        if (take('(')) return Call(Name(""), arguments())
        val word = word()
        check(word.isNotEmpty()) { "nothing to read at $at: ${text.drop(at).take(40)}" }
        return when {
            // Beside the word only: a line's end is not a call.
            text.getOrNull(at) == '(' && take('(') -> Call(Name(word), arguments())
            word == "nil" || word == "null" -> null
            word == "true" -> true
            word == "false" -> false
            word.first().isDigit() || word.first() == '-' -> word.replace("_", "").toDouble()
            else -> Name(word)
        }
    }
}

/** The repository's files both sides are held to, and what iOS says in others than the two specs. */
internal object KansaiWiringSources {
    fun text(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()

    /** Swift code with its comments gone. None of the files read here has `//` in a string. */
    fun swift(path: String): String = text(path).replace(Regex("//.*"), "")

    @Suppress("UNCHECKED_CAST")
    fun json(path: String): Map<String, Any?> = KansaiLiterals(text(path)).value() as Map<String, Any?>

    /** iOS's `RealTrackLevel`. */
    val realTrackLevel: String by lazy { topLevel("Sources/GamePresentation/RealLineSharedCorridor.swift", "enum RealTrackLevel") }

    /** iOS's `RealStationIdentity.relation`. */
    val stationIdentity: String by lazy {
        topLevel("Sources/GamePresentation/RealLineSharedCorridor.swift", "enum RealStationIdentity").substringAfter("static func relation")
            .substringBefore("\n    }\n")
    }

    /** A declaration at a file's top level, to its closing brace. */
    private fun topLevel(path: String, start: String): String {
        val code = swift(path)
        val from = code.indexOf("\n$start")
        check(from >= 0) { "$path has no $start" }
        return code.substring(from + 1, code.indexOf("\n}", from) + 2) + "\n"
    }

    /**
     * How near a line's first stop takes a station as its own, in metres: iOS's `RealLineAcquisition.junctionReach`,
     * which `KansaiWave3BWiringTests` holds this one to.
     */
    val junctionReachMetres: Int by lazy {
        Regex("""static let junctionReachMetres = (\d+)\b""").find(text("Sources/GamePresentation/KansaiWave3BWiringSpec.swift"))!!.groupValues[1].toInt()
    }

    /** `Map3DHankyu1000.key` or `.cars`, from the train's own file. */
    fun model(path: String): Any? {
        val (type, constant) = path.split('.')
        val code = swift("Sources/GamePresentation/$type.swift")
        val start = checkNotNull(Regex("""static let $constant(?:: \w+)? = """).find(code, code.indexOf("enum $type"))) { path }
        return KansaiLiterals(code, start.range.last + 1).value().let { if (it is Double) it.toInt() else it }
    }

    private val japanTrains: String by lazy { swift("Sources/GamePresentation/Map3DRealTrainsJapan.swift") }

    /** What iOS's `Map3DRealTrains.japanFormation` returns for a line of a system; `null` where it has no train for it. */
    fun japanFormation(system: String, id: String): KansaiFormation? {
        val block = japanTrains.substringAfter("\n        case \"$system\":").substringBefore("\n        case \"")
        check(block.length < japanTrains.length / 2) { "no $system" }
        val returned = when {
            "case \"$id\":" in block -> block.substringAfter("case \"$id\":")
            "guard id == \"$id\"" in block -> block.substringAfter("guard id")
            else -> return null
        }
        val given = (KansaiLiterals(returned, returned.indexOf("return Formation(") + "return ".length).value() as KansaiLiterals.Call).arguments
        fun name(value: Any?) = (value as KansaiLiterals.Name).path
        val runs = if ("runs" !in given) {
            emptySet()
        } else {
            Regex("""runs\[run\] = (\w+)""").findAll(returned.substringBefore("return Formation(")).map { run ->
                val set = Regex("""let ${run.groupValues[1]} = """).find(returned)!!
                val formation = KansaiLiterals(returned, set.range.last + 1).value() as KansaiLiterals.Call
                model(name(formation.arguments["key"])) as String
            }.toSet().also { check(it.isNotEmpty()) }
        }
        return KansaiFormation(model(name(given["key"])) as String, model(name(given["cars"])) as Int, given["alternate"]?.let { model(name(it)) as String }, runs)
    }

    /** The announcer's Japanese dictionary (`CabAnnouncerPronunciation`), Kansai's names merged in. */
    private val japanese: Map<String, String> by lazy {
        val code = swift("Sources/GamePresentation/CabAnnouncerPronunciation.swift")
        fun constant(name: String): Any? {
            val start = checkNotNull(Regex("""private static let $name: [^=]+ = """).find(code)) { name }
            return KansaiLiterals(code, start.range.last + 1).value()
        }
        @Suppress("UNCHECKED_CAST")
        val table = ((constant("japaneseOverrides") as KansaiLiterals.Call).arguments["#0"] as Map<String, String>).toMutableMap()
        // Each Kansai station is (zh, ja, en, what is said in Japanese, what is said in English).
        for (station in constant("kansai") as List<*>) {
            val names = (station as KansaiLiterals.Call).arguments.values.map { it as String }
            for (key in names.take(3)) if (key != names[3]) table[key] = names[3]
        }
        table
    }

    /** What iOS's announcer gives a Japanese voice for a name. */
    fun spoken(name: String): String = japanese[name.trim()] ?: name.trim()

    fun lock(code: String): String =
        MessageDigest.getInstance("SHA-256").digest(code.replace(Regex("\\s+"), "").encodeToByteArray()).joinToString("") { "%02x".format(it) }

    fun assertLock(path: String, expected: String) = assertEquals("$path changed: port it, then update this lock", expected, lock(swift(path)))

    /** iOS's tests of a class that [here] has none of the name of. */
    fun missingTests(swiftClass: String, count: Int, here: Class<*>): Set<String> {
        val code = swift("Tests/GamePresentationStandaloneTests/$swiftClass.swift")
        val swiftTests = Regex("""func test(\w+)\(\)""").findAll(code).map { it.groupValues[1].replaceFirstChar(Char::lowercase) }.toSet()
        assertEquals(count, swiftTests.size)
        return swiftTests - here.declaredMethods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }.toSet()
    }

    /**
     * No floating point in the spec, so nothing in it can come out another way on another
     * machine. And its texts are composed: Swift compares letters however they are
     * composed, Kotlin their code units, the same while every text is composed.
     */
    fun assertPlain(spec: String) {
        val code = StringsAndWiringTestSources.source("$spec.kt").replace(Regex("""/\*.*?\*/|//[^\n]*""", RegexOption.DOT_MATCHES_ALL), "")
        assertNull(Regex("""\b(Double|Float|kotlin\.math)\b|\b\d+\.\d""").find(code)?.value)
        val texts = Regex("\"([^\"]*)\"").findAll(swift("Sources/GamePresentation/$spec.swift")).map { it.groupValues[1] }.toList()
        assertTrue(texts.size > 300)
        for (text in texts) assertTrue(text, Normalizer.isNormalized(text, Normalizer.Form.NFC))
    }
}

/** A Swift file's types, enum cases, stored properties and constants, held to the Kotlin of the same names. */
internal class KansaiSwiftParity(code: String, private val renamed: Map<String, String> = emptyMap()) {
    /** A Swift type: its keyword, how far its members are indented, and its body without the types in it. */
    private data class Type(val keyword: String, val indent: Int, val body: String)

    private val types: Map<String, Type> = buildMap { read(code, "", this) }
    private val declarations = Regex("""(?m)^ *(?:\w+ )*(?:enum|struct|class|actor|protocol|extension|typealias) \w+""").findAll(code).count()

    /** Finds the types of [code], by their names from the outermost in (`Outer.Inner`); gives back what is left. */
    private fun read(code: String, outer: String, into: MutableMap<String, Type>): String =
        Regex("""^( *)(enum|struct) (\w+)[^{\n]*\{\n(.*?)^\1\}\n""", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.MULTILINE)).replace(code) {
            val (indent, keyword, name, body) = it.destructured
            into["$outer$name"] = Type(keyword, indent.length + 4, "")
            into["$outer$name"] = Type(keyword, indent.length + 4, read(body, "$outer$name.", into))
            ""
        }

    private fun kotlin(name: String): Class<*> {
        val parts = name.split('.')
        return Class.forName("io.github.a91453.railwaygame." + (listOf(renamed[parts[0]] ?: parts[0]) + parts.drop(1)).joinToString("$"))
    }

    /** `kitaOsakaNB` is `KITA_OSAKA_NB`. */
    private fun constantName(name: String) = name.replace(Regex("(?<=[a-z0-9])(?=[A-Z])"), "_").uppercase()

    private fun capital(name: String) = name.replaceFirstChar(Char::uppercase)

    private fun fields(type: Class<*>) = type.declaredFields.filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }

    /** A type's stored properties in order, each with its default: the text after `=`, `nil` for an optional with none. */
    private fun properties(type: Type): List<Pair<String, String?>> =
        Regex("""(?m)^ {${type.indent}}(?:var|let) (\w+)(?:: ([^={\n]+?))?(?: = (.+))?$""").findAll(type.body)
            .map { it.groupValues[1] to it.groupValues[3].ifEmpty { if (it.groupValues[2].endsWith("?")) "nil" else null } }.toList()

    fun assertTypes(types: Int, structs: Int) {
        assertEquals("a type this test cannot read", declarations, this.types.size)
        assertEquals(types, this.types.size)
        val found = this.types.filterValues { it.keyword == "struct" }
        assertEquals(structs, found.size)
        for ((name, type) in found) {
            assertTrue(name, properties(type).isNotEmpty())
            assertEquals(name, properties(type).map { it.first }, fields(kotlin(name)).map { it.name })
        }
        for (name in this.types.keys) assertNotNull(kotlin(name))
    }

    /** Every enum: the same cases in the same order, with the same raw values or the same payloads. */
    fun assertCases() {
        for ((name, type) in types.filterValues { it.keyword == "enum" }) {
            val cases = Regex("""(?m)^ {${type.indent}}case (\w+)(?:\((.+)\))?(?: = (.+))?$""").findAll(type.body).map { it.destructured }.toList()
            assertEquals("$name has a case this test cannot read", Regex("""(?m)^ {${type.indent}}case """).findAll(type.body).count(), cases.size)
            val here = kotlin(name)
            val constants = here.enumConstants
            if (constants != null) {
                assertEquals(name, cases.map { (case) -> constantName(case) }, constants.map { (it as Enum<*>).name })
                val raw = here.methods.firstOrNull { it.name == "getRawValue" }
                // A case of a String enum with no `=` is its own name.
                val swiftRaw = cases.map { (case, _, value) -> value.trim('"').ifEmpty { case } }
                assertEquals(name, Regex("""enum ${name.substringAfterLast('.')}: (String|Int)""").containsMatchIn(source), raw != null)
                if (raw != null) assertEquals(name, swiftRaw, constants.map { "${raw.invoke(it)}" })
            } else {
                val payloads = cases.associate { (case, payload) ->
                    capital(case) to payload.split(", ").filter { it.isNotEmpty() }.map { it.substringBefore(": ", missingDelimiterValue = "") }
                }
                val classes = here.declaredClasses.filter { here.isAssignableFrom(it) && !it.isSynthetic }.associateBy { it.simpleName }
                assertEquals(name, payloads.keys, classes.keys)
                for ((case, labels) in payloads) {
                    val names = fields(classes.getValue(case)).map { it.name }
                    assertEquals("$name.$case", labels.size, names.size)
                    for ((label, field) in labels.zip(names)) if (label.isNotEmpty()) assertEquals("$name.$case", label, field)
                }
            }
        }
    }

    private val source = code

    private fun statics(type: Class<*>) = type.declaredFields
        .filter { Modifier.isStatic(it.modifiers) && !it.isSynthetic && !it.isEnumConstant && it.name !in setOf("INSTANCE", "Companion") && '$' !in it.name }
        .associateBy { it.name }

    private fun static(type: Class<*>, name: String): Any? =
        checkNotNull(statics(type)[constantName(name)]) { "${type.name} has no ${constantName(name)}" }.apply { isAccessible = true }.get(null)

    /** Every constant and every row of every table: the same names, no more and no fewer, and the same values. */
    fun assertConstants(constants: Int, computed: List<String>) {
        var count = 0
        for ((name, type) in types) {
            val here = kotlin(name)
            val found = Regex("""(?m)^ {${type.indent}}static let (\w+)(?:: [^=\n]+)? = """).findAll(type.body).toList()
            assertEquals("$name has a constant this test cannot read", Regex("""\bstatic let\b""").findAll(type.body).count(), found.size)
            assertEquals(name, found.map { constantName(it.groupValues[1]) }.toSet(), statics(here).keys)
            for (match in found) {
                val constant = match.groupValues[1]
                val literals = KansaiLiterals(type.body, match.range.last + 1)
                val value = literals.value()
                val actual = static(here, constant)
                val rest = literals.rest
                when {
                    rest.isEmpty() -> assertSame("$name.$constant", value, actual, here)
                    // Tables put together from others of the type.
                    rest == ".flatMap { \$0 }" ->
                        assertEquals(constant, (value as List<*>).flatMap { static(here, (it as KansaiLiterals.Name).path) as List<*> }, actual)
                    rest.startsWith("+ ") -> {
                        val parts = listOf((value as KansaiLiterals.Name).path, rest.removePrefix("+ "))
                        assertEquals(constant, parts.flatMap { static(here, it) as List<*> }, actual)
                    }
                    else -> error("$name.$constant goes on: $rest")
                }
                count++
            }
        }
        assertEquals(constants, count)
        val worked = types.flatMap { (name, type) -> Regex("""\bstatic var (\w+)""").findAll(type.body).map { name to it.groupValues[1] } }
        assertEquals(computed, worked.map { it.second })
        for ((name, property) in worked) assertNotNull(kotlin(name).getMethod("get${capital(property)}"))
    }

    /** What a Swift name stands for: a train's constant, a constant of the type it names, of [here]'s own type, or of [scope]. */
    private fun resolve(name: KansaiLiterals.Name, here: Any?, scope: Class<*>): Any? {
        val owner = name.path.substringBeforeLast('.', missingDelimiterValue = "-")
        return when {
            owner.startsWith("Map3D") -> KansaiWiringSources.model(name.path)
            owner == "-" -> static(scope, name.path)
            owner.isEmpty() -> static(checkNotNull(here) { "$name is nothing here" }.javaClass, name.last)
            else -> static(kotlin(owner), name.last)
        }
    }

    /** Holds [here] to what [KansaiLiterals] read of the Swift; an argument left out has its property's default. */
    private fun assertSame(at: String, swift: Any?, here: Any?, scope: Class<*>) {
        when {
            swift is KansaiLiterals.Name && here is Enum<*> -> assertEquals(at, constantName(swift.last), here.name)
            swift is KansaiLiterals.Name && here != null && swift.path == ".${swift.last}" && here.javaClass.simpleName == capital(swift.last) ->
                assertEquals(at, emptyList<String>(), fields(here.javaClass).map { it.name })
            swift is KansaiLiterals.Name -> assertEquals(at, resolve(swift, here, scope), here)
            here is List<*> -> {
                assertEquals("$at's length", (swift as List<*>).size, here.size)
                for ((index, pair) in swift.zip(here).withIndex()) assertSame("$at[$index]", pair.first, pair.second, scope)
            }
            here is Set<*> -> assertEquals(at, (swift as List<*>).map { if (it is KansaiLiterals.Name) resolve(it, null, scope) else it }.toSet(), here)
            here is Map<*, *> -> {
                assertEquals(at, (swift as Map<*, *>).keys.toList(), here.keys.toList())
                for ((key, value) in here) assertSame("$at[$key]", swift[key], value, scope)
            }
            here is Int -> assertEquals(at, swift, here.toDouble())
            here == null || here is String || here is Boolean -> assertEquals(at, swift, here)
            else -> assertSameFields(at, swift as KansaiLiterals.Call, here, scope)
        }
    }

    private fun assertSameFields(at: String, swift: KansaiLiterals.Call, here: Any, scope: Class<*>) {
        val type = here.javaClass
        if (swift.name.last !in setOf("", "init")) assertEquals(at, type.simpleName, capital(swift.name.last))
        val given = swift.arguments.toMutableMap()
        val defaults = types[type.name.substringAfterLast('.').replace('$', '.')]?.let(::properties).orEmpty().toMap()
        for ((index, field) in fields(type).withIndex()) {
            // The one label that is not its property's name: `spoken:` for `spokenJa`.
            val label = listOf(field.name, "#$index", field.name.removeSuffix("Ja")).firstOrNull { it in given }
            val value = if (label != null) {
                given.remove(label)
            } else {
                KansaiLiterals(checkNotNull(defaults[field.name]) { "$at has no ${field.name}" }).value()
            }
            assertSame("$at.${field.name}", value, field.apply { isAccessible = true }.get(here), scope)
        }
        assertEquals("$at has more in Swift", emptySet<String>(), given.keys)
    }
}

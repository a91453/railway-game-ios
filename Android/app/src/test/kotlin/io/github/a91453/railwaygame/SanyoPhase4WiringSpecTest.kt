package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import java.security.MessageDigest
import java.text.Normalizer
import io.github.a91453.railwaygame.Map3DCorridorRegion as Region
import io.github.a91453.railwaygame.SanyoPhase4Mesh as Mesh
import io.github.a91453.railwaygame.SanyoPhase4TractionClass as Traction
import io.github.a91453.railwaygame.SanyoPhase4TractionMismatch as Mismatch
import io.github.a91453.railwaygame.SanyoPhase4WiringChecker as Checker
import io.github.a91453.railwaygame.SanyoPhase4WiringProblem as Problem
import io.github.a91453.railwaygame.SanyoPhase4WiringSpec as Spec

/**
 * Decision 2111: the Android copy of iOS's decision 1481. First iOS's own cases
 * (`Tests/GamePresentationStandaloneTests/SanyoPhase4WiringTests.swift`), against the same
 * JSON contract; then Android's: the Swift file read as text and held to the Kotlin
 * tables, types and constants, and every rule of the checker broken once.
 */
class SanyoPhase4WiringSpecTest {
    private val stationIDs = listOf(
        "shin-kobe", "nishi-akashi", "himeji", "aioi", "okayama", "shin-kurashiki",
        "fukuyama", "shin-onomichi", "mihara", "higashi-hiroshima", "hiroshima", "shin-iwakuni",
    )

    private fun station(id: String): SanyoPhase4Station = Spec.STATIONS.single { it.id == id }

    // The files both sides are held to

    private fun file(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText()

    /** Swift code with its comments gone. None of the files read here has `//` in a string. */
    private fun swift(path: String): String = file(path).replace(Regex("//.*"), "")

    private val spec = swift("Sources/GamePresentation/SanyoPhase4WiringSpec.swift")
    private val iosTests = swift("Tests/GamePresentationStandaloneTests/SanyoPhase4WiringTests.swift")
    private val trackGauge = swift("Sources/GameCore/Railway/TrackGauge.swift")

    private val contract: Map<String, Any?> = row(Literals(file("tools/sanyo-map/sanyo_phase4_spec.json")).value())

    /** An enum case as Swift writes it, `.opposed`. */
    private data class Case(val name: String)

    /**
     * Swift's literals and JSON, read alike: arrays are lists; dictionaries, objects and
     * the arguments of a call or a tuple are maps (an argument with no label goes by its
     * place, `#0`); numbers are `Double`.
     */
    private class Literals(private val text: String, private var at: Int = 0) {
        private fun peek(): Char? {
            while (at < text.length && text[at].isWhitespace()) at++
            return text.getOrNull(at)
        }

        private fun take(char: Char): Boolean = (peek() == char).also { if (it) at++ }

        private fun word(): String {
            peek()
            val start = at
            while (at < text.length && (text[at].isLetterOrDigit() || text[at] in "._-")) at++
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
                check(put(label, value()) == null) { "$label twice" }
                take(',')
            }
        }

        private fun list(): Any {
            val items = mutableListOf<Any?>()
            val entries = mutableMapOf<Any?, Any?>()
            while (!take(']')) {
                val item = value()
                if (take(':')) check(entries.put(item, value()) == null) { "$item twice" } else items += item
                take(',')
            }
            check(items.isEmpty() || entries.isEmpty())
            return entries.ifEmpty { items }
        }

        private fun json(): Map<String, Any?> = buildMap {
            while (!take('}')) {
                check(take('"'))
                val key = string()
                check(take(':') && key !in this)
                put(key, value())
                take(',')
            }
        }

        fun value(): Any? {
            if (take('"')) return string()
            if (take('[')) return list()
            if (take('{')) return json()
            if (take('(')) return arguments()
            val word = word()
            return when {
                take('(') -> arguments()
                word == "nil" || word == "null" -> null
                word == "true" -> true
                word == "false" -> false
                word.first().isDigit() || word.first() == '-' -> word.replace("_", "").toDouble()
                '.' in word -> Case(word.substringAfterLast('.'))
                else -> error("cannot read '$word' at $at")
            }
        }
    }

    @Suppress("UNCHECKED_CAST")
    private fun row(value: Any?): Map<String, Any?> = value as Map<String, Any?>

    private fun rows(key: String): List<Map<String, Any?>> = (contract.getValue(key) as List<*>).map(::row)

    /** Kotlin's value as [Literals] would read it from JSON: every number a `Double`. */
    private fun plain(value: Any?): Any? = when (value) {
        is Number -> value.toDouble()
        is List<*> -> value.map(::plain)
        is Map<*, *> -> value.mapValues { plain(it.value) }
        else -> value
    }

    /** Every field of every row, and no field of the JSON's left over. */
    private fun <T> assertRows(key: String, rows: List<T>, json: (T) -> Map<String, Any?>) {
        assertEquals(key, rows(key).size, rows.size)
        for ((expected, actual) in rows(key).zip(rows)) assertEquals("$key ${expected["id"]}", expected, plain(json(actual)))
    }

    // iOS's tests: the header

    @Test
    fun theHeaderAndTheShinkansenMatchTheContract() {
        assertEquals(1.0, contract["version"])
        assertEquals(Spec.DECISION.toDouble(), contract["decision"])
        assertEquals("SANYO-PHASE4-WIRING-SPEC", contract["task"])
        assertEquals(contract["region"], Spec.REGION.rawValue)
        assertEquals(contract["baseline"], plain(mapOf("year" to Spec.BASELINE_YEAR, "date" to Spec.BASELINE_DATE)))
        assertEquals(contract["portals"], mapOf("east" to Spec.EAST_PORTAL, "west" to Spec.WEST_PORTAL))
        assertEquals(Spec.MUST_FETCH_WITHIN_M, row(contract["meshRule"])["mustFetchWithinM"])
        val shinkansen = mapOf(
            "id" to Spec.SHINKANSEN_ID,
            "operatorJA" to Spec.SHINKANSEN_OPERATOR_JA,
            "nameJA" to Spec.SHINKANSEN_NAMES.ja,
            "nameZH" to Spec.SHINKANSEN_NAMES.zh,
            "nameEN" to Spec.SHINKANSEN_NAMES.en,
            "kmOrigin" to Spec.SHINKANSEN_KM_ORIGIN,
            "tractionClass" to Spec.SHINKANSEN_TRACTION.rawValue,
            "maxKmh" to Spec.SHINKANSEN_MAX_KMH,
        )
        assertEquals(contract["shinkansen"], plain(shinkansen))
        assertEquals(SanyoPhase4TrackGauge.SHINKANSEN, SanyoPhase4TrackGauge.ofRealLine(Spec.SHINKANSEN_ID))
    }

    /** The two ends of the line are the border portals the game already has, read from GameCore's table. */
    @Test
    fun thePortalsJoinTheRightMaps() {
        val portals = swift("Sources/GameCore/World/MultiRegionContracts.swift")
        fun portal(id: String) = row(Literals(portals, portals.indexOf("portal(\"$id\"")).value())
        val east = portal(Spec.EAST_PORTAL)
        val west = portal(Spec.WEST_PORTAL)
        assertEquals(setOf(Case("jpSanyo"), Case("jpKansai")), setOf(east["#1"], east["#2"]))
        assertEquals(setOf(Case("fukuoka"), Case("jpSanyo")), setOf(west["#1"], west["#2"]))
        for (portal in listOf(east, west)) assertTrue("sanyoshinkansen" in portal.values.filterIsInstance<List<*>>().single())
        assertEquals(Region.JP_KANSAI, Spec.STATIONS.first().region)
        assertEquals(Region.FUKUOKA, Spec.STATIONS.last().region)
        assertEquals(setOf(Region.JP_SANYO), Spec.STATIONS.drop(1).dropLast(1).map { it.region }.toSet())
        // The regions' names are the ones GameCore saves.
        for ((case, region) in listOf("jpSanyo" to Region.JP_SANYO, "jpKansai" to Region.JP_KANSAI)) {
            assertTrue(case, "case $case = \"${region.rawValue}\"" in portals)
        }
        assertTrue("case ${Region.FUKUOKA.rawValue}\n" in portals)
    }

    // iOS's tests: stations

    @Test
    fun theTwelveStationsMatchTheContractRowByRow() {
        assertEquals(stationIDs, Spec.STATIONS.map { it.id })
        assertRows("stations", Spec.STATIONS) { station ->
            val json = rows("stations").single { it["id"] == station.id }
            val layout = station.layout
            mapOf(
                "id" to station.id, "ja" to station.ja, "zh" to station.zh, "en" to station.en, "kana" to station.kana,
                "kmFromShinOsaka" to station.km,
                "jrCodes" to station.jrCodes,
                "otherCodes" to station.otherCodes.map { code ->
                    val (operator, line, number) = code.split('|')
                    mapOf("operatorJA" to operator, "line" to line, "code" to number)
                },
                "region" to station.region.rawValue,
                "currentGameMap" to station.currentGameMap,
                "opened" to station.opened,
                "layout" to mapOf(
                    "form" to layout.form.rawValue,
                    "platforms" to layout.platforms,
                    "platformTracks" to layout.platformTracks,
                    "passing" to layout.passing.rawValue,
                    "passingTracks" to layout.passingTracks,
                    "totalTracks" to layout.totalTracks,
                    "allTrainsStop" to layout.allTrainsStop,
                    "trackNumbers" to layout.trackNumbers.map { mapOf("number" to it.number, "role" to it.role) },
                    "platformLengthM" to layout.platformLengthM,
                    "maxCars" to layout.maxCars,
                    "reserved" to layout.reservedPlatforms?.let { mapOf("platforms" to it, "platformTracks" to layout.reservedPlatformTracks) },
                    // The contract's notes are for its readers; neither side's tables have them.
                    "note" to row(json["layout"])["note"],
                ),
                "daytimeDownTph" to mapOf("min" to station.tphMin, "max" to station.tphMax),
                "extraTerminatingDownTph" to station.extraTerminatingTph,
                "municipality" to mapOf("code" to station.municipalityCode, "ja" to station.municipalityJA),
                "plateau" to station.plateau?.let {
                    mapOf(
                        "fiscalYears" to it.fiscalYears, "version" to it.version, "lods" to it.lods,
                        "lod2" to if (it.lod2Confirmed) "present" else "pending",
                        "lod1AreaKm2" to it.lod1AreaKm2, "lod2AreaKm2" to it.lod2AreaKm2,
                        "predates" to it.predates, "note" to row(json["plateau"])["note"],
                    )
                },
                "mesh" to station.mesh?.let { mapOf("station" to it.station, "extra" to it.extra, "lat" to it.lat, "lon" to it.lon) },
                "tts" to mapOf("ja" to station.ttsJA.rawValue, "zh" to station.ttsZH.rawValue),
            )
        }
    }

    @Test
    fun kilometresRiseStrictly() {
        val kms = Spec.STATIONS.map { it.km }
        assertEquals(12, kms.size)
        for ((a, b) in kms.zipWithNext()) assertTrue("$a then $b", a < b)
        assertEquals(32.6, kms.first(), 0.0)
        assertEquals(350.0, kms.last(), 0.0)
    }

    @Test
    fun layoutsAndWhoStopsEverywhere() {
        val allStop = Spec.STATIONS.filter { it.layout.allTrainsStop }
        assertEquals(listOf("shin-kobe", "okayama", "hiroshima"), allStop.map { it.id })
        for (station in allStop) {
            assertEquals(station.id, SanyoPhase4Passing.ABSENT, station.layout.passing)
            assertEquals(station.id, 0, station.layout.passingTracks)
        }
        assertEquals(5, station("himeji").layout.totalTracks)
        assertEquals(listOf(11, 12, 13), station("himeji").layout.trackNumbers.map { it.number })
        assertEquals(listOf(22, 23), station("okayama").layout.trackNumbers.filter { it.role == "本線" }.map { it.number })
        assertEquals(4, station("hiroshima").layout.reservedPlatforms)
        assertEquals(6, station("hiroshima").layout.reservedPlatformTracks)
        assertEquals(410, station("fukuyama").layout.platformLengthM)
        assertEquals("1975-03-10", station("shin-iwakuni").opened)
    }

    /** Mihara's through tracks stay open until someone looks. */
    @Test
    fun miharaThroughTracksArePending() {
        val layout = station("mihara").layout
        assertEquals(SanyoPhase4Passing.UNCERTAIN, layout.passing)
        assertNull(layout.passingTracks)
        assertNull(layout.totalTracks)
        assertFalse(layout.allTrainsStop)
        assertTrue(Spec.PENDING.any { it.scope == "station:mihara" && it.field == "layout.passing" })
        assertEquals(listOf("mihara"), Spec.STATIONS.filter { it.layout.passing == SanyoPhase4Passing.UNCERTAIN }.map { it.id })
    }

    // iOS's tests: voice

    @Test
    fun voiceOverridesMatchTheContract() {
        assertRows("ttsOverrides", Spec.VOICE_OVERRIDES) {
            mapOf("station" to it.station, "lang" to it.language.rawValue, "writeAs" to it.writeAs, "misreadings" to it.misreadings)
        }
        fun ids(which: (SanyoPhase4Station) -> Boolean) = Spec.STATIONS.filter(which).map { it.id }
        assertEquals(listOf("aioi", "shin-onomichi"), ids { it.ttsJA == SanyoPhase4TTSRisk.HIGH })
        assertEquals(listOf("shin-kobe", "nishi-akashi", "shin-iwakuni"), ids { it.ttsJA == SanyoPhase4TTSRisk.MEDIUM })
        assertEquals(listOf("aioi"), ids { it.ttsZH != SanyoPhase4TTSRisk.LOW })
        assertEquals("あいおい", station("aioi").writtenTextJa)
        assertEquals("しんこうべ", station("shin-kobe").writtenTextJa)
        assertEquals("岡山", station("okayama").writtenTextJa)
        assertEquals("Higashi-Hiroshima", station("higashi-hiroshima").en)
    }

    // iOS's tests: depots

    @Test
    fun theTwoDepotsMatchTheContract() {
        val depots = Spec.DEPOTS
        assertEquals(listOf("okayama", "hiroshima"), depots.map { it.id })
        assertRows("depots", depots) { depot ->
            mapOf(
                "id" to depot.id, "ja" to depot.ja, "formerJA" to depot.formerJA, "parentJA" to depot.parentJA,
                "operatorJA" to depot.operatorJA, "station" to depot.station, "side" to depot.side.rawValue, "locationJA" to depot.locationJA,
                "inspectionTracks" to depot.inspectionTracks, "stablingTracks" to depot.stablingTracks, "testTracks" to depot.testTracks,
                "arrivalTracks" to depot.arrivalTracks.map { mapOf("numbers" to it.numbers, "cars" to it.cars) },
                "assignsSets" to depot.assignsSets, "duties" to depot.duties, "access" to depot.access,
            )
        }
        assertEquals(14, depots[0].stablingTracks)
        assertEquals(false, depots[0].assignsSets)
        assertEquals(0, depots[0].arrivalTrackCount)
        assertEquals(9, depots[1].arrivalTrackCount)
        assertEquals(listOf(18, 19, 20), depots[1].arrivalTracks.filter { it.cars == 16 }.flatMap { it.numbers })
        assertEquals(1, depots[1].testTracks)
    }

    // iOS's tests: stopping patterns

    @Test
    fun theSixPatternsMatchTheContract() {
        val ids = listOf("nozomiHakataA", "nozomiHakataB", "nozomiHiroshima", "sakura", "hikariOkayama", "kodamaSanyo")
        assertEquals(ids, Spec.STOPPING_PATTERNS.map { it.id })
        assertRows("stoppingPatterns", Spec.STOPPING_PATTERNS) {
            mapOf(
                "id" to it.id, "typeJA" to it.typeJA, "from" to it.from, "to" to it.to, "shinOsakaMinute" to it.shinOsakaMinute,
                "trainNumber" to it.trainNumber, "cars" to it.cars, "entersFromEast" to it.entersFromEast, "exitsToWest" to it.exitsToWest,
                "stops" to it.stops, "note" to it.note,
            )
        }
        for (pattern in Spec.STOPPING_PATTERNS) assertTrue(pattern.id, stationIDs.containsAll(pattern.stops))
    }

    @Test
    fun everyPatternStopsWhereEveryTrainMust() {
        val checker = Checker()
        for (pattern in Spec.STOPPING_PATTERNS) {
            for (index in checkNotNull(checker.span(pattern)) { pattern.id }) {
                val station = Spec.STATIONS[index]
                if (station.layout.allTrainsStop) assertTrue("${pattern.id} at ${station.id}", station.id in pattern.stops)
            }
        }
        val kodama = Spec.STOPPING_PATTERNS.single { it.id == Spec.ALL_STATIONS_PATTERN }
        assertEquals(stationIDs.drop(4), kodama.stops)
        assertEquals(listOf("nozomiHiroshima"), checker.terminating("hiroshima").map { it.id })
        assertEquals(listOf("hikariOkayama"), checker.terminating("okayama").map { it.id })
        assertEquals(listOf("kodamaSanyo"), checker.originating("okayama").map { it.id })
        // Android: where each runs, and where none can.
        assertEquals(listOf(0..11, 0..11, 0..10, 0..11, 0..4, 4..11), Spec.STOPPING_PATTERNS.map { checker.span(it) })
        assertEquals(0..2, checker.span(kodama.copy(stops = listOf("shin-kobe", "himeji"), exitsToWest = false)))
        assertEquals(4..4, checker.span(kodama.copy(stops = listOf("okayama"), exitsToWest = false)))
        assertNull(checker.span(kodama.copy(stops = emptyList())))
        assertNull(checker.span(kodama.copy(stops = listOf("kokura"))))
        assertNull(checker.span(kodama.copy(stops = listOf("hiroshima", "okayama"), exitsToWest = false)))
        assertNull(Checker(stations = emptyList()).span(kodama))
    }

    // iOS's tests: traction

    @Test
    fun theFiveClassesMatchTheContract() {
        assertRows("tractionClasses", Traction.entries) {
            mapOf(
                "id" to it.rawValue, "gaugeMm" to it.gaugeMm, "loading" to it.loading?.rawValue, "current" to if (it.isAC) "AC" else "DC",
                "volts" to it.volts, "hz" to it.hz, "collection" to it.collection.rawValue, "guidance" to it.guidance.rawValue,
            )
        }
        // Android: the game's gauge has the class's own rails and size.
        for (traction in Traction.entries) {
            assertEquals(traction.rawValue, traction.loading, traction.trackGauge?.loading)
            assertEquals(traction.rawValue, traction.gaugeMm?.toString(), traction.trackGauge?.rail?.name?.substringAfter('_'))
        }
    }

    /** The three pairs a check of the rail gauge alone would let through. */
    @Test
    fun sharedTrackGuards() {
        // Hiroden's 1,435 mm at 600 V DC against the Shinkansen's 1,435 mm at 25 kV AC: the
        // same rails, never the same track.
        val hiroden = Traction.STANDARD_DC600
        assertEquals(Traction.SHINKANSEN.trackGauge?.rail, hiroden.trackGauge?.rail)
        assertFalse(hiroden.canShareTrack(Traction.SHINKANSEN))
        assertTrue(hiroden.isGaugeOnlyBlindSpot(Traction.SHINKANSEN))
        assertEquals(
            listOf(Mismatch.LOADING, Mismatch.CURRENT, Mismatch.VOLTAGE, Mismatch.FREQUENCY),
            hiroden.mismatches(Traction.SHINKANSEN),
        )
        // Okaden's 1,067 mm at 600 V against JR's 1,067 mm at 1,500 V.
        val okaden = Traction.CAPE_DC600
        assertEquals(Traction.CAPE_DC1500.trackGauge, okaden.trackGauge)
        assertEquals(listOf(Mismatch.VOLTAGE), okaden.mismatches(Traction.CAPE_DC1500))
        assertTrue(okaden.isGaugeOnlyBlindSpot(Traction.CAPE_DC1500))
        // The Astram Line has no rails at all.
        val astram = Traction.RUBBER_DC750
        assertNull(astram.trackGauge)
        assertNull(astram.gaugeMm)
        for (steel in Traction.entries - astram) {
            assertTrue(steel.rawValue, Mismatch.GUIDANCE in astram.mismatches(steel))
            assertFalse(steel.rawValue, astram.canShareTrack(steel))
            assertTrue(steel.rawValue, Spec.FORBIDDEN_SHARED_TRACK.any { setOf(it.a, it.b) == setOf(astram, steel) })
        }
        assertEquals(Mismatch.entries, astram.mismatches(Traction.SHINKANSEN))
        // Different gauges need no listing; the listed pairs are exactly the blind spots.
        assertFalse(hiroden.isGaugeOnlyBlindSpot(Traction.CAPE_DC600))
        val blind = Traction.entries.flatMap { a -> Traction.entries.filter { a.isGaugeOnlyBlindSpot(it) }.map { setOf(a, it) } }.toSet()
        assertEquals(blind, Spec.FORBIDDEN_SHARED_TRACK.map { setOf(it.a, it.b) }.toSet())
        assertRows("forbiddenSharedTrack", Spec.FORBIDDEN_SHARED_TRACK) {
            mapOf("classes" to listOf(it.a.rawValue, it.b.rawValue), "reason" to it.reason)
        }
        // Android: a class shares track with itself, and what keeps two apart does so both ways.
        for (a in Traction.entries) {
            assertTrue(a.rawValue, a.canShareTrack(a) && !a.isGaugeOnlyBlindSpot(a))
            for (b in Traction.entries) assertEquals(a.mismatches(b), b.mismatches(a))
        }
    }

    // iOS's tests: regional lines

    @Test
    fun theElevenLinesMatchTheContract() {
        val lines = Spec.REGIONAL_LINES
        assertEquals(11, lines.size)
        assertRows("regionalLines", lines) { line ->
            mapOf(
                "id" to line.id, "operatorJA" to line.operatorJA, "area" to line.area.rawValue, "tractionClass" to line.traction.rawValue,
                "nameJA" to line.nameJA, "nameZH" to line.nameZH, "nameEN" to line.nameEN,
                "lineSymbols" to line.lineSymbols, "termini" to line.termini, "lengthKm" to line.lengthKm, "stops" to line.stops,
                "singleTrack" to line.singleTrack,
                "formation" to line.formationMin?.let { mapOf("min" to it, "max" to line.formationMax) },
                "stock" to line.stock.map {
                    mapOf(
                        "series" to it.series, "nickname" to it.nickname, "operatorJA" to it.operatorJA, "carsMin" to it.carsMin,
                        "carsMax" to it.carsMax, "sharedBodyWith" to it.sharedBodyWith, "since" to it.since,
                    )
                },
                "retired" to line.retired.map { mapOf("series" to it.series, "date" to it.date) },
                "service" to line.service.map {
                    mapOf(
                        "section" to it.section, "dayType" to it.dayType.rawValue, "direction" to it.direction.rawValue,
                        "tphMin" to it.tphMin, "tphMax" to it.tphMax, "headwayMin" to it.headwayMin, "trainsPerDay" to it.trainsPerDay,
                    )
                },
            )
        }
        val byClass = lines.groupBy({ it.traction }, { it.id })
        assertEquals(6, byClass[Traction.CAPE_DC1500]?.size)
        assertEquals(listOf("okaden:higashiyama", "okaden:seikibashi"), byClass[Traction.CAPE_DC600])
        assertEquals(listOf("hiroden:city", "hiroden:miyajima"), byClass[Traction.STANDARD_DC600])
        assertEquals(listOf("astram:1"), byClass[Traction.RUBBER_DC750])
        assertNull(byClass[Traction.SHINKANSEN])
    }

    @Test
    fun throughRunningStaysInOneClass() {
        assertRows("throughRunning", Spec.THROUGH_RUNNING) { mapOf("lines" to listOf(it.lineA, it.lineB), "section" to it.section) }
        val byID = Spec.REGIONAL_LINES.associateBy { it.id }
        for (run in Spec.THROUGH_RUNNING) {
            assertEquals("${run.lineA}↔${run.lineB}", byID.getValue(run.lineA).traction, byID.getValue(run.lineB).traction)
        }
    }

    /** The game's gauge table: JR West already known, the trams not yet, the guideway never. */
    @Test
    fun gameGaugeRegistrations() {
        for (line in Spec.REGIONAL_LINES) {
            val expected = when (line.system) {
                "jrwest" -> SanyoPhase4TrackGauge.CAPE
                "okaden", "hiroden", "astram" -> null
                else -> error("unexpected system ${line.system}")
            }
            assertEquals(line.id, expected, SanyoPhase4TrackGauge.ofRealLine(line.id))
        }
        assertTrue(Spec.PENDING.any { it.scope == "game" && it.field == "TrackGauge.ofRealLine" })
        assertTrue(Spec.PENDING.any { it.scope == "game" && it.field == "guideway" })
    }

    // iOS's tests: milestones

    @Test
    fun theFourMilestonesMatchTheContract() {
        val milestones = Spec.MILESTONES
        assertRows("milestones", milestones) {
            mapOf("id" to it.id, "date" to it.date, "status" to it.status.rawValue, "subject" to it.subject, "ja" to it.ja, "zh" to it.zh)
        }
        assertEquals(listOf("2025-03-24", "2025-08-03", "2026-03-28", "2027-03"), milestones.map { it.date })
        assertEquals(listOf(true, true, true, false), milestones.map { it.isInBaseline })
        assertEquals(listOf(2025, 2025, 2026, 2027), milestones.map { it.year })
        assertEquals(listOf("okaden-station-plaza"), milestones.filter { it.status == SanyoPhase4MilestoneStatus.PLANNED }.map { it.id })
        // Android: the baseline day itself is in, the day after is not, and a date with no year is the year 0.
        assertTrue(milestones[0].copy(date = Spec.BASELINE_DATE).isInBaseline)
        assertFalse(milestones[0].copy(date = "2026-12-15").isInBaseline)
        assertEquals(0, milestones[0].copy(date = "soon").year)
    }

    // iOS's tests: PLATEAU and grid squares

    @Test
    fun gridSquares() {
        val counts = mutableMapOf<String, Int>()
        for (station in Spec.STATIONS) {
            val mesh = station.mesh ?: continue
            counts[station.id] = mesh.cells.size
            assertEquals(station.id, mesh.station, mesh.cells.first())
            assertEquals(station.id, mesh.station, Mesh.code(lat = mesh.lat, lon = mesh.lon))
            assertTrue(station.id, mesh.cells.containsAll(Mesh.required(mesh.lat, mesh.lon, withinM = Spec.MUST_FETCH_WITHIN_M)))
            for (cell in mesh.extra) assertTrue("${station.id} $cell", Mesh.areNeighbours(cell, mesh.station))
        }
        assertEquals(mapOf("shin-kobe" to 1, "himeji" to 3, "okayama" to 2, "fukuyama" to 2, "hiroshima" to 4), counts)
        assertEquals(12, counts.values.sum())
        // Okayama is 27 m from its square's north edge, Fukuyama 70 m from its east edge,
        // Hiroshima near its south-west corner.
        assertTrue(Mesh.edgeDistancesM(lat = 34.66642, lon = 133.91811).north < 30)
        assertTrue(Mesh.edgeDistancesM(lat = 34.48905, lon = 133.36173).east < 75)
        assertEquals(
            listOf("51324388", "51324387", "51324378", "51324377"),
            Mesh.required(lat = 34.40021, lon = 132.47557, withinM = 100.0),
        )
        assertEquals(listOf("52350145"), Mesh.required(lat = 34.70463, lon = 135.19577, withinM = 100.0))
        val okayama = checkNotNull(Mesh.indices(of = "51337793"))
        val north = checkNotNull(Mesh.indices(of = "52330703"))
        assertEquals(okayama.row + 1, north.row)
        assertEquals(okayama.column, north.column)
        assertNull(Mesh.indices(of = "5133779"))
    }

    @Test
    fun plateauFlags() {
        val hiroshima = checkNotNull(station("hiroshima").plateau)
        assertEquals("hiroshima-minamoa", hiroshima.predates)
        assertEquals(1.5, hiroshima.lod2AreaKm2)
        assertTrue("LOD3" in hiroshima.lods)
        assertEquals("v4", station("himeji").plateau?.version)
        assertEquals(listOf("okayama", "shin-kurashiki", "fukuyama"), Spec.STATIONS.filter { it.plateau?.lod2Confirmed == false }.map { it.id })
        assertEquals(
            listOf("shin-kobe", "nishi-akashi", "aioi", "shin-onomichi", "mihara", "higashi-hiroshima", "shin-iwakuni"),
            Spec.STATIONS.filter { it.plateau == null }.map { it.id },
        )
    }

    // iOS's tests: pending

    @Test
    fun pendingMatchesTheContract() {
        assertRows("pending", Spec.PENDING) { mapOf("scope" to it.scope, "field" to it.field, "resolveWhen" to it.resolveWhen) }
    }

    // iOS's tests: the checker

    @Test
    fun theShippedTablesAreClean() {
        assertEquals(emptyList<Problem>(), Checker().problems())
        assertEquals(emptyList<Problem>(), Checker(announcerSpoken = ::iosSpoken).problems())
    }

    private fun <T> List<T>.with(index: Int, change: (T) -> T): List<T> = mapIndexed { at, item -> if (at == index) change(item) else item }

    private fun stations(index: Int, change: (SanyoPhase4Station) -> SanyoPhase4Station) = Checker(stations = Spec.STATIONS.with(index, change))

    private fun layout(index: Int, change: (SanyoPhase4Layout) -> SanyoPhase4Layout) = stations(index) { it.copy(layout = change(it.layout)) }

    private fun patterns(index: Int, change: (SanyoPhase4StoppingPattern) -> SanyoPhase4StoppingPattern) =
        Checker(patterns = Spec.STOPPING_PATTERNS.with(index, change))

    private fun depots(index: Int, change: (SanyoPhase4Depot) -> SanyoPhase4Depot) = Checker(depots = Spec.DEPOTS.with(index, change))

    private fun voices(index: Int, change: (SanyoPhase4VoiceOverride) -> SanyoPhase4VoiceOverride) =
        Checker(voiceOverrides = Spec.VOICE_OVERRIDES.with(index, change))

    private fun lines(index: Int, change: (SanyoPhase4RegionalLine) -> SanyoPhase4RegionalLine) =
        Checker(regionalLines = Spec.REGIONAL_LINES.with(index, change))

    private fun milestones(index: Int, change: (SanyoPhase4Milestone) -> SanyoPhase4Milestone) =
        Checker(milestones = Spec.MILESTONES.with(index, change))

    private fun without(scope: String, field: String) = Checker(pending = Spec.PENDING.filterNot { it.scope == scope && it.field == field })

    private fun plateau(index: Int, change: (SanyoPhase4Plateau) -> SanyoPhase4Plateau) =
        stations(index) { it.copy(plateau = change(checkNotNull(it.plateau))) }

    private fun mesh(index: Int, change: (SanyoPhase4MeshCell) -> SanyoPhase4MeshCell) =
        stations(index) { it.copy(mesh = change(checkNotNull(it.mesh))) }

    @Test
    fun theCheckerCatchesBreakage() {
        fun assertFinds(problem: Problem, checker: Checker) = assertTrue("$problem", problem in checker.problems())
        // Kilometres out of order.
        assertFinds(Problem.Kilometres("fukuyama→shin-onomichi"), stations(7) { it.copy(km = 200.0) })
        // A train passing a station with no through track.
        assertFinds(Problem.AllStopSkipped("nozomiHakataB", "okayama"), patterns(1) { it.copy(stops = it.stops - "okayama") })
        // A stop off the line.
        assertFinds(Problem.Pattern("sakura"), patterns(3) { it.copy(stops = it.stops + "kokura") })
        // Mihara counted before anyone looked.
        assertFinds(Problem.Layout("mihara"), layout(8) { it.copy(passingTracks = 2) })
        assertFinds(
            Problem.PendingMissing("station:mihara|layout.passing"),
            Checker(pending = Spec.PENDING.filterNot { it.scope == "station:mihara" }),
        )
        // Hiroden running onto the Shinkansen's track, Okaden onto JR's, the Astram Line onto rails.
        for ((a, b) in listOf(
            "hiroden:city" to "jrwest:sanyo-hiroshima", "okaden:higashiyama" to "jrwest:sanyo-okayama", "astram:1" to "hiroden:city",
        )) {
            assertFinds(Problem.ThroughRun(a, b), Checker(throughRunning = Spec.THROUGH_RUNNING + SanyoPhase4ThroughRun(a, b, "x")))
        }
        // A blind spot no longer listed.
        assertFinds(
            Problem.ForbiddenUnlisted("shinkansen-ac25000-60hz-overhead", "standard-dc600-overhead"),
            Checker(forbidden = Spec.FORBIDDEN_SHARED_TRACK.drop(1)),
        )
        // A voice override dropped.
        assertFinds(
            Problem.Voice("zh|aioi"),
            Checker(voiceOverrides = Spec.VOICE_OVERRIDES.filterNot { it.language == SanyoPhase4VoiceLanguage.ZH }),
        )
        // A depot gone where trains turn.
        assertFinds(Problem.Depot("none at hiroshima"), Checker(depots = Spec.DEPOTS.dropLast(1)))
        // A grid square within 100 m left out.
        assertFinds(Problem.Mesh("okayama"), mesh(4) { it.copy(extra = emptyList()) })
        // A planned milestone in the 2026 map.
        assertFinds(Problem.Milestone("okaden-station-plaza"), milestones(3) { it.copy(status = SanyoPhase4MilestoneStatus.OPENED) })
        // The guideway laid as rails.
        assertFinds(Problem.Traction("astram:1"), lines(10) { it.copy(traction = Traction.STANDARD_DC600) })
        assertFinds(Problem.Traction("hiroden:city"), lines(8) { it.copy(traction = Traction.SHINKANSEN) })
        // A station's English name without its hyphen.
        assertFinds(Problem.EnglishHyphen("higashi-hiroshima"), stations(9) { it.copy(en = "Higashihiroshima") })
    }

    // Android: held to the Swift file

    /** iOS's tests, each here under its own name. */
    @Test
    fun everySwiftTestIsHere() {
        val swiftTests = Regex("""func test(\w+)\(\)""").findAll(iosTests).map { it.groupValues[1].replaceFirstChar(Char::lowercase) }.toSet()
        assertEquals(21, swiftTests.size)
        val here = javaClass.declaredMethods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }.toSet()
        assertEquals(emptySet<String>(), swiftTests - here)
    }

    /** `shinkansenKmOrigin` is `SHINKANSEN_KM_ORIGIN`. */
    private fun kotlinName(swiftName: String) = swiftName.replace(Regex("(?<=[a-z0-9])(?=[A-Z])"), "_").uppercase()

    private fun kotlinClass(name: String): Class<*> = Class.forName("io.github.a91453.railwaygame.$name")

    /** The Swift file's types by name: its keyword, what stands before the brace, and the body. */
    private val swiftTypes: Map<String, Triple<String, String, String>> =
        Regex("""^(enum|struct) (\w+)([^{\n]*)\{\n(.*?)^\}""", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.MULTILINE)).findAll(spec)
            .associate { it.groupValues[2] to Triple(it.groupValues[1], it.groupValues[3], it.groupValues[4]) }

    private fun fields(type: Class<*>) = type.declaredFields.filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }

    /** A Swift struct's stored properties in order, with the default's text or `null`. */
    private fun properties(name: String): List<Pair<String, String?>> =
        Regex("""(?m)^ {4}var (\w+)(?:: [^={\n]+)?(?: = (.+))?$""").findAll(swiftTypes.getValue(name).third)
            .map { it.groupValues[1] to it.groupValues[2].ifEmpty { null } }.toList()

    @Test
    fun everySwiftTypeIsHere() {
        val declared = Regex("""(?m)^(?:\w+ )*(?:enum|struct|class|actor|protocol|extension|typealias|func|let|var) (\w+)""").findAll(spec)
            .map { it.groupValues[1] }.toList()
        assertEquals("a type this test cannot read", declared, swiftTypes.keys.toList())
        assertEquals(34, swiftTypes.size)
        val structs = swiftTypes.filterValues { it.first == "struct" }.keys
        assertEquals(18, structs.size)
        for (name in structs) {
            val extra = if (name == "SanyoPhase4WiringChecker") listOf("announcerSpoken") else emptyList()
            assertTrue(name, properties(name).isNotEmpty())
            assertEquals(name, properties(name).map { it.first } + extra, fields(kotlinClass(name)).map { it.name })
        }
    }

    @Test
    fun everySwiftEnumHasTheSameCases() {
        val enums = swiftTypes.filterValues { it.first == "enum" && "String" in it.second }
        assertEquals(13, enums.size)
        for ((name, type) in enums) {
            val cases = Regex("""(?m)^ {4}case (\w+)(?: = "([^"]+)")?$""").findAll(type.third)
                .map { kotlinName(it.groupValues[1]) to it.groupValues[2].ifEmpty { it.groupValues[1] } }.toList()
            assertEquals("$name has a case this test cannot read", Regex("""(?m)^ {4}case """).findAll(type.third).count(), cases.size)
            val here = kotlinClass(name).enumConstants.orEmpty().map {
                (it as Enum<*>).name to it.javaClass.getMethod("getRawValue").invoke(it)
            }
            assertEquals(name, cases, here)
        }
        val problems = Regex("""(?m)^ {4}case (\w+)\((String(?:, String)?)\)$""").findAll(swiftTypes.getValue("SanyoPhase4WiringProblem").third)
            .associate { it.groupValues[1].replaceFirstChar(Char::uppercase) to it.groupValues[2].split(", ").size }
        assertEquals(26, problems.size)
        assertEquals(problems, Problem::class.java.declaredClasses.associate { it.simpleName to fields(it).size })
        // The loading gauge is GameCore's.
        val loading = trackGauge.substringAfter("public enum LoadingGauge").substringBefore("public static func")
        assertEquals(Regex("""case (\w+)""").findAll(loading).map { it.groupValues[1] }.toList(), SanyoPhase4LoadingGauge.entries.map { it.rawValue })
    }

    /** Holds [here] to what [Literals] read of the Swift; an argument left out has its property's default. */
    private fun assertSame(at: String, swift: Any?, here: Any?) {
        when (here) {
            is List<*> -> {
                assertEquals("$at's length", (swift as List<*>).size, here.size)
                for ((index, pair) in swift.zip(here).withIndex()) assertSame("$at[$index]", pair.first, pair.second)
            }
            is Map<*, *> -> {
                assertEquals(at, (swift as Map<*, *>).keys, here.keys)
                for ((key, value) in here) assertSame("$at[$key]", swift[key], value)
            }
            is Number -> assertEquals(at, swift, here.toDouble())
            is Enum<*> -> assertEquals(at, kotlinName((swift as Case).name), here.name)
            null, is String, is Boolean -> assertEquals(at, swift, here)
            else -> {
                val given = row(swift).toMutableMap()
                val name = here.javaClass.simpleName
                val defaults = if (name in swiftTypes) properties(name).toMap() else emptyMap()
                for ((index, field) in fields(here.javaClass).withIndex()) {
                    val label = listOf(field.name, "#$index").firstOrNull { it in given }
                    val value = if (label != null) {
                        given.remove(label)
                    } else {
                        Literals(checkNotNull(defaults[field.name]) { "$at has no ${field.name}" }).value()
                    }
                    assertSame("$at.${field.name}", value, field.apply { isAccessible = true }.get(here))
                }
                assertEquals("$at has more in Swift", emptySet<String>(), given.keys)
            }
        }
    }

    /** Every constant and every row of every table: the same names, no more and no fewer, and the same values. */
    @Test
    fun everySwiftConstantAndTableIsTheSame() {
        val counts = mapOf("SanyoPhase4WiringSpec" to 23, "SanyoPhase4Mesh" to 1, "SanyoPhase4WiringChecker" to 4)
        for ((name, type) in swiftTypes) {
            val body = type.third
            val constants = Regex("""(?m)^ {4}static let (\w+)(?:: [^=\n]+)? = """).findAll(body)
                .associate { it.groupValues[1] to Literals(body, it.range.last + 1).value() }
            assertEquals("$name has a constant this test cannot read", Regex("""\bstatic (let|var)\b""").findAll(body).count(), constants.size)
            assertEquals(name, counts[name] ?: 0, constants.size)
            if (constants.isEmpty()) continue
            val here = kotlinClass(name).declaredFields
                .filter { Modifier.isStatic(it.modifiers) && !it.isSynthetic && it.name !in setOf("INSTANCE", "Companion") && !it.name.startsWith("$") }
                .associateBy { it.name }
            assertEquals(name, constants.keys.map(::kotlinName).toSet(), here.keys)
            for ((constant, value) in constants) {
                assertSame(constant, value, here.getValue(kotlinName(constant)).apply { isAccessible = true }.get(null))
            }
        }
    }

    /** The JSON has nothing these tests do not hold to the tables but its date and its sources. */
    @Test
    fun theContractHasNoOtherPart() {
        val held = setOf(
            "version", "decision", "task", "region", "baseline", "portals", "shinkansen", "stations", "meshRule", "ttsOverrides", "depots",
            "stoppingPatterns", "tractionClasses", "regionalLines", "throughRunning", "forbiddenSharedTrack", "milestones", "pending",
        )
        assertEquals(setOf("checkedOn", "sources"), contract.keys - held)
        assertEquals(emptySet<String>(), held - contract.keys)
    }

    /** Swift compares letters however they are composed, Kotlin their code units: the same while every text is composed. */
    @Test
    fun everyTextIsComposed() {
        val texts = Regex("\"([^\"]*)\"").findAll(spec).map { it.groupValues[1] }.toList()
        assertTrue(texts.size > 500)
        for (text in texts) assertTrue(text, Normalizer.isNormalized(text, Normalizer.Form.NFC))
    }

    private fun lock(code: String): String =
        MessageDigest.getInstance("SHA-256").digest(code.replace(Regex("\\s+"), "").encodeToByteArray()).joinToString("") { "%02x".format(it) }

    /**
     * What no table shows: the rules. These are the SHA-256 of the Swift code without its
     * comments and white space: when one is not the same, iOS has changed. Carry the change
     * over first, and only then write the new number here.
     */
    @Test
    fun theSwiftCodeIsTheOneThisWasPortedFrom() {
        assertEquals("SanyoPhase4WiringSpec.swift changed: port it, then update this lock", "ec2ceff806c1b4bb0eae7b9ba49ca68cc06a4ca9da087f38b99159a77b26e0c9", lock(spec))
        assertEquals("SanyoPhase4WiringTests.swift changed: port it, then update this lock", "72b2f833f442d670df3d9405fd0174dfd0c088c57e8f092d785a5d10c3a827e4", lock(iosTests))
        val ofRealLine = trackGauge.substringAfter("public static func ofRealLine").substringBefore("\n    }\n")
        assertEquals("TrackGauge.ofRealLine changed: port it, then update this lock", "75a812f499ca2cb8331129f0cc1dd6e782213be9f04465decdd2872f1c501254", lock(ofRealLine))
    }

    /** GameCore's gauges by system, read from its `switch`. */
    @Test
    fun everySystemHasGameCoresGauge() {
        val gauges = mapOf(
            "cape" to SanyoPhase4TrackGauge.CAPE, "standard" to SanyoPhase4TrackGauge.STANDARD, "shinkansen" to SanyoPhase4TrackGauge.SHINKANSEN,
            "forest" to SanyoPhase4TrackGauge.FOREST, "broad" to SanyoPhase4TrackGauge.BROAD,
        )
        for ((name, gauge) in gauges) {
            val made = Regex("""public static let $name = TrackGauge\(\.(\w+)(?:, loading: \.(\w+))?\)""").find(trackGauge)!!.groupValues
            val millimetres = Regex("""case ${made[1]} = ([\d_]+)""").find(trackGauge)!!.groupValues[1].replace("_", "")
            assertEquals(name, millimetres, gauge.rail.name.substringAfter('_'))
            assertEquals(name, made[2].ifEmpty { "conventional" }, gauge.loading.rawValue)
        }
        val body = trackGauge.substringAfter("public static func ofRealLine").substringBefore("\n    }\n")
        val plain = Regex("""case ((?:"\w+",?\s*)+):\s*return \.(\w+)\n""").findAll(body).toList()
        val systems = plain.flatMap { match -> Regex("\"(\\w+)\"").findAll(match.groupValues[1]).map { it.groupValues[1] to match.groupValues[2] } }
        assertEquals(32, systems.size)
        for ((system, gauge) in systems) {
            assertEquals(system, gauges.getValue(gauge), SanyoPhase4TrackGauge.ofRealLine(system))
            assertEquals(system, gauges.getValue(gauge), SanyoPhase4TrackGauge.ofRealLine("$system:N"))
        }
        // The two systems of more than one gauge.
        assertEquals(systems.size + 2, Regex("\"(\\w{2,})\"").findAll(body).count())
        val mixed = mapOf(
            "kintetsu" to "standard", "kintetsu:A" to "standard", "kintetsu:F" to "cape", "kintetsu:N" to "cape", "kintetsu:O" to "cape",
            "kintetsu:P" to "cape", "kintetsu:F:1" to "standard", "fksubway" to "cape", "fksubway:K" to "cape", "fksubway:N" to "standard",
            "kintetsu:" to "standard", "fksubway:" to "cape",
        )
        for ((name, gauge) in mixed) assertEquals(name, gauges.getValue(gauge), SanyoPhase4TrackGauge.ofRealLine(name))
        // Decision 2194: a name that starts with a colon, or has two together after the system, is no line's.
        for (unknown in listOf("", ":", "okaden", "hiroden:city", "astram:1", "JRWEST:A", " jrwest", ":jrwest", "::fksubway:N", "fksubway::N", "kintetsu::F")) {
            assertNull(unknown, SanyoPhase4TrackGauge.ofRealLine(unknown))
        }
    }

    // Android: the announcer's dictionary, which only iOS has

    private val dictionaries: Map<AdvisorLanguage, Map<String, String>> by lazy {
        val code = swift("Sources/GamePresentation/CabAnnouncerPronunciation.swift")
        fun constant(name: String): Any? {
            val start = checkNotNull(Regex("""private static let $name: [^=]+ = """).find(code)) { name }
            return Literals(code, start.range.last + 1).value()
        }
        @Suppress("UNCHECKED_CAST")
        fun table(value: Any?) = value as Map<String, String>
        // Each Kansai station is (zh, ja, en, what is said in Japanese, what is said in English).
        val kansai = (constant("kansai") as List<*>).map { row(it).values.map { name -> name as String } }
        val japanese = table(row(constant("japaneseOverrides"))["#0"]).toMutableMap()
        for (names in kansai) for (key in names.take(3)) if (key != names[3]) japanese[key] = names[3]
        mapOf(
            AdvisorLanguage.TRADITIONAL_CHINESE to table(constant("traditionalChineseOverrides")),
            AdvisorLanguage.JAPANESE to japanese,
        )
    }

    /** iOS's `CabAnnouncerPronunciation.spoken`, for the two languages the contract has overrides in. */
    private fun iosSpoken(name: String, language: AdvisorLanguage): String = name.trim().let { dictionaries.getValue(language)[it] ?: it }

    @Test
    fun theVoiceOverridesAgreeWithIosAnnouncer() {
        assertEquals("七里岸", iosSpoken("唭哩岸", AdvisorLanguage.TRADITIONAL_CHINESE))
        assertEquals("こくら", iosSpoken("小倉", AdvisorLanguage.JAPANESE))
        assertEquals("ひめじま", iosSpoken("姬島", AdvisorLanguage.JAPANESE))
        for (entry in Spec.VOICE_OVERRIDES) {
            val station = station(entry.station)
            val (name, language) = when (entry.language) {
                SanyoPhase4VoiceLanguage.JA -> station.ja to AdvisorLanguage.JAPANESE
                SanyoPhase4VoiceLanguage.ZH -> station.zh to AdvisorLanguage.TRADITIONAL_CHINESE
            }
            assertTrue(name, iosSpoken(name, language) in listOf(name, entry.writeAs))
        }
        // A name the dictionary says another way than the override.
        val renamed = stations(3) { it.copy(ja = "小倉", zh = "崁頂") }
        assertEquals(emptyList<Problem>(), renamed.problems())
        assertEquals(
            listOf(Problem.AnnouncerConflict("ja|aioi"), Problem.AnnouncerConflict("zh|aioi")),
            renamed.copy(announcerSpoken = ::iosSpoken).problems(),
        )
        assertEquals(emptyList<Problem>(), renamed.copy(announcerSpoken = ::iosSpoken, checksAnnouncer = false).problems())
        // The dictionary saying just what the override does is no conflict.
        val same = Checker(announcerSpoken = { name, language -> if (name == "相生" && language == AdvisorLanguage.JAPANESE) "あいおい" else name })
        assertEquals(emptyList<Problem>(), same.problems())
    }

    // Android: every rule broken

    /**
     * Each breakage with everything the checker says of it, in order, as the Swift code
     * reads: iOS's own test only asks whether one problem is among them.
     */
    private val breakages: List<Pair<Checker, List<Problem>>> by lazy {
        val shinkansen = Traction.SHINKANSEN.rawValue
        val jr = Traction.CAPE_DC1500.rawValue
        val standard = Traction.STANDARD_DC600.rawValue
        val opened = SanyoPhase4MilestoneStatus.OPENED
        val item = SanyoPhase4PendingItem("game", "x", "y")
        listOf(
            // Stations.
            stations(3) { it.copy(id = "himeji") } to listOf(
                Problem.Duplicate("himeji"), Problem.Pattern("hikariOkayama"), Problem.TrainsPerHour("himeji"), Problem.Voice("ja|aioi"), Problem.Voice("zh|aioi"),
                Problem.Voice("ja|himeji"), Problem.Voice("zh|himeji"),
            ),
            stations(3) { it.copy(municipalityJA = " ") } to listOf(Problem.EmptyField("aioi")),
            stations(3) { it.copy(municipalityCode = "2820") } to listOf(Problem.EmptyField("aioi.municipalityCode")),
            stations(3) { it.copy(municipalityCode = "2820x") } to listOf(Problem.EmptyField("aioi.municipalityCode")),
            stations(4) { it.copy(kana = "オカヤマ") } to listOf(Problem.NotHiragana("okayama")),
            stations(4) { it.copy(kana = "おかやまー") } to emptyList(),
            stations(5) { it.copy(en = "Shinkurashiki") } to listOf(Problem.EnglishHyphen("shin-kurashiki")),
            stations(1) { it.copy(en = "Nishi Akashi") } to listOf(Problem.EnglishHyphen("nishi-akashi")),
            stations(7) { it.copy(km = 217.7) } to listOf(Problem.Kilometres("fukuyama→shin-onomichi")),
            stations(7) { it.copy(km = Double.NaN) } to listOf(Problem.Kilometres("fukuyama→shin-onomichi"), Problem.Kilometres("shin-onomichi→mihara")),
            stations(0) { it.copy(region = Region.JP_SANYO) } to listOf(Problem.Region("shin-kobe")),
            stations(1) { it.copy(region = Region.JP_KANSAI) } to listOf(Problem.Region("nishi-akashi")),
            stations(11) { it.copy(region = Region.JP_SANYO) } to listOf(Problem.Region("shin-iwakuni")),
            stations(2) { it.copy(tphMin = 3) } to listOf(Problem.TrainsPerHour("himeji"), Problem.PendingMissing("station:himeji|daytimeDownTph")),
            stations(2) { it.copy(tphMin = 0) } to listOf(Problem.TrainsPerHour("himeji")),
            stations(2) { it.copy(tphMin = 1, tphMax = 1) } to listOf(Problem.TrainsPerHour("himeji")),
            stations(2) { it.copy(extraTerminatingTph = -1) } to listOf(Problem.TrainsPerHour("himeji")),
            stations(2) { it.copy(extraTerminatingTph = 1) } to
                listOf(Problem.TrainsPerHour("himeji"), Problem.PendingMissing("station:himeji|daytimeDownTph")),
            Checker(stations = Spec.STATIONS + station("shin-iwakuni").copy(id = "tokuyama", km = 383.6, ttsJA = SanyoPhase4TTSRisk.LOW)) to listOf(
                Problem.Count("stations 13"), Problem.Region("shin-iwakuni"), Problem.AllStopSkipped("kodamaSanyo", "tokuyama"),
                Problem.PendingMissing("station:tokuyama|daytimeDownTph"),
            ),
            // Layouts.
            layout(1) { it.copy(platforms = 0, platformTracks = 0, totalTracks = 2) } to listOf(Problem.Layout("nishi-akashi")),
            layout(1) { it.copy(passingTracks = 0, totalTracks = 2) } to listOf(Problem.Layout("nishi-akashi")),
            layout(1) { it.copy(passingTracks = null) } to listOf(Problem.Layout("nishi-akashi")),
            layout(1) { it.copy(totalTracks = 5) } to listOf(Problem.Layout("nishi-akashi")),
            layout(1) { it.copy(platformTracks = 3, totalTracks = 5) } to listOf(Problem.Layout("nishi-akashi")),
            layout(1) { it.copy(allTrainsStop = true) } to
                listOf("nozomiHakataA", "nozomiHakataB", "nozomiHiroshima", "sakura").map { Problem.AllStopSkipped(it, "nishi-akashi") },
            layout(1) { it.copy(passing = SanyoPhase4Passing.UNCERTAIN, passingTracks = null, totalTracks = null) } to
                listOf(Problem.PendingMissing("station:nishi-akashi|layout.passing")),
            layout(2) { it.copy(trackNumbers = it.trackNumbers.drop(1)) } to listOf(Problem.Layout("himeji")),
            layout(2) { it.copy(trackNumbers = it.trackNumbers.drop(1) + it.trackNumbers[1]) } to listOf(Problem.Layout("himeji")),
            layout(2) { it.copy(form = SanyoPhase4PlatformForm.ISLAND) } to listOf(Problem.Layout("himeji")),
            layout(4) { it.copy(form = SanyoPhase4PlatformForm.ISLAND_AND_OPPOSED) } to listOf(Problem.Layout("okayama")),
            layout(4) { it.copy(allTrainsStop = false) } to listOf(Problem.Layout("okayama")),
            layout(4) { it.copy(passingTracks = 1, totalTracks = 5) } to listOf(Problem.Layout("okayama")),
            layout(8) { it.copy(totalTracks = 2) } to listOf(Problem.Layout("mihara")),
            layout(10) { it.copy(reservedPlatforms = 2) } to listOf(Problem.Layout("hiroshima")),
            layout(10) { it.copy(reservedPlatformTracks = 4) } to listOf(Problem.Layout("hiroshima")),
            layout(10) { it.copy(reservedPlatforms = 2, reservedPlatformTracks = null) } to emptyList(),
            // One of each is enough.
            layout(1) { it.copy(platforms = 1, platformTracks = 1, passingTracks = 1, totalTracks = 2) } to emptyList(),
            // Patterns.
            Checker(patterns = Spec.STOPPING_PATTERNS + Spec.STOPPING_PATTERNS[3].copy(stops = emptyList())) to
                listOf(Problem.Duplicate("pattern:sakura"), Problem.Pattern("sakura")),
            patterns(0) { it.copy(stops = listOf("shin-kobe", "fukuyama", "okayama", "hiroshima")) } to listOf(Problem.Pattern("nozomiHakataA")),
            patterns(0) { it.copy(stops = it.stops + "hiroshima") } to listOf(Problem.Pattern("nozomiHakataA")),
            patterns(0) { it.copy(shinOsakaMinute = 60) } to listOf(Problem.Pattern("nozomiHakataA")),
            patterns(0) { it.copy(shinOsakaMinute = -1) } to listOf(Problem.Pattern("nozomiHakataA")),
            patterns(0) { it.copy(shinOsakaMinute = 0) } to emptyList(),
            patterns(0) { it.copy(shinOsakaMinute = 41) } to listOf(Problem.Pattern("nozomiHakataB")),
            patterns(2) { it.copy(to = "博多") } to listOf(Problem.Pattern("nozomiHiroshima")),
            patterns(5) { it.copy(from = "広島") } to listOf(Problem.Pattern("kodamaSanyo")),
            patterns(1) { it.copy(stops = it.stops - "okayama") } to listOf(
                Problem.AllStopSkipped("nozomiHakataB", "okayama"), Problem.PassedWithoutPassingTrack("nozomiHakataB", "okayama"),
                Problem.PendingMissing("station:okayama|daytimeDownTph"),
            ),
            patterns(5) { it.copy(stops = it.stops - "mihara") } to
                listOf(Problem.AllStopSkipped("kodamaSanyo", "mihara"), Problem.PendingMissing("station:mihara|daytimeDownTph")),
            without("station:fukuyama", "daytimeDownTph") to listOf(Problem.PendingMissing("station:fukuyama|daytimeDownTph")),
            // Depots.
            Checker(depots = Spec.DEPOTS + Spec.DEPOTS[0]) to listOf(Problem.Duplicate("depot:okayama")),
            depots(0) { it.copy(station = "kokura") } to listOf(Problem.Depot("okayama"), Problem.Depot("none at okayama")),
            depots(0) { it.copy(inspectionTracks = 0) } to listOf(Problem.Depot("okayama")),
            depots(0) { it.copy(stablingTracks = 0) } to listOf(Problem.Depot("okayama")),
            depots(0) { it.copy(testTracks = -1) } to listOf(Problem.Depot("okayama")),
            depots(0) { it.copy(arrivalTracks = listOf(SanyoPhase4ArrivalTracks(listOf(1), 8))) } to
                listOf(Problem.Depot("okayama too short for hikariOkayama")),
            depots(0) { it.copy(arrivalTracks = listOf(SanyoPhase4ArrivalTracks(listOf(1), 7))) } to
                listOf(Problem.Depot("okayama too short for hikariOkayama"), Problem.Depot("okayama too short for kodamaSanyo")),
            depots(1) { it.copy(arrivalTracks = it.arrivalTracks + SanyoPhase4ArrivalTracks(listOf(12), 8)) } to listOf(Problem.Depot("hiroshima")),
            depots(1) { it.copy(arrivalTracks = it.arrivalTracks + SanyoPhase4ArrivalTracks(emptyList(), 8)) } to listOf(Problem.Depot("hiroshima")),
            depots(1) { it.copy(arrivalTracks = it.arrivalTracks + SanyoPhase4ArrivalTracks(listOf(21), 0)) } to listOf(Problem.Depot("hiroshima")),
            depots(0) { it.copy(inspectionTracks = 1, stablingTracks = 1, testTracks = 0) } to emptyList(),
            depots(1) { it.copy(arrivalTracks = it.arrivalTracks + SanyoPhase4ArrivalTracks(listOf(21), 1)) } to emptyList(),
            // Voice.
            Checker(voiceOverrides = Spec.VOICE_OVERRIDES + Spec.VOICE_OVERRIDES[0]) to listOf(Problem.Duplicate("voice:ja|shin-kobe")),
            Checker(voiceOverrides = Spec.VOICE_OVERRIDES + Spec.VOICE_OVERRIDES[0].copy(station = "kokura")) to listOf(Problem.Voice("ja|kokura")),
            Checker(voiceOverrides = Spec.VOICE_OVERRIDES + Spec.VOICE_OVERRIDES[3].copy(station = "mihara")) to listOf(Problem.Voice("zh|mihara")),
            voices(0) { it.copy(misreadings = emptyList()) } to listOf(Problem.Voice("ja|shin-kobe")),
            voices(0) { it.copy(misreadings = it.misreadings + it.writeAs) } to listOf(Problem.Voice("ja|shin-kobe")),
            voices(0) { it.copy(writeAs = "しんかんべ") } to listOf(Problem.Voice("ja|shin-kobe")),
            voices(3) { it.copy(writeAs = "") } to listOf(Problem.Voice("zh|aioi")),
            voices(3) { it.copy(writeAs = "箱生") } to emptyList(),
            // Traction.
            Checker(forbidden = Spec.FORBIDDEN_SHARED_TRACK + SanyoPhase4ForbiddenPair(Traction.SHINKANSEN, Traction.STANDARD_DC600, "x")) to
                listOf(Problem.Duplicate("forbidden:$shinkansen|$standard")),
            Checker(forbidden = Spec.FORBIDDEN_SHARED_TRACK.with(0) { it.copy(reason = "") }) to listOf(Problem.ForbiddenWrong(standard, shinkansen)),
            Checker(forbidden = Spec.FORBIDDEN_SHARED_TRACK + SanyoPhase4ForbiddenPair(Traction.CAPE_DC1500, Traction.CAPE_DC1500, "x")) to
                listOf(Problem.ForbiddenWrong(jr, jr)) +
                listOf("jrwest:yakumo" to "jrwest:sanyo-okayama", "jrwest:kabe" to "jrwest:sanyo-hiroshima", "jrwest:kure" to "jrwest:sanyo-hiroshima")
                    .map { Problem.ThroughRun(it.first, it.second) },
            Checker(throughRunning = listOf(SanyoPhase4ThroughRun("jrwest:kure", "jrwest:kure", "x"))) to
                listOf(Problem.ThroughRun("jrwest:kure", "jrwest:kure")),
            Checker(throughRunning = listOf(SanyoPhase4ThroughRun("jrwest:kure", "jrwest:geibi", "x"))) to
                listOf(Problem.ThroughRun("jrwest:kure", "jrwest:geibi")),
            // Lines.
            Checker(regionalLines = Spec.REGIONAL_LINES + Spec.REGIONAL_LINES[7]) to
                listOf(Problem.Count("regional lines 12"), Problem.Duplicate("line:jrwest:kure")),
            // Two lines of one name: the first is the one that others run onto.
            Checker(regionalLines = Spec.REGIONAL_LINES + Spec.REGIONAL_LINES[7].copy(traction = Traction.RUBBER_DC750)) to listOf(
                Problem.GameGauge("jrwest:kure"), Problem.Count("regional lines 12"), Problem.Duplicate("line:jrwest:kure"),
                Problem.Traction("jrwest:kure"),
            ),
            lines(7) { it.copy(nameJA = "") } to listOf(Problem.EmptyField("jrwest:kure")),
            lines(7) { it.copy(nameZH = "") } to listOf(Problem.EmptyField("jrwest:kure")),
            lines(7) { it.copy(nameEN = "") } to listOf(Problem.EmptyField("jrwest:kure")),
            lines(10) { it.copy(id = "astram") } to listOf(Problem.EmptyField("astram")),
            lines(7) { it.copy(termini = listOf("三原")) } to listOf(Problem.Line("jrwest:kure")),
            lines(7) { it.copy(lengthKm = 0.05) } to emptyList(),
            lines(7) { it.copy(lengthKm = 0.0) } to listOf(Problem.Line("jrwest:kure")),
            lines(7) { line -> line.copy(stock = line.stock.map { it.copy(carsMin = 7) }) } to listOf(Problem.Line("jrwest:kure|227系")),
            lines(7) { line -> line.copy(stock = line.stock.map { it.copy(carsMin = 0) }) } to listOf(Problem.Line("jrwest:kure|227系")),
            lines(7) { line -> line.copy(stock = line.stock.map { it.copy(carsMin = 1) }) } to emptyList(),
            lines(7) { line -> line.copy(stock = line.stock.map { it.copy(carsMin = null) }) } to listOf(Problem.Line("jrwest:kure|227系")),
            lines(7) { line -> line.copy(stock = line.stock.map { it.copy(since = "2026-12-15") }) } to listOf(Problem.Line("jrwest:kure|227系")),
            lines(7) { line -> line.copy(stock = line.stock.map { it.copy(since = "2026-12-14") }) } to emptyList(),
            lines(10) { it.copy(retired = listOf(SanyoPhase4Retired("6000系", "2027-01-01"))) } to listOf(Problem.Line("astram:1|6000系")),
            lines(10) { it.copy(retired = listOf(SanyoPhase4Retired("6000系", "2026-12-14"))) } to emptyList(),
            lines(10) { it.copy(retired = listOf(SanyoPhase4Retired("7000系", "2025-05-18"))) } to listOf(Problem.Line("astram:1|7000系")),
            lines(1) { it.copy(formationMin = 4) } to listOf(Problem.Line("jrwest:marine-liner")),
            // Stock whose length is not known adds nothing to the shortest train.
            lines(1) { line -> line.copy(formationMin = 3, stock = line.stock.with(0) { it.copy(carsMin = null, carsMax = null) }) } to emptyList(),
            lines(1) { it.copy(formationMax = 5) } to emptyList(),
            lines(1) { it.copy(formationMax = 4) } to listOf(Problem.Line("jrwest:marine-liner")),
            lines(2) { line -> line.copy(service = line.service.map { it.copy(headwayMin = 60.0) }) } to listOf(Problem.Line("jrwest:yakumo|岡山–伯耆大山")),
            lines(2) { line -> line.copy(service = line.service.map { it.copy(trainsPerDay = null) }) } to listOf(Problem.Line("jrwest:yakumo|岡山–伯耆大山")),
            lines(6) { line -> line.copy(service = line.service.with(0) { it.copy(tphMax = null) }) } to listOf(Problem.Line("jrwest:kabe|広島–緑井")),
            lines(6) { line -> line.copy(service = line.service.with(0) { it.copy(tphMax = 2) }) } to listOf(Problem.Line("jrwest:kabe|広島–緑井")),
            lines(6) { line -> line.copy(service = line.service.with(0) { it.copy(tphMin = 0) }) } to listOf(Problem.Line("jrwest:kabe|広島–緑井")),
            lines(6) { it.copy(service = emptyList()) } to listOf(Problem.PendingMissing("line:jrwest:kabe|service")),
            lines(6) { it.copy(stock = emptyList()) } to listOf(Problem.PendingMissing("line:jrwest:kabe|stock")),
            lines(0) { line -> line.copy(stock = line.stock.map { it.copy(sharedBodyWith = null) }) } to listOf(Problem.Line("sharedBody 227系0番台")),
            lines(10) { it.copy(traction = Traction.CAPE_DC600) } to listOf(Problem.Traction("astram:1")),
            lines(7) { it.copy(traction = Traction.RUBBER_DC750) } to listOf(
                Problem.ThroughRun("jrwest:kure", "jrwest:sanyo-hiroshima"), Problem.GameGauge("jrwest:kure"), Problem.Traction("jrwest:kure"),
            ),
            lines(7) { it.copy(traction = Traction.RUBBER_DC750) }.copy(checksGameGauge = false, throughRunning = emptyList()) to
                listOf(Problem.Traction("jrwest:kure")),
            without("game", "guideway").copy(regionalLines = Spec.REGIONAL_LINES.dropLast(1)) to listOf(Problem.Count("regional lines 10")),
            without("game", "guideway") to listOf(Problem.PendingMissing("game|guideway")),
            without("game", "TrackGauge.ofRealLine") to listOf(Problem.PendingMissing("game|TrackGauge.ofRealLine")),
            without("game", "TrackGauge.ofRealLine").copy(checksGameGauge = false) to emptyList(),
            // Milestones.
            Checker(milestones = Spec.MILESTONES + Spec.MILESTONES[3]) to listOf(
                Problem.Duplicate("milestone:okaden-station-plaza"), Problem.Milestone("okaden-station-plaza→okaden-station-plaza"),
            ),
            milestones(3) { it.copy(status = opened) } to listOf(Problem.Milestone("okaden-station-plaza")),
            milestones(3) { it.copy(date = "2026-12") } to listOf(Problem.Milestone("okaden-station-plaza")),
            milestones(3) { it.copy(date = "2027") } to listOf(Problem.Milestone("okaden-station-plaza")),
            milestones(3) { it.copy(date = "20270-03") } to listOf(Problem.Milestone("okaden-station-plaza")),
            milestones(3) { it.copy(date = "2027--03") } to emptyList(),
            milestones(2) { it.copy(date = "2026-03") } to listOf(Problem.Milestone("hiroden-loop")),
            milestones(2) { it.copy(date = "2025-08-03") } to listOf(Problem.Milestone("hiroden-ekimae-ohashi→hiroden-loop")),
            milestones(2) { it.copy(subject = "station:kokura") } to listOf(Problem.Milestone("hiroden-loop")),
            milestones(2) { it.copy(subject = "line:hiroden:loop") } to listOf(Problem.Milestone("hiroden-loop")),
            milestones(2) { it.copy(subject = "hiroden:city") } to listOf(Problem.Milestone("hiroden-loop")),
            without("milestone:okaden-station-plaza", "date") to listOf(Problem.PendingMissing("milestone:okaden-station-plaza|date")),
            // PLATEAU and grid squares.
            plateau(2) { it.copy(fiscalYears = emptyList()) } to listOf(Problem.Plateau("himeji")),
            plateau(2) { it.copy(fiscalYears = listOf(2019)) } to listOf(Problem.Plateau("himeji")),
            plateau(2) { it.copy(fiscalYears = listOf(2027)) } to listOf(Problem.Plateau("himeji")),
            plateau(2) { it.copy(fiscalYears = listOf(2020, 2026)) } to emptyList(),
            plateau(2) { it.copy(lods = listOf("LOD1")) } to listOf(Problem.Plateau("himeji")),
            plateau(2) { it.copy(lods = listOf("LOD1"), lod2Confirmed = false) } to listOf(Problem.PendingMissing("plateau:himeji|lod2")),
            plateau(4) { it.copy(lod2AreaKm2 = 1.0) } to listOf(Problem.Plateau("okayama")),
            plateau(10) { it.copy(fiscalYears = listOf(2026)) } to listOf(Problem.Plateau("hiroshima")),
            plateau(10) { it.copy(fiscalYears = listOf(2025)) } to emptyList(),
            plateau(10) { it.copy(predates = "okaden-station-plaza") } to listOf(Problem.Plateau("hiroshima")),
            plateau(10) { it.copy(predates = "x") } to listOf(Problem.Plateau("hiroshima")),
            without("plateau:hiroshima", "predates") to listOf(Problem.PendingMissing("plateau:hiroshima|predates")),
            mesh(0) { it.copy(station = "52350146") } to listOf(Problem.Mesh("shin-kobe")),
            mesh(0) { it.copy(station = "52350146", extra = listOf("52350145")) } to listOf(Problem.Mesh("shin-kobe")),
            mesh(0) { it.copy(extra = listOf("52350145")) } to listOf(Problem.Mesh("shin-kobe"), Problem.Mesh("shin-kobe|52350145")),
            mesh(0) { it.copy(extra = listOf("52350147")) } to listOf(Problem.Mesh("shin-kobe|52350147")),
            mesh(10) { it.copy(extra = it.extra.dropLast(1)) } to listOf(Problem.Mesh("hiroshima")),
            without("stations", "lat/lon").copy(stations = Spec.STATIONS.map { it.copy(mesh = it.mesh ?: station("shin-kobe").mesh) }) to emptyList(),
            without("stations", "lat/lon") to listOf(Problem.PendingMissing("stations|lat/lon")),
            // Pending.
            Checker(pending = Spec.PENDING + Spec.PENDING[0]) to listOf(Problem.Duplicate("pending:station:mihara|layout.passing")),
        ) + Spec.FORBIDDEN_SHARED_TRACK.map { pair ->
            // Any of the six pairs left out, named in the classes' order.
            val (a, b) = listOf(pair.a, pair.b).sorted()
            Checker(forbidden = Spec.FORBIDDEN_SHARED_TRACK - pair) to listOf(Problem.ForbiddenUnlisted(a.rawValue, b.rawValue))
        } + listOf(
            "station:kokura", "plateau:kokura", "depot:himeji", "line:jrwest", "milestone:x", "station", "stations:himeji", "game:x", "x", "",
        ).map { Checker(pending = Spec.PENDING + item.copy(scope = it)) to listOf(Problem.PendingUnknown("$it|x")) } + listOf(
            Checker(pending = Spec.PENDING + item.copy(field = "")) to listOf(Problem.PendingUnknown("game|")),
            Checker(pending = Spec.PENDING + item.copy(resolveWhen = "")) to listOf(Problem.PendingUnknown("game|x")),
            Checker(pending = Spec.PENDING + item) to emptyList(),
        )
    }

    @Test
    fun everyBreakageIsReportedInFull() {
        val wrong = breakages.withIndex().mapNotNull { (index, breakage) ->
            val found = breakage.first.problems()
            if (found == breakage.second) null else "$index: expected ${breakage.second}, found $found"
        }
        assertEquals("", wrong.joinToString("\n"))
        val found = breakages.flatMap { it.second }.map { it.javaClass.simpleName }.toSet()
        // The announcer's has a test of its own.
        assertEquals(Problem::class.java.declaredClasses.map { it.simpleName }.toSet() - "AnnouncerConflict", found)
    }

    /** Nothing waits to be registered once every line on rails is: the guideway never will be. */
    @Test
    fun onlyLinesOnRailsWaitForTheGaugeTable() {
        val waiting = Problem.PendingMissing("game|TrackGauge.ofRealLine")
        val registered = Spec.REGIONAL_LINES.filter { it.system in listOf("jrwest", "astram") }
        assertFalse(waiting in without("game", "TrackGauge.ofRealLine").copy(regionalLines = registered).problems())
        assertFalse(waiting in without("game", "TrackGauge.ofRealLine").copy(regionalLines = registered.dropLast(1)).problems())
    }

    // Android: the grid's edges

    @Test
    fun aGridSquareReadsBackFromItsCode() {
        for (row in listOf(0, 79, 80, 4_160, 4_161, 7_999)) {
            for (column in listOf(0, 9, 10, 2_711, 7_999)) {
                val code = Mesh.code(row, column)
                assertEquals(8, code.length)
                assertEquals(SanyoPhase4MeshIndex(row, column), Mesh.indices(of = code))
            }
        }
        for (bad in listOf("", "513377931", "5133779a", "5133779x", "-1337793")) assertNull(bad, Mesh.indices(of = bad))
    }

    @Test
    fun theEdgesAddUpToTheSquare() {
        val edges = Mesh.edgeDistancesM(lat = 34.66642, lon = 133.91811)
        val metresPerDegree = 6_371_008.8 * Math.PI / 180
        assertEquals(metresPerDegree / 120, edges.south + edges.north, 1e-6)
        assertEquals(metresPerDegree * Math.cos(Math.toRadians(34.66642)) / 80, edges.west + edges.east, 1e-6)
        // On an edge the point is in the square north and east of it.
        assertEquals(SanyoPhase4MeshIndex(4_200, 2_800), Mesh.indices(lat = 35.0, lon = 135.0))
        assertEquals(0.0, Mesh.edgeDistancesM(lat = 35.0, lon = 135.0).south, 0.0)
        // An edge exactly as far as the distance is not within it.
        assertEquals(listOf("52404000"), Mesh.required(lat = 35.0, lon = 140.0, withinM = 0.0))
        assertEquals(listOf("51337793"), Mesh.required(lat = 34.66642, lon = 133.91811, withinM = edges.north))
        val east = Mesh.edgeDistancesM(lat = 34.48905, lon = 133.36173).east
        assertEquals(listOf("51335288"), Mesh.required(lat = 34.48905, lon = 133.36173, withinM = east))
        // All nine squares when the distance is wider than the square, the point's own first.
        val all = Mesh.required(lat = 35.0, lon = 135.0, withinM = 2_000.0)
        val own = Mesh.code(4_200, 2_800)
        assertEquals(9, all.toSet().size)
        assertEquals(own, all.first())
        for (cell in all.drop(1)) assertTrue(cell, Mesh.areNeighbours(own, cell) && Mesh.areNeighbours(cell, own))
        assertFalse(Mesh.areNeighbours(own, own))
        assertFalse(Mesh.areNeighbours(own, Mesh.code(4_202, 2_800)))
        assertFalse(Mesh.areNeighbours(own, Mesh.code(4_200, 2_802)))
        assertFalse(Mesh.areNeighbours(own, "x"))
        assertFalse(Mesh.areNeighbours("x", own))
    }
}

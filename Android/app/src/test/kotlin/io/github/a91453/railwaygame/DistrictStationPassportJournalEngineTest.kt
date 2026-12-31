package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import io.github.a91453.railwaygame.DistrictStationPassportJournalEngine as Engine
import io.github.a91453.railwaygame.DistrictStationPassportJournalSpec as Spec

/**
 * Decision 2087: [DistrictStationPassportJournalSpec] and
 * [DistrictStationPassportJournalEngine]. It asks the same sixteen cases and the same
 * 20,000 random questions as iOS's `DistrictStationPassportJournalTests.swift`, and
 * reads the Swift files to hold every constant, text and answer here to them.
 */
class DistrictStationPassportJournalEngineTest {
    private val ride = RideLegQualification(
        isWindowOrCabView = true, boardedAtPreviousStop = true, isContinuous = true, doorsOpenedOnArrival = true, distanceM = 900, elapsedSec = 70,
    )

    // The rules

    @Test
    fun theWorkedCases() {
        assertEquals((1..16).map { "C" + it.toString().padStart(2, '0') }, Spec.cases.map { it.id })
        for (question in Spec.cases) {
            val answer = Engine.answer(question)
            assertEquals(question.expected, answer)
            assertEquals(question.id, question.digest, Spec.fnv1a64(answer))
            assertTrue(question.id, answer.endsWith("merge=true,true,true"))
        }
    }

    @Test
    fun hashIsFnv1a() {
        // The published test vectors.
        assertEquals(0xcbf29ce484222325uL, Spec.fnv1a64(""))
        assertEquals(0xaf63dc4c8601ec8cuL, Spec.fnv1a64("a"))
        assertEquals(0x85944171f73967e8uL, Spec.fnv1a64("foobar"))
    }

    @Test
    fun aWholeRide() {
        assertTrue(ride.copy(distanceM = 200, elapsedSec = 0).isQualified)
        assertTrue(ride.copy(distanceM = 0, elapsedSec = 10).isQualified)
        assertFalse(ride.copy(distanceM = 199, elapsedSec = 9).isQualified)
        assertFalse(ride.copy(distanceM = Long.MIN_VALUE, elapsedSec = Long.MIN_VALUE).isQualified)
        assertFalse(ride.copy(isWindowOrCabView = false).isQualified)
        assertFalse(ride.copy(boardedAtPreviousStop = false).isQualified)
        assertFalse(ride.copy(isContinuous = false).isQualified)
        assertFalse(ride.copy(doorsOpenedOnArrival = false).isQualified)
    }

    @Test
    fun everyStationWithoutAnIndoorWalkIsCompleteAfterTheRide() {
        for (station in Spec.stations.filter { it.region in PassportRegionCode.activeLaunchRegions }) {
            val ridden = Engine.recordRide(PassportJournalSavePayload(), station.id, ride, 5)
            val walked = Engine.recordWalk(ridden, station.id, 6)
            fun state(payload: PassportJournalSavePayload) = Engine.journal(payload).stations.first { it.id == station.id }
            assertEquals(station.id, !station.hasIndoorWalk, state(ridden).isComplete)
            assertTrue(station.id, state(walked).isComplete)
            assertEquals(if (station.hasIndoorWalk) PassportUnlockStage.COLOR_BY_WALK else PassportUnlockStage.FOOD_BY_RIDE, state(walked).stage)
        }
    }

    @Test
    fun nothingOfARegionThatIsNotOpenIsShown() {
        val all = PassportJournalSavePayload(Spec.stations.map { PassportJournalRecord(it.id, 1, 2, 3) })
        for (payload in listOf(PassportJournalSavePayload(), all)) {
            val journal = Engine.journal(payload)
            assertEquals(
                mapOf(PassportRegionCode.TAIWAN to 20, PassportRegionCode.HONG_KONG to 6),
                journal.stations.groupingBy { it.entry.region }.eachCount(),
            )
            assertEquals(listOf(26, 25), listOf(journal.totalStations, journal.totalFoods))
            assertTrue((journal.collectedFoodIDs + journal.lineBadges.map { it.lineGroupID }).none { it.startsWith("jp-") })
        }
        val whole = Engine.journal(all)
        assertEquals(listOf(26, 25), listOf(whole.completedStations, whole.completedFoods))
        assertTrue(whole.lineBadges.all { it.isEarned })
        assertEquals(28, Engine.journal(all, PassportRegionCode.entries.toSet()).stations.size)
    }

    @Test
    fun aStampOpensThePageOfItsOwnRegionOnly() {
        fun opened(region: PassportRegionCode) =
            Engine.recordService(PassportJournalSavePayload(), listOf(PassportServiceStamp(region, "台北", 9), PassportServiceStamp(region, "台北", 4))).records
        assertEquals(listOf(PassportJournalRecord("tw:station:taipei", 4, null, null)), opened(PassportRegionCode.TAIWAN))
        assertEquals(emptyList<PassportJournalRecord>(), opened(PassportRegionCode.KANSAI))
    }

    @Test
    fun randomQuestionsHaveTheSameAnswersAsIos() {
        assertEquals(DistrictPassportQuestions.answers, DistrictPassportQuestions.sums())
    }

    // The Swift files

    private fun swift(path: String) = StringsAndWiringTestSources.repositoryFile(path).readText()

    private val spec = swift("Sources/GamePresentation/DistrictStationPassportJournalSpec.swift").replace(Regex("//.*"), "")
    private val engine = swift("Sources/GamePresentation/DistrictStationPassportJournalEngine.swift").replace(Regex("//.*"), "")

    /** `HONG_KONG` as Swift writes it. */
    private fun swiftName(entry: Enum<*>) =
        entry.name.lowercase().split("_").reduce { name, part -> name + part.replaceFirstChar { it.uppercase() } }

    @Test
    fun everySwiftConstantIsHereWithItsValue() {
        val declared = Regex("""static let (\w+): U?Int64 = (\w+)""").findAll(spec)
            .associate { it.groupValues[1] to it.groupValues[2].replace("_", "") }
            .mapValues { (_, text) -> if (text.startsWith("0x")) text.drop(2).toULong(16).toString() else text }
        assertEquals(
            mapOf(
                "currentSchemaVersion" to Spec.CURRENT_SCHEMA_VERSION.toString(),
                "minimumRideDistanceM" to Spec.MINIMUM_RIDE_DISTANCE_M.toString(),
                "minimumRideElapsedSec" to Spec.MINIMUM_RIDE_ELAPSED_SEC.toString(),
                "fnvOffsetBasis" to Spec.FNV_OFFSET_BASIS.toString(),
                "fnvPrime" to Spec.FNV_PRIME.toString(),
            ),
            declared,
        )
    }

    @Test
    fun everySwiftEnumHasTheSameCasesInTheSameOrder() {
        fun declared(name: String) = Regex("""(?m)^    case (\w+)(?: = "?([\w-]+)"?)?$""")
            .findAll(spec.substringAfter("public enum $name:").substringBefore("\n}")).map { it.groupValues[1] to it.groupValues[2] }.toList()
        assertEquals(PassportRegionCode.entries.map { swiftName(it) to it.rawValue }, declared("PassportRegionCode"))
        assertEquals(PassportEntryLifecycle.entries.map { swiftName(it) to "" }, declared("PassportEntryLifecycle"))
        assertEquals(PassportEntryLifecycle.entries.map { it.rawValue }, PassportEntryLifecycle.entries.map(::swiftName))
        assertEquals(PassportUnlockStage.entries.map { swiftName(it) to "${it.rawValue}" }, declared("PassportUnlockStage"))
        val open = spec.substringAfter("let activeLaunchRegions: Set<PassportRegionCode> = [").substringBefore("]")
        assertEquals(PassportRegionCode.activeLaunchRegions.map { ".${swiftName(it)}" }, open.split(", "))
    }

    /** What is between the parentheses of each `[type](` of the Swift table [name], as label to value. */
    private fun rows(name: String, type: String): List<List<Pair<String, String>>> =
        spec.substringAfter("static let $name: [$type] = [").substringBefore("\n    ]").split("$type(").drop(1).map { row ->
            Regex("""(\w+): (?:"([^"]*)"|\.?(\w+))""").findAll(row).map { it.groupValues[1] to it.groupValues[2] + it.groupValues[3] }.toList()
        }

    @Test
    fun everyFoodIsTheSwiftOneToTheLetter() {
        assertEquals(27, Spec.foods.size)
        assertEquals(
            Spec.foods.map {
                listOf(
                    "id" to it.id, "titleZH" to it.titleZH, "titleEN" to it.titleEN, "titleJA" to it.titleJA,
                    "textZH" to it.textZH, "textEN" to it.textEN, "textJA" to it.textJA,
                )
            },
            rows("foods", "PassportFoodItemSpec"),
        )
    }

    @Test
    fun everyStationIsTheSwiftOneToTheLetter() {
        assertEquals(28, Spec.stations.size)
        assertEquals(
            Spec.stations.map {
                listOf(
                    "id" to it.id, "stationKey" to it.stationKey, "region" to swiftName(it.region), "lineGroupID" to it.lineGroupID,
                    "hasIndoorWalk" to "${it.hasIndoorWalk}", "foodItemID" to it.foodItemID, "lifecycle" to swiftName(it.lifecycle),
                    "titleZH" to it.titleZH, "titleEN" to it.titleEN, "titleJA" to it.titleJA,
                    "hintZH" to it.hintZH, "hintEN" to it.hintEN, "hintJA" to it.hintJA,
                )
            },
            rows("stations", "PassportStationEntrySpec"),
        )
    }

    @Test
    fun everyWorkedCaseHasTheSwiftAnswerAndDigest() {
        val theirs = Regex("""expected: "([^"]+)", digest: 0x([0-9a-f]+)""").findAll(spec).map { it.groupValues[1] to it.groupValues[2] }.toList()
        assertEquals(Spec.cases.map { Engine.answer(it) to Spec.fnv1a64(Engine.answer(it)).toString(16) }, theirs)
    }

    @Test
    fun theSwiftTestHoldsTheSameRandomAnswers() {
        val theirs = swift("Tests/GamePresentationStandaloneTests/DistrictStationPassportJournalTests.swift")
            .substringAfter("static let answers = [").substringBefore("]")
        assertEquals(DistrictPassportQuestions.answers, Regex("\"([0-9a-f]+)\"").findAll(theirs).map { it.groupValues[1] }.toList())
    }

    /**
     * What no table shows: the rules and the questions of the cases. Without comments
     * and white space the two Swift files have these FNV-1a. When they do not, iOS has
     * changed: carry the change over, then write the new number here.
     */
    @Test
    fun theSwiftCodeIsTheOneThisMatches() {
        fun lock(code: String) = Spec.fnv1a64(code.replace(Regex("\\s+"), "")).toString(16)
        assertEquals("DistrictStationPassportJournalSpec.swift changed: carry it over, then update this lock", "de1f70de54e31471", lock(spec))
        // Decision 2176 added schemaVersion bounds validation in iOS Codable decoding;
        // Android does not yet have a JSON file decoder for PassportJournalSavePayload.
        assertEquals("DistrictStationPassportJournalEngine.swift changed: carry it over, then update this lock", "3d7f761028284556", lock(engine))
    }
}

/** The random questions, the same ones as in `DistrictStationPassportJournalTests.swift`. */
private object DistrictPassportQuestions {
    class Random(private var state: ULong) {
        /** SplitMix64, below [bound]. */
        fun next(bound: Int): Long {
            state += 0x9e3779b97f4a7c15uL
            var z = state
            z = (z xor (z shr 30)) * 0xbf58476d1ce4e5b9uL
            z = (z xor (z shr 27)) * 0x94d049bb133111ebuL
            return ((z xor (z shr 31)) % bound.toULong()).toLong()
        }
    }

    /** The five made-up stations, one no catalogue has, and two whose UTF-8 and UTF-16 orders differ. */
    private val ids = Spec.caseStations.map { it.id } + listOf("zz:station:unknown", "zz:\uFF5E", "zz:\uD83D\uDE00")

    private fun question(random: Random): PassportStandardCase {
        fun time(): Long? = if (random.next(3) == 0L) null else random.next(40) - 5
        fun id() = ids[random.next(ids.size).toInt()]
        val payloads = List(random.next(4).toInt()) {
            List(random.next(5).toInt()) { PassportJournalRecord(id(), time(), time(), time()) }
        }
        val events = List(random.next(7).toInt()) {
            val kind = random.next(4)
            val entry = id()
            val at = random.next(40) - 5
            when (kind) {
                0L -> PassportStandardCase.Event.Service(PassportRegionCode.entries[random.next(8).toInt()], entry, at)
                1L -> PassportStandardCase.Event.Walk(entry, at)
                else -> PassportStandardCase.Event.Ride(
                    entry,
                    RideLegQualification(
                        random.next(8) > 0, random.next(8) > 0, random.next(8) > 0, random.next(8) > 0, random.next(400), random.next(20),
                    ),
                    at,
                )
            }
        }
        val regions = PassportRegionCode.entries.filter { random.next(3) > 0 }.toSet()
        return PassportStandardCase("Q", payloads, events, regions, expected = "", digest = 0uL)
    }

    /** The FNV-1a of each 1,000 answers. */
    fun sums(): List<String> {
        val random = Random(2_087uL)
        return List(20) { Spec.fnv1a64(buildString { repeat(1_000) { append(Engine.answer(question(random))).append('\n') } }).toString(16) }
    }

    val answers = listOf(
        "b6bab6eef1d8bb6d", "dac7aca502b7076f", "8b402c67bc3d1c5", "8d188d5f33a54c1e", "46b766e3755a214c",
        "2ee5171459af22c0", "886551a380228c8e", "c3bbf10d70ce5583", "4901190e5da55c6", "c421f7a7b6ed097d",
        "93dbb5c1651c32df", "e919825a88fad605", "f0315541b0227c9e", "13d8f955cbc1df98", "2e9dde515662ef82",
        "e2c77f2136d35408", "f63cd85c0ab9f0bc", "3443e00d3eeb5485", "a6a22621631eac5c", "72b3a1bb07951327",
    )
}

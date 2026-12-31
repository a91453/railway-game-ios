package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.SouthLinkPassingValidator as Validator
import io.github.a91453.railwaygame.TaiwanSouthLinkSpec as Spec
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier

/**
 * Decision 2109: the Android copy of iOS's decision 1387 & 1402
 * (`Tests/GamePresentationStandaloneTests/TaiwanSouthLinkSpecTests.swift`),
 * plus boundary checks and cross-platform zero-drift checks against
 * `Sources/GamePresentation/TaiwanSouthLinkSpec.swift` and the decision 1402 JSON contracts.
 */
class TaiwanSouthLinkSpecTest {
    private val specPath = "Sources/GamePresentation/TaiwanSouthLinkSpec.swift"
    private val swiftTestsPath = "Tests/GamePresentationStandaloneTests/TaiwanSouthLinkSpecTests.swift"
    private val branchJsonPath = "tools/taiwan-map/taiwan_branch_through_spec.json"
    private val corridorJsonPath = "tools/taiwan-map/taiwan_east_south_corridor_spec.json"

    /** 411 calls at 金崙 with twelve cars: decision 1402's 240 m is 4 m short. */
    private val jinlun411 = SouthLinkIssue.PlatformTooShort(
        train = "411",
        station = "金崙",
        requiredMetres = 244,
        plannedMetres = 240,
    )

    private fun call(name: String, arrSec: Int, depSec: Int, stop: Boolean) =
        SouthLinkStopTime(name = name, arrSec = arrSec, depSec = depSec, stop = stop)

    /** 162 次, EMU3000, 臺東 05:52 → 枋寮. */
    private val train162: SouthLinkRun
        get() = SouthLinkRun(
            train = "162",
            stops = listOf(
                call("臺東", 21_120, 21_120, true), call("康樂", 21_329, 21_329, false),
                call("知本", 21_660, 21_720, true), call("太麻里", 22_260, 22_320, true),
                call("金崙", 22_742, 22_742, false), call("瀧溪", 23_067, 23_067, false),
                call("大武", 23_520, 23_580, true), call("枋野", 24_569, 24_569, false),
                call("枋山", 24_862, 24_862, false), call("內獅", 25_066, 25_066, false),
                call("加祿", 25_215, 25_215, false), call("枋寮", 25_440, 25_500, true),
            ),
            consist = SouthLinkConsist.EMU3000,
        )

    /** 411 次, EMU3000, 枋寮 → 臺東. */
    private val train411: SouthLinkRun
        get() = SouthLinkRun(
            train = "411",
            stops = listOf(
                call("枋寮", 22_980, 23_040, true), call("加祿", 23_251, 23_251, false),
                call("內獅", 23_390, 23_390, false), call("枋山", 23_580, 23_580, false),
                call("枋野", 23_854, 23_854, false), call("大武", 24_780, 24_840, true),
                call("瀧溪", 25_311, 25_311, false), call("金崙", 25_650, 25_710, true),
                call("太麻里", 26_220, 26_280, true), call("知本", 26_880, 26_940, true),
                call("康樂", 27_344, 27_344, false), call("臺東", 27_600, 27_780, true),
            ),
            consist = SouthLinkConsist.EMU3000,
        )

    /** 3303 次, 區間車, 枋寮 → 加祿 (a short turn). */
    private val train3303: SouthLinkRun
        get() = SouthLinkRun(
            train = "3303",
            stops = listOf(call("枋寮", 24_180, 24_330, true), call("加祿", 24_720, 24_720, true)),
        )

    /** 402 次, 普悠瑪, 臺東 → 知本 (a short turn). */
    private val train402: SouthLinkRun
        get() = SouthLinkRun(
            train = "402",
            stops = listOf(
                call("臺東", 36_600, 37_080, true), call("康樂", 37_380, 37_440, true), call("知本", 37_800, 37_800, true),
            ),
        )

    @Test
    fun fourteenPointsInOrderWithThreeSignalPoints() {
        assertEquals(
            listOf(
                "枋寮", "加祿", "內獅", "枋山", "枋野", "中央號誌", "古莊號誌",
                "大武", "瀧溪", "金崙", "太麻里", "知本", "康樂", "臺東",
            ),
            Spec.locations.map { it.name },
        )
        assertEquals(14, Spec.locations.map { it.name }.toSet().size)
        assertEquals(
            listOf("枋寮", "加祿", "內獅", "枋山", "枋野", "大武", "瀧溪", "金崙", "太麻里", "知本", "康樂", "臺東"),
            Spec.timetableStations,
        )
        assertEquals(11, Spec.passengerStations.size)
        assertFalse("枋野" in Spec.passengerStations)
        assertEquals(listOf("枋野", "中央號誌", "古莊號誌"), Spec.locations.filter { it.isSignalOnly }.map { it.name })
        assertEquals(false, Spec.location("枋野")?.allowsPassengerStop)
        assertEquals("5170", Spec.location("枋野")?.code)
        assertEquals("6000", Spec.location("臺東")?.code)

        val metres = Spec.locations.mapNotNull { it.metresFromFangliao }
        assertEquals(12, metres.size)
        assertEquals(0, metres.first())
        assertEquals(98_080, metres.last())
        assertEquals(metres.sorted(), metres)
        assertEquals(metres.size, metres.toSet().size)
    }

    @Test
    fun stretchesChainElectrifiedWithOneDoubleStretch() {
        val segments = Spec.segments
        assertEquals(13, segments.size)
        assertEquals("枋寮", segments.first().from)
        assertEquals("臺東", segments.last().to)
        for ((west, east) in segments.zipWithNext()) {
            assertEquals(west.to, east.from)
        }
        assertTrue(segments.all { it.electrified })
        assertTrue(segments.all { it.tracks == 1 || it.tracks == 2 })
        val double = segments.filter { it.isDoubleTrack }
        assertEquals(listOf("中央號誌"), double.map { it.from })
        assertEquals(listOf("古莊號誌"), double.map { it.to })
    }

    @Test
    fun loopsAndBlocks() {
        assertEquals(
            listOf("枋寮", "加祿", "枋山", "枋野", "大武", "瀧溪", "金崙", "太麻里", "知本", "康樂", "臺東"),
            Spec.passingLoopStations,
        )
        for (place in Spec.locations.filter { it.hasPassingLoop }) {
            assertTrue(place.name, (place.passingTracks ?: 2) >= 2)
        }
        assertEquals(1, Spec.location("內獅")?.passingTracks)
        assertEquals(false, Spec.location("內獅")?.hasPassingLoop)

        val blocks = Spec.blocks
        assertEquals(10, blocks.size)
        assertEquals(listOf("內獅"), blocks.first { it.from == "加祿" }.via)
        assertEquals("枋山", blocks.first { it.from == "加祿" }.to)
        val double = blocks.filter { it.containsDoubleTrack }
        assertEquals(
            listOf(SouthLinkBlock(from = "枋野", to = "大武", via = listOf("中央號誌", "古莊號誌"), containsDoubleTrack = true)),
            double,
        )
    }

    @Test
    fun fangyeRefusesPassengerStops() {
        assertEquals(emptyList<SouthLinkIssue>(), Validator.validate(train411))
        val stops = train411.stops.toMutableList()
        stops[4] = call("枋野", 23_854, 23_914, true)
        val calling = SouthLinkRun(train = "411", stops = stops)
        assertEquals(
            listOf(SouthLinkIssue.PassengerStopAtSignalStation(train = "411", station = "枋野")),
            Validator.validate(calling),
        )
        assertFalse(Validator.validate(listOf(calling)).isValid)
        assertEquals(
            SouthLinkPlatformVerdict.NoPassengerPlatform,
            Validator.platformVerdict(SouthLinkConsist.LOCAL_EXPRESS, at = "枋野"),
        )
    }

    @Test
    fun meetsOnlyAtLoopsOrTheDoubleStretch() {
        assertFalse(Spec.allowsMeet(at = "內獅"))
        for (name in listOf("枋寮", "加祿", "枋山", "枋野", "中央號誌", "古莊號誌", "大武", "康樂", "臺東")) {
            assertTrue(name, Spec.allowsMeet(at = name))
        }
        val meets = listOf(
            SouthLinkMeet(station = "內獅", eastbound = "1", westbound = "2"),
            SouthLinkMeet(station = "枋野", eastbound = "3", westbound = "4"),
            SouthLinkMeet(station = "潮州", eastbound = "5", westbound = "6"),
        )
        assertEquals(
            listOf(
                SouthLinkIssue.MeetWithoutPassingLoop(station = "內獅", eastbound = "1", westbound = "2"),
                SouthLinkIssue.UnknownMeetLocation(station = "潮州"),
            ),
            Validator.validate(meets),
        )
    }

    @Test
    fun timedMeetAtNeishiIsASingleTrackConflict() {
        val east = SouthLinkRun(
            train = "E",
            stops = listOf(
                call("加祿", 1_000, 1_000, true), call("內獅", 1_200, 1_260, true), call("枋山", 1_500, 1_500, true),
            ),
        )
        val west = SouthLinkRun(
            train = "W",
            stops = listOf(
                call("枋山", 1_000, 1_000, true), call("內獅", 1_180, 1_300, true), call("加祿", 1_500, 1_500, true),
            ),
        )
        val report = Validator.validate(
            runs = listOf(east, west),
            meets = listOf(SouthLinkMeet(station = "內獅", eastbound = "E", westbound = "W")),
        )
        assertEquals(
            listOf(
                SouthLinkIssue.SingleTrackConflict(from = "加祿", to = "枋山", eastbound = "E", westbound = "W", overlapSeconds = 500),
                SouthLinkIssue.MeetWithoutPassingLoop(station = "內獅", eastbound = "E", westbound = "W"),
            ),
            report.issues,
        )
        assertFalse(report.isValid)
    }

    @Test
    fun meetAtFangshanLoopIsClean() {
        val east = SouthLinkRun(
            train = "E",
            stops = listOf(
                call("加祿", 1_000, 1_000, true), call("內獅", 1_200, 1_200, false), call("枋山", 1_500, 1_620, true),
            ),
        )
        val west = SouthLinkRun(
            train = "W",
            stops = listOf(
                call("枋野", 1_200, 1_200, false), call("枋山", 1_480, 1_560, true),
                call("內獅", 1_700, 1_700, false), call("加祿", 1_900, 1_900, true),
            ),
        )
        val report = Validator.validate(
            runs = listOf(east, west),
            meets = listOf(SouthLinkMeet(station = "枋山", eastbound = "E", westbound = "W")),
        )
        assertEquals(SouthLinkReport(issues = emptyList(), advisories = emptyList()), report)
    }

    @Test
    fun realMorningPairMeetsOnTheDoubleStretch() {
        val report = Validator.validate(runs = listOf(train162, train411))
        // No block conflict; the one issue is 411's EMU3000 at 金崙's conservative platform (decision 1402).
        assertEquals(listOf(jinlun411), report.issues)
        assertEquals(
            listOf(SouthLinkAdvisory.MeetInsideDoubleSection(from = "枋野", to = "大武", eastbound = "411", westbound = "162")),
            report.advisories,
        )
        assertEquals(SouthLinkDirection.WESTBOUND, Validator.direction(train162))
        assertEquals(SouthLinkDirection.EASTBOUND, Validator.direction(train411))
    }

    @Test
    fun interpolatedOverlapIsOnlyAnAdvisory() {
        val east = SouthLinkRun(
            train = "E",
            stops = listOf(call("瀧溪", 1_000, 1_000, false), call("金崙", 1_300, 1_300, true)),
        )
        val west = SouthLinkRun(
            train = "W",
            stops = listOf(call("金崙", 1_290, 1_290, false), call("瀧溪", 1_600, 1_600, true)),
        )
        val report = Validator.validate(runs = listOf(east, west))
        assertTrue(report.isValid)
        assertEquals(
            listOf(SouthLinkAdvisory.InterpolatedOverlap(from = "瀧溪", to = "金崙", eastbound = "E", westbound = "W", overlapSeconds = 10)),
            report.advisories,
        )
    }

    @Test
    fun runShapeErrors() {
        assertEquals(
            listOf(SouthLinkIssue.TooFewStops(train = "A")),
            Validator.validate(SouthLinkRun(train = "A", stops = listOf(call("枋寮", 0, 0, true)))),
        )
        val skipsFangye = SouthLinkRun(train = "B", stops = listOf(call("枋山", 0, 0, true), call("大武", 900, 900, true)))
        assertEquals(
            listOf(SouthLinkIssue.NotConsecutive(train = "B", after = "枋山", station = "大武")),
            Validator.validate(skipsFangye),
        )
        val signalPost = SouthLinkRun(train = "C", stops = listOf(call("枋野", 0, 0, false), call("中央號誌", 300, 300, false)))
        assertEquals(
            listOf(SouthLinkIssue.UnknownStation(train = "C", station = "中央號誌")),
            Validator.validate(signalPost),
        )
        val backwards = SouthLinkRun(train = "D", stops = listOf(call("知本", 500, 500, true), call("康樂", 400, 450, true)))
        assertEquals(
            listOf(SouthLinkIssue.TimeRunsBackwards(train = "D", station = "康樂")),
            Validator.validate(backwards),
        )
    }

    @Test
    fun consistPlatformLengths() {
        assertEquals(244, SouthLinkConsist.EMU3000.requiredPlatformMetres)
        assertEquals(285, SouthLinkConsist.PUSH_PULL.requiredPlatformMetres)
        assertEquals(163, SouthLinkConsist.LOCAL_EXPRESS.requiredPlatformMetres)
        assertEquals(SouthLinkPlatformVerdict.Fits(spareMetres = 15), Validator.platformVerdict(SouthLinkConsist.PUSH_PULL, at = "大武"))
        assertEquals(SouthLinkPlatformVerdict.Fits(spareMetres = 56), Validator.platformVerdict(SouthLinkConsist.EMU3000, at = "臺東"))
        assertEquals(SouthLinkPlatformVerdict.Unmeasured, Validator.platformVerdict(SouthLinkConsist.LOCAL_EXPRESS, at = "加祿"))
        assertEquals(SouthLinkPlatformVerdict.UnknownStation, Validator.platformVerdict(SouthLinkConsist.LOCAL_EXPRESS, at = "潮州"))
        assertEquals(SouthLinkPlatformVerdict.TooShort(shortMetres = 1), Validator.compare(requiredMetres = 286, plannedMetres = 285))

        // Decision 1402: 300 m holds every consist; 康樂 and 瀧溪 (200 m) and 金崙 (240 m) hold the 8-car 區間快 only.
        for (name in listOf("枋寮", "大武", "太麻里", "知本", "臺東")) {
            for (consist in SouthLinkConsist.entries) {
                assertTrue("$consist at $name", Validator.platformVerdict(consist, at = name) is SouthLinkPlatformVerdict.Fits)
            }
        }
        val shortCases = listOf(
            Triple("瀧溪", 44, 85) to 37,
            Triple("金崙", 4, 45) to 77,
            Triple("康樂", 44, 85) to 37,
        )
        for ((triple, local) in shortCases) {
            val (name, emu, pushPull) = triple
            assertEquals(name, SouthLinkPlatformVerdict.TooShort(shortMetres = emu), Validator.platformVerdict(SouthLinkConsist.EMU3000, at = name))
            assertEquals(name, SouthLinkPlatformVerdict.TooShort(shortMetres = pushPull), Validator.platformVerdict(SouthLinkConsist.PUSH_PULL, at = name))
            assertEquals(name, SouthLinkPlatformVerdict.Fits(spareMetres = local), Validator.platformVerdict(SouthLinkConsist.LOCAL_EXPRESS, at = name))
        }

        val local = SouthLinkRun(
            train = "3001",
            stops = listOf(call("知本", 0, 60, true), call("康樂", 400, 430, true), call("臺東", 700, 700, true)),
            consist = SouthLinkConsist.LOCAL_EXPRESS,
        )
        assertEquals(SouthLinkReport(issues = emptyList(), advisories = emptyList()), Validator.validate(runs = listOf(local)))
        val shortTurn = SouthLinkRun(
            train = "3303",
            stops = listOf(call("枋寮", 0, 60, true), call("加祿", 400, 400, true)),
            consist = SouthLinkConsist.LOCAL_EXPRESS,
        )
        val report = Validator.validate(runs = listOf(shortTurn))
        assertTrue(report.isValid)
        assertEquals(listOf(SouthLinkAdvisory.PlatformUnmeasured(train = "3303", station = "加祿")), report.advisories)
    }

    @Test
    fun eMU3000ShortStationsMatchDecision1402() {
        val short = Spec.locations.filter { place ->
            Validator.platformVerdict(SouthLinkConsist.EMU3000, at = place.name) is SouthLinkPlatformVerdict.TooShort
        }.map { it.name }
        assertEquals(Spec.emu3000ShortStations, short)
        assertEquals(
            Spec.locations.filter { it.plannedPlatformMetres != null }.map { it.name }.toSet(),
            Spec.emu3000Calls.keys,
        )
        for (name in short) {
            assertTrue(name, (Spec.emu3000Calls[name] ?: 0) > 0)
        }
    }

    @Test
    fun platformsMatchDecision1402Contracts() {
        @Suppress("UNCHECKED_CAST")
        val branchRoot = StyleJson.parse(StringsAndWiringTestSources.repositoryFile(branchJsonPath).readText()) as Map<String, Any?>
        @Suppress("UNCHECKED_CAST")
        val branchPlatforms = branchRoot["platforms"] as Map<String, Any?>
        assertEquals(1402, (branchPlatforms["decision"] as StyleJsonNumber).text.toInt())
        @Suppress("UNCHECKED_CAST")
        val measured = (branchPlatforms["stations"] as List<Map<String, Any?>>).associate {
            (it["name"] as String) to (it["plannedMetres"] as StyleJsonNumber).text.toInt()
        }
        for (place in Spec.locations.filter { it.allowsPassengerStop }) {
            assertEquals(place.name, measured[place.name], place.plannedPlatformMetres)
        }

        @Suppress("UNCHECKED_CAST")
        val corridorRoot = StyleJson.parse(StringsAndWiringTestSources.repositoryFile(corridorJsonPath).readText()) as Map<String, Any?>
        @Suppress("UNCHECKED_CAST")
        val corridorPlatforms = corridorRoot["platforms"] as Map<String, Any?>
        @Suppress("UNCHECKED_CAST")
        val calls = (corridorPlatforms["south_emu3000_calls"] as Map<String, StyleJsonNumber>).mapValues { it.value.text.toInt() }
        @Suppress("UNCHECKED_CAST")
        val short = (corridorPlatforms["south_emu3000_short"] as List<String>).toSet()
        assertEquals(calls, Spec.emu3000Calls)
        assertEquals(short, Spec.emu3000ShortStations.toSet())
    }

    @Test
    fun junctionsAtFangliaoAndTaitung() {
        assertEquals(listOf("枋寮", "臺東"), Spec.junctions.map { it.station })
        val fangliao = Spec.junctions.first()
        val taitung = Spec.junctions.last()
        assertEquals("屏東線", fangliao.otherLine)
        assertEquals("臺東線", taitung.otherLine)

        val near = SouthLinkCoordinate(
            latitudeMicrodegrees = fangliao.coordinate.latitudeMicrodegrees + 200,
            longitudeMicrodegrees = fangliao.coordinate.longitudeMicrodegrees - 200,
        )
        assertEquals(
            emptyList<SouthLinkIssue>(),
            Validator.validate(fangliao, listOf("林邊", "佳冬", "東海", "枋寮"), near),
        )
        assertEquals(
            emptyList<SouthLinkIssue>(),
            Validator.validate(taitung, listOf("臺東", "山里", "鹿野"), taitung.coordinate),
        )

        assertEquals(
            listOf(SouthLinkIssue.JunctionNeighbourMismatch(station = "枋寮", line = "屏東線", expected = "東海", found = "佳冬")),
            Validator.validate(fangliao, listOf("佳冬", "枋寮"), near),
        )
        assertEquals(
            listOf(
                SouthLinkIssue.JunctionMissingOnOtherLine(station = "臺東", line = "臺東線"),
                SouthLinkIssue.JunctionOverlap(line = "臺東線", station = "康樂"),
            ),
            Validator.validate(taitung, listOf("山里", "臺東", "康樂"), taitung.coordinate),
        )
        val far = SouthLinkCoordinate(
            latitudeMicrodegrees = taitung.coordinate.latitudeMicrodegrees + 10_000,
            longitudeMicrodegrees = taitung.coordinate.longitudeMicrodegrees,
        )
        assertEquals(
            listOf(SouthLinkIssue.JunctionCoordinateMismatch(station = "臺東", line = "臺東線")),
            Validator.validate(taitung, listOf("臺東", "山里"), far),
        )
        val inland = SouthLinkJunction(
            station = "大武",
            otherLine = "X",
            otherNeighbour = "Y",
            southLinkNeighbour = "瀧溪",
            coordinate = taitung.coordinate,
        )
        assertEquals(
            listOf(SouthLinkIssue.JunctionNotTerminal(station = "大武")),
            Validator.validate(inland, listOf("Y", "大武"), taitung.coordinate),
        )
    }

    @Test
    fun timetableContract() {
        val contract = Spec.timetableContract
        assertEquals("20261019", Spec.TIMETABLE_DATE)
        assertEquals(44, contract.trains)
        assertEquals(contract.trains, contract.eastbound + contract.westbound)
        assertEquals(contract.trains, contract.throughFangye + Spec.shortTurnTrains.size)
        assertEquals(0, contract.fangyeStops)
        assertEquals(5 * 3_600 + 52 * 60, contract.firstDepartureSec)
        assertEquals(23 * 3_600 + 47 * 60, contract.lastArrivalSec)

        val sample = listOf(train162, train411, train3303, train402)
        assertEquals(
            SouthLinkTimetableSummary(
                trains = 4,
                eastbound = 2,
                westbound = 2,
                throughFangye = 2,
                fangyeStops = 0,
                firstDepartureSec = 21_120,
                lastArrivalSec = 37_800,
            ),
            Validator.summarize(sample),
        )
        assertEquals(listOf(jinlun411), Validator.validate(sample).issues)
    }

    /** Additional boundary assertions for validator edge cases. */
    @Test
    fun boundaryAndEdgeCases() {
        // Direction returns null for too few stops, unknown station, or identical first two stations.
        assertNull(Validator.direction(SouthLinkRun("X", listOf(call("枋寮", 0, 0, true)))))
        assertNull(Validator.direction(SouthLinkRun("X", listOf(call("枋寮", 0, 0, true), call("枋寮", 60, 60, true)))))
        assertNull(Validator.direction(SouthLinkRun("X", listOf(call("潮州", 0, 0, true), call("枋寮", 60, 60, true)))))

        // Duplicate consecutive stop triggers NotConsecutive; depSec < arrSec triggers TimeRunsBackwards.
        assertEquals(
            listOf(SouthLinkIssue.NotConsecutive("X", "枋寮", "枋寮")),
            Validator.validate(SouthLinkRun("X", listOf(call("枋寮", 0, 0, true), call("枋寮", 60, 60, true)))),
        )
        assertEquals(
            listOf(SouthLinkIssue.TimeRunsBackwards("X", "枋寮")),
            Validator.validate(SouthLinkRun("X", listOf(call("枋寮", 100, 50, true), call("加祿", 200, 200, true)))),
        )

        // Coordinate tolerance boundary (450 microdegrees inclusive, 451 rejected).
        val baseCoord = Spec.junctions.first().coordinate
        assertTrue(baseCoord.isNear(SouthLinkCoordinate(baseCoord.latitudeMicrodegrees + 450, baseCoord.longitudeMicrodegrees - 450), 450))
        assertFalse(baseCoord.isNear(SouthLinkCoordinate(baseCoord.latitudeMicrodegrees + 451, baseCoord.longitudeMicrodegrees), 450))
        assertFalse(Spec.allowsMeet("潮州"))

        // Single-station otherLineStations produces found = null; wrong southLinkNeighbour produces mismatch on 南迴線.
        val wrongOwn = Spec.junctions.first().copy(southLinkNeighbour = "內獅")
        assertEquals(
            listOf(
                SouthLinkIssue.JunctionNeighbourMismatch("枋寮", Spec.LINE_NAME, "內獅", "加祿"),
                SouthLinkIssue.JunctionNeighbourMismatch("枋寮", "屏東線", "東海", null),
            ),
            Validator.validate(wrongOwn, listOf("枋寮"), wrongOwn.coordinate),
        )

        // Empty timetable summary.
        assertEquals(
            SouthLinkTimetableSummary(0, 0, 0, 0, 0, null, null),
            Validator.summarize(emptyList()),
        )
    }

    // Cross-platform zero-drift checks against Swift sources

    private fun swift(path: String): String =
        StringsAndWiringTestSources.repositoryFile(path).readText().replace(Regex("//.*"), "")

    private fun body(source: String, kind: String, name: String): String {
        val regex = Regex("""^$kind $name\b[^{]*\{\n(.*?)^\}""", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.MULTILINE))
        return regex.findAll(source).single().groupValues[1]
    }

    private fun fnv1a64(text: String): String {
        var hash = 0xcbf29ce484222325uL
        for (byte in text.encodeToByteArray()) {
            hash = (hash xor byte.toUByte().toULong()) * 0x100000001b3uL
        }
        return hash.toString(16)
    }

    @Test
    fun everySwiftTestIsHere() {
        val swiftTests = Regex("""func test(\w+)\(\)""")
            .findAll(swift(swiftTestsPath))
            .map { it.groupValues[1].replaceFirstChar(Char::lowercase) }
            .toSet()
        assertEquals(15, swiftTests.size)
        val here = javaClass.declaredMethods
            .filter { it.isAnnotationPresent(Test::class.java) }
            .map { it.name }
            .toSet()
        assertEquals(emptySet<String>(), swiftTests - here)
    }

    @Test
    fun swiftEnumsAndStructsMatch() {
        val spec = swift(specPath)
        val dirCases = Regex("""(?m)^ {4}case (\w+)$""")
            .findAll(body(spec, "enum", "SouthLinkDirection"))
            .map { it.groupValues[1] }
            .toList()
        assertEquals(dirCases, SouthLinkDirection.entries.map { it.rawValue })

        val consistBody = body(spec, "enum", "SouthLinkConsist")
        val consistCases = Regex("""(?m)^ {4}case (\w+)$""").findAll(consistBody).map { it.groupValues[1] }.toList()
        assertEquals(consistCases, SouthLinkConsist.entries.map { it.rawValue })
        val swiftCars = Regex("""case \.(\w+): (\d+)""").findAll(consistBody)
            .associate { it.groupValues[1] to it.groupValues[2].toInt() }
        assertEquals(swiftCars, SouthLinkConsist.entries.associate { it.rawValue to it.cars })
        assertEquals(
            Regex("""static let carPitchUnits = (\d+)""").find(consistBody)!!.groupValues[1].toInt(),
            SouthLinkConsist.CAR_PITCH_UNITS,
        )
        assertEquals(
            Regex("""static let unitsPerMetre = (\d+)""").find(consistBody)!!.groupValues[1].toInt(),
            SouthLinkConsist.UNITS_PER_METRE,
        )

        fun sealedCases(swiftEnum: String, kotlinSealed: Class<*>) {
            val swiftCases = Regex("""(?m)^ {4}case (\w+)""").findAll(body(spec, "enum", swiftEnum)).map { it.groupValues[1] }.toSet()
            val kotlinCases = kotlinSealed.declaredClasses
                .filter { !it.isSynthetic && kotlinSealed.isAssignableFrom(it) }
                .map { it.simpleName.replaceFirstChar(Char::lowercase) }
                .toSet()
            assertEquals(swiftEnum, swiftCases, kotlinCases)
        }
        sealedCases("SouthLinkPlatformVerdict", SouthLinkPlatformVerdict::class.java)
        sealedCases("SouthLinkIssue", SouthLinkIssue::class.java)
        sealedCases("SouthLinkAdvisory", SouthLinkAdvisory::class.java)

        val structTypes = listOf(
            SouthLinkLocation::class.java,
            SouthLinkSegment::class.java,
            SouthLinkCoordinate::class.java,
            SouthLinkJunction::class.java,
            SouthLinkStopTime::class.java,
            SouthLinkRun::class.java,
            SouthLinkMeet::class.java,
            SouthLinkBlock::class.java,
            SouthLinkOccupancy::class.java,
            SouthLinkReport::class.java,
            SouthLinkTimetableSummary::class.java,
        )
        val swiftStructs = Regex("""(?m)^struct (\w+)""").findAll(spec).map { it.groupValues[1] }.toList()
        assertEquals(swiftStructs, structTypes.map { it.simpleName })
        for (type in structTypes) {
            val swiftFields = Regex("""(?m)^ {4}(?:let|var) (\w+): [^{\n]+$""")
                .findAll(body(spec, "struct", type.simpleName))
                .map { it.groupValues[1] }
                .toList()
            val kotlinFields = type.declaredFields
                .filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }
                .map { it.name }
            assertEquals(type.simpleName, swiftFields, kotlinFields)
        }
    }

    @Test
    fun swiftConstantsAndTablesMatchRowByRow() {
        val spec = swift(specPath)
        val specBody = body(spec, "enum", "TaiwanSouthLinkSpec")
        assertEquals(Regex("""static let lineName = "([^"]+)"""").find(specBody)!!.groupValues[1], Spec.LINE_NAME)
        assertEquals(Regex("""static let runsID = "([^"]+)"""").find(specBody)!!.groupValues[1], Spec.RUNS_ID)
        assertEquals(Regex("""static let fangye = "([^"]+)"""").find(specBody)!!.groupValues[1], Spec.FANGYE)
        assertEquals(
            Regex("""static let junctionToleranceMicrodegrees = ([\d_]+)""").find(specBody)!!.groupValues[1].replace("_", "").toInt(),
            Spec.JUNCTION_TOLERANCE_MICRODEGREES,
        )
        assertEquals(Regex("""static let timetableDate = "([^"]+)"""").find(specBody)!!.groupValues[1], Spec.TIMETABLE_DATE)

        val swiftShortTurns = Regex("""static let shortTurnTrains = \[([^\]]+)]""").find(specBody)!!.groupValues[1]
            .let { Regex(""""([^"]+)"""").findAll(it).map { m -> m.groupValues[1] }.toList() }
        assertEquals(swiftShortTurns, Spec.shortTurnTrains)

        val swiftEmuShort = Regex("""static let emu3000ShortStations = \[([^\]]+)]""").find(specBody)!!.groupValues[1]
            .let { Regex(""""([^"]+)"""").findAll(it).map { m -> m.groupValues[1] }.toList() }
        assertEquals(swiftEmuShort, Spec.emu3000ShortStations)

        val swiftCallsBlock = Regex("""static let emu3000Calls: \[String: Int] = \[(.*?)]""", RegexOption.DOT_MATCHES_ALL)
            .find(specBody)!!.groupValues[1]
        val swiftCalls = Regex(""""([^"]+)": (\d+)""").findAll(swiftCallsBlock)
            .associate { it.groupValues[1] to it.groupValues[2].toInt() }
        assertEquals(swiftCalls, Spec.emu3000Calls)

        // Timetable contract numbers.
        val tcMatch = Regex(
            """trains: (\d+), eastbound: (\d+), westbound: (\d+), throughFangye: (\d+), fangyeStops: (\d+),\s*firstDepartureSec: ([\d_]+), lastArrivalSec: ([\d_]+)""",
        ).find(specBody)!!
        assertEquals(
            SouthLinkTimetableSummary(
                trains = tcMatch.groupValues[1].toInt(),
                eastbound = tcMatch.groupValues[2].toInt(),
                westbound = tcMatch.groupValues[3].toInt(),
                throughFangye = tcMatch.groupValues[4].toInt(),
                fangyeStops = tcMatch.groupValues[5].toInt(),
                firstDepartureSec = tcMatch.groupValues[6].replace("_", "").toInt(),
                lastArrivalSec = tcMatch.groupValues[7].replace("_", "").toInt(),
            ),
            Spec.timetableContract,
        )

        // All 14 locations parsed from Swift.
        val locationsBlock = Regex("""static let locations: \[SouthLinkLocation] = \[\n(.*?)\n {4}]""", RegexOption.DOT_MATCHES_ALL)
            .find(specBody)!!.groupValues[1]
        val entryRegex = Regex(
            """station\("([^"]+)", "([^"]+)", ([\d_]+), loop: (true|false), tracks: (nil|\d+)(?:, platform: (\d+))?\)|""" +
                """signalPost\("([^"]+)"\)|""" +
                """SouthLinkLocation\(\s*name: "([^"]+)", code: "([^"]+)", metresFromFangliao: ([\d_]+), isSignalOnly: (true|false),\s*hasPassingLoop: (true|false), passingTracks: (\d+), inTimetable: (true|false), plannedPlatformMetres: (nil|\d+)\)""",
        )
        val swiftLocations = entryRegex.findAll(locationsBlock).map { m ->
            when {
                m.groupValues[1].isNotEmpty() -> SouthLinkLocation(
                    name = m.groupValues[1],
                    code = m.groupValues[2],
                    metresFromFangliao = m.groupValues[3].replace("_", "").toInt(),
                    isSignalOnly = false,
                    hasPassingLoop = m.groupValues[4] == "true",
                    passingTracks = m.groupValues[5].takeIf { it != "nil" }?.toInt(),
                    inTimetable = true,
                    plannedPlatformMetres = m.groupValues[6].ifEmpty { null }?.toInt(),
                )
                m.groupValues[7].isNotEmpty() -> SouthLinkLocation(
                    name = m.groupValues[7],
                    code = null,
                    metresFromFangliao = null,
                    isSignalOnly = true,
                    hasPassingLoop = false,
                    passingTracks = null,
                    inTimetable = false,
                    plannedPlatformMetres = null,
                )
                else -> SouthLinkLocation(
                    name = m.groupValues[8],
                    code = m.groupValues[9],
                    metresFromFangliao = m.groupValues[10].replace("_", "").toInt(),
                    isSignalOnly = m.groupValues[11] == "true",
                    hasPassingLoop = m.groupValues[12] == "true",
                    passingTracks = m.groupValues[13].toInt(),
                    inTimetable = m.groupValues[14] == "true",
                    plannedPlatformMetres = m.groupValues[15].takeIf { it != "nil" }?.toInt(),
                )
            }
        }.toList()
        assertEquals(swiftLocations, Spec.locations)

        // Both junctions parsed from Swift.
        val swiftJunctions = Regex(
            """SouthLinkJunction\(\s*station: "([^"]+)", otherLine: "([^"]+)", otherNeighbour: "([^"]+)", southLinkNeighbour: "([^"]+)",\s*coordinate: SouthLinkCoordinate\(latitudeMicrodegrees: ([\d_]+), longitudeMicrodegrees: ([\d_]+)\)\)""",
        ).findAll(specBody).map { m ->
            SouthLinkJunction(
                station = m.groupValues[1],
                otherLine = m.groupValues[2],
                otherNeighbour = m.groupValues[3],
                southLinkNeighbour = m.groupValues[4],
                coordinate = SouthLinkCoordinate(
                    latitudeMicrodegrees = m.groupValues[5].replace("_", "").toInt(),
                    longitudeMicrodegrees = m.groupValues[6].replace("_", "").toInt(),
                ),
            )
        }.toList()
        assertEquals(swiftJunctions, Spec.junctions)
    }

    @Test
    fun swiftSourceHashLockMatches() {
        val compact = swift(specPath).replace(Regex("\\s+"), "")
        assertEquals(
            "TaiwanSouthLinkSpec.swift changed: port changes to Kotlin, then update this lock",
            "bd92f5c8a2869b3f",
            fnv1a64(compact),
        )
    }
}

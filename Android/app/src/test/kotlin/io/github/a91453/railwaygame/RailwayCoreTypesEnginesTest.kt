package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

/**
 * Decision 2185: 1:1 Android ports of 11 Railway core data and pure rule
 * modules from `Sources/GameCore/Railway/`:
 *
 * 1. `Station.swift` -> [StationID], [StationOperationMode], [StationExpansionTier], [Station], [StationEngine]
 * 2. `StationDwell.swift` -> [StationDwellDoorPhase], [StationDwellEngine]
 * 3. `Terminus.swift` -> [TerminusEngine]
 * 4. `Timetable.swift` -> [ScheduledStop], [TimetableEngine]
 * 5. `TrackClosure.swift` -> [TrackClosureState], [TrackClosureEngine]
 * 6. `TrackGauge.swift` -> [RailGauge], [LoadingGauge], [TrackGauge], [TrainGauge], [TrackGaugeEngine]
 * 7. `TrackResources.swift` -> [TrackSpan], [TrackResource], [TrackConflict], [NetworkSection], [TrackResourcesEngine]
 * 8. `TrackSections.swift` -> [TrackSectionKind], [TrackEdgeSection], [TrackSectionSpan], [TrackSectionRules], [TrackSectionsEngine]
 * 9. `Train.swift` -> [TrainID], [TrainCorePosition], [TrainCoreMovement], [Train], [TrainEngine]
 * 10. `TrainType.swift` -> [TrainType], [TrainTraction], [TrainTypeEngine]
 * 11. `TrainTypeCatalog.swift` -> [TrainFamily], [TrainTypeOffer], [RollingStockPricing], [TrainTypeSpec], [TrainTypeCatalog]
 *
 * Includes Swift source SHA-256 locks for all 11 files, constant & catalog
 * parity checks, zero-float / JDK-17 API guard, real `SaveFixtures/` JSON
 * round-trips, interop checks, targeted quirk / edge tests, and 6 Swift 6.4.4
 * golden SHA-256 sweeps covering all 11 modules.
 */
class RailwayCoreTypesEnginesTest {
    private fun swift(path: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText()

    private fun fixture(name: String): JsonValue =
        MultiRegionJson.parse(StringsAndWiringTestSources.repositoryFile("SaveFixtures/$name").readText())

    private fun sha256(text: String): String {
        val hex = "0123456789abcdef"
        val digest = MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray())
        val out = StringBuilder(digest.size * 2)
        for (b in digest) {
            val v = b.toInt() and 0xFF
            out.append(hex[v ushr 4])
            out.append(hex[v and 0x0F])
        }
        return out.toString()
    }

    private fun <T> decodeOrNull(block: () -> T): T? = try {
        block()
    } catch (_: MultiRegionDecodingException) {
        null
    }

    private fun optStr(value: Any?): String = value?.toString() ?: "nil"

    /** Deterministic 64-bit LCG (Knuth MMIX constants), identical to the Swift 6.4.4 sweep. */
    private class SweepRng(private var state: ULong) {
        fun nextU64(): ULong {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return state
        }

        fun nextInt(bound: Int): Int = (nextU64() % bound.toULong()).toInt()

        fun nextLong(bound: Long): Long = (nextU64() % bound.toULong()).toLong()

        fun nextBool(): Boolean = (nextU64() shr 63) == 1uL
    }

    // region 1. Source locks, constants, catalogs, zero-float and JDK 17 guard

    @Test
    fun swiftSourcesAreTheOnesPorted() {
        val locks = mapOf(
            "Station.swift" to "fcf4c451c6620ae6b1c9380bdd5f27b8ccd53d9bb02452ae77edf7876cab4f11",
            "StationDwell.swift" to "53b33752ae8873ba6b2ee0b07c79c0167caa045c72f3b52df6ede92a83e3ca30",
            "Terminus.swift" to "362d0a2182689971f01e51bb11298662c36c272e0a24b646bbc555f5f4b11ad2",
            "Timetable.swift" to "b80bd74fee918bc235fb53237f64757830fe2b54e254cc23fb69fb2da00a7dc8",
            "TrackClosure.swift" to "5f5a21276c7f0172b524ad0acf23aa9cfaea5775385c8afef7d61e638ac6f5ba",
            "TrackGauge.swift" to "3a1ee827d9257d154072c6694c77f7c5f6d4074419f5f9abd21478d1f55fdce0",
            "TrackResources.swift" to "abd4d2b0055b7b838afe128f9e2290d2c855037c4b1f5f78cdee77cb527998a1",
            "TrackSections.swift" to "78709efad828f3374f55e53281a3a581ff4367b0c535aa20a36bf1510e0abe2d",
            "Train.swift" to "08f7aa92552f1592c50803c29bbe8889674469420a4bfffd983ec895675b5260",
            "TrainType.swift" to "e715c59e0bdd031a0a8d6140b18469206fb636588880ec1a556f766c407a8e1f",
            "TrainTypeCatalog.swift" to "9bc14065e7a0477b2be992a4f083e69df096f8d9255894fa7e85dcbb9f2e4229",
        )
        assertEquals(11, locks.size)
        for ((file, expected) in locks) {
            val bare = swift("Railway/$file").replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
            assertEquals(
                "$file changed: carry the change over to Kotlin, then update this lock",
                expected,
                sha256(bare),
            )
        }
    }

    @Test
    fun constantsEnumsAndCatalogsMatchSwiftSources() {
        fun intConst(file: String, name: String): Long {
            val match = checkNotNull(
                Regex("""static let $name(?:: Int64)? = ([\d_]+)\s""").find(swift(file)),
            ) { "$name in $file" }
            return match.groupValues[1].replace("_", "").toLong()
        }

        // StationDwell constants
        assertEquals(intConst("Railway/StationDwell.swift", "tenthsPerSecond"), StationDwellEngine.TENTHS_PER_SECOND)
        assertEquals(intConst("Railway/StationDwell.swift", "metroDwell"), StationDwellEngine.METRO_DWELL)
        assertEquals(intConst("Railway/StationDwell.swift", "metroTerminalDwell"), StationDwellEngine.METRO_TERMINAL_DWELL)
        assertEquals(intConst("Railway/StationDwell.swift", "metroDoorOpening"), StationDwellEngine.METRO_DOOR_OPENING)
        assertEquals(intConst("Railway/StationDwell.swift", "metroDoorClosing"), StationDwellEngine.METRO_DOOR_CLOSING)
        assertEquals(intConst("Railway/StationDwell.swift", "highSpeedDoorOpening"), StationDwellEngine.HIGH_SPEED_DOOR_OPENING)
        assertEquals(intConst("Railway/StationDwell.swift", "highSpeedDoorClosing"), StationDwellEngine.HIGH_SPEED_DOOR_CLOSING)
        assertEquals(intConst("Railway/StationDwell.swift", "referenceBoardingRate"), StationDwellEngine.REFERENCE_BOARDING_RATE)
        assertEquals(intConst("Railway/StationDwell.swift", "referenceTrainDwellTime"), StationDwellEngine.REFERENCE_TRAIN_DWELL_TIME)
        assertEquals(intConst("Railway/StationDwell.swift", "insertedStopMinutes"), StationDwellEngine.INSERTED_STOP_MINUTES)
        assertEquals(intConst("Railway/StationDwell.swift", "defaultDwell"), StationDwellEngine.DEFAULT_DWELL)
        assertEquals(intConst("Railway/StationDwell.swift", "minimumCoastDwell"), StationDwellEngine.MINIMUM_COAST_DWELL)
        assertEquals(intConst("Railway/StationDwell.swift", "observedDwellFallback"), StationDwellEngine.OBSERVED_DWELL_FALLBACK)
        assertEquals(intConst("Railway/StationDwell.swift", "loopDeparture"), StationDwellEngine.LOOP_DEPARTURE)
        assertEquals(intConst("Railway/StationDwell.swift", "loopDuration"), StationDwellEngine.LOOP_DURATION)
        assertEquals(intConst("Railway/StationDwell.swift", "loopDwell"), StationDwellEngine.LOOP_DWELL)
        assertEquals(intConst("Railway/StationDwell.swift", "highSpeedDepartureOffset"), StationDwellEngine.HIGH_SPEED_DEPARTURE_OFFSET)

        // TrackSectionRules constants
        assertEquals(intConst("Railway/TrackSections.swift", "highestFill"), TrackSectionRules.HIGHEST_FILL)
        assertEquals(intConst("Railway/TrackSections.swift", "deepestCutting"), TrackSectionRules.DEEPEST_CUTTING)
        assertEquals(intConst("Railway/TrackSections.swift", "joinedFill"), TrackSectionRules.JOINED_FILL)
        assertEquals(intConst("Railway/TrackSections.swift", "joinedCutting"), TrackSectionRules.JOINED_CUTTING)
        assertEquals(intConst("Railway/TrackSections.swift", "highestDeck"), TrackSectionRules.HIGHEST_DECK)
        assertEquals(intConst("Railway/TrackSections.swift", "waterClearance"), TrackSectionRules.WATER_CLEARANCE)
        assertEquals(intConst("Railway/TrackSections.swift", "underWater"), TrackSectionRules.UNDER_WATER)
        assertEquals(intConst("Railway/TrackSections.swift", "tallPier"), TrackSectionRules.TALL_PIER)
        assertEquals(intConst("Railway/TrackSections.swift", "pierStep"), TrackSectionRules.PIER_STEP)
        assertEquals(intConst("Railway/TrackSections.swift", "shortestRun").toInt(), TrackSectionRules.SHORTEST_RUN)
        assertEquals(intConst("Railway/TrackSections.swift", "earthworkDivisor"), TrackSectionRules.EARTHWORK_DIVISOR)

        // TrainType & Tourism & Boarding constants
        assertEquals(intConst("Passenger/Boarding.swift", "ratedCapacityPerCar"), TrainTypeEngine.STANDARD_RATED_CAPACITY_PER_CAR)
        assertEquals(intConst("Railway/TrainType.swift", "standardFareClass"), TrainTypeEngine.STANDARD_FARE_CLASS)
        assertEquals(intConst("Passenger/Tourism.swift", "starsPerSightseeingTrain").toInt(), TrainTypeCatalog.STARS_PER_SIGHTSEEING_TRAIN)
        assertEquals(intConst("Passenger/Tourism.swift", "starsPerLuxuryTrain").toInt(), TrainTypeCatalog.STARS_PER_LUXURY_TRAIN)
        assertEquals(intConst("Passenger/Tourism.swift", "starsPerRoundIslandTrain").toInt(), TrainTypeCatalog.STARS_PER_ROUND_ISLAND_TRAIN)
        assertEquals(intConst("Passenger/Tourism.swift", "starsPerSteamTrain").toInt(), TrainTypeCatalog.STARS_PER_STEAM_TRAIN)

        // Built-in 33 train types in exact catalog order
        val catalogCodes = Regex("""\.init\(code: "([^"]+)"""")
            .findAll(swift("Railway/TrainTypeCatalog.swift"))
            .map { it.groupValues[1] }
            .toList()
        assertEquals(33, catalogCodes.size)
        assertEquals(catalogCodes, TrainTypeCatalog.builtIn.map { it.code })
        assertEquals(catalogCodes, TrainType.allCases.map { it.rawValue })

        // RailGauge values from TrackGauge.swift
        val railBlock = swift("Railway/TrackGauge.swift").substringAfter("public enum RailGauge").substringBefore("public var millimetres")
        val railValues = Regex("""case \w+ = ([\d_]+)""").findAll(railBlock).map { it.groupValues[1].replace("_", "").toInt() }.toList()
        assertEquals(railValues, RailGauge.entries.map { it.rawValue })

        // TrackSectionKind cases from TrackSections.swift
        val kindBlock = swift("Railway/TrackSections.swift").substringAfter("public enum TrackSectionKind").substringBefore("public var structure")
        val kindCases = Regex("""case (\w+)""").findAll(kindBlock).map { it.groupValues[1] }.toList()
        assertEquals(kindCases, TrackSectionKind.entries.map { it.rawValue })

        // StationOperationMode cases from Station.swift
        val modeBlock = swift("Railway/Station.swift").substringAfter("public enum StationOperationMode").substringBefore("public var allowsEntry")
        val modeCases = Regex("""case (\w+)""").findAll(modeBlock).map { it.groupValues[1] }.toList()
        assertEquals(modeCases, StationOperationMode.entries.map { it.rawValue })
    }

    @Test
    fun noFloatingPointOrLocaleDriftingApisInNewEngines() {
        val engineFiles = listOf(
            "StationEngine.kt",
            "StationDwellEngine.kt",
            "TerminusEngine.kt",
            "TimetableEngine.kt",
            "TrackClosureEngine.kt",
            "TrackGaugeEngine.kt",
            "TrackResourcesEngine.kt",
            "TrackSectionsEngine.kt",
            "TrainEngine.kt",
            "TrainTypeEngine.kt",
            "TrainTypeCatalogEngine.kt",
        )
        val forbidden = Regex("""\b(Double|Float|BreakIterator)\b|java\.time""")
        for (file in engineFiles) {
            val src = StringsAndWiringTestSources
                .repositoryFile("Android/app/src/main/kotlin/io/github/a91453/railwaygame/$file")
                .readText()
                .replace(Regex("/\\*[\\s\\S]*?\\*/"), "")
                .replace(Regex("//.*"), "")
            val hit = forbidden.find(src)
            assertNull("$file must not use floating point, BreakIterator or java.time (found ${hit?.value})", hit)
        }
    }

    @Test
    fun rollingStockAndApproachLockingInteropMatchesOneToOne() {
        assertEquals(RollingStockType.entries.size, TrainType.allCases.size)
        for (type in TrainType.allCases) {
            val rs = type.toRollingStockType()
            assertEquals(type, TrainType.fromRollingStockType(rs))
            assertEquals(type.rawValue, rs.code)
            assertEquals(type.family.toRollingStock(), rs.family)
            assertEquals(type.family, TrainFamily.fromRollingStock(rs.family))
            assertEquals(type.spec.offer.toRollingStock(), rs.offer)
            assertEquals(type.spec.offer, TrainTypeOffer.fromRollingStock(rs.offer))
            assertEquals(type.ratedCapacityPerCar, rs.capacityPerCar)
            assertEquals(type.doorsPerCar, rs.doorsPerCar)
            assertEquals(type.carLength, TrainLengthEngine.carLength(rs))
            assertEquals(type.performance?.toRollingStockPerformance(), rs.performance)
            assertEquals(type.trackSystem, rs.trackSystem)
            assertEquals(type.gauge?.toRollingStock(), rs.gauge)
            assertEquals(type.climbsMountains, rs.climbsMountains)
            assertEquals(type.fareClass, rs.fareClass)
            assertEquals(type.loadLimit, rs.loadLimit)
            assertEquals(type.sightseeingStars, rs.sightseeingStars)
        }
        for (rail in RailGauge.entries) {
            assertEquals(rail, RailGauge.fromRollingStock(rail.toRollingStock()))
        }
        for (loading in LoadingGauge.entries) {
            assertEquals(loading, LoadingGauge.fromRollingStock(loading.toRollingStock()))
        }
        for (gauge in TrackGauge.OFFERED) {
            assertEquals(gauge, TrackGauge.fromRollingStock(gauge.toRollingStock()))
        }
        val resNode = TrackResource.Node(TrackNodeID.node(7))
        assertEquals(resNode, TrackResource.fromApproachLocking(resNode.toApproachLocking()))
        val resSpan = TrackResource.Span(TrackSpan(TrackEdgeID.edge(3), 100L, 500L))
        assertEquals(resSpan, TrackResource.fromApproachLocking(resSpan.toApproachLocking()))
        for (kind in TrackSectionKind.entries) {
            assertEquals(kind, TrackSectionKind.fromProfileSectionKind(kind.toProfileSectionKind()))
            assertEquals(kind.name, kind.toClearanceSectionKind().name)
        }
    }

    @Test
    fun realSaveFixturesRoundTripStationsTrainsGaugesAndSections() {
        val fixtures = listOf(
            "v109-station-sounds.json",
            "v110-more-melodies.json",
            "v111-player-melody.json",
            "v114-track-gauge.json",
            "v119-fare-class.json",
            "v122-signal-station.json",
            "v56-block-sections.json",
        )
        var totalStations = 0
        var totalTrains = 0
        var totalGauges = 0
        var totalSections = 0
        for (name in fixtures) {
            val root = MultiRegionJsonObject(fixture(name))
            val world = MultiRegionJsonObject(root.value("world"))
            if ("stations" in world.keys) {
                for (stJson in MultiRegionJson.list(world.value("stations")) { it }) {
                    val station = Station.fromJson(stJson)
                    val reEncoded = Station.fromJson(MultiRegionJson.encode(station))
                    assertEquals("$name station ${station.id}", station, reEncoded)
                    totalStations += 1
                }
            }
            if ("trains" in world.keys) {
                for (trJson in MultiRegionJson.list(world.value("trains")) { it }) {
                    val train = Train.fromJson(trJson)
                    val reEncoded = Train.fromJson(MultiRegionJson.encode(train))
                    assertEquals("$name train ${train.id}", train, reEncoded)
                    totalTrains += 1
                }
            }
            if ("network" in world.keys) {
                val net = MultiRegionJsonObject(world.value("network"))
                if ("edges" in net.keys) {
                    for (edgeVal in MultiRegionJson.list(net.value("edges")) { it }) {
                        val edgeObj = MultiRegionJsonObject(edgeVal)
                        if ("gauge" in edgeObj.keys) {
                            val g = TrackGauge.fromJson(edgeObj.value("gauge"))
                            assertEquals(g, TrackGauge.fromJson(MultiRegionJson.encode(g)))
                            totalGauges += 1
                        }
                        if ("sections" in edgeObj.keys) {
                            for (secVal in MultiRegionJson.list(edgeObj.value("sections")) { it }) {
                                val sec = TrackEdgeSection.fromJson(secVal)
                                assertEquals(sec, TrackEdgeSection.fromJson(MultiRegionJson.encode(sec)))
                                totalSections += 1
                            }
                        }
                    }
                }
            }
        }
        assertTrue("Expected real stations decoded", totalStations >= 10)
        assertTrue("Expected real trains decoded", totalTrains >= 5)
        assertTrue("Expected real gauges decoded", totalGauges >= 1)
    }

    // endregion

    // region 2. Six Swift 6.4.4 golden SHA-256 sweep locks (4,960 lines total)

    @Test
    fun goldenSweepGroup1StationAndTimetable() {
        val out = mutableListOf<String>()
        val rng = SweepRng(0x2185_0001_0000_0001uL)

        for (mode in StationOperationMode.entries) {
            out.add("mode|${mode.rawValue}|${mode.allowsEntry}|${mode.allowsService}|${MultiRegionJson.encode(mode)}")
        }
        repeat(50) {
            val a = StationID(rng.nextLong(200L) - 50L)
            val b = StationID(rng.nextLong(200L) - 50L)
            out.add("sid|${a.rawValue}|${b.rawValue}|${a < b}|${a == b}|${MultiRegionJson.encode(a)}")
        }

        val modes = listOf(StationOperationMode.NORMAL_FLOW, StationOperationMode.FLOW_CONTROL, StationOperationMode.CLOSED)
        val commerces = listOf(null, StationCommerceLevel.CONVENIENCE_STORE, StationCommerceLevel.ARCADE, StationCommerceLevel.MALL)
        val expansions = listOf(null, StationExpansionTier.CONCOURSE, StationExpansionTier.HALL)
        val chimes = listOf(null, StationChime.LOCAL, StationChime.METRO, StationChime.TOURIST)
        val melodies = listOf(null, DepartureMelody.A, DepartureMelody.B, DepartureMelody.C, DepartureMelody.D, DepartureMelody.E, DepartureMelody.F)
        for (i in 0 until 400) {
            val id = StationID((i + 1).toLong())
            val x = rng.nextLong(100_000L)
            val y = rng.nextLong(100_000L)
            var isDepot = false
            var isSignal = false
            var opMode = StationOperationMode.NORMAL_FLOW
            var commerce: StationCommerceLevel? = null
            var transferPoints = 0L
            var expansion: StationExpansionTier? = null
            val kind = rng.nextInt(10)
            if (kind == 0) {
                isDepot = true
                opMode = modes[rng.nextInt(modes.size)]
            } else if (kind == 1) {
                isSignal = true
                opMode = StationOperationMode.CLOSED
            } else {
                opMode = modes[rng.nextInt(modes.size)]
                commerce = commerces[rng.nextInt(commerces.size)]
                transferPoints = if (rng.nextBool()) rng.nextLong(101L) else 0L
                expansion = expansions[rng.nextInt(expansions.size)]
            }
            val chime = chimes[rng.nextInt(chimes.size)]
            var depMel: DepartureMelody? = null
            var playerMel: Long? = null
            if (rng.nextBool()) {
                depMel = melodies[rng.nextInt(melodies.size)]
            } else if (rng.nextBool()) {
                playerMel = (rng.nextInt(16) + 1).toLong()
            }
            val s = Station(
                id = id,
                name = "St$i",
                point = CatalogPlanPoint(x, y),
                operationMode = opMode,
                isDepot = isDepot,
                isSignal = isSignal,
                commerce = commerce,
                transferPoints = transferPoints,
                expansion = expansion,
                chime = chime,
                departureMelody = depMel,
                playerMelody = playerMel,
            )
            val encoded = StationEngine.encode(s)
            val decoded = decodeOrNull { StationEngine.decode(encoded) }
            out.add("st|$i|${s.location.x},${s.location.y}|${decoded == s}|$encoded")
        }

        val badStations = listOf(
            """{"id":1,"name":"A","point":{"x":0,"y":0}}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"position":{"x":0,"y":0}}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"position":null}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"annexes":[]}""",
            """{"id":1,"name":"A","point":{"x":-1,"y":0}}""",
            """{"id":1,"name":"A","point":{"x":0,"y":-1}}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"operationMode":"normalFlow"}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"operationMode":null}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"operationMode":"flowControl"}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"operationMode":"closed"}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"operationMode":"bogus"}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"depot":false}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"depot":null}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"depot":true}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"commerce":null}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"depot":true,"commerce":1}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"transferPoints":0}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"transferPoints":1}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"transferPoints":100}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"transferPoints":101}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"transferPoints":null}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"depot":true,"transferPoints":5}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"expansion":null}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"expansion":1}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"expansion":3}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"depot":true,"expansion":1}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"chime":null,"departureMelody":null,"playerMelody":null}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"departureMelody":"a","playerMelody":2}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"signal":false}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"signal":null}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"signal":true}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"signal":true,"operationMode":"flowControl"}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"signal":true,"operationMode":"closed"}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"signal":true,"operationMode":"closed","depot":true}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"signal":true,"operationMode":"closed","commerce":1}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"signal":true,"operationMode":"closed","expansion":1}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"signal":true,"operationMode":"closed","transferPoints":1}""",
            """{"id":1,"name":"A","point":{"x":0,"y":0},"signal":true,"operationMode":"closed","chime":"local","departureMelody":"b"}""",
        )
        for ((idx, raw) in badStations.withIndex()) {
            val dec = decodeOrNull { Station.fromJson(raw) }
            out.add("st_json|$idx|${dec?.let(MultiRegionJson::encode) ?: "ERR"}")
        }

        for (i in 0 until 300) {
            val arr = rng.nextLong(100_000L)
            val dep = arr + rng.nextLong(500L)
            val stop = ScheduledStop(StationID((rng.nextInt(50) + 1).toLong()), GameTime(arr), GameTime(dep), rng.nextBool())
            val enc = MultiRegionJson.encode(stop)
            val dec = decodeOrNull { ScheduledStop.fromJson(enc) }
            out.add("stop|$i|${dec == stop}|$enc")
        }
        val edgeStops = listOf(
            """{"station":1,"arrival":0,"departure":0}""",
            """{"station":1,"arrival":0,"departure":0,"reverse":false}""",
            """{"station":1,"arrival":0,"departure":0,"reverse":true}""",
            """{"station":1,"arrival":0,"departure":0,"reverse":null}""",
            """{"station":1,"arrival":-1,"departure":0}""",
            """{"station":1,"arrival":10,"departure":9}""",
            """{"station":1,"arrival":9223372036854775807,"departure":9223372036854775807}""",
            """{"station":1,"arrival":10,"departure":20,"extra":99}""",
            """{"station":1,"arrival":10}""",
            """{"station":1,"arrival":10,"departure":20,"reverse":1}""",
        )
        for ((idx, raw) in edgeStops.withIndex()) {
            val dec = decodeOrNull { ScheduledStop.fromJson(raw) }
            out.add("stop_json|$idx|${dec?.let(MultiRegionJson::encode) ?: "ERR"}")
        }

        for (i in 0 until 500) {
            val n = rng.nextInt(6)
            val stops = mutableListOf<ScheduledStop>()
            var cur = if (rng.nextInt(6) == 0) -5L else rng.nextLong(1_000L)
            repeat(n) {
                val arr = cur + rng.nextLong(200L) - if (rng.nextInt(8) == 0) 100L else 0L
                val dep = arr + rng.nextLong(100L) - if (rng.nextInt(8) == 0) 50L else 0L
                stops.add(ScheduledStop(StationID((rng.nextInt(10) + 1).toLong()), GameTime(arr), GameTime(dep), rng.nextBool()))
                cur = maxOf(0L, dep)
            }
            val validSeq = TimetableEngine.isTimetable(stops)
            val periodChoice = rng.nextInt(6)
            val period: Long? = when (periodChoice) {
                0 -> null
                1 -> 0L
                2 -> -10L
                3 -> 1L
                4 -> if (stops.isEmpty()) {
                    60L
                } else {
                    maxOf(1L, (stops.last().departure.seconds - stops.first().arrival.seconds) + (rng.nextInt(3) - 1).toLong())
                }
                else -> rng.nextLong(5_000L) + 1L
            }
            val validPer = TimetableEngine.isTimetable(stops, period)
            val lastCyc = if (validPer && period != null) "${TimetableEngine.lastCycle(stops, period)}" else "nil"
            out.add("tt|$i|$validSeq|${optStr(period)}|$validPer|$lastCyc")
        }
        val maxStop = listOf(ScheduledStop(StationID(1L), GameTime(Long.MAX_VALUE - 10L), GameTime(Long.MAX_VALUE)))
        out.add("tt_max|${ScheduledStop.isTimetable(maxStop, 10L)}|${ScheduledStop.lastCycle(maxStop, 10L)}")
        val maxStop2 = listOf(ScheduledStop(StationID(1L), GameTime(0L), GameTime(0L)))
        out.add("tt_zero|${ScheduledStop.isTimetable(maxStop2, 1L)}|${ScheduledStop.lastCycle(maxStop2, 1L)}")

        assertEquals(1_303, out.size)
        assertEquals(
            "33e3abe5c8456268e076416baf775c8d7740769eb8734b35855cd5b205fdbca0",
            sha256(out.joinToString("\n")),
        )
    }

    @Test
    fun goldenSweepGroup2StationDwell() {
        val out = mutableListOf<String>()
        val rng = SweepRng(0x2185_0002_0000_0002uL)

        out.add(
            "consts|${StationDwellEngine.TENTHS_PER_SECOND}|${StationDwellEngine.METRO_DWELL}|" +
                "${StationDwellEngine.METRO_TERMINAL_DWELL}|${StationDwellEngine.METRO_DOOR_OPENING}|" +
                "${StationDwellEngine.METRO_DOOR_CLOSING}|${StationDwellEngine.HIGH_SPEED_DOOR_OPENING}|" +
                "${StationDwellEngine.HIGH_SPEED_DOOR_CLOSING}|${StationDwellEngine.REFERENCE_BOARDING_RATE}|" +
                "${StationDwellEngine.REFERENCE_TRAIN_DWELL_TIME}|${StationDwellEngine.INSERTED_STOP_MINUTES}|" +
                "${StationDwellEngine.DEFAULT_DWELL}|${StationDwellEngine.MINIMUM_COAST_DWELL}|" +
                "${StationDwellEngine.OBSERVED_DWELL_FALLBACK}|${StationDwellEngine.LOOP_DEPARTURE}|" +
                "${StationDwellEngine.LOOP_DURATION}|${StationDwellEngine.LOOP_DWELL}|" +
                "${StationDwellEngine.HIGH_SPEED_DEPARTURE_OFFSET}",
        )

        for (served in listOf(false, true)) {
            for (ring in listOf(false, true)) {
                for (term in listOf(false, true)) {
                    out.add("md|$served|$ring|$term|${StationDwellEngine.metroDwell(served, ring, term)}")
                }
            }
        }

        for (i in 0 until 300) {
            val rem = rng.nextLong(2_000L) - 500L
            val step = rng.nextLong(2_000L) - 500L
            val travel = rng.nextLong(50_000L) - 1_000L
            val stops = rng.nextInt(15) - 2
            val isRing = rng.nextBool()
            val total = rng.nextLong(1_000L) - 100L
            val dRem = rng.nextLong(1_200L) - 200L
            val opening = rng.nextLong(200L)
            val closing = rng.nextLong(200L)
            val spd = rng.nextLong(20L) - 5L
            out.add(
                "m|$i|${StationDwellEngine.remainingDwell(rem, step)}|" +
                    "${optStr(StationDwellEngine.metroRoundTrip(travel, stops, isRing))}|" +
                    "${StationDwellEngine.doorPhase(total, dRem, opening, closing).rawValue}|" +
                    "${StationDwellEngine.metroDoorCloseWarning(spd)}",
            )
        }

        for (i in 0 until 400) {
            val a = rng.nextLong(4_000L) - 1_000L
            val d = rng.nextLong(4_000L) - 1_000L
            val ep = rng.nextBool()
            val listed = rng.nextLong(2_000L) - 50L
            val nextA = rng.nextLong(4_000L) - 1_000L
            out.add(
                "hsr|$i|${StationDwellEngine.stopMinutes(a, d)}|" +
                    "${StationDwellEngine.importedStopMinutes(a, d, ep)}|" +
                    "${optStr(StationDwellEngine.estimatedStopMinutes(listed, d, nextA))}",
            )
        }

        for (i in 0 until 400) {
            val own = if (rng.nextInt(4) == 0) null else rng.nextLong(600L) - 100L
            val line = if (rng.nextInt(4) == 0) null else rng.nextLong(600L) - 100L
            val given = if (rng.nextInt(3) == 0) null else rng.nextLong(2_000L) - 200L
            val gap = if (rng.nextInt(3) == 0) null else rng.nextLong(2_000L) - 200L
            val run = rng.nextLong(1_500L) - 200L
            val cc = StationDwellEngine.coastCycle(given, gap, run)
            out.add("cc|$i|${StationDwellEngine.stationDwell(own, line)}|${cc.cycle},${cc.dwell},${cc.travel}")
        }

        for (i in 0 until 150) {
            val count = rng.nextInt(7) + 2
            val isLoop = rng.nextBool()
            val dwells = List(count) { if (rng.nextInt(4) == 0) null else rng.nextLong(500L) - 50L }
            val runCount = if (isLoop) count else count - 1
            val runs = List(runCount) { rng.nextLong(1_000L) + 10L }
            val res = StationDwellEngine.periodicTimetable(dwells, runs, isLoop)
            val callStr = res.calls.joinToString(",") { "${it.station}:${it.arrival}-${it.departure}" }
            out.add("pt|$i|${res.period}|$callStr")
        }

        for (i in 0 until 300) {
            val n = rng.nextInt(16)
            val samples = List(n) { rng.nextLong(2_500L) - 200L }
            val hasRT = rng.nextBool()
            val firstRun = rng.nextLong(1_000L) - 100L
            out.add("obs|$i|${optStr(StationDwellEngine.observedLineDwell(samples, hasRT, firstRun))}")
        }
        for (v in listOf(-1L, 0L, 1L, 1_799L, 1_800L, 1_801L)) {
            out.add("obs_rt|$v|${optStr(StationDwellEngine.observedLineDwell(List(8) { v }, true, 0L))}")
        }
        for (v in listOf(299L, 300L, 2_300L, 2_301L)) {
            out.add("obs_nort|$v|${optStr(StationDwellEngine.observedLineDwell(List(8) { v }, false, 100L))}")
        }

        for (i in 0 until 150) {
            val legs = rng.nextInt(12) + 1
            val lengths = List(legs) { rng.nextLong(50_000L) + 1L }
            val stops = List(legs + 1) { rng.nextBool() }
            val res = StationDwellEngine.loopTimetable(lengths, stops)
            out.add("loop|$i|${res.joinToString(",") { "${it.arrival}-${it.departure}" }}")
        }
        val manyRes = StationDwellEngine.loopTimetable(List(364) { 100L }, List(365) { true })
        out.add(
            "loop_many|${manyRes.first().arrival}-${manyRes.first().departure}|" +
                "${manyRes[1].arrival}-${manyRes[1].departure}|" +
                "${manyRes.last().arrival}-${manyRes.last().departure}",
        )

        assertEquals(1_720, out.size)
        assertEquals(
            "bcb047dd9d2388acf8f52f4a45b797e333d9bfe879a0e439c6b2328a51fbbd98",
            sha256(out.joinToString("\n")),
        )
    }

    @Test
    fun goldenSweepGroup3TrainTypesAndCatalog() {
        val out = mutableListOf<String>()
        val rng = SweepRng(0x2185_0003_0000_0003uL)

        fun familySwiftName(f: TrainFamily): String = when (f) {
            TrainFamily.METRO -> "metro"
            TrainFamily.RAILWAY -> "railway"
            TrainFamily.HIGH_SPEED -> "highSpeed"
            TrainFamily.SPECIAL -> "special"
        }

        fun offerSwiftName(o: TrainTypeOffer): String = when (o) {
            TrainTypeOffer.REFERENCE_MAIN -> "referenceMain"
            TrainTypeOffer.REFERENCE_EXTRA -> "referenceExtra"
            TrainTypeOffer.ADDED -> "added"
            TrainTypeOffer.ERA_ONLY -> "eraOnly"
        }

        fun systemSwiftName(s: RollingStockTrackSystem): String = when (s) {
            RollingStockTrackSystem.CONVENTIONAL -> "conventional"
            RollingStockTrackSystem.STRADDLE -> "straddle"
            RollingStockTrackSystem.MAGLEV -> "maglev"
            RollingStockTrackSystem.SUSPENDED -> "suspended"
        }

        out.add(
            "lists|all=${TrainType.allCases.joinToString(",") { it.rawValue }}|" +
                "main=${TrainType.main.joinToString(",") { it.rawValue }}|" +
                "ref=${TrainType.reference.joinToString(",") { it.rawValue }}|" +
                "off=${TrainType.offered.joinToString(",") { it.rawValue }}|" +
                "def=${TrainType.REFERENCE_DEFAULT.rawValue}",
        )

        for ((idx, t) in TrainType.allCases.withIndex()) {
            val s = t.spec
            val perf = s.performance?.let {
                "${it.acceleration},${it.braking},${it.topSpeed},${optStr(it.alternativeAcceleration)}," +
                    "${optStr(it.alternativeBraking)},${optStr(it.coast?.deceleration)},${optStr(it.coast?.speedRatio)}"
            } ?: "nil"
            val g = s.gauge?.let { "${it.rail.rawValue}:${it.loading.rawValue}" } ?: "nil"
            out.add(
                "row|$idx|${t.rawValue}|${familySwiftName(s.family)}|${offerSwiftName(s.offer)}|" +
                    "${t.ratedCapacityPerCar}|${t.doorsPerCar}|${t.overloads}|${t.fareClass}|${t.loadLimit}|" +
                    "${s.pricing.firstCar.amount},${s.pricing.eachCar.amount},${s.pricing.operatingPermille}|" +
                    "${t.carLength}|${t.sightseeingStars}|${t.isSightseeing}|${t.isHighSpeed}|${t.climbsMountains}|" +
                    "${systemSwiftName(t.trackSystem)}|$g|${t.traction.rawValue}:${t.traction.isDieselOrSteam}|$perf|" +
                    "${MultiRegionJson.encode(t)}",
            )
        }
        for (code in listOf("", "a", "Z", "HSR2", "EMU300", "JREAST", "A ", " B")) {
            val fromRaw = TrainType.fromRawValue(code)?.rawValue
            val fromJson = decodeOrNull { TrainType.fromJson("\"$code\"") }?.rawValue
            out.add("bad_code|$code|${optStr(fromRaw)}|${optStr(fromJson)}")
        }
        for (i in 0 until 200) {
            val m = rng.nextLong(50L)
            val tenths = rng.nextLong(10L)
            out.add("wu|$i|$m.$tenths|${TrainTypeSpec.worldUnits(m, tenths)}")
        }
        val allOptTypes: List<TrainType?> = listOf(null) + TrainType.allCases
        for (i in 0 until 400) {
            val t1 = allOptTypes[rng.nextInt(allOptTypes.size)]
            val t2 = allOptTypes[rng.nextInt(allOptTypes.size)]
            val cars = rng.nextInt(16) + 1
            var train = Train(id = TrainID((i + 1).toLong()), name = "T$i", cars = cars).withType(t1)
            if (rng.nextBool()) {
                val customPerf = TrainPerformanceCatalog.builtIn[rng.nextInt(TrainPerformanceCatalog.builtIn.size)].performance
                train = train.copy(performance = customPerf)
            }
            val crowd = rng.nextLong(1_500L) - 100L
            val count = rng.nextLong(2_000L)
            val before = "${train.fareClass},${train.loadLimit},${train.ratedCapacity},${train.capacity}," +
                "${train.passengersPerSecond},${train.exchangeSeconds(count, crowd)}," +
                "${train.traction.rawValue},${train.climbsMountains},${train.hasCustomPerformance}"
            train = train.copy(fareClass = 1_000L, loadLimit = 1_100L).withType(t2)
            val after = "${train.fareClass},${train.loadLimit},${train.capacity}"
            out.add("ttx|$i|$before|$after")
        }

        assertEquals(642, out.size)
        assertEquals(
            "b1cc1158ffaf340d3b27a8ad1a6b9430cde7cc109436a319bf589a41c3436a1f",
            sha256(out.joinToString("\n")),
        )
    }

    @Test
    fun goldenSweepGroup4TrainSchedulingAndJson() {
        val out = mutableListOf<String>()
        val rng = SweepRng(0x2185_0004_0000_0004uL)

        for (i in 0 until 300) {
            val stopCount = rng.nextInt(5) + 1
            val stops = mutableListOf<ScheduledStop>()
            var cur = rng.nextLong(500L)
            for (s in 0 until stopCount) {
                val arr = cur + rng.nextLong(200L)
                val dep = arr + rng.nextLong(100L)
                stops.add(ScheduledStop(StationID((s + 1).toLong()), GameTime(arr), GameTime(dep), rng.nextBool()))
                cur = dep
            }
            val span = stops.last().departure.seconds - stops.first().arrival.seconds
            val period: Long? = if (rng.nextBool()) maxOf(1L, span + rng.nextLong(500L)) else null
            val train = Train(id = TrainID((i + 1).toLong()), name = "S$i", timetable = stops, timetablePeriod = period)
            val stopIdx = rng.nextInt(stopCount)
            val cycle = if (period != null) minOf(rng.nextLong(20L), ScheduledStop.lastCycle(stops, period)) else 0L
            val now = when (rng.nextInt(5)) {
                0 -> GameTime(0L)
                1 -> stops[0].departure
                2 -> GameTime(stops[0].departure.seconds + (period ?: 60L) * 3L)
                3 -> GameTime(Long.MAX_VALUE - rng.nextLong(100L))
                else -> GameTime(rng.nextLong(10_000L))
            }
            val cb = train.callBefore(stopIdx, cycle)?.let { "${it.stop}:${it.cycle}" } ?: "nil"
            val ca = train.callAfter(stopIdx, cycle)?.let { "${it.stop}:${it.cycle}" } ?: "nil"
            out.add(
                "sched|$i|${train.scheduledArrival(stopIdx, cycle).seconds}|" +
                    "${train.scheduledDeparture(stopIdx, cycle).seconds}|$cb|$ca|${train.startingCycle(now)}",
            )
        }

        val allOptTypes: List<TrainType?> = listOf(null) + TrainType.allCases
        val validPitches = (listOf(TrainLengthEngine.CAR_LENGTH, TrainLengthEngine.REAL_STANDARD_CAR_LENGTH) +
            TrainType.allCases.map { it.carLength }).toSet().sorted()
        for (i in 0 until 300) {
            val cars = rng.nextInt(16) + 1
            val type = allOptTypes[rng.nextInt(allOptTypes.size)]
            var train = Train(id = TrainID((i + 1).toLong()), name = "Tr$i", cars = cars).withType(type)
            train = train.copy(carPitch = validPitches[rng.nextInt(validPitches.size)])
            if (rng.nextBool()) train = train.copy(fareClass = rng.nextLong(9_901L) + 100L)
            if (rng.nextBool()) train = train.copy(loadLimit = rng.nextLong(1_001L) + 1_000L)
            train = train.copy(performance = TrainPerformanceCatalog.builtIn[rng.nextInt(TrainPerformanceCatalog.builtIn.size)].performance)

            if (rng.nextBool()) {
                val headEdge = TrackEdgeID.edge(rng.nextInt(10) + 1)
                val dir = if (rng.nextBool()) TrackEdgeDirection.FORWARD else TrackEdgeDirection.BACKWARD
                val offset = if (train.length > 0L) rng.nextLong(4_000L) + 1L else rng.nextLong(4_000L)
                train = train.copy(position = TrainCorePosition(TrackTraversal(headEdge, dir), offset))
                if (rng.nextBool()) {
                    train = train.copy(trailEdges = listOf(TrackEdgeID.edge(rng.nextInt(10) + 11)))
                }
                if (rng.nextBool()) {
                    val r1 = TrackResource.Node(TrackNodeID.node(rng.nextInt(5) + 1))
                    val r2 = TrackResource.Span(TrackSpan(headEdge, 0L, 512L))
                    train = train.copy(reservation = listOf(r1, r2).sorted())
                }
                if (rng.nextBool()) {
                    val s0 = ScheduledStop(StationID(1L), GameTime(60L), GameTime(120L), false)
                    val s1 = ScheduledStop(StationID(2L), GameTime(300L), GameTime(360L), true)
                    val period = if (rng.nextBool()) 600L else null
                    val waiting = rng.nextBool()
                    val movement: TrainCoreMovement
                    val execution: ServiceDwellExecution
                    val times: ServiceDwellTimes
                    if (waiting) {
                        movement = TrainCoreMovement(rate = 1_024L, cursor = 0, edges = emptyList(), end = offset)
                        execution = ServiceDwellExecution.WaitingAtStop(
                            stop = rng.nextInt(2),
                            cycle = if (period != null) rng.nextLong(3L) else 0L,
                        )
                        times = ServiceDwellTimes(
                            arrival = GameTime(100L),
                            exchangeEnd = GameTime(110L),
                            closing = GameTime(115L),
                        )
                    } else {
                        val nextEdge = TrackEdgeID.edge((headEdge.number % 10L) + 1L)
                        movement = TrainCoreMovement(rate = 1_024L, cursor = 0, edges = listOf(nextEdge), end = 1_024L)
                        execution = ServiceDwellExecution.TravellingToStop(
                            stop = 1,
                            cycle = if (period != null) rng.nextLong(3L) else 0L,
                        )
                        times = ServiceDwellTimes(arrival = GameTime(60L), departure = GameTime(120L))
                    }
                    train = train.copy(
                        timetable = listOf(s0, s1),
                        timetablePeriod = period,
                        movement = movement,
                        execution = execution,
                        times = times,
                    )
                    if (rng.nextBool()) train = train.copy(isDeadheading = true)
                    if (rng.nextBool()) {
                        train = train.copy(
                            trafficVisits = listOf(
                                HeadwayOvTrafficVisit(
                                    station = 1L,
                                    stop = 0,
                                    cycle = 0L,
                                    arrival = GameTime(60L),
                                    departure = GameTime(120L),
                                ),
                            ),
                        )
                    }
                } else {
                    if (rng.nextBool()) train = train.copy(isStandingAside = true)
                    if (rng.nextBool()) {
                        val nextEdge = TrackEdgeID.edge((headEdge.number % 10L) + 1L)
                        train = train.copy(
                            movement = TrainCoreMovement(
                                rate = rng.nextLong(2_048L),
                                cursor = 0,
                                edges = listOf(nextEdge),
                                end = if (rng.nextBool()) 512L else null,
                            ),
                        )
                    }
                }
            }
            val enc = TrainEngine.encode(train)
            val dec = decodeOrNull { TrainEngine.decode(enc) }
            out.add("tr|$i|${dec == train}|$enc")
        }

        val edgeTrains = listOf(
            """{"id":1,"name":"T"}""",
            """{"id":1,"name":"T","carPitch":null,"fareClass":null,"loadLimit":null}""",
            """{"id":1,"name":"T","position":null}""",
            """{"id":1,"name":"T","movement":null}""",
            """{"id":1,"name":"T","timetable":null}""",
            """{"id":1,"name":"T","period":null}""",
            """{"id":1,"name":"T","execution":null}""",
            """{"id":1,"name":"T","times":null}""",
            """{"id":1,"name":"T","cars":null}""",
            """{"id":1,"name":"T","type":null}""",
            """{"id":1,"name":"T","deadhead":false}""",
            """{"id":1,"name":"T","deadhead":null}""",
            """{"id":1,"name":"T","deadhead":true}""",
            """{"id":1,"name":"T","standingAside":false}""",
            """{"id":1,"name":"T","standingAside":null}""",
            """{"id":1,"name":"T","standingAside":true}""",
            """{"id":1,"name":"T","trail":[]}""",
            """{"id":1,"name":"T","trail":[{"x":1,"y":2}]}""",
            """{"id":1,"name":"T","carPitch":999}""",
            """{"id":1,"name":"T","fareClass":99}""",
            """{"id":1,"name":"T","fareClass":10001}""",
            """{"id":1,"name":"T","loadLimit":999}""",
            """{"id":1,"name":"T","loadLimit":2001}""",
            """{"id":1,"name":"T","cars":0}""",
            """{"id":1,"name":"T","cars":17}""",
            """{"id":1,"name":"T","trailEdges":[1]}""",
            """{"id":1,"name":"T","reservation":[{"node":1}]}""",
            """{"id":1,"name":"T","position":{"onEdge":{"edge":1,"direction":"forward","offset":0}},"cars":2}""",
            """{"id":1,"name":"T","position":{"onEdge":{"edge":1,"direction":"forward","offset":100}},"trailEdges":[0]}""",
            """{"id":1,"name":"T","position":{"onEdge":{"edge":1,"direction":"forward","offset":100}},"reservation":[{"node":2},{"node":1}]}""",
            """{"id":1,"name":"T","position":{"onEdge":{"edge":1,"direction":"forward","offset":100}},"reservation":[{"node":1},{"node":1}]}""",
            """{"id":1,"name":"T","movement":{"rate":100,"cursor":0}}""",
            """{"id":1,"name":"T","timetable":[{"station":1,"arrival":100,"departure":200},{"station":2,"arrival":150,"departure":300}]}""",
            """{"id":1,"name":"T","timetable":[{"station":1,"arrival":100,"departure":200}],"period":50}""",
            """{"id":1,"name":"T","position":{"onEdge":{"edge":1,"direction":"forward","offset":100}},"timetable":[{"station":1,"arrival":10,"departure":20}],"execution":{"phase":"waiting","stop":0}}""",
            """{"id":1,"name":"T","position":{"onEdge":{"edge":1,"direction":"forward","offset":100}},"timetable":[{"station":1,"arrival":10,"departure":20}],"execution":{"phase":"waiting","stop":0},"times":{"arrival":10}}""",
            """{"id":1,"name":"T","position":{"onEdge":{"edge":1,"direction":"forward","offset":100}},"timetable":[{"station":1,"arrival":10,"departure":20}],"execution":{"phase":"waiting","stop":0},"times":{"arrival":10},"standingAside":true}""",
            """{"id":1,"name":"T","position":{"onEdge":{"edge":1,"direction":"forward","offset":100}},"timetable":[{"station":1,"arrival":10,"departure":20}],"execution":{"phase":"waiting","stop":0},"times":{"arrival":10},"deadhead":true}""",
            """{"id":1,"name":"T","position":{"onEdge":{"edge":1,"direction":"forward","offset":100}},"timetable":[{"station":1,"arrival":10,"departure":20},{"station":2,"arrival":30,"departure":40}],"execution":{"phase":"waiting","stop":0},"times":{"arrival":10},"deadhead":true}""",
            """{"id":1,"name":"T","timetable":[{"station":1,"arrival":10,"departure":20}],"trafficVisits":[{"station":1,"stop":0,"cycle":0,"arrival":10,"departure":20},{"station":1,"stop":0,"cycle":0,"arrival":10,"departure":20}]}""",
            """{"id":1,"name":"T","timetable":[{"station":1,"arrival":10,"departure":20}],"trafficVisits":[{"station":1,"stop":0,"cycle":0,"arrival":20,"departure":10}]}""",
            """{"id":1,"name":"T","timetable":[{"station":1,"arrival":10,"departure":20}],"trafficVisits":[{"station":1,"stop":0,"cycle":1,"arrival":10}]}""",
            """{"id":1,"name":"T","timetable":[{"station":1,"arrival":10,"departure":20}],"period":100,"trafficVisits":[{"station":1,"stop":0,"cycle":1,"arrival":10}]}""",
            """{"id":1,"name":"T","position":{"onEdge":{"edge":1,"direction":"forward","offset":100}},"times":{"arrival":10}}""",
            """{"id":1,"name":"T","position":{"onEdge":{"edge":1,"direction":"forward","offset":100}},"timetable":[{"station":1,"arrival":10,"departure":20}],"execution":{"phase":"waiting","stop":0},"times":{"arrival":10,"departure":20}}""",
        )
        for ((idx, raw) in edgeTrains.withIndex()) {
            val dec = decodeOrNull { Train.fromJson(raw) }
            out.add("tr_json|$idx|${dec?.let(MultiRegionJson::encode) ?: "ERR"}")
        }

        assertEquals(645, out.size)
        assertEquals(
            "9b877268466d37f452649ee4dbcc7f90669052901c807e6b805f58f129eb3be3",
            sha256(out.joinToString("\n")),
        )
    }

    @Test
    fun goldenSweepGroup5TrackGauge() {
        val out = mutableListOf<String>()
        val rng = SweepRng(0x2185_0005_0000_0005uL)

        val allRails = RailGauge.entries
        val allTrackGauges = mutableListOf<TrackGauge>()
        for (mask in 1 until 16) {
            val set = buildSet {
                for (bit in 0 until 4) {
                    if ((mask and (1 shl bit)) != 0) add(allRails[bit])
                }
            }
            for (loading in LoadingGauge.entries) {
                val tg = TrackGauge(rails = set, loading = loading)
                allTrackGauges.add(tg)
                val code = tg.code
                val parsed = TrackGauge.fromCode(code)
                val enc = MultiRegionJson.encode(tg)
                val dec = decodeOrNull { TrackGauge.fromJson(enc) }
                out.add("tg|$code|w=${tg.widest.rawValue}|p=${parsed == tg}|j=${dec == tg}|$enc")
            }
        }
        out.add("tg_off|${TrackGauge.OFFERED.joinToString(",") { it.code }}|def=${TrackGauge.DEFAULT.code}")

        for (bad in listOf("", "s", "1000", "+1067", "1067+", "1067++1435", "1435+1067", "1067+1067", "1435ss", "762+1524+1067", "1067S", " 1067")) {
            out.add("tg_badcode|$bad|${optStr(TrackGauge.fromCode(bad)?.code)}")
        }
        for ((idx, raw) in listOf(
            """{"rails":[]}""",
            """{"rails":[1067,1067]}""",
            """{"rails":[1435,1067]}""",
            """{"rails":[1067],"loading":"conventional"}""",
            """{"rails":[1067],"loading":null}""",
            """{"rails":[1067],"loading":"shinkansen"}""",
            """{"rails":[1000]}""",
            """{"rails":[762,1067,1435,1524],"loading":"shinkansen"}""",
        ).withIndex()) {
            val dec = decodeOrNull { TrackGauge.fromJson(raw) }
            out.add("tg_json|$idx|${dec?.let(MultiRegionJson::encode) ?: "ERR"}")
        }

        val realLines = listOf(
            "tra:PINGXI", "tra_sched:WEST", "jrkyushu:MAIN", "thsr:MAIN", "thsr_sched:MAIN",
            "kyushushinkansen:K", "sanyoshinkansen:S", "tokaidoshinkansen:T", "hokurikushinkansen:H",
            "jrwest:KYOTO", "nankai:MAIN", "jreast:YAMANOTE", "afr:MAIN", "afr_sched:MAIN",
            "trtc:BL", "mrt:G", "tmrt:G", "krtc:R", "tymc:A", "ntdlrt:V", "ntalrt:K", "sanying:LB",
            "hkmtr:TCL", "kumamotocity:A", "nagasakitram:1", "kagoshimatram:1",
            "osakametro:M", "hankyu:HK", "hanshin:HS", "keihan:KH", "kyotosubway:K",
            "kintetsu:F", "kintetsu:N", "kintetsu:O", "kintetsu:P", "kintetsu:A", "kintetsu:D", "kintetsu",
            "kintetsu:", "kintetsu::F", "kintetsu:F:extra",
            "vr:MAIN", "fksubway:N", "fksubway:K", "fksubway:H", "fksubway", "fksubway:", "fksubway::N",
            "", ":", "::", ":tra", "::thsr", "unknown:X",
        )
        for (name in realLines) {
            out.add("rl|$name|${optStr(TrackGauge.ofRealLine(name)?.code)}")
        }

        val optTypes: List<TrainType?> = listOf(null) + TrainType.allCases
        for (t in optTypes) {
            val bits = allTrackGauges.joinToString("") { if (TrackGaugeEngine.runs(t, it)) "1" else "0" }
            out.add("compat|${t?.rawValue ?: "nil"}|$bits")
        }

        for (i in 0 until 100) {
            val a = allTrackGauges[rng.nextInt(allTrackGauges.size)]
            val b = allTrackGauges[rng.nextInt(allTrackGauges.size)]
            out.add("merge|$i|${a.merged(b).code}")
        }

        val sampleGauges = listOf(
            TrackGauge.CAPE,
            TrackGauge.STANDARD,
            TrackGauge.SHINKANSEN,
            TrackGauge.FOREST,
            TrackGauge.BROAD,
            TrackGauge(setOf(RailGauge.CAPE, RailGauge.STANDARD), LoadingGauge.SHINKANSEN),
        )
        val sampleTypes: List<TrainType?> = listOf(
            null,
            TrainType.B,
            TrainType.EMU3000,
            TrainType.HIGH_SPEED,
            TrainType.ALISHAN,
            TrainType.C381,
            TrainType.KEIKYU_NEW1000,
            TrainType.MONORAIL,
        )
        for (i in 0 until 60) {
            val g0 = sampleGauges[rng.nextInt(sampleGauges.size)]
            val g1 = sampleGauges[rng.nextInt(sampleGauges.size)]
            val gE3 = if (rng.nextBool()) g0 else g1
            val n1 = TrackNodeID.node(1)
            val n2 = TrackNodeID.node(2)
            val n3 = TrackNodeID.node(3)
            val n4 = TrackNodeID.node(4)
            val n5 = TrackNodeID.node(5)
            val n6 = TrackNodeID.node(6)
            val n7 = TrackNodeID.node(7)
            val isolated = TrackNodeID.node(8)
            val e1 = TrackEdgeID.edge(1)
            val e2 = TrackEdgeID.edge(2)
            val e3 = TrackEdgeID.edge(3)
            val e4 = TrackEdgeID.edge(4)
            val e5 = TrackEdgeID.edge(5)

            val nodes = listOf(
                TrackGaugeNode(n1, listOf(TrackGaugeNodeEnd(e1))),
                TrackGaugeNode(n2, listOf(TrackGaugeNodeEnd(e1), TrackGaugeNodeEnd(e2))),
                TrackGaugeNode(n3, listOf(TrackGaugeNodeEnd(e2), TrackGaugeNodeEnd(e3))),
                TrackGaugeNode(n4, listOf(TrackGaugeNodeEnd(e3))),
                TrackGaugeNode(n5, listOf(TrackGaugeNodeEnd(e4))),
                TrackGaugeNode(n6, listOf(TrackGaugeNodeEnd(e4), TrackGaugeNodeEnd(e5))),
                TrackGaugeNode(n7, listOf(TrackGaugeNodeEnd(e5))),
                TrackGaugeNode(isolated, emptyList()),
            )
            val edges = listOf(
                TrackGaugeEdge(e1, n1, n2, gauge = g0),
                TrackGaugeEdge(e2, n2, n3, gauge = g0),
                TrackGaugeEdge(e3, n3, n4, gauge = gE3),
                TrackGaugeEdge(e4, n5, n6, gauge = g1),
                TrackGaugeEdge(e5, n6, n7, gauge = g1),
            )
            val platforms = listOf(
                TrackPlatform(station = 1L, edge = e1, start = 0L, end = 4_096L),
                TrackPlatform(station = 2L, edge = e3, start = 0L, end = 4_096L),
                TrackPlatform(station = 3L, edge = e4, start = 0L, end = 4_096L),
                TrackPlatform(station = 4L, edge = e5, start = 0L, end = 4_096L),
            )
            val l1 = TrackGaugeLine(
                id = 1L,
                stops = listOf(StationID(1L), StationID(2L)),
                journeys = mapOf(
                    MountainTrkJourneyKey(0) to MountainTrkJourney(startEdge = 1L, legEdges = listOf(1L, 2L, 3L)),
                ),
            )
            val l2 = TrackGaugeLine(
                id = 2L,
                stops = listOf(StationID(3L), StationID(4L)),
                journeys = mapOf(
                    MountainTrkJourneyKey(0) to MountainTrkJourney(startEdge = 4L, legEdges = listOf(4L, 5L)),
                ),
            )
            var world = TrackGaugeWorld(
                network = TrackGaugeNetwork(nodes = nodes, edges = edges, platforms = platforms),
                lines = listOf(l1, l2),
            )
            val jg1 = TrackGaugeEngine.joinedGauge(world.network, n1, isolated, false).code
            val jg2 = TrackGaugeEngine.joinedGauge(world.network, isolated, n6, false).code
            val jg3 = TrackGaugeEngine.joinedGauge(world.network, isolated, isolated, false).code
            val jg4 = TrackGaugeEngine.joinedGauge(world.network, n1, n2, true).code
            val tgL1 = TrackGaugeEngine.trackGauges(world, 1L).map { it.code }.sorted().joinToString(",")
            val tgL2 = TrackGaugeEngine.trackGauges(world, 2L).map { it.code }.sorted().joinToString(",")
            val fits = sampleTypes.joinToString("") { t ->
                val f1 = if (TrackGaugeEngine.fitsGauge(world, t, 1L)) "1" else "0"
                val f2 = if (TrackGaugeEngine.fitsGauge(world, t, 2L)) "1" else "0"
                "$f1$f2"
            }

            val chosen1 = sampleTypes[rng.nextInt(sampleTypes.size - 1)]
            val chosen2 = sampleTypes[rng.nextInt(sampleTypes.size - 1)]
            val tr1 = TrackGaugeTrain(TrainID(1L), type = chosen1)
            val tr2 = TrackGaugeTrain(TrainID(2L), type = chosen2)
            val l1Trains = if (TrackGaugeEngine.fitsGauge(world, chosen1, 1L)) listOf(tr1.id) else emptyList()
            val l2Trains = if (TrackGaugeEngine.fitsGauge(world, chosen2, 2L)) listOf(tr2.id) else emptyList()

            val newG2 = sampleGauges[rng.nextInt(sampleGauges.size)]
            val newG5 = sampleGauges[rng.nextInt(sampleGauges.size)]
            val updatedEdges = world.network.edges.map { edge ->
                when (edge.id) {
                    e2 -> edge.copy(gauge = newG2)
                    e5 -> edge.copy(gauge = newG5)
                    else -> edge
                }
            }
            world = world.copy(
                network = world.network.copy(edges = updatedEdges),
                trains = listOf(tr1, tr2),
                lines = listOf(l1.copy(trains = l1Trains), l2.copy(trains = l2Trains)),
            )
            val typesMap = world.trains.filter { !it.isGuideway }.associate { it.id to it.type }
            val toDrive = TrackGaugeEngine.linesToDriveForGauges(world, typesMap).joinToString(",")
            world = TrackGaugeEngine.releaseTrainsOffTheirGauge(world)
            val kept1 = world.line(1L)!!.trains.joinToString(",") { "${it.rawValue}" }
            val kept2 = world.line(2L)!!.trains.joinToString(",") { "${it.rawValue}" }

            val resetWorld = world.copy(
                network = world.network.copy(edges = world.network.edges.map { it.copy(gauge = TrackGauge.CAPE) }),
            )
            val laidWorld = TrackGaugeEngine.applyLayGauges(resetWorld)
            val laid = listOf(e1, e2, e3, e4, e5).joinToString(",") { laidWorld.network.edge(it)!!.gauge.code }
            out.add(
                "gw|$i|any=${TrackGaugeEngine.anyModelRunsEverywhere(laidWorld)}|" +
                    "jg=$jg1,$jg2,$jg3,$jg4|tg=$tgL1;$tgL2|fits=$fits|drv=$toDrive|" +
                    "kept=$kept1;$kept2|laid=$laid",
            )
        }

        assertEquals(299, out.size)
        assertEquals(
            "87b0a5b99308243944598557b29f5838b7c280946eec002c382a02dd38f8286a",
            sha256(out.joinToString("\n")),
        )
    }

    @Test
    fun goldenSweepGroup6TerminusResourcesClosureSections() {
        val out = mutableListOf<String>()
        val rng = SweepRng(0x2185_0006_0000_0006uL)

        fun errorSwiftName(error: GameError): String = when (error) {
            GameError.TrackOverWater -> "trackOverWater"
            GameError.StructureTooHigh -> "structureTooHigh"
            GameError.InvalidTrackStructure -> "invalidTrackStructure"
            GameError.GroundNotLoaded -> "groundNotLoaded"
            GameError.InvalidTrackGeometry -> "invalidTrackGeometry"
            GameError.TrackTooSteep -> "trackTooSteep"
            else -> error.toString()
        }

        // Helper to build exact node exits from TrackGeometry end directions, matching RailwayNetwork.join
        fun buildNodeEnds(
            nodeIds: List<TrackNodeID>,
            edges: List<Triple<TrackEdgeID, Pair<TrackNodeID, TrackNodeID>, TrackGeometry>>,
        ): Map<TrackNodeID, List<Pair<TrackEdgeID, List<TrackEdgeID>>>> {
            val tangents = HashMap<TrackNodeID, MutableList<Pair<TrackEdgeID, WorldCoordPlanVector>>>()
            for (n in nodeIds) tangents[n] = mutableListOf()
            for ((eid, endpoints, geom) in edges) {
                tangents[endpoints.first]!!.add(eid to geom.startDirection)
                tangents[endpoints.second]!!.add(eid to geom.endDirection)
            }
            val result = HashMap<TrackNodeID, List<Pair<TrackEdgeID, List<TrackEdgeID>>>>()
            for (n in nodeIds) {
                val list = tangents[n]!!.sortedBy { it.first }
                result[n] = list.map { (eid, dir) ->
                    val exits = list.filter { (otherId, otherDir) ->
                        otherId != eid && dir.isOpposite(otherDir)
                    }.map { it.first }
                    eid to exits
                }
            }
            return result
        }

        // 6A: Terminus
        for (blocks in listOf(false, true)) {
            for (depotBeyond in listOf(false, true)) {
                for (markDepot in listOf(false, true)) {
                    val coords = mutableMapOf(
                        TrackNodeID.node(1) to WorldCoordinate(1_024L, 8_192L),
                        TrackNodeID.node(2) to WorldCoordinate(16_384L, 8_192L),
                        TrackNodeID.node(3) to WorldCoordinate(40_960L, 8_192L),
                        TrackNodeID.node(4) to WorldCoordinate(81_920L, 10_240L),
                        TrackNodeID.node(5) to WorldCoordinate(81_920L, 6_144L),
                        TrackNodeID.node(6) to WorldCoordinate(102_400L, 8_192L),
                    )
                    val rawEdges = mutableListOf(
                        Triple(TrackEdgeID.edge(1), TrackNodeID.node(1) to TrackNodeID.node(2), TrackClearanceCurve.Straight),
                        Triple(TrackEdgeID.edge(2), TrackNodeID.node(2) to TrackNodeID.node(3), TrackClearanceCurve.Straight),
                        Triple(TrackEdgeID.edge(3), TrackNodeID.node(3) to TrackNodeID.node(4), TrackClearanceCurve.Straight),
                        Triple(TrackEdgeID.edge(4), TrackNodeID.node(3) to TrackNodeID.node(5), TrackClearanceCurve.Straight),
                        Triple(TrackEdgeID.edge(5), TrackNodeID.node(3) to TrackNodeID.node(6), TrackClearanceCurve.Straight),
                    )
                    if (depotBeyond) {
                        coords[TrackNodeID.node(7)] = WorldCoordinate(102_400L, 5_120L)
                        rawEdges.add(
                            Triple(TrackEdgeID.edge(6), TrackNodeID.node(5) to TrackNodeID.node(7), TrackClearanceCurve.Straight),
                        )
                    }
                    val builtEdges = rawEdges.map { (eid, eps, curve) ->
                        Triple(eid, eps, TrackGeometry.of(coords[eps.first]!!, coords[eps.second]!!, curve)!!)
                    }
                    val endsByNode = buildNodeEnds(coords.keys.sorted(), builtEdges)
                    val nodes = coords.keys.sorted().map { nid ->
                        TerminusNode(nid, endsByNode[nid]!!.map { TerminusNodeEnd(it.first, it.second) })
                    }
                    val termEdges = builtEdges.map { (eid, eps, _) -> TerminusEdge(eid, eps.first, eps.second) }
                    val e5Len = builtEdges[4].third.length
                    val platforms = mutableListOf(
                        TrackPlatform(1L, TrackEdgeID.edge(2), 4_096L, 8_192L),
                        TrackPlatform(2L, TrackEdgeID.edge(3), 28_672L, 36_864L),
                        TrackPlatform(2L, TrackEdgeID.edge(4), 30_720L, 38_912L),
                        TrackPlatform(3L, TrackEdgeID.edge(5), e5Len - 6_144L, e5Len - 2_048L),
                    )
                    val depots = mutableSetOf<StationID>()
                    if (depotBeyond) {
                        val e6Len = builtEdges[5].third.length
                        platforms.add(TrackPlatform(4L, TrackEdgeID.edge(6), e6Len - 8_192L, e6Len - 1_024L))
                        if (markDepot) depots.add(StationID(4L))
                    }
                    val world = TerminusWorld(
                        network = TerminusNetwork(nodes = nodes, edges = termEdges, platforms = platforms),
                        blockSections = blocks,
                        depotStations = depots,
                    )
                    val path = listOf(
                        TrackTraversal(TrackEdgeID.edge(1), TrackEdgeDirection.FORWARD),
                        TrackTraversal(TrackEdgeID.edge(2), TrackEdgeDirection.FORWARD),
                        TrackTraversal(TrackEdgeID.edge(3), TrackEdgeDirection.FORWARD),
                        TrackTraversal(TrackEdgeID.edge(4), TrackEdgeDirection.FORWARD),
                        TrackTraversal(TrackEdgeID.edge(5), TrackEdgeDirection.FORWARD),
                        TrackTraversal(TrackEdgeID.edge(3), TrackEdgeDirection.BACKWARD),
                        TrackTraversal(TrackEdgeID.edge(4), TrackEdgeDirection.BACKWARD),
                    )
                    for (target in listOf(StationID(1L), StationID(2L), StationID(3L))) {
                        val res = TerminusEngine.terminusTraversals(world, path, target)
                            .map { "${it.edge.number}:${it.direction.rawValue}" }
                            .sorted()
                            .joinToString(",")
                        out.add("term|$blocks|$depotBeyond|$markDepot|${target.rawValue}|$res")
                    }
                }
            }
        }

        // 6B: TrackResources value types + JSON + hashWord
        for (i in 0 until 100) {
            val e1 = TrackEdgeID.edge(rng.nextInt(20) + 1)
            val s1 = rng.nextLong(10_000L)
            val l1 = rng.nextLong(2_000L) + 1L
            val sp1 = TrackSpan(e1, s1, s1 + l1)
            val r1: TrackResource = if (rng.nextBool()) {
                TrackResource.Node(TrackNodeID.node(rng.nextInt(20) + 1))
            } else {
                TrackResource.Span(sp1)
            }
            val r2: TrackResource = if (rng.nextBool()) {
                TrackResource.Node(TrackNodeID.node(rng.nextInt(20) + 1))
            } else {
                TrackResource.Span(TrackSpan(TrackEdgeID.edge(rng.nextInt(20) + 1), rng.nextLong(10_000L), 12_000L))
            }
            val enc = MultiRegionJson.encode(r1)
            val dec = decodeOrNull { TrackResource.fromJson(enc) }
            out.add("trres|$i|hw=${sp1.hashWord}|len=${sp1.length}|lt=${r1 < r2}|eq=${dec == r1}|$enc")
        }
        for ((idx, raw) in listOf(
            """{}""",
            """{"node":1,"edge":1,"start":0,"end":10}""",
            """{"tile":{"x":0,"y":0}}""",
            """{"link":{"from":{"x":0,"y":0},"to":{"x":1,"y":0}}}""",
            """{"node":0}""",
            """{"node":-1}""",
            """{"node":1}""",
            """{"edge":0,"start":0,"end":10}""",
            """{"edge":1,"start":-1,"end":10}""",
            """{"edge":1,"start":10,"end":10}""",
            """{"edge":1,"start":10,"end":5}""",
            """{"edge":1,"start":0,"end":10}""",
            """{"node":null}""",
            """{"edge":null,"start":0,"end":10}""",
        ).withIndex()) {
            val dec = decodeOrNull { TrackResource.fromJson(raw) }
            out.add("trres_json|$idx|${dec?.let(MultiRegionJson::encode) ?: "ERR"}")
        }

        // Rich network for sections, occupancy, conflicts, parallelTracks, TrackClosure
        run {
            val coords = mapOf(
                TrackNodeID.node(1) to WorldCoordinate(2_048L, 4_096L),
                TrackNodeID.node(2) to WorldCoordinate(6_144L, 4_096L),
                TrackNodeID.node(3) to WorldCoordinate(10_240L, 4_096L),
                TrackNodeID.node(4) to WorldCoordinate(14_336L, 4_096L),
                TrackNodeID.node(5) to WorldCoordinate(2_048L, 8_192L),
                TrackNodeID.node(6) to WorldCoordinate(6_144L, 8_192L),
                TrackNodeID.node(7) to WorldCoordinate(10_240L, 8_192L),
                TrackNodeID.node(8) to WorldCoordinate(14_336L, 8_192L),
                TrackNodeID.node(9) to WorldCoordinate(10_240L, 4_296L),
                TrackNodeID.node(10) to WorldCoordinate(20_480L, 20_480L),
                TrackNodeID.node(11) to WorldCoordinate(28_672L, 20_480L),
                TrackNodeID.node(12) to WorldCoordinate(28_672L, 28_672L),
                TrackNodeID.node(13) to WorldCoordinate(20_480L, 28_672L),
            )
            val rawEdges: List<Triple<TrackEdgeID, Pair<TrackNodeID, TrackNodeID>, TrackClearanceCurve>> = listOf(
                Triple(TrackEdgeID.edge(1), TrackNodeID.node(1) to TrackNodeID.node(2), TrackClearanceCurve.Straight),
                Triple(TrackEdgeID.edge(2), TrackNodeID.node(2) to TrackNodeID.node(3), TrackClearanceCurve.Straight),
                Triple(TrackEdgeID.edge(3), TrackNodeID.node(3) to TrackNodeID.node(4), TrackClearanceCurve.Straight),
                Triple(TrackEdgeID.edge(4), TrackNodeID.node(5) to TrackNodeID.node(6), TrackClearanceCurve.Straight),
                Triple(TrackEdgeID.edge(5), TrackNodeID.node(6) to TrackNodeID.node(7), TrackClearanceCurve.Straight),
                Triple(TrackEdgeID.edge(6), TrackNodeID.node(7) to TrackNodeID.node(8), TrackClearanceCurve.Straight),
                Triple(TrackEdgeID.edge(7), TrackNodeID.node(2) to TrackNodeID.node(9), TrackClearanceCurve.Straight),
                Triple(
                    TrackEdgeID.edge(8),
                    TrackNodeID.node(10) to TrackNodeID.node(11),
                    TrackClearanceCurve.Cubic(CatalogPlanPoint(20_480L, 16_384L), CatalogPlanPoint(28_672L, 16_384L)),
                ),
                Triple(
                    TrackEdgeID.edge(9),
                    TrackNodeID.node(11) to TrackNodeID.node(12),
                    TrackClearanceCurve.Cubic(CatalogPlanPoint(28_672L, 24_576L), CatalogPlanPoint(28_672L, 24_576L)),
                ),
                Triple(
                    TrackEdgeID.edge(10),
                    TrackNodeID.node(12) to TrackNodeID.node(13),
                    TrackClearanceCurve.Cubic(CatalogPlanPoint(28_672L, 32_768L), CatalogPlanPoint(20_480L, 32_768L)),
                ),
                Triple(
                    TrackEdgeID.edge(11),
                    TrackNodeID.node(13) to TrackNodeID.node(10),
                    TrackClearanceCurve.Cubic(CatalogPlanPoint(20_480L, 24_576L), CatalogPlanPoint(20_480L, 24_576L)),
                ),
            )
            val builtEdges = rawEdges.map { (eid, eps, curve) ->
                Triple(eid, eps, TrackGeometry.of(coords[eps.first]!!, coords[eps.second]!!, curve)!!)
            }
            val endsByNode = buildNodeEnds(coords.keys.sorted(), builtEdges)
            val resNodes = coords.keys.sorted().map { nid ->
                TrackResourcesNode(nid, endsByNode[nid]!!.map { TrackResourcesNodeEnd(it.first, it.second) })
            }
            val resEdges = builtEdges.map { (eid, eps, geom) ->
                TrackResourcesEdge(eid, eps.first, eps.second, geom.length)
            }
            val platforms = listOf(
                TrackPlatform(1L, TrackEdgeID.edge(1), 1_024L, 3_072L),
                TrackPlatform(1L, TrackEdgeID.edge(4), 1_024L, 3_072L),
                TrackPlatform(2L, TrackEdgeID.edge(3), 1_024L, 3_072L),
                TrackPlatform(2L, TrackEdgeID.edge(6), 1_024L, 3_072L),
                TrackPlatform(3L, TrackEdgeID.edge(2), 1_024L, 3_072L),
            )
            val resNet = TrackResourcesNetwork(nodes = resNodes, edges = resEdges, platforms = platforms)
            val stA = StationID(1L)
            val stB = StationID(2L)
            val stC = StationID(3L)
            val tr1 = TrackResourcesTrain(
                id = TrainID(1L),
                position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(2), TrackEdgeDirection.FORWARD), 1_500L),
                trailEdges = listOf(TrackEdgeID.edge(1)),
                length = 2_048L,
            )
            val tr2 = TrackResourcesTrain(
                id = TrainID(2L),
                position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(2), TrackEdgeDirection.FORWARD), 2_500L),
                trailEdges = emptyList(),
                length = 1_024L,
            )
            val tr3 = TrackResourcesTrain(id = TrainID(3L))
            val resWorld = TrackResourcesWorld(
                network = resNet,
                trains = listOf(tr1, tr2, tr3),
                lines = listOf(TrackResourcesLine(1L, listOf(stA, stC, stB))),
            )

            for ((idx, sec) in TrackResourcesEngine.networkSections(resNet).withIndex()) {
                val ts = sec.traversals.joinToString(",") { "${it.edge.number}:${it.direction.rawValue}" }
                val ns = sec.nodes.joinToString(",") { "${it.number}" }
                out.add("sec|$idx|${sec.isLoop}|t=$ts|n=$ns")
            }
            out.add(
                "par|AB=${TrackResourcesEngine.parallelTracks(resNet, stA, stB)}|" +
                    "AC=${TrackResourcesEngine.parallelTracks(resNet, stA, stC)}|" +
                    "CB=${TrackResourcesEngine.parallelTracks(resNet, stC, stB)}|" +
                    "AA=${TrackResourcesEngine.parallelTracks(resNet, stA, stA)}|" +
                    "line=${optStr(TrackResourcesEngine.lineTrackCounts(resWorld, 1L))}|" +
                    "unk=${optStr(TrackResourcesEngine.lineTrackCounts(resWorld, 99L))}",
            )
            for (tid in listOf(TrainID(1L), TrainID(2L), TrainID(3L), TrainID(99L))) {
                val occ = TrackResourcesEngine.occupiedResources(resWorld, tid).joinToString(";") { MultiRegionJson.encode(it) }
                out.add("occ|${tid.rawValue}|$occ")
            }
            val confs = TrackResourcesEngine.occupancyConflicts(resWorld)
                .joinToString("|") { c -> "${MultiRegionJson.encode(c.resource)}=[${c.trains.joinToString(",") { "${it.rawValue}" }}]" }
            out.add("conf|$confs")

            // 6C: TrackClosure on the exact same network
            val clNodes = coords.keys.sorted().map { nid ->
                TrackClosureNode(nid, endsByNode[nid]!!.map { TrackClosureNodeEnd(it.first, it.second) })
            }
            val clEdges = builtEdges.map { (eid, eps, geom) ->
                TrackClosureEdge(eid, eps.first, eps.second, geom.length)
            }
            val e1 = TrackEdgeID.edge(1)
            val e2 = TrackEdgeID.edge(2)
            val e3 = TrackEdgeID.edge(3)
            val e5 = TrackEdgeID.edge(5)
            val e7 = TrackEdgeID.edge(7)
            var clTr1 = TrackClosureTrain(
                id = TrainID(1L),
                position = TrainCorePosition(TrackTraversal(e2, TrackEdgeDirection.FORWARD), 1_500L),
                trailEdges = listOf(e1),
                length = 2_048L,
            )
            var clTr2 = TrackClosureTrain(
                id = TrainID(2L),
                position = TrainCorePosition(TrackTraversal(e2, TrackEdgeDirection.FORWARD), 2_500L),
                trailEdges = emptyList(),
                length = 1_024L,
            )
            val clTr3 = TrackClosureTrain(id = TrainID(3L))
            var clWorld = TrackClosureWorld(
                network = TrackClosureNetwork(nodes = clNodes, edges = clEdges),
                trains = listOf(clTr1, clTr2, clTr3),
            )
            out.add(
                "cl0|use1=${optStr(TrackClosureEngine.trainUsing(clWorld, e1)?.rawValue)}|" +
                    "use2=${optStr(TrackClosureEngine.trainUsing(clWorld, e2)?.rawValue)}|" +
                    "use3=${optStr(TrackClosureEngine.trainUsing(clWorld, e3)?.rawValue)}|" +
                    "use7=${optStr(TrackClosureEngine.trainUsing(clWorld, e7)?.rawValue)}",
            )
            clTr2 = clTr2.copy(movement = TrainCoreMovement(rate = 0L, cursor = 0, edges = listOf(e3), end = 2_048L))
            clWorld = clWorld.copy(trains = listOf(clTr1, clTr2, clTr3))
            out.add("cl1|use3=${optStr(TrackClosureEngine.trainUsing(clWorld, e3)?.rawValue)}")
            clWorld = (TrackClosureEngine.closeTrack(clWorld, listOf(e1, e2, e3, e7)) as GameErrorOutcome.Done).value
            out.add("cl2|closed=${TrackClosureEngine.closedTrack(clWorld).map { it.number }}|closing=${TrackClosureEngine.closingTrack(clWorld).map { it.number }}")
            clWorld = (TrackClosureEngine.closeTrack(clWorld, e5) as GameErrorOutcome.Done).value
            out.add("cl3|closed=${TrackClosureEngine.closedTrack(clWorld).map { it.number }}|closing=${TrackClosureEngine.closingTrack(clWorld).map { it.number }}")

            val candOnClosing = clTr2.copy(movement = TrainCoreMovement(rate = 1_024L, cursor = 0, edges = listOf(e3), end = 2_048L))
            val ctLeaving = TrackClosureEngine.closedTrack(clWorld, candOnClosing, clTr2)
            val candUnplaced = clTr3.copy(position = TrainCorePosition(TrackTraversal(e7, TrackEdgeDirection.FORWARD), 1_000L))
            val ctBlockedClosing = TrackClosureEngine.closedTrack(clWorld, candUnplaced, clTr3)
            val candOnClosed = clTr2.copy(
                position = TrainCorePosition(TrackTraversal(e5, TrackEdgeDirection.FORWARD), 1_000L),
                trailEdges = emptyList(),
                movement = TrainCoreMovement.IDLE,
            )
            val ctBlockedClosed = TrackClosureEngine.closedTrack(clWorld, candOnClosed, clTr2)
            out.add("cl4|leaving=${optStr(ctLeaving?.number)}|blkClosing=${optStr(ctBlockedClosing?.number)}|blkClosed=${optStr(ctBlockedClosed?.number)}")

            clTr1 = clTr1.copy(position = null, movement = TrainCoreMovement.IDLE, trailEdges = emptyList())
            clWorld = clWorld.copy(trains = listOf(clTr1, clTr2, clTr3))
            val step1 = TrackClosureEngine.closeTrackTrainsHaveLeft(clWorld)
            clWorld = step1.world
            out.add("cl5|step1=${step1.changed}|closed=${TrackClosureEngine.closedTrack(clWorld).map { it.number }}|closing=${TrackClosureEngine.closingTrack(clWorld).map { it.number }}")

            clTr2 = clTr2.copy(position = null, movement = TrainCoreMovement.IDLE, trailEdges = emptyList())
            clWorld = clWorld.copy(trains = listOf(clTr1, clTr2, clTr3))
            val step2 = TrackClosureEngine.closeTrackTrainsHaveLeft(clWorld)
            clWorld = step2.world
            out.add("cl6|step2=${step2.changed}|closed=${TrackClosureEngine.closedTrack(clWorld).map { it.number }}|closing=${TrackClosureEngine.closingTrack(clWorld).map { it.number }}")

            clWorld = (TrackClosureEngine.openTrack(clWorld, e2) as GameErrorOutcome.Done).value
            clWorld = (TrackClosureEngine.openTrack(clWorld, e5) as GameErrorOutcome.Done).value
            out.add("cl7|closed=${TrackClosureEngine.closedTrack(clWorld).map { it.number }}|closing=${TrackClosureEngine.closingTrack(clWorld).map { it.number }}")
        }

        // 6D: TrackSections
        val sampleDeltas = listOf(
            -2_000L, -1_281L, -1_280L, -705L, -704L, -640L, -639L, -129L, -128L, -1L,
            0L, 1L, 128L, 129L, 255L, 256L, 512L, 513L, 960L, 961L, 4_096L, 4_097L,
        )
        for (d in sampleDeltas) {
            val ew = TrackSectionRules.earthwork(d)
            val dry = TrackPricedLength(0L, 1_024L, d, isWater = false)
            val wet = TrackPricedLength(0L, 1_024L, d, isWater = true)
            val dryAllows = TrackSectionKind.entries.joinToString("") { if (dry.allows(it)) "1" else "0" }
            val wetAllows = TrackSectionKind.entries.joinToString("") { if (wet.allows(it)) "1" else "0" }
            out.add("ts_d|$d|ew=$ew|gk=${dry.groundKind.rawValue}|dry=$dryAllows|wet=$wetAllows")
        }

        val shareCases = listOf(
            Triple(100L, 0L, 640L),
            Triple(100L, 320L, 640L),
            Triple(100L, 319L, 640L),
            Triple(100L, 1_490_944L, 3_276_800L),
            Triple(3_000L, 5_963_776L, 3_276_800L),
            Triple(1_000_000_000L, 1_600L, 1_000L),
            Triple(Long.MAX_VALUE / 2L, 1_200L, 1_000L),
            Triple(Long.MAX_VALUE / 2L, 2_001L, 1_000L),
            Triple(Long.MAX_VALUE / 3L, 2_500L, 1_000L),
            Triple(Long.MAX_VALUE / 10L, 15L, 10L),
            Triple(1_000L, Long.MAX_VALUE / 2L, 3_276_800L),
        )
        for ((idx, c) in shareCases.withIndex()) {
            val r = TrackSectionsEngine.share(c.first, c.second, c.third)
            out.add("ts_sh|$idx|${r.value}|${r.overflow}")
        }

        for (i in 0 until 150) {
            val n = rng.nextInt(16) + 1
            val trackPrice = rng.nextLong(5_000L) + 100L
            val lengths = List(n) { k ->
                val start = k.toLong() * 1_024L
                val end = start + 1_024L
                val water = rng.nextInt(6) == 0
                val delta = if (water) {
                    when (rng.nextInt(5)) {
                        0 -> 256L + rng.nextLong(2_000L)
                        1 -> -640L - rng.nextLong(1_000L)
                        2 -> 100L
                        3 -> 4_500L
                        else -> -300L
                    }
                } else {
                    rng.nextLong(2_400L) - 1_200L
                }
                TrackPricedLength(start, end, delta, water)
            }
            when (val res = TrackSectionsEngine.automaticSections(lengths, trackPrice)) {
                is GameErrorOutcome.Done -> {
                    val secs = res.value
                    val sStr = secs.joinToString(",") { "${it.kind.rawValue}:${it.lengths}" }
                    val pieces = mutableListOf<Pair<TrackPricedLength, TrackSectionKind>>()
                    var pos = 0
                    for (sec in secs) {
                        repeat(sec.lengths) {
                            pieces.add(lengths[pos] to sec.kind)
                            pos += 1
                        }
                    }
                    val pTrue = TrackSectionsEngine.price(pieces, trackPrice, extras = true)
                    val pFalse = TrackSectionsEngine.price(pieces, trackPrice, extras = false)
                    out.add("ts_auto|$i|OK|$sStr|pt=${pTrue.value},${pTrue.overflow}|pf=${pFalse.value},${pFalse.overflow}")
                }

                is GameErrorOutcome.Refused -> {
                    out.add("ts_auto|$i|ERR|${errorSwiftName(res.error)}")
                }
            }
        }

        // Grounded TrackSections world
        run {
            val bounds = CatalogWorldBounds(262_144L, 262_144L)
            val colProfile = listOf(0, 0, 5, 10, 12, 6, 0, -5, -14, -14, -14, -5, 0, 0, 0, 0, 0)
            val heights = (0 until GroundBlock.SIDE).flatMap {
                (0 until GroundBlock.SIDE).map { col -> colProfile[minOf(col, colProfile.size - 1)].toShort() }
            }
            val block = GroundBlock.of(LandBlock(0L, 0L), heights)!!
            val ground = Ground.FLAT.adding(listOf(block))
            val waterCells = setOf(0L to 12L, 0L to 13L)
            val world = TrackSectionsWorld(
                bounds = bounds,
                groundIsMapped = ground.isMapped,
                groundHeightAt = { pt -> GroundEngine.height(ground, bounds, pt) },
                isWaterCell = { r, c -> (r to c) in waterCells },
                baseTrackPrice = 100L,
                chargedTrackPrice = 100L,
                balance = Money(100_000_000L),
            )
            val y = 2_048L
            data class TsCase(
                val x0: Long,
                val x1: Long,
                val z: Long,
                val structure: TrackProfileStructure,
                val sys: RollingStockTrackSystem,
            )
            val cases = listOf(
                TsCase(1_024L, 15_360L, 0L, TrackProfileStructure.AUTOMATIC, RollingStockTrackSystem.CONVENTIONAL),
                TsCase(1_024L, 40_960L, 384L, TrackProfileStructure.AUTOMATIC, RollingStockTrackSystem.CONVENTIONAL),
                TsCase(1_024L, 57_344L, 384L, TrackProfileStructure.AUTOMATIC, RollingStockTrackSystem.STRADDLE),
                TsCase(1_024L, 57_344L, -768L, TrackProfileStructure.AUTOMATIC, RollingStockTrackSystem.MAGLEV),
                TsCase(1_024L, 8_192L, 1_280L, TrackProfileStructure.ELEVATED, RollingStockTrackSystem.SUSPENDED),
                TsCase(49_152L, 57_344L, 384L, TrackProfileStructure.BRIDGE, RollingStockTrackSystem.CONVENTIONAL),
                TsCase(49_152L, 57_344L, 128L, TrackProfileStructure.BRIDGE, RollingStockTrackSystem.CONVENTIONAL),
                TsCase(1_024L, 8_192L, 5_000L, TrackProfileStructure.ELEVATED, RollingStockTrackSystem.CONVENTIONAL),
                TsCase(1_024L, 8_192L, -640L, TrackProfileStructure.TUNNEL, RollingStockTrackSystem.CONVENTIONAL),
                TsCase(1_024L, 8_192L, 512L, TrackProfileStructure.SURFACE, RollingStockTrackSystem.CONVENTIONAL),
            )
            for ((idx, c) in cases.withIndex()) {
                val from = WorldCoordinate(c.x0, y, c.z)
                val to = WorldCoordinate(c.x1, y, c.z)
                when (val priceRes = TrackSectionsEngine.trackEdgePrice(world, from, to, structure = c.structure, system = c.sys)) {
                    is GameErrorOutcome.Done -> {
                        val geom = TrackGeometry.of(from, to)!!
                        val secs = (TrackSectionsEngine.sections(world, geom, c.structure) as GameErrorOutcome.Done).value
                        val pieces = (TrackSectionsEngine.pricedPieces(world, geom, c.structure, secs) as GameErrorOutcome.Done).value
                        val cp = TrackSectionsEngine.costParts(
                            pieces = pieces,
                            trackPrice = world.chargedTrackPrice,
                            extras = c.structure == TrackProfileStructure.AUTOMATIC || world.groundIsMapped,
                            system = c.sys,
                        )!!
                        val edge = TrackSectionsEdge(
                            id = TrackEdgeID.edge(idx + 1),
                            from = TrackNodeID.node(1),
                            to = TrackNodeID.node(2),
                            length = geom.length,
                            structure = c.structure,
                            sections = secs,
                            system = c.sys,
                            geometry = geom,
                        )
                        val openCnt = edge.openStretches(geom).joinToString(",") { "${it.size}" }
                        val prob = optStr(TrackSectionsEngine.structureProblem(world, edge, geom))
                        var keptStr = "-"
                        if (c.structure == TrackProfileStructure.AUTOMATIC && geom.length > 4_096L) {
                            val subGeom = TrackGeometry.of(
                                WorldCoordinate(c.x0 + 2_048L, y, c.z),
                                WorldCoordinate(c.x1 - 1_024L, y, c.z),
                            )!!
                            val kept = (TrackSectionsEngine.keptSections(world, edge, subGeom, 2_048L) as GameErrorOutcome.Done).value
                            keptStr = kept.joinToString(",") { "${it.kind.rawValue}:${it.lengths}" }
                        }
                        out.add(
                            "ts_gw|$idx|OK|${priceRes.value.amount}|" +
                                "cp=${cp.track.amount},${cp.earthwork.amount},${cp.viaductsAndBridges.amount},${cp.tunnels.amount},${cp.guideway.amount}|" +
                                "tot=${cp.total.amount}|secs=${secs.joinToString(",") { "${it.kind.rawValue}:${it.lengths}" }}|" +
                                "open=$openCnt|prob=$prob|kept=$keptStr",
                        )
                    }

                    is GameErrorOutcome.Refused -> {
                        out.add("ts_gw|$idx|ERR|${errorSwiftName(priceRes.error)}")
                    }
                }
            }

            val lsGeom = TrackGeometry.of(WorldCoordinate(1_024L, y, 384L), WorldCoordinate(57_344L, y, 384L))!!
            val lsSecs = (TrackSectionsEngine.sections(world, lsGeom, TrackProfileStructure.AUTOMATIC) as GameErrorOutcome.Done).value
            val lsEdge = TrackSectionsEdge(
                id = TrackEdgeID.edge(1),
                from = TrackNodeID.node(1),
                to = TrackNodeID.node(2),
                length = lsGeom.length,
                structure = TrackProfileStructure.AUTOMATIC,
                sections = lsSecs,
                geometry = lsGeom,
            )
            val ls = TrackSectionsEngine.longSection(world.copy(edges = listOf(lsEdge)), TrackEdgeID.edge(1))!!
            val sampStr = ls.samples.joinToString(";") { "${it.distance}:${it.rail},${it.ground},${it.height},${it.kind.rawValue},${it.isWater}" }
            val spanStr = ls.spans.joinToString(",") { "${it.kind.rawValue}:${it.start}-${it.end}" }
            out.add("ts_ls|${ls.length}|${ls.cost.total.amount}|$spanStr|$sampStr")
        }

        assertEquals(351, out.size)
        assertEquals(
            "d7f1ff610b38077c5a5fc416f9e152cca9188aba471bc445423be3607ddbacf9",
            sha256(out.joinToString("\n")),
        )
    }

    // endregion

    // region 3. Focused unit tests, preconditions, atomic rollbacks & Swift quirks

    @Test
    fun stationPreconditionsAndOperationModes() {
        assertThrows(IllegalArgumentException::class.java) {
            Station(StationID(1L), "NegX", CatalogPlanPoint(-1L, 0L))
        }
        assertThrows(IllegalArgumentException::class.java) {
            Station(StationID(1L), "NegY", CatalogPlanPoint(0L, -1L))
        }
        assertTrue(StationOperationMode.NORMAL_FLOW.allowsEntry)
        assertTrue(StationOperationMode.NORMAL_FLOW.allowsService)
        assertFalse(StationOperationMode.FLOW_CONTROL.allowsEntry)
        assertTrue(StationOperationMode.FLOW_CONTROL.allowsService)
        assertFalse(StationOperationMode.CLOSED.allowsEntry)
        assertFalse(StationOperationMode.CLOSED.allowsService)
    }

    @Test
    fun stationDwellPreconditionsAndQuirks() {
        assertThrows(IllegalArgumentException::class.java) {
            StationDwellEngine.periodicTimetable(listOf(250L), emptyList(), isLoop = false)
        }
        assertThrows(IllegalArgumentException::class.java) {
            StationDwellEngine.loopTimetable(emptyList(), listOf(true))
        }
        assertThrows(IllegalArgumentException::class.java) {
            StationDwellEngine.loopTimetable(listOf(0L), listOf(true, true))
        }
        // Swift quirk: >= 360 dwelling stops drives travel <= 0, causing backward intermediate arrivals
        val many = StationDwellEngine.loopTimetable(List(399) { 100L }, List(400) { true })
        assertTrue(many[1].arrival < many[0].departure)
        assertEquals(StationDwellEngine.LOOP_DEPARTURE + StationDwellEngine.LOOP_DURATION, many.last().arrival)
    }

    @Test
    fun trackSectionsShareWrappingQuirkAndCostPartsSum() {
        // Swift quirk: a &+ (b + divisor / 2) / divisor wraps negative without setting overflow=true
        val wrapped = TrackSectionsEngine.share(track = Long.MAX_VALUE / 2L, numerator = 2_001L, divisor = 1_000L)
        assertFalse(wrapped.overflow)
        assertTrue(wrapped.value < 0L)

        // Zero + addition
        val a = TrackCostParts(Money(100L), Money(50L), Money(200L), Money(300L), Money(40L))
        val b = TrackCostParts(Money(10L), Money(20L), Money(30L), Money(40L), Money(50L))
        assertEquals(Money(690L), a.total)
        assertEquals(Money(840L), (a + b).total)
        assertEquals(Money.ZERO, TrackCostParts.ZERO.total)
    }

    @Test
    fun trackClosureAtomicRollbackOnUnknownEdge() {
        val n1 = TrackNodeID.node(1)
        val n2 = TrackNodeID.node(2)
        val e1 = TrackEdgeID.edge(1)
        val unknown = TrackEdgeID.edge(99)
        val world = TrackClosureWorld(
            network = TrackClosureNetwork(
                nodes = listOf(
                    TrackClosureNode(n1, listOf(TrackClosureNodeEnd(e1))),
                    TrackClosureNode(n2, listOf(TrackClosureNodeEnd(e1))),
                ),
                edges = listOf(TrackClosureEdge(e1, n1, n2, 4_096L)),
            ),
        )
        val res = TrackClosureEngine.closeTrack(world, listOf(e1, unknown))
        assertEquals(GameErrorOutcome.Refused(GameError.UnknownTrackEdge(99L)), res)
        assertTrue(TrackClosureEngine.closedTrack(world).isEmpty())
        assertEquals(
            GameErrorOutcome.Refused(GameError.UnknownTrackEdge(99L)),
            TrackClosureEngine.openTrack(world, unknown),
        )
    }

    @Test
    fun trackGaugeLayGaugesMergesAcquisitionsTrainsLinesAndMountain() {
        val n1 = TrackNodeID.node(1)
        val n2 = TrackNodeID.node(2)
        val n3 = TrackNodeID.node(3)
        val n4 = TrackNodeID.node(4)
        val n5 = TrackNodeID.node(5)
        val n6 = TrackNodeID.node(6)
        val e1 = TrackEdgeID.edge(1)
        val e2 = TrackEdgeID.edge(2)
        val e3 = TrackEdgeID.edge(3)
        val e4 = TrackEdgeID.edge(4)
        val world = TrackGaugeWorld(
            network = TrackGaugeNetwork(
                nodes = listOf(
                    TrackGaugeNode(n1),
                    TrackGaugeNode(n2),
                    TrackGaugeNode(n3),
                    TrackGaugeNode(n4),
                    TrackGaugeNode(n5),
                    TrackGaugeNode(n6),
                ),
                edges = listOf(
                    TrackGaugeEdge(e1, n1, n2, gauge = TrackGauge.CAPE),
                    TrackGaugeEdge(e2, n2, n3, gauge = TrackGauge.CAPE),
                    TrackGaugeEdge(e3, n4, n5, mountain = true, gauge = TrackGauge.CAPE),
                    TrackGaugeEdge(e4, n5, n6, system = RollingStockTrackSystem.MAGLEV, gauge = TrackGauge.CAPE),
                ),
            ),
            trains = listOf(
                TrackGaugeTrain(TrainID(1L), type = TrainType.EMU3000, headEdge = e1),
            ),
            acquisitions = listOf(
                TrackGaugeAcquisition(realLine = "thsr:MAIN", track = listOf(e1)),
            ),
        )
        val updates = TrackGaugeEngine.layGauges(world)
        val threeRail = TrackGauge(setOf(RailGauge.CAPE, RailGauge.STANDARD), LoadingGauge.SHINKANSEN)
        assertEquals(threeRail, updates[e1])
        assertEquals(threeRail, updates[e2])
        assertEquals(TrackGauge.FOREST, updates[e3])
        assertNull(updates[e4]) // guideway untouched
    }

    @Test
    fun trainWithTypeAndCustomRunCurveHook() {
        val legacy = Train(TrainID(1L), "Legacy", type = TrainType.EMU3000, fareClass = 1_000L, loadLimit = 1_100L)
        // Setting same type preserves legacy fareClass & loadLimit
        assertEquals(legacy, legacy.withType(TrainType.EMU3000))
        // Switching to a different type adopts new type's fareClass & loadLimit
        val switched = legacy.withType(TrainType.EMU800)
        assertEquals(1_000L, switched.fareClass)
        assertEquals(1_500L, switched.loadLimit)

        // Custom canBuildRunCurve hook rejects bad run curve matching Train.init(from:)
        val jsonWithRun = """{"id":1,"name":"R","position":{"onEdge":{"edge":1,"direction":"forward","offset":100}},""" +
            """"movement":{"rate":1024,"cursor":0,"edges":[2],"end":1000},""" +
            """"timetable":[{"station":1,"arrival":0,"departure":10},{"station":2,"arrival":100,"departure":120}],""" +
            """"execution":{"phase":"travelling","stop":1},""" +
            """"times":{"arrival":0,"departure":10,"run":{"start":10,"length":1000,"seconds":90}}}"""
        assertNotNull(decodeOrNull { Train.fromJson(jsonWithRun) { _, _ -> true } })
        assertNull(decodeOrNull { Train.fromJson(jsonWithRun) { _, _ -> false } })
    }

    // endregion
}

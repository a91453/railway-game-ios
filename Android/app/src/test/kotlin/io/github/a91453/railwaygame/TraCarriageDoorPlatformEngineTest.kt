package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import io.github.a91453.railwaygame.TraCarriageDoorPlatformRegistry as Registry

/**
 * Decision 2100: Android 1:1 tests for decision 1529
 * (`TraCarriageDoorPlatformSpec.kt` and `TraCarriageDoorPlatformEngine.kt`).
 *
 * Ports every pure-logic assertion from iOS's
 * `Tests/GamePresentationTests/TraCarriageDoorPlatformTests.swift` and adds
 * cross-platform drift guards that read the original Swift spec/engine/test
 * sources, `docs/decisions/1529.md`, and
 * `tools/taiwan-rail/tra_carriage_door_platform_audit.py` directly.
 */
class TraCarriageDoorPlatformEngineTest {
    /**
     * The sixteen outputs exactly as decision 1529's table and the audit
     * tool (`tools/taiwan-rail/tra_carriage_door_platform_audit.py`) hold them.
     */
    private val pythonOutputs: Map<String, String> = mapOf(
        "C01" to "allDoorsOpen vehicles=12 openCars=12/12 doors=24/24 closed=- overhang=0/0 accessible=7:ramp gap=150 business=6:on",
        "C02" to "allDoorsOpen vehicles=8 openCars=8/8 doors=24/24 closed=- overhang=0/0 accessible=5:ramp gap=250 business=-",
        "C03" to "allDoorsOpen vehicles=14 openCars=12/12 doors=24/24 closed=- overhang=0/0 accessible=13:level gap=9550 business=-",
        "C04" to "rejected(overhang,accessibleOff) vehicles=14 openCars=0/12 doors=0/24 closed=all overhang=6300/6300 accessible=13:off gap=- business=-",
        "C05" to "selectiveDoorOperation vehicles=12 openCars=10/12 doors=20/24 closed=1,12 overhang=2000/2000 accessible=7:ramp gap=650 business=6:on",
        "C06" to "rejected(overhang) vehicles=12 openCars=0/12 doors=0/24 closed=all overhang=3000/3000 accessible=7:ramp gap=450 business=6:off",
        "C07" to "allDoorsOpen vehicles=8 openCars=8/8 doors=14/14 closed=- overhang=600/600 accessible=4:ramp gap=- business=-",
        "C08" to "allDoorsOpen vehicles=4 openCars=4/4 doors=12/12 closed=- overhang=0/0 accessible=2:ramp gap=- business=-",
        "C09" to "crowd doors=30 unguided=108s@car4 guided=77s@car4 dwell=116/85 saved=31s improve=287‰ overload=1787/1281‰",
        "C10" to "crowd doors=24 unguided=105s@car5 guided=81s@car5 dwell=113/89 saved=24s improve=228‰ overload=1566/1214‰",
        "C11" to "crowd doors=24 unguided=69s@car1 guided=51s@car1 dwell=77/59 saved=18s improve=260‰ overload=1682/1243‰",
        "C12" to "crowd doors=24 unguided=67s@car7 guided=56s@car7 dwell=75/64 saved=11s improve=164‰ overload=1336/1120‰",
        "C13" to "rejected(overhang) vehicles=12 openCars=0/12 doors=0/24 closed=all overhang=2001/2001 accessible=7:ramp gap=651 business=6:off",
        "C14" to "crowd doors=30 unguided=28s@car4 guided=24s@car4 dwell=36/32 saved=4s improve=142‰ overload=1300/1107‰",
        "C15" to "selectiveDoorOperation vehicles=8 openCars=6/8 doors=12/14 closed=1,8 overhang=2100/2100 accessible=4:level gap=- business=-",
        "C16" to "allDoorsOpen vehicles=8 openCars=8/8 doors=14/14 closed=- overhang=601/600 accessible=4:ramp gap=- business=-",
    )

    private fun formation(id: TraFormationID): TraFormation =
        checkNotNull(Registry.formation(id)) { "missing formation $id" }

    private fun platform(id: String): TraPlatform =
        checkNotNull(Registry.platform(id)) { "missing platform $id" }

    // MARK: - Formations (ported from TraCarriageDoorPlatformTests.swift)

    @Test
    fun sixFormationsHaveTheirLengthsAndDoors() {
        data class Expected(val id: TraFormationID, val vehicles: Int, val lengthCm: Long, val doors: Int)
        val expected = listOf(
            Expected(TraFormationID.EMU500_QUAD, 4, 8_000L, 12),
            Expected(TraFormationID.EMU800_COMMUTER, 8, 16_000L, 24),
            Expected(TraFormationID.EMU900_COMMUTER, 10, 20_000L, 30),
            Expected(TraFormationID.PUYUMA_TILTING, 8, 16_200L, 14),
            Expected(TraFormationID.EMU3000_EXPRESS, 12, 24_000L, 24),
            Expected(TraFormationID.PP_CHU_KUANG_12, 14, 27_600L, 24),
        )
        assertEquals(TraFormationID.entries, Registry.formations.map { it.id })
        for (item in expected) {
            val f = formation(item.id)
            assertEquals(item.id.rawValue, item.vehicles, f.cars.size)
            assertEquals(item.id.rawValue, item.lengthCm, TraPlatformFitChecker.length(f))
            assertEquals(item.id.rawValue, item.lengthCm, f.declaredLengthM * Registry.centimetresPerMetre)
            val perSide = f.cars.sumOf { Registry.carType(it)?.doorsPerSide ?: 0 }
            assertEquals(item.id.rawValue, item.doors, perSide)
        }
        for (id in listOf(TraFormationID.EMU500_QUAD, TraFormationID.EMU800_COMMUTER, TraFormationID.EMU900_COMMUTER)) {
            for (typeID in formation(id).cars) {
                assertEquals(typeID, 3, Registry.carType(typeID)?.doorsPerSide)
            }
        }
        for (typeID in formation(TraFormationID.EMU3000_EXPRESS).cars) {
            assertEquals(typeID, 2, Registry.carType(typeID)?.doorsPerSide)
        }
        val emu3000 = formation(TraFormationID.EMU3000_EXPRESS)
        assertEquals(6, emu3000.businessCar)
        assertEquals(7, emu3000.accessibleCar)
        assertEquals(listOf(TraFormationID.EMU3000_EXPRESS), Registry.formations.filter { it.businessCar != 0 }.map { it.id })
    }

    @Test
    fun puyumaEndCarsAreMirrorImages() {
        val cars = formation(TraFormationID.PUYUMA_TILTING).cars
        val front = checkNotNull(Registry.carType(cars[0]))
        val rear = checkNotNull(Registry.carType(cars[7]))
        assertEquals(1, front.doorsPerSide)
        assertEquals(1, rear.doorsPerSide)
        assertEquals(front.lengthCm, rear.lengthCm)
        assertEquals(rear.doorOffsetsCm.reversed().map { rear.lengthCm - it }, front.doorOffsetsCm)
        for (typeID in cars.subList(1, 7)) {
            assertEquals(typeID, 2, Registry.carType(typeID)?.doorsPerSide)
        }
    }

    @Test
    fun powerCarsHaveNoPassengerDoorAndNoGuideSign() {
        val pp = formation(TraFormationID.PP_CHU_KUANG_12)
        assertEquals("e1000PowerCar", pp.cars.first())
        assertEquals("e1000PowerCar", pp.cars.last())
        val power = checkNotNull(Registry.carType("e1000PowerCar"))
        assertTrue(power.isLocomotive)
        assertEquals(0, power.doorsPerSide)
        assertEquals(TraDoorValueSource.PUBLIC_RAILWAY_FACT, power.source)
        for (type in Registry.carTypes) {
            if (!type.isLocomotive) {
                assertTrue(type.id, type.doorsPerSide > 0)
            }
        }
        val stop = TraPlatformFitChecker.check(formation = pp, platform = platform("ppLong300"), policy = TraStopPolicy.CENTERED)
        assertEquals(TraStopVerdict.ALL_DOORS_OPEN, stop.verdict)
        assertEquals(14, stop.cars.size)
        assertEquals(12, stop.passengerCars)
        assertEquals((2..13).toList(), stop.openCars)
        val signs = TraPlatformFitChecker.guideSigns(result = stop, formation = pp)
        assertEquals(24, signs.size)
        assertFalse(signs.any { it.car == 1 || it.car == 14 })
    }

    // MARK: - Platform fit and selective door operation

    @Test
    fun flushStopOpensEveryDoor() {
        val emu500 = formation(TraFormationID.EMU500_QUAD)
        val simple = platform("simple80")
        val flush = TraPlatformFitChecker.check(formation = emu500, platform = simple, policy = TraStopPolicy.HEAD_AT, headCm = 0L)
        assertEquals(TraStopVerdict.ALL_DOORS_OPEN, flush.verdict)
        assertEquals(0L, flush.frontOverhangCm)
        assertEquals(0L, flush.rearOverhangCm)
        assertEquals(12, flush.openDoors)
        val late = TraPlatformFitChecker.check(formation = emu500, platform = simple, policy = TraStopPolicy.HEAD_AT, headCm = 1L)
        assertEquals(1L, late.rearOverhangCm)
        assertEquals(TraStopVerdict.ALL_DOORS_OPEN, late.verdict)
        assertTrue(TraPlatformFitChecker.doorWithin(centre = 65L, width = 130L, low = 0L, high = 8_000L))
        assertFalse(TraPlatformFitChecker.doorWithin(centre = 64L, width = 130L, low = 0L, high = 8_000L))
    }

    @Test
    fun selectiveDoorOperationAllowsExactlyOneVehicleOfOverhang() {
        val emu3000 = formation(TraFormationID.EMU3000_EXPRESS)
        val small = platform("small200")
        val sdo = TraPlatformFitChecker.check(formation = emu3000, platform = small, policy = TraStopPolicy.CENTERED)
        assertEquals(TraStopVerdict.SELECTIVE_DOOR_OPERATION, sdo.verdict)
        assertEquals(listOf(1, 12), sdo.lockedCars)
        assertEquals((2..11).toList(), sdo.openCars)
        assertEquals(20, sdo.openDoors)
        assertEquals(2_000L, sdo.frontOverhangCm)
        assertEquals(TraBusinessCarState.ON, sdo.businessState)
        for (length in listOf(19_999L, 19_998L)) {
            val short = TraPlatformFitChecker.check(
                formation = emu3000,
                platform = small,
                platformLengthCm = length,
                policy = TraStopPolicy.CENTERED,
            )
            assertEquals("$length", TraStopVerdict.REJECTED, short.verdict)
            assertEquals("$length", listOf(TraRejectReason.OVERHANG), short.reasons)
            assertEquals("$length", 0, short.openDoors)
            assertEquals("$length", TraBusinessCarState.OFF, short.businessState)
        }
        val tooShort = TraPlatformFitChecker.check(
            formation = emu3000,
            platform = platform("commuter180"),
            policy = TraStopPolicy.CENTERED,
        )
        assertEquals(TraStopVerdict.REJECTED, tooShort.verdict)
        assertEquals(3_000L, tooShort.frontOverhangCm)
    }

    @Test
    fun puyumaOverhangsWithInnerSingleDoorsStillOpen() {
        val puyuma = formation(TraFormationID.PUYUMA_TILTING)
        val third = platform("thirdClass150")
        val stop = TraPlatformFitChecker.check(formation = puyuma, platform = third, policy = TraStopPolicy.CENTERED)
        assertEquals(TraStopVerdict.ALL_DOORS_OPEN, stop.verdict)
        assertEquals(600L, stop.frontOverhangCm)
        assertEquals(600L, stop.rearOverhangCm)
        val boundary = TraPlatformFitChecker.check(
            formation = puyuma,
            platform = third,
            platformLengthCm = 12_000L,
            policy = TraStopPolicy.CENTERED,
        )
        assertEquals(TraStopVerdict.SELECTIVE_DOOR_OPERATION, boundary.verdict)
        assertEquals(listOf(1, 8), boundary.lockedCars)
        assertEquals(2_100L, boundary.frontOverhangCm)
        assertEquals(TraAccessibleDoorState.LEVEL, boundary.accessibleState)
    }

    @Test
    fun centredHeadUsesFloorDivision() {
        assertEquals(-601L, TraPlatformFitChecker.floorDiv(-1_201L, 2L))
        assertEquals(600L, TraPlatformFitChecker.floorDiv(1_201L, 2L))
        assertEquals(-600L, TraPlatformFitChecker.floorDiv(-1_200L, 2L))
        assertEquals(2L, TraPlatformFitChecker.ceilDiv(61L, 60L))
        assertEquals(1L, TraPlatformFitChecker.ceilDiv(60L, 60L))
        val stop = TraPlatformFitChecker.check(
            formation = formation(TraFormationID.PUYUMA_TILTING),
            platform = platform("thirdClass150"),
            platformLengthCm = 14_999L,
            policy = TraStopPolicy.CENTERED,
        )
        assertEquals(-601L, stop.headCm)
        assertEquals(601L, stop.frontOverhangCm)
        assertEquals(600L, stop.rearOverhangCm)
    }

    // MARK: - Accessible and business cars

    @Test
    fun emu3000AtTheBigStationMarksCarSixAndCarSevenAtTheElevator() {
        val emu3000 = formation(TraFormationID.EMU3000_EXPRESS)
        val stop = TraPlatformFitChecker.check(
            formation = emu3000,
            platform = platform("bigStation260"),
            policy = TraStopPolicy.CENTERED,
        )
        assertEquals(TraStopVerdict.ALL_DOORS_OPEN, stop.verdict)
        assertEquals(1_000L, stop.headCm)
        assertEquals(TraBusinessCarState.ON, stop.businessState)
        assertEquals(TraAccessibleDoorState.RAMP, stop.accessibleState)
        assertEquals(13_150L, stop.accessibleDoorCentreCm)
        assertEquals(150L, stop.elevatorGapCm)
        val signs = TraPlatformFitChecker.guideSigns(result = stop, formation = emu3000)
        assertEquals(24, signs.size)
        assertEquals(listOf(6, 6), signs.filter { it.kind == TraGuideSignKind.BUSINESS }.map { it.car })
        assertEquals(listOf(13_150L), signs.filter { it.kind == TraGuideSignKind.ACCESSIBLE }.map { it.positionCm })
    }

    @Test
    fun accessibleCarOffThePlatformIsRejected() {
        val stop = TraPlatformFitChecker.check(
            formation = formation(TraFormationID.PP_CHU_KUANG_12),
            platform = platform("thirdClass150"),
            policy = TraStopPolicy.CENTERED,
        )
        assertEquals(TraStopVerdict.REJECTED, stop.verdict)
        assertEquals(listOf(TraRejectReason.OVERHANG, TraRejectReason.ACCESSIBLE_OFF), stop.reasons)
        assertEquals(TraAccessibleDoorState.OFF, stop.accessibleState)
        assertNull(stop.elevatorGapCm)
        assertEquals(emptyList<Int>(), stop.openCars)
    }

    // MARK: - Crowd and the car guide

    @Test
    fun carGuideShortensTheSlowestDoorAtTaipei() {
        val scenario = checkNotNull(Registry.scenario("S09"))
        val f = formation(scenario.formation)
        val p = platform(scenario.platform)
        val stop = TraPlatformFitChecker.check(formation = f, platform = p, policy = scenario.stopPolicy)
        val result = TraBoardingCrowdModel.evaluate(
            formation = f,
            platform = p,
            stop = stop,
            boarding = scenario.boardingPassengers,
            alighting = scenario.alightingPassengers,
        )
        val plain = checkNotNull(result.unguided)
        val guide = checkNotNull(result.guided)
        assertTrue(plain.bottleneckCar in 4..6)
        assertTrue(guide.bottleneckSec < plain.bottleneckSec)
        assertTrue(guide.overloadPermille < plain.overloadPermille)
        assertEquals(plain.dwellSec - guide.dwellSec, result.savedSec)
        assertEquals(maxOf(Registry.minimumDwellSec, plain.bottleneckSec + Registry.doorCycleSec), plain.dwellSec)
        assertEquals(30, plain.doors.size)
    }

    @Test
    fun guideNeverSlowsAnyCrowdScenario() {
        for (scenario in Registry.scenarios.filter { it.kind == TraDockingKind.CROWD }) {
            val f = formation(scenario.formation)
            val p = platform(scenario.platform)
            val stop = TraPlatformFitChecker.check(formation = f, platform = p, policy = scenario.stopPolicy)
            for (boarding in listOf(0L, 120L, scenario.boardingPassengers, 2_000L)) {
                val result = TraBoardingCrowdModel.evaluate(
                    formation = f,
                    platform = p,
                    stop = stop,
                    boarding = boarding,
                    alighting = scenario.alightingPassengers,
                )
                val plain = checkNotNull(result.unguided)
                val guide = checkNotNull(result.guided)
                assertTrue("${scenario.id} $boarding", guide.bottleneckSec <= plain.bottleneckSec)
                assertTrue("${scenario.id} $boarding", result.savedSec >= 0L)
                assertTrue("${scenario.id} $boarding", guide.dwellSec >= Registry.minimumDwellSec)
            }
        }
    }

    @Test
    fun businessShareBoardsOnlyCarSix() {
        val scenario = checkNotNull(Registry.scenario("S10"))
        val f = formation(scenario.formation)
        val p = platform(scenario.platform)
        val stop = TraPlatformFitChecker.check(formation = f, platform = p, policy = TraStopPolicy.CENTERED)
        val pass = TraBoardingCrowdModel.pass(
            formation = f,
            platform = p,
            stop = stop,
            boarding = 600L,
            alighting = 200L,
            concentration = Registry.unguidedConcentrationPermille,
        )
        val business = pass.doors.filter { it.car == 6 }
        assertEquals(2, business.size)
        val expected = 600L * Registry.businessSharePermille * 1_000_000L / 2L + 200L * Registry.loadScale / 24L
        assertEquals(listOf(expected, expected), business.map { it.loadNano })
        val total = pass.doors.sumOf { it.loadNano }
        assertTrue(total <= 800L * Registry.loadScale)
        assertTrue(total > 800L * Registry.loadScale - 1_000L)
    }

    @Test
    fun rejectedStopHasNoCrowd() {
        val f = formation(TraFormationID.PP_CHU_KUANG_12)
        val p = platform("thirdClass150")
        val stop = TraPlatformFitChecker.check(formation = f, platform = p, policy = TraStopPolicy.CENTERED)
        val result = TraBoardingCrowdModel.evaluate(
            formation = f,
            platform = p,
            stop = stop,
            boarding = 300L,
            alighting = 100L,
        )
        assertNull(result.unguided)
        assertNull(result.guided)
        assertEquals("crowd rejected(overhang,accessibleOff)", result.formatted)
        assertEquals(emptyList<TraPlatformGuideSign>(), TraPlatformFitChecker.guideSigns(result = stop, formation = f))
    }

    // MARK: - Registry

    @Test
    fun constantsCarryTheirSources() {
        assertEquals(
            listOf("permilleDenominator", "secondsPerMinute", "centimetresPerMetre", "loadScale", "maxOverhangVehicles"),
            Registry.constants.filter { it.source == TraDoorValueSource.EXACT_MATH }.map { it.name },
        )
        assertEquals(1L, Registry.maxOverhangVehicles)
        val defaults = Registry.constants.filter { it.source == TraDoorValueSource.GAME_DEFAULT }.map { it.name }.toSet()
        assertTrue(defaults.containsAll(listOf("wideDoorFlowPerMinute", "narrowDoorFlowPerMinute", "businessSharePermille")))
        assertTrue(Registry.guidedConcentrationPermille < Registry.unguidedConcentrationPermille)
        assertEquals(TraPlatformGrade.entries, Registry.grades.map { it.grade })
        for (p in Registry.platforms) {
            assertEquals(p.id, 1_000L, p.accessPoints.sumOf { it.sharePermille })
            assertTrue(p.id, p.rampStartCm < p.rampEndCm && p.rampEndCm <= p.effectiveLengthCm)
            val rule = checkNotNull(Registry.gradeRule(p.grade)) { p.id }
            assertTrue(p.id, p.effectiveLengthCm >= rule.minimumEffectiveLengthM * Registry.centimetresPerMetre)
        }
        assertEquals((1..12).map { "S" + it.toString().padStart(2, '0') }, Registry.scenarios.map { it.id })
    }

    @Test
    fun sixteenStandardCasesMatchTheRegistryAndThePythonAudit() {
        val results = TraDoorStandardCaseRunner.results()
        assertEquals(16, results.size)
        assertEquals((1..16).map { "C" + it.toString().padStart(2, '0') }, results.map { it.id })
        for (result in results) {
            assertEquals(result.id, result.expected, result.actual)
            assertEquals(result.id, pythonOutputs[result.id], result.actual)
        }
        assertEquals(emptyList<String>(), TraDoorStandardCaseRunner.mismatches())
        assertEquals("tra-carriage-door-platform-v1", TraPlatformFitChecker.FORMULA_VERSION)
    }

    @Test
    fun unknownScenarioAndLargePassengerCountsAreSafeInLong() {
        val unknown = TraDoorStandardCase(
            id = "CX",
            scenario = "S99",
            platformLengthOverrideCm = null,
            boardingOverride = null,
            expected = "",
        )
        assertEquals("unknownScenario(S99)", TraDoorStandardCaseRunner.output(unknown))
        // Boarding 5,000 exceeds 32-bit Int intermediate products by >2,000x; 64-bit Long handles it cleanly.
        val f = formation(TraFormationID.EMU900_COMMUTER)
        val p = platform("taipeiPeak240")
        val stop = TraPlatformFitChecker.check(formation = f, platform = p, policy = TraStopPolicy.CENTERED)
        val crowd = TraBoardingCrowdModel.evaluate(formation = f, platform = p, stop = stop, boarding = 5_000L, alighting = 1_500L)
        val plain = checkNotNull(crowd.unguided)
        val guide = checkNotNull(crowd.guided)
        assertTrue(plain.bottleneckSec > 0L)
        assertTrue(guide.bottleneckSec <= plain.bottleneckSec)
        assertTrue(plain.overloadPermille >= 1_000L)
    }

    // MARK: - Cross-platform zero-drift checks against original Swift sources, decision 1529 and audit tool

    private fun swiftText(path: String): String =
        StringsAndWiringTestSources.repositoryFile(path).readText().replace(Regex("//.*"), "")

    private val specSwift: String = swiftText("Sources/GamePresentation/TraCarriageDoorPlatformSpec.swift")
    private val engineSwift: String = swiftText("Sources/GamePresentation/TraCarriageDoorPlatformEngine.swift")
    private val testsSwift: String = swiftText("Tests/GamePresentationTests/TraCarriageDoorPlatformTests.swift")

    private fun swiftTypeBody(kind: String, name: String): String {
        val pattern = Regex("""^(?:public )?$kind $name\b[^{]*\{\n(.*?)^\}""", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.MULTILINE))
        return pattern.findAll(specSwift + "\n" + engineSwift).single().groupValues[1]
    }

    private fun swiftEnumBody(name: String): String = swiftTypeBody("enum", name)

    private fun swiftStaticArrayBody(swift: String, name: String): String {
        val pattern = Regex("""static let $name: \[[^\]]+\] = \[\n(.*?)\n {4}\]""", RegexOption.DOT_MATCHES_ALL)
        val match = checkNotNull(pattern.find(swift)) { "static let $name not found" }
        return match.groupValues[1]
    }

    /** Strips numeric underscores outside string literals and collapses whitespace for exact structural comparison. */
    private fun normalizeSwiftLiterals(text: String): String {
        val out = StringBuilder(text.length)
        var inString = false
        var escaped = false
        var i = 0
        while (i < text.length) {
            val ch = text[i]
            if (inString) {
                out.append(ch)
                if (escaped) {
                    escaped = false
                } else if (ch == '\\') {
                    escaped = true
                } else if (ch == '"') {
                    inString = false
                }
            } else if (ch == '"') {
                inString = true
                out.append(ch)
            } else if (ch == '_' && i > 0 && i + 1 < text.length && text[i - 1].isDigit() && text[i + 1].isDigit()) {
                // drop numeric separator underscore
            } else {
                out.append(ch)
            }
            i += 1
        }
        return out.toString()
            .replace(Regex("\\s+"), " ")
            .replace("( ", "(")
            .replace(" )", ")")
            .replace(", ]", "]")
            .replace(", )", ")")
            .replace("[ ", "[")
            .replace(" ]", "]")
            .trim()
            .removeSuffix(",")
    }

    private fun fnv1a64(text: String): String {
        var hash = 0xCBF2_9CE4_8422_2325uL
        for (byte in text.encodeToByteArray()) {
            hash = (hash xor byte.toUByte().toULong()) * 0x0000_0100_0000_01B3uL
        }
        return hash.toString(16).padStart(16, '0')
    }

    @Test
    fun everySwiftTestIsHere() {
        val swiftTests = Regex("""func test(\w+)\(\)""")
            .findAll(testsSwift)
            .map { it.groupValues[1].lowercase() }
            .toSet()
        assertEquals(16, swiftTests.size)
        val kotlinTests = javaClass.declaredMethods
            .filter { it.isAnnotationPresent(Test::class.java) }
            .map { it.name.lowercase() }
            .toSet()
        assertEquals(setOf("registryroundtripsthroughcodable"), swiftTests - kotlinTests)
    }

    @Test
    fun everySwiftEnumHasTheSameCasesInTheSameOrder() {
        val kotlinEnums = mapOf(
            "TraDoorValueSource" to TraDoorValueSource.entries.map { it.rawValue },
            "TraFormationID" to TraFormationID.entries.map { it.rawValue },
            "TraPlatformGrade" to TraPlatformGrade.entries.map { it.rawValue },
            "TraAccessKind" to TraAccessKind.entries.map { it.rawValue },
            "TraStopPolicy" to TraStopPolicy.entries.map { it.rawValue },
            "TraDockingKind" to TraDockingKind.entries.map { it.rawValue },
            "TraStopVerdict" to TraStopVerdict.entries.map { it.rawValue },
            "TraRejectReason" to TraRejectReason.entries.map { it.rawValue },
            "TraAccessibleDoorState" to TraAccessibleDoorState.entries.map { it.rawValue },
            "TraBusinessCarState" to TraBusinessCarState.entries.map { it.rawValue },
            "TraGuideSignKind" to TraGuideSignKind.entries.map { it.rawValue },
        )
        val declared = Regex("""(?m)^(?:public )?enum (\w+): String""").findAll(specSwift + "\n" + engineSwift)
            .map { it.groupValues[1] }
            .toList()
        assertEquals(declared, kotlinEnums.keys.toList())
        for ((name, rawValues) in kotlinEnums) {
            val swiftCases = Regex("""(?m)^ {4}case (\w+)$""").findAll(swiftEnumBody(name))
                .map { it.groupValues[1] }
                .toList()
            assertEquals(name, swiftCases, rawValues)
        }
    }

    @Test
    fun everySwiftStructHasTheSameFieldsInTheSameOrder() {
        val types = listOf(
            TraDoorConstant::class.java,
            TraCarType::class.java,
            TraFormation::class.java,
            TraPlatformGradeRule::class.java,
            TraAccessPoint::class.java,
            TraPlatform::class.java,
            TraDockingScenario::class.java,
            TraDoorStandardCase::class.java,
            TraPlacedCar::class.java,
            TraPlatformGuideSign::class.java,
            TraStopResult::class.java,
            TraDoorLoad::class.java,
            TraCrowdPass::class.java,
            TraCrowdResult::class.java,
            TraDoorCaseResult::class.java,
        )
        val declared = Regex("""(?m)^(?:public )?struct (\w+)""").findAll(specSwift + "\n" + engineSwift)
            .map { it.groupValues[1] }
            .toList()
        assertEquals(declared, types.map { it.simpleName })
        for (type in types) {
            val swiftFields = Regex("""(?m)^ {4}(?:public )?(?:let|var) (\w+): [^{\n]+$""")
                .findAll(swiftTypeBody("struct", type.simpleName))
                .map { it.groupValues[1] }
                .toList()
            val kotlinFields = type.declaredFields
                .filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }
                .map { it.name }
            assertEquals(type.simpleName, swiftFields, kotlinFields)
        }
    }

    @Test
    fun everySwiftConstantTableAndDisplayTextMatches() {
        assertTrue("static let decision = ${Registry.DECISION}" in specSwift)
        assertTrue("""static let specID = "${Registry.SPEC_ID}"""" in specSwift)
        assertTrue("""static let formulaVersion = "${TraPlatformFitChecker.FORMULA_VERSION}"""" in engineSwift)

        // 1. Constants (all 14 + convenience getters)
        val renderedConstants = Registry.constants.joinToString(", ") {
            """TraDoorConstant(name: "${it.name}", value: ${it.value}, unit: "${it.unit}", source: .${it.source.rawValue})"""
        }
        assertEquals(normalizeSwiftLiterals(swiftStaticArrayBody(specSwift, "constants")), renderedConstants)
        val accessors = mapOf(
            "permilleDenominator" to Registry.permilleDenominator,
            "secondsPerMinute" to Registry.secondsPerMinute,
            "centimetresPerMetre" to Registry.centimetresPerMetre,
            "loadScale" to Registry.loadScale,
            "maxOverhangVehicles" to Registry.maxOverhangVehicles,
            "wideDoorFlowPerMinute" to Registry.wideDoorFlowPerMinute,
            "narrowDoorFlowPerMinute" to Registry.narrowDoorFlowPerMinute,
            "wideDoorMinimumWidthCm" to Registry.wideDoorMinimumWidthCm,
            "nearCarsPerAccess" to Registry.nearCarsPerAccess,
            "unguidedConcentrationPermille" to Registry.unguidedConcentrationPermille,
            "guidedConcentrationPermille" to Registry.guidedConcentrationPermille,
            "businessSharePermille" to Registry.businessSharePermille,
            "doorCycleSec" to Registry.doorCycleSec,
            "minimumDwellSec" to Registry.minimumDwellSec,
        )
        assertEquals(Registry.constants.associate { it.name to it.value }, accessors)

        // 2. Car types (all 9, including zh-Hant displayName)
        val renderedCarTypes = Registry.carTypes.joinToString(", ") {
            val offsets = it.doorOffsetsCm.joinToString(", ", prefix = "[", postfix = "]")
            """TraCarType(id: "${it.id}", displayName: "${it.displayName}", lengthCm: ${it.lengthCm}, doorOffsetsCm: $offsets, doorWidthCm: ${it.doorWidthCm}, isLocomotive: ${it.isLocomotive}, source: .${it.source.rawValue})"""
        }
        assertEquals(normalizeSwiftLiterals(swiftStaticArrayBody(specSwift, "carTypes")), renderedCarTypes)

        // 3. Formations (all 6, including zh-Hant displayName)
        val renderedFormations = Registry.formations.joinToString(", ") {
            val cars = it.cars.joinToString(", ", prefix = "[", postfix = "]") { car -> "\"$car\"" }
            """TraFormation(id: .${it.id.rawValue}, displayName: "${it.displayName}", cars: $cars, declaredLengthM: ${it.declaredLengthM}, accessibleCar: ${it.accessibleCar}, accessibleDoorIndex: ${it.accessibleDoorIndex}, businessCar: ${it.businessCar}, compositionSource: .${it.compositionSource.rawValue}, layoutSource: .${it.layoutSource.rawValue})"""
        }
        assertEquals(normalizeSwiftLiterals(swiftStaticArrayBody(specSwift, "formations")), renderedFormations)

        // 4. Platform grades (all 5, including zh-Hant displayName)
        val renderedGrades = Registry.grades.joinToString(", ") {
            """TraPlatformGradeRule(grade: .${it.grade.rawValue}, displayName: "${it.displayName}", minimumEffectiveLengthM: ${it.minimumEffectiveLengthM}, source: .${it.source.rawValue})"""
        }
        assertEquals(normalizeSwiftLiterals(swiftStaticArrayBody(specSwift, "grades")), renderedGrades)

        // 5. Platforms (all 8 + every access point name and share)
        val renderedPlatforms = Registry.platforms.joinToString(", ") { p ->
            val points = p.accessPoints.joinToString(", ", prefix = "[", postfix = "]") { a ->
                """TraAccessPoint(name: "${a.name}", kind: .${a.kind.rawValue}, positionCm: ${a.positionCm}, sharePermille: ${a.sharePermille})"""
            }
            """TraPlatform(id: "${p.id}", name: "${p.name}", grade: .${p.grade.rawValue}, effectiveLengthCm: ${p.effectiveLengthCm}, rampStartCm: ${p.rampStartCm}, rampEndCm: ${p.rampEndCm}, accessPoints: $points, source: .${p.source.rawValue})"""
        }
        assertEquals(normalizeSwiftLiterals(swiftStaticArrayBody(specSwift, "platforms")), renderedPlatforms)

        // 6. Scenarios (all 12, including zh-Hant title)
        val renderedScenarios = Registry.scenarios.joinToString(", ") {
            """TraDockingScenario(id: "${it.id}", title: "${it.title}", kind: .${it.kind.rawValue}, formation: .${it.formation.rawValue}, platform: "${it.platform}", stopPolicy: .${it.stopPolicy.rawValue}, headCm: ${it.headCm}, boardingPassengers: ${it.boardingPassengers}, alightingPassengers: ${it.alightingPassengers})"""
        }
        assertEquals(normalizeSwiftLiterals(swiftStaticArrayBody(specSwift, "scenarios")), renderedScenarios)

        // 7. Standard cases (all 16 + pinned expected strings)
        val renderedCases = Registry.standardCases.joinToString(", ") {
            val length = it.platformLengthOverrideCm?.toString() ?: "nil"
            val boarding = it.boardingOverride?.toString() ?: "nil"
            """TraDoorStandardCase(id: "${it.id}", scenario: "${it.scenario}", platformLengthOverrideCm: $length, boardingOverride: $boarding, expected: "${it.expected}")"""
        }
        assertEquals(normalizeSwiftLiterals(swiftStaticArrayBody(specSwift, "standardCases")), renderedCases)
    }

    @Test
    fun decision1529AndAuditToolPinTheSameOutputs() {
        val doc = StringsAndWiringTestSources.repositoryFile("docs/decisions/1529.md").readText()
        assertTrue(doc.startsWith("### 1529. 台鐵區間快／EMU3000／普悠瑪／PP 推拉式編組車門對應"))
        val docTable = mutableMapOf<String, String>()
        for (line in doc.lines()) {
            if (!line.startsWith("| C")) continue
            val cells = line.trim().trim('|').split('|').map { it.trim().trim('`') }
            if (cells.size >= 5) {
                docTable[cells[0]] = cells[4]
            }
        }
        assertEquals(16, docTable.size)
        for (result in TraDoorStandardCaseRunner.results()) {
            assertEquals(result.id, docTable[result.id], result.actual)
        }

        val audit = StringsAndWiringTestSources.repositoryFile("tools/taiwan-rail/tra_carriage_door_platform_audit.py").readText()
        assertTrue("""FORMULA_VERSION = "${TraPlatformFitChecker.FORMULA_VERSION}"""" in audit)
        val formationsQuoted = Registry.formations.joinToString(", ") { "\"${it.id.rawValue}\"" }
        assertTrue("FORMATION_ORDER = [$formationsQuoted]" in audit)
        val gradesQuoted = Registry.grades.joinToString(", ") { "\"${it.grade.rawValue}\"" }
        assertTrue("GRADE_ORDER = [$gradesQuoted]" in audit)
        assertNotNull(Registry.carType("e1000PowerCar"))
    }

    /**
     * Full-source FNV-1a lock of the comment- and whitespace-stripped Swift files.
     * When iOS changes either file, this fails immediately so Android ports the
     * change and updates the lock together.
     */
    @Test
    fun swiftSourceFilesMatchPortedLock() {
        fun lock(code: String): String = fnv1a64(code.replace(Regex("\\s+"), ""))
        assertEquals(
            "TraCarriageDoorPlatformSpec.swift changed: port the change to Kotlin, then update this lock",
            "2cde5536d069082e",
            lock(specSwift),
        )
        assertEquals(
            "TraCarriageDoorPlatformEngine.swift changed: port the change to Kotlin, then update this lock",
            "33ef091e52dfb962",
            lock(engineSwift),
        )
    }
}

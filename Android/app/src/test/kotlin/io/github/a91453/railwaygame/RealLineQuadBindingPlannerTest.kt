package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import java.math.BigDecimal
import java.math.RoundingMode
import io.github.a91453.railwaygame.QuadBindingPlan as Plan
import io.github.a91453.railwaygame.QuadBindingPlanValidator.Issue as Issue

/**
 * Decision 2110: Android 1:1 port of iOS decision 1390
 * (`Tests/GamePresentationStandaloneTests/QuadBindingPlannerTests.swift`) plus
 * cross-platform drift-lock checks reading `RealLineQuadBindingPlanner.swift`,
 * `QuadTrackCoreTypes.swift`, `LineRuns.swift`, and `WorldCoordinate.swift`.
 */
class RealLineQuadBindingPlannerTest {
    private val tablePath = "tools/kansai-map/quad_jrwest_a.json"

    private fun tableJson(): String = StringsAndWiringTestSources.repositoryFile(tablePath).readText()

    private fun source(): QuadCorridorSource = QuadCorridorSource.decode(tableJson())

    private fun corridor(): Plan = QuadBindingPlanner.plan(source())

    @Suppress("UNCHECKED_CAST")
    private fun table(): Map<String, Any?> = StyleJson.parse(tableJson()) as Map<String, Any?>

    @Suppress("UNCHECKED_CAST")
    private fun objects(value: Any?): List<Map<String, Any?>> = value as List<Map<String, Any?>>

    private fun number(value: Any?): Double = when (value) {
        is StyleJsonNumber -> value.text.toDouble()
        is Number -> value.toDouble()
        else -> error("Expected number, got $value")
    }

    private fun intNumber(value: Any?): Int = when (value) {
        is StyleJsonNumber -> value.text.toInt()
        is Number -> value.toInt()
        else -> error("Expected int, got $value")
    }

    private fun station(plan: Plan, code: String): Plan.StationPlan =
        checkNotNull(plan.stations.firstOrNull { it.code == code }) { code }

    private fun roles(station: Plan.StationPlan): List<Plan.SlotRole> =
        station.slots.sortedBy { it.slotIndex }.map { it.role }

    private fun face(plan: Plan, id: String): Plan.FacePlan =
        checkNotNull(plan.faces.firstOrNull { it.faceID == id }) { id }

    private fun issues(plan: Plan): List<Issue> = QuadBindingPlanValidator.issues(plan)

    // The corridor (ported 1:1 from QuadBindingPlannerTests.swift)

    @Test
    fun plansTheKyotoKobeCorridor() {
        val plan = corridor()
        assertEquals(emptyList<Issue>(), issues(plan))
        QuadBindingPlanValidator.validate(plan)
        assertEquals("jrwest:A", plan.realLineID)
        assertEquals("quad-core-33-v1", plan.layoutVersion)
        assertEquals(Plan.Arrangement.DIRECTIONAL, plan.arrangement)
        assertEquals(Plan.ExpressSide.OUTER, plan.expressSide)
        assertEquals(listOf(Plan.SlotRole.ED, Plan.SlotRole.LD, Plan.SlotRole.LU, Plan.SlotRole.EU), plan.lineOrder)
        assertEquals(33, plan.stations.size)
        assertEquals(32, plan.segments.size)
        assertEquals(123, plan.faces.size)
        assertEquals("JR-A31", plan.stations.first().code)
        assertEquals("JR-A63", plan.stations.last().code)
        assertEquals(0L, plan.segments.first().corridorRange.startMillimetres)
        assertEquals(75_800_500L, plan.segments.last().corridorRange.endMillimetres)
        assertEquals(plan.stations.last().positionMillimetres, plan.segments.last().corridorRange.endMillimetres)
        for (segment in plan.segments) {
            assertEquals(segment.segmentID, 4, segment.slotCount)
            assertEquals(
                segment.segmentID,
                listOf(Plan.SlotRole.ED, Plan.SlotRole.LD, Plan.SlotRole.LU, Plan.SlotRole.EU),
                segment.slots.map { it.role },
            )
            assertEquals(segment.segmentID, listOf(0, 1, 2, 3), segment.slots.map { it.slotIndex })
            assertEquals(segment.segmentID, listOf(false, false, true, true), segment.slots.map { it.reversed })
            assertEquals(segment.segmentID, listOf("D", "D", "U", "U"), segment.slots.map { it.supportGroup })
            assertTrue(segment.segmentID, segment.slots.all { it.corridorRange == segment.corridorRange })
        }
        // Six-track stations twice, five-track twice, the rest four.
        assertEquals(listOf("JR-A38", "JR-A54"), plan.stations.filter { it.slotCount == 6 }.map { it.code })
        assertEquals(listOf("JR-A51", "JR-A63"), plan.stations.filter { it.slotCount == 5 }.map { it.code })
        assertEquals(29, plan.stations.count { it.slotCount == 4 })
    }

    @Test
    fun thePlanAgreesWithTheStationTable() {
        val plan = corridor()
        val rawTable = table()
        val stations = objects(rawTable["stations"])
        val sections = objects(rawTable["sections"])
        assertEquals(stations.size, plan.stations.size)
        assertEquals(sections.size, plan.segments.size)
        assertEquals(rawTable["orderedStopCodes"], plan.stations.map { it.code })
        assertEquals(rawTable["defaultSlotOrder"], plan.lineOrder.map { it.rawValue })

        var faceCount = 0
        for ((entry, planned) in stations.zip(plan.stations)) {
            val code = entry["code"] as String
            assertEquals(code, planned.code)
            assertEquals(code, entry["zh"], planned.stationName)
            assertEquals(code, entry["sectionCode"], planned.sectionCode)
            val kilometres = number(entry["dKm"])
            val expectedMm = BigDecimal(kilometres * 1_000_000.0).setScale(0, RoundingMode.HALF_UP).longValueExact()
            assertEquals(code, expectedMm, planned.positionMillimetres)
            @Suppress("UNCHECKED_CAST")
            val keys = entry["trackKeys"] as List<String>
            assertEquals(code, keys, roles(planned).map { it.rawValue })
            assertEquals(code, keys.size, planned.slotCount)
            for (rawFace in objects(entry["faces"])) {
                faceCount += 1
                val id = rawFace["faceID"] as String
                val plannedFace = face(plan, id)
                assertEquals(id, planned.stationName, plannedFace.stationName)
                val key = rawFace["trackKey"] as String
                assertEquals(id, keys.indexOf(key), plannedFace.slotIndex)
                assertEquals(id, rawFace["islandID"], plannedFace.islandID)
                assertEquals(id, intNumber(rawFace["maxCars"]), plannedFace.maxCars)
                assertEquals(id, rawFace["daytimeEnabled"], plannedFace.daytimeBoarding)
                val rule = rawFace["boardRule"] as String
                val expected = when (rule) {
                    "open" -> Plan.BoardRule.OPEN
                    "peak_only" -> Plan.BoardRule.PEAK_ONLY
                    else -> Plan.BoardRule.CLOSED
                }
                assertEquals(id, expected, plannedFace.boardRule)
            }
        }
        assertEquals(faceCount, plan.faces.size)
        assertEquals(plan.faces.size, plan.faces.map { it.faceID }.toSet().size)

        for ((entry, segment) in sections.zip(plan.segments)) {
            val from = entry["fromCode"] as String
            val to = entry["toCode"] as String
            assertEquals("$from/$to", segment.segmentID)
            assertEquals(from, segment.fromCode)
            assertEquals(to, segment.toCode)
            assertEquals(segment.segmentID, entry["corridorGroup"], segment.corridorGroup)
            assertEquals(segment.segmentID, entry["slotOrder"], segment.slots.map { it.role.rawValue })
            val kilometres = number(entry["lengthKm"])
            val expectedMm = BigDecimal(kilometres * 1_000_000.0).setScale(0, RoundingMode.HALF_UP).longValueExact()
            val range = segment.corridorRange
            assertEquals(segment.segmentID, expectedMm, range.endMillimetres - range.startMillimetres)
        }
    }

    @Test
    fun theRolesAgreeWithTheTable() {
        @Suppress("UNCHECKED_CAST")
        val rawRoles = table()["trackRoles"] as Map<String, Map<String, Any?>>
        assertEquals(Plan.SlotRole.entries.map { it.rawValue }.toSet(), rawRoles.keys)
        for ((key, entry) in rawRoles) {
            val role = checkNotNull(Plan.SlotRole.fromRaw(key)) { key }
            assertEquals(key, role.lane.rawValue, entry["lane"])
            assertEquals(key, role.up, entry["up"])
            assertEquals(key, if (role.up) "D" else "U", entry["direction"])
            val kind = entry["kind"] as String
            assertEquals(key, role.kind, QuadBindingPlanner.parseKind(kind))
        }
        // The lanes' names are GameCore's RunLane raw values.
        val lineRuns = swift("Sources/GameCore/Railway/LineRuns.swift")
        val runLaneBlock = Regex("""(?ms)^public enum RunLane: String[^{]*\{(.*?)^}""").find(lineRuns)!!.groupValues[1]
        val runLaneCases = Regex("""(?m)^\s*case (.+)$""").findAll(runLaneBlock)
            .flatMap { it.groupValues[1].split(",").map(String::trim) }
            .toList()
        assertEquals(runLaneCases, Plan.Lane.entries.map { it.rawValue })
    }

    @Test
    fun theLineOrdersAreQuadTrackOrders() {
        // Cross-check directly against Sources/Map3DTrackLayout/QuadTrackCoreTypes.swift.
        val coreTypes = swift("Sources/Map3DTrackLayout/QuadTrackCoreTypes.swift")
        assertTrue(coreTypes.contains("case .directional(.outer): return [forward, localForward, localReverse, reverse]"))
        assertTrue(coreTypes.contains("case .directional(.inner): return [localForward, forward, reverse, localReverse]"))
        assertTrue(coreTypes.contains("case .byLine(left: .express): return [forward, reverse, localForward, localReverse]"))
        assertTrue(coreTypes.contains("case .byLine(left: .local): return [localForward, localReverse, forward, reverse]"))

        fun tracks(roles: List<Plan.SlotRole>): List<Pair<Plan.Lane, Boolean>> = roles.map { it.lane to it.up }
        val forward = Plan.Lane.EXPRESS to true
        val reverse = Plan.Lane.EXPRESS to false
        val localForward = Plan.Lane.LOCAL to true
        val localReverse = Plan.Lane.LOCAL to false
        assertEquals(
            listOf(listOf(forward, localForward, localReverse, reverse)),
            Plan.SlotRole.lineOrders(Plan.Arrangement.DIRECTIONAL, Plan.ExpressSide.OUTER).map(::tracks),
        )
        assertEquals(
            listOf(listOf(localForward, forward, reverse, localReverse)),
            Plan.SlotRole.lineOrders(Plan.Arrangement.DIRECTIONAL, Plan.ExpressSide.INNER).map(::tracks),
        )
        assertEquals(
            listOf(
                listOf(forward, reverse, localForward, localReverse),
                listOf(localForward, localReverse, forward, reverse),
            ),
            Plan.SlotRole.lineOrders(Plan.Arrangement.BY_LINE, Plan.ExpressSide.OUTER).map(::tracks),
        )
        assertEquals(
            Plan.SlotRole.lineOrders(Plan.Arrangement.BY_LINE, Plan.ExpressSide.OUTER),
            Plan.SlotRole.lineOrders(Plan.Arrangement.BY_LINE, Plan.ExpressSide.INNER),
        )
    }

    @Test
    fun theSpecialStations() {
        val plan = corridor()
        // Takatsuki: four platforms, six tracks, a loop inside each way.
        val takatsuki = station(plan, "JR-A38")
        assertEquals("高槻", takatsuki.stationName)
        assertEquals(
            listOf(
                Plan.SlotRole.ED,
                Plan.SlotRole.LD_LOOP,
                Plan.SlotRole.LD,
                Plan.SlotRole.LU,
                Plan.SlotRole.LU_LOOP,
                Plan.SlotRole.EU,
            ),
            roles(takatsuki),
        )
        assertEquals(listOf(0, 1, 1, 2, 2, 3), takatsuki.slots.map { it.lineSlot })
        assertEquals(listOf("D", "D", "D", "U", "U", "U"), takatsuki.slots.map { it.supportGroup })
        assertFalse(takatsuki.slots.any { it.throughOnly })
        assertEquals(listOf(0, 1, 2, 3, 4, 5), plan.faces.filter { it.stationName == "高槻" }.map { it.slotIndex })

        // Ashiya: fast stopping branches leave the outer main tracks; outer main tracks have no face.
        val ashiya = station(plan, "JR-A54")
        assertEquals(
            listOf(
                Plan.SlotRole.ED,
                Plan.SlotRole.ED_STOP,
                Plan.SlotRole.LD,
                Plan.SlotRole.LU,
                Plan.SlotRole.EU_STOP,
                Plan.SlotRole.EU,
            ),
            roles(ashiya),
        )
        assertEquals(listOf(Plan.SlotRole.ED, Plan.SlotRole.EU), ashiya.slots.filter { it.throughOnly }.map { it.role })
        assertEquals(listOf(0, 0, 1, 2, 3, 3), ashiya.slots.map { it.lineSlot })
        val ashiyaFaces = plan.faces.filter { it.stationName == "蘆屋" }
        assertEquals(listOf(1, 2, 3, 4), ashiyaFaces.map { it.slotIndex })
        assertTrue(ashiyaFaces.all { it.boardRule == Plan.BoardRule.OPEN && it.maxCars == 12 })

        // Koshien-guchi: turnback to Osaka between stopping tracks, up outer face closed.
        val koshien = station(plan, "JR-A51")
        assertEquals(
            listOf(Plan.SlotRole.ED, Plan.SlotRole.LD, Plan.SlotRole.TURNBACK_U, Plan.SlotRole.LU, Plan.SlotRole.EU),
            roles(koshien),
        )
        assertEquals(2, koshien.slots[2].lineSlot)
        assertEquals(Plan.BoardRule.CLOSED, face(plan, "A51-EU").boardRule)
        assertNull(plan.faces.firstOrNull { it.faceID == "A51-ED" })

        // Kobe: five tracks, up loop face takes 8 cars.
        val kobe = station(plan, "JR-A63")
        assertEquals(
            listOf(Plan.SlotRole.ED, Plan.SlotRole.LD, Plan.SlotRole.LU, Plan.SlotRole.EU, Plan.SlotRole.EU_LOOP),
            roles(kobe),
        )
        assertEquals(8, face(plan, "A63-EU_LOOP").maxCars)
        assertEquals("S1", face(plan, "A63-EU_LOOP").islandID)

        // Outer faces: peak-only three, unverified Sumiyoshi & closed Motomachi, Sannomiya 15 cars.
        for (code in listOf("A41", "A52", "A58")) {
            for (side in listOf("ED", "EU")) {
                val outer = face(plan, "$code-$side")
                assertEquals(outer.faceID, Plan.BoardRule.PEAK_ONLY, outer.boardRule)
                assertFalse(outer.faceID, outer.daytimeBoarding)
            }
        }
        for (id in listOf("A57-ED", "A57-EU", "A62-ED", "A62-EU", "A48-ED", "A48-EU")) {
            val closed = face(plan, id)
            assertEquals(id, Plan.BoardRule.CLOSED, closed.boardRule)
            assertEquals(id, 0, closed.maxCars)
        }
        assertEquals(15, face(plan, "A61-ED").maxCars)
        assertEquals(15, face(plan, "A61-EU").maxCars)
        // A single-island station: outer tracks pass with no face.
        assertEquals(listOf(1, 2), plan.faces.filter { it.stationName == "桂川" }.map { it.slotIndex })
    }

    // Round trip and digest

    @Test
    fun theRoundTripKeepsThePlanAndItsDigest() {
        val plan = corridor()
        val fromSorted = Plan.decodedValidated(plan.encodeToJson(sortedKeys = true))
        val fromPlain = Plan.decodedValidated(plan.encodeToJson(sortedKeys = false))
        assertEquals(plan, fromSorted)
        assertEquals(plan, fromPlain)
        assertEquals(plan.planDigest, fromSorted.planDigest)
        assertEquals(plan.planDigest, fromPlain.planDigest)
        assertEquals(16, plan.planDigestHex.length)
        assertEquals("20bf3c3149909330", plan.planDigestHex)
    }

    @Test
    fun theDigestIsDeterministic() {
        val one = corridor()
        val two = corridor()
        assertEquals(one, two)
        assertEquals(one.planDigest, two.planDigest)
        val moved = one.copy(
            faces = one.faces.toMutableList().apply { this[0] = this[0].copy(maxCars = this[0].maxCars - 1) },
        )
        assertNotEquals(one.planDigest, moved.planDigest)
        val renamed = one.copy(
            segments = one.segments.toMutableList().apply {
                val seg = this[5]
                this[5] = seg.copy(
                    slots = seg.slots.toMutableList().apply { this[2] = this[2].copy(supportGroup = "X") },
                )
            },
        )
        assertNotEquals(one.planDigest, renamed.planDigest)
        val shifted = one.copy(
            stations = one.stations.toMutableList().apply {
                this[3] = this[3].copy(positionMillimetres = this[3].positionMillimetres + 1L)
            },
        )
        assertNotEquals(one.planDigest, shifted.planDigest)
    }

    @Test
    fun theDigestIsPinned() {
        val hasher = QuadPlanHasher()
        assertEquals(0xcbf2_9ce4_8422_2325uL, hasher.value)
        hasher.byte(0x61u)
        assertEquals(0xaf63_dc4c_8601_ec8cuL, hasher.value)
        val foobar = QuadPlanHasher()
        for (byte in "foobar".encodeToByteArray()) foobar.byte(byte.toUByte())
        assertEquals(0x8594_4171_f739_67e8uL, foobar.value)

        val plan = QuadBindingPlanner.plan(QuadCorridorSource.decode(twoStations))
        assertEquals(emptyList<Issue>(), issues(plan))
        assertEquals("c4825663a65318f1", plan.planDigestHex)
        assertEquals(0xc482_5663_a653_18f1uL, plan.planDigest)
    }

    private val twoStations = """
        {"realLineID":"test:Q","layoutVersion":"synthetic-1","arrangement":"directional","expressSide":"outer",
         "defaultSlotOrder":["ED","LD","LU","EU"],
         "trackRoles":{"ED":{"lane":"express","direction":"D","up":true,"kind":"main"},
                       "LD":{"lane":"local","direction":"D","up":true,"kind":"main"},
                       "LU":{"lane":"local","direction":"U","up":false,"kind":"main"},
                       "EU":{"lane":"express","direction":"U","up":false,"kind":"main"}},
         "orderedStopCodes":["Q-1","Q-2"],
         "stations":[
          {"code":"Q-1","zh":"甲","dKm":0.0,"sectionCode":"Q-II","trackKeys":["ED","LD","LU","EU"],
           "faces":[{"faceID":"Q1-LD","trackKey":"LD","islandID":"I1","boardRule":"open","daytimeEnabled":true,"maxCars":8},
                    {"faceID":"Q1-ED","trackKey":"ED","islandID":"I1","boardRule":"closed","daytimeEnabled":false,"maxCars":0}]},
          {"code":"Q-2","zh":"乙","dKm":1.2345,"sectionCode":"Q-I","trackKeys":["ED","LD","LU","EU"],
           "faces":[{"faceID":"Q2-LD","trackKey":"LD","islandID":"I1","boardRule":"open","daytimeEnabled":true,"maxCars":12},
                    {"faceID":"Q2-LU","trackKey":"LU","islandID":"I1","boardRule":"peak_only","daytimeEnabled":false,"maxCars":12}]}],
         "sections":[{"fromCode":"Q-1","toCode":"Q-2","lengthKm":1.2345,"arrangement":"directional","expressSide":"outer",
                      "slotOrder":["ED","LD","LU","EU"],"corridorGroup":"test"}]}
    """.trimIndent()

    @Test
    fun worldUnits() {
        val worldCoord = swift("Sources/GameCore/Geometry/WorldCoordinate.swift")
        val swiftUnits = Regex("""public static let unitsPerMetre: Int64 = (\d+)""").find(worldCoord)!!.groupValues[1].toLong()
        assertEquals(swiftUnits, Plan.UNITS_PER_METRE)
        assertEquals(64L, Plan.CorridorRange.worldUnits(1_000L))
        assertEquals(4_851_232L, Plan.CorridorRange.worldUnits(75_800_500L))
        assertEquals(38_067L, Plan.CorridorRange.worldUnits(594_800L))
        assertEquals(-1L, Plan.CorridorRange.worldUnits(-1L))
        assertEquals(-64L, Plan.CorridorRange.worldUnits(-1_000L))
        assertNull(Plan.CorridorRange.worldUnits(Long.MAX_VALUE))
        assertNull(Plan.CorridorRange.worldUnits(Long.MIN_VALUE))
        val plan = corridor()
        assertEquals(4_851_232L, plan.segments.last().corridorRange.endWorldUnits)
        assertEquals(0L, plan.segments.first().corridorRange.startWorldUnits)
    }

    // What the validator refuses

    private fun Plan.withSegment(index: Int, transform: (Plan.SegmentPlan) -> Plan.SegmentPlan): Plan =
        copy(segments = segments.mapIndexed { i, seg -> if (i == index) transform(seg) else seg })

    private fun Plan.withSegmentSlot(
        segIndex: Int,
        slotIndex: Int,
        transform: (Plan.SlotPlan) -> Plan.SlotPlan,
    ): Plan = withSegment(segIndex) { seg ->
        seg.copy(slots = seg.slots.mapIndexed { i, slot -> if (i == slotIndex) transform(slot) else slot })
    }

    private fun Plan.withStation(index: Int, transform: (Plan.StationPlan) -> Plan.StationPlan): Plan =
        copy(stations = stations.mapIndexed { i, st -> if (i == index) transform(st) else st })

    private fun Plan.withStationSlot(
        stIndex: Int,
        slotIndex: Int,
        transform: (Plan.StationSlotPlan) -> Plan.StationSlotPlan,
    ): Plan = withStation(stIndex) { st ->
        st.copy(slots = st.slots.mapIndexed { i, slot -> if (i == slotIndex) transform(slot) else slot })
    }

    private fun Plan.withFace(faceID: String, transform: (Plan.FacePlan) -> Plan.FacePlan): Plan {
        val idx = faces.indexOfFirst { it.faceID == faceID }
        assertTrue(faceID, idx >= 0)
        return copy(faces = faces.mapIndexed { i, f -> if (i == idx) transform(f) else f })
    }

    @Test
    fun refusesASlotOutsideItsStretch() {
        val plan = corridor().withSegmentSlot(0, 3) { it.copy(slotIndex = 4) }
        assertTrue(Issue.SlotOutOfRange(owner = "JR-A31/JR-A32", slot = 4) in issues(plan))
        val negative = corridor().withSegmentSlot(1, 0) { it.copy(slotIndex = -1) }
        assertTrue(Issue.SlotOutOfRange(owner = "JR-A32/JR-A33", slot = -1) in issues(negative))
        val station = corridor().withStationSlot(7, 5) { it.copy(slotIndex = 6) }
        assertTrue(Issue.SlotOutOfRange(owner = "JR-A38", slot = 6) in issues(station))
        val declared = corridor().withSegment(2) { it.copy(slotCount = 3) }
        assertTrue(Issue.SlotCountMismatch(owner = "JR-A33/JR-A34", declared = 3, actual = 4) in issues(declared))
    }

    @Test
    fun refusesADuplicateSlot() {
        val plan = corridor().withSegmentSlot(4, 3) { it.copy(slotIndex = 2) }
        assertTrue(Issue.DuplicateSlot(owner = "JR-A35/JR-A36", slot = 2) in issues(plan))
        val base = corridor()
        val segment = base.copy(segments = base.segments.mapIndexed { i, seg -> if (i == 6) base.segments[5] else seg })
        assertTrue(Issue.DuplicateSegment("JR-A36/JR-A37") in issues(segment))
        val role = corridor().withSegmentSlot(8, 3) { it.copy(role = Plan.SlotRole.ED) }
        assertTrue(Issue.DuplicateRole(owner = "JR-A39/JR-A40", role = Plan.SlotRole.ED) in issues(role))
    }

    @Test
    fun refusesAnInvertedOrEmptyRange() {
        val plan = corridor().withSegment(10) { seg ->
            val r = seg.corridorRange
            seg.copy(corridorRange = Plan.CorridorRange(r.endMillimetres, r.startMillimetres))
        }
        assertTrue(Issue.InvertedRange(owner = "JR-A41/JR-A42", slot = null) in issues(plan))
        val slot = corridor().withSegmentSlot(11, 1) { s ->
            val own = s.corridorRange
            s.copy(corridorRange = Plan.CorridorRange(own.endMillimetres, own.startMillimetres))
        }
        assertTrue(Issue.InvertedRange(owner = "JR-A42/JR-A43", slot = 1) in issues(slot))
        val empty = corridor().withSegmentSlot(12, 2) { s ->
            val point = s.corridorRange.startMillimetres
            s.copy(corridorRange = Plan.CorridorRange(point, point))
        }
        assertTrue(Issue.EmptyRange(owner = "JR-A43/JR-A44", slot = 2) in issues(empty))
        val beyond = corridor().withSegmentSlot(13, 0) { s ->
            s.copy(corridorRange = s.corridorRange.copy(endMillimetres = s.corridorRange.endMillimetres + 1L))
        }
        assertTrue(Issue.RangeOutsideSegment(owner = "JR-A44/JR-A45", slot = 0) in issues(beyond))
        val gap = corridor().withSegment(14) { seg ->
            seg.copy(corridorRange = seg.corridorRange.copy(startMillimetres = seg.corridorRange.startMillimetres + 1L))
        }
        val found = issues(gap)
        assertTrue(Issue.SegmentOffStation("JR-A45/JR-A46") in found)
        assertTrue(Issue.SegmentsNotContiguous("JR-A45/JR-A46") in found)
    }

    @Test
    fun refusesAFaceOfNoStationOrTrack() {
        val plan = corridor().withFace("A47-ED") { it.copy(stationName = "梅田") }
        assertTrue(Issue.UnknownStation(face = "A47-ED", station = "梅田") in issues(plan))
        val slot = corridor().withFace("A31-EU") { it.copy(slotIndex = 4) }
        assertTrue(Issue.FaceSlotOutOfRange(face = "A31-EU", slot = 4) in issues(slot))
        val base = corridor()
        val twice = base.copy(faces = base.faces + base.faces[0])
        val found = issues(twice)
        assertTrue(Issue.DuplicateFace("A31-ED") in found)
        assertTrue(Issue.SlotHasTwoFaces(station = "京都", slot = 0) in found)
        // Ashiya's outer main tracks pass with no face.
        val through = corridor().withFace("A54-ED_STOP") { it.copy(slotIndex = 0) }
        assertTrue(Issue.FaceOnThroughOnlySlot("A54-ED_STOP") in issues(through))
        // An island stands between two neighbouring tracks.
        val island = corridor().withFace("A50-LU") { it.copy(islandID = "I1") }
        assertTrue(Issue.IslandOverfull(station = "立花", island = "I1") in issues(island))
        val apart = corridor()
            .withFace("A50-EU") { it.copy(islandID = "I1") }
            .withFace("A50-ED") { it.copy(islandID = "I9") }
        assertTrue(Issue.IslandNotBetweenNeighbours(station = "立花", island = "I1") in issues(apart))
    }

    @Test
    fun refusesAClosedFaceThatBoards() {
        val plan = corridor().withFace("A62-ED") { it.copy(daytimeBoarding = true) }
        assertTrue(Issue.ClosedFaceBoards("A62-ED") in issues(plan))
        val cars = corridor().withFace("A57-EU") { it.copy(maxCars = 12) }
        assertTrue(Issue.ClosedFaceBoards("A57-EU") in issues(cars))
        val peak = corridor().withFace("A41-ED") { it.copy(daytimeBoarding = true) }
        assertTrue(Issue.PeakOnlyFaceBoardsAllDay("A41-ED") in issues(peak))
        val open = corridor().withFace("A47-LD") { it.copy(daytimeBoarding = false) }
        assertTrue(Issue.OpenFaceNotBoarding("A47-LD") in issues(open))
        val long = corridor().withFace("A61-ED") { it.copy(maxCars = 17) }
        assertTrue(Issue.CarsOutOfRange(face = "A61-ED", cars = 17) in issues(long))
    }

    @Test
    fun refusesGroupsSharingASide() {
        val base = source()
        val byLine = base.copy(
            arrangement = "byLine",
            sections = base.sections.map { it.copy(arrangement = "byLine") },
        )
        val crossed = QuadBindingPlanner.plan(byLine)
        val found = issues(crossed)
        assertTrue(Issue.LineOrder in found)
        assertTrue(Issue.SlotOrder("JR-A31/JR-A32") in found)
        assertTrue(Issue.CrossGroupSameSide(owner = "JR-A31/JR-A32", first = "E", second = "L") in found)
        assertTrue(Issue.CrossGroupSameSide(owner = "JR-A38", first = "E", second = "L") in found)

        // By line with the lines side by side, it is sound.
        val sideBySide = byLine.copy(
            defaultSlotOrder = listOf("ED", "EU", "LD", "LU"),
            sections = byLine.sections.map { it.copy(slotOrder = listOf("ED", "EU", "LD", "LU")) },
        )
        val segments = QuadBindingPlanner.plan(sideBySide).segments
        assertTrue(segments.all { it.slots.map { s -> s.supportGroup } == listOf("E", "E", "L", "L") })
        for (segment in segments) {
            val alone = Plan(
                realLineID = "test",
                layoutVersion = "test",
                arrangement = Plan.Arrangement.BY_LINE,
                expressSide = Plan.ExpressSide.OUTER,
                lineOrder = listOf(Plan.SlotRole.ED, Plan.SlotRole.EU, Plan.SlotRole.LD, Plan.SlotRole.LU),
                segments = listOf(segment),
                stations = emptyList(),
                faces = emptyList(),
            )
            assertEquals(segment.segmentID, listOf(Issue.SegmentOffStation(segment.segmentID)), issues(alone))
        }

        // A slot labelled into the other group.
        val label = corridor().withSegmentSlot(20, 0) { it.copy(supportGroup = "U") }
        val labelled = issues(label)
        assertTrue(Issue.SupportGroupMismatch(owner = "JR-A51/JR-A52", slot = 0) in labelled)
        assertTrue(Issue.CrossGroupSameSide(owner = "JR-A51/JR-A52", first = "D", second = "U") in labelled)
        val way = corridor().withSegmentSlot(21, 0) { it.copy(reversed = true) }
        assertTrue(Issue.ReversedMismatch(owner = "JR-A52/JR-A53", slot = 0) in issues(way))
    }

    @Test
    fun refusesAStationThatContradictsTheLine() {
        val plan = corridor().withStationSlot(23, 0) { it.copy(throughOnly = false) }
        assertTrue(Issue.ThroughOnlyMismatch(owner = "JR-A54", slot = 0) in issues(plan))
        val line = corridor().withStationSlot(32, 4) { it.copy(lineSlot = 2) }
        assertTrue(Issue.LineSlotMismatch(owner = "JR-A63", slot = 4) in issues(line))
        val order = corridor().withStation(1) { it.copy(positionMillimetres = 0L) }
        assertTrue(Issue.StationsOutOfOrder("西大路") in issues(order))
        // Duplicate station name and code.
        val base = corridor()
        val dup = base.copy(stations = base.stations + base.stations[0])
        assertTrue(Issue.DuplicateStation("京都") in issues(dup))
        // Station main order contradiction.
        val swapMains = corridor().withStation(0) { st ->
            st.copy(
                slots = listOf(
                    st.slots[1].copy(slotIndex = 0),
                    st.slots[0].copy(slotIndex = 1),
                    st.slots[2],
                    st.slots[3],
                ),
            )
        }
        assertTrue(Issue.StationMainOrder("JR-A31") in issues(swapMains))
    }

    @Test
    fun decodingRefusesAnUnsoundPlan() {
        val plan = corridor().withSegmentSlot(0, 0) { it.copy(slotIndex = 9) }
        val json = plan.encodeToJson()
        val failure = runCatching { Plan.decodedValidated(json) }.exceptionOrNull() as? QuadBindingPlanValidator.Failure
        assertEquals(true, failure?.issues?.contains(Issue.SlotOutOfRange(owner = "JR-A31/JR-A32", slot = 9)))
    }

    @Test
    fun thePlannerRefusesAnUnsoundTable() {
        fun assertFails(expected: QuadBindingPlanner.Failure, src: QuadCorridorSource) {
            val thrown = runCatching { QuadBindingPlanner.plan(src) }.exceptionOrNull()
            assertEquals(expected, thrown)
        }

        val base = source()
        assertFails(
            QuadBindingPlanner.Failure.UnknownTrackKey(owner = "JR-A33", key = "XX"),
            base.copy(
                stations = base.stations.mapIndexed { i, st ->
                    if (i == 2) st.copy(trackKeys = listOf("XX") + st.trackKeys.drop(1)) else st
                },
            ),
        )
        assertFails(
            QuadBindingPlanner.Failure.SectionChain(5),
            base.copy(
                sections = base.sections.mapIndexed { i, s -> if (i == 5) s.copy(toCode = "JR-A40") else s },
            ),
        )
        assertFails(
            QuadBindingPlanner.Failure.SectionLength(6),
            base.copy(
                sections = base.sections.mapIndexed { i, s ->
                    if (i == 6) s.copy(lengthKm = s.lengthKm + 0.0001) else s
                },
            ),
        )
        assertFails(
            QuadBindingPlanner.Failure.UnknownBoardRule(face = "A31-ED", rule = "sometimes"),
            base.copy(
                stations = base.stations.mapIndexed { i, st ->
                    if (i == 0) {
                        st.copy(faces = listOf(st.faces[0].copy(boardRule = "sometimes")) + st.faces.drop(1))
                    } else {
                        st
                    }
                },
            ),
        )
        assertFails(
            QuadBindingPlanner.Failure.FaceTrackMissing("A33-LD"),
            base.copy(
                stations = base.stations.mapIndexed { i, st ->
                    if (i == 2) {
                        st.copy(faces = listOf(st.faces[0].copy(trackKey = "ED_STOP")) + st.faces.drop(1))
                    } else {
                        st
                    }
                },
            ),
        )
        assertFails(
            QuadBindingPlanner.Failure.RoleDisagrees("ED"),
            base.copy(
                trackRoles = base.trackRoles.toMutableMap().apply {
                    this["ED"] = this.getValue("ED").copy(up = false)
                },
            ),
        )
        assertFails(
            QuadBindingPlanner.Failure.InvalidDistance("JR-A35"),
            base.copy(
                stations = base.stations.mapIndexed { i, st -> if (i == 4) st.copy(dKm = -1.0) else st },
            ),
        )
        assertFails(QuadBindingPlanner.Failure.UnknownArrangement("weird"), base.copy(arrangement = "weird"))
        assertFails(QuadBindingPlanner.Failure.UnknownExpressSide("middle"), base.copy(expressSide = "middle"))
        assertFails(
            QuadBindingPlanner.Failure.LineOrderNotMains,
            base.copy(defaultSlotOrder = listOf("ED", "LD", "LU", "ED_STOP")),
        )
        assertFails(
            QuadBindingPlanner.Failure.StationOrder,
            base.copy(orderedStopCodes = base.orderedStopCodes.reversed()),
        )
        assertFails(
            QuadBindingPlanner.Failure.SectionChain(base.sections.size - 1),
            base.copy(sections = base.sections.dropLast(1)),
        )
        // Rounding and bounds on kilometres -> millimetres.
        assertNull(QuadBindingPlanner.millimetres(Double.NaN))
        assertNull(QuadBindingPlanner.millimetres(Double.POSITIVE_INFINITY))
        assertNull(QuadBindingPlanner.millimetres(-0.0001))
        assertNull(QuadBindingPlanner.millimetres(100_000.0))
        assertEquals(0L, QuadBindingPlanner.millimetres(0.0))
        assertEquals(1_234_500L, QuadBindingPlanner.millimetres(1.2345))
        // Strictly below 0.5 mm (nextDown(0.5e-6) * 1e6 < 0.5) rounds to 0; exact 0.5e-6 rounds to 1.
        assertEquals(0L, QuadBindingPlanner.millimetres(Math.nextDown(0.5e-6)))
        assertEquals(1L, QuadBindingPlanner.millimetres(0.5e-6))
    }

    // Cross-platform zero-drift Swift source parity and hash lock checks

    private fun swift(path: String): String =
        StringsAndWiringTestSources.repositoryFile(path).readText().replace(Regex("//.*"), "")

    private val plannerSwift = swift("Sources/GamePresentation/RealLineQuadBindingPlanner.swift")

    private fun kotlinName(swiftName: String): String =
        swiftName.replace(Regex("(?<=[a-z0-9])(?=[A-Z])"), "_").uppercase()

    private fun fnv1a64(text: String): String {
        var hash = 0xcbf2_9ce4_8422_2325uL
        for (byte in text.encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 0x0000_0100_0000_01b3uL
        return hash.toString(16).padStart(16, '0')
    }

    @Test
    fun everySwiftTestIsHere() {
        val swiftTests = Regex("""func test(\w+)\(\)""")
            .findAll(swift("Tests/GamePresentationStandaloneTests/QuadBindingPlannerTests.swift"))
            .map { it.groupValues[1].replaceFirstChar(Char::lowercase) }
            .toSet()
        assertEquals(18, swiftTests.size)
        val here = javaClass.declaredMethods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }.toSet()
        assertEquals(emptySet<String>(), swiftTests - here)
    }

    @Test
    fun everySwiftConstantEnumAndStructMatchesSource() {
        // Constants in QuadBindingPlan.
        val formatVersion = Regex("""static let formatVersion = (\d+)""").find(plannerSwift)!!.groupValues[1].toInt()
        val unitsPerMetre = Regex("""static let unitsPerMetre: Int64 = (\d+)""").find(plannerSwift)!!.groupValues[1].toLong()
        val maximumCars = Regex("""static let maximumCars = (\d+)""").find(plannerSwift)!!.groupValues[1].toInt()
        assertEquals(formatVersion, Plan.FORMAT_VERSION)
        assertEquals(unitsPerMetre, Plan.UNITS_PER_METRE)
        assertEquals(maximumCars, Plan.MAXIMUM_CARS)

        // FNV-1a constants in QuadPlanHasher.
        val basis = Regex("""var value: UInt64 = 0x([0-9a-f_]+)""").find(plannerSwift)!!.groupValues[1].replace("_", "").toULong(16)
        val prime = Regex("""static let prime: UInt64 = 0x([0-9a-f_]+)""").find(plannerSwift)!!.groupValues[1].replace("_", "").toULong(16)
        assertEquals(basis, QuadPlanHasher.OFFSET_BASIS)
        assertEquals(prime, QuadPlanHasher.PRIME)

        // Nested enums of QuadBindingPlan: exact raw values and order.
        val planBody = Regex("""(?ms)^struct QuadBindingPlan:[^{]*\{(.*?)^}""").find(plannerSwift)!!.groupValues[1]
        val expectedEnums = mapOf(
            "Lane" to Plan.Lane.entries.map { it.rawValue },
            "Arrangement" to Plan.Arrangement.entries.map { it.rawValue },
            "ExpressSide" to Plan.ExpressSide.entries.map { it.rawValue },
            "SlotKind" to Plan.SlotKind.entries.map { it.rawValue },
            "SlotRole" to Plan.SlotRole.entries.map { it.rawValue },
            "BoardRule" to Plan.BoardRule.entries.map { it.rawValue },
        )
        for ((enumName, kotlinRaws) in expectedEnums) {
            val block = Regex("""(?ms)^ {4}enum $enumName: String[^{]*\{(.*?)^ {4}}""").find(planBody)!!.groupValues[1]
            val swiftRaws = Regex("""(?m)^ {8}case (.+)$""").findAll(block)
                .flatMap { it.groupValues[1].split(", ") }
                .map { token ->
                    val eq = Regex("""= "([^"]+)"""").find(token)
                    eq?.groupValues?.get(1) ?: token.trim()
                }
                .toList()
            assertEquals(enumName, swiftRaws, kotlinRaws)
        }

        // Planner Failure cases (count & names) via JVM declaredClasses (no kotlin-reflect dependency).
        val plannerBody = Regex("""(?ms)^enum QuadBindingPlanner \{.*?^ {4}enum Failure:[^{]*\{(.*?)^ {4}}""").find(plannerSwift)!!.groupValues[1]
        val swiftFailures = Regex("""(?m)^ {8}case (\w+)""").findAll(plannerBody).map { it.groupValues[1] }.toList()
        val kotlinFailures = QuadBindingPlanner.Failure::class.java.declaredClasses
            .filter { !it.isSynthetic && QuadBindingPlanner.Failure::class.java.isAssignableFrom(it) }
            .map { it.simpleName.replaceFirstChar(Char::lowercase) }
            .toSet()
        assertEquals(12, swiftFailures.size)
        assertEquals(swiftFailures.toSet(), kotlinFailures)

        // Validator Issue cases (count & names).
        val issueBody = Regex("""(?ms)^enum QuadBindingPlanValidator \{.*?^ {4}enum Issue:[^{]*\{(.*?)^ {8}var description:""").find(plannerSwift)!!.groupValues[1]
        val swiftIssues = Regex("""(?m)^ {8}case (\w+)""").findAll(issueBody).map { it.groupValues[1] }.toList()
        val kotlinIssues = Issue::class.java.declaredClasses
            .filter { !it.isSynthetic && Issue::class.java.isAssignableFrom(it) }
            .map { it.simpleName.replaceFirstChar(Char::lowercase) }
            .toSet()
        assertEquals(31, swiftIssues.size)
        assertEquals(swiftIssues.toSet(), kotlinIssues)

        // Check Kotlin stored fields of nested structs match Swift order.
        fun kotlinFields(clazz: Class<*>): List<String> = clazz.declaredFields
            .filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }
            .map { it.name }

        val nestedStructs = listOf(
            Plan.CorridorRange::class.java,
            Plan.SlotPlan::class.java,
            Plan.SegmentPlan::class.java,
            Plan.StationSlotPlan::class.java,
            Plan.StationPlan::class.java,
            Plan.FacePlan::class.java,
        )
        for (structClass in nestedStructs) {
            val block = Regex("""(?ms)^ {4}struct ${structClass.simpleName}:[^{]*\{(.*?)^ {4}}""").find(planBody)!!.groupValues[1]
            val swiftFields = Regex("""(?m)^ {8}var (\w+): [^{\n]+$""").findAll(block).map { it.groupValues[1] }.toList()
            assertEquals(structClass.simpleName, swiftFields, kotlinFields(structClass))
        }
        val planTopFields = Regex("""(?m)^ {4}var (\w+): [^{\n]+$""").findAll(planBody).map { it.groupValues[1] }.toList()
        assertEquals("QuadBindingPlan", planTopFields, kotlinFields(Plan::class.java))

        // Issue description spot checks against Swift.
        assertEquals("the main tracks do not stand in an order their arrangement allows", Issue.LineOrder.description)
        assertEquals("JR-A31/JR-A32 slot 0 ends before it starts", Issue.InvertedRange("JR-A31/JR-A32", 0).description)
        assertEquals("JR-A31/JR-A32 ends before it starts", Issue.InvertedRange("JR-A31/JR-A32", null).description)
        assertEquals("JR-A31/JR-A32 slot 2 has no length", Issue.EmptyRange("JR-A31/JR-A32", 2).description)
        assertEquals("JR-A31/JR-A32 has no length", Issue.EmptyRange("JR-A31/JR-A32", null).description)
        assertEquals("JR-A38: groups E and L share a side", Issue.CrossGroupSameSide("JR-A38", "E", "L").description)
        assertEquals(kotlinName("stoppingBranch"), Plan.SlotKind.STOPPING_BRANCH.name)
    }

    @Test
    fun theSwiftSourceHashLockMatches() {
        val compact = plannerSwift.replace(Regex("\\s+"), "")
        assertEquals(
            "RealLineQuadBindingPlanner.swift changed: port changes to Kotlin first, then update this lock",
            "d82c4cae4c53f1a6",
            fnv1a64(compact),
        )
    }
}

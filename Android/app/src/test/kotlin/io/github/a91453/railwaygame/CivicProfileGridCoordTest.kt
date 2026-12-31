package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2148: the four engines against what GameCore's own, unmodified
 * `CivicRiders.swift`, `TrackProfile.swift`, `TrackEdgeGrid.swift` and
 * `WorldCoordinate.swift` answered when the same cases ran through them on
 * 2026-12-25 (Swift 6.4.4).
 *
 * The random geometry cases are made from the same seed on both sides; every
 * answer is written down line by line, and the FNV-1a of the whole text is
 * compared with Swift's. The riders' worlds were built by GameCore (towns,
 * stations, lines, demand, holidays, typhoons, buildings); what
 * `addCivicFlows` and `civicRiders(at:)` read from each, and what they
 * answered, are kept below as [CIVIC_WORLDS].
 */
class CivicProfileGridCoordTest {
    /** SplitMix64, the generator the Swift side used. */
    private class Rng(seed: Long) {
        private var state = seed.toULong()

        fun next(): ULong {
            state += 0x9E3779B97F4A7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58476D1CE4E5B9uL
            z = (z xor (z shr 27)) * 0x94D049BB133111EBuL
            return z xor (z shr 31)
        }

        fun below(n: Long): Long = (next() % n.toULong()).toLong()

        fun range(lo: Long, hi: Long): Long = lo + (next() % ((hi - lo).toULong() + 1uL)).toLong()
    }

    private fun fnv(lines: List<String>): String = fnvOf(lines.joinToString("") { it + "\n" })

    private fun assertSwifts(name: String, count: Int, digest: String, lines: List<String>) {
        assertEquals("$name: lines", count, lines.size)
        assertEquals("$name: digest", digest, fnv(lines))
    }

    // MARK: WorldCoordinate

    @Test
    fun theWorldCoordinatesAreSwifts() {
        val rng = Rng(2148_01)
        val limit = WorldCoordinate.LIMIT
        val lines = mutableListOf<String>()
        repeat(4_000) {
            val mag = listOf(100L, 70_000L, limit, limit + 3)[rng.below(4).toInt()]
            val c = WorldCoordinate(rng.range(-mag, mag), rng.range(-mag, mag), rng.range(-mag, mag))
            val qmag = listOf(100L, 70_000L, limit)[rng.below(3).toInt()]
            val q = CatalogPlanPoint(rng.range(-qmag, qmag), rng.range(-qmag, qmag))
            val plan = c.plan
            val vec = if (WorldCoordPlanPoints.isWithinLimits(plan)) WorldCoordPlanPoints.vector(plan, q).let { "${it.dx},${it.dy}" } else "-"
            val vmag = listOf(100L, 70_000L, 1L shl 29)[rng.below(3).toInt()]
            var v1 = WorldCoordPlanVector(rng.range(-vmag, vmag), rng.range(-vmag, vmag))
            val v2 = when (rng.below(4)) {
                0L -> WorldCoordPlanVector(rng.range(-vmag, vmag), rng.range(-vmag, vmag))
                1L -> {
                    val e = maxOf(1L, (Math.abs(v1.dx) + Math.abs(v1.dy)) / 12)
                    val dx = -v1.dx + rng.range(-e, e)
                    WorldCoordPlanVector(dx, -v1.dy + rng.range(-e, e))
                }
                2L -> {
                    val m = rng.range(1, 1L shl 20)
                    val near = m + rng.range(-1, 1)
                    val s = near * (if (rng.below(2) == 0L) 1 else -1)
                    v1 = WorldCoordPlanVector(16 * m, 0)
                    if (rng.below(2) == 0L) WorldCoordPlanVector(-16 * m, s) else WorldCoordPlanVector(s, -16 * m)
                }
                else -> WorldCoordPlanVector(0, 0)
            }
            lines += "${c.x},${c.y},${c.z} ${c.isWithinLimits} ${WorldCoordPlanPoints.isWithinLimits(plan)} $vec | ${v1.dx},${v1.dy} ${v2.dx},${v2.dy} " +
                "${v1.dot(v2)} ${v1.cross(v2)} ${v1.length} ${v2.length} ${v1.isOpposite(v2)} ${v2.isOpposite(v1)} " +
                "${v1.reversed.dx},${v1.reversed.dy} ${v2.isZero}"
        }
        assertEquals(
            "13,65,-60 true true 518393213,-358373155 | 8101040,0 -506316,-8101040 -4101686168640 -65626849081600 8101040 8116847 false false -8101040,0 false",
            lines[0],
        )
        assertSwifts("world", 4_000, "ecc67edc62f2ba50", lines)
    }

    @Test
    fun aVectorIsOppositeToWithinOneInSixteen() {
        val east = WorldCoordPlanVector(16, 0)
        assertTrue(east.isOpposite(WorldCoordPlanVector(-16, 1)))
        assertTrue(east.isOpposite(WorldCoordPlanVector(-16, -1)))
        assertFalse(east.isOpposite(WorldCoordPlanVector(-16, 2)))
        assertFalse("square on", east.isOpposite(WorldCoordPlanVector(0, -16)))
        assertFalse("the same way", east.isOpposite(east))
        assertFalse("no way at all", east.isOpposite(WorldCoordPlanVector(0, 0)))
        assertEquals(5L, WorldCoordPlanVector(3, 4).length)
        assertEquals("√2 rounds to 1", 1L, WorldCoordPlanVector(1, 1).length)
        assertEquals("√13 rounds to 4", 4L, WorldCoordPlanVector(3, 2).length)
        assertEquals(WorldCoordPlanVector(-3, 4), WorldCoordPlanVector(3, -4).reversed)
        assertEquals(64L, WorldCoordinate.UNITS_PER_METRE)
        assertTrue(WorldCoordinate(WorldCoordinate.LIMIT, -WorldCoordinate.LIMIT, 0).isWithinLimits)
        assertFalse(WorldCoordinate(0, 0, WorldCoordinate.LIMIT + 1).isWithinLimits)
        assertEquals(CatalogPlanPoint(7, -8), WorldCoordinate(7, -8, 99).plan)
        assertEquals(0L, WorldCoordinate(1, 2).z)
        // Swift traps where a product overflows; Kotlin throws.
        assertThrows(ArithmeticException::class.java) { WorldCoordPlanVector(Long.MAX_VALUE, 0).dot(WorldCoordPlanVector(2, 0)) }
        assertThrows(IllegalArgumentException::class.java) { WorldCoordFixedPoint.squareRoot(-1) }
        assertEquals(6L, WorldCoordFixedPoint.greatestCommonDivisor(-12, 18))
        assertEquals(0L, WorldCoordFixedPoint.greatestCommonDivisor(0, 0))
    }

    private inline fun decoded(read: () -> String): String = try {
        "ok ${read()}"
    } catch (_: MultiRegionDecodingException) {
        "error"
    }

    /**
     * Swift's answers, case by case. `1.0` and `1e3` Swift's `JSONDecoder`
     * reads as whole numbers; the package's JSON reader refuses any fraction
     * or exponent (GameCore never writes one), so those cases are refused here.
     */
    @Test
    fun theJsonIsSwifts() {
        val refusedHere = setOf("""{"x":1.0,"y":2,"z":3}""", """{"x":1e3,"y":2,"z":3}""", """{"x":1.0,"y":2}""", """{"startTransition":1.0,"endTransition":0}""")
        fun check(cases: Map<String, String>, read: (String) -> String) {
            for ((text, swift) in cases) {
                val found = decoded { read(text) }
                if (text in refusedHere) {
                    assertTrue("Swift read $text", swift.startsWith("ok"))
                    assertEquals(text, "error", found)
                } else {
                    assertEquals(text, swift, found)
                }
            }
        }
        check(SWIFT_COORDINATE_JSON) { WorldCoordinate.fromJson(it).let { c -> "${c.x},${c.y},${c.z}" } }
        check(SWIFT_PLAN_JSON) { WorldCoordPlanPoints.fromJson(it).let { p -> "${p.x},${p.y}" } }
        check(SWIFT_PROFILE_JSON) { TrackProfile.fromJson(it).let { p -> "${p.startTransition},${p.endTransition}" } }
        check(SWIFT_STRUCTURE_JSON) { TrackProfileStructure.fromJson(it).rawValue }
        assertEquals("""{"x":-5,"y":536870912,"z":7}""", MultiRegionJson.encode(WorldCoordinate(-5, 536_870_912, 7)))
        assertEquals("""{"x":12,"y":-34}""", MultiRegionJson.encode(WorldCoordPlanPoints.toJson(CatalogPlanPoint(12, -34))))
        assertEquals("""{"endTransition":0,"startTransition":2048}""", MultiRegionJson.encode(TrackProfile(startTransition = 2_048)))
        assertEquals(""""surface" "elevated" "bridge" "tunnel" "automatic"""", TrackProfileStructure.entries.joinToString(" ") { MultiRegionJson.encode(it) })
        for (point in listOf(WorldCoordinate(-5, 536_870_912, 7), WorldCoordinate(0, 0))) {
            assertEquals(point, WorldCoordinate.fromJson(MultiRegionJson.encode(point)))
        }
    }

    // MARK: TrackProfile

    @Test
    fun theGradesAndStructuresAreSwifts() {
        val rng = Rng(2148_02)
        fun rise(): Long = when (rng.below(5)) {
            0L -> 0
            1L -> rng.range(-1_000, 1_000)
            2L -> rng.range(-(1L shl 62), 1L shl 62)
            3L -> if (rng.below(2) == 0L) Long.MAX_VALUE else Long.MIN_VALUE + 1
            else -> {
                val a = rng.range(-1_000_000, 1_000_000)
                a * rng.range(1, 1_000)
            }
        }
        fun run(): Long = when (rng.below(4)) {
            0L -> rng.range(1, 1_000)
            1L -> rng.range(1, 1L shl 40)
            2L -> rng.range(1, Long.MAX_VALUE - 1)
            else -> rng.range(1, 1_000) * 1_000
        }
        val lines = mutableListOf<String>()
        repeat(3_000) {
            val r = rise()
            val n = run()
            val g = TrackProfileGrade(r, n)
            val g2 = when (rng.below(3)) {
                0L -> {
                    val r2 = rise()
                    TrackProfileGrade(r2, run())
                }
                1L -> g.reversed
                else -> TrackProfileGrade(g.rise, g.run)
            }
            lines += "$r/$n -> ${g.rise}/${g.run} rev ${g.reversed.rise}/${g.reversed.run} | ${g2.rise}/${g2.run} " +
                "${g.isNoSteeper(g2)} ${g2.isNoSteeper(g)} ${g.isNoSteeper(TrackProfile.MAXIMUM_GRADE)} " +
                "${g.isNoSteeper(TrackProfile.maximumGrade(mountain = true))} ${g == g2}"
        }
        assertSwifts("grade", 3_000, "0c3cbc482b1a47e4", lines)

        val heights = mutableListOf(Long.MIN_VALUE, -129, -128, -127, -1, 0, 1, 127, 128, 129, Long.MAX_VALUE)
        repeat(200) { heights += rng.range(-1_000, 1_000) }
        val allows = heights.map { h -> "$h " + TrackProfileStructure.entries.joinToString("") { if (it.allows(h)) "1" else "0" } }
        assertSwifts("allows", 211, "218ffe4949d31cee", allows)

        assertEquals("surface:1 elevated:3 bridge:4 tunnel:5 automatic:1", TrackProfileStructure.entries.joinToString(" ") { "${it.rawValue}:${it.costFactor}" })
        assertEquals(
            "512,512,512,512,512,512 512,512,512,512,512,512 512,512,512,512,512,512 512,512,512,512,512,512 512,512,512,512,512,512 512,512,512,512,512,384",
            TrackProfileSectionKind.entries.joinToString(" ") { a ->
                TrackProfileSectionKind.entries.joinToString(",") { b -> "${TrackProfileStructure.requiredClearance(a, b)}" }
            },
        )
        assertEquals(
            "512,512,512,512,512 512,512,512,512,512 512,512,512,512,512 512,512,512,384,512 512,512,512,512,512",
            TrackProfileStructure.entries.joinToString(" ") { a ->
                TrackProfileStructure.entries.joinToString(",") { b -> "${TrackProfileStructure.requiredClearance(a, b)}" }
            },
        )
        fun text(g: TrackProfileGrade) = "${g.rise}/${g.run}"
        assertEquals(
            "512 512 384 128 1/25 7/100 1/40 0/1 0,0",
            "${TrackProfileStructure.CLEARANCE} ${TrackProfileStructure.OVERHEAD_CLEARANCE} ${TrackProfileStructure.COMPACT_CLEARANCE} " +
                "${TrackProfileStructure.EMBANKMENT} ${text(TrackProfile.MAXIMUM_GRADE)} ${text(TrackProfile.MAXIMUM_MOUNTAIN_GRADE)} " +
                "${text(TrackProfile.MAXIMUM_TURNOUT_GRADE)} ${text(TrackProfileGrade.LEVEL)} " +
                "${TrackProfile.UNIFORM.startTransition},${TrackProfile.UNIFORM.endTransition}",
        )
        assertEquals("level up down transition", TrackProfileSegment.Kind.entries.joinToString(" ") { it.rawValue })
        assertEquals("surface embankment cutting viaduct bridge tunnel", TrackProfileSectionKind.entries.joinToString(" ") { it.rawValue })
    }

    @Test
    fun aGradeNeedsAPositiveRunAndIsKeptReduced() {
        assertThrows(IllegalArgumentException::class.java) { TrackProfileGrade(1, 0) }
        assertThrows(IllegalArgumentException::class.java) { TrackProfileGrade(1, -5) }
        assertThrows(IllegalArgumentException::class.java) { TrackProfileGrade(Long.MIN_VALUE, 1) }
        assertEquals(TrackProfileGrade(-1, 25), TrackProfileGrade(-40, 1_000))
        assertEquals(TrackProfileGrade(0, 1), TrackProfileGrade(0, 77))
        assertEquals(TrackProfileGrade(1, 25).hashCode(), TrackProfileGrade(40, 1_000).hashCode())
        assertTrue(TrackProfileGrade(-40, 1_000).isNoSteeper(TrackProfile.MAXIMUM_GRADE))
        assertFalse(TrackProfileGrade(41, 1_000).isNoSteeper(TrackProfile.MAXIMUM_GRADE))
        assertTrue(TrackProfileGrade(62, 1_000).isNoSteeper(TrackProfile.maximumGrade(mountain = true)))
        assertFalse(TrackProfileGrade(Long.MAX_VALUE, 1).isNoSteeper(TrackProfileGrade(Long.MAX_VALUE - 1, 1)))
        assertTrue(TrackProfileGrade(Long.MAX_VALUE - 1, 1).isNoSteeper(TrackProfileGrade(-Long.MAX_VALUE, 1)))
        assertTrue(TrackProfileStructure.SURFACE.allows(-128) && !TrackProfileStructure.SURFACE.allows(129))
        assertTrue(TrackProfileStructure.TUNNEL.allows(0) && !TrackProfileStructure.TUNNEL.allows(1))
        assertTrue(TrackProfileStructure.ELEVATED.allows(0) && !TrackProfileStructure.BRIDGE.allows(-1))
    }

    // MARK: TrackEdgeGrid

    @Test
    fun theGridFindsWhatSwiftsFinds() {
        val rng = Rng(2148_03)
        val limit = WorldCoordinate.LIMIT
        val lines = mutableListOf<String>()
        var wideQueries = 0
        var emptyQueries = 0
        for (sequence in 0 until 60) {
            val radius = listOf(200_000L, 2_000_000L, limit - (1L shl 23))[rng.below(3).toInt()]
            fun box(): TrackEdgeGridBox {
                val cx = rng.range(-radius, radius)
                val cy = rng.range(-radius, radius)
                val half = when (rng.below(5)) {
                    0L -> 2_000L
                    1L -> 20_000L
                    2L -> 70_000L
                    3L -> 1L shl 22
                    else -> 600L
                }
                val w = rng.range(0, half)
                val h = rng.range(0, half)
                return TrackEdgeGridBox(CatalogPlanPoint(cx - w, cy - h), CatalogPlanPoint(cx + w, cy + h))
            }
            val grid = TrackEdgeGrid()
            val live = mutableListOf<Pair<Long, TrackEdgeGridBox>>()
            var next = 1L
            repeat(120) {
                when (rng.below(10)) {
                    in 0L..4L -> {
                        val b = box()
                        grid.insert(next, b)
                        live += next to b
                        next += 1 + rng.below(3)
                    }
                    in 5L..6L -> if (live.isNotEmpty()) {
                        val (id, b) = live.removeAt(rng.below(live.size.toLong()).toInt())
                        grid.remove(id, b)
                    }
                    else -> {
                        val b = box()
                        val any = rng.range(0, 40_000)
                        val margin = listOf(0L, 512L, 16_384L, any)[rng.below(4).toInt()]
                        val found = grid.edgesNear(b, margin)
                        if (found.isEmpty()) emptyQueries += 1
                        if (b.maximum.x - b.minimum.x > 1L shl 20) wideQueries += 1
                        lines += "$sequence " + found.joinToString(",")
                    }
                }
            }
        }
        assertEquals("wide and empty queries", listOf(389, 179), listOf(wideQueries, emptyQueries))
        assertSwifts("grid", 2_121, "beac211bfd202e10", lines)
    }

    @Test
    fun theGridKeepsWideEdgesApartAndCopiesWhole() {
        fun box(x0: Long, y0: Long, x1: Long, y1: Long) = TrackEdgeGridBox(CatalogPlanPoint(x0, y0), CatalogPlanPoint(x1, y1))
        val grid = TrackEdgeGrid()
        grid.insert(3, box(0, 0, 100, 100))
        grid.insert(1, box(20_000, 0, 20_100, 100))
        // 9 by 9 squares: more than 64, so near everything.
        grid.insert(2, box(0, 0, 8 * 16_384, 8 * 16_384))
        assertEquals(listOf(2L, 3L), grid.edgesNear(box(10, 10, 20, 20), 0))
        assertEquals("16,384 units wider reaches the next square", listOf(1L, 2L, 3L), grid.edgesNear(box(10, 10, 20, 20), 16_384))
        assertEquals(listOf(2L), grid.edgesNear(box(-100_000, -100_000, -90_000, -90_000), 0))
        val copy = grid.copy()
        copy.remove(2, box(0, 0, 8 * 16_384, 8 * 16_384))
        copy.remove(3, box(0, 0, 100, 100))
        assertEquals(emptyList<Long>(), copy.edgesNear(box(10, 10, 20, 20), 0))
        assertEquals("the original keeps its edges", listOf(2L, 3L), grid.edgesNear(box(10, 10, 20, 20), 0))
        assertEquals("two grids are always the same, as in Swift", grid, copy)
        assertEquals(grid.hashCode(), copy.hashCode())
        assertNotEquals(grid, Any())
        assertEquals(64L, TrackEdgeGrid.MOST_SQUARES)
        assertEquals(14L, TrackEdgeGrid.SIDE_SHIFT)
        assertEquals(-1L, TrackEdgeGridCover(box(-1, -1, -1, -1)).columns.first)
        assertThrows(IllegalArgumentException::class.java) { TrackEdgeGridCover(box(0, 0, 0, 0), -16_385) }
    }

    @Test
    fun theEdgesEndingAtNodesAreSwifts() {
        // Swift's `NETWORK` line: each node with the edges of its ends.
        val nodeEnds = mapOf(1L to listOf(1L), 2L to listOf(1L, 2L, 3L), 3L to listOf(2L), 4L to listOf(3L, 4L), 5L to listOf(4L), 6L to emptyList())
        val swift = listOf(
            listOf(1L, 999L) to setOf(1L),
            listOf(2L) to setOf(1L, 2L, 3L),
            listOf(2L, 4L) to setOf(1L, 2L, 3L, 4L),
            listOf(6L) to emptySet(),
            listOf(3L, 5L, 1L) to setOf(1L, 2L, 4L),
            emptyList<Long>() to emptySet(),
            listOf(1L, 6L) to setOf(1L),
        )
        for ((nodes, edges) in swift) assertEquals("$nodes", edges, TrackEdgeGridEngine.edgesEndingAt(nodeEnds, nodes))
    }

    // MARK: CivicRiders

    private object NoVenues : CivicRiderVenues {
        override fun profile(kind: CivicRiderBuildingKind): CivicRiderProfile = SWIFT_VENUE_PROFILES.getValue(kind)
        override fun ridersExpected(kind: CivicRiderBuildingKind, point: CatalogPlanPoint, day: Long): Long = 0
    }

    private fun world(
        buildings: List<CivicRiderBuilding> = emptyList(),
        candidates: List<CivicRiderCandidate> = emptyList(),
        points: Map<Long, CatalogPlanPoint> = emptyMap(),
        trips: Map<Long, Long> = emptyMap(),
        serving: (CatalogPlanPoint) -> Long? = { null },
        typhoon: (Long, CatalogPlanPoint) -> Boolean = { _, _ -> false },
        holiday: (Long) -> Boolean = { false },
        venues: CivicRiderVenues = NoVenues,
    ) = CivicRiderWorld(buildings, candidates, points, trips, serving, typhoon, holiday, venues)

    @Test
    fun theKindsProfilesAndRulesAreSwifts() {
        assertEquals(SWIFT_KINDS, CivicRiderBuildingKind.entries.joinToString(" ") { "${it.rawValue}:${if (it.bringsRiders) 1 else 0}${if (it.isVenue) 1 else 0}" })
        fun text(p: CivicRiderProfile) = "${p.reach} ${p.residentsPerRider} ${p.outbound.joinToString(",")} ${p.back.joinToString(",")}"
        for ((kind, line) in SWIFT_PROFILES) assertEquals(kind.rawValue, line, text(CivicRidersEngine.riderProfile(kind, NoVenues)))
        assertEquals(SWIFT_PROFILES.keys.toList(), CivicRiderBuildingKind.entries.filter { it.bringsRiders })
        assertEquals(
            "500 300 40 768000 1600000 500 200 7...8 51200",
            "${CivicRiderRules.SCHOOL_STUDENTS} ${CivicRiderRules.HOSPITAL_VISITORS} ${CivicRiderRules.RESIDENTS_PER_STUDENT} " +
                "${CivicRiderRules.SCHOOL_REACH} ${CivicRiderRules.HOSPITAL_REACH} ${CivicRiderRules.HOSPITAL_SATURDAY} " +
                "${CivicRiderRules.HOSPITAL_DAY_OFF} ${CivicRiderRules.SUMMER_MONTHS.first}...${CivicRiderRules.SUMMER_MONTHS.last} ${CivicRiderRules.SHARING_REACH}",
        )
        assertEquals(CivicRiderBuildingKind.SPORTS_ARENA, CivicRiderBuildingKind.fromJson(JsonValue.Text("sportsArena")))
        assertThrows(MultiRegionDecodingException::class.java) { CivicRiderBuildingKind.fromJson(JsonValue.Text("stadium")) }
    }

    @Test
    fun theSharesAreSwifts() {
        val rng = Rng(2148_04)
        val lines = mutableListOf<String>()
        repeat(2_000) {
            val cls = rng.below(3).toInt()
            val n = rng.range(0, 8).toInt()
            val weights = List(n) { rng.range(0, listOf(3L, 100L, 1_000_000L)[cls]) }
            val total = rng.range(0, listOf(10L, 1_000L, 1_000_000_000L)[rng.below(3).toInt()])
            lines += "$total ${weights.joinToString(",")} -> ${CivicRidersEngine.apportion(total, weights).joinToString(",")}"
        }
        assertEquals("780  -> ", lines[0])
        assertSwifts("apportion", 2_000, "078dc72f86504844", lines)
        // 250 home from school over 1 : 1 : 4 : 3 : 1 : 1; the largest remainders, then the earlier, take the four left.
        assertEquals(listOf(23L, 23L, 91L, 68L, 23L, 22L), CivicRidersEngine.apportion(250, listOf(1, 1, 4, 3, 1, 1)))
        assertEquals(listOf(0L, 0L), CivicRidersEngine.apportion(9, listOf(0, 0)))
    }

    private fun days(ranges: String): Set<Long> = ranges.split(",").filter { it.isNotEmpty() }.flatMap { part ->
        val cut = part.indexOf('-', startIndex = 1)
        if (cut < 0) listOf(part.toLong()) else (part.substring(0, cut).toLong()..part.substring(cut + 1).toLong()).toList()
    }.toSet()

    /** Each day's students and patients on a world with Taiwan's holidays and typhoons, as Swift counted them. */
    @Test
    fun eachDaysStudentsAndPatientsAreSwifts() {
        val holidays = days(SWIFT_HOLIDAYS)
        val typhoons = days(SWIFT_TYPHOONS)
        assertTrue(holidays.containsAll(listOf(-9L, 0L, 45L, 1498L)) && typhoons.contains(969L))
        val site = CatalogPlanPoint(524_288, 524_288)
        val world = world(typhoon = { day, point -> point == site && day in typhoons }, holiday = { it in holidays })
        val lines = (-30L until 1_500L).map { day ->
            "$day ${CivicRidersEngine.civicRidersExpected(world, CivicRiderBuildingKind.SCHOOL, site, day)} " +
                "${CivicRidersEngine.civicRidersExpected(world, CivicRiderBuildingKind.HOSPITAL, site, day)}"
        }
        assertSwifts("expected", 1_530, "85106aa523ee3a08", lines)
    }

    @Test
    fun theRulesOfEachDayByHand() {
        val site = CatalogPlanPoint(31_000, 26_768)
        val plain = world()
        fun expected(kind: CivicRiderBuildingKind, day: Long, w: CivicRiderWorld = plain) = CivicRidersEngine.civicRidersExpected(w, kind, site, day)
        // Day 0 is a Monday of the first month (CivicRidersTests).
        assertEquals(listOf(500L, 500L, 0L, 0L, 0L, 500L), listOf(0L, 4L, 5L, 6L, 182L, 245L).map { expected(CivicRiderBuildingKind.SCHOOL, it) })
        assertEquals(listOf(300L, 150L, 60L, 300L), listOf(0L, 5L, 6L, 182L).map { expected(CivicRiderBuildingKind.HOSPITAL, it) })
        val holiday = world(holiday = { it == 2L })
        assertEquals(0L, expected(CivicRiderBuildingKind.SCHOOL, 2, holiday))
        assertEquals(60L, expected(CivicRiderBuildingKind.HOSPITAL, 2, holiday))
        val venue = object : CivicRiderVenues by NoVenues {
            override fun ridersExpected(kind: CivicRiderBuildingKind, point: CatalogPlanPoint, day: Long): Long = 777
        }
        val storm = world(typhoon = { _, _ -> true }, venues = venue)
        for (kind in CivicRiderBuildingKind.entries) assertEquals("a typhoon shuts ${kind.rawValue}", 0L, expected(kind, 0, storm))
        assertEquals("a venue's own", 777L, expected(CivicRiderBuildingKind.THEATRE, 0, world(venues = venue)))
    }

    @Test
    fun aSchoolBringsStudentsInTheMorningAndHomeInTheAfternoon() {
        // CivicRidersTests' world: Home's 10,000 trips a day, Foot draws none, no city.
        val home = 1L
        val foot = 2L
        val site = CatalogPlanPoint(31_000, 26_768)
        val points = mapOf(home to CatalogPlanPoint(10_000, 32_768), foot to CatalogPlanPoint(30_000, 32_768))
        fun at(vararg buildings: CivicRiderBuilding) = world(
            buildings.toList(), listOf(CivicRiderCandidate(home, 0), CivicRiderCandidate(foot, 0)), points, mapOf(home to 10_000L, foot to 0L),
            serving = { foot },
        )
        val all: (Long, Long) -> Boolean = { _, _ -> true }
        val school = CivicRiderBuilding(1, CivicRiderBuildingKind.SCHOOL, site)
        assertEquals(emptyList<CivicRiders>(), CivicRidersEngine.civicRiders(at(), foot, 0, all))
        assertEquals(listOf(CivicRiders(CivicRiderBuildingKind.SCHOOL, 250)), CivicRidersEngine.civicRiders(at(school), foot, 0, all))
        val flows = CivicRiderFlows()
        assertEquals(mapOf(1L to 250L), CivicRidersEngine.addCivicFlows(at(school), 0, flows, all))
        assertEquals(listOf(50L, 175L, 25L), flows.hours(home, foot).subList(6, 9))
        assertEquals(91L, flows.hours(foot, home)[16])
        assertEquals(250L, flows.hours(foot, home).sum())
        val hospital = CivicRiderBuilding(2, CivicRiderBuildingKind.HOSPITAL, CatalogPlanPoint(26_000, 26_768))
        assertEquals(
            listOf(CivicRiders(CivicRiderBuildingKind.SCHOOL, 250), CivicRiders(CivicRiderBuildingKind.HOSPITAL, 125)),
            CivicRidersEngine.civicRiders(at(hospital, school), foot, 0, all),
        )
        // Two schools within 800 m share; one way only rides there.
        val twin = CivicRiderBuilding(3, CivicRiderBuildingKind.SCHOOL, CatalogPlanPoint(31_000, 26_000))
        val oneWay = CivicRiderFlows()
        assertEquals(mapOf(1L to 125L, 3L to 125L), CivicRidersEngine.addCivicFlows(at(school, twin), 0, oneWay) { from, _ -> from == home })
        assertEquals(250L, oneWay.hours(home, foot).sum())
        // Exactly 800 m apart still share; a unit further does not.
        val edge = CivicRiderBuilding(4, CivicRiderBuildingKind.SCHOOL, CatalogPlanPoint(31_000 + 51_200, 26_768))
        val beyond = CivicRiderBuilding(4, CivicRiderBuildingKind.SCHOOL, CatalogPlanPoint(31_000 + 51_201, 26_768))
        assertEquals(mapOf(1L to 125L, 4L to 125L), CivicRidersEngine.addCivicFlows(at(school, edge), 0, CivicRiderFlows(), all))
        assertEquals(mapOf(1L to 250L, 4L to 250L), CivicRidersEngine.addCivicFlows(at(school, beyond), 0, CivicRiderFlows(), all))
        assertEquals(emptyList<Long>(), oneWay.hours(foot, home))
        assertEquals(listOf(1L, 2L), CivicRidersEngine.civicRiderBuildings(at(school, CivicRiderBuilding(9, CivicRiderBuildingKind.PARK, site), hospital)))
        assertTrue(CivicRiderFlows().isEmpty)
    }

    private class SwiftWorld(val index: Int) {
        val candidates = mutableListOf<CivicRiderCandidate>()
        val points = LinkedHashMap<Long, CatalogPlanPoint>()
        val trips = LinkedHashMap<Long, Long>()
        val buildings = mutableListOf<CivicRiderBuilding>()
        val serving = HashMap<CatalogPlanPoint, Long>()
        val blowing = HashSet<Pair<CatalogPlanPoint, Long>>()
        val holidays = HashSet<Long>()
        val venueRiders = HashMap<Triple<CivicRiderBuildingKind, CatalogPlanPoint, Long>, Long>()
        val days = mutableListOf<Pair<Long, String>>()
        var reaches = emptyList<String>()
        var riders = ""

        fun world(): CivicRiderWorld = CivicRiderWorld(
            buildings, candidates, points, trips, { serving[it] }, { day, point -> (point to day) in blowing }, { it in holidays },
            object : CivicRiderVenues {
                override fun profile(kind: CivicRiderBuildingKind) = SWIFT_VENUE_PROFILES.getValue(kind)
                override fun ridersExpected(kind: CivicRiderBuildingKind, point: CatalogPlanPoint, day: Long) = venueRiders.getValue(Triple(kind, point, day))
            },
        )
    }

    private fun swiftWorlds(): List<SwiftWorld> {
        val worlds = mutableListOf<SwiftWorld>()
        fun point(text: String) = text.split(",").let { CatalogPlanPoint(it[0].toLong(), it[1].toLong()) }
        for (line in CIVIC_WORLDS.lines().filter { it.isNotBlank() }) {
            val tag = line.substringBefore(' ')
            val rest = line.substringAfter(' ', "")
            val items = rest.split(" ").filter { it.isNotEmpty() }
            if (tag == "W") {
                worlds += SwiftWorld(rest.toInt())
                continue
            }
            val w = worlds.last()
            when (tag) {
                "C" -> items.forEach { item -> item.split(":").let { w.candidates += CivicRiderCandidate(it[0].toLong(), it[1].toLong()) } }
                "P" -> items.forEach { item -> w.points[item.substringBefore(':').toLong()] = point(item.substringAfter(':')) }
                "T" -> items.forEach { item -> item.split(":").let { w.trips[it[0].toLong()] = it[1].toLong() } }
                "B" -> items.forEach { item ->
                    val (id, kind, centre, station) = item.split(":")
                    val building = CivicRiderBuilding(id.toLong(), CivicRiderBuildingKind.entries.single { it.rawValue == kind }, point(centre))
                    w.buildings += building
                    if (station != "-1") w.serving[building.centre] = station.toLong()
                }
                "D" -> {
                    val inputs = rest.substringBefore(" =>")
                    val arrivals = rest.substringAfter(" =>").trim()
                    val (day, holiday, blow, venue) = inputs.split(" ").let { listOf(it[0], it[1], it[2], it.getOrElse(3) { "" }) }
                    val d = day.toLong()
                    if (holiday == "1") w.holidays += d
                    val venues = venue.split(",")
                    w.buildings.forEachIndexed { i, b ->
                        if (blow[i] == '1') w.blowing += b.centre to d
                        if (b.kind.isVenue) w.venueRiders[Triple(b.kind, b.centre, d)] = venues[i].toLong()
                    }
                    w.days += d to arrivals
                }
                "R" -> w.reaches = items
                "S" -> w.riders = rest
            }
        }
        return worlds
    }

    /**
     * The riders of 36 worlds GameCore built, on seven days each: what each
     * building drew and every pair's hours (by a rule of which pairs can ride
     * that both sides share), then each station's riders today as the world's
     * own passenger model reaches them.
     */
    @Test
    fun theRidersOfSwiftsWorldsAreSwifts() {
        val worlds = swiftWorlds()
        assertEquals(36, worlds.size)
        val flowLines = mutableListOf<String>()
        var arrived = 0
        var cities = 0
        for (w in worlds) {
            val world = w.world()
            if (w.candidates.any { it.residents > 0 }) cities += 1
            val reaches: (Long, Long) -> Boolean = { a, b -> (a * 7 + b * 13 + w.index) % 4 != 0L }
            for ((day, swift) in w.days) {
                val flows = CivicRiderFlows()
                val arrivals = CivicRidersEngine.addCivicFlows(world, day, flows, reaches)
                if (arrivals.isNotEmpty()) arrived += 1
                assertEquals("world ${w.index}, day $day", swift, arrivals.entries.sortedBy { it.key }.joinToString(" ") { "${it.key}:${it.value}" })
                for ((origin, destination, hours) in flows.all()) flowLines += "${w.index} $day $origin>$destination ${hours.joinToString(",")}"
            }
            val ids = w.points.keys.toList()
            val reachable: (Long, Long) -> Boolean = { a, b -> w.reaches[ids.indexOf(a)][ids.indexOf(b)] == '1' }
            val today = ids.joinToString(" ") { id ->
                "$id=" + CivicRidersEngine.civicRiders(world, id, 0, reachable).joinToString(",") { "${it.kind.rawValue}:${it.riders}" }
            }
            assertEquals("world ${w.index} today", w.riders, today)
        }
        assertEquals("worlds with a city, and days with riders", listOf(24, 148), listOf(cities, arrived))
        assertSwifts("flows", 863, "210d6e8ed6543321", flowLines)
    }

    // MARK: Cross-platform checks

    private fun swift(path: String) =
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText().replace(Regex("//.*"), "")

    @Test
    fun theConstantsAreSwifts() {
        fun constant(file: String, name: String): Long {
            val value = checkNotNull(Regex("""static let $name(?:: Int64)? = ([\d_]+)(?: << (\d+))?\s""").find(swift(file))) { "$name in $file" }
            return value.groupValues[1].replace("_", "").toLong() shl (value.groupValues[2].toIntOrNull() ?: 0)
        }
        val civic = "Passenger/CivicRiders.swift"
        assertEquals(constant(civic, "schoolStudents"), CivicRiderRules.SCHOOL_STUDENTS)
        assertEquals(constant(civic, "hospitalVisitors"), CivicRiderRules.HOSPITAL_VISITORS)
        assertEquals(constant(civic, "residentsPerStudent"), CivicRiderRules.RESIDENTS_PER_STUDENT)
        assertEquals(constant(civic, "schoolReach"), CivicRiderRules.SCHOOL_REACH)
        assertEquals(constant(civic, "hospitalReach"), CivicRiderRules.HOSPITAL_REACH)
        assertEquals(constant(civic, "hospitalSaturday"), CivicRiderRules.HOSPITAL_SATURDAY)
        assertEquals(constant(civic, "hospitalDayOff"), CivicRiderRules.HOSPITAL_DAY_OFF)
        assertEquals(constant("City/Land.swift", "catchmentRadius"), CivicRiderRules.SHARING_REACH)
        val profile = "Geometry/TrackProfile.swift"
        assertEquals(constant(profile, "overheadClearance"), TrackProfileStructure.OVERHEAD_CLEARANCE)
        assertEquals(constant(profile, "compactClearance"), TrackProfileStructure.COMPACT_CLEARANCE)
        assertEquals(constant(profile, "embankment"), TrackProfileStructure.EMBANKMENT)
        val grid = "Geometry/TrackEdgeGrid.swift"
        assertEquals(constant(grid, "sideShift"), TrackEdgeGrid.SIDE_SHIFT)
        assertEquals(constant(grid, "mostSquares"), TrackEdgeGrid.MOST_SQUARES)
        val coordinate = "Geometry/WorldCoordinate.swift"
        assertEquals(constant(coordinate, "unitsPerMetre"), WorldCoordinate.UNITS_PER_METRE)
        assertEquals(constant(coordinate, "limit"), WorldCoordinate.LIMIT)
        assertEquals(constant(coordinate, "kinkSlope"), WorldCoordPlanVector.KINK_SLOPE)
    }

    /**
     * Locks the Swift the engines are carried over from, without comments or
     * whitespace: when one changes, carry the change over, run the cases above
     * through the new Swift, then update this.
     */
    @Test
    fun theSwiftCodeIsTheOneThisMatches() {
        val locks = mapOf(
            "Passenger/CivicRiders.swift" to "0c01aa1b129daf6c",
            "Geometry/TrackProfile.swift" to "790b44391aa08da5",
            "Geometry/TrackEdgeGrid.swift" to "4f99dbd37d39351a",
            "Geometry/WorldCoordinate.swift" to "ef62cd5070a8c00a",
        )
        val now = locks.mapValues { (file, _) -> fnvOf(swift(file).replace(Regex("\\s+"), "")) }
        assertEquals("Swift changed: carry it over, then update this lock", locks, now)
    }

    private fun fnvOf(text: String): String {
        var hash = 14_695_981_039_346_656_037uL
        for (byte in text.encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 1_099_511_628_211uL
        return hash.toString(16).padStart(16, '0')
    }

    private companion object {
        val SWIFT_COORDINATE_JSON = linkedMapOf(
            """{"x":1,"y":2,"z":3}""" to "ok 1,2,3",
            """{"x":-536870912,"y":536870912,"z":0}""" to "ok -536870912,536870912,0",
            """{"x":536870913,"y":0,"z":0}""" to "error",
            """{"x":0,"y":-536870913,"z":0}""" to "error",
            """{"x":0,"y":0,"z":536870913}""" to "error",
            """{"x":1,"y":2}""" to "error",
            """{"x":1,"y":2,"z":3,"w":4}""" to "ok 1,2,3",
            """{"x":"1","y":2,"z":3}""" to "error",
            """{"x":null,"y":2,"z":3}""" to "error",
            """{"x":9223372036854775808,"y":2,"z":3}""" to "error",
            """[1,2,3]""" to "error",
            """{"x":-0,"y":2,"z":3}""" to "ok 0,2,3",
            """{"x":1.0,"y":2,"z":3}""" to "ok 1,2,3",
            """{"x":1.5,"y":2,"z":3}""" to "error",
            """{"x":1e3,"y":2,"z":3}""" to "ok 1000,2,3",
        )
        val SWIFT_PLAN_JSON = linkedMapOf(
            """{"x":1,"y":2}""" to "ok 1,2",
            """{"x":536870912,"y":-536870912}""" to "ok 536870912,-536870912",
            """{"x":536870913,"y":0}""" to "error",
            """{"x":0,"y":-536870913}""" to "error",
            """{"x":1}""" to "error",
            """{"x":1,"y":2,"z":3}""" to "ok 1,2",
            """{"x":true,"y":2}""" to "error",
            """{"x":1.0,"y":2}""" to "ok 1,2",
        )
        val SWIFT_PROFILE_JSON = linkedMapOf(
            """{"startTransition":0,"endTransition":0}""" to "ok 0,0",
            """{"startTransition":2048,"endTransition":-5}""" to "ok 2048,-5",
            """{"startTransition":1}""" to "error",
            """{"endTransition":1}""" to "error",
            """{"startTransition":9223372036854775807,"endTransition":-9223372036854775808}""" to "ok 9223372036854775807,-9223372036854775808",
            """{"startTransition":"0","endTransition":0}""" to "error",
            """{"startTransition":1,"endTransition":2,"extra":true}""" to "ok 1,2",
            """{"startTransition":1.0,"endTransition":0}""" to "ok 1,0",
        )
        val SWIFT_STRUCTURE_JSON = linkedMapOf(
            "\"surface\"" to "ok surface",
            "\"elevated\"" to "ok elevated",
            "\"bridge\"" to "ok bridge",
            "\"tunnel\"" to "ok tunnel",
            "\"automatic\"" to "ok automatic",
            "\"Surface\"" to "error",
            "\"viaduct\"" to "error",
            "1" to "error",
            "null" to "error",
        )

        const val SWIFT_KINDS = "house:00 shop:00 office:00 wharf:00 marina:00 departmentStore:00 hotel:00 amusementPark:00 park:00 temple:00 " +
            "school:10 hospital:10 nightMarket:00 railwayMuseum:00 morningMarket:11 officeTower:11 leisureFarm:11 theatre:11 sportsArena:11"

        /** Swift's `riderProfile` of each kind that brings riders, in the kinds' order. */
        val SWIFT_PROFILES: Map<CivicRiderBuildingKind, String> = linkedMapOf(
            CivicRiderBuildingKind.SCHOOL to "768000 40 0,0,0,0,0,0,2,7,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,1,4,3,1,0,0,1,0,0",
            CivicRiderBuildingKind.HOSPITAL to "1600000 80 0,0,0,0,0,0,0,2,4,4,2,0,0,2,1,0,0,0,0,0,0,0,0,0 0,0,0,0,0,0,0,0,0,0,1,3,3,0,0,2,2,1,0,0,0,0,0,0",
            CivicRiderBuildingKind.MORNING_MARKET to "768000 40 0,0,0,0,0,2,4,3,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 0,0,0,0,0,0,0,1,3,3,2,1,0,0,0,0,0,0,0,0,0,0,0,0",
            CivicRiderBuildingKind.OFFICE_TOWER to "1600000 40 0,0,0,0,0,0,0,2,5,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,2,4,3,1,0,0,0",
            CivicRiderBuildingKind.LEISURE_FARM to "1600000 80 0,0,0,0,0,0,0,0,1,3,4,2,0,0,0,0,0,0,0,0,0,0,0,0 0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,3,4,2,0,0,0,0,0,0",
            CivicRiderBuildingKind.THEATRE to "1600000 60 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,4,5,0,0,0,0 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,2,6,2",
            CivicRiderBuildingKind.SPORTS_ARENA to "1600000 20 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,3,5,1,0,0,0,0 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,7,2,0",
        )

        /** The venues' profiles, read from Swift's (`VenueRules`), for the venues these tests stand in. */
        val SWIFT_VENUE_PROFILES: Map<CivicRiderBuildingKind, CivicRiderProfile> = SWIFT_PROFILES.filterKeys { it.isVenue }.mapValues { (_, line) ->
            val (reach, perRider, outbound, back) = line.split(" ")
            CivicRiderProfile(reach.toLong(), perRider.toLong(), outbound.split(",").map(String::toLong), back.split(",").map(String::toLong))
        }

        const val SWIFT_HOLIDAYS = "-9--7,-2-0,45-51,58,93-94,120,169,267,270-272,282,297,358,365,397-405,423,458-461,485,523-525,621-623,634-636,647,662-664,723,730,753-759,788-790,822-825,851-853,878,999-1001,1005-1007,1012-1014,1027-1029,1089-1091,1096-1098,1137-1143,1153-1155,1187-1190,1215-1217,1262,1360,1366,1377-1379,1391-1393,1453-1455,1460-1462,1492-1498"

        const val SWIFT_TYPHOONS = "621-622,969,975,1304-1305,1347"

        /**
         * Per world (`W`): the candidates and their residents (`C`), every
         * station's point (`P`), the daily trips of those with demand (`T`),
         * the buildings with the station serving each, -1 for none (`B`); per
         * day (`D`): whether it is a holiday, whether a typhoon blows at each
         * building, each venue's expected riders, and the riders each building
         * drew; which station reaches which today (`R`) and each station's
         * riders today (`S`).
         */
        val CIVIC_WORLDS = """
W 0
C 1:0 2:0 3:0 4:0
P 1:1814566,23523 2:1051090,67642 3:327239,1000 4:318854,1000 5:1334748,1000
T 1:0 2:0 3:0 4:593
B 1:school:351547,0:3 2:leisureFarm:1779098,42454:1 3:morningMarket:355256,0:3 4:school:395990,40737:-1 5:sportsArena:1065008,72308:2 6:officeTower:1777492,42877:1 7:morningMarket:294364,0:3 8:school:406779,51854:-1
D 0 0 00000000 -,144,0,-,38,360,0,- => 1:14 2:7 5:29 6:14
D 5 0 00000000 -,384,312,-,480,54,312,- => 2:7 3:14 5:29 6:14 7:14
D 6 0 00000000 -,312,312,-,480,0,312,- => 2:7 3:14 5:29 7:14
D 182 0 00000000 -,144,0,-,38,360,0,- => 2:7 5:29 6:14
D 129 0 00000000 -,144,240,-,38,360,240,- => 1:14 2:7 3:14 5:29 6:14 7:14
D 113 0 00000000 -,144,240,-,38,360,240,- => 1:14 2:7 3:14 5:29 6:14 7:14
R 01100 10100 11000 00000 00000
S 1= 2= 3= 4= 5=
W 1
C 1:0 2:0 3:0 5:0 6:0 8:0 9:0
P 1:3803815,1611194 2:3995106,1349477 3:3627104,1469906 4:3385136,1838126 5:2696999,1771599 6:3844569,1696050 7:3333112,1617437 8:3717302,1965085 9:3768069,1980406
T 1:0 2:23143 3:24638 5:8212 6:0 8:0 9:15094
B 1:park:3781959,2008604:-1
D 0 0 0 - =>
D 5 0 0 - =>
D 6 0 0 - =>
D 182 0 0 - =>
D 148 0 0 - =>
D 1173 0 0 - =>
R 011100000 101100000 110100000 111011110 000101110 000110110 000111010 000111100 000000000
S 1= 2= 3= 4= 5= 6= 7= 8= 9=
W 2
C 1:0 3:20673 4:0 5:0 6:0
P 1:3535273,1534880 2:3646054,1557397 3:1976320,1263616 4:3549097,1613671 5:3453546,1647091 6:3490732,1522208
T 1:29457 3:0 4:27395 5:28497 6:0
B 1:school:3523217,1654602:4
D 0 1 0 - =>
D 5 0 0 - =>
D 6 0 0 - =>
D 182 0 0 - =>
D 679 0 0 - =>
D 706 0 0 - =>
D -2 1 0 - =>
D 193 0 0 - =>
R 011110 101110 110110 111010 111101 000010
S 1= 2= 3= 4= 5= 6=
W 3
C 1:14408 3:0 4:26857
P 1:1894400,1296384 2:2640204,1283707 3:1590194,895231 4:2099200,1013760
T 1:20292 3:0 4:0
B 1:morningMarket:2098218,1012207:4 2:school:1893318,1294457:1 3:house:1856857,1327365:1 4:hospital:2674517,1270770:-1 5:morningMarket:1899915,1280004:1 6:park:2619611,1248921:-1 7:school:2065347,1016720:4
D 0 0 0000000 0,-,-,-,0,-,- => 7:360
D 5 0 0000000 312,-,-,-,312,-,- => 1:312
D 6 0 0000000 312,-,-,-,312,-,- => 1:312
D 182 0 0000000 0,-,-,-,0,-,- =>
D 128 0 0000000 240,-,-,-,240,-,- => 1:240 7:360
D 174 0 0000000 312,-,-,-,312,-,- => 1:312
R 0100 1011 0101 0110
S 1= 2= 3= 4=
W 4
C 1:12626 3:23691 4:36195 7:19708 8:25319
P 1:2402304,862208 2:3934603,1127388 3:2078720,1087488 4:2111488,1071104 5:4193304,1157001 6:2414592,874496 7:2144256,1034240 8:2066432,1030144
T 1:15802 3:0 4:6401 7:3397 8:12382
B 1:officeTower:2094307,1034985:-1 2:theatre:2398543,850907:1 3:theatre:2081715,1087982:-1
D 0 1 000 0,312,312 => 2:312
D 5 0 000 54,312,312 => 2:312
D 6 0 000 0,240,240 => 2:240
D 182 0 000 360,0,0 =>
D 967 0 000 360,240,240 => 2:240
D 1121 0 000 360,240,240 => 2:240
D -2 1 000 0,312,312 => 2:312
D 249 0 111 360,312,312 =>
R 01000000 10000000 00000000 00000000 00000000 00000000 00000000 00000000
S 1= 2= 3= 4= 5= 6= 7= 8=
W 5
C 1:0 4:0
P 1:1000,262577 2:2209556,1170735 3:1000,1388355 4:1000,2071747
T 1:0 4:0
B 1:school:0,263870:1 2:sportsArena:2208819,1172727:-1 3:officeTower:2236171,1129151:-1 4:morningMarket:28520,1361682:-1 5:school:2206857,1171401:-1 6:morningMarket:0,1359031:-1 7:park:2240499,1171644:-1
D 0 0 0000000 -,38,360,0,-,0,- =>
D 5 0 0000000 -,480,54,312,-,312,- =>
D 6 0 0000000 -,480,0,312,-,312,- =>
D 182 0 0000000 -,38,360,0,-,0,- =>
D 243 0 0000000 -,480,54,312,-,312,- =>
D 882 0 0000000 -,38,360,0,-,0,- =>
R 0110 1010 1100 0000
S 1= 2= 3= 4=
W 6
C 1:0 2:0 3:0
P 1:3033010,2030596 2:2916041,1030966 3:590221,1979961 4:1346240,1572032
T 1:7128 2:13049 3:0
B 1:house:3019923,2089533:-1 2:school:3016729,2072268:1 3:park:2981656,2089023:-1 4:school:3016190,2082328:-1 5:officeTower:3007484,2050505:1 6:theatre:1374184,1603402:-1 7:house:1348852,1573509:-1 8:officeTower:3034592,2053395:1
D 0 1 00000000 -,-,-,-,0,312,-,0 =>
D 5 0 00000000 -,-,-,-,54,312,-,54 => 5:27 8:27
D 6 0 00000000 -,-,-,-,0,240,-,0 =>
D 182 0 00000000 -,-,-,-,360,0,-,360 => 5:163 8:163
D 129 0 00000000 -,-,-,-,360,240,-,360 => 5:163 8:163
D 735 0 00000000 -,-,-,-,360,0,-,360 => 5:163 8:163
D -2 1 00000000 -,-,-,-,0,312,-,0 =>
D 288 0 11111001 -,-,-,-,360,240,-,360 =>
R 0100 1011 0101 0110
S 1= 2= 3= 4=
W 7
C 2:0 3:0 4:16082
P 1:2418688,739328 2:1734039,1197416 3:3785018,816579 4:1759232,1329152
T 2:21475 3:1941 4:12671
B 1:sportsArena:1706121,1333969:-1 2:house:1764505,1155063:-1 3:hospital:1723181,1331461:4 4:hospital:1737294,1330941:4 5:park:1734648,1158928:2
D 0 0 00000 38,-,-,-,- =>
D 5 0 00000 480,-,-,-,- =>
D 6 0 00000 480,-,-,-,- =>
D 182 0 00000 38,-,-,-,- =>
D 686 0 00000 38,-,-,-,- =>
D 663 0 00000 480,-,-,-,- =>
R 0111 1011 1101 1110
S 1= 2= 3= 4=
W 8
C 1:26307 3:14284 4:14727 5:16471 6:15934 7:0 8:12964 9:42355
P 1:2062336,1038336 2:2058240,1054720 3:1984512,804864 4:1984512,784384 5:2336768,1329152 6:1939456,776192 7:2072278,320366 8:2353152,1370112 9:2099200,1034240
T 1:20244 3:16695 4:6324 5:6268 6:29845 7:382 8:15792 9:0
B 1:park:1974221,782138:4 2:school:1969291,795491:3 3:hospital:1942478,834797:-1
D 0 1 000 -,-,- =>
D 5 0 000 -,-,- =>
D 6 0 000 -,-,- =>
D 182 0 000 -,-,- =>
D 820 0 000 -,-,- => 2:500
D 1382 0 000 -,-,- => 2:500
D -2 1 000 -,-,- =>
D 278 0 111 -,-,- =>
R 011111111 101111111 110111111 111011111 111101111 111110111 111111011 111111101 111111110
S 1= 2= 3= 4= 5= 6= 7= 8= 9=
W 9
C 1:38326 2:32531 3:0 5:32782
P 1:2119680,1042432 2:2091008,1079296 3:1355530,625831 4:1185726,688667 5:2070528,1046528
T 1:29505 2:0 3:27594 5:0
B 1:theatre:2112960,989182:-1 2:park:1185863,688007:-1 3:sportsArena:2095937,994621:-1 4:school:2091722,1076606:2 5:hospital:1238568,632572:-1 6:officeTower:1352729,623961:3
D 0 0 000000 0,-,38,-,-,360 => 4:500 6:360
D 5 0 000000 312,-,480,-,-,54 => 6:54
D 6 0 000000 240,-,480,-,-,0 =>
D 182 0 000000 0,-,38,-,-,360 => 6:360
D 36 0 000000 240,-,38,-,-,360 => 4:500 6:360
D 1153 0 000000 312,-,480,-,-,54 => 6:54
R 01000 10000 00011 00101 00110
S 1= 2=school:500 3=officeTower:360 4= 5=
W 10
C 1:0 2:26220 3:21609
P 1:2164273,78392 2:2070528,1026048 3:2095104,1005568
T 1:22276 2:21702 3:14699
B 1:officeTower:2115878,20930:-1 2:leisureFarm:2114539,21176:-1
D 0 1 00 0,480 =>
D 5 0 00 54,384 =>
D 6 0 00 0,312 =>
D 182 0 00 360,57 =>
D 1351 0 00 360,57 =>
D 634 1 00 0,192 =>
D -2 1 00 0,480 =>
D 288 0 11 360,144 =>
R 011 101 110
S 1= 2= 3=
W 11
C 1:0 2:0 4:0 5:0 6:0 7:0 9:0
P 1:3645322,681760 2:4193304,1299026 3:3036634,842932 4:4193304,1510302 5:4193304,721755 6:4054305,1185223 7:3151652,1359199 8:4193304,1236588 9:4193304,1336743
T 1:19710 2:19828 4:3914 5:12542 6:13445 7:0 9:16571
B 1:school:4194303,1298458:2 2:park:4174681,738163:-1 3:morningMarket:4168608,1318969:2 4:morningMarket:4168182,720268:-1 5:hospital:4194303,1469267:4 6:hospital:4168918,1318448:2 7:officeTower:4164246,713594:-1 8:sportsArena:4166148,760108:-1
D 0 1 00000000 -,-,312,312,-,-,0,480 => 3:312 5:60 6:60
D 5 0 00000000 -,-,312,312,-,-,54,480 => 3:312 5:150 6:150
D 6 0 00000000 -,-,312,312,-,-,0,480 => 3:312 5:60 6:60
D 182 0 00000000 -,-,0,0,-,-,360,38 => 5:300 6:216
D 655 0 00000000 -,-,240,240,-,-,360,480 => 1:433 3:240 5:300 6:216
D 113 0 00000000 -,-,240,240,-,-,360,38 => 1:433 3:240 5:300 6:216
D -2 1 00000000 -,-,312,312,-,-,0,480 => 3:312 5:60 6:60
D 217 0 11111111 -,-,0,0,-,-,360,38 =>
R 011100000 101100000 110100000 111000000 000000000 000000000 000000000 000000000 000000000
S 1= 2=hospital:60,morningMarket:97 3= 4=hospital:60 5= 6= 7= 8= 9=
W 12
C 1:28259 3:12682 5:26721 6:12614 7:10933
P 1:2111488,1017856 2:2426216,1016532 3:2308096,759808 4:2091008,1075200 5:2066432,1067008 6:2279424,743424 7:2267136,739328
T 1:3385 3:23890 5:0 6:18402 7:14592
B 1:sportsArena:2093366,1077964:5
D 0 1 0 480 => 1:480
D 5 0 0 480 => 1:480
D 6 0 0 480 => 1:480
D 182 0 0 38 => 1:38
D 485 1 0 480 => 1:480
D 893 0 0 480 => 1:480
D -2 1 0 480 => 1:480
D 205 0 0 38 => 1:38
R 0111100 1011100 1101100 1110100 1111011 0000101 0000110
S 1= 2= 3= 4= 5=sportsArena:480 6= 7=
W 13
C 1:43158 2:0 3:25689 4:0
P 1:2091008,1050624 2:626511,2096152 3:2091008,1013760 4:901771,699537
T 1:19037 2:21293 3:17031 4:13081
B 1:leisureFarm:924508,707234:4 2:officeTower:2089126,1052525:1 3:morningMarket:895348,695673:4 4:house:2094371,1046257:1 5:house:892094,687084:4 6:officeTower:947127,682653:4 7:hospital:2129405,1002920:3 8:hospital:650857,2090222:2
D 0 0 00000000 144,360,0,-,-,360,-,- => 1:144 2:360 6:360 7:300
D 5 0 00000000 384,54,312,-,-,54,-,- => 1:321 2:54 6:54 7:150
D 6 0 00000000 312,0,312,-,-,0,-,- => 1:312 7:60
D 182 0 00000000 144,360,0,-,-,360,-,- => 1:144 2:360 6:360 7:300
D 77 0 00000000 144,360,0,-,-,360,-,- => 1:144 2:360 6:360 7:300
D 826 0 00000000 144,360,0,-,-,360,-,- => 1:144 2:360 6:360 7:300
R 0100 1011 0101 0110
S 1= 2= 3= 4=officeTower:360,leisureFarm:144
W 14
C 2:0 3:0 4:8615 6:23008
P 1:2480193,1580884 2:2281258,1374325 3:2736431,891305 4:2263040,1210368 5:2082816,1087488 6:2140160,1062912
T 2:259 3:0 4:15317 6:7281
B 1:theatre:2279885,1372708:2 2:leisureFarm:2338611,1401365:-1 3:school:2734314,890062:3 4:officeTower:2316883,1379364:2 5:hospital:2284548,1233008:4 6:hospital:2277620,1374456:2 7:morningMarket:2276963,1187872:4 8:park:2736261,893800:3
D 0 0 00000000 0,144,-,360,-,-,0,- => 3:500 4:360 6:287
D 5 0 00000000 312,384,-,54,-,-,312,- => 1:312 4:54 6:150
D 6 0 00000000 240,312,-,0,-,-,312,- => 1:240 6:60
D 182 0 00000000 0,144,-,360,-,-,0,- => 4:360 6:287
D 1199 0 00000000 240,144,-,360,-,-,240,- => 1:240 3:500 4:360 6:287
D 1484 0 00000000 0,144,-,360,-,-,0,- => 3:500 4:360 6:287
R 011111 101111 110111 111011 111101 111110
S 1= 2=hospital:300,officeTower:360 3=school:500 4=hospital:287 5= 6=
W 15
C 1:0 2:11261 3:0
P 1:3015544,1000 2:2271232,776192 3:1030632,686232
T 1:0 2:4065 3:10816
B 1:park:1047091,685853:3 2:leisureFarm:1026690,671072:3 3:house:1032419,683916:3
D 0 1 000 -,480,- =>
D 5 0 000 -,384,- =>
D 6 0 000 -,312,- =>
D 182 0 000 -,57,- =>
D 568 0 000 -,100,- =>
D 1412 0 000 -,384,- =>
D -2 1 000 -,480,- =>
D 256 0 000 -,144,- =>
R 011 101 110
S 1= 2= 3=leisureFarm:140
W 16
C 1:12823 2:43610 3:14743 4:0 5:30368 6:21570
P 1:2119680,993280 2:2107392,1050624 3:1820672,768000 4:3836403,1114595 5:2078720,1075200 6:2103296,1005568
T 1:6312 2:0 3:0 4:13392 5:0 6:7530
B 1:officeTower:1848167,789459:3 2:park:2140955,1009254:1 3:school:2119152,1019752:1
D 0 1 000 0,-,- =>
D 5 0 000 54,-,- => 1:54
D 6 0 000 0,-,- =>
D 182 0 000 360,-,- => 1:360
D 1383 0 000 360,-,- => 1:360 3:500
D 1114 0 000 360,-,- => 1:360 3:500
D -2 1 000 0,-,- =>
D 196 0 111 360,-,- =>
R 011110 101110 110110 111010 111100 000000
S 1= 2= 3= 4= 5= 6=
W 17
C 1:21918 2:30809 3:0 4:0
P 1:2054144,1054720 2:2131968,1046528 3:3369698,1256746 4:2564763,1039686 5:2320384,1185792
T 1:20588 2:12718 3:0 4:8563
B 1:school:3372922,1261419:3 2:officeTower:3344914,1278411:3 3:officeTower:3321176,1315848:-1
D 0 0 000 -,360,360 => 2:180
D 5 0 000 -,54,54 => 2:27
D 6 0 000 -,0,0 =>
D 182 0 000 -,360,360 => 2:180
D 75 0 000 -,54,54 => 2:27
D 1032 0 000 -,360,360 => 2:180
R 01110 10110 11010 11101 00010
S 1= 2= 3=officeTower:180 4= 5=
W 18
C 1:9867 2:0 3:0 4:42532 5:18594 6:34847 7:20823
P 1:2308096,731136 2:2507575,1692741 3:537781,663217 4:2103296,1042432 5:2144256,1067008 6:2074624,1054720 7:2136064,1075200
T 1:17124 2:29770 3:6439 4:26000 5:25953 6:10228 7:20949
B 1:sportsArena:2041990,1009566:-1 2:school:2018606,1091763:-1 3:hospital:539594,661259:3 4:morningMarket:2327973,752238:1 5:sportsArena:2304811,738418:1 6:school:2177348,1060583:-1 7:leisureFarm:2135587,1074290:-1
D 0 0 0000000 38,-,-,0,38,-,144 => 3:300 5:38
D 5 0 0000000 480,-,-,312,480,-,384 => 3:150 4:312 5:480
D 6 0 0000000 480,-,-,312,480,-,312 => 3:60 4:312 5:480
D 182 0 0000000 38,-,-,0,38,-,144 => 3:300 5:38
D 25 0 0000000 480,-,-,240,480,-,144 => 3:300 4:240 5:480
D 637 0 0000000 38,-,-,0,38,-,144 => 3:300 5:38
R 0110000 1010000 1100000 0000000 0000000 0000000 0000000
S 1= 2= 3= 4= 5= 6= 7=
W 19
C 1:17113 2:39102
P 1:2373632,1169408 2:2082816,1038336 3:1972224,837632
T 1:24063 2:21973
B 1:hospital:2374295,1169900:1 2:morningMarket:2382156,1191018:1 3:hospital:2085672,1039238:2 4:house:2371770,1144757:1
D 0 1 0000 -,312,-,- => 1:60 2:312
D 5 0 0000 -,312,-,- => 1:150 2:312
D 6 0 0000 -,312,-,- => 1:60 2:312
D 182 0 0000 -,0,-,- => 1:300
D 1317 0 0000 -,240,-,- => 1:300 2:240
D 63 0 0000 -,0,-,- => 1:300
D -2 1 0000 -,312,-,- => 1:60 2:312
D 196 0 1111 -,0,-,- =>
R 011 101 110
S 1=hospital:60,morningMarket:312 2=hospital:60 3=
W 20
C 1:0 2:0 3:17240 4:33558 5:0
P 1:4165045,607287 2:4193304,878938 3:2344960,1239040 4:2086912,1026048 5:4193304,222364
T 1:29455 2:0 3:28750 4:9756 5:7178
B 1:house:2043300,1008460:4 2:school:4164453,605734:1
D 0 0 00 -,- =>
D 5 0 00 -,- =>
D 6 0 00 -,- =>
D 182 0 00 -,- =>
D 136 0 00 -,- =>
D 877 0 00 -,- =>
R 01100 10100 11000 00001 00010
S 1= 2= 3= 4= 5=
W 21
C 1:27841 2:0 4:20605
P 1:1939456,1189888 2:1458523,1542120 3:1579113,1535902 4:2070528,1013760
T 1:7252 2:18084 4:28122
B 1:school:1460609,1541942:2
D 0 1 0 - =>
D 5 0 0 - =>
D 6 0 0 - =>
D 182 0 0 - =>
D 1424 0 0 - => 1:500
D 960 0 0 - =>
D -2 1 0 - =>
D 293 0 1 - =>
R 0110 1010 1100 0000
S 1= 2= 3= 4=
W 22
C 1:0 2:0 3:0 4:0 5:0 6:0 7:0 8:0 9:0
P 1:1000,1757386 2:1040009,820182 3:2207830,765809 4:1000,364038 5:2002507,1766389 6:946734,1214043 7:804327,817489 8:675669,401334 9:1000,73799
T 1:0 2:25895 3:16051 4:4256 5:0 6:14027 7:17538 8:0 9:10516
B 1:hospital:1042690,826197:2 2:leisureFarm:986085,831273:-1 3:theatre:1001300,825362:2 4:school:350,1756789:1
D 0 0 0000 -,144,0,- => 1:300
D 5 0 0000 -,384,312,- => 1:150 3:312
D 6 0 0000 -,312,240,- => 1:60 3:240
D 182 0 0000 -,144,0,- => 1:300
D 1452 0 0000 -,144,240,- => 1:300 3:240
D 119 0 0000 -,144,0,- => 1:300
R 011110000 101110000 110110000 111010000 111100000 000000100 000001011 000000101 000000110
S 1= 2=hospital:253 3= 4= 5= 6= 7= 8= 9=
W 23
C 1:0 2:0 3:0 4:0 5:0 6:0 7:0
P 1:2232846,1000 2:177427,1514999 3:2133933,1608647 4:415188,1081489 5:1985603,742231 6:1000,1363699 7:1375216,1000 8:1366552,1581620
T 1:0 2:22063 3:0 4:0 5:28008 6:0 7:0
B 1:school:2136236,1607786:3 2:school:1364237,1608961:-1 3:hospital:2235467,1414:1 4:sportsArena:2135315,1577085:3
D 0 0 0000 -,-,-,38 => 3:300 4:38
D 5 0 0000 -,-,-,480 => 3:150 4:480
D 6 0 0000 -,-,-,480 => 3:60 4:480
D 182 0 0000 -,-,-,38 => 3:300 4:38
D 1265 0 0000 -,-,-,480 => 3:150 4:480
D 93 0 0000 -,-,-,38 => 3:300 4:38
R 01100000 10100000 11000000 00001100 00010100 00011000 00000000 00000000
S 1= 2= 3= 4= 5= 6= 7= 8=
W 24
C 1:0 2:35385 3:22792 4:10833
P 1:1617675,1400063 2:2074624,1058816 3:2070528,1017856 4:2222080,808960
T 1:20131 2:12018 3:13262 4:3290
B 1:leisureFarm:2223340,809022:-1 2:hospital:2197494,786195:-1
D 0 1 00 480,- =>
D 5 0 00 384,- =>
D 6 0 00 312,- =>
D 182 0 00 144,- =>
D 695 0 00 100,- =>
D 543 0 00 100,- =>
D -2 1 00 480,- =>
D 198 0 11 144,- =>
R 0110 1010 1100 0000
S 1= 2= 3= 4=
W 25
C 2:0 3:0 4:0 6:0 7:0 8:0
P 1:943340,732407 2:1005003,803718 3:923794,739390 4:935527,763429 5:1007705,809803 6:977158,760172 7:1024344,781301 8:1199748,806397
T 2:23084 3:0 4:8581 6:14797 7:4525 8:16971
B 1:house:969322,786357:2 2:morningMarket:937718,770536:4 3:school:1022879,783014:2 4:house:970413,783443:2 5:park:1010155,810620:2 6:park:1003954,802220:2 7:morningMarket:1011970,788360:2
D 0 0 0000000 -,0,-,-,-,-,0 => 3:500
D 5 0 0000000 -,312,-,-,-,-,312 => 2:312 7:312
D 6 0 0000000 -,312,-,-,-,-,312 => 2:312 7:312
D 182 0 0000000 -,0,-,-,-,-,0 =>
D 706 0 0000000 -,312,-,-,-,-,312 => 2:312 7:312
D 1286 0 0000000 -,312,-,-,-,-,312 => 2:312 7:312
R 01000000 10111000 01011000 01101000 01110000 00000000 00000000 00000000
S 1= 2=school:214 3= 4= 5= 6= 7= 8=
W 26
C 1:0 2:0 3:0 5:0 6:0 7:0
P 1:1382437,1187494 2:2472769,491065 3:2519769,1235484 4:838657,1979957 5:2767957,1808243 6:1000,316776 7:1590951,515876 8:893654,1253379
T 1:0 2:21043 3:2624 5:230 6:20211 7:20766
B 1:morningMarket:1571494,516451:7 2:hospital:1560173,502147:7 3:school:825704,2009365:-1 4:house:2535587,1244754:3 5:house:896499,1251488:-1
D 0 1 00000 312,-,-,-,- => 2:60
D 5 0 00000 312,-,-,-,- => 2:150
D 6 0 00000 312,-,-,-,- => 2:60
D 182 0 00000 0,-,-,-,- => 2:300
D 15 0 00000 240,-,-,-,- => 2:300
D 1107 0 00000 240,-,-,-,- => 2:300
D -2 1 00000 312,-,-,-,- => 2:60
D 196 0 11111 0,-,-,-,- =>
R 01000000 10111000 01011000 01101000 01110000 00000010 00000100 00000000
S 1= 2= 3= 4= 5= 6= 7=hospital:60 8=
W 27
C 1:30985 2:0 3:13469 4:22210 5:0 7:19958
P 1:2123776,1030144 2:1542971,523741 3:1849344,894976 4:2054144,1050624 5:1547694,627980 6:2123776,1013760 7:2140160,1075200
T 1:10512 2:18437 3:1506 4:21832 5:22584 7:14308
B 1:school:2122746,1016751:1 2:hospital:1859255,903100:3 3:officeTower:1550653,629567:5 4:theatre:2131245,1026185:1
D 0 1 0000 -,-,0,312 => 2:60 4:312
D 5 0 0000 -,-,54,312 => 2:150 3:54 4:312
D 6 0 0000 -,-,0,240 => 2:60 4:240
D 182 0 0000 -,-,360,0 => 2:300 3:360
D 841 0 0000 -,-,360,240 => 1:500 2:300 3:360 4:240
D 333 0 0000 -,-,360,312 => 1:500 2:300 3:360 4:312
D -2 1 0000 -,-,0,312 => 2:60 4:312
D 215 0 1111 -,-,54,312 =>
R 0110000 1010000 1101110 0010110 0011010 0011100 0000000
S 1=theatre:224 2= 3=hospital:60 4= 5= 6= 7=
W 28
C 1:14085 2:14505 3:22381 4:0 5:23717 6:0 7:26846
P 1:2217984,907264 2:2254848,882688 3:1828864,1198080 4:2177121,753211 5:2062336,1030144 6:2313534,769102 7:2127872,1026048
T 1:2286 2:26000 3:23968 4:12759 5:26843 6:15487 7:26022
B 1:house:2319405,753128:6 2:leisureFarm:2333665,783028:6 3:sportsArena:2305065,748733:6
D 0 1 000 -,480,480 => 2:480 3:480
D 5 0 000 -,384,480 => 2:384 3:480
D 6 0 000 -,312,480 => 2:312 3:480
D 182 0 000 -,144,38 => 2:144 3:38
D 332 0 000 -,144,38 => 2:144 3:38
D 1079 0 000 -,144,38 => 2:144 3:38
D -2 1 000 -,480,480 => 2:480 3:480
D 183 0 111 -,100,38 =>
R 0110000 1010000 1100000 0000100 0001000 0000001 0000010
S 1= 2= 3= 4= 5= 6=leisureFarm:335,sportsArena:480 7=
W 29
C 1:16927 2:17977 3:23472 4:11572 5:20085 6:38230 7:34300 8:0
P 1:1914880,1255424 2:1976320,1263616 3:2058240,1046528 4:2254848,800768 5:1923072,1259520 6:2111488,1067008 7:2107392,1026048 8:2604803,847146
T 1:16651 2:18065 3:4952 4:1059 5:0 6:0 7:0 8:28984
B 1:theatre:2107965,1026571:-1 2:theatre:2071566,1000588:-1 3:school:1913443,1283415:1 4:house:1937611,1276463:1 5:school:2055924,1048021:-1 6:hospital:1940249,1274109:1 7:park:2256088,800344:-1
D 0 0 0000000 0,0,-,-,-,-,- => 3:500 6:300
D 5 0 0000000 312,312,-,-,-,-,- => 6:150
D 6 0 0000000 240,240,-,-,-,-,- => 6:60
D 182 0 0000000 0,0,-,-,-,-,- => 6:300
D 1158 0 0000000 240,240,-,-,-,-,- => 3:500 6:300
D 1072 0 0000000 240,240,-,-,-,-,- => 3:500 6:300
R 01000000 10000000 00000000 00000000 00000000 00000000 00000000 00000000
S 1=school:449,hospital:224 2= 3= 4= 5= 6= 7= 8=
W 30
C 1:0 2:0 3:0
P 1:3398788,1012846 2:2187723,788353 3:2168504,1010855 4:2428625,1080465
T 1:0 2:6795 3:0
B 1:hospital:2160004,737338:-1 2:school:2186465,788665:2 3:officeTower:2185848,790282:2 4:hospital:3384893,1049219:1 5:officeTower:2199075,732611:-1 6:park:2189942,790849:2
D 0 0 000000 -,-,360,-,360,- => 4:84
D 5 0 000000 -,-,54,-,54,- => 4:84
D 6 0 000000 -,-,0,-,0,- => 4:60
D 182 0 000000 -,-,360,-,360,- => 4:84
D 52 0 000000 -,-,360,-,360,- => 4:84
D 999 0 000000 -,-,54,-,54,- => 4:84
R 0110 1010 1100 0000
S 1=hospital:84 2= 3= 4=
W 31
C 1:0 2:21788 4:12151
P 1:164889,324770 2:2099200,1005568 3:1853440,866304 4:1873920,870400
T 1:9814 2:0 4:9761
B 1:park:1852106,864589:-1 2:officeTower:1877287,895949:-1 3:leisureFarm:189307,363110:1 4:morningMarket:1870533,854928:-1
D 0 0 0000 -,360,144,0 =>
D 5 0 0000 -,54,384,312 =>
D 6 0 0000 -,0,312,312 =>
D 182 0 0000 -,360,144,0 =>
D 1407 0 0000 -,360,144,0 =>
D 1393 0 0000 -,360,144,0 =>
R 0100 1010 0100 0000
S 1= 2= 3= 4=
W 32
C 1:0 3:0
P 1:1286181,1385580 2:1676875,993615 3:601166,1608041
T 1:0 3:0
B 1:hospital:548400,1642440:-1 2:school:1288401,1386405:1 3:school:1664124,973121:-1 4:hospital:535081,1692017:-1 5:house:601308,1608391:3 6:sportsArena:1659305,980750:-1 7:hospital:648769,1581576:-1
D 0 1 0000000 -,-,-,-,-,480,- =>
D 5 0 0000000 -,-,-,-,-,480,- =>
D 6 0 0000000 -,-,-,-,-,480,- =>
D 182 0 0000000 -,-,-,-,-,38,- =>
D 313 0 0000000 -,-,-,-,-,480,- =>
D 110 0 0000000 -,-,-,-,-,480,- =>
D -2 1 0000000 -,-,-,-,-,480,- =>
D 280 0 1111111 -,-,-,-,-,38,- =>
R 011 101 110
S 1= 2= 3=
W 33
C 1:43611 2:12855 3:24246 4:22291 5:16524
P 1:2111488,1046528 2:2156544,1030144 3:2058240,1062912 4:2058240,1071104 5:1964032,784384
T 1:2784 2:23363 3:4767 4:28795 5:24026
B 1:leisureFarm:1937029,781684:5 2:officeTower:1955239,787718:5 3:theatre:2110190,1045098:1
D 0 1 000 480,0,312 => 1:480 3:312
D 5 0 000 384,54,312 => 1:384 2:54 3:312
D 6 0 000 312,0,240 => 1:312 3:240
D 182 0 000 144,360,0 => 1:144 2:360
D 482 0 000 312,0,240 => 1:312 3:240
D 866 0 000 384,54,312 => 1:384 2:54 3:312
D -2 1 000 480,0,312 => 1:480 3:312
D 554 0 111 144,360,240 =>
R 01000 10111 01011 01101 01110
S 1=theatre:214 2= 3= 4= 5=leisureFarm:480
W 34
C 1:0 2:21187 3:33440
P 1:1885958,1042809 2:2070528,1013760 3:2082816,1075200
T 1:7683 2:21189 3:3382
B 1:hospital:1866997,1012588:1 2:school:2054167,1017023:2 3:hospital:1865051,1013708:1
D 0 0 000 -,-,- => 1:132 2:500 3:132
D 5 0 000 -,-,- => 1:75 3:75
D 6 0 000 -,-,- => 1:30 3:30
D 182 0 000 -,-,- => 1:132 3:132
D 1011 0 000 -,-,- => 1:132 2:500 3:132
D 375 0 000 -,-,- => 1:132 2:500 3:132
R 010 100 000
S 1=hospital:264 2= 3=
W 35
C 1:0 2:0 3:0 4:0 5:0 6:0 7:0
P 1:1000,942591 2:1472018,1303307 3:528303,1487626 4:1200111,732231 5:1033583,1583091 6:543654,858197 7:526003,1024821
T 1:8296 2:0 3:22040 4:2675 5:2995 6:25537 7:0
B 1:hospital:1033988,1585289:-1 2:school:566045,1501968:-1 3:morningMarket:998684,1606371:-1 4:school:1036483,1581050:-1 5:hospital:1511709,1291003:2 6:officeTower:1470391,1301553:2
D 0 1 000000 -,-,312,-,-,0 => 5:60
D 5 0 000000 -,-,312,-,-,54 => 5:150 6:54
D 6 0 000000 -,-,312,-,-,0 => 5:60
D 182 0 000000 -,-,0,-,-,360 => 5:300 6:360
D 784 0 000000 -,-,0,-,-,360 => 5:300 6:360
D 871 0 000000 -,-,240,-,-,360 => 5:300 6:360
D -2 1 000000 -,-,312,-,-,0 => 5:60
D 187 0 000011 -,-,312,-,-,54 =>
R 0100000 1000000 0000000 0000000 0000000 0000000 0000000
S 1= 2=hospital:60 3= 4= 5= 6= 7=
        """.trimIndent()
    }
}

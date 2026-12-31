package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DTrackLayoutEngine.Layout
import io.github.a91453.railwaygame.Map3DTrackLayoutEngine.SwiftNumbers
import io.github.a91453.railwaygame.Map3DTrackLayoutEngine.Transition
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.Barrier
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.BoardRule
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.DeckSection
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.DeckSolver
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.LayoutSpec
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.Platform
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.PlatformFace
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.PlatformFaceEdge
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.PlatformSegment
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.PlatformSolver
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.Registry
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.Span
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.TrackSampler
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.TrackSlot
import io.github.a91453.railwaygame.QuadSceneLayoutEngine.Vec3
import io.github.a91453.railwaygame.QuadTrackCoreTypesEngine.ExpressSide
import io.github.a91453.railwaygame.QuadTrackCoreTypesEngine.QuadSection
import io.github.a91453.railwaygame.QuadTrackCoreTypesEngine.QuadTrackOrder
import io.github.a91453.railwaygame.QuadVehiclePoseEngine.CarSpec
import io.github.a91453.railwaygame.QuadVehiclePoseEngine.FormationPose
import io.github.a91453.railwaygame.QuadVehiclePoseEngine.Path
import io.github.a91453.railwaygame.QuadVehiclePoseEngine.PlanDirection
import io.github.a91453.railwaygame.QuadVehiclePoseEngine.Point3D
import io.github.a91453.railwaygame.QuadVehiclePoseEngine.ScenePoint
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

/**
 * Decision 2199: the Android port of all of `Sources/Map3DTrackLayout/`.
 *
 * 1. `QuadTrackCoreTypes.swift` -> [QuadTrackCoreTypesEngine]
 * 2. `Map3DTrackLayout.swift` -> [Map3DTrackLayoutEngine]
 * 3. `QuadVehiclePose.swift` -> [QuadVehiclePoseEngine]
 * 4. `QuadSceneLayout.swift` -> [QuadSceneLayoutEngine]
 *
 * Locks the four Swift files and every constant, and holds the port to five
 * seeded sweeps answered by Swift 6.4.4 on the unmodified sources, every
 * floating-point number compared by its bits. The generators use no sine or
 * other library function, whose last bit differs between platforms.
 */
class Map3DTrackLayoutEnginesTest {
    // region Helpers

    private fun swift(file: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/Map3DTrackLayout/$file").readText()

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray())
            .joinToString("") { (it.toInt() and 0xFF).toString(16).padStart(2, '0') }

    private fun golden(lines: List<String>, count: Int, hash: String) {
        assertEquals("lines", count, lines.size)
        assertEquals("answers of Swift 6.4.4", hash, sha256(lines.joinToString("\n")))
    }

    private class Rng(private var state: ULong) {
        fun u64(): ULong {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return z xor (z shr 31)
        }

        fun int(bound: Int): Int = (u64() % bound.toULong()).toInt()

        fun double(low: Double, high: Double): Double = low + (high - low) * ((u64() shr 11).toDouble() / 9007199254740992.0)

        fun float(low: Double, high: Double): Float = double(low, high).toFloat()
    }

    private fun h(v: Double): String = if (v.isNaN()) "nan" else v.toRawBits().toULong().toString(16)

    private fun h(v: Float): String = if (v.isNaN()) "nan" else v.toRawBits().toUInt().toString(16)

    private fun hd(v: List<Double>): String = v.joinToString(",") { h(it) }

    private fun hf(v: List<Float>): String = v.joinToString(",") { h(it) }

    private fun e(v: TrackEdgeID?): String = v?.number?.toString() ?: "-"

    private fun es(v: Collection<TrackEdgeID?>): String = v.joinToString(",") { e(it) }

    private fun tf(v: Boolean): String = if (v) "T" else "F"

    private fun p(v: Point3D?): String = v?.let { "${h(it.x)}/${h(it.y)}/${h(it.z)}" } ?: "nil"

    private fun ps(v: List<Point3D>): String = v.joinToString(",") { p(it) }

    private fun sp(v: ScenePoint): String = "${h(v.x)}/${h(v.y)}/${h(v.z)}"

    private fun v3(v: Vec3): String = "${h(v.x)}/${h(v.y)}/${h(v.z)}"

    private fun v3s(v: List<Vec3>): String = v.joinToString(",") { v3(it) }

    private fun bar(v: Barrier): String = if (v == Barrier.PARAPET) "P" else "N"

    private fun plan(v: PlanDirection?): String = v?.let { hd(listOf(it.x, it.y)) } ?: "nil"

    private fun path(v: Path?): String =
        v?.let { "${ps(it.points)}|${hd(it.distances)}|${es(it.segmentEdges)}|${h(it.length)}" } ?: "nil"

    private fun pose(f: FormationPose?): String {
        if (f == null) return "nil"
        val cars = f.cars.joinToString(";") { c ->
            val g = c.sceneGeometry(originX = 1234.5, originY = -77.25, railLiftMetres = 0.85)
            val numbers = listOf(c.headingX, c.headingY, c.grade, c.frontChainage, c.backChainage, c.appliedLateralOffset)
            "${c.carIndex}:" + listOf(
                p(c.front), p(c.back), p(c.frontSample), p(c.backSample), p(c.center), p(c.forward3D), hd(numbers),
                e(c.frontEdge), e(c.backEdge), tf(c.isReversed), sp(g.front), sp(g.back), sp(g.center),
            ).joinToString(",")
        }
        val head = hd(listOf(f.headHeadingX, f.headHeadingY, f.headGrade, f.totalLength, f.appliedLateralOffset))
        return "${p(f.headNose)}|$head|${p(f.middle)}|$cars"
    }

    private fun segment(s: PlatformSegment): String {
        fun edge(x: PlatformFaceEdge): String =
            "${x.faceID}:${e(x.edge)}:${v3s(x.line)}:${hf(listOf(x.offset, x.edgeClearance, x.platformHeight))}:${tf(x.isOpen)}"
        val numbers = hf(listOf(s.startMetres, s.endMetres, s.platformHeight, s.slabDepth, s.minWidth, s.maxWidth))
        return "${s.station.rawValue}|${s.level}|${s.islandID}|${s.structure.rawValue}|${tf(s.isIsland)}|$numbers|${v3s(s.spine)}|" +
            "${hf(s.widths)}|${hf(s.slabOffsets)}|${s.openEdges.joinToString(";", transform = ::edge)}|" +
            s.closedFences.joinToString(";", transform = ::edge)
    }

    private fun section(s: DeckSection): String {
        val numbers = hf(listOf(s.s, s.leftEdge, s.rightEdge, s.deckMid, s.deckWidth, s.railY, s.ground))
        return "$numbers:${v3(s.spine)}:${v3(s.forward)}:${v3(s.right)}:${hf(s.trackOffsets)}:${hf(s.girderOffsets)}:${bar(s.barrier)}"
    }

    private val sections = QuadSection.entries
    private val orders = listOf(
        QuadTrackOrder.Directional(ExpressSide.OUTER),
        QuadTrackOrder.Directional(ExpressSide.INNER),
        QuadTrackOrder.ByLine(LineRunsEngine.RunLane.EXPRESS),
        QuadTrackOrder.ByLine(LineRunsEngine.RunLane.LOCAL),
    )
    private val gauges = RailGauge.entries
    private val worldStructures = listOf(TrackProfileStructure.ELEVATED, TrackProfileStructure.BRIDGE, TrackProfileStructure.AUTOMATIC)

    private class QuadWorld(
        val network: RailwayNetworkEngine.RailwayNetwork,
        /** Each track's four edges, west to east. */
        val tracks: List<List<TrackEdgeID>>,
        val crossovers: List<TrackEdgeID>,
        val stations: List<Station>,
    )

    private fun lay(
        network: RailwayNetworkEngine.RailwayNetwork,
        from: TrackNodeID,
        to: TrackNodeID,
        curve: TrackClearanceCurve = TrackClearanceCurve.Straight,
        profile: TrackProfile = TrackProfile.UNIFORM,
        structure: TrackProfileStructure = TrackProfileStructure.SURFACE,
    ): TrackEdgeID {
        val geometry = checkNotNull(
            TrackGeometry.of(checkNotNull(network.node(from)).position, checkNotNull(network.node(to)).position, curve, profile),
        )
        val isAutomatic = structure == TrackProfileStructure.AUTOMATIC
        return network.addEdge(
            from = from,
            to = to,
            curve = curve,
            profile = profile,
            structure = structure,
            // Everything automatic here stands 12 m or more over level ground.
            sections = if (isAutomatic) {
                listOf(TrackEdgeSection(TrackSectionKind.VIADUCT, ((geometry.length + 1_023) / 1_024).toInt()))
            } else {
                emptyList()
            },
            geometry = geometry,
            next = network.nextEdgeNumber + 1,
        )
    }

    /** Four tracks of four edges (level, level with two crossovers, climbing, curved) and three stations. */
    private fun quadWorld(section: QuadSection, structure: TrackProfileStructure): QuadWorld {
        val m = 64L
        val network = RailwayNetworkEngine.RailwayNetwork()
        val ys = section.centres.map { ((300 + it) * 64).toLong() }
        val xs = listOf(100L, 400L, 700L, 1000L, 1300L).map { it * m }
        val nodes = ys.map { y ->
            xs.mapIndexed { k, x ->
                val at = WorldCoordinate(x, y + if (k == 4) 60 * m else 0, 12 * m + if (k >= 3) 6 * m else 0)
                network.addNode(at, next = network.nextNodeNumber + 1)
            }
        }
        network.beginDeferringFouling()
        val tracks = (0 until 4).map { t ->
            (0 until 4).map { k ->
                val curve = if (k == 3) {
                    TrackClearanceCurve.Cubic(
                        CatalogPlanPoint(xs[k] + 100 * m, ys[t]),
                        CatalogPlanPoint(xs[4] - 100 * m, ys[t] + 60 * m),
                    )
                } else {
                    TrackClearanceCurve.Straight
                }
                val profile = if (k == 2) TrackProfile(startTransition = 40 * m, endTransition = 60 * m) else TrackProfile.UNIFORM
                lay(network, nodes[t][k], nodes[t][k + 1], curve, profile, structure)
            }
        }
        val crossovers = listOf(0 to 1, 3 to 2).map { (a, b) ->
            val curve = TrackClearanceCurve.Cubic(CatalogPlanPoint(xs[1] + 100 * m, ys[a]), CatalogPlanPoint(xs[2] - 100 * m, ys[b]))
            lay(network, nodes[a][1], nodes[b][2], curve, structure = structure)
        }
        network.endDeferringFouling()
        val stations = listOf(250L, 550L, 1150L).mapIndexed { i, x ->
            Station(StationID((i + 1).toLong()), "S$i", CatalogPlanPoint(x * m, 280 * m))
        }
        fun platform(station: Int, edge: TrackEdgeID, start: Long, end: Long) =
            network.addPlatform(TrackPlatform(stations[station].id.rawValue, edge, start, end))
        platform(0, tracks[1][0], 60 * m, 260 * m)
        platform(0, tracks[2][0], 60 * m, 260 * m)
        platform(0, tracks[3][0], 30 * m, 290 * m)
        platform(1, tracks[0][1], 50 * m, 200 * m)
        platform(2, tracks[2][3], 20 * m, 180 * m)
        platform(2, tracks[1][3], 90 * m + 13, 230 * m + 7)
        return QuadWorld(network, tracks, crossovers, stations)
    }

    // endregion

    // region 1. The sources ported, their constants and what the port may use

    @Test
    fun swiftSourcesAreTheOnesPorted() {
        val locks = mapOf(
            "QuadTrackCoreTypes.swift" to "4c438e2c7ef5fdde684b36b4731c5129fa99766892f2b3d8ff2eeb6d9fc9cb33",
            "Map3DTrackLayout.swift" to "9d571145362f37a8f5bcad3f0bcf37f2ae3ace6e5c6ca4b85c1bc5d2e04333cf",
            "QuadVehiclePose.swift" to "320ad9429b24cecc4a069e01f00c135e0e4cef4525641d0e831751d8a8807d65",
            "QuadSceneLayout.swift" to "ebcd41fa009316466579247c5fa1d30897b866bdb3df8088824a7c37ae396287",
            "Map3DTrackCant.swift" to "5a1d0bc74c64ad95db589e490f3dfd85887a9cce1824cb99a48daac7bcaf43a4",
            "Map3DTrackCantField.swift" to "42ad7fe55df165a9c5dea528d3876308d09f3c0ed87aeb8cdbac882133237bff",
            // Decision 2461: read through GameCoreC; only its sizes are Kotlin's too (Tunnels3D, Tunnels3DTest).
            "Map3DTunnelLayout.swift" to "91ae64b17f014f7387f7169d44bc8a6daf4e4fb15dbf99d457fdb1cb9138e664",
        )
        val folder = StringsAndWiringTestSources.repositoryFile("Sources/Map3DTrackLayout/QuadSceneLayout.swift").parentFile
        assertEquals("every file of the target is ported", locks.keys, checkNotNull(folder?.list()).toSet())
        for ((file, expected) in locks) {
            val bare = swift(file).replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
            assertEquals("$file changed: update the Kotlin port first, then this lock", expected, sha256(bare))
        }
    }

    @Test
    fun constantsMatchSwift() {
        val kotlin = mapOf(
            "railWidthMetres" to Map3DTrackLayoutEngine.RAIL_WIDTH_METRES,
            "railHeightMetres" to Map3DTrackLayoutEngine.RAIL_HEIGHT_METRES,
            "bedTopWidthMetres" to Map3DTrackLayoutEngine.BED_TOP_WIDTH_METRES,
            "bedDropMetres" to Map3DTrackLayoutEngine.BED_DROP_METRES,
            "quadBallastLiftMetres" to Map3DTrackLayoutEngine.QUAD_BALLAST_LIFT_METRES,
            "quadBallastDepthMetres" to Map3DTrackLayoutEngine.QUAD_BALLAST_DEPTH_METRES,
            "railLiftMetres" to Map3DTrackLayoutEngine.RAIL_LIFT_METRES,
            "deckShoulderMetres" to Map3DTrackLayoutEngine.DECK_SHOULDER_METRES,
            "slabDepthMetres" to Map3DTrackLayoutEngine.SLAB_DEPTH_METRES,
            "girderWidthMetres" to Map3DTrackLayoutEngine.GIRDER_WIDTH_METRES,
            "girderDepthMetres" to Map3DTrackLayoutEngine.GIRDER_DEPTH_METRES,
            "coLevelToleranceMetres" to Map3DTrackLayoutEngine.CO_LEVEL_TOLERANCE_METRES,
            "maxAdjacentGapMetres" to Map3DTrackLayoutEngine.MAX_ADJACENT_GAP_METRES,
            "parapetHeightMetres" to Map3DTrackLayoutEngine.PARAPET_HEIGHT_METRES,
            "parapetWidthMetres" to Map3DTrackLayoutEngine.PARAPET_WIDTH_METRES,
            "noiseBarrierHeightMetres" to Map3DTrackLayoutEngine.NOISE_BARRIER_HEIGHT_METRES,
            "noiseBarrierPanelSpacingMetres" to Map3DTrackLayoutEngine.NOISE_BARRIER_PANEL_SPACING_METRES,
            "pierSpanMetres" to Map3DTrackLayoutEngine.PIER_SPAN_METRES,
            "pierAlongMetres" to Map3DTrackLayoutEngine.PIER_ALONG_METRES,
            "pierAcrossMetres" to Map3DTrackLayoutEngine.PIER_ACROSS_METRES,
            "pierCapDepthMetres" to Map3DTrackLayoutEngine.PIER_CAP_DEPTH_METRES,
            "pierCapAlongMetres" to Map3DTrackLayoutEngine.PIER_CAP_ALONG_METRES,
            "lowerTrackClearanceMetres" to Map3DTrackLayoutEngine.LOWER_TRACK_CLEARANCE_METRES,
            "platformEdgeClearanceMetres" to Map3DTrackLayoutEngine.PLATFORM_EDGE_CLEARANCE_METRES,
            "platformHeightMetres" to Map3DTrackLayoutEngine.PLATFORM_HEIGHT_METRES,
            "sidePlatformWidthMetres" to Map3DTrackLayoutEngine.SIDE_PLATFORM_WIDTH_METRES,
            "narrowestPlatformMetres" to Map3DTrackLayoutEngine.NARROWEST_PLATFORM_METRES,
            "platformYellowStripWidthMetres" to Map3DTrackLayoutEngine.PLATFORM_YELLOW_STRIP_WIDTH_METRES,
            "platformYellowStripInsetMetres" to Map3DTrackLayoutEngine.PLATFORM_YELLOW_STRIP_INSET_METRES,
            "closedFenceInsetMetres" to Map3DTrackLayoutEngine.CLOSED_FENCE_INSET_METRES,
            "closedFenceHeightMetres" to Map3DTrackLayoutEngine.CLOSED_FENCE_HEIGHT_METRES,
            "closedFencePostSpacingMetres" to Map3DTrackLayoutEngine.CLOSED_FENCE_POST_SPACING_METRES,
            "spacingMetres" to QuadSection.SPACING_METRES,
            "islandMetres" to QuadSection.ISLAND_METRES,
        )
        val constant = Regex("""static let (\w+): Double = (-?[\d.]+)""")
        val swift = (constant.findAll(swift("Map3DTrackLayout.swift")) + constant.findAll(swift("QuadTrackCoreTypes.swift")))
            .associate { it.groupValues[1] to it.groupValues[2].toDouble() }
        assertEquals(swift, kotlin)
    }

    @Test
    fun enginesKeepToExactOperationsAndOneTopLevelObject() {
        // Only what IEEE 754 rounds exactly: no sine, power or fused multiply-add, and none of Java's
        // own minimum, maximum or rounding of a floating-point number.
        val forbidden = Regex("""BreakIterator|java\.time|Locale|\.format\(|\b(sin|cos|tan|atan2?|hypot|pow|exp|ln|fma|cbrt|roundToInt|roundToLong)\(""")
        val declaration = Regex(
            """^(?:(?:internal|public|private)\s+)?(?:(?:data|sealed|enum|value|abstract)\s+)?(?:class|interface|object|fun|val|var|typealias)\s+(\w+)""",
            RegexOption.MULTILINE,
        )
        for (engine in listOf("QuadTrackCoreTypesEngine", "Map3DTrackLayoutEngine", "QuadVehiclePoseEngine", "QuadSceneLayoutEngine")) {
            val source = StringsAndWiringTestSources
                .repositoryFile("Android/app/src/main/kotlin/io/github/a91453/railwaygame/$engine.kt").readText()
                .replace(Regex("/\\*[\\s\\S]*?\\*/"), "").replace(Regex("//.*"), "")
            assertNull("$engine: ${forbidden.find(source)?.value}", forbidden.find(source))
            assertEquals(listOf(engine), declaration.findAll(source).map { it.groupValues[1] }.toList())
        }
    }

    @Test
    fun numbersAnswerAsSwiftsDo() {
        val nan = Double.NaN
        assertEquals(1.0, SwiftNumbers.min(1.0, nan), 0.0)
        assertTrue(SwiftNumbers.min(nan, 1.0).isNaN())
        assertEquals(0.0, SwiftNumbers.max(0.0, nan), 0.0)
        assertTrue(SwiftNumbers.max(Float.NaN, 0f).isNaN())
        // Of two equal zeros min keeps the first and max the second.
        assertEquals("8000000000000000", h(SwiftNumbers.max(0.0, -0.0)))
        assertEquals("0", h(SwiftNumbers.min(0f, -0f)))
        assertEquals(0, SwiftNumbers.ascending.compare(-0f, 0f))
        assertEquals("80000000", h(checkNotNull(SwiftNumbers.least(listOf(-0f, 0f)))))
        assertEquals("80000000", h(checkNotNull(SwiftNumbers.greatest(listOf(-0f, 0f)))))
        assertNull(SwiftNumbers.least(emptyList()))
        assertNull(SwiftNumbers.greatest(emptyList()))
        // Halves go away from zero, and just under a half goes down.
        assertEquals(listOf(-3L, -2L, 0L, 1L, 3L), listOf(-2.5, -1.5, 0.49999999999999994, 0.5, 2.5).map(SwiftNumbers::roundedToLong))
        assertEquals(4_503_599_627_370_497L, SwiftNumbers.roundedToLong(4_503_599_627_370_497.0))
        assertEquals(Long.MIN_VALUE, SwiftNumbers.roundedToLong(Long.MIN_VALUE.toDouble()))
        for (beyond in listOf(nan, Double.POSITIVE_INFINITY, 9.223372036854775808E18)) {
            assertThrows(IllegalArgumentException::class.java) { SwiftNumbers.roundedToLong(beyond) }
        }
        // Points compare as Swift's do, and equal ones hash alike.
        assertEquals(Point3D(0.0, 1.0, -0.0), Point3D(-0.0, 1.0, 0.0))
        assertEquals(Point3D(0.0, 1.0, -0.0).hashCode(), Point3D(-0.0, 1.0, 0.0).hashCode())
        assertEquals(Vec3(-0f, 0f, 1f), Vec3(0f, 0f, 1f))
        assertEquals(Vec3(-0f, 0f, 1f).hashCode(), Vec3(0f, 0f, 1f).hashCode())
        assertEquals(ScenePoint(-0f, 0f, 1f), ScenePoint(0f, 0f, 1f))
        assertNotEquals(Point3D(nan, 0.0, 0.0), Point3D(nan, 0.0, 0.0))
    }

    // endregion

    // region 2. Swift 6.4.4's answers

    @Test
    fun swiftSweep1SectionsAndTransitions() {
        val lines = ArrayList<String>()
        val rng = Rng(2199_01uL)
        for ((i, order) in orders.withIndex()) {
            lines += "SLOTS|$i|" + order.slots.joinToString(",") { "${it.lane.rawValue}${tf(it.up)}" }
            for ((j, section) in sections.withIndex()) {
                lines += "OFF|$i|$j|" + order.slots.joinToString(",") { h(checkNotNull(section.offset(it, order))) }
            }
        }
        val layouts = listOf(Layout.DoubleTrack) + sections.map { Layout.Quad(it) }
        for ((i, layout) in layouts.withIndex()) {
            val islands = layout.islands.joinToString(";") { hd(listOf(it.start, it.endInclusive)) }
            lines += "LAY|$i|${hd(layout.centres)}|$islands|${hd(listOf(layout.deck.start, layout.deck.endInclusive))}"
            for (gauge in gauges) {
                lines += "RAIL|$i|${gauge.millimetres}|${h(Map3DTrackLayoutEngine.railHalfSpan(gauge))}|${hd(layout.rails(gauge))}"
            }
        }
        for ((i, order) in orders.withIndex()) {
            for (t in 0 until 4) for (a in 0 until 5) for (b in 0 until 5) {
                val low = rng.double(-500.0, 500.0)
                val high = low + rng.double(1.0, 400.0)
                val transition = Transition.of(order.slots[t], order, layouts[a], layouts[b], low..high)
                val answers = if (transition == null) {
                    "nil"
                } else {
                    val fixed = listOf(low, high, low - 5, high + 5, Double.NaN, Double.NEGATIVE_INFINITY, Double.POSITIVE_INFINITY)
                    val places = fixed + List(4) { rng.double(low - 20, high + 20) }
                    hd(listOf(transition.start, transition.end) + places.map { transition.offset(it) })
                }
                lines += "TR|$i|$t|$a|$b|$answers"
            }
        }
        for (range in listOf(1.0..1.0, Double.NEGATIVE_INFINITY..1.0, 1.0..Double.POSITIVE_INFINITY)) {
            val transition = Transition.of(orders[0].slots[0], orders[0], Layout.DoubleTrack, Layout.Quad(QuadSection.THROUGH), range)
            lines += "TRX|" + tf(transition == null)
        }
        golden(lines, 448, "22330c616e8763f6502af31682f38d7350388bd6c453d822a2e1231e17ff9559")
    }

    private fun randomLine(rng: Rng, from: Point3D, count: Int, dirX: Double): Pair<List<Point3D>, List<TrackEdgeID?>> {
        val points = mutableListOf(from)
        val edges = mutableListOf<TrackEdgeID?>()
        var x = from.x
        var y = from.y
        var z = from.z
        var slope = rng.double(-0.3, 0.3)
        repeat(maxOf(0, count - 1)) {
            val kind = rng.int(10)
            if (kind == 0) {
                z += 64
            } else {
                val step = if (kind < 4) (64 * (1 + rng.int(30))).toDouble() else rng.double(30.0, 3000.0)
                x += dirX * step
                if (kind >= 4) slope += rng.double(-0.2, 0.2)
                y += if (kind < 4) 0.0 else slope * step
                z += if (kind == 5) rng.double(-0.03, 0.03) * step else 0.0
            }
            points += Point3D(x, y, z)
            edges += if (rng.int(6) == 0) null else TrackEdgeID.edge(1 + rng.int(9))
        }
        if (rng.int(5) == 0 && edges.isNotEmpty()) edges.removeAt(edges.size - 1)
        return points to edges
    }

    @Test
    fun swiftSweep2PosesAlongAPath() {
        val lines = ArrayList<String>()
        val rng = Rng(2199_02uL)
        for (i in 0 until 220) {
            val n = if (i < 6) i / 2 else 2 + rng.int(14)
            val start = Point3D(rng.double(-1e5, 1e5), rng.double(-1e5, 1e5), rng.double(-500.0, 900.0))
            val (a, ae) = if (n == 0) emptyList<Point3D>() to emptyList() else randomLine(rng, start, n, 1.0)
            val (b, be) = randomLine(rng, start, 1 + rng.int(12), -1.0)
            val path = Path(a, if (rng.int(4) == 0) null else ae)
            lines += "PATH|$i|${path(path)}"
            val stops = (listOf(-10.0, 0.0, path.length, path.length + 10) + path.distances.take(3)).toMutableList()
            repeat(4) { stops += rng.double(0.0, path.length) }
            for (s in stops) {
                val q = path.sample(s)
                val at = q?.let { "${h(it.chainage)},${it.segmentIndex},${e(it.edge)}" } ?: "nil"
                lines += "S|${p(q?.point)}|$at|${path.height(s)?.let { h(it) } ?: "nil"}|${plan(path.tangentPlan(s))}"
                val near = q?.point ?: start
                val x = near.x + rng.double(-300.0, 300.0)
                val y = near.y + rng.double(-300.0, 300.0)
                val window = rng.double(-50.0, 900.0)
                lines += "H|${path.height(x, y, chainage = s, window = window)?.let { h(it) } ?: "nil"}"
                lines += "L|${ps(path.polyline(s, s + rng.double(-200.0, 6000.0)))}"
            }
            val aheadPath = Path(a)
            val leads = listOf(
                0.0, -3.0, rng.double(0.0, 1500.0), rng.double(0.0, 9000.0),
                if (aheadPath.distances.size > 2) aheadPath.distances[1] else 640.0, aheadPath.length,
            )
            for ((k, lead) in leads.withIndex()) {
                val heading = if (k == 1) PlanDirection(0.0, 0.0) else PlanDirection(rng.double(-1.0, 1.0), rng.double(-1.0, 1.0))
                val needed = rng.double(0.0, 30000.0)
                val spine = Path.spine(
                    ahead = a, behind = if (k == 5 && i % 7 == 0) emptyList() else b, heading = heading, lead = lead, needed = needed,
                    aheadEdges = ae, behindEdges = if (k == 3) null else be,
                )
                lines += "SP|$k|${path(spine)}"
                if (spine == null) continue
                val cars = List(rng.int(9)) {
                    CarSpec(
                        length = rng.double(900.0, 1600.0), gap = rng.double(0.0, 80.0),
                        bogieInset = if (rng.int(2) == 0) 0.0 else rng.double(-20.0, 900.0),
                    )
                }
                lines += "EV|" + pose(
                    QuadVehiclePoseEngine.evaluate(
                        spine, cars, startChainage = rng.double(-100.0, 500.0),
                        realLengthCap = if (rng.int(3) == 0) rng.double(1000.0, 9000.0) else null,
                        scaleToFitBound = if (rng.int(2) == 0) rng.double(1000.0, 9000.0) else null,
                        isReversed = rng.int(2) == 0,
                    ),
                )
                lines += "UN|" + pose(
                    QuadVehiclePoseEngine.evaluateUniform(
                        spine, count = rng.int(17), carLength = if (k == 2) 0.0 else 1280.0, gap = rng.double(-20.0, 90.0),
                        bogieInset = if (rng.int(2) == 0) 0.0 else 192.0, startChainage = rng.double(0.0, 300.0), isReversed = rng.int(2) == 0,
                    ),
                )
            }
        }
        val names = listOf("A", "B", "C")
        for (name in names) for (m in 0 until 16) {
            val source = QuadVehiclePoseEngine.activeSource(name, names.take(m % 4).toSet(), names.takeLast(m / 4).toSet())
            lines += "SRC|$name|$m|" + when (source) {
                QuadVehiclePoseEngine.VehicleSource.BOUGHT_PLAYER -> "bought"
                QuadVehiclePoseEngine.VehicleSource.QUAD_PREVIEW -> "preview"
                QuadVehiclePoseEngine.VehicleSource.BACKGROUND_REAL -> "background"
            }
        }
        golden(lines, 11_414, "c29189de19098b42bb6fe952cc417deea4b893bace3767265a7da56fd4b4d1a4")
    }

    @Test
    fun swiftSweep3TrainsOnAFourTrackNetwork() {
        val lines = ArrayList<String>()
        val rng = Rng(2199_03uL)
        for ((w, section) in sections.withIndex()) {
            val network = quadWorld(section, worldStructures[w % 3]).network
            lines += "NET|" + MultiRegionJson.encode(network).replace("\\/", "/")
            for (i in 0 until 260) {
                val edge = 1 + rng.int(19)
                val length = network.edge(TrackEdgeID.edge(edge))?.length ?: 100
                val direction = if (rng.int(2) == 0) TrackEdgeDirection.FORWARD else TrackEdgeDirection.BACKWARD
                val offset = when (rng.int(6)) {
                    0 -> 0L
                    1 -> length
                    2 -> length + 1
                    else -> rng.int(length.toInt()).toLong()
                }
                val trail = List(rng.int(4)) { TrackEdgeID.edge(1 + rng.int(18)) }
                val ahead = List(rng.int(5)) { TrackEdgeID.edge(1 + rng.int(18)) }
                val likely = if (edge > 16) {
                    emptyList()
                } else {
                    (1..3).map { edge + if (direction == TrackEdgeDirection.FORWARD) it else -it }.filter { it in 1..16 }.map { TrackEdgeID.edge(it) }
                }
                val edges = if (rng.int(2) == 0) likely else ahead
                val train = Train(
                    id = TrainID(1), name = "T", cars = 1 + rng.int(16), carPitch = 1280,
                    position = if (i % 50 == 49) null else TrainCorePosition(TrackTraversal(TrackEdgeID.edge(edge), direction), offset),
                    trailEdges = trail, movement = TrainCoreMovement(rate = 1, edges = edges),
                )
                val aheadReach = rng.int(90_000) - 2_000L
                val behindReach = rng.int(60_000) - 2_000L
                val world = QuadVehiclePoseEngine.World(network, listOf(train))
                val got = QuadVehiclePoseEngine.worldPath(train, world, aheadReach, behindReach)
                if (got == null) {
                    lines += "WP|$w|$i|nil"
                    continue
                }
                lines += "WP|$w|$i|${ps(got.ahead)}|${es(got.aheadEdges)}|${ps(got.behind)}|${es(got.behindEdges)}|" +
                    "${plan(got.heading)}|${tf(got.isReversed)}"
                val spine = checkNotNull(
                    Path.spine(got.ahead, got.behind, got.heading, 640.0, (train.length + 1280).toDouble(), got.aheadEdges, got.behindEdges),
                )
                val inset = if (i % 2 == 0) 0.0 else 192.0
                lines += "WS|" + pose(
                    QuadVehiclePoseEngine.evaluateUniform(spine, train.cars, 1280.0, gap = 38.4, bogieInset = inset, isReversed = got.isReversed),
                )
            }
        }
        golden(lines, 1_848, "e006c1554f1aa613a69900f37560dc5ec1bfe6d7dd363929ff3db8cfc7177ca0")
    }

    @Test
    fun swiftSweep4SpecificationsSignaturesAndPlatforms() {
        val lines = ArrayList<String>()
        val rng = Rng(2199_04uL)
        val structures = TrackProfileStructure.entries
        val rules = listOf(BoardRule.Open, BoardRule.Closed, BoardRule.PeakOnly(), BoardRule.PeakOnly(active = true))
        for ((w, section) in sections.withIndex()) {
            val quad = quadWorld(section, worldStructures[w % 3])
            var stations = quad.stations
            for (i in 0 until 70) {
                if (i == 60) {
                    stations = stations.map { if (it.id.rawValue == 2L) it.copy(isSignal = true, operationMode = StationOperationMode.CLOSED) else it }
                }
                val order = orders[rng.int(4)]
                val platforms = List(rng.int(5)) { k ->
                    val st = rng.int(3)
                    val faces = List(if (rng.int(8) == 0) 3 * rng.int(2) else 1 + rng.int(2)) { f ->
                        val t = rng.int(4)
                        val low = rng.double(-30.0, 250.0)
                        val range = if (rng.int(3) == 0) low..(low + rng.double(0.0, 200.0)) else null
                        PlatformFace(
                            faceID = "f${f}月", edge = quad.tracks[t][if (st == 2) 3 else st], boardRule = rules[rng.int(4)],
                            railSide = rng.float(-1.0, 1.0), edgeClearance = if (rng.int(2) == 0) 1.6f else rng.float(1.0, 2.0),
                            curveExtraClearance = rng.float(-0.3, 0.3), platformHeight = if (rng.int(2) == 0) 1.15f else rng.float(0.8, 1.3),
                            chainageRange = range,
                        )
                    }
                    Platform(stations[st].id, level = rng.int(3) - 1L, islandID = "i${k / 2}", structure = structures[rng.int(5)], faces = faces)
                }
                val spec = LayoutSpec(
                    id = "線$i", order = order, section = section, gauge = gauges[rng.int(4)],
                    barrier = if (rng.int(2) == 0) Barrier.PARAPET else Barrier.NOISE_BARRIER,
                    tracks = List(4) { TrackSlot(order.slots[it], if (rng.int(9) == 0) listOf(TrackEdgeID.edge(99)) else quad.tracks[it]) },
                    urbanBarrierEdges = quad.tracks[rng.int(4)].take(rng.int(4)).toSet(), slabTrack = rng.int(3) == 0,
                    slabEdges = quad.tracks[rng.int(4)].takeLast(rng.int(3)).toSet(),
                    auxiliaryEdges = quad.crossovers.take(rng.int(3)).toSet(), platforms = platforms, overheadEnabled = rng.int(2) == 0,
                )
                val gone = LayoutSpec(id = "gone", tracks = listOf(TrackSlot(order.slots[0], listOf(TrackEdgeID.edge(77)))))
                val some = quad.tracks.joinToString("") { bar(spec.barrierKind(it[1])) + tf(spec.isSlab(it[1])) }
                lines += "SPEC|$w|$i|${Registry.fingerprint(spec).toString(16)}|${hf(listOf(spec.baselineDeckWidth, spec.railHalfSpanMetres))}|" +
                    "${es(spec.allEdges.sorted())}|${es(spec.allOwnedEdges.sorted())}|" +
                    "${spec.coveredStations.sorted().joinToString(",") { it.rawValue.toString() }}|$some"
                val world = QuadSceneLayoutEngine.World(quad.network, stations, if (rng.int(4) == 0) listOf(gone) else listOf(gone, spec))
                lines += "SIG|${Registry.activeSpecs(world).joinToString(",") { it.id }}|${Registry.signature(world).toString(16)}"
                val ox = rng.double(-5000.0, 90_000.0)
                val oy = rng.double(-5000.0, 50_000.0)
                PlatformSolver.solvePlatforms(listOf(gone, spec), world, ox, oy).mapTo(lines) { "SEG|" + segment(it) }
                val geometry = checkNotNull(quad.network.geometry(TrackEdgeID.edge(1 + rng.int(18))))
                val a = rng.int(24_000) - 2_000L
                val b = a + rng.int(20_000) - 1_000L
                lines += "SAM|" + v3s(
                    TrackSampler.sample(geometry, a, b, ox, oy, railLift = rng.float(0.0, 1.0), maxStepMetres = rng.double(0.0, 30.0)),
                )
            }
        }
        golden(lines, 1_192, "459be6bae8050da680e79ea43e9196275d039a01f37a1a848be71c65da50b81f")
    }

    @Test
    fun swiftSweep5DecksBarriersAndPiers() {
        val lines = ArrayList<String>()
        val rng = Rng(2199_05uL)
        val kinds = TrackSectionKind.entries
        for (i in 0 until 160) {
            val spans = ArrayList<Span>()
            for (g in 0 until 1 + rng.int(2)) {
                val section = sections[rng.int(4)]
                val bend = rng.double(-0.0006, 0.0006)
                val climb = if (rng.int(3) == 0) rng.double(0.005, 0.03) else 0.0
                val flyer = rng.int(5)
                val base = rng.float(4.0, 14.0)
                val len = if (rng.int(8) == 0) rng.double(5.0, 40.0) else rng.double(80.0, 420.0)
                val kind = kinds[3 + rng.int(2)]
                for (t in 0 until 4) {
                    if (rng.int(14) == 0) continue
                    val pieces = 1 + rng.int(4)
                    val from = if (rng.int(4) == 0) rng.double(0.0, len / 3) else 0.0
                    val to = if (rng.int(4) == 0) rng.double(len / 2, len) else len
                    val made = MutableList(pieces) { k ->
                        val a = from + (to - from) * k.toDouble() / pieces.toDouble()
                        val b = from + (to - from) * (k + 1).toDouble() / pieces.toDouble()
                        val n = 1 + rng.int(6)
                        val points = ArrayList<Vec3>()
                        val grounds = ArrayList<Float>()
                        for (q in 0..n) {
                            val x = a + (b - a) * q.toDouble() / n.toDouble()
                            val y = base.toDouble() + if (t == flyer) climb * x else 0.0
                            points += Vec3(x.toFloat(), y.toFloat(), (section.centres[t] + bend * x * x + g.toDouble() * 90).toFloat())
                            grounds += rng.float(-1.0, 1.0)
                        }
                        if (rng.int(3) == 0) {
                            points.reverse()
                            grounds.reverse()
                        }
                        if (rng.int(40) == 0) grounds.removeAt(grounds.size - 1)
                        Span(
                            groupID = "g$g", slotIndex = t, edgeID = TrackEdgeID.edge(t * 10 + k + 1), points = points, grounds = grounds,
                            kind = if (rng.int(12) == 0) TrackSectionKind.BRIDGE else kind,
                            barrier = if (rng.int(5) == 0) Barrier.NOISE_BARRIER else Barrier.PARAPET,
                        )
                    }
                    for (k in made.size - 1 downTo 1) {
                        val other = rng.int(k + 1)
                        val moved = made[k]
                        made[k] = made[other]
                        made[other] = moved
                    }
                    spans += made
                }
            }
            val lower = List(rng.int(4)) {
                val x = rng.double(0.0, 300.0)
                val dx = rng.double(-60.0, 60.0)
                val y = rng.float(0.0, 5.0)
                if (rng.int(3) == 0) {
                    val z = rng.double(-12.0, 12.0)
                    listOf(
                        Vec3((x - 60).toFloat(), y, z.toFloat()), Vec3(x.toFloat(), y, z.toFloat()),
                        Vec3((x + 60).toFloat(), y, (z + 2).toFloat()),
                    )
                } else {
                    listOf(Vec3(x.toFloat(), y, -60f), Vec3((x + dx).toFloat(), y, 60f))
                }
            }
            val gx = rng.float(-0.02, 0.02)
            val gz = rng.float(-0.02, 0.02)
            val widths = if (rng.int(2) == 0) mapOf("g0" to 26f, "g1" to 38f) else emptyMap()
            val runs = DeckSolver.solveRuns(spans, widths, lower) { x, z -> x * gx + z * gz }
            for (run in runs) {
                lines += "RUN|$i|${run.groupID}|${run.slotIndices}|${run.kind.rawValue}|${bar(run.barrier)}|${run.girderCount}|" +
                    "${tf(run.isDetached)}|${hf(listOf(run.minDeckWidth, run.maxDeckWidth))}|" + run.sections.joinToString(";") { section(it) }
                run.piers.mapTo(lines) { q ->
                    val numbers = hf(listOf(q.s, q.topY, q.capFootY, q.capWidth, q.capAlong, q.capDepth, q.pierAlong, q.pierAcross))
                    "PIER|$numbers|${v3(q.forward)}|${v3(q.right)}|${v3(q.capCenter)}|${v3s(q.legFeet)}|${tf(q.isPortal)}"
                }
                repeat(3) {
                    lines += "INT|" + section(checkNotNull(DeckSolver.interpolateSection(run.sections, rng.float(-10.0, 430.0))))
                }
            }
            lines += "END|$i|${runs.size}|${h(rng.double(0.0, 1.0))}"
        }
        val none = DeckSolver.solveRuns(emptyList(), emptyMap(), emptyList()) { _, _ -> 0f }.size
        lines += "EMPTY|$none|${DeckSolver.interpolateSection(emptyList(), 1f) == null}"
        golden(lines, 6_667, "2e007c40e38067e48bc2884b2a52a5401c232ff2264190598d8ab6af2d06d067")
    }

    // endregion

    // region 3. What the numbers mean

    @Test
    fun fourTracksTakeTheirPlacesAndShareADeck() {
        assertEquals(listOf(-10.0, -5.0, 0.0, 5.0), Layout.Quad(QuadSection.THROUGH).centres)
        assertEquals(emptyList<Any>(), Layout.Quad(QuadSection.THROUGH).islands)
        assertEquals(listOf(1, 2, 3), sections.drop(1).map { Layout.Quad(it).islands.size })
        val widths = sections.map { LayoutSpec(id = "x", section = it, tracks = emptyList()).baselineDeckWidth }
        assertEquals(listOf(20f, 26f, 32f, 38f), widths)

        fun track(slot: Int, height: Float) = Span(
            "g", slot, TrackEdgeID.edge(slot + 1), listOf(0f, 160f).map { Vec3(it, height, QuadSection.THROUGH.centres[slot].toFloat()) },
            listOf(0f, 0f), TrackSectionKind.VIADUCT, if (slot == 3) Barrier.NOISE_BARRIER else Barrier.PARAPET,
        )
        fun solve(spans: List<Span>, lower: List<List<Vec3>> = emptyList()) = DeckSolver.solveRuns(spans, emptyMap(), lower) { _, _ -> 0f }
        val shared = solve(List(4) { track(it, 12f) }).single()
        assertFalse(shared.isDetached)
        assertEquals(20f, shared.minDeckWidth, 0f)
        assertEquals(2, shared.girderCount)
        assertEquals(Barrier.NOISE_BARRIER, shared.barrier)
        assertEquals(listOf(16f, 48f, 80f, 112f, 144f), shared.piers.map { it.s })
        assertTrue(shared.piers.all { it.legFeet.size == 2 && !it.isPortal })

        // One track 6 m up stands on a deck of its own, whose piers go astride the track under it.
        val split = solve(listOf(track(0, 12f), track(1, 12f), track(2, 12f), track(3, 18f)), listOf(listOf(Vec3(-20f, 5f, 5f), Vec3(180f, 5f, 5f))))
        assertEquals(listOf(listOf(0, 1, 2), listOf(3)), split.map { it.slotIndices })
        assertTrue(split.all { it.isDetached })
        assertTrue(split[1].piers.isNotEmpty() && split[1].piers.all { it.isPortal && it.legFeet.size == 2 })
    }

    @Test
    fun aWorldWithoutCorridorsHasNoSignature() {
        val quad = quadWorld(QuadSection.TWIN_ISLANDS, TrackProfileStructure.ELEVATED)
        assertEquals(0uL, Registry.signature(QuadSceneLayoutEngine.World(quad.network, quad.stations)))
        val spec = LayoutSpec(id = "a", tracks = listOf(TrackSlot(orders[0].slots[0], quad.tracks[0])))
        val before = Registry.signature(QuadSceneLayoutEngine.World(quad.network, quad.stations, listOf(spec)))
        assertNotEquals(0uL, before)
        quad.network.addPlatform(TrackPlatform(9, quad.tracks[0][0], 0, 640))
        assertNotEquals(before, Registry.signature(QuadSceneLayoutEngine.World(quad.network, quad.stations, listOf(spec))))
        assertThrows(IllegalArgumentException::class.java) { PlatformFace("x", TrackEdgeID.edge(1), chainageRange = 5.0..1.0) }
    }

    @Test
    fun aTrainIsReadFromTheWorldByItsOwnNumber() {
        val network = quadWorld(QuadSection.THROUGH, TrackProfileStructure.ELEVATED).network
        val traversal = TrackTraversal(TrackEdgeID.edge(1), TrackEdgeDirection.FORWARD)
        // Edge 17 is track 0's crossover: only the train's own path goes over it.
        val train = Train(TrainID(4), "T", TrainCorePosition(traversal, 640), TrainCoreMovement(edges = listOf(TrackEdgeID.edge(17))))
        fun ways(trains: List<Train>) = checkNotNull(
            QuadVehiclePoseEngine.worldPath(train, QuadVehiclePoseEngine.World(network, trains), aheadReach = 30_000, behindReach = 0),
        ).aheadEdges.distinct()
        assertEquals(listOf(TrackEdgeID.edge(1), TrackEdgeID.edge(17)), ways(listOf(train)))
        assertEquals(listOf(TrackEdgeID.edge(1), TrackEdgeID.edge(2)), ways(emptyList()))
        val world = QuadVehiclePoseEngine.World(network, listOf(train))
        assertNotNull(world.location(TrainCorePosition(traversal, 19_200)))
        assertNull(world.location(TrainCorePosition(traversal, 19_201)))
        assertThrows(ArithmeticException::class.java) { QuadVehiclePoseEngine.worldPath(train, world, Long.MAX_VALUE, 0) }
    }

    // endregion

    // region 4. Swift's own oddities, ported as they are (each answer seen from Swift 6.4.4)

    private val origin = Point3D(0.0, 0.0, 0.0)

    private fun behind(vararg points: Pair<Double, Double>): List<Point3D> = listOf(origin) + points.map { Point3D(it.first, it.second, 0.0) }

    @Test
    fun swiftQuirksOfASpine() {
        // A nose that ends exactly at a vertex names the edge after it (2), not the one it lies on (1).
        val nose = Path.spine(
            ahead = listOf(origin, Point3D(640.0, 0.0, 0.0), Point3D(1280.0, 0.0, 0.0)), behind = behind(-3000.0 to 0.0),
            heading = PlanDirection(1.0, 0.0), lead = 640.0, needed = 0.0,
            aheadEdges = listOf(TrackEdgeID.edge(1), TrackEdgeID.edge(2)), behindEdges = listOf(TrackEdgeID.edge(3)),
        )
        assertEquals(listOf<TrackEdgeID?>(TrackEdgeID.edge(2), TrackEdgeID.edge(3)), nose?.segmentEdges)
        // Track ahead shorter than the nose is passed over whole, bend and all.
        val short = Path.spine(listOf(origin, Point3D(600.0, 200.0, 0.0)), behind(-3000.0 to 0.0), PlanDirection(1.0, 0.0), 640.0, 0.0)
        assertEquals(listOf(Point3D(640.0, 0.0, 0.0), origin, Point3D(-3000.0, 0.0, 0.0)), short?.points)
        // With no heading the nose follows the tail's way, not the head's.
        val still = Path.spine(emptyList(), behind(-3000.0 to 0.0, -3000.0 to 3000.0), PlanDirection(0.0, 0.0), 640.0, 0.0)
        assertEquals(Point3D(0.0, -640.0, 0.0), still?.points?.first())
        // Cars past the path's end are cut short or left out, without a word.
        val cars = QuadVehiclePoseEngine.evaluateUniform(Path(listOf(origin, Point3D(3000.0, 0.0, 0.0))), count = 5, carLength = 1280.0)?.cars
        assertEquals(listOf(1280.0, 1280.0, 440.0), cars?.map { it.front.distance3D(it.back) })
    }

    @Test
    fun swiftQuirksOfPlatforms() {
        val quad = quadWorld(QuadSection.TWIN_ISLANDS, TrackProfileStructure.ELEVATED)
        fun spec(name: String, vararg faces: List<PlatformFace>) = LayoutSpec(
            id = "q", tracks = quad.tracks.mapIndexed { i, edges -> TrackSlot(orders[0].slots[i], edges) },
            platforms = faces.map { Platform(quad.stations[0].id, islandID = name, structure = TrackProfileStructure.ELEVATED, faces = it) },
        )
        fun solve(spec: LayoutSpec, stations: List<Station> = quad.stations) =
            PlatformSolver.solvePlatforms(listOf(spec), QuadSceneLayoutEngine.World(quad.network, stations), 0.0, 0.0)
        val x = PlatformFace("x", quad.tracks[1][0])

        // Making its station a signal station takes the platform away, and the signature changes (decision 2205).
        val one = spec("i0", listOf(x))
        val signal = quad.stations.map { it.copy(isSignal = true, operationMode = StationOperationMode.CLOSED) }
        assertEquals(listOf(1, 0), listOf(solve(one).size, solve(one, signal).size))
        fun signature(stations: List<Station>) = Registry.signature(QuadSceneLayoutEngine.World(quad.network, stations, listOf(one)))
        assertEquals(0x2e8243dcb4d7a442uL, signature(quad.stations))
        assertNotEquals(signature(quad.stations), signature(signal))
        // Another station's, which the scene draws nothing of, leaves it as it was.
        assertEquals(signature(quad.stations), signature(quad.stations.mapIndexed { i, it -> if (i == 0) it else signal[i] }))
        // Two side platforms of one name and length are taken for one, whatever their edges.
        assertEquals(listOf("x"), solve(spec("same", listOf(x), listOf(PlatformFace("y", quad.tracks[2][0])))).map { it.openEdges.single().faceID })
        // An open face the station has no platform on opens along the other's.
        val island = solve(spec("i0", listOf(PlatformFace("x", quad.tracks[0][0]), PlatformFace("y", quad.tracks[1][0]))))
        assertEquals(listOf(listOf("x", "y")), island.map { s -> s.openEdges.map { it.faceID } })

        // Where two tracks pinch to under 2 m of platform the slab is not cut: it runs across the gap.
        val network = RailwayNetworkEngine.RailwayNetwork()
        val nodes = listOf(6400L to 6400L, 25600L to 6400L, 6400L to 7360L, 25600L to 7360L).map { (nx, ny) ->
            network.addNode(WorldCoordinate(nx, ny), next = network.nextNodeNumber + 1)
        }
        val straight = lay(network, nodes[0], nodes[1])
        val bent = lay(network, nodes[2], nodes[3], TrackClearanceCurve.Cubic(CatalogPlanPoint(12800, 6600), CatalogPlanPoint(19200, 6600)))
        val pinch = LayoutSpec(
            id = "p", tracks = listOf(TrackSlot(orders[0].slots[0], listOf(straight))),
            platforms = listOf(
                Platform(
                    StationID(1), islandID = "p", structure = TrackProfileStructure.SURFACE,
                    faces = listOf(
                        PlatformFace("x", straight, curveExtraClearance = 1f, chainageRange = 0.0..300.0),
                        PlatformFace("y", bent, chainageRange = 0.0..400.0),
                    ),
                ),
            ),
        )
        val slab = PlatformSolver.solvePlatforms(listOf(pinch), QuadSceneLayoutEngine.World(network), 0.0, 0.0).single()
        assertEquals(18, slab.spine.size)
        assertEquals(listOf(226.3125f, 273.67188f), slab.spine.map { it.x }.zipWithNext().maxBy { (a, b) -> b - a }.toList())
    }

    @Test
    fun swiftQuirksOfDecks() {
        fun span(slot: Int, vararg points: Pair<Float, Float>) = Span(
            "g", slot, TrackEdgeID.edge(slot + 1), points.map { Vec3(it.first, 10f, it.second) }, points.map { 0f },
            TrackSectionKind.VIADUCT, Barrier.PARAPET,
        )
        fun solve(vararg spans: Span) = DeckSolver.solveRuns(spans.toList(), emptyMap(), emptyList()) { _, _ -> 0f }
            .map { it.slotIndices to it.sections[0].trackOffsets }
        val near = span(1, 0f to 5f, 100f to 5f)
        val far = span(1, 0f to 30f, 100f to 30f)
        val first = span(0, 0f to 0f, 100f to 0f)
        // Of two lines of one track at one slice the one given last stands, not the nearer.
        assertEquals(listOf(listOf(0) to listOf(0f), listOf(1) to listOf(30f)), solve(first, near, far))
        assertEquals(listOf(listOf(0, 1) to listOf(0f, 5f)), solve(first, far, near))
        // A line that comes back to where it starts has no way to run, so it has no deck.
        assertEquals(emptyList<Any>(), solve(span(0, 0f to 0f, 100f to 0f, 100f to 100f, 0f to 100f, 0f to 0f)))
    }

    // endregion
}
